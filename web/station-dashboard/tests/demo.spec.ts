import { expect, test } from '@playwright/test';
import { direct, fields, networkStatus, type Snapshot } from '../src/lib/model';

test('the public demo and rescan use sample hardware and consistent telemetry', async ({
  page,
}) => {
  await page.goto('./');
  const request = async (op: string) => {
    const result = await page.request.post('api', {
      headers: { Origin: new URL(page.url()).origin, 'X-Dashboard': '1' },
      data: { op },
    });
    expect(result.ok()).toBeTruthy();
    return result.json();
  };
  const state: Snapshot = await request('state');
  expect(state.mode).toBe('demo');
  expect(Object.keys(state.settings).sort()).toEqual(Object.keys(fields).sort());
  expect(state.inventory?.source).toBe('sample');
  expect(state.inventory?.devices.map((device) => device.serial)).toEqual(['DEMO1090', 'DEMO978']);
  expect(await request('scan')).toMatchObject({
    source: 'sample',
    devices: state.inventory?.devices,
  });
  expect(state.system?.generation).toBeGreaterThan(0);
  expect(state.activity.entries.length).toBeGreaterThan(0);

  const { contacts, metrics, series, unit, feedStatus } = state.telemetry;
  expect(metrics.rate).toBe(series.at(-1));
  expect(metrics.positioned).toBe(contacts.length);
  expect(metrics.aircraft).toBeGreaterThanOrEqual(metrics.positioned);
  expect(new Set(contacts.map(({ id }) => id)).size).toBe(contacts.length);
  expect(contacts.map(({ typeCode }) => typeCode)).toEqual(
    expect.arrayContaining(['C172', 'B407', 'B738', 'B77W']),
  );
  expect(unit['docker-ultrafeeder']).toBe('active');
  expect(unit['readsb']).toBeUndefined();
  for (const key of Object.keys(direct)) {
    expect(feedStatus?.[key]).toBe(state.settings[key] ? 'connected' : undefined);
    expect(networkStatus(state, key)).toBe(state.settings[key] ? 'connected' : 'off');
  }
  if (state.settings.opensky) {
    expect(networkStatus(state, 'opensky')).toBe(
      state.keys.includes('adsb_opensky_serial') ? 'active' : 'failed',
    );
  }
});
