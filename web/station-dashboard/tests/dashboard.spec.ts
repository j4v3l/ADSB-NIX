import { test, expect, type Page } from '@playwright/test';

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
async function choose(page: Page, label: string, option: string) {
  await page.getByRole('combobox', { name: label, exact: true }).click();
  await page.getByRole('option', { name: option, exact: true }).click();
}
const nav = (page: Page, name: string) =>
  page
    .locator('nav')
    .getByRole('button', { name: new RegExp('^' + name) })
    .click();
const api = (page: Page, data: object) =>
  page.evaluate(async (data) => {
    const response = await fetch('/dashboard/api', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Dashboard': '1' },
      body: JSON.stringify(data),
    });
    return { status: response.status, body: await response.json() };
  }, data);

test('themes persist, chart switches ranges and dashboard fits narrow screens', async ({
  page,
}) => {
  await page.goto('./');
  await expect(page.getByRole('heading', { name: 'Station overview' })).toBeVisible();
  await button(page, '15m').click();
  await expect(button(page, '15m')).toHaveClass(/chosen/);
  await button(page, 'Dark').click();
  await page.reload();
  await expect(button(page, 'Dark')).toHaveAttribute('aria-pressed', 'true');
  await button(page, 'Light').click();
  await page.emulateMedia({ colorScheme: 'dark' });
  const light = await page.locator('html').evaluate((el) => getComputedStyle(el).backgroundColor);
  await button(page, 'System').click();
  expect(
    await page.locator('html').evaluate((el) => getComputedStyle(el).backgroundColor),
  ).not.toBe(light);
  const desktopScreens = await page.locator('nav button').allTextContents();
  expect(desktopScreens.length).toBeGreaterThanOrEqual(15);
  await page.setViewportSize({ width: 375, height: 812 });
  for (const text of desktopScreens) {
    const screen = text.trim().replace(/\d+$/, '').trim();
    await button(page, 'Menu').click();
    await nav(page, screen);
    await expect(page.locator('h1')).toHaveText(
      screen === 'Overview' ? 'Station overview' : screen,
    );
    expect(await page.evaluate(() => document.body.scrollWidth), screen).toBeLessThanOrEqual(375);
  }
});

