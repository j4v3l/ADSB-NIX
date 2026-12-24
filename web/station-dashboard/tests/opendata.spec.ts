import { expect, test, type Page } from '@playwright/test';
import { createOpenDataMonitor } from '../src/lib/opendata';
import { createOpenDataReader } from '../src/lib/server/opendata';
import type { OpenDataFrame, Snapshot } from '../src/lib/model';

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });

const track = {
  id: 'ABCDEF',
  call: 'TEST123',
  alt: 9000,
  bearing: 80,
  nm: 21,
  track: 95,
  speed: 320,
};

type NetworkContact = Extract<OpenDataFrame, { status: 'live' }>['contacts'][number];

async function station(
  page: Page,
  ready = true,
  contacts: (sample: number) => NetworkContact[] = () => [track],
) {
  const start = Date.now();
  const requests: Record<string, string>[] = [];
  const options = { ready, revision: 'a'.repeat(64), status: 'live' };
  await page.route('**/dashboard/api', async (route) => {
    const body = route.request().postDataJSON();
    if (body.op === 'adsbfi') {
      requests.push(body);
      const now = start + (requests.length - 1) * 5000;
      return route.fulfill({
        json: {
          status: options.status,
          contacts: contacts(requests.length),
          time: now,
          serverTime: now,
          retryAfter: 90,
        },
      });
    }
    const response = await route.fetch();
    if (body.op !== 'state') return route.fulfill({ response });
    const data: Snapshot = await response.json();
    data.mode = 'live';
    data.locationReady = options.ready;
    if (!options.ready) data.keys = data.keys.filter((k) => k !== 'adsb_location_longitude');
    data.revision = options.revision;
    data.telemetry.metrics.aircraft = 127;
    data.settings.adsbfi = false;
    await route.fulfill({ response, json: data });
  });
  return { requests, options };
}

test.afterEach(async ({ page }) => {
  expect(await page.pageErrors()).toEqual([]);
});

test('an opt-in radar source works in both views without changing receiver totals or sharing', async ({
  page,
}) => {
  const { requests } = await station(page);
  await page.goto('./');
  await button(page, 'Radar source · Receiver').click();
  const dialog = page.getByRole('dialog', { name: 'Radar source' });
  await expect(dialog).toContainText('rounded to two decimal places');
  await expect(dialog.getByRole('combobox', { name: 'Location API' })).toContainText('v3');
  await button(page, 'Cancel').click();
  expect(requests).toEqual([]);
  await button(page, 'Radar source · Receiver').click();
  await button(page, 'Use ADSB.fi').click();
  await expect(button(page, 'Inspect TEST123')).toBeVisible();
  expect(requests[0]).toEqual({ op: 'adsbfi', version: 'v3', revision: 'a'.repeat(64) });
  await expect(page.locator('.indicators strong').first()).toHaveText('127');
  await expect(page.locator('.chart .empty')).toContainText('No message counters');
  await expect(page.locator('.chart strong')).toHaveText('—');
  await expect(page.locator('.legend[data-source=adsbfi] time')).toBeVisible();
  await expect(page.locator('.amount a')).toHaveAttribute('href', 'https://adsb.fi/');
  await button(page, 'Flights · Aircraft list').click();
  await expect(page.getByRole('dialog')).toContainText('ADSB.fi Open Data');
  await expect(page.getByRole('dialog')).toContainText('1 of 1 aircraft');
  await page.keyboard.press('Escape');
  await button(page, 'Expand radar').click();
  await expect(page.getByRole('dialog').locator('.flights')).toContainText('TEST123');
  await page
    .getByRole('dialog', { name: 'Expanded radar' })
    .getByRole('button', { name: 'Radar source · ADSB.fi' })
    .click();
  await page.getByRole('combobox', { name: 'Location API' }).click();
  await page.getByRole('option', { name: /v2/ }).click();
  await button(page, 'Switch to v2').click();
  await expect(page.getByRole('dialog').locator('.source')).toContainText('ADSB.fi / v2');
  await expect.poll(() => requests.at(-1)?.version).toBe('v2');
  await page
    .getByRole('dialog', { name: 'Expanded radar' })
    .getByRole('button', { name: 'Radar source · ADSB.fi' })
    .click();
  await button(page, 'Use receiver').click();
  await expect(button(page, 'Inspect TEST123')).toHaveCount(0);
  await button(page, 'Exit expanded radar').click();
  await expect(button(page, 'Radar source · Receiver')).toBeVisible();
  await page.locator('nav').getByRole('button', { name: 'Feeders' }).click();
  await expect(page.locator('#edit-adsbfi')).toHaveAttribute('aria-checked', 'false');
  await expect(button(page, 'Review changes')).toHaveCount(0);
});

