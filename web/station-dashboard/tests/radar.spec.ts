import { expect, test } from '@playwright/test';
import { spawn } from 'node:child_process';
import { mkdtempSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

test('a real readsb file stream follows flights independently of settings and revokes access', async ({
  page,
  request,
}) => {
  // Exercise adapter-node, the Python reader and EventSource together. A synthetic
  // decoder directory keeps the workstation's radios and credentials out of this test.
  const directory = mkdtempSync(join(tmpdir(), 'station-decoder-'));
  const origin = 'http://127.0.0.1:4196';
  const url = origin + '/dashboard/';
  const write = (name: string, data: object) => {
    const path = join(directory, name + '.json');
    writeFileSync(path + '.next', JSON.stringify(data));
    renameSync(path + '.next', path);
  };
  const target = {
    hex: 'abcd12',
    flight: 'TEST123 ',
    lat: 41,
    lon: -74,
    alt_baro: 10000,
    track: 275,
    category: 'A3',
    t: 'B738',
    messages: 9864,
    gs: 420,
    seen_pos: 0.1,
  };
  let rows: object[] = [target, { hex: 'aabbcc' }];
  let mode = 'live';
  let local = {
    samples_processed: 144000000,
    accepted: [96, 4],
    signal: -21.5,
    noise: -35.3,
    peak_signal: -2.5,
    strong_signals: 3,
  };
  write('receiver', { lat: 40, lon: -74 });
  function produce() {
    const now = Date.now() / 1000;
    write('stats', {
      gain_db: 42,
      aircraft_with_pos: 30,
      aircraft_without_pos: 80,
      last1min: {
        start: now - 60,
        end: now,
        messages_valid: 120,
        local,
      },
    });
    if (mode === 'frozen') return;
    write('aircraft', mode === 'unavailable' ? {} : { now, aircraft: rows });
  }
  produce();
  const timer = setInterval(produce, 200);
  const server = spawn(process.execPath, ['tests/serve.mjs', 'project', directory], {
    env: { ...process.env, PORT: '4196', ADSB_FRAME_SECONDS: '0.2' },
    stdio: ['ignore', 'ignore', 'inherit'],
  });
  try {
    await expect
      .poll(async () =>
        request.get(url).then(
          (r) => r.ok(),
          () => false,
        ),
      )
      .toBe(true);
    const headers = { Accept: 'text/event-stream' };
    expect((await request.get(url + 'radar', { headers })).status()).toBe(401);
    expect(
      (
        await request.get(url + 'radar', {
          headers: { ...headers, Origin: 'https://other.invalid' },
        })
      ).status(),
    ).toBe(403);
    const button = (name: string) => page.getByRole('button', { name, exact: true });
    let snapshots = 0;
    page.on('request', (req) => {
      if (req.url() === url + 'api' && req.postDataJSON().op === 'state') snapshots++;
    });
    await page.goto(url);
    await page.getByLabel('Username').fill('tester');
    await page.getByLabel('Password').fill('test-fixture-password');
    await page.getByLabel('One-time code').fill('test-fixture-code');
    await button('Create account').click();
    await button('Next').click();
    await button('Open Location & GPS').click();
    await expect(button('Location & GPS')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.locator('#sec-adsb_location_latitude')).toBeVisible();
    await button('Radios').click();
    await page.locator('#edit-range').fill('245');
    await button('Overview').click();
    const clock = page.locator('.legend[data-source=live] time');
    const dashboard = page.locator('.dashboard');
    await expect(clock).toBeVisible();
    const indicator = button('1090 MHz reception');
    await expect(indicator).toHaveText('Good signal');
    const first = await clock.getAttribute('datetime');
    const count = snapshots;
    await expect(page.locator('.indicators strong')).toHaveText(['2', '1', '42']);
    await expect(page.locator('.aircraft.active')).toHaveAccessibleName('Inspect TEST123');
    await expect(page.locator('.readout')).toContainText('10,000 ft');
    const symbol = page.locator('.aircraft.active .aircraft-icon');
    await expect(symbol).toHaveAttribute('data-shape', 'jet');
    await expect(symbol).toHaveAttribute('data-direction', '275');
    await expect(page.locator('.readout')).toContainText('B738');
    target.alt_baro = 11100;
    target.lat = 41.15;
    await expect(page.locator('.readout')).toContainText('11,100 ft');
    await expect(clock).not.toHaveAttribute('datetime', first!);
    await expect(page.locator('.gridlines polyline')).toHaveCount(1);
    await expect(page.locator('.sweep')).toHaveCount(0);
    expect(snapshots).toBe(count);
    // Opening a second subscription works without interrupting the first.
    const sample = await page.evaluate(
      () =>
        new Promise<string>((resolve, reject) => {
          const stream = new EventSource('/dashboard/radar');
          stream.addEventListener('frame', (event) => {
            stream.close();
            resolve((event as MessageEvent).data);
          });
          stream.onerror = () => {
            stream.close();
            reject(new Error('No frame'));
          };
        }),
    );
    expect(sample).not.toMatch(/"(lat|lon|receiver|serial|settings|keys)"/);
    expect(JSON.parse(sample)).toMatchObject({
      status: 'live',
      located: true,
      contacts: [{ id: 'ABCD12', call: 'TEST123', bearing: 0, alt: 11100 }],
      metrics: { aircraft: 2, positioned: 1, rate: 2, messages: 100 },
    });
    expect(JSON.parse(sample).contacts[0]).not.toHaveProperty('messages');
    rows = [{ ...target, category: 'A7', t: 'R44', track: null, true_heading: 0 }];
    await expect(symbol).toHaveAttribute('data-shape', 'rotor');
    await expect(symbol).toHaveAttribute('data-direction', '0');
    rows = [{ ...target, t: 'C172', category: 'A0', track: null }];
    await expect(symbol).toHaveAttribute('data-shape', 'light');
    await expect(symbol).toHaveAttribute('data-direction', 'unknown');
    await expect(page.locator('.aircraft.active')).toHaveAccessibleDescription(/Direction unknown/);
    await expect(page.locator('.sweep')).toHaveCount(0);
    rows = [target, { hex: 'aabbcc' }];
    await indicator.click();
    const diagnostic = page.getByRole('dialog', { name: '1090 MHz reception' });
    await expect(diagnostic).toContainText('13.8 dB');
    local = { ...local, signal: -31.5 };
    await expect(indicator).toHaveText('Weak signal');
    await expect(diagnostic).toContainText('3.8 dB');
    // A busy network feed cannot turn zero local decodes into a good signal.
    local = { ...local, accepted: [0, 0], strong_signals: 0 };
    await expect(diagnostic).toContainText('No decodes');
    await expect(diagnostic).not.toContainText('-31.5 dBFS');
    await page.keyboard.press('Escape');
    await expect(indicator).toHaveText('No decodes');
    rows = [];
    await expect(dashboard).toHaveAttribute('data-traffic', 'Quiet');
    await expect(page.getByText('Waiting for aircraft')).toBeVisible();
    await button('Expand radar').click();
    const expanded = page.getByRole('dialog', { name: 'Expanded radar' });
    await expect(expanded.locator('.empty-scope')).toBeVisible();
    await expect(page.locator('.sweep')).toHaveCount(0);
    rows = [target];
    await expect(expanded.locator('.aircraft')).toHaveCount(1);
    await expect(expanded.locator('.sweep')).toHaveCSS('animation-name', /scan/);
    await expect(page.locator('.sweep')).toHaveCount(1);
    await button('Exit expanded radar').click();
    await expect(page.locator('.sweep')).toHaveCount(0);
    mode = 'frozen';
    await expect(dashboard).toHaveAttribute('data-traffic', 'Unavailable', { timeout: 8500 });
    await expect(page.locator('.aircraft')).toHaveCount(0);
    await expect(indicator).toHaveText('RX offline');
    await expect(page.locator('.indicators strong').first()).toHaveText('—');
    mode = 'unavailable';
    await expect(page.getByText('readsb unavailable')).toBeVisible();
    mode = 'live';
    await expect(clock).toBeVisible();
    await expect(indicator).toHaveText('No decodes');
    await expect(page.locator('.sweep')).toHaveCount(0);
    await button('50 nautical miles').click();
    await button('15m').click();
    await button('Refresh').click();
    await expect(button('Refresh')).toBeEnabled();
    await expect(button('50 nautical miles')).toHaveAttribute('aria-pressed', 'true');
    await expect(button('15m')).toHaveAttribute('aria-pressed', 'true');
    await button('Receiver').click();
    await expect(page.locator('#edit-range')).toHaveValue('245');
    await button('Overview').click();
    // A proposal in a second account reaches the first tab without a reload.
    const apiHeaders = { 'X-Dashboard': '1', Origin: origin };
    const invite = await page.request.post(url + 'api', {
      headers: apiHeaders,
      data: { op: 'invite', role: 'Operator' },
    });
    expect(invite.ok()).toBe(true);
    const operator = await page.context().browser()!.newPage();
    try {
      await operator.goto(url);
      await operator.getByRole('button', { name: 'I have an invitation' }).click();
      await operator.getByLabel('Username').fill('proposer');
      await operator.getByLabel('Password').fill('test-fixture-password');
      await operator.getByLabel('One-time code').fill((await invite.json()).code);
      await operator.getByRole('button', { name: 'Create account' }).click();
      await expect(operator.getByRole('dialog')).toContainText('1 of 3');
      await operator.getByRole('button', { name: 'Skip guide' }).click();
      await expect(operator.locator('nav')).not.toContainText('Secrets');
      await button('Changes').click();
      const state = await (
        await operator.request.post(url + 'api', {
          headers: apiHeaders,
          data: { op: 'state' },
        })
      ).json();
      const result = await operator.request.post(url + 'api', {
        headers: apiHeaders,
        data: {
          op: 'propose',
          revision: state.revision,
          settings: { ...state.settings, range: 211 },
        },
      });
      expect(result.ok()).toBe(true);
      await expect(page.getByRole('heading', { name: /Proposal #.*proposer/ })).toBeVisible({
        timeout: 4000,
      });
      await button('Receiver').click();
      await expect(page.locator('#edit-range')).toHaveValue('245');
    } finally {
      await operator.context().close();
    }
    const logout = await page.request.post(url + 'api', {
      headers: { 'X-Dashboard': '1', Origin: origin },
      data: { op: 'logout' },
    });
    expect(logout.status()).toBe(200);
    await expect(page.getByRole('heading', { name: 'Project sign-in' })).toBeVisible();
    await expect(dashboard).toHaveCount(0);
  } finally {
    clearInterval(timer);
    server.kill();
    rmSync(directory, { recursive: true, force: true });
  }
});
