import { expect, test, type Page } from '@playwright/test';
import { feeds, type Snapshot } from '../src/lib/model';

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
const activity = (page: Page) => page.getByRole('button', { name: /^Aircraft activity/ });
const nav = (page: Page, name: string) =>
  page.getByRole('navigation').getByRole('button', { name, exact: true }).click();

test('traffic color follows the receiver total, including aircraft without positions', async ({
  page,
}) => {
  let count: number | undefined = 0;
  let stale = false,
    offline = false;
  await page.emulateMedia({ reducedMotion: 'reduce', colorScheme: 'light' });
  await page.addInitScript(() => localStorage.setItem('adsb-quiet', 'true'));
  await page.route('**/dashboard/api', async (route) => {
    if (offline) return route.fulfill({ status: 503, json: { error: 'No connection' } });
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    const t = data.telemetry;
    if (stale) t.localReceiver = 'stale';
    if (count === undefined) delete t.metrics.aircraft;
    else t.metrics.aircraft = count;
    // A strong signal and an empty scope must not set the dashboard color.
    t.metrics.rate = 1100;
    t.metrics.positioned = 0;
    t.contacts = [];
    await route.fulfill({ response, json: data });
  });
  await page.goto('./');
  const dashboard = page.locator('.dashboard');
  const color = (selector: string) =>
    page
      .locator(selector)
      .first()
      .evaluate((el) => getComputedStyle(el).color);
  const refresh = async () => {
    const control = button(page, 'Refresh');
    await control.click();
    await expect(control).toBeEnabled();
  };
  await expect(dashboard).toHaveAttribute('data-traffic', 'Quiet');
  await expect(page.locator('.sweep')).toHaveCount(0);
  const warning = await color('.failure');
  const colors = new Map<string, string>();
  for (const [n, level] of [
    [0, 'Quiet'],
    [1, 'Light'],
    [4, 'Light'],
    [5, 'Moderate'],
    [19, 'Moderate'],
    [20, 'Active'],
    [49, 'Active'],
    [50, 'Busy'],
    [135, 'Busy'],
  ] as const) {
    count = n;
    if (count) await refresh();
    await expect(dashboard).toHaveAttribute('data-traffic', level);
    await expect(activity(page)).toHaveAccessibleName(
      'Aircraft activity · ' + n + ' aircraft · ' + level,
    );
    await expect(page.locator('.indicators strong').first()).toHaveText(String(n));
    const primary = await color('.activity-trigger');
    expect(await color('nav [aria-current="page"]')).toBe(primary);
    await expect(page.locator('.plot path[stroke]').first()).toHaveCSS('stroke', primary);
    expect(await color('.failure')).toBe(warning);
    if (colors.has(level)) expect(primary).toBe(colors.get(level));
    colors.set(level, primary);
  }
  expect(new Set(colors.values()).size).toBe(5);
  await button(page, '50 nautical miles').click();
  await expect(dashboard).toHaveAttribute('data-traffic', 'Busy');
  await button(page, 'Dark').click();
  expect(await color('.activity-trigger')).not.toBe(colors.get('Busy'));
  await activity(page).press('Enter');
  const legend = page.getByRole('dialog', { name: 'Aircraft activity' });
  await expect(legend.getByRole('listitem')).toHaveCount(5);
  await expect(legend.locator('li[aria-current=true]')).toContainText('Busy');
  await expect(legend.locator('li[aria-current=true]')).toContainText('50+');
  await page.keyboard.press('Escape');
  await expect(activity(page)).toBeFocused();

  for (const value of [undefined, -1, 0.5, 2]) {
    count = value;
    stale = value === 2;
    await refresh();
    await expect(dashboard).toHaveAttribute('data-traffic', 'Unavailable');
    await expect(activity(page)).toHaveAccessibleName(/count unavailable/);
    await expect(page.locator('.indicators strong').first()).toHaveText('—');
  }
  await activity(page).click();
  await expect(legend.locator('li[aria-current]')).toHaveCount(0);
  await button(page, 'Close').click();
  stale = false;
  await refresh();
  await expect(dashboard).toHaveAttribute('data-traffic', 'Light');
  offline = true;
  await refresh();
  await expect(dashboard).toHaveAttribute('data-traffic', 'Unavailable');
  offline = false;
  await button(page, 'Retry now').click();
  await expect(dashboard).toHaveAttribute('data-traffic', 'Light');
});