test('review, test, confirm and undo a simulated change without submitting any secret', async ({
  page,
}) => {
  await page.goto('./#Receiver');
  const payloads: string[] = [];
  page.on('request', (r) => payloads.push(r.postData() || ''));
  await page.locator('#edit-range').fill('246');
  await nav(page, 'Secrets');
  await page.locator('#sec-adsb_opensky_serial').fill('never-send-this-in-demo');
  await nav(page, 'Changes');
  await button(page, 'Review changes').click();
  await expect(page.getByText('Replace · hidden', { exact: false })).toBeVisible();
  await button(page, 'Build configuration').click();
  await expect(page.getByRole('dialog', { name: 'Ready to test' })).toBeVisible();
  await button(page, 'Start test').click();
  await expect(page.getByRole('dialog', { name: 'Temporary configuration active' })).toBeVisible();
  await expect(page.getByRole('dialog')).toContainText('Automatic rollback in');
  await page.keyboard.press('Escape');
  await button(page, 'Resume deployment').click();
  await button(page, 'Confirm and keep').click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(page.locator('.toast')).toContainText('Configuration confirmed');
  await button(page, 'Restore previous configuration').click();
  await button(page, 'Prepare restore').click();
  await button(page, 'Discard build').click();
  await button(page, 'Discard build').click();
  await nav(page, 'Receiver');
  await expect(page.locator('#edit-range')).toHaveValue('246');
  expect(payloads.join('')).not.toContain('never-send-this-in-demo');
});
test('server checks roles and origin, operators can propose changes', async ({ page }) => {
  await page.goto('./');
  await choose(page, 'Demo role', 'Viewer');
  await expect(page.locator('nav').getByText('Secrets')).toHaveCount(0);
  expect((await api(page, { op: 'action', action: 'backup' })).status).toBe(403);
  const viewer = (await api(page, { op: 'state' })).body;
  expect(viewer.keys).toEqual([]);
  expect(viewer.activity.entries).toEqual([]);
  expect((await api(page, { op: 'activity', before: 2 })).status).toBe(403);
  expect(viewer.inventory).toBeUndefined();
  expect((await api(page, { op: 'scan' })).status).toBe(403);
  expect(viewer.settings.sdr).toBeUndefined();
  const bad = await page.request.post('api', {
    data: { op: 'state' },
    headers: { Origin: 'https://example.org', 'X-Dashboard': '1' },
  });
  expect(bad.status()).toBe(403);
  await choose(page, 'Demo role', 'Operator');
  await nav(page, 'Receiver');
  expect((await api(page, { op: 'export' })).status).toBe(403);
  await page.locator('#edit-name').fill('Coastal radar');
  await nav(page, 'Changes');
  await button(page, 'Review changes').click();
  await button(page, 'Submit proposal').click();
  await expect(page.getByText(/Proposal sent/)).toBeVisible();
  await choose(page, 'Demo role', 'Admin');
  await expect(page.locator('nav').getByText('Secrets')).toBeVisible();
  await nav(page, 'Changes');
  await button(page, 'Load for review').click();
  await expect(button(page, 'Build configuration')).toBeEnabled();
});
test('pair the offline editor, persist a change, reject a stale edit and redeem a single-use invitation', async ({
  page,
}) => {
  await page.goto('http://127.0.0.1:4195/dashboard/#Setup');
  const login = async (name: string, code: string) => {
    await page.getByLabel('Username').fill(name);
    await page.getByLabel('Password').fill('test-fixture-password');
    await page.getByLabel('One-time code').fill(code);
    await button(page, 'Create account').click();
  };
  await login('admin', 'test-fixture-code');
  const guide = page.getByRole('dialog');
  await expect(guide).toHaveAccessibleName(/^Welcome to /);
  await expect(guide).toContainText('Identify your radios');
  await button(page, 'Next').click();
  await expect(guide).toHaveAccessibleName('Locate the antenna');
  await button(page, 'Back').click();
  await button(page, 'Skip guide').click();
  await expect.poll(async () => (await api(page, { op: 'state' })).body.welcome).toBe(false);
  await page.reload();
  await expect(button(page, 'Open station guide')).toBeVisible();
  await expect(guide).toHaveCount(0);
  await button(page, 'Station guide').click();
  await expect(guide).toHaveAccessibleName(/^Welcome to /);
  await page.keyboard.press('Escape');
  await button(page, 'Create an independent station').click();
  await expect(page.getByLabel('Project name')).toBeFocused();
  await choose(page, 'Hardware', 'Raspberry Pi 4/5 · ARM64');
  await expect(page.getByRole('combobox', { name: 'Hardware' })).toHaveAttribute(
    'value',
    'aarch64-linux',
  );
  await button(page, 'Cancel').click();
  const old = (await api(page, { op: 'state' })).body;
  await nav(page, 'Secrets');
  await expect(page.locator('#sec-adsb_fr24_key')).toBeDisabled();
  await nav(page, 'Receiver');
  await page.locator('#edit-name').fill('Local test station');
  await nav(page, 'Changes');
  await button(page, 'Review changes').click();
  await button(page, 'Save project').click();
  await expect(page.getByText('Changes saved to this project.')).toBeVisible();
  await page.reload();
  await expect(page.getByText('Local test station')).toBeVisible();
  expect(
    (await api(page, { op: 'prepare', settings: old.settings, revision: old.revision })).status,
  ).toBe(400);
  await nav(page, 'Users');
  await button(page, 'Invite user').click();
  await expect(page.getByLabel('Invite role')).toHaveText('Viewer');
  await button(page, 'Create invitation').click();
  const invite = await page.getByRole('textbox', { name: 'Invitation code' }).inputValue();
  await button(page, 'Done').click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await button(page, 'Sign out').click();
  await button(page, 'I have an invitation').click();
  await login('viewer', invite);
  await expect(guide).toHaveAccessibleName('Welcome to Local test station');
  await expect(guide).toContainText('Read the scope');
  await expect(guide).not.toContainText('Receiver');
  await button(page, 'Next').click();
  await expect(guide).toHaveAccessibleName('Open station tools');
  await button(page, 'Finish').click();
  await expect.poll(async () => (await api(page, { op: 'state' })).body.welcome).toBe(false);
  await expect(page.getByText('Viewer', { exact: true })).toBeVisible();
  expect((await api(page, { op: 'export' })).status).toBe(403);
  expect(
    (
      await api(page, {
        op: 'login',
        name: 'second',
        password: 'test-fixture-password',
        code: invite,
      })
    ).status,
  ).toBe(403);
});
test('feeder credentials stay local until review and can be cancelled', async ({ page }) => {
  await page.goto('./#Feeders');
  const credentials = button(page, 'Configure OpenSky Network');
  await expect(credentials).toContainText(/Set up key|Configure/);
  await credentials.click();
  const dialog = page.getByRole('dialog', { name: 'OpenSky Network' });
  const serial = dialog.getByLabel('OpenSky serial');
  await expect(serial).toHaveAttribute('type', 'password');
  await serial.fill('ignored');
  await page.keyboard.press('Escape');
  await expect(credentials).toBeFocused();
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await credentials.click();
  await expect(serial).toHaveValue('');
  await serial.fill('sample-input');
  await button(page, 'Add to draft').click();
  await expect(credentials).toContainText('In draft');
  await expect(credentials).toHaveAttribute('title', 'Settings in draft');
  await nav(page, 'Secrets');
  const filter = page.getByRole('searchbox', { name: 'Filter credentials' });
  await filter.fill('opensky');
  await expect(page.locator('[id^="sec-"]')).toHaveCount(2);
  await expect(page.locator('#sec-adsb_opensky_serial')).toHaveValue('sample-input');
  await button(page, 'Review changes').click();
  const review = page.getByRole('dialog');
  await expect(review).not.toContainText('sample-input');
  await button(page, 'Discard draft').click();
  await button(page, 'Back').click();
  await expect(review.getByText('1 change')).toBeVisible();
  await button(page, 'Discard draft').click();
  await button(page, 'Discard changes').click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await expect(page.locator('#sec-adsb_opensky_serial')).toHaveValue('');
});
test('navigation, station alerts and access dialogs work at phone width', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 590 });
  await page.goto('./');
  const modal = page.getByRole('dialog');
  await button(page, 'Station alerts').click();
  await expect(modal).toBeVisible();
  await expect(page.locator('html')).toHaveCSS('overflow', 'hidden');
  await page.mouse.click(2, 2);
  await expect(modal).toHaveCount(0);
  await button(page, 'Station alerts').click();
  await button(page, 'Open monitoring').click();
  await button(page, 'Run watchdog').click();
  await expect(modal.getByText(/restart unhealthy/)).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(button(page, 'Run watchdog')).toBeFocused();
  await button(page, 'Menu').click();
  await expect(modal).toHaveAccessibleName('Navigation');
  await nav(page, 'Users');
  await button(page, 'Invite user').click();
  const role = page.getByRole('combobox', { name: 'Invite role' });
  await expect(role).toBeFocused();
  await role.press('Enter');
  await expect(page.getByRole('listbox')).toBeInViewport({ ratio: 1 });
  await page.keyboard.press('Escape');
  await expect(modal).toBeVisible();
  await expect(role).toBeFocused();
  await expect(role).toHaveAttribute('aria-expanded', 'false');
  await choose(page, 'Invite role', 'Operator');
  await expect(modal).toContainText('propose configuration');
  await button(page, 'Create invitation').click();
  await expect(modal.getByRole('textbox')).not.toHaveValue('');
  await button(page, 'Done').click();
  await button(page, 'Manage Casey Lee').click();
  await choose(page, 'New role', 'Operator');
  await button(page, 'Save role').click();
  await expect(page.locator('.account').filter({ hasText: 'Casey Lee' })).toContainText('Operator');
  await expect(modal).toHaveCount(0);
});
test('activity scrolls beyond the first 50 records and retries a failed page', async ({ page }) => {
  await page.goto('./');
  await expect(button(page, 'Refresh')).toBeVisible();
  expect((await api(page, { op: 'activity', before: -1 })).status).toBe(400);
  for (let i = 0; i < 62; i++)
    expect((await api(page, { op: 'action', action: 'backup' })).status).toBe(200);
  await page.reload();
  await nav(page, 'Changes');
  const list = page.getByRole('region', { name: 'Recent activity' });
  await expect(list).toHaveCount(0);
  await button(page, 'View activity').click();
  await expect(page).toHaveURL(/#Activity$/);
  await expect(list.locator('.entry')).toHaveCount(20);
  let fail = true;
  await page.route('**/dashboard/api', async (route) => {
    if (fail && route.request().postDataJSON().op === 'activity') {
      fail = false;
      await route.fulfill({ status: 503, json: { error: 'Activity offline' } });
    } else await route.continue();
  });
  const bottom = () => page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
  await bottom();
  await expect(list.getByRole('alert')).toContainText('Activity offline');
  await button(page, 'Try again').click();
  await expect(list.locator('.entry')).toHaveCount(40);
  await bottom();
  await expect(list.locator('.entry')).toHaveCount(60);
  await bottom();
  await expect(list.getByText('End of activity history')).toBeVisible();
  expect(await list.locator('.entry').count()).toBeGreaterThanOrEqual(62);
});
test('overview, lists and settings use the same desktop alignment', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('./');
  await expect(page.locator('.station')).toBeVisible();
  const left = await page.locator('.station').evaluate((el) => el.getBoundingClientRect().left);
  for (const name of ['Overview', 'Feeders', 'Secrets', 'Updates', 'Users', 'Services']) {
    await nav(page, name);
    const heading = page.locator('main h1');
    await expect(heading).toHaveText(name === 'Overview' ? 'Station overview' : name);
    expect(await heading.evaluate((el) => el.getBoundingClientRect().left), name).toBeCloseTo(left);
  }
  const positions = await page
    .locator('.service .health')
    .evaluateAll((nodes) => nodes.map((el) => el.getBoundingClientRect().left));
  expect(positions.length).toBeGreaterThan(1);
  expect(new Set(positions).size).toEqual(1);
  await page.getByLabel('Filter by service or status').fill('GPS');
  await expect(page.locator('.service')).toHaveCount(1);
});

