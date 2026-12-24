import { expect, test, type Page } from '@playwright/test';
import { createServer, type AddressInfo, type Socket } from 'node:net';
import { spawn } from 'node:child_process';
import { once } from 'node:events';

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
const field = (page: Page, key: string) => page.locator('#sec-adsb_location_' + key);

test('GPS review stages the shared encrypted location and preserves unrelated drafts', async ({
  page,
}) => {
  await page.goto('./#Receiver');
  await page.locator('#edit-name').fill('Coastal receiver');
  await button(page, 'Location & GPS').click();
  await field(page, 'longitude').fill('25');
  await field(page, 'altitude_meters').fill('78');
  await button(page, 'Open GPS').click();
  await expect(page.locator('h1')).toHaveText('GPS');
  await expect(page.getByRole('img', { name: /Sky view of 11/ })).toBeVisible();
  await expect(page.getByRole('region', { name: 'Satellite signals' })).toHaveAttribute(
    'tabindex',
    '0',
  );
  await expect(page.locator('main')).not.toContainText('40.641311');
  await button(page, 'Show coordinates').click();
  await expect(page.locator('main')).toContainText('40.641311');
  await button(page, 'Hide coordinates').click();
  await button(page, 'Use GPS fix').click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('replace pending location edits');
  await expect(page.getByRole('switch', { name: 'Update antenna altitude' })).toHaveAttribute(
    'aria-checked',
    'false',
  );
  await button(page, 'Cancel').click();
  await button(page, 'Location settings').click();
  await expect(field(page, 'longitude')).toHaveValue('25');
  await button(page, 'Open GPS').click();
  await button(page, 'Use GPS fix').click();
  await button(page, 'Add to draft').click();
  await expect(dialog).toHaveCount(0);
  await button(page, 'Location settings').click();
  await expect(field(page, 'latitude')).toHaveValue('40.641311');
  await expect(field(page, 'longitude')).toHaveValue('-73.778139');
  await expect(field(page, 'altitude_meters')).toHaveValue('78');
  await expect(field(page, 'latitude')).toHaveAttribute('type', 'password');
  await button(page, 'Radios').click();
  await expect(page.locator('#edit-name')).toHaveValue('Coastal receiver');
  await button(page, 'GPS').click();
  await page.locator('#edit-distance').fill('133');
  await button(page, 'Use GPS fix').click();
  await page.getByRole('switch', { name: 'Update antenna altitude' }).click();
  const offset = page.getByLabel('Height offset (m)');
  await offset.fill('9123');
  await expect(button(page, 'Add to draft')).toBeDisabled();
  await offset.fill('10.5');
  await expect(dialog).toContainText('14.7 m');
  await button(page, 'Add to draft').click();
  await button(page, 'Location settings').click();
  await expect(page.locator('#edit-distance')).toHaveValue('133');
  await expect(field(page, 'altitude_meters')).toHaveValue('14.7');
  await button(page, 'Review changes').click();
  await expect(dialog).toContainText('Latitude');
  await expect(dialog).not.toContainText('40.641311');
  expect(await page.evaluate(() => JSON.stringify([localStorage, sessionStorage]))).not.toContain(
    '40.641311',
  );
});

test('GPS respects role boundaries and fits a phone in dark mode', async ({ page }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.setViewportSize({ width: 340, height: 640 });
  await page.goto('./#GPS');
  await button(page, 'Use GPS fix').click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  expect(await dialog.evaluate((n) => n.scrollWidth <= n.clientWidth)).toBe(true);
  await page.keyboard.press('Escape');
  expect(await page.evaluate(() => document.body.scrollWidth <= innerWidth)).toBe(true);
  await page.setViewportSize({ width: 1200, height: 840 });
  const choose = async (role: string) => {
    await page.getByRole('combobox', { name: 'Demo role' }).click();
    await page.getByRole('option', { name: new RegExp('^' + role) }).click();
  };
  await choose('Operator');
  await button(page, 'GPS').click();
  await expect(
    page.getByText('Only administrators can see or update the station coordinates.'),
  ).toBeVisible();
  await expect(button(page, 'Use GPS fix')).toHaveCount(0);
  await expect(button(page, 'Show coordinates')).toHaveCount(0);
  await choose('Viewer');
  await expect(page.locator('h1')).toHaveText('Station overview');
  await expect(button(page, 'GPS')).toHaveCount(0);
});

