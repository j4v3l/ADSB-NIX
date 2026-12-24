import { expect, test, type Page } from '@playwright/test';
import { direct, feeds, type Snapshot } from '../src/lib/model';

const names = Object.keys(feeds);

async function overview(page: Page, enabled: string[], mode: 'live' | 'project' = 'live') {
  const station = { enabled, failed: '', disconnected: '', unverified: '' };
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    if (route.request().postDataJSON().op !== 'state') return route.fulfill({ response });
    const data: Snapshot = await response.json();
    data.mode = mode;
    data.telemetry.feedStatus = {};
    for (const key of names) {
      data.settings[key] = station.enabled.includes(key);
      data.telemetry.unit['docker-' + feeds[key][1]] = key === station.failed ? 'failed' : 'active';
      if (direct[key] && key !== station.unverified)
        data.telemetry.feedStatus[key] =
          key === station.disconnected ? 'disconnected' : 'connected';
    }
    await route.fulfill({ response, json: data });
  });
  await page.emulateMedia({ reducedMotion: 'reduce' });
  const card = page.locator('.summaries .networks');
  const refresh = () => page.getByRole('button', { name: 'Refresh', exact: true }).click();
  return { station, card, refresh };
}

test.afterEach(async ({ page }) => {
  expect(await page.pageErrors()).toEqual([]);
});

test('the single feeder shows its logo and real state, and keeps both navigation options', async ({
  page,
}) => {
  const { card, station, refresh } = await overview(page, ['planefinder']);
  await page.goto('./');
  await expect(card.locator('img')).toHaveAttribute('src', '/dashboard/marks/plane-finder.svg');
  await expect(card.locator('.destination')).toContainText('Plane Finder');
  await expect(card.locator('.state')).toHaveText('Running');
  await expect(card.getByRole('button', { name: 'Next networks' })).toHaveCount(0);
  station.failed = 'planefinder';
  await refresh();
  await expect(card.locator('.state')).toHaveText('Failed');
  await expect(card.locator('.count')).toHaveText('0 of 1 active');
  const view = card.getByRole('button', { name: 'View networks' });
  await view.click();
  const dialog = page.getByRole('dialog', { name: 'Feeder networks' });
  await expect(dialog).toContainText('Plane Finder');
  await expect(dialog).toContainText('Failed');
  await page.keyboard.press('Escape');
  await expect(view).toBeFocused();
  await card.getByRole('button', { name: 'Manage', exact: true }).click();
  await expect(page.locator('h1')).toHaveText('Feeders');
});

test('long lists surface issues first, scroll and wrap without growing the overview', async ({
  page,
}) => {
  const { card, station, refresh } = await overview(page, names);
  Object.assign(station, { failed: 'opensky', disconnected: 'adsbfi', unverified: 'avdelphi' });
  await page.setViewportSize({ width: 1440, height: 910 });
  await page.goto('./');
  const list = card.getByRole('region', { name: 'Enabled feeder status' });
  const items = list.getByRole('listitem');
  await expect(items).toHaveCount(names.length);
  await expect(items.locator('.service-icon[aria-hidden=true]')).toHaveCount(names.length);
  await expect(items.nth(0)).toContainText('OpenSky Network');
  await expect(items.nth(0).locator('.state')).toHaveText('Failed');
  await expect(items.nth(1).locator('.state')).toHaveText('Disconnected');
  await expect(items.nth(2).locator('.state')).toHaveText('Unverified');
  await expect(card.locator('.count')).toHaveText(
    names.length - 3 + ' of ' + names.length + ' active',
  );
  await expect(list).toHaveAttribute('tabindex', '0');
  const previous = card.getByRole('button', { name: 'Previous networks' });
  const next = card.getByRole('button', { name: 'Next networks' });
  const top = () => list.evaluate((el) => el.scrollTop);
  const height = await card.evaluate((el) => el.clientHeight);
  await previous.click();
  await expect(items.last()).toBeInViewport({ ratio: 0.95 });
  await next.click();
  await expect.poll(top).toBe(0);
  await next.press('Enter');
  await expect.poll(top).toBeGreaterThan(0);
  const position = await top();
  await refresh();
  await expect.poll(top).toBe(position);
  await list.press('Home');
  await expect.poll(top).toBe(0);
  await list.press('End');
  await expect(items.last()).toBeInViewport({ ratio: 0.95 });
  expect(await card.evaluate((el) => el.clientHeight)).toBe(height);
  await page.setViewportSize({ width: 1101, height: 820 });
  station.disconnected = 'adsbx';
  await refresh();
  const exchange = items.filter({ hasText: 'ADS-B Exchange' });
  await expect(exchange.locator('.state')).toHaveText('Disconnected');
  await expect
    .poll(() => exchange.locator('b').evaluate((el) => el.scrollWidth <= el.clientWidth))
    .toBe(true);
  station.disconnected = 'adsbfi';
  station.enabled = ['piaware', 'adsbfi'];
  await refresh();
  await expect(items).toHaveCount(2);
  await expect(next).toHaveCount(0);
  await expect(list).not.toHaveAttribute('tabindex', '0');
  await expect(items.first().locator('.state')).toHaveText('Disconnected');
  station.disconnected = '';
  await refresh();
  await expect(items.last().locator('.state')).toHaveText('Connected');
  await expect(card.locator('.count')).toHaveText('2 of 2 active');
});

test('the project panel stays local and renders complete rows at each breakpoint', async ({
  page,
}) => {
  const { card } = await overview(page, names, 'project');
  await page.goto('./');
  await expect(card.getByRole('heading')).toHaveText('Configured networks');
  await expect(card.locator('.count')).toHaveText(names.length + ' enabled');
  await expect(card.locator('.state').first()).toHaveText('Enabled');
  for (const width of [1440, 1101, 1024, 731, 390, 320]) {
    await page.setViewportSize({ width, height: 820 });
    await expect
      .poll(() =>
        card.evaluate((el) => {
          const list = el.querySelector('.feed-scroll')!;
          const row = list.querySelector('li')!.getBoundingClientRect();
          const center = (selector: string) => {
            const box = el.querySelector(selector)!.getBoundingClientRect();
            return box.y + box.height / 2;
          };
          return (
            Math.abs(center('.count') - center('.detail')) <= 1 &&
            list.clientHeight >= row.height - 1 &&
            row.height >= 24 &&
            list.scrollWidth <= list.clientWidth &&
            el.scrollWidth <= el.clientWidth &&
            document.body.scrollWidth <= innerWidth
          );
        }),
      )
      .toBe(true);
  }
});
