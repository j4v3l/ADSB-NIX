// Reproduce the public gallery from the current adapter-node build. No browser
// profile, existing server, real USB scan, live API or credentials are used.
import assert from 'node:assert/strict';
import { fork } from 'node:child_process';
import { once } from 'node:events';
import { existsSync } from 'node:fs';
import { copyFile, mkdir, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';
import catalog from '../src/lib/catalog.json' with { type: 'json' };

const check = process.argv.includes('--check');
const video = process.argv.includes('--videos');
assert(!(check && video), 'Check screenshots or record videos separately.');
const docs = fileURLToPath(new URL('../../../docs/', import.meta.url));
const scratch = await mkdtemp(join(tmpdir(), 'adsb-gallery-'));
const child = fork(new URL('./gallery-server.mjs', import.meta.url), video ? ['--videos'] : [], {
  env: { TZ: 'UTC', PATH: process.env.PATH, NODE_ENV: 'production' },
});
const desktop = { width: 1440, height: 920 };
const phone = { width: 390, height: 844 };
const images = new Map();
const sections = [
  [
    'Station',
    [
      ['Overview', 'light', 'Radar, message rate, receivers and feeder status'],
      ['Receiver', 'receivers', 'Radio assignments and gain'],
      ['GPS', 'gps', 'USB GPS fix, sky view and signal levels'],
      ['Feeders', 'feeders', 'Network sharing and connection status'],
      ['Services', 'services', 'Running services and diagnostics'],
      ['Secrets', 'secrets', 'Credential names and missing keys'],
    ],
  ],
  [
    'Operations',
    [
      ['Monitoring', 'monitoring', 'Watchdog, recovery and Grafana'],
      ['Notifications', 'notifications', 'Station alerts and browser notices'],
      ['Backups', 'backups', 'Backup schedule and snapshots'],
      ['AI & ML', 'ai-ml', 'Local models and telemetry exporters'],
      ['Updates', 'updates', 'Update policy and container images'],
      ['Applications', 'applications', 'Installed applications and shortcuts'],
    ],
  ],
  [
    'Administration',
    [
      ['Changes', 'changes', 'Review queue and credential checks'],
      ['Activity', 'activity', 'Recent changes and maintenance'],
      ['Users', 'users', 'Accounts and access levels'],
      ['Setup', 'setup', 'Station readiness checklist'],
    ],
  ],
];
const routes = sections.flatMap(([, rows]) => rows);

async function capture(browser, origin, fixed, clip) {
  const page = await browser.newPage({
    viewport: desktop,
    colorScheme: 'light',
    reducedMotion: video ? 'no-preference' : 'reduce',
    locale: 'en-US',
    timezoneId: 'UTC',
    serviceWorkers: 'block',
  });
  await page.clock.install({ time: fixed });
  if (!video) await page.clock.setFixedTime(fixed);
  page.setDefaultTimeout(8000);
  const errors = [];
  page.on('pageerror', (err) => errors.push(err.message));
  page.on('response', (res) => {
    if (!res.ok() && res.status() >= 400) errors.push(res.url());
  });
  let fixture, simulatedContacts;
  let tick = 0;
  // A few controls are deliberately unavailable in demo mode. Only this
  // isolated browser receives their synthetic responses, never the station.
  await page.route('**/*', async (route) => {
    const url = new URL(route.request().url());
    if (url.origin !== origin) {
      errors.push('Unexpected external request: ' + url.hostname);
      return route.abort();
    }
    if (url.pathname !== '/dashboard/api') return route.continue();
    const { op } = route.request().postDataJSON();
    if (op === 'adsbfi') {
      assert.equal(fixture, 'network');
      // Use cumulative, per-aircraft counters, just like the real API.
      const time = fixed - (12 - tick) * 5000;
      for (const [i, contact] of simulatedContacts.entries()) {
        contact.messages =
          (contact.messages ?? 10000) +
          Math.round(10 + (i % 7) + 4 * Math.sin(0.8 * tick + i * 0.09));
      }
      tick++;
      return route.fulfill({
        json: {
          status: 'live',
          time,
          serverTime: time,
          contacts: simulatedContacts,
        },
      });
    }
    if (op !== 'state') return route.continue();
    const response = await route.fetch();
    const data = await response.json();
    assert.equal(data.mode, 'demo');
    assert.equal(data.settings.name, 'Northfield');
    if (data.user.role === 'Viewer') {
      assert.equal(data.inventory, undefined);
    } else {
      assert.equal(data.inventory?.source, 'sample');
      assert.deepEqual(
        data.inventory.devices.map((radio) => radio.serial),
        ['DEMO1090', 'DEMO978'],
      );
    }
    if (fixture === 'login' || fixture === 'pair') {
      return route.fulfill({ json: { mode: 'live', setup: fixture === 'pair' } });
    }
    if (fixture === 'project') {
      data.mode = 'project';
      data.community = false;
      data.system = undefined;
      data.settings.name = 'Sample station';
    }
    if (fixture === 'session' || fixture === 'network') {
      data.mode = 'live';
      data.settings.name = 'Northfield · Sample';
      data.revision = 'a'.repeat(64);
      data.session = { others: 1, expires: fixed + 8 * 3600000 };
      if (fixture === 'network') simulatedContacts ??= data.telemetry.contacts.slice(0, 18);
    }
    if (fixture === 'single') {
      for (const name of Object.keys(catalog.feeds)) data.settings[name] = name === 'planefinder';
      delete data.telemetry.unit['docker-opensky'];
      data.telemetry.alerts = [];
    }
    if (fixture === 'quiet') {
      data.telemetry.contacts = [];
      Object.assign(data.telemetry.metrics, {
        aircraft: 0,
        positioned: 0,
        rate: 0,
        messages: 0,
        uncorrected: 0,
        strong: 0,
      });
      for (const key of ['signal', 'peakSignal']) delete data.telemetry.metrics[key];
    }
    return route.fulfill({ response, json: data });
  });

  const button = (name) => page.getByRole('button', { name, exact: true });
  const click = (name) => button(name).click();
  const modal = page.getByRole('dialog').last();
  const go = async (name, variant, viewport = desktop) => {
    // A hash-only navigation reuses the previous route's in-memory snapshot.
    await page.goto('about:blank');
    fixture = variant;
    await page.setViewportSize(viewport);
    await page.goto(origin + '/dashboard/#' + encodeURIComponent(name));
    if (['login', 'pair'].includes(variant)) await page.getByLabel('Username').waitFor();
    else
      await page
        .getByRole('heading', {
          level: 1,
          name: name === 'Overview' ? 'Station overview' : name,
          exact: true,
        })
        .waitFor();
  };
  async function shot(id, title, node, fullPage = !node) {
    const file = 'station-' + id + '.png';
    assert(!images.has(id), 'Repeated gallery image ' + id);
    await page.mouse.move(0, 0);
    if (!node && fullPage) await page.evaluate(() => scrollTo(0, 0));
    await page.evaluate(async () => {
      await document.fonts.ready;
      await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
      await Promise.all([...document.images].map((image) => image.decode()));
    });
    assert(await page.evaluate(() => document.body.scrollWidth <= innerWidth), id + ' overflows');
    const options = { path: join(scratch, file), animations: 'disabled', caret: 'hide' };
    if (node) await node.screenshot(options);
    else await page.screenshot({ ...options, fullPage });
    images.set(id, { file, title });
    console.log('Captured ' + id);
  }
  const dialog = async (id, title, crop = false) => {
    await modal.waitFor();
    await shot(id, title, crop ? modal : undefined, false);
    await page.keyboard.press('Escape');
  };

  if (video) {
    const { walkthrough } = await import('./walkthroughs.mjs');
    await walkthrough(page, go, scratch, clip);
    await page.close();
    assert.deepEqual(errors, []);
    return;
  }

  for (const [route, id, text] of routes) {
    await go(route);
    if (route === 'Overview') {
      const nav = await page.locator('nav button').allTextContents();
      assert.deepEqual(
        nav.map((name) => name.trim()),
        routes.map(([name]) => name),
        'Add any new dashboard section to the gallery.',
      );
    }
    await shot(id, route + ' · ' + text);
  }
  await go('My account');
  await shot('account', 'My account · Flight units, clock, radar and appearance');
  await click('Edit profile');
  await dialog('profile', 'Edit a profile', true);
  await go('My account', 'session');
  await click('Change password');
  await dialog('password', 'Change an account password', true);
  await click('Sign out others');
  await dialog('sessions', 'End other sessions', true);

  await go('Overview');
  await page.emulateMedia({ colorScheme: 'dark' });
  await shot('dark', 'Dark overview');
  await shot('feeder-networks', 'Feeder list and active count', page.locator('.card.networks'));
  await click('View networks');
  await dialog('network-list', 'All enabled networks', true);
  await page.emulateMedia({ colorScheme: 'light' });
  await go('Overview', 'single');
  await shot('feeder-single', 'One feeder', page.locator('.card.networks'));
  await go('Overview');
  await click('Station guide');
  await dialog('guide', 'First-run station guide');
  await click('Search dashboard');
  await page.getByLabel('Search pages and settings').fill('gain');
  await dialog('search', 'Find a setting by name');
  await page.getByRole('button', { name: /^Aircraft activity/ }).click();
  await dialog('traffic', 'Traffic colors');
  await click('1090 MHz reception');
  await dialog('reception', 'Receiver signal and messages');
  await click('Station alerts');
  await dialog('alerts', 'Station alerts');
  await click('Expand radar');
  await button('Exit expanded radar').waitFor();
  await shot('radar', 'Expanded radar and flights', undefined, false);
  await click('Exit expanded radar');
  await click('Flights · Aircraft list');
  await modal.getByLabel('Find aircraft').waitFor();
  await shot('aircraft', 'Searchable aircraft list', undefined, false);
  await click('Aircraft symbols');
  await dialog('symbols', 'Aircraft symbols', true);
  await page.keyboard.press('Escape');
  await go('Overview', 'quiet');
  await click('1090 MHz reception');
  await dialog('no-decodes', 'Receiver with no decodes', true);
  await go('Overview', 'network');
  await click('Radar source · Receiver');
  await shot('radar-source', 'Radar source and location notice', modal);
  await click('Use ADSB.fi');
  await page.locator('.scope[data-source="adsbfi"], [data-source="adsbfi"]').first().waitFor();
  await page.getByText('18 IN RANGE', { exact: false }).first().waitFor();
  for (let i = 0; i < 12; i++) {
    const received = page.waitForResponse(
      (res) =>
        res.url() === origin + '/dashboard/api' && res.request().postDataJSON().op === 'adsbfi',
    );
    await page.clock.fastForward(5000);
    await (await received).finished();
    await page.evaluate(() => new Promise((done) => requestAnimationFrame(done)));
  }
  await page.getByLabel('Inspect estimated ADSB.fi message rate').waitFor();
  assert.equal(tick, 13);
  await shot('adsbfi', 'ADSB.fi source with simulated tracks', page.locator('.primary-grid'));
  await click('About the ADSB.fi estimate');
  await dialog('adsbfi-estimate', 'How the network rate is estimated', true);
  await go('Receiver');
  await click('Location & GPS');
  await shot('location', 'Fallback coordinates and GPS settings');
  await go('Feeders');
  await click('Configure OpenSky Network');
  await dialog('feeder-settings', 'Provider settings and missing credential', true);
  await go('Updates');
  await click('Image versions');
  await shot('images', 'Container versions and digests');
  await go('Applications');
  await click('Available');
  await shot('catalog', 'Available applications');
  await click('Set up acarsdec');
  await dialog('app-setup', 'Radio assignment and dependencies', true);
  await go('Users');
  await click('Invite user');
  await dialog('invite', 'Create a user invitation', true);
  await click('Manage Taylor Reed');
  await dialog('roles', 'Manage an operator', true);
  await go('Notifications');
  await click('Test alert');
  await click('Simulate alert');
  await page.locator('.toast').filter({ hasText: 'Test alert simulated' }).waitFor();
  await shot('toast', 'Test alert and confirmation', undefined, false);
  await click('Station alerts');
  await click('Recent notices');
  await dialog('notices', 'Notice history and clearing controls', true);
  await go('Backups');
  await click('Back up now');
  await dialog('backup-review', 'Confirm a backup', true);
  await go('Setup', 'project');
  await shot('project', 'Local project setup');
  await click('Create an independent station');
  await dialog('new', 'New station settings', true);
  await go('Overview', 'login');
  await shot('login', 'Station sign-in');
  await click('I have an invitation');
  await shot('register', 'Redeem an invitation');
  await go('Overview', 'pair');
  await shot('pair', 'Pair the first account');

  await go('Overview', undefined, phone);
  await shot('mobile', 'Phone overview');
  await shot('phone-light', 'Phone radar in light mode', undefined, false);
  await page.emulateMedia({ colorScheme: 'dark' });
  await shot('phone-dark', 'Phone radar in dark mode', undefined, false);
  await page.emulateMedia({ colorScheme: 'light' });
  await click('Menu');
  await dialog('menu', 'Mobile navigation');
  await go('Applications', undefined, phone);
  await click('Available');
  await shot('catalog-mobile', 'Application catalog on a phone', undefined, false);
  await go('GPS', undefined, phone);
  await click('Use GPS fix');
  await dialog('gps-review', 'Review a simulated GPS fix');
  await go('Receiver');
  await page.locator('#edit-range').fill('240');
  const nav = (name) => page.locator('nav').getByRole('button', { name, exact: true }).click();
  await nav('Secrets');
  await page.locator('#sec-adsb_opensky_serial').fill('sample');
  await nav('Changes');
  await shot('draft', 'Pending changes and a masked credential');
  await click('Review changes');
  await modal.waitFor();
  await shot('review', 'Review changes', undefined, false);
  await click('Build configuration');
  await button('Start test').waitFor();
  await shot('ready', 'Review the build before starting a trial', undefined, false);
  await click('Start test');
  await button('Confirm and keep').waitFor();
  await shot('testing', 'Five-minute trial and automatic rollback', undefined, false);
  await page.setViewportSize(phone);
  await shot('confirm', 'Confirm from a phone', undefined, false);
  await click('Roll back now');
  await button('Roll back').waitFor();
  await shot('rollback', 'Roll back a trial', undefined, false);
  await click('Roll back');
  await page.locator('.toast').filter({ hasText: 'Previous configuration restored' }).waitFor();
  await go('Overview');
  const role = async (name) => {
    const select = page.getByRole('combobox', { name: 'Demo role' });
    await select.click();
    await page.getByRole('option', { name, exact: true }).click();
    await select.filter({ hasText: name }).waitFor();
  };
  await role('Viewer');
  await shot('viewer', 'Read-only station overview');
  await role('Operator');
  await nav('Receiver');
  await page.locator('#edit-range').fill('250');
  await nav('Changes');
  await click('Review changes');
  await button('Submit proposal').waitFor();
  await shot('operator', 'Operator proposal', undefined, false);
  await click('Submit proposal');
  await page.getByText(/Proposal sent/).waitFor();
  await role('Admin');
  await nav('Changes');
  await button('Load for review').waitFor();
  await shot('proposal', 'Administrator proposal queue');
  await click('Load for review');
  await button('Build configuration').waitFor();
  await shot('proposal-review', 'Compare the proposal with the running station', undefined, false);
  assert.deepEqual(errors, []);
}

// Keep images grouped by task. An unlisted capture, missing file or new page
// must be addressed before the published index can pass the gallery check.
function gallery() {
  const groups = [
    [
      'Station',
      ['light', 'dark', 'receivers', 'gps', 'feeders', 'secrets', 'services', 'location'],
    ],
    ['Operations', sections[1][1].map(([, id]) => id)],
    ['Administration', [...sections[2][1].map(([, id]) => id), 'account', 'profile']],
    ['First visit', ['project', 'new', 'pair', 'login', 'register', 'guide']],
    [
      'Radar and reception',
      [
        'radar',
        'aircraft',
        'traffic',
        'reception',
        'symbols',
        'no-decodes',
        'radar-source',
        'adsbfi-estimate',
        'adsbfi',
        'search',
      ],
    ],
    [
      'Networks and tools',
      [
        'feeder-networks',
        'feeder-single',
        'network-list',
        'catalog',
        'app-setup',
        'feeder-settings',
        'images',
        'catalog-mobile',
        'alerts',
        'toast',
        'backup-review',
        'notices',
      ],
    ],
    [
      'Accounts',
      [
        'invite',
        'roles',
        'password',
        'sessions',
        'viewer',
        'operator',
        'proposal',
        'proposal-review',
      ],
    ],
    ['Apply and recover', ['draft', 'review', 'ready', 'testing', 'confirm', 'rollback']],
    ['Mobile', ['phone-light', 'phone-dark', 'menu', 'gps-review', 'mobile']],
  ];
  const pending = new Set(images.keys());
  const lines = [
    '<!-- Generated by web/station-dashboard/scripts/screenshots.mjs -->',
    '[ADSB-NIX](../README.md) / [Dashboard guide](STATION_DASHBOARD.md) / Gallery',
    '',
    '# Dashboard gallery',
    '',
    'Open an image for the full-size capture. These ' +
      images.size +
      ' views cover all ' +
      routes.length +
      ' sidebar pages, My account and their main interactions.',
    '',
    '**Northfield is fictional.** A missing OpenSky credential illustrates how a failure travels from Overview to the change review. All radios, GPS readings, flights, accounts and NixOS generations are simulated. The sign-in, project, session and ADSB.fi views use additional local responses. No station or external service is contacted.',
    '',
    '[Watch the station walkthrough](screenshots/station-traffic.mp4) · [Tour account preferences](screenshots/station-preferences.mp4)',
    '',
    groups
      .map(([name]) => '[' + name + '](#' + name.toLowerCase().replaceAll(' ', '-') + ')')
      .join(' · '),
    '',
  ];
  function tile(id, width = 50, rows = 1) {
    assert(pending.delete(id), 'Unknown or repeated image ' + id);
    const { title, file } = images.get(id);
    const url = 'screenshots/' + file;
    const label = title.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');
    const span = rows > 1 ? ' rowspan="' + rows + '"' : '';
    return (
      '    <td valign="top" width="' +
      width +
      '%"' +
      span +
      '><a href="' +
      url +
      '"><img src="' +
      url +
      '" alt="' +
      label +
      '" width="100%"><br>' +
      label +
      '</a></td>'
    );
  }
  for (const [name, ids] of groups) {
    lines.push('## ' + name, '', '<table>');
    if (name === 'Mobile') {
      // One full-page capture sits beside two rows of phone-sized views.
      const [light, dark, menu, gps, full] = ids;
      lines.push(
        '  <tr>',
        tile(light, 33),
        tile(dark, 33),
        tile(full, 34, 2),
        '  </tr>',
        '  <tr>',
        tile(menu, 33),
        tile(gps, 33),
        '  </tr>',
      );
    } else {
      for (let i = 0; i < ids.length; i += 2)
        lines.push('  <tr>', tile(ids[i]), tile(ids[i + 1]), '  </tr>');
    }
    lines.push('</table>', '');
  }
  assert.deepEqual([...pending], [], 'Add the new pictures to the gallery.');
  lines.push(
    '[Back to the top](#dashboard-gallery) · [Reproduce these views](../CONTRIBUTING.md#dashboard-gallery)',
    '',
  );
  return lines.join('\n');
}

async function publish() {
  const destination = join(docs, 'screenshots');
  const index = join(docs, 'GALLERY.md');
  const contents = gallery();
  const files = [...images.values()].map(({ file }) => file).sort();
  const onDisk = (await readdir(destination)).filter((file) => file.endsWith('.png')).sort();
  assert.deepEqual(
    onDisk.filter((f) => !files.includes(f)),
    [],
    'Remove obsolete captures after reviewing them.',
  );
  if (check) {
    assert.deepEqual(onDisk, files, 'Run npm run screenshots to refresh the gallery.');
    assert.equal(
      await readFile(index, 'utf8'),
      contents,
      'Refresh docs/GALLERY.md with npm run screenshots.',
    );
    console.log(images.size + ' sample views and gallery links verified.');
    return;
  }
  for (const file of files) await copyFile(join(scratch, file), join(destination, file));
  await writeFile(index, contents);
  console.log(images.size + ' simulated screenshots and gallery saved.');
}

let browser;
try {
  const [server] = await Promise.race([
    once(child, 'message'),
    once(child, 'exit').then(() => {
      throw new Error('Gallery server exited before startup');
    }),
  ]);
  browser = await chromium.launch({
    executablePath:
      process.env.CHROMIUM_PATH ||
      (existsSync('/usr/bin/chromium') ? '/usr/bin/chromium' : undefined),
  });
  const clips = ['preferences', 'traffic'];
  if (video) {
    // One isolated context per tour keeps the user's display settings independent.
    await Promise.all(clips.map((clip) => capture(browser, server.origin, server.fixed, clip)));
  } else await capture(browser, server.origin, server.fixed);
  if (!check) await mkdir(join(docs, 'screenshots'), { recursive: true });
  if (video) {
    for (const clip of ['station-traffic.mp4', 'station-preferences.mp4'])
      await copyFile(join(scratch, clip), join(docs, 'screenshots', clip));
  } else await publish();
} finally {
  if (child.connected) child.disconnect();
  await browser?.close();
  await rm(scratch, { recursive: true, force: true });
}
