import { test, expect, type Page } from '@playwright/test';
import type { Snapshot } from '../src/lib/model';

const button = (p: Page, name: string) => p.getByRole('button', { name, exact: true });
const nav = async (p: Page, name: string) => {
  if (await button(p, 'Menu').isVisible()) await button(p, 'Menu').click();
  await p.locator('nav').getByRole('button', { name, exact: true }).click();
};

test('notification history groups repeats, clears one locally and clears all across tabs', async ({
  page,
  context,
}) => {
  const other = await context.newPage();
  await Promise.all([page.goto('./'), other.goto('./')]);
  for (const p of [page, other]) {
    await button(p, 'Refresh').click();
    await expect(p.locator('.toast')).toContainText('Station data refreshed.');
  }
  await button(page, 'Refresh').click();
  await nav(page, 'Receiver');
  await button(page, 'Rescan USB').click();
  await expect(page.locator('.toast').filter({ hasText: /receivers detected/ })).toHaveCount(1);
  await nav(page, 'Notifications');
  await nav(other, 'Notifications');
  await expect(page.locator('.toast')).toHaveCount(0);
  const notices = (p: Page) => p.getByRole('list', { name: 'Recent notices' });
  await expect(notices(page).getByRole('listitem')).toHaveCount(2);
  await expect(notices(page)).toContainText('×2');
  await button(page, 'Clear notification · Station data refreshed.').click();
  await expect(notices(page).getByRole('listitem')).toHaveCount(1);
  await expect(page.locator('.toast').filter({ hasText: 'Station data refreshed.' })).toHaveCount(
    0,
  );
  await expect(notices(other)).toContainText('Station data refreshed.');
  await page.locator('#edit-cpu').fill('72');
  await button(page, 'Clear all').click();
  for (const p of [page, other]) {
    await expect(notices(p)).toHaveCount(0);
    await expect(p.getByText(/no recent notices/)).toBeVisible();
    await expect(p.locator('.toast')).toHaveCount(0);
  }
  await expect(page.locator('#edit-cpu')).toHaveValue('72');
  await page.locator('#show-toasts').click();
  await expect(other.locator('#show-toasts')).toHaveAttribute('aria-checked', 'false');
  await button(page, 'Station alerts').click();
  await button(page, 'Recent notices').click();
  await expect(page.getByRole('dialog')).toContainText('no recent notices');
});

test('seeing an issue clears its badge until the same issue returns', async ({ page }) => {
  let warning = true;
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const state: Snapshot = await response.json();
    state.telemetry.alerts = warning ? ['ADSBReadsbMessageRateLow'] : [];
    await route.fulfill({ response, json: state });
  });
  await page.goto('./');
  const badge = page.locator('.alert-badge');
  await expect(badge).toHaveAttribute('data-count', '1');
  await button(page, 'Station alerts').click();
  await button(page, 'Mark as seen').click();
  await expect(badge).toHaveCount(0);
  await expect(page.getByRole('dialog')).toContainText('Low ADS-B message rate');
  await page.keyboard.press('Escape');
  for (const [active, count] of [
    [true, 0],
    [false, 0],
    [true, 1],
  ] as const) {
    warning = active;
    await button(page, 'Refresh').click();
    await expect(button(page, 'Refresh')).toBeEnabled();
    await expect(badge).toHaveCount(count);
  }
});