test('dropdowns keep focus, scroll to keyboard choices and cancel without changing a draft', async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 540 });
  await page.goto('./#Receiver');
  const gain = page.locator('#edit-gain');
  const list = page.getByRole('listbox');
  await expect(gain).toBeVisible();
  await expect(page.locator('select')).toHaveCount(0);
  const original = await gain.innerText();
  await gain.evaluate((el) => el.scrollIntoView({ block: 'end' }));
  await gain.click();
  await expect(list).toBeInViewport({ ratio: 1 });
  await expect(list.getByRole('option', { selected: true })).toHaveText(original);
  await gain.press('End');
  const last = list.getByRole('option').last();
  await expect(gain).toHaveAttribute('aria-activedescendant', (await last.getAttribute('id'))!);
  await expect(last).toBeInViewport({ ratio: 1 });
  await gain.press('Escape');
  await expect(gain).toHaveText(original);
  await expect(gain).toBeFocused();
  await gain.press('Home');
  await gain.press('ArrowDown');
  await gain.press('Enter');
  await expect(gain).toHaveText('16.6');
  await expect(list).toHaveCount(0);
  await gain.press('3');
  await gain.press('Enter');
  await expect(gain).toHaveText('32.8');
  await gain.click();
  await page.mouse.click(1, 1);
  await expect(list).toHaveCount(0);
  await gain.click();
  await gain.press('Tab');
  await expect(list).toHaveCount(0);
  await expect(gain).not.toBeFocused();
});
