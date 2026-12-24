import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto';
import { mkdirSync, readFileSync, statSync, unlinkSync } from 'node:fs';
import { readPreferences, validPreferences, type SessionInfo } from '../preferences';
import { outcomes, roles, type Job, type Role, type User } from '../model';

export class Problem extends Error {
  constructor(
    message: string,
    public status = 400,
  ) {
    super(message);
  }
}
const hash = (s: string) => createHash('sha256').update(s).digest('hex');
const token = () => randomBytes(32).toString('base64url');
const derive = (password: string, salt: string) =>
  new Promise<Buffer>((ok, fail) =>
    scrypt(password, salt, 64, { N: 131072, r: 8, p: 1, maxmem: 192 * 1024 * 1024 }, (err, v) =>
      err ? fail(err) : ok(v),
    ),
  );
export function check(value: unknown, message = 'Invalid request.', status = 400): asserts value {
  if (!value) throw new Problem(message, status);
}
export class Accounts {
  db: DatabaseSync;
  private attempts: number[] = [];
  private hashing = 0;
  constructor(private dir: string) {
    if (dir) mkdirSync(dir, { recursive: true, mode: 0o700 });
    this.db = new DatabaseSync(dir ? dir + '/accounts.sqlite' : ':memory:');
    this.db.exec(`
      PRAGMA foreign_keys=ON;
      CREATE TABLE IF NOT EXISTS users(name TEXT PRIMARY KEY,role TEXT,salt TEXT,digest TEXT);
      CREATE TABLE IF NOT EXISTS first_run(name TEXT PRIMARY KEY REFERENCES users(name) ON DELETE CASCADE);
      CREATE TABLE IF NOT EXISTS user_preferences(name TEXT PRIMARY KEY REFERENCES users(name) ON DELETE CASCADE,settings TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS sessions(id TEXT PRIMARY KEY,name TEXT REFERENCES users(name) ON DELETE CASCADE,expires INTEGER);
      CREATE TABLE IF NOT EXISTS app_access(
        token TEXT PRIMARY KEY, session TEXT REFERENCES sessions(id) ON DELETE CASCADE,
        app TEXT NOT NULL, ticket INTEGER NOT NULL, expires INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS invites(id TEXT PRIMARY KEY,role TEXT,expires INTEGER);
      CREATE TABLE IF NOT EXISTS events(name TEXT,action TEXT,time INTEGER);
      CREATE TABLE IF NOT EXISTS deployment_results(job TEXT PRIMARY KEY);
      CREATE TABLE IF NOT EXISTS proposals(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT,revision TEXT,settings TEXT);
    `);
    if (!dir) {
      this.db.exec(
        "INSERT INTO users(name,role) VALUES ('Taylor Reed','Operator'),('Casey Lee','Viewer')",
      );
      const now = Date.now();
      this.log('Alex Morgan', 'Invited a viewer', now - 27 * 3600000);
      this.log('Station', outcomes.confirmed, now - 25 * 3600000);
      this.log('Alex Morgan', 'Requested backup', now - 24 * 3600000);
      this.log('Taylor Reed', 'Requested watchdog check', now - 42 * 60000);
      this.log('Alex Morgan', 'Sent ntfy test alert', now - 8 * 60000);
    }
  }
  log(name: string, action: string, time = Date.now()) {
    this.db.prepare('INSERT INTO events VALUES(?,?,?)').run(name, action, time);
    this.db.exec('DELETE FROM events WHERE rowid <= (SELECT max(rowid)-2000 FROM events)');
  }
  // The worker finishes asynchronously, sometimes while the web service is restarting.
  // Record its final result once, even if several tabs reconnect at the same time.
  recordOutcome({ id, outcome, completedAt }: Job) {
    if (!id || !outcome || !Object.hasOwn(outcomes, outcome) || !completedAt) return;
    if (this.db.prepare('SELECT 1 FROM deployment_results WHERE job=?').get(id)) return;
    this.db.exec('BEGIN IMMEDIATE');
    try {
      if (this.db.prepare('INSERT OR IGNORE INTO deployment_results VALUES(?)').run(id).changes) {
        this.log('Station', outcomes[outcome], completedAt);
        this.db.exec(
          'DELETE FROM deployment_results WHERE rowid <= (SELECT max(rowid)-2000 FROM deployment_results)',
        );
      }
      this.db.exec('COMMIT');
    } catch (cause) {
      this.db.exec('ROLLBACK');
      throw cause;
    }
  }
  activity(before = Number.MAX_SAFE_INTEGER) {
    check(Number.isSafeInteger(before) && before > 0, 'Invalid activity cursor.');
    const size = 20;
    const rows = this.db
      .prepare(
        'SELECT rowid AS id,name,action,time FROM events WHERE rowid < ? ORDER BY rowid DESC LIMIT ?',
      )
      .all(before, size + 1);
    return { entries: rows.slice(0, size), more: rows.length > size };
  }
  empty() {
    return !this.db.prepare('SELECT 1 FROM users LIMIT 1').get();
  }
  needsGuide(name: string) {
    return !!this.db.prepare('SELECT 1 FROM first_run WHERE name=?').get(name);
  }
  finishGuide(name: string) {
    this.db.prepare('DELETE FROM first_run WHERE name=?').run(name);
  }
  user(id: string) {
    return this.db
      .prepare(
        'SELECT users.name,role FROM users JOIN sessions USING(name) WHERE id=? AND expires>?',
      )
      .get(hash(id), Date.now()) as User | undefined;
  }
  // Store only digests. Short-lived launch tickets are exchanged exactly once
  // and every subsequent app request rechecks the parent dashboard session.
  launch(id: string, app: string) {
    const ticket = token();
    this.db.prepare('DELETE FROM app_access WHERE expires <= ?').run(Date.now());
    this.db
      .prepare('INSERT INTO app_access VALUES (?, ?, ?, 1, ?)')
      .run(hash(ticket), hash(id), app, Date.now() + 30000);
    return ticket;
  }
  exchange(ticket: string, app: string) {
    const lease = token();
    const result = this.db
      .prepare(
        'UPDATE app_access SET token=?,ticket=0,expires=? WHERE token=? AND app=? AND ticket=1 AND expires>?',
      )
      .run(hash(lease), Date.now() + 900000, hash(ticket), app, Date.now());
    return result.changes ? lease : undefined;
  }
  appUser(lease: string, app: string) {
    const now = Date.now();
    return this.db
      .prepare(
        'SELECT users.name,role FROM app_access a JOIN sessions s ON a.session=s.id JOIN users USING(name) WHERE a.token=? AND a.app=? AND a.ticket=0 AND a.expires>? AND s.expires>?',
      )
      .get(hash(lease), app, now, now) as User | undefined;
  }
  logout(id: string) {
    this.db.prepare('DELETE FROM sessions WHERE id=?').run(hash(id));
  }
  preferences(name: string) {
    const row = this.db.prepare('SELECT settings FROM user_preferences WHERE name=?').get(name);
    return readPreferences(row?.settings as string | undefined);
  }
  updatePreferences(name: string, patch: unknown) {
    check(validPreferences(patch) && Object.keys(patch).length, 'Invalid personal preferences.');
    // Merge only the submitted controls. A second tab might have changed others.
    const preferences = { ...this.preferences(name), ...patch };
    this.db
      .prepare(
        `
      INSERT INTO user_preferences (name,settings) VALUES(?,?)
      ON CONFLICT(name) DO UPDATE SET settings=excluded.settings
    `,
      )
      .run(name, JSON.stringify(preferences));
    return preferences;
  }
  session(id: string): SessionInfo {
    const info = this.db
      .prepare(
        `
      SELECT expires, (SELECT count(*) FROM sessions other
        WHERE other.name=s.name AND other.id<>s.id AND other.expires>?) AS others
      FROM sessions s WHERE id=? AND expires>?
    `,
      )
      .get(Date.now(), hash(id), Date.now());
    check(info, 'Sign in to continue.', 401);
    return { expires: Number(info.expires), others: Number(info.others) };
  }
  revokeOthers(name: string, id: string) {
    this.db.prepare('DELETE FROM sessions WHERE name=? AND id<>?').run(name, hash(id));
    return this.session(id);
  }
  private limitPasswordAttempts() {
    const now = Date.now();
    this.attempts = this.attempts.filter((t) => t > now - 60000);
    check(this.attempts.length < 12 && this.hashing < 2, 'Wait a minute and try again.', 429);
    this.attempts.push(now);
  }
  private async passwordDigest(password: string, salt: string) {
    this.hashing++;
    try {
      return await derive(password, salt);
    } finally {
      this.hashing--;
    }
  }
  private startSession(name: string) {
    const now = Date.now();
    const id = token();
    this.db.prepare('DELETE FROM sessions WHERE expires<=?').run(now);
    this.db.prepare('INSERT INTO sessions VALUES(?,?,?)').run(hash(id), name, now + 8 * 3600000);
    return id;
  }
  async changePassword(id: string, name: string, current: unknown, next: unknown) {
    check(typeof current === 'string' && current.length <= 256 && typeof next === 'string');
    this.limitPasswordAttempts();
    check(next.length >= 12 && next.length <= 256, 'Use a password with 12–256 characters.');
    const row = this.db.prepare('SELECT salt,digest FROM users WHERE name=?').get(name);
    check(row, 'Sign in to continue.', 401);
    const previous = await this.passwordDigest(current, String(row.salt));
    check(
      timingSafeEqual(previous, Buffer.from(String(row.digest), 'hex')),
      'Current password is incorrect.',
      403,
    );
    check(current !== next, 'Choose a different password.');
    const salt = token();
    const digest = await this.passwordDigest(next, salt);

    // Recheck the session after asynchronous hashing. Revoke all existing
    // cookies and issue one replacement in the same transaction.
    this.db.exec('BEGIN IMMEDIATE');
    try {
      check(this.user(id)?.name === name, 'Sign in to continue.', 401);
      this.db
        .prepare('UPDATE users SET salt=?,digest=? WHERE name=?')
        .run(salt, digest.toString('hex'), name);
      this.db.prepare('DELETE FROM sessions WHERE name=?').run(name);
      const replacement = this.startSession(name);
      this.db.exec('COMMIT');
      return replacement;
    } catch (cause) {
      this.db.exec('ROLLBACK');
      throw cause;
    }
  }
  async login(name: string, password: string, code: string) {
    check(typeof name === 'string' && typeof password === 'string' && typeof code === 'string');
    this.limitPasswordAttempts();
    check(/^[a-zA-Z0-9_-]{2,32}$/.test(name), 'Use 2–32 letters, numbers, underscores or dashes.');
    check(
      password.length <= 256 && password.length >= 12,
      'Use a password with 12–256 characters.',
    );
    const row = this.db.prepare('SELECT * FROM users WHERE name=?').get(name);
    const salt = String(row?.salt ?? token());
    const digest = await this.passwordDigest(password, salt);
    if (code) {
      check(
        !this.db.prepare('SELECT 1 FROM users WHERE name=?').get(name),
        'Choose another username.',
      );
      let role;
      if (this.empty()) {
        const path = this.dir + '/pair';
        let valid = false;
        try {
          valid =
            Date.now() - statSync(path).mtimeMs < 900000 &&
            hash(readFileSync(path, 'utf8').trim()) === hash(code);
        } catch {}
        check(valid, 'Pairing code is invalid or expired.', 403);
        unlinkSync(path);
        role = 'Admin';
      } else {
        const invitation = this.db
          .prepare('DELETE FROM invites WHERE id=? AND expires>? RETURNING role')
          .get(hash(code), Date.now());
        check(invitation, 'Invite is invalid or expired.', 403);
        role = invitation.role;
      }
      this.db
        .prepare('INSERT INTO users VALUES(?,?,?,?)')
        .run(name, role, salt, digest.toString('hex'));
      this.db.prepare('INSERT INTO first_run(name) VALUES(?)').run(name);
      this.log(name, 'Joined as ' + role);
    } else {
      check(
        row &&
          timingSafeEqual(digest, Buffer.from(String(row.digest), 'hex')) &&
          this.db
            .prepare('SELECT 1 FROM users WHERE name=? AND salt=? AND digest=?')
            .get(name, salt, row.digest),
        'Sign-in failed.',
        403,
      );
    }
    return this.startSession(name);
  }
  invite(role: Role) {
    check(roles.includes(role));
    const code = token();
    this.db
      .prepare('INSERT INTO invites VALUES(?,?,?)')
      .run(hash(code), role, Date.now() + 86400000);
    return code;
  }
  manage(name: string, role: Role | 'Remove', actor: string) {
    check(
      typeof name === 'string' && name !== actor && (role === 'Remove' || roles.includes(role)),
      'Cannot modify your own account.',
    );
    this.db.prepare('DELETE FROM sessions WHERE name=?').run(name);
    if (role === 'Remove') this.db.prepare('DELETE FROM users WHERE name=?').run(name);
    else this.db.prepare('UPDATE users SET role=? WHERE name=?').run(role, name);
    this.log(actor, role === 'Remove' ? 'Removed ' + name : 'Changed ' + name + ' to ' + role);
  }
}