test('an absent longitude locks the radar and API2SBS even with unsaved input', async ({
  page,
}) => {
  const { requests } = await station(page, false);
  await page.goto('./#Feeders');
  await button(page, 'Configure ADSB.fi').click();
  await button(page, 'Choose radar source').click();
  await expect(page.getByRole('dialog')).toContainText('Save and apply both');
  await expect(button(page, 'Use ADSB.fi')).toHaveCount(0);
  await button(page, 'Location & GPS').click();
  await page.locator('#sec-adsb_location_longitude').fill('24.9496');
  await page.locator('nav').getByRole('button', { name: 'Overview' }).click();
  await button(page, 'Radar source · Receiver').click();
  await expect(page.getByRole('dialog')).toContainText('Save and apply both');
  await page.keyboard.press('Escape');
  await page.locator('nav').getByRole('button', { name: 'Applications' }).click();
  await button(page, 'Available').click();
  await button(page, 'Set up API2SBS').click();
  await page.getByRole('combobox', { name: 'Data provider' }).click();
  await page.getByRole('option', { name: 'ADSB.fi' }).click();
  await expect(page.getByRole('alert')).toContainText('Save latitude and longitude');
  await button(page, 'Location & GPS').click();
  await expect(page.locator('#sec-adsb_location_longitude')).toHaveValue('24.9496');
  expect(requests).toEqual([]);
});

test('a changed station, a sleeping tab and a rejected query cannot keep old tracks visible', async ({
  page,
}) => {
  const { requests, options } = await station(page);
  await page.setViewportSize({ width: 360, height: 710 });
  await page.goto('./');
  await button(page, 'Radar source · Receiver').click();
  await button(page, 'Use ADSB.fi').click();
  await expect(button(page, 'Inspect TEST123')).toBeVisible();
  const hide = (hidden: boolean) =>
    page.evaluate((value) => {
      Object.defineProperty(document, 'hidden', { value, configurable: true });
      document.dispatchEvent(new Event('visibilitychange'));
    }, hidden);
  await hide(true);
  await expect(button(page, 'Inspect TEST123')).toHaveCount(0);
  options.status = 'limited';
  await hide(false);
  await expect(page.locator('.empty-scope')).toContainText('Rate limited');
  await expect(button(page, 'Inspect TEST123')).toHaveCount(0);
  expect(requests).toHaveLength(2);
  options.revision = 'b'.repeat(64);
  await button(page, 'Refresh').click();
  await expect(button(page, 'Radar source · Receiver')).toBeVisible();
  await expect(page.locator('.amount a')).toHaveCount(0);
  expect(await page.evaluate(() => document.body.scrollWidth)).toBe(360);
});

test('demo and unprivileged sessions cannot request ADSB.fi', async ({ page }) => {
  await page.goto('./');
  await button(page, 'Radar source · Receiver').click();
  await expect(button(page, 'Use ADSB.fi')).toBeDisabled();
  const post = (body: object) =>
    page.evaluate(
      async (data) =>
        (
          await fetch('/dashboard/api', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'X-Dashboard': '1' },
            body: JSON.stringify(data),
          })
        ).status,
      body,
    );
  for (const role of ['Admin', 'Operator', 'Viewer']) {
    expect(await post({ op: 'role', role })).toBe(200);
    expect(await post({ op: 'adsbfi', version: 'v3', revision: 'a'.repeat(64) })).toBe(403);
    if (role !== 'Admin') {
      await page.reload();
      await expect(button(page, 'Expand radar')).toBeVisible();
      await expect(button(page, 'Radar source · Receiver')).toHaveCount(0);
    }
  }
});

test('the station coalesces requests across tabs and honours a provider backoff', async () => {
  let calls = 0;
  const read = createOpenDataReader(async () => {
    calls++;
    return { status: 'limited', retryAfter: 120 } as OpenDataFrame;
  });
  const results = await Promise.all([read('v2', 'A'), read('v2', 'A')]);
  expect(results[0]).toEqual({ status: 'limited', retryAfter: 120 });
  expect(results[1]).toEqual(results[0]);
  expect(await read('v3', 'A')).toMatchObject({ status: 'limited' });
  expect(calls).toBe(1);

  const projected = createOpenDataReader(async () => ({
    status: 'live',
    contacts: [track],
    time: Date.now(),
  }));
  await projected('v3', 'A');
  expect(await projected('v3', 'B')).toMatchObject({ status: 'limited' });
});