const searchField = (p: Page) => p.getByRole('combobox', { name: 'Search pages and settings' });
test('quick search opens the right section, resets filters and preserves every draft', async ({
  page,
}) => {
  await page.goto('./#Receiver');
  const range = page.locator('#edit-range');
  await range.fill('291');
  const search = searchField(page);
  await page.keyboard.press('Control+k');
  await expect(search).toBeFocused();
  const before = await search.boundingBox();
  await search.fill('latitude');
  expect((await search.boundingBox())?.y).toBe(before?.y);
  await search.press('Enter');
  const location = page.locator('#sec-adsb_location_latitude');
  await expect(location).toBeFocused();
  await location.fill('private-draft');
  await button(page, 'Search dashboard').click();
  await search.fill('private-draft');
  await expect(page.getByRole('dialog')).toContainText('No matches');
  await search.fill('image versions');
  await search.press('Enter');
  await page.getByLabel('Filter images').fill('ultrafeeder');
  await page.keyboard.press('Meta+k');
  await search.fill('flightradar24 image');
  await search.press('Enter');
  await expect(page.locator('#edit-image_fr24')).toBeFocused();
  await page.keyboard.press('Control+k');
  await search.fill('gain');
  const results = page.getByRole('option');
  await expect(results.first()).toHaveAttribute('aria-selected', 'true');
  await search.press('ArrowDown');
  await expect(results.nth(1)).toHaveAttribute('aria-selected', 'true');
  await search.press('Escape');
  await expect(page.locator('#edit-image_fr24')).toBeFocused();
  await page.keyboard.press('Control+k');
  await search.fill('maximum range');
  await search.press('Enter');
  await expect(range).toBeFocused();
  await expect(range).toHaveValue('291');
  await button(page, 'Location & GPS').click();
  await expect(location).toHaveValue('private-draft');
  await button(page, 'Review changes').click();
  await page.keyboard.press('Control+k');
  await expect(search).toHaveCount(0);
  await expect(page.getByRole('dialog')).toHaveAccessibleName('Review changes');
});
test('search follows permissions and works from the mobile drawer', async ({ page }) => {
  await page.goto('./');
  for (const role of ['Operator', 'Viewer']) {
    await page.getByRole('combobox', { name: 'Demo role' }).click();
    await page.getByRole('option', { name: role }).click();
    await expect(page.getByRole('combobox', { name: 'Demo role' })).toContainText(role);
    await page.keyboard.press('Control+k');
    const search = searchField(page);
    await search.fill('Latitude');
    await expect(page.getByRole('dialog')).toContainText('No matches');
    await search.fill('OpenSky serial');
    await expect(page.getByRole('dialog')).toContainText('No matches');
    await search.press('Escape');
  }
  await page.setViewportSize({ width: 320, height: 590 });
  await button(page, 'Menu').click();
  await button(page, 'Search dashboard').click();
  await expect(page.getByRole('option')).toHaveCount(2);
  await page.getByRole('option', { name: /Applications/ }).click();
  await expect(page.getByRole('heading', { name: 'Applications', exact: true })).toBeFocused();
  await button(page, 'Browser notifications').click();
  await expect(page.getByRole('dialog')).toContainText('no recent notices');
  await expect(button(page, 'Open monitoring')).toHaveCount(0);
});

test('header surprises are short-lived, purely decorative and respect reduced motion', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.clock.install();
  await page.goto('./');
  const sky = page.locator('.sky');
  await page.getByRole('button', { name: /Launch a paper plane/ }).click();
  await expect(sky).toHaveAttribute('aria-hidden', 'true');
  await expect(sky.locator('.glider')).toHaveCSS('animation-name', 'none');
  await page.clock.runFor(1500);
  await expect(sky).toHaveCount(0);
  await page.keyboard.press('Control+k');
  await searchField(page).fill('snow');
  await page.getByRole('option', { name: /Let it snow/ }).click();
  await expect(sky.locator('span').first()).toHaveCSS('animation-name', 'none');
  await page.clock.runFor(1500);
  await expect(sky).toHaveCount(0);
  await expect(button(page, 'Review changes')).toHaveCount(0);
});

test('inline constraints and a single undo leave other edits untouched', async ({ page }) => {
  await page.setViewportSize({ width: 360, height: 700 });
  await page.goto('./#Notifications');
  const cpu = page.locator('#edit-cpu');
  const initial = await cpu.inputValue();
  await page.locator('#edit-disk').fill('73');
  await cpu.fill('100');
  await expect(cpu).toHaveAttribute('aria-invalid', 'true');
  await expect(cpu).toHaveAccessibleDescription('Enter a whole number from 1 to 99.');
  await button(page, 'Revert CPU threshold (%)').click();
  await expect(cpu).toHaveValue(initial);
  await expect(cpu).toBeFocused();
  await expect(cpu).toHaveAttribute('aria-invalid', 'false');
  await expect(page.locator('#edit-disk')).toHaveValue('73');
  const topic = page.locator('#edit-topic');
  await topic.fill('invalid topic!');
  await expect(topic).toHaveAccessibleDescription(/64 letters/);
  await button(page, 'Revert Notification topic').click();
  await button(page, 'Review changes').click();
  const modal = page.getByRole('dialog');
  await expect(modal).toContainText('1 change');
  await expect(modal).toContainText('Disk threshold');
  await expect(modal).not.toContainText('CPU threshold');
});

test('local backup times are stable and updates link to their exact image', async ({ page }) => {
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const state: Snapshot = await response.json();
    state.telemetry.backups = ['adsb-backup-20260209-235901', 'adsb-backup-other'];
    state.telemetry.updates = ['fr24feed', 'other-provider'];
    await route.fulfill({ response, json: state });
  });
  await page.goto('./#Backups');
  await expect(page.locator('summary time')).toHaveAttribute('datetime', '2026-02-09T23:59:01');
  await expect(page.locator('summary time')).toContainText('23:59:01');
  await page.locator('summary').click();
  await expect(page.getByText('adsb-backup-20260209-235901')).toBeVisible();
  await expect(page.getByText('adsb-backup-other')).toBeVisible();
  await nav(page, 'Updates');
  await expect(page.getByText('other-provider')).toBeVisible();
  await button(page, 'Edit image version for Flightradar24').click();
  await expect(page.locator('#edit-image_fr24')).toBeFocused();
  await expect(button(page, 'Review changes')).toHaveCount(0);
});

