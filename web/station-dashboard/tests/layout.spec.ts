import { test, expect, type Page } from '@playwright/test';
import { apps, fields, feeds, secrets, type Snapshot } from '../src/lib/model';

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
const go = async (page: Page, name: string) => {
  if (await button(page, 'Menu').isVisible()) await button(page, 'Menu').click();
  await page.locator('nav').getByRole('button', { name, exact: true }).click();
};
const controls = (page: Page, prefix: string) =>
  page
    .locator('main [id^="' + prefix + '"]:visible')
    .evaluateAll((elements, start) => elements.map((el) => el.id.slice(start)), prefix.length);

test('every profile setting and credential is reachable through the dashboard', async ({
  page,
}) => {
  await page.goto('./');
  await expect(page.locator('h1')).toBeVisible();
  const found: string[] = [];
  for (const section of new Set(Object.values(fields).map((f) => f.section))) {
    await go(page, section);
    found.push(...(await controls(page, 'edit-')));
    if (section === 'Feeders') {
      for (const [label] of Object.values(feeds)) {
        const open = button(page, 'Configure ' + label);
        await open.click();
        const dialog = page.getByRole('dialog', { name: label, exact: true });
        await expect(dialog).toBeVisible();
        found.push(
          ...(await dialog
            .locator('[id^="edit-"]')
            .evaluateAll((nodes) => nodes.map((node) => node.id.slice(5)))),
        );
        await page.keyboard.press('Escape');
        await expect(open).toBeFocused();
      }
      await expect(button(page, 'Review changes')).toHaveCount(0);
    }
    if (section === 'Applications') {
      const visited: string[] = [];
      for (const [tab, action] of [
        ['Installed', 'Configure '],
        ['Available', 'Set up '],
      ]) {
        await button(page, tab).click();
        for (const [key, app] of Object.entries(apps)) {
          const open = button(page, action + app.label);
          if (!(await open.count())) continue;
          await open.click();
          const dialog = page.getByRole('dialog');
          await expect(dialog.getByRole('heading', { name: app.label, exact: true })).toBeVisible();
          const keys = await controls(page, 'edit-');
          found.push(...keys.filter((k) => fields[k].section === section));
          await button(page, 'Cancel').click();
          visited.push(key);
        }
      }
      expect(visited.sort()).toEqual(Object.keys(apps).sort());
      await expect(button(page, 'Review changes')).toHaveCount(0);
    }
    if (section === 'Receiver' || section === 'Updates') {
      await button(page, section === 'Receiver' ? 'Location & GPS' : 'Image versions').click();
      found.push(...(await controls(page, 'edit-')));
    }
  }
  expect(found.sort()).toEqual(Object.keys(fields).sort());
  await go(page, 'Secrets');
  expect((await controls(page, 'sec-')).sort()).toEqual(Object.keys(secrets).sort());
  await expect(page.locator('main input[type=password]')).toHaveCount(Object.keys(secrets).length);
});

test('switching sections and refreshing preserve radio, image and masked location drafts', async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 740 });
  await page.goto('./#Receiver');
  await page.locator('#edit-range').fill('262');
  await button(page, 'Location & GPS').click();
  await page.locator('#sec-adsb_location_latitude').fill('example-value');
  await page.locator('#edit-distance').fill('224');
  await button(page, 'Radios').click();
  await expect(page.locator('#edit-range')).toHaveValue('262');
  await go(page, 'Updates');
  await button(page, 'Image versions').click();
  await page.getByLabel('Filter images').fill('ultrafeeder');
  await expect(page.locator('main [id^=edit-image_]')).toHaveCount(1);
  await page.locator('#edit-image_ultrafeeder').fill('sample-tag');
  await button(page, 'Update policy').click();
  await button(page, 'Image versions').click();
  await expect(page.locator('#edit-image_ultrafeeder')).toHaveValue('sample-tag');
  await go(page, 'Overview');
  await button(page, 'Refresh').click();
  await expect(button(page, 'Refresh')).toBeEnabled();
  await go(page, 'Secrets');
  await expect(page.locator('#sec-adsb_location_latitude')).toHaveValue('example-value');
  await button(page, 'Review changes').click();
  const review = page.getByRole('dialog');
  await expect(review.getByText('4 changes')).toBeVisible();
  await expect(review).not.toContainText('example-value');
  await expect(review.getByText('Latitude', { exact: true })).toBeVisible();
  await expect(review).toContainText('sample-tag');
  await button(page, 'Discard draft').click();
  await button(page, 'Discard changes').click();
  await expect(review).toHaveCount(0);
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await go(page, 'Changes');
  await expect(page.getByText('Pending changes · 0')).toBeVisible();
});

