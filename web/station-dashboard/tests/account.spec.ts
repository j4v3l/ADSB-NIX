import { expect, test, type Page } from '@playwright/test';
import { spawn } from 'node:child_process';
import { defaults, displayUnits, validPreferences } from '../src/lib/preferences';

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
async function select(page: Page, label: string, name: string) {
  await page.getByRole('combobox', { name: label }).click();
  await page.getByRole('option', { name, exact: true }).click();
}

test('flight measurements convert consistently and accept only defined preferences', () => {
  const metric = displayUnits('metric');
  expect(metric.range(100)).toBe('185.2 km');
  expect(metric.altitude(10000)).toBe('3,048 m');
  expect(metric.speed(400)).toBe('741 km/h');
  const us = displayUnits('us');
  expect(us.altitude(10000)).toBe('10,000 ft');
  expect(us.range(100)).toBe('115.1 mi');
  expect(us.speed(400)).toBe('460 mph');
  expect(us.altitude(null)).toBe('—');
  expect(metric.speed(null)).toBe('—');
  expect(validPreferences(defaults)).toBe(true);
  for (const patch of [
    null,
    [],
    { units: 'feet' },
    { range: 500 },
    { history: '15' },
    { displayName: 'x\ny' },
    { displayName: 'x'.repeat(41) },
    { reduceMotion: 'false' },
    { clock: 'server' },
    { role: 'Admin' },
  ])
    expect(validPreferences(patch)).toBe(false);
});

test('personal radar defaults work on the scope, flight list and timeline without disturbing a draft', async ({
  page,
}) => {
  await page.goto('./#Receiver');
  await page.locator('#edit-range').fill('237');
  await button(page, 'My account').click();
  await expect(page.locator('h1')).toHaveText('My account');
  await expect(button(page, 'Change password')).toHaveCount(0);
  await select(page, 'Flight units', 'Metric');
  await button(page, '400 km').click();
  await button(page, '15 min').click();
  await button(page, 'Local time').click();
  const motion = page.getByRole('switch', { name: 'Reduce motion' });
  await motion.click();
  await expect(motion).toBeChecked();
  await expect(page.locator('header time')).toContainText('local');
  await expect(page.locator('.dashboard')).toHaveCSS('transition-duration', '0s');
  await select(page, 'Color scheme', 'Dark');
  await expect(button(page, 'Dark')).toHaveAttribute('aria-pressed', 'true');
  await page.getByRole('switch', { name: 'Show pop-up notifications' }).click();
  await button(page, 'Edit profile').click();
  await page.getByLabel('Display name').fill('  Tower desk  ');
  await button(page, 'Save name').click();
  await expect(button(page, 'My account')).toContainText('Tower desk');
  await expect(page.locator('.toast')).toHaveCount(0);
  await button(page, 'Recent notices').click();
  await expect(page.getByRole('dialog')).toContainText('Display name saved.');
  await page.keyboard.press('Escape');
  await button(page, 'Receiver').click();
  await expect(page.locator('#edit-range')).toHaveValue('237');
  await button(page, 'Overview').click();
  await expect(button(page, '400 kilometers')).toHaveAttribute('aria-pressed', 'true');
  await expect(button(page, '15m')).toHaveAttribute('aria-pressed', 'true');
  await expect(page.locator('.readout')).toContainText('km/h');
  await expect(page.locator('.readout')).toContainText(' km');
  await expect(page.getByRole('slider')).toHaveAttribute('aria-valuetext', /local ·/);
  await button(page, 'Flights · Aircraft list').click();
  await expect(page.locator('.flights .selected')).toContainText('km/h');
  await page.keyboard.press('Escape');
  await button(page, '100 kilometers').click();
  await button(page, '30m').click();
  await button(page, 'Refresh').click();
  await expect(button(page, 'Refresh')).toBeEnabled();
  await expect(button(page, '100 kilometers')).toHaveAttribute('aria-pressed', 'true');
  await expect(button(page, '30m')).toHaveAttribute('aria-pressed', 'true');
  await page.reload();
  await expect(button(page, '400 kilometers')).toHaveAttribute('aria-pressed', 'true');
  await expect(button(page, '15m')).toHaveAttribute('aria-pressed', 'true');
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await page.keyboard.press('Control+k');
  const search = page.getByRole('combobox', { name: 'Search pages and settings' });
  await search.fill('preferences');
  await search.press('Enter');
  await button(page, 'Reset preferences').click();
  await page.getByRole('dialog').getByRole('button', { name: 'Reset preferences' }).click();
  await expect(motion).not.toBeChecked();
  await expect(page.getByRole('combobox', { name: 'Flight units' })).toHaveText('Aviation');
  await expect(button(page, 'My account')).toContainText('Tower desk');
  await expect(button(page, 'Dark')).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('switch', { name: 'Show pop-up notifications' })).not.toBeChecked();
});

test('the profile is reachable with a collapsed sidebar and through the phone drawer for every role', async ({
  page,
}) => {
  await page.goto('./');
  await button(page, 'Collapse sidebar').click();
  await button(page, 'My account').press('Enter');
  await expect(button(page, 'My account')).toHaveAttribute('aria-current', 'page');
  await select(page, 'Flight units', 'US customary');
  await button(page, 'Expand sidebar').click();
  await page.setViewportSize({ width: 320, height: 575 });
  for (const role of ['Viewer', 'Operator', 'Admin']) {
    await button(page, 'Menu').click();
    await select(page, 'Demo role', role);
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await button(page, 'Menu').click();
    await button(page, 'My account').click();
    await expect(page.locator('main h1')).toHaveText('My account');
    await expect(page.getByRole('combobox', { name: 'Flight units' })).toHaveText(
      role === 'Admin' ? 'US customary' : 'Aviation',
    );
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await button(page, 'Edit profile').click();
    await expect(page.getByLabel('Display name')).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(button(page, 'Edit profile')).toBeFocused();
  }
});