test('without cross-tab messaging the viewer can still clear local notices', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(window, 'BroadcastChannel', { value: undefined });
  });
  await page.goto('./');
  await page.getByRole('combobox', { name: 'Demo role' }).click();
  await page.getByRole('option', { name: 'Viewer' }).click();
  await button(page, 'Browser notifications').waitFor();
  await button(page, 'Refresh').click();
  await expect(page.locator('.toast')).toContainText('Station data refreshed.');
  await button(page, 'Browser notifications').click();
  await expect(page.getByRole('dialog')).toContainText('Station data refreshed.');
  await button(page, 'Clear notices').click();
  await expect(page.getByRole('dialog')).toContainText('no recent notices');
  await page.keyboard.press('Escape');
  await expect(button(page, 'Browser notifications')).toBeFocused();
});

test('Changes can revisit and remove a single edit without exposing credentials', async ({
  page,
}) => {
  await page.goto('./#Receiver');
  await page.locator('#edit-range').fill('279');
  await button(page, 'Location & GPS').click();
  await page.locator('#sec-adsb_location_longitude').fill('private-location');
  await nav(page, 'Changes');
  await expect(page.locator('main')).not.toContainText('private-location');
  await button(page, 'Edit Longitude').click();
  const field = page.locator('#sec-adsb_location_longitude');
  await expect(field).toBeFocused();
  await expect(field).toHaveAttribute('type', 'password');
  await expect(field).toHaveValue('private-location');
  await nav(page, 'Changes');
  await button(page, 'Revert Longitude').click();
  await expect(button(page, 'Edit Maximum range (NM)')).toBeFocused();
  await expect(page.getByRole('heading', { name: 'Pending changes · 1' })).toBeVisible();
  await button(page, 'Edit Maximum range (NM)').click();
  await expect(page.locator('#edit-range')).toHaveValue('279');
  await button(page, 'Location & GPS').click();
  await expect(field).toHaveValue('');
  await nav(page, 'Changes');
  await button(page, 'Revert Maximum range (NM)').click();
  await expect(page.getByRole('heading', { name: 'Pending changes · 0' })).toBeFocused();
  await expect(button(page, 'Review changes')).toHaveCount(0);
});

test('a long notice list stays bounded, scrolls, expands and clears at phone width', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 580 });
  let n = 0;
  await page.route('**/dashboard/api', (route) =>
    route.request().postDataJSON().op === 'scan'
      ? route.fulfill({
          status: 400,
          json: { error: 'Scan ' + ++n + ' failed. ' + 'detail'.repeat(45) },
        })
      : route.continue(),
  );
  await page.goto('./#Receiver');
  const scan = button(page, 'Rescan USB');
  for (let i = 0; i < 17; i++) {
    await scan.click();
    await expect(page.locator('.toast').last()).toContainText('Scan ' + (i + 1) + ' failed.');
  }
  const notices = page.getByRole('list', { name: 'Recent notices' });
  await button(page, 'Station alerts').click();
  await button(page, 'Recent notices').click();
  await expect(notices.getByRole('listitem')).toHaveCount(15);
  await expect(notices.getByRole('listitem').last()).toContainText('Scan 3 failed.');
  await expect(page.locator('dialog .modal-body')).toHaveAttribute('tabindex', '0');
  await expect(button(page, 'Settings')).toBeInViewport({ ratio: 1 });
  await button(page, 'Settings').click();
  await expect(notices.getByRole('listitem')).toHaveCount(3);
  await button(page, 'Show 12 more').click();
  await expect(notices.getByRole('listitem')).toHaveCount(15);
  await button(page, 'Show fewer').click();
  await button(page, 'Clear all').click();
  await expect(page.getByText(/no recent notices/)).toBeVisible();
  expect(await page.evaluate(() => document.body.scrollWidth)).toBe(320);
});

test('a pop-up opens notice history and never covers the phone refresh control', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 568 });
  await page.goto('./');
  await button(page, 'Refresh').click();
  const message = page.locator('.toast').getByRole('button', { name: 'Station data refreshed.' });
  await expect(message).toBeVisible();
  await button(page, 'Refresh').click({ timeout: 2000 });
  await message.click();
  await expect(button(page, 'Recent notices')).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('dialog')).toContainText('×2');
  await button(page, 'Clear notices').click();
  await page.keyboard.press('Escape');
  await expect(button(page, 'Station alerts')).toBeFocused();
  await expect(page.locator('.toast')).toHaveCount(0);
});