test('a collapsed sidebar survives reload and uses the full drawer at phone width', async ({
  page,
}) => {
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    data.telemetry.unit['docker-wud'] = 'failed';
    await route.fulfill({ response, json: data });
  });
  await page.goto('./');
  await button(page, 'Collapse sidebar').click();
  await page.reload();
  await expect(button(page, 'Expand sidebar')).toBeVisible();
  await page.getByRole('button', { name: /^\d+ failed$/ }).click();
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Services');
  const filter = page.getByLabel('Filter by service or status');
  await expect(page.locator('.service').first()).toContainText('failed');
  await expect(page.locator('.service')).toHaveCount(10);
  await page.getByRole('button', { name: /^Show all \d+ services/ }).click();
  const count = await page.locator('.service').count();
  expect(count).toBeGreaterThan(10);
  const last = await page.locator('.service b').last().innerText();
  await button(page, 'Show fewer services').click();
  await filter.fill(last);
  await expect(page.locator('.service b').getByText(last, { exact: true })).toBeVisible();
  await page.setViewportSize({ width: 320, height: 610 });
  await button(page, 'Menu').click();
  await expect(page.getByRole('dialog').locator('nav').getByText('Secrets')).toBeVisible();
  await page.keyboard.press('Escape');
  await page.setViewportSize({ width: 1280, height: 720 });
  await button(page, 'Expand sidebar').click();
  await expect(button(page, 'Collapse sidebar')).toBeVisible();
});

test('feeder filters preserve drafts, provider URLs and missing credential discovery', async ({
  page,
}) => {
  await page.goto('./#Feeders');
  await expect(page.locator('.provider a')).toHaveCount(Object.keys(feeds).length);
  expect(
    await page
      .locator('.provider a')
      .evaluateAll((list) => list.map((a) => a.getAttribute('href'))),
  ).toEqual(Object.values(feeds).map((f) => f[4]));
  await button(page, 'Off').click();
  await expect(page.getByRole('switch', { name: 'RadarBox' })).toBeDisabled();
  await expect(page.getByText(/Choose AirNav Radar/)).toBeVisible();
  const network = page.getByRole('switch', { name: 'Radar1090 UK', exact: true });
  await expect(network).toHaveAttribute('aria-checked', 'false');
  await network.click();
  await expect(network).toHaveCount(0);
  await button(page, 'Enabled').click();
  await expect(network).toHaveAttribute('aria-checked', 'true');
  await go(page, 'Secrets');
  await page.getByRole('button', { name: /Missing required/ }).click();
  await expect(page.locator('#sec-adsb_radar1090_key')).toBeVisible();
  await expect(page.locator('#sec-adsb_location_latitude')).toHaveCount(0);
  await button(page, 'Show all credentials').click();
  await expect(page.locator('#sec-adsb_location_latitude')).toBeVisible();
});

test('review and alert links isolate missing credentials without moving fields during entry', async ({
  page,
}) => {
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    data.keys = Object.keys(secrets).filter(
      (k) => !['adsb_location_latitude', 'adsb_location_longitude'].includes(k),
    );
    await route.fulfill({ response, json: data });
  });
  await page.goto('./#Changes');
  await button(page, 'Review missing credentials').click();
  const latitude = page.locator('#sec-adsb_location_latitude');
  const longitude = page.locator('#sec-adsb_location_longitude');
  await expect(page.locator('main input[type=password]')).toHaveCount(2);
  await latitude.pressSequentially('12.34');
  await expect(latitude).toBeFocused();
  await expect(latitude).toHaveValue('12.34');
  await button(page, 'Show all credentials').click();
  await expect(button(page, 'Missing required (1)')).toBeVisible();
  await page.getByLabel('Filter credentials').fill('latitude');
  await button(page, 'Station alerts').click();
  await button(page, 'Review missing credentials (1)').click();
  await expect(longitude).toBeVisible();
  await expect(latitude).toHaveCount(0);
  await button(page, 'Show all credentials').click();
  await expect(latitude).toHaveValue('12.34');
});