test('an estimate compares matching counters at provider time and leaves gaps on loss', () => {
  const monitor = createOpenDataMonitor();
  const snapshot = (time: number, messages: Record<string, number | undefined>) =>
    monitor({
      status: 'live',
      time,
      contacts: Object.entries(messages).map(([id, count]) => ({ ...track, id, messages: count })),
    });
  expect(snapshot(1000, { A: 50, B: 998, C: 3, D: 500 }).estimate).toBeUndefined();
  const second = snapshot(3500, { A: 75, B: 12, C: 8, E: 100000, F: undefined });
  expect(second.estimate).toMatchObject({ rate: 12, seconds: 2.5 });
  expect([...second.estimate!.byId]).toEqual([
    ['A', 10],
    ['C', 2],
  ]);
  expect(snapshot(3500, { A: 0 })).toBe(second);
  expect(snapshot(1200, { A: 0 })).toBe(second);
  const quiet = snapshot(8500, { A: 75, B: 12, C: 8, G: 123 });
  expect(quiet.estimate?.rate).toBe(0);
  expect(quiet.history.map((s) => s.rate)).toEqual([null, 12, 0]);
  expect(snapshot(13500, { A: 4, C: undefined, G: NaN }).estimate).toBeUndefined();
  expect(snapshot(18500, { A: -1, C: 10 }).estimate).toBeUndefined();
  expect(snapshot(33500, { A: 12, C: 15 }).estimate).toBeUndefined();
  expect(snapshot(38500, { C: 20 }).estimate?.rate).toBe(1);
  expect(monitor({ status: 'unavailable' }).estimate).toBeUndefined();
  expect(snapshot(43500, { C: 25 }).estimate).toBeUndefined();
  expect(snapshot(48500, {}).estimate).toBeUndefined();
  expect(snapshot(53500, { C: 40 }).estimate).toBeUndefined();
  expect(snapshot(1000000, { C: 1000 }).history).toEqual([{ time: 1000000, rate: null }]);
  expect(monitor()).toEqual({ history: [] });
  expect(snapshot(1003000, { C: 1010 }).estimate).toBeUndefined();
});

test('the chart and both radar views share one stream and retain local history', async ({
  page,
}) => {
  const { requests } = await station(page, true, (sample) => [
    {
      ...track,
      category: 'A1',
      typeCode: 'C172',
      track: null,
      nm: 25,
      bearing: 20,
      messages: 100 + sample * 7,
    },
    {
      ...track,
      id: '123456',
      call: 'JET456',
      typeCode: 'B77W',
      track: 0,
      bearing: 180,
      nm: 126,
      messages: sample * 35,
    },
    {
      ...track,
      id: 'A00001',
      call: 'RST111',
      category: 'A7',
      track: null,
      calculatedTrack: 220,
      bearing: 270,
      messages: 20000 - sample,
    },
  ]);
  await page.goto('./');
  await button(page, '30m').click();
  await button(page, 'Radar source · Receiver').click();
  await button(page, 'Use ADSB.fi').click();
  const chart = page.locator('.chart');
  const rate = chart.locator('strong');
  await expect(rate).toHaveText('—');
  await expect(chart).toContainText('Waiting for a second ADSB.fi snapshot');
  await expect(button(page, 'Inspect TEST123').locator('.aircraft-icon')).toHaveAttribute(
    'data-direction',
    'unknown',
  );
  await expect(button(page, 'Inspect RST111').locator('.aircraft-icon')).toHaveAttribute(
    'data-direction',
    '220',
  );
  await expect(button(page, 'Inspect JET456')).toHaveCount(0);
  await expect(page.locator('.gridlines .distance').filter({ hasText: /^25$/ })).toHaveAttribute(
    'text-anchor',
    'end',
  );
  await expect(page.locator('.gridlines .distance').filter({ hasText: /^50$/ })).toHaveAttribute(
    'text-anchor',
    'start',
  );
  await expect(rate).toHaveText('8.4', { timeout: 9000 });
  expect(requests).toHaveLength(2);
  await expect(chart).toContainText('2 tracks');
  await expect(page.locator('.readout .track-rate')).toContainText('1.4');
  await expect(button(page, 'Inspect TEST123')).toHaveAccessibleDescription(
    /C172.*Direction unknown.*1\.4 msg\/s/,
  );
  await expect(page.locator('.indicators strong').first()).toHaveText('127');
  await expect(chart.locator('.point')).toBeVisible();
  const slider = chart.getByRole('slider');
  await slider.focus();
  await expect(slider).toHaveAttribute('aria-valuetext', /≈ 8.4 msg\/s/);
  await slider.press('ArrowLeft');
  await expect(slider).toHaveAttribute('aria-valuetext', /No data/);
  await slider.press('ArrowRight');
  await expect(chart.locator('.tooltip')).toContainText('≈ 8.4 msg/s');
  await button(page, '5m').click();
  await expect(button(page, '5m')).toHaveAttribute('aria-pressed', 'true');
  await button(page, 'About the ADSB.fi estimate').click();
  const info = page.getByRole('dialog', { name: 'ADSB.fi message rate' });
  await expect(info).toContainText('2 of 3 tracks');
  await expect(info).toContainText('5 seconds');
  await expect(info).toContainText("receiver's own rate");
  await page.keyboard.press('Escape');
  await button(page, 'Expand radar').click();
  const radar = page.getByRole('dialog', { name: 'Expanded radar' });
  await expect(radar.locator('.list-footer')).toContainText('≈ 8.4 msg/s');
  await radar.getByLabel('Find aircraft').fill('b77w');
  await expect(radar.locator('button.columns')).toHaveCount(1);
  await radar.getByRole('button', { name: /Show JET456 on scope/ }).click();
  await expect(radar.locator('.aircraft.active .aircraft-icon')).toHaveAttribute(
    'data-shape',
    'heavy',
  );
  await expect(radar.locator('.readout .track-rate')).toContainText('7');
  await button(page, 'Exit expanded radar').click();
  await expect(button(page, '5m')).toHaveAttribute('aria-pressed', 'true');
  await button(page, 'Radar source · ADSB.fi').click();
  await button(page, 'Use receiver').click();
  await expect(chart).toContainText('Message rate');
  await expect(button(page, '30m')).toHaveAttribute('aria-pressed', 'true');
  await expect(chart).not.toContainText('ADSB.fi');
  await expect(page.locator('.readout .track-rate')).toHaveCount(0);
});

