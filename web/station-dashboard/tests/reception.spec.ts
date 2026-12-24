import { expect, test } from '@playwright/test';
import { reception } from '../src/lib/reception';
import type { Snapshot } from '../src/lib/model';

const sample = {
  statsTime: 1000000,
  window: 60,
  samples: 143982592,
  sampleRate: 2.4,
  lost: 0,
  dropped: 0,
  messages: 100,
  uncorrected: 98,
  signal: -18.1,
  noise: -34.2,
  peakSignal: -1.2,
  strong: 4,
};

test('only fresh local decodes can get a signal rating', () => {
  const reading = (patch: Record<string, number> = {}) =>
    reception({ ...sample, ...patch }, 1000001, false);
  expect(reading()).toMatchObject({ label: 'Good signal', margin: 16.1, strong: 4, valid: true });
  expect(reading({ signal: -24.2 }).label).toBe('Good signal');
  expect(reading({ signal: -24.3 }).label).toBe('Fair signal');
  expect(reading({ signal: -28.2 }).label).toBe('Fair signal');
  expect(reading({ signal: -28.3 }).label).toBe('Weak signal');
  expect(reading({ uncorrected: 0 }).label).toBe('Corrected only');
  expect(reading({ uncorrected: 19 }).label).toBe('Low traffic');
  expect(reading({ strong: 11 }).label).toBe('Check gain');
  expect(reading({ strong: 10 }).label).toBe('Good signal');
  expect(reading({ noise: -14.9 }).label).toBe('High noise');
  expect(reading({ dropped: 65536, lost: 131072 }).label).toBe('Sample loss');
  expect(reading({ samples: 0 }).label).toBe('No samples');
  const { signal, ...noPower } = sample;
  expect(reception(noPower, 1000001, false)).toMatchObject({ label: 'Receiving', margin: null });
  expect(reception(sample, 1025001, false)).toMatchObject({ label: 'Awaiting data', valid: false });
  expect(reception(sample, 997999, false).valid).toBe(false);
  expect(reception(sample, 1000000, true)).toMatchObject({ label: 'RX offline', valid: false });
  expect(reception({ aircraft: 150, rate: 1400, gain: 49.6 }, 1000000, false).valid).toBe(false);
  expect(reading({ messages: 0, uncorrected: 0, messages15m: 0 }).detail).toContain(
    'in 15 minutes',
  );
  expect(reading({ messages: 0, uncorrected: 0, messages15m: 85 }).detail).toContain('decoded 85');
  expect(reading({ messages: 0, uncorrected: 0, aircraft: 160, rate: 700 })).toMatchObject({
    label: 'No decodes',
    bars: 0,
    margin: null,
  });
});

test('the reception control explains a quiet radio and links to receiver settings', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 550 });
  await page.route('**/dashboard/api', async (route) => {
    const res = await route.fetch();
    const state: Snapshot = await res.json();
    const t = state.telemetry;
    t.metrics = {
      ...sample,
      statsTime: state.serverTime!,
      messages: 0,
      uncorrected: 0,
      strong: 0,
      rate: 125,
      aircraft: 45,
    };
    delete t.metrics.signal;
    delete t.metrics.peakSignal;
    await route.fulfill({ response: res, json: state });
  });
  await page.goto('./');
  const indicator = page.getByRole('button', { name: '1090 MHz reception' });
  await expect(indicator).toHaveAccessibleDescription('No decodes');
  await expect(indicator).toBeInViewport();
  await indicator.press('Enter');
  const dialog = page.getByRole('dialog', { name: '1090 MHz reception' });
  await expect(dialog).toContainText('no local Mode S messages');
  await expect(dialog).toContainText('143,982,592');
  await expect(dialog).toContainText('Accepted messages 0');
  await expect(dialog).toContainText('-34.2 dBFS');
  await dialog.locator('summary').press('Space');
  await expect(dialog.getByText(/Only local 1090/)).toBeVisible();
  expect(await dialog.evaluate((node) => node.scrollWidth - node.clientWidth)).toBe(0);
  await dialog.getByRole('button', { name: 'Receiver settings' }).click();
  await expect(page.locator('main h1')).toHaveText('Receiver');
  await expect(indicator).toHaveAccessibleDescription('No decodes');
  await indicator.click();
  await expect(dialog.getByRole('button', { name: 'Receiver settings' })).toHaveCount(0);
});

test('viewers see the local signal without receiver settings', async ({ page }) => {
  await page.goto('./');
  await page.getByRole('combobox', { name: 'Demo role' }).click();
  await page.getByRole('option', { name: 'Viewer' }).click();
  await expect(page.getByRole('combobox', { name: 'Demo role' })).toHaveText('Viewer');
  const control = page.getByRole('button', { name: '1090 MHz reception' });
  await expect(control).toHaveText('Good signal');
  await control.click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('Simulated');
  await expect(dialog).toContainText('15.8 dB');
  await expect(dialog.getByRole('button', { name: 'Receiver settings' })).toHaveCount(0);
  await page.keyboard.press('Escape');
  await expect(control).toBeFocused();
});