test('quiet reception, missing data and radio diagnostics are distinguishable without a mouse', async ({
  page,
}) => {
  await page.route('**/dashboard/api', async (route) => {
    const res = await route.fetch();
    const data: Snapshot = await res.json();
    const t = data.telemetry;
    t.contacts = [];
    t.alerts = ['ADSBReadsbMessageRateLow', 'ADSBReadsbNoAircraftWithPosition'];
    t.metrics = {
      aircraft: 0,
      positioned: 0,
      rate: 0.02,
      samples: 143982592,
      sampleRate: 2.4,
      dropped: 0,
      lost: 0,
      window: 60,
      noise: -20,
      messages: 1,
      uncorrected: 1,
    };
    t.series = Array.from({ length: 121 }, (_, i) => (i === 119 ? null : 0.02));
    for (const key of Object.keys(feeds)) data.settings[key] = false;
    await route.fulfill({ response: res, json: data });
  });
  await page.goto('./');
  await expect(page.getByText('Waiting for aircraft')).toBeVisible();
  await expect(page.getByText('Sharing is off')).toBeVisible();
  await expect(page.locator('.guide').first()).toHaveText('0.04');
  const slider = page.getByRole('slider', { name: 'Inspect message rate' });
  await slider.focus();
  await expect(slider).toHaveAttribute('aria-valuetext', /0.02 msg\/s/);
  await slider.press('ArrowLeft');
  await expect(page.locator('.tooltip')).toContainText('No data');
  await slider.press('ArrowLeft');
  await expect(page.locator('.tooltip')).toContainText('0.02 msg/s');
  await slider.press('Escape');
  await expect(page.locator('.tooltip')).toHaveCount(0);
  const detail = button(page, '1090 MHz reception');
  await detail.press('Enter');
  const dialog = page.getByRole('dialog', { name: '1090 MHz reception' });
  await expect(dialog).toContainText('143,982,592');
  await expect(dialog).toContainText('Accepted messages 1');
  await page.keyboard.press('Escape');
  await expect(detail).toBeFocused();
  await button(page, 'Station alerts').click();
  const alerts = page.getByRole('dialog', { name: 'Station alerts' });
  await expect(alerts).toContainText('Low ADS-B message rate');
  await expect(alerts).toContainText('ADSBReadsbMessageRateLow');
  await expect(alerts).toContainText('No aircraft positions received');
});

test('viewers can inspect network health without management controls', async ({ page }) => {
  await page.goto('./');
  await page.getByRole('combobox', { name: 'Demo role' }).click();
  await page.getByRole('option', { name: 'Viewer' }).click();
  await expect(page.getByRole('navigation').getByRole('button')).toHaveCount(2);
  await button(page, 'View networks').click();
  await expect(page.getByRole('dialog')).toContainText('OpenSky Network');
  await expect(button(page, 'Manage feeders')).toHaveCount(0);
  await page.keyboard.press('Escape');
  await go(page, 'Applications');
  await expect(page.getByText('Flight board', { exact: true })).toBeVisible();
});

test('the mobile review bar keeps the first edit and keyboard focus visible', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 590 });
  await page.goto('./#Receiver');
  const range = page.locator('#edit-range');
  await range.evaluate((el) => {
    window.scrollBy(0, el.getBoundingClientRect().bottom - window.innerHeight + 10);
  });
  await range.fill('392');
  await expect(button(page, 'Review changes')).toBeInViewport({ ratio: 1 });
  const visible = () =>
    page.evaluate(() => {
      const top = document.querySelector('header')!.getBoundingClientRect().bottom;
      const bottom = document.querySelector('.footer')!.getBoundingClientRect().top;
      const rect = document.activeElement!.getBoundingClientRect();
      return rect.top >= top && rect.bottom <= bottom;
    });
  await expect.poll(visible).toBe(true);
  for (let i = 0; i < 5; i++) {
    await page.keyboard.press('Tab');
    await expect.poll(visible).toBe(true);
  }
  await expect(page.locator('#edit-range')).toHaveValue('392');
  await button(page, 'Menu').click();
  await expect(button(page, 'Changes')).toHaveAccessibleDescription(/1 unsaved change/);
});

test('a failed build stays in Changes after its notice has been read', async ({ page }) => {
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    data.job = {
      stage: 'failed',
      id: 'failed-job',
      message: 'Build failed during validation.',
      modified: ['dump978'],
    };
    await route.fulfill({ response, json: data });
  });
  await page.goto('./');
  const notice = page.getByRole('button', { name: /Last deployment failed/ });
  await notice.click();
  await expect(page.getByText('Attempted changes · Second receiver')).toBeVisible();
  await go(page, 'Receiver');
  await expect(notice).toHaveCount(0);
  await go(page, 'Changes');
  await expect(page.getByText('Build failed during validation.')).toBeVisible();
});