// Exercise the real adapter, Python watch and EventSource using a loopback GPSD
// fixture. No USB access, pairing data or production secrets are needed.
test('GPSD recovers from loss, expires old fixes and stops on navigation', async ({
  page,
  request,
}) => {
  const sessions = new Set<Socket>();
  let mode = 1;
  let expired = false;
  const gpsd = createServer((socket) => {
    socket.on('error', () => socket.destroy());
    socket.once('data', (watch) => {
      if (watch.toString().trim() !== '?WATCH={"enable":true,"json":true,"nmea":true};')
        return socket.destroy();
      sessions.add(socket);
      const send = () => {
        const device = '/dev/gps0';
        socket.write(
          JSON.stringify({
            class: 'TPV',
            device,
            mode,
            time: new Date(Date.now() - (expired ? 60000 : 0)).toISOString(),
            lat: 0,
            lon: -1,
            altMSL: 0,
            altHAE: 100,
          }) + '\n',
        );
        socket.write(JSON.stringify({ class: 'SKY', device, uSat: 4, nSat: 7, hdop: 1.2 }) + '\n');
      };
      send();
      const timer = setInterval(send, 300);
      socket.once('close', () => {
        clearInterval(timer);
        sessions.delete(socket);
      });
    });
  });
  gpsd.listen(0, '127.0.0.1');
  await once(gpsd, 'listening');
  const origin = 'http://127.0.0.1:4199';
  const url = origin + '/dashboard/';
  const server = spawn(process.execPath, ['tests/serve.mjs', 'project'], {
    env: {
      ...process.env,
      PORT: '4199',
      ADSB_GPSD_PORT: String((gpsd.address() as AddressInfo).port),
    },
    stdio: ['ignore', 'ignore', 'inherit'],
  });
  try {
    await expect
      .poll(() =>
        request.get(url).then(
          (r) => r.ok(),
          () => false,
        ),
      )
      .toBe(true);
    const headers = { Accept: 'text/event-stream' };
    expect((await request.get(url + 'gps', { headers })).status()).toBe(401);
    expect(
      (
        await request.get(url + 'gps', { headers: { ...headers, Origin: 'https://example.org' } })
      ).status(),
    ).toBe(403);
    await page.goto(url);
    await page.getByLabel('Username').fill('tester');
    await page.getByLabel('Password').fill('test-fixture-password');
    await page.getByLabel('One-time code').fill('test-fixture-code');
    await button(page, 'Create account').click();
    await button(page, 'Next').click();
    await button(page, 'Open Location & GPS').click();
    await button(page, 'Open GPS').click();
    const state = page.locator('main [role=status]');
    await expect(state).toHaveText('Searching for a fix');
    await expect(button(page, 'Use GPS fix')).toBeDisabled();
    mode = 2;
    await expect(state).toHaveText('2D fix');
    await button(page, 'Show coordinates').click();
    await expect(page.locator('main')).toContainText('0.000000°');
    await expect(page.locator('main')).toContainText('-1.000000°');
    await expect(page.locator('main')).not.toContainText('0 ft');
    mode = 3;
    await expect(state).toHaveText('3D fix');
    await expect(page.locator('main')).toContainText('0 ft');
    // This project fixture has no age key. A good fix alone cannot unlock it.
    await expect(button(page, 'Use GPS fix')).toBeDisabled();
    expired = true;
    await expect(state).toHaveText('Check GPS time');
    await expect(button(page, 'Show coordinates')).toHaveCount(0);
    await expect(page.locator('main')).not.toContainText('-1.000000°');
    expired = false;
    await expect(state).toHaveText('3D fix');
    await expect(button(page, 'Show coordinates')).toBeVisible();
    for (const s of sessions) s.destroy();
    await expect(state).toHaveText(/GPSD offline|No GPS detected/);
    await expect(state).toHaveText('3D fix', { timeout: 6500 });
    await button(page, 'Overview').click();
    await expect.poll(() => sessions.size, { timeout: 6500 }).toBe(0);
  } finally {
    server.kill();
    gpsd.close();
    for (const s of sessions) s.destroy();
  }
});