test('paired users keep separate preferences and can revoke sessions or change a password', async ({
  page,
  browser,
  request,
}) => {
  const origin = 'http://127.0.0.1:4197';
  const url = origin + '/dashboard/';
  const server = spawn(process.execPath, ['tests/serve.mjs', 'project'], {
    env: { ...process.env, PORT: '4197', ADSB_READSB_DIR: '' },
    stdio: ['ignore', 'ignore', 'inherit'],
  });
  const viewer = await browser.newPage();
  const second = await browser.newPage();
  const api = (p: Page, data: object) =>
    p.request.post(url + 'api', { headers: { Origin: origin, 'X-Dashboard': '1' }, data });
  const state = async (p: Page) => (await api(p, { op: 'state' })).json();
  const password = 'test-fixture-password';
  const next = 'second-test-fixture-password';
  const login = (p: Page, name: string, code = '', entry = password) =>
    api(p, { op: 'login', name, password: entry, code });
  try {
    await expect
      .poll(async () =>
        request.get(url).then(
          (r) => r.ok(),
          () => false,
        ),
      )
      .toBe(true);
    expect(
      (await api(page, { op: 'preferences', account: 'guest', patch: { units: 'us' } })).status(),
    ).toBe(401);
    expect((await login(page, 'operator1', 'test-fixture-code')).ok()).toBe(true);
    const invite = await (await api(page, { op: 'invite', role: 'Viewer' })).json();
    expect((await login(viewer, 'guest', invite.code)).ok()).toBe(true);
    expect((await login(second, 'guest')).ok()).toBe(true);
    const before = await state(page);
    await api(viewer, { op: 'finishGuide' });
    await viewer.goto(url + '#My%20account');
    const session = viewer.getByText('1 signed in');
    await expect(session).toBeVisible();
    await select(viewer, 'Flight units', 'Metric');
    await expect(viewer.getByRole('combobox', { name: 'Flight units' })).toHaveText('Metric');
    expect((await state(second)).preferences.units).toBe('metric');
    await api(second, { op: 'preferences', account: 'guest', patch: { range: 'far' } });
    await button(viewer, '30 min').press('Enter');
    await expect(button(viewer, '400 km')).toHaveAttribute('aria-pressed', 'true');
    await expect(button(viewer, '30 min')).toBeFocused();
    await viewer.reload();
    await expect(button(viewer, '30 min')).toHaveAttribute('aria-pressed', 'true');
    await expect(button(viewer, 'Review changes')).toHaveCount(0);
    expect((await state(page)).preferences).toEqual(defaults);
    expect(
      (
        await api(viewer, { op: 'preferences', account: 'operator1', patch: { clock: 'local' } })
      ).status(),
    ).toBe(409);
    expect(
      (
        await api(viewer, { op: 'preferences', account: 'guest', patch: { role: 'Admin' } })
      ).status(),
    ).toBe(400);
    expect((await api(viewer, { op: 'signOutOthers', account: 'operator1' })).status()).toBe(409);
    expect((await api(viewer, { op: 'manage', role: 'Admin', name: 'guest' })).status()).toBe(403);
    await button(viewer, 'Sign out others').click();
    const dialog = viewer.getByRole('dialog');
    await dialog.getByRole('button', { name: 'Sign out others' }).click();
    await expect(dialog).toHaveCount(0);
    expect((await state(second)).user).toBeUndefined();
    expect((await state(page)).user.role).toBe('Admin');
    await expect(button(viewer, 'Sign out others')).toBeDisabled();
    expect((await login(second, 'guest')).ok()).toBe(true);
    const original = await viewer.context().cookies(url);
    await button(viewer, 'Change password').click();
    await viewer.getByLabel('Current password').fill('incorrect-test-password');
    await viewer.getByLabel('New password', { exact: true }).fill(next);
    await viewer.getByLabel('Confirm new password').fill('different-test-password');
    await button(viewer, 'Update password').click();
    await expect(dialog.getByRole('alert')).toContainText('don’t match');
    await viewer.getByLabel('Confirm new password').fill(next);
    await button(viewer, 'Update password').click();
    await expect(dialog.getByRole('alert')).toContainText('Current password is incorrect');
    expect((await state(second)).user.name).toBe('guest');
    await viewer.getByLabel('Current password').fill(password);
    await button(viewer, 'Update password').click();
    await expect(dialog).toHaveCount(0);
    const active = await state(viewer);
    expect(active.session.others).toBe(0);
    expect(active.user.role).toBe('Viewer');
    expect(active.preferences.units).toBe('metric');
    expect((await viewer.context().cookies(url))[0].value === original[0].value).toBe(false);
    expect((await state(second)).user).toBeUndefined();
    expect((await login(second, 'guest')).status()).toBe(403);
    expect((await login(second, 'guest', '', next)).ok()).toBe(true);
    const after = await state(page);
    expect(after.user.name).toBe('operator1');
    expect(after.settings).toEqual(before.settings);
    expect(after.revision).toBe(before.revision);
    expect(after.activity).toEqual(before.activity);
    expect(JSON.stringify(after)).not.toContain(next);
    expect(JSON.stringify(after)).not.toContain(password);
    expect((await api(page, { op: 'manage', name: 'guest', role: 'Remove' })).ok()).toBe(true);
    const replacement = await (await api(page, { op: 'invite', role: 'Viewer' })).json();
    expect((await login(second, 'guest', replacement.code)).ok()).toBe(true);
    expect((await state(second)).preferences).toEqual(defaults);
  } finally {
    await viewer.context().close();
    await second.context().close();
    server.kill();
  }
});