test('busy traffic fits the smallest layout and a paused source clears its rates', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 760 });
  const { requests, options } = await station(page, true, (sample) =>
    Array.from({ length: 400 }, (_, i) => ({
      ...track,
      id: (0xa00000 + i).toString(16),
      call: i === 0 ? 'ABCDE12345' : 'TEST' + i,
      typeCode: 'B77W',
      track: i % 2 ? 0 : null,
      nm: 1 + i / 5,
      bearing: (i * 137.5) % 360,
      messages: (65 + (i === 0 ? 1 : 0)) * sample,
    })),
  );
  await page.goto('./');
  await button(page, 'Radar source · Receiver').click();
  await button(page, 'Use ADSB.fi').click();
  const chart = page.locator('.chart');
  await expect(chart.locator('.legend strong')).toHaveText('5,200.2', { timeout: 9000 });
  await expect(page.locator('.aircraft svg')).toHaveCount(400);
  await expect(page.locator('.aircraft svg[data-direction="unknown"]')).toHaveCount(200);
  for (const width of [320, 360, 731, 1440]) {
    await page.setViewportSize({ width, height: 780 });
    const issues = await page.evaluate(() => {
      const rect = (selector: string) => document.querySelector(selector)!.getBoundingClientRect();
      const call = rect('.readout div:first-child');
      const rate = rect('.readout .track-rate');
      const estimate = rect('.chart .about');
      const value = rect('.chart .legend strong');
      return {
        overlap: call.right > rate.left,
        wrap: estimate.top >= value.bottom,
        overflow: document.body.scrollWidth > innerWidth,
      };
    });
    expect(issues, String(width)).toEqual({ overlap: false, wrap: false, overflow: false });
  }
  await page.evaluate(() => {
    Object.defineProperty(document, 'hidden', { value: true, configurable: true });
    document.dispatchEvent(new Event('visibilitychange'));
  });
  await expect(chart.locator('.legend strong')).toHaveText('—');
  await expect(chart.locator('.plot')).toHaveCount(0);
  await expect(page.locator('.aircraft')).toHaveCount(0);
  options.status = 'limited';
  await page.evaluate(() => {
    Object.defineProperty(document, 'hidden', { value: false, configurable: true });
    document.dispatchEvent(new Event('visibilitychange'));
  });
  await expect(chart).toContainText('Rate limited');
  expect(requests.length).toBeGreaterThanOrEqual(3);
});
