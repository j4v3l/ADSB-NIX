import { test, expect, type Page } from '@playwright/test';
import type { Snapshot } from '../src/lib/model';

const button = (p: Page, name: string) => p.getByRole('button', { name, exact: true });
const dialog = (p: Page) => p.getByRole('dialog');
const nav = async (p: Page, name: string) => {
  if (await button(p, 'Menu').isVisible()) await button(p, 'Menu').click();
  await p.locator('nav').getByRole('button', { name, exact: true }).click();
};

test('the review opens in place and the service test can be resumed and rolled back', async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 665 });
  await page.goto('./#Notifications');
  const cpu = page.locator('#edit-cpu');
  const initial = await cpu.inputValue();
  const next = initial === '72' ? '73' : '72';
  await cpu.fill(next);
  const review = button(page, 'Review changes');
  await review.focus();
  await review.press('Enter');
  await expect(page).toHaveURL(/#Notifications$/);
  const modal = dialog(page);
  await expect(modal).toHaveAccessibleName('Review changes');
  await expect(modal.locator('li[aria-current=step]')).toContainText('Review');
  await expect(modal.locator('.before')).toContainText(initial);
  await expect(modal.locator('.after')).toContainText(next);
  await page.keyboard.press('Escape');
  await expect(review).toBeFocused();
  await expect(cpu).toHaveValue(next);
  await review.click();
  await button(page, 'Build configuration').click();
  await expect(modal).toHaveAccessibleName('Ready to test');
  await expect(modal.locator('li[aria-current=step]')).toContainText('Test');
  await page.reload();
  await button(page, 'Resume deployment').click();
  await modal.getByText(/Configuration changes \(/).click();
  await expect(modal.locator('.after')).toContainText(next);
  await button(page, 'Start test').click();
  await expect(modal.locator('li[aria-current=step]')).toContainText('Confirm');
  await expect(modal.getByRole('timer')).toHaveText(/^(5:00|4:\d\d)$/);
  await modal
    .locator('details')
    .first()
    .evaluate((el) => ((el as HTMLDetailsElement).open = true));
  await expect(modal.locator('.before')).toContainText('Previous');
  await expect(modal.locator('.after')).toContainText('In test');
  await page.keyboard.press('Escape');
  await nav(page, 'Overview');
  await expect(page.locator('.footer [role=timer]')).toBeVisible();
  await button(page, 'Resume deployment').click();
  await button(page, 'Roll back now').click();
  await button(page, 'Back').click();
  await expect(button(page, 'Confirm and keep')).toBeEnabled();
  await button(page, 'Roll back now').click();
  await button(page, 'Roll back').click();
  await expect(modal).toHaveCount(0);
  await expect(page.locator('.toast')).toContainText('Previous configuration restored');
  await nav(page, 'Notifications');
  await expect(cpu).toHaveValue(initial);
  await nav(page, 'Activity');
  const events = page.locator('.entry').filter({ hasText: 'Previous configuration restored' });
  await expect(events).toHaveCount(1);
  await page.reload();
  await expect(events).toHaveCount(1);
});

test('only the confirmed outcome is reported, including after a lost connection', async ({
  page,
}) => {
  let stage = 'confirming';
  await page.route('**/dashboard/api', async (route) => {
    const res = await route.fetch();
    const state: Snapshot = await res.json();
    state.job = {
      stage,
      id: 'abc',
      message: 'Finishing the switch.',
      ...(stage === 'idle' ? { outcome: 'confirmed' as const } : {}),
    };
    if (stage === 'offline')
      return route.fulfill({ status: 503, json: { error: 'No connection' } });
    await route.fulfill({ response: res, json: state });
  });
  await page.goto('./');
  await button(page, 'Resume deployment').click();
  await expect(dialog(page)).toHaveAccessibleName('Saving the configuration');
  await button(page, 'Hide progress').click();
  await expect(page.locator('.toast')).toHaveCount(0);
  stage = 'offline';
  await button(page, 'Refresh').click();
  await expect(page.getByRole('alert')).toContainText('Connection lost');
  await expect(page.locator('.toast')).toHaveCount(0);
  stage = 'idle';
  await button(page, 'Retry now').click();
  await expect(button(page, 'Resume deployment')).toHaveCount(0);
  await expect(page.locator('.toast').filter({ hasText: 'Configuration confirmed' })).toHaveCount(
    1,
  );
  await expect(page.getByRole('alert')).toHaveCount(0);
});