test('the radar sweeps only for newly detected aircraft in the active range', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  let id = 'AB0012';
  let nm = 75;
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    const t = data.telemetry;
    t.contacts = id ? [{ ...t.contacts[0], id, nm }] : [];
    await route.fulfill({ response, json: data });
  });
  const sweep = page.locator('.sweep');
  const refresh = async () => {
    await button(page, 'Refresh').click();
    await expect(button(page, 'Refresh')).toBeEnabled();
  };
  await page.goto('./');
  await button(page, 'My account').click();
  await page.getByRole('combobox', { name: 'Flight units' }).click();
  await page.getByRole('option', { name: 'US customary' }).click();
  await nav(page, 'Overview');
  await expect(page.locator('.aircraft')).toHaveCount(1);
  await expect(sweep).toHaveCount(0);
  const range = page.getByRole('group', { name: 'Scope range' });
  await expect(range.getByRole('button')).toHaveText(['50', '100', '200']);
  await expect(range.locator('span')).toHaveText('mi');
  await button(page, '50 miles').click();
  await expect(page.locator('.aircraft')).toHaveCount(0);
  await button(page, '100 miles').click();
  await refresh();
  await expect(sweep).toHaveCount(0);

  // The total stays at one, but the receiver now sees a different aircraft.
  id = 'AB0034';
  await refresh();
  await expect(sweep).toHaveCSS('animation-name', /scan/);
  await expect(sweep).toHaveCSS('animation-iteration-count', '1');
  await expect(sweep).toHaveCount(0);
  nm = 72;
  await refresh();
  await expect(sweep).toHaveCount(0);
  await button(page, 'Expand radar').click();
  await expect(page.locator('.scope.large .aircraft')).toHaveCount(1);
  await expect(sweep).toHaveCount(0);
  await button(page, 'Exit expanded radar').click();
  await button(page, '50 miles').click();
  id = 'AB0056';
  await refresh();
  await expect(sweep).toHaveCount(0);
  nm = 40;
  await refresh();
  await expect(sweep).toHaveCount(1);
  id = '';
  await refresh();
  await expect(sweep).toHaveCount(0);
  await page.emulateMedia({ reducedMotion: 'reduce' });
  id = 'AB0078';
  await refresh();
  await expect(page.locator('.aircraft')).toHaveCount(1);
  await expect(sweep).toHaveCount(0);
});

test('the range selector leaves the compass clear, including an extra range for distant flights', async ({
  page,
}) => {
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    data.telemetry.contacts[0].nm = 241;
    await route.fulfill({ response, json: data });
  });
  await page.goto('./');
  await button(page, 'Flights · Aircraft list').click();
  await page.getByLabel('Find aircraft').fill('UAL716');
  await page.getByRole('button', { name: 'Show UAL716 on scope' }).click();
  await expect(button(page, '250 nautical miles')).toHaveAttribute('aria-pressed', 'true');
  await page.evaluate(() => document.fonts.ready);
  for (const width of [1366, 900, 390, 320]) {
    await page.setViewportSize({ width, height: 768 });
    for (const expanded of [false, true]) {
      if (expanded) await button(page, 'Expand radar').click();
      const scope = page.locator(expanded ? '.scope.large' : '.scope');
      const overlap = await scope.evaluate((el) => {
        const range = el.querySelector('.range')!.getBoundingClientRect();
        return [...el.querySelectorAll('.gridlines text')].some((label) => {
          const box = label.getBoundingClientRect();
          return box.right > range.left && box.bottom > range.top;
        });
      });
      expect(overlap, `width ${width}, expanded ${expanded}`).toBe(false);
      if (expanded) await button(page, 'Exit expanded radar').click();
    }
  }
});

test('motion responds to the system preference without hiding data or controls', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await page.goto('./');
  const chart = page.locator('.plot svg');
  await expect(chart).toHaveCSS('animation-name', /draw/);
  await expect(page.locator('.dashboard')).toHaveCSS('transition-property', /--activity-day/);
  await activity(page).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toHaveCSS('animation-name', /modal-in/);
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await expect(dialog).toHaveCSS('animation-name', 'none');
  await page.keyboard.press('Escape');
  await button(page, '15m').click();
  await expect(chart).toHaveCSS('animation-name', 'none');
  await expect(page.locator('.dashboard')).toHaveCSS('transition-duration', '0s');
  await expect(page.locator('.aircraft.active')).toBeVisible();
});

