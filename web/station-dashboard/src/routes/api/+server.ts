import { json, type RequestHandler } from '@sveltejs/kit';
import { Problem, check } from '../../lib/server/accounts';
import { accounts, cookie, checkOrigin } from '../../lib/server/session';
import { runningSystem } from '../../lib/server/nixos';
import { stationChanged, streaming } from '../../lib/server/radar';
import { backend, mode } from '../../lib/server/backend';
import { createOpenDataReader } from '../../lib/server/opendata';
import {
  assignments,
  expandLegacy,
  invalid,
  missingReceivers,
  roles,
  secrets,
  type User,
} from '../../lib/model';
import { scanReceivers, sampleReceivers } from '../../lib/server/usb';
const readOpenData = createOpenDataReader((version, revision) =>
  backend({ op: 'adsbfi', version, revision }),
);
const options = {
  path: '/',
  httpOnly: true,
  sameSite: 'strict',
  secure: mode === 'live',
  maxAge: 28800,
} as const;
const send = (value: unknown, status = 200) =>
  json(value, {
    status,
    headers: { 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' },
  });

export const POST: RequestHandler = async ({ request, cookies, url }) => {
  try {
    checkOrigin(request, url);
    check(
      request.headers.get('content-type') === 'application/json' &&
        request.headers.get('x-dashboard') === '1',
      'Invalid content type.',
      403,
    );
    const raw = await request.text();
    check(raw.length <= 32768, 'Request too large.');
    const b = JSON.parse(raw);
    const op = b?.op;
    check(typeof op === 'string');
    const store = accounts();
    const db = store.db;
    const sid = cookies.get(cookie) ?? '';
    const changed = (result: unknown) => {
      stationChanged();
      return send(result);
    };
    if (op === 'login' && mode !== 'demo') {
      const id = await store.login(b.name, b.password, b.code || '');
      store.logout(sid);
      cookies.set(cookie, id, options);
      if (b.code) stationChanged();
      return send({});
    }
    if (op === 'logout') {
      store.logout(sid);
      cookies.delete(cookie, { path: '/' });
      return send({});
    }
    const user: User | undefined =
      mode === 'demo'
        ? { name: 'Alex Morgan', role: roles.find((r) => r === sid) || 'Admin' }
        : store.user(sid);
    if (!user) {
      check(op === 'state', 'Sign in to continue.', 401);
      return send({ mode, setup: store.empty() });
    }
    const { role, name } = user;
    if (['preferences', 'changePassword', 'signOutOthers'].includes(op)) {
      check(mode !== 'demo', 'Account management is unavailable in demo mode.', 403);
      // The cookie selects the account. A stale tab must not edit a different
      // user after another tab has signed out and back in.
      check(b.account === name, 'Your sign-in changed. Refresh and try again.', 409);
      if (op === 'preferences')
        return send({ preferences: store.updatePreferences(name, b.patch) });
      if (op === 'signOutOthers') return send({ session: store.revokeOthers(name, sid) });
      const id = await store.changePassword(sid, name, b.current, b.next);
      cookies.set(cookie, id, options);
      return send({ session: store.session(id) });
    }
    if (op === 'finishGuide') {
      store.finishGuide(name);
      return send({});
    }
    if (op === 'role' && mode === 'demo') {
      check(roles.includes(b.role));
      cookies.set(cookie, b.role, options);
      return send({});
    }
    const scan = () =>
      mode === 'demo' && process.env.DASHBOARD_DEMO_USB !== '1'
        ? sampleReceivers()
        : scanReceivers();
    if (op === 'scan') {
      check(role !== 'Viewer', 'Viewer access is read-only.', 403);
      return send(await scan());
    }
    if (op === 'state') {
      const inventory = role === 'Viewer' ? undefined : await scan();
      const state = await backend({ op }, inventory);
      if (role !== 'Viewer') store.recordOutcome(state.job);
      const applicationHost = mode === 'live' ? process.env.DASHBOARD_APP_HOST : undefined;
      const session = {
        serverTime: Date.now(),
        preferences: mode === 'demo' ? undefined : store.preferences(name),
        session: mode === 'demo' ? undefined : store.session(sid),
        applicationHost,
        mode,
        user,
        welcome: store.needsGuide(name),
        stream: streaming,
      };
      const result = {
        ...session,
        system: mode === 'live' ? runningSystem() : undefined,
        ...state,
        inventory,
        activity: role === 'Viewer' ? undefined : store.activity(),
        proposals: db
          .prepare('SELECT * FROM proposals ORDER BY id DESC')
          .all()
          .map((p) => ({ ...p, settings: expandLegacy(JSON.parse(String(p.settings))) })),
        users: role === 'Admin' ? db.prepare('SELECT name,role FROM users').all() : [],
      };
      if (role === 'Viewer')
        return send({
          ...session,
          telemetry: state.telemetry,
          settings: Object.fromEntries(
            Object.entries(state.settings).filter(
              ([k, v]) => k === 'name' || typeof v === 'boolean',
            ),
          ),
          job: { stage: 'idle' },
          keys: [],
          activity: { entries: [], more: false },
          proposals: [],
          users: [],
        });
      if (role === 'Operator') {
        result.keys = [];
        const { stage, outcome, deadline } = state.job;
        result.job = { stage, outcome, deadline };
      }
      return send(result);
    }
    check(role !== 'Viewer', 'Viewer access is read-only.', 403);
    if (op === 'adsbfi') {
      check(mode === 'live' && role === 'Admin', 'Use a live station administrator account.', 403);
      check(b.version === 'v2' || b.version === 'v3');
      check(typeof b.revision === 'string' && /^[a-f0-9]{64}$/.test(b.revision));
      check(Object.keys(b).every((key) => ['op', 'version', 'revision'].includes(key)));
      const frame = await readOpenData(b.version, b.revision);
      return send({ ...frame, serverTime: Date.now() });
    }
    if (op === 'activity') return send(store.activity(b.before));
    if (op === 'action') {
      const actions: Record<string, string> = {
        backup: 'Requested backup',
        check: 'Requested watchdog check',
        notify: 'Sent ntfy test alert',
        ml: 'Requested ML exporter restart',
        adsbdb: 'Requested ADSBDB restart',
        ai: 'Requested AI exporter restart',
      };
      check(mode !== 'project' && typeof b.action === 'string' && Object.hasOwn(actions, b.action));
      const data = await backend({ op, action: b.action, revision: b.revision });
      store.log(name, (mode === 'demo' ? 'Demo · ' : '') + actions[b.action]);
      return changed({ message: data.message });
    }
    if (op === 'propose' || op === 'prepare') {
      check(b.settings && typeof b.settings === 'object' && typeof b.revision === 'string');
      const error = invalid(b.settings);
      check(!error, error);
      const needsLocation = b.settings.api2sbs && b.settings.apiProvider === 'ADSB.fi';
      const current =
        op === 'propose' || b.settings.radarbox || needsLocation
          ? await backend({ op: 'state' })
          : null;
      if (needsLocation)
        check(
          current?.locationReady,
          'Save latitude and longitude in Receiver before using ADSB.fi Open Data.',
        );
      if (b.settings.radarbox)
        check(
          current?.settings.radarbox,
          'RadarBox is a legacy integration. Use AirNav Radar for a new feed.',
        );
      const inventory = await scan();
      for (const d of inventory.devices) {
        if (d.problem && assignments(b.settings).some((item) => item.serial === d.serial))
          throw new Problem('Each receiver needs a unique, valid serial. Check the USB devices.');
      }
      if (mode === 'live' && op === 'prepare') {
        const missing = missingReceivers(b.settings, inventory).filter(
          (item) => !['1090', '978'].includes(item.band),
        );
        check(
          !missing.length,
          'Reconnect the assigned receiver for ' +
            missing.map((item) => item.band).join(', ') +
            '.',
        );
      }
      if (op === 'propose') {
        check(role === 'Operator' && !b.keys);
        check(current?.revision === b.revision, 'Settings changed. Refresh first.');
        db.prepare('DELETE FROM proposals WHERE name=?').run(name);
        db.prepare('INSERT INTO proposals(name,revision,settings) VALUES(?,?,?)').run(
          name,
          b.revision,
          JSON.stringify(b.settings),
        );
        store.log(name, 'Submitted a proposal');
        return changed({});
      }
    }
    check(role === 'Admin', 'Only administrators can do that.', 403);
    if (op === 'invite') {
      const code = store.invite(b.role);
      store.log(name, 'Invited a ' + b.role);
      return changed({ code });
    }
    if (op === 'manage') {
      store.manage(b.name, b.role, name);
      return changed({});
    }
    if (op === 'dismiss') {
      check(Number.isSafeInteger(b.id));
      db.prepare('DELETE FROM proposals WHERE id=?').run(b.id);
      store.log(name, 'Closed proposal #' + b.id);
      return changed({});
    }
    if (op === 'new' && mode === 'project')
      return send(await backend({ op, slug: b.slug, platform: b.platform, public: b.public }));
    if (op === 'export' && mode !== 'demo') return send(await backend({ op }));
    check(['prepare', 'cancel', 'test', 'confirm', 'undo'].includes(op));
    const keys = b.keys || {};
    check(
      Object.entries(keys).every(
        ([k, v]) =>
          Object.hasOwn(secrets, k) &&
          typeof v === 'string' &&
          v.length <= 2048 &&
          !/[\r\n\0]/.test(v),
      ),
    );
    const response = await backend({
      op,
      settings: b.settings,
      revision: b.revision,
      keys,
      id: b.id,
    });
    const summary: Record<string, string> = {
      prepare: mode === 'project' ? 'Saved project' : 'Requested build',
      test: 'Requested configuration test',
      confirm: 'Requested confirmation',
      undo: 'Requested previous configuration',
      cancel: 'Requested cancellation',
    };
    store.log(name, summary[op] + (Object.keys(keys).length ? ' · includes credentials' : ''));
    return changed({
      message: response.message,
      id: mode === 'demo' ? response.job.id : response.id,
    });
  } catch (e) {
    if (e instanceof Problem) return send({ error: e.message }, e.status);
    return send({ error: 'Could not complete that request.' }, 400);
  }
};