test('toasts expire without shifting content and notices survive dismissal in this tab', async ({
  page,
}) => {
  await page.clock.install();
  await page.goto('./#Notifications');
  const top = () => page.locator('.delivery').evaluate((e) => e.getBoundingClientRect().top);
  const before = await top();
  await button(page, 'Test alert').click();
  await button(page, 'Simulate alert').click();
  const toast = page.locator('.toast');
  await expect(toast).toContainText('Test alert simulated');
  expect(await top()).toBe(before);
  await toast.hover();
  await page.clock.runFor(5100);
  await expect(toast).toHaveCount(1);
  await page.mouse.move(0, 0);
  await page.clock.runFor(5200);
  await expect(toast).toHaveCount(0);
  await button(page, 'Station alerts').click();
  await button(page, 'Recent notices').click();
  await expect(dialog(page)).toContainText('Test alert simulated');
  await button(page, 'Clear notices').click();
  await expect(dialog(page)).toContainText('no recent notices');
  await page.keyboard.press('Escape');
  const popups = page.getByRole('switch', { name: 'Show pop-up notifications' });
  await popups.click();
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await page.reload();
  await expect(popups).toHaveAttribute('aria-checked', 'false');
  await button(page, 'Test alert').click();
  await button(page, 'Simulate alert').click();
  await expect(dialog(page)).toHaveCount(0);
  await button(page, 'Station alerts').click();
  await button(page, 'Recent notices').click();
  await expect(dialog(page)).toContainText('Test alert simulated');
  await page.keyboard.press('Escape');
  await expect(toast).toHaveCount(0);
  await popups.click();
  await button(page, 'Dismiss notification').click();
  await expect(toast).toHaveCount(0);
});

test('a rejected alert never produces a success toast, even in quiet mode', async ({ page }) => {
  await page.route('**/dashboard/api', (route) =>
    route.request().postDataJSON().op === 'action'
      ? route.fulfill({ status: 400, json: { error: 'ntfy unavailable.' } })
      : route.continue(),
  );
  await page.goto('./#Notifications');
  await page.locator('#show-toasts').click();
  await button(page, 'Test alert').click();
  await button(page, 'Simulate alert').click();
  await expect(page.locator('.toast').getByRole('alert')).toHaveText('ntfy unavailable.');
  await expect(page.locator('.toast.success')).toHaveCount(0);
  await button(page, 'Dismiss notification').click();
  await expect(page.locator('.toast')).toHaveCount(0);
});

test('validation errors stay in the modal and a failed build recovers the non-secret draft', async ({
  page,
}) => {
  let attempts = 0;
  await page.route('**/dashboard/api', async (route) => {
    if (route.request().postDataJSON().op === 'prepare') {
      attempts++;
      return attempts === 1
        ? route.fulfill({ status: 400, json: { error: 'Station validation rejected the draft.' } })
        : route.fulfill({ status: 200, json: { id: 'build' } });
    }
    const res = await route.fetch();
    const state: Snapshot = await res.json();
    if (attempts === 2)
      state.job = {
        id: 'build',
        stage: 'failed',
        outcome: 'failed',
        modified: ['range'],
        message: 'Build failed.',
      };
    await route.fulfill({ response: res, json: state });
  });
  await page.goto('./#Receiver');
  await page.locator('#edit-range').fill('398');
  await nav(page, 'Secrets');
  await page.locator('#sec-adsb_location_longitude').fill('test-value');
  await button(page, 'Review changes').click();
  await button(page, 'Build configuration').click();
  await expect(dialog(page).getByRole('alert')).toContainText('validation rejected');
  await expect(dialog(page)).not.toContainText('test-value');
  await expect(dialog(page).getByRole('button', { name: 'Build configuration' })).toBeEnabled();
  await button(page, 'Build configuration').click();
  await expect(dialog(page)).toHaveAccessibleName('Deployment failed');
  await expect(dialog(page)).toContainText('Re-enter credential');
  await button(page, 'Review draft').click();
  await expect(dialog(page)).toHaveAccessibleName('Review changes');
  await expect(dialog(page).locator('.after')).toContainText('398');
  await expect(dialog(page)).not.toContainText('test-value');
  await page.keyboard.press('Escape');
  await expect(page.locator('#sec-adsb_location_longitude')).toHaveValue('');
  await nav(page, 'Receiver');
  await expect(page.locator('#edit-range')).toHaveValue('398');
  expect(attempts).toBe(2);
});

test('the countdown uses the station clock and disables confirmation at expiry', async ({
  page,
}) => {
  await page.clock.install();
  await page.route('**/dashboard/api', async (route) => {
    const res = await route.fetch();
    const data: Snapshot = await res.json();
    data.serverTime = Date.now() + 3600000;
    data.job = {
      stage: 'testing',
      id: 'expires',
      deadline: data.serverTime + 1100,
      message: 'Under test',
    };
    await route.fulfill({ response: res, json: data });
  });
  await page.goto('./');
  await button(page, 'Resume deployment').click();
  await expect(dialog(page).getByRole('timer')).toHaveText(/^0:0[12]$/);
  await page.clock.runFor(2050);
  await expect(dialog(page).getByRole('timer')).toHaveText('0:00');
  await expect(button(page, 'Confirm and keep')).toBeDisabled();
});