test('theme switches keep button text and background in the same color scheme', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'no-preference', colorScheme: 'light' });
  await page.goto('./#Users');
  const action = button(page, 'Invite user');
  await expect(action).toBeVisible();
  for (const theme of ['Dark', 'Light']) {
    const colors = await action.evaluate(async (el, theme) => {
      const before = getComputedStyle(el).backgroundColor;
      document.querySelector<HTMLButtonElement>('button[aria-label="' + theme + '"]')!.click();
      await Promise.resolve();
      // Inspect the first frame. Waiting for a transition to finish would hide a flash.
      return {
        before,
        after: getComputedStyle(el).backgroundColor,
        accent: getComputedStyle(document.querySelector('.activity-trigger')!).color,
        text: getComputedStyle(el).color,
        surface: getComputedStyle(document.querySelector('.card')!).backgroundColor,
      };
    }, theme);
    expect(colors.after).not.toBe(colors.before);
    expect(colors.after).toBe(colors.accent);
    expect(colors.text).toBe(colors.surface);
  }
});

test('local app and feeder icons stay decorative and live links keep their destinations', async ({
  page,
}) => {
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    data.mode = 'live';
    data.applicationHost = 'adsb.localhost:8181';
    await route.fulfill({ response, json: data });
  });
  const icons = async (rows: string) => {
    const items = page.locator(rows);
    await expect(items.first()).toBeVisible();
    await expect(items.locator('.service-icon[aria-hidden=true]')).toHaveCount(await items.count());
    await items.locator('.service-icon img').evaluateAll(async (images) => {
      await Promise.all(images.map((img) => (img as HTMLImageElement).decode()));
    });
  };
  await page.goto('./#Applications');
  await icons('.app');
  for (const name of ['grafana', 'prometheus']) {
    const host = name + '.adsb.localhost:8181';
    const app = page.getByRole('link', { name: new RegExp(host, 'i') });
    await expect(app).toHaveAttribute('href', 'http://' + host + '/');
    await expect(app.locator('img')).toHaveAttribute('src', '/dashboard/marks/' + name + '.svg');
  }
  for (const width of [320, 731, 961, 1280]) {
    await page.setViewportSize({ width, height: 760 });
    await page.evaluate(() => document.fonts.ready);
    expect(
      await page
        .locator('.app small')
        .evaluateAll((labels) =>
          labels.every((label) => label.scrollWidth <= label.clientWidth + 1),
        ),
    ).toBe(true);
  }
  await nav(page, 'Monitoring');
  for (const name of ['Grafana', 'Prometheus']) {
    await expect(page.getByRole('link', { name, exact: true })).toHaveAttribute(
      'href',
      'http://' + name.toLowerCase() + '.adsb.localhost:8181/',
    );
  }
  await nav(page, 'Feeders');
  await icons('.provider');
  await expect(page.locator('.provider .service-icon')).toHaveCount(Object.keys(feeds).length);
  await nav(page, 'Services');
  await page.getByRole('button', { name: /^Show all \d+ services/ }).click();
  await icons('.service');
  await icons('.setting');
  await nav(page, 'Updates');
  await button(page, 'Image versions').click();
  await icons('.images .setting');
});

test('overview dividers, service rows and feeder controls stay aligned across widths', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.goto('./');
  await expect(page.locator('main h1')).toBeVisible();
  await page.evaluate(() => document.fonts.ready);
  const tops = (selector: string) =>
    page
      .locator(selector)
      .evaluateAll((rows) =>
        rows.slice(0, 5).map((row) => Math.round(row.getBoundingClientRect().top)),
      );
  for (const width of [1440, 961]) {
    await page.setViewportSize({ width, height: 860 });
    await nav(page, 'Overview');
    expect(await tops('.scope .readout')).toEqual(await tops('.indicators'));
    await nav(page, 'Services');
    expect(await tops('.setting')).toEqual(await tops('.service'));
    await nav(page, 'Notifications');
    expect(await tops('.delivery section:first-child .field')).toEqual(
      (await tops('.delivery section:last-child .field')).slice(0, 3),
    );
  }
  await nav(page, 'Overview');
  await page.setViewportSize({ width: 320, height: 580 });
  await expect(button(page, 'Refresh').locator('svg')).toBeVisible();
  await expect(activity(page)).toBeInViewport({ ratio: 1 });
  await button(page, 'Menu').click();
  await nav(page, 'Feeders');
  await page.getByRole('switch', { name: 'Radar1090 UK', exact: true }).click();
  const columns = await page
    .locator('.credentials')
    .evaluateAll((items) => items.map((el) => el.getBoundingClientRect().left));
  expect(new Set(columns).size).toBe(1);
  expect(await page.evaluate(() => document.body.scrollWidth)).toBe(320);
});