test('a long draft scrolls from the keyboard without moving the primary action', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 548 });
  await page.goto('./#Notifications');
  await page.locator('#edit-topic').fill('test-channel');
  await page.locator('#edit-alerts').click();
  for (const key of ['cpu', 'memoryAlert', 'disk', 'battery']) {
    await page.locator('#edit-' + key).fill('64');
  }
  await button(page, 'Review changes').click();
  const body = dialog(page).getByRole('region', { name: 'Dialog content' });
  await expect(body).toHaveAttribute('tabindex', '0');
  const action = button(page, 'Build configuration');
  await expect(action).toBeInViewport({ ratio: 1 });
  const bounds = await action.boundingBox();
  await body.focus();
  await page.keyboard.press('End');
  await expect.poll(() => body.evaluate((el) => el.scrollTop)).toBeGreaterThan(0);
  await expect(dialog(page).locator('.difference').last()).toBeInViewport();
  expect(await action.boundingBox()).toEqual(bounds);
  await button(page, 'Discard draft').click();
  await expect(body).not.toHaveAttribute('tabindex', '0');
  await button(page, 'Back').click();
  await expect(body).toHaveAttribute('tabindex', '0');
  expect(await body.evaluate((el) => el.scrollTop)).toBe(0);
});

test('a timed out test explains that rollback completed and keeps drafts separate from activity', async ({
  page,
}) => {
  let expired = false;
  await page.route('**/dashboard/api', async (route) => {
    const res = await route.fetch();
    const state: Snapshot = await res.json();
    state.job = expired
      ? {
          id: 'timeout',
          stage: 'failed',
          outcome: 'expired',
          message: 'Trial expired. Previous generation restored.',
        }
      : { id: 'timeout', stage: 'testing', deadline: Date.now() + 90000, message: 'Testing.' };
    await route.fulfill({ response: res, json: state });
  });
  await page.goto('./');
  await expect(button(page, 'Resume deployment')).toBeVisible();
  expired = true;
  await button(page, 'Refresh').click();
  await expect(page.locator('.toast.error')).toContainText('Previous configuration restored');
  await expect(button(page, 'Resume deployment')).toHaveCount(0);
  await nav(page, 'Changes');
  await expect(page.locator('.banner')).toContainText(
    'Trial expired. Previous generation restored.',
  );
  await expect(page.getByRole('heading', { name: 'Recent activity' })).toHaveCount(0);
  await button(page, 'View activity').click();
  await expect(page.getByRole('heading', { name: 'Recent activity' })).toBeVisible();
  await expect(page.getByText(/Pending changes/)).toHaveCount(0);
  await button(page, 'View changes').click();
  await expect(page.getByRole('heading', { name: 'Changes', exact: true })).toBeVisible();
});

test('a second tab changing the notification destination invalidates a pending send', async ({
  page,
}) => {
  await page.goto('./#Notifications');
  const topic = page.locator('#edit-topic');
  const saved = await topic.inputValue();
  await button(page, 'Test alert').click();
  await expect(dialog(page)).toBeVisible();
  const second = await page.context().newPage();
  await second.goto('./#Notifications');
  const apply = async (value: string) => {
    await second.locator('#edit-topic').fill(value);
    await button(second, 'Review changes').click();
    await button(second, 'Build configuration').click();
    await button(second, 'Start test').click();
    await button(second, 'Confirm and keep').click();
    await expect(dialog(second)).toHaveCount(0);
  };
  const changed = saved === 'station-b' ? 'station-a' : 'station-b';
  await apply(changed);
  await button(page, 'Simulate alert').click();
  await expect(page.locator('.toast.error')).toContainText('Review the saved topic');
  await expect(topic).toHaveValue(changed);
  await expect(page.getByText('Test alert simulated.', { exact: false })).toHaveCount(0);
  await apply(saved);
  await second.close();
});

test('a new USB warning is announced once and stays in the bell until resolved', async ({
  page,
}) => {
  let warning = false;
  await page.route('**/dashboard/api', async (route) => {
    const res = await route.fetch();
    const state: Snapshot = await res.json();
    state.telemetry.alerts = [];
    state.inventory!.devices[0].dvb = warning;
    await route.fulfill({ response: res, json: state });
  });
  await page.goto('./');
  const bell = button(page, 'Station alerts');
  await expect(bell).toHaveAccessibleDescription('0 active station alerts');
  warning = true;
  await button(page, 'Refresh').click();
  await expect(bell).toHaveAccessibleDescription('1 active station alert');
  await expect(page.locator('.toast')).toHaveCount(1);
  await expect(page.locator('.toast')).toContainText('New receiver warning');
  await button(page, 'Refresh').click();
  await bell.click();
  await expect(dialog(page)).toContainText('DVB driver');
  await button(page, 'Recent notices').click();
  await expect(dialog(page).getByText(/New receiver warning/)).toHaveCount(1);
  await button(page, 'Clear notices').click();
  await button(page, 'Active (1)').click();
  await expect(dialog(page)).toContainText('DVB driver');
  await page.keyboard.press('Escape');
  warning = false;
  await button(page, 'Refresh').click();
  await expect(bell).toHaveAccessibleDescription('0 active station alerts');
});
