import { test, expect } from '@playwright/test';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync, symlinkSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { scanReceivers } from '../src/lib/server/usb';
import { missingReceivers } from '../src/lib/model';

test('USB scan includes supported tuners only and handles duplicates, driver binding and unplugging', async () => {
  const root = mkdtempSync(join(tmpdir(), 'dashboard-usb-'));
  function add(port: string, product: string, serial: string, pid = '2838') {
    const path = join(root, port);
    mkdirSync(path);
    for (const [key, value] of Object.entries({
      idVendor: '0bda',
      idProduct: pid,
      product,
      serial,
      manufacturer: 'Radio',
    }))
      writeFileSync(join(path, key), value + '\n');
  }
  try {
    add('2-1.1', 'FlyCatcher_ADS_B', '00000002');
    add('2-1.2', 'FlyCatcher_UAT', '00000001');
    add('2-4', 'keyboard', 'not-a-receiver', '1234');
    mkdirSync(join(root, '2-1.1:1.0'));
    symlinkSync('../../drivers/dvb_usb_rtl28xxu', join(root, '2-1.1:1.0', 'driver'));
    const first = await scanReceivers(root);
    expect(first.source).toBe('usb');
    expect(first.devices).toHaveLength(2);
    expect(first.devices[0]).toMatchObject({
      band: '1090',
      serial: '00000002',
      dvb: true,
      problem: '',
    });
    expect(first.devices[1]).toMatchObject({ band: '978', serial: '00000001', dvb: false });
    add('2-5', 'RTL2832U', '00000001', '2832');
    add('2-6', 'SDR', '', '283f');
    add('2-7', 'SDR', 'bad value');
    expect((await scanReceivers(root)).devices.map((d) => d.problem)).toEqual([
      '',
      'Duplicate serial',
      'Duplicate serial',
      'No serial',
      'Unsupported serial',
    ]);
    rmSync(join(root, '2-5'), { recursive: true });
    expect((await scanReceivers(root)).devices[1].problem).toBe('');
    const settings = { sdr: '00000002', uatSerial: '00000001', dump978: true };
    expect(missingReceivers(settings, first)).toEqual([]);
    rmSync(join(root, '2-1.2'), { recursive: true });
    const disconnected = await scanReceivers(root);
    expect(missingReceivers(settings, disconnected)).toEqual([{ band: '978', serial: '00000001' }]);
    expect(missingReceivers({ ...settings, dump978: false }, disconnected)).toEqual([]);
    expect(missingReceivers(settings, { ...disconnected, source: 'unavailable' })).toEqual([]);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
  expect((await scanReceivers(root)).source).toBe('unavailable');
});

test('receiver selection, conflict checks, manual mode and rescanning preserve the draft', async ({
  page,
}) => {
  await page.goto('./#Receiver');
  const main = page.getByLabel('1090 MHz receiver');
  const secondary = page.getByLabel('978 MHz receiver');
  await expect(main).toContainText('DEMO1090');
  await expect(secondary).toContainText('DEMO978');
  await main.click();
  await page.getByRole('option', { name: /DEMO978/ }).click();
  await expect(page.getByRole('alert')).toContainText('different radio');
  await page.getByRole('button', { name: 'Match by device name' }).click();
  await expect(main).toContainText('DEMO1090');
  await secondary.click();
  await page.getByRole('option', { name: 'Enter serial manually' }).click();
  const input = page.getByLabel('978 MHz serial');
  await input.fill('009978');
  await page.locator('#edit-range').fill('357');
  const scan = page.waitForResponse((r) => r.request().postData() === '{"op":"scan"}');
  await page.getByRole('button', { name: 'Rescan USB' }).click();
  expect((await (await scan).json()).devices).toHaveLength(2);
  await expect(input).toHaveValue('009978');
  await expect(page.locator('#edit-range')).toHaveValue('357');
  await secondary.click();
  await page.getByRole('option', { name: /DEMO978/ }).click();
  await expect(input).toHaveCount(0);
  await expect(page.getByRole('alert')).toHaveCount(0);
});

test('scope range, flight selection and telemetry work together', async ({ page }) => {
  await page.goto('./');
  const scope = page.getByRole('region', { name: 'Aircraft scope' });
  await scope.getByRole('button', { name: '200 nautical miles' }).click();
  await expect(scope.getByText('112 IN RANGE')).toBeVisible();
  await scope.getByRole('button', { name: '100 nautical miles' }).click();
  await expect(scope.getByText('25 IN RANGE')).toBeVisible();
  const open = scope.getByRole('button', { name: 'Aircraft list' });
  await open.click();
  const dialog = page.getByRole('dialog', { name: 'Aircraft list' });
  const search = dialog.getByLabel('Find aircraft');
  await expect(search).toBeFocused();
  await expect(dialog.locator('button.columns')).toHaveCount(24);
  await dialog.locator('.modal-body').evaluate((el) => (el.scrollTop = el.scrollHeight));
  await expect(dialog.locator('button.columns')).toHaveCount(48);
  await search.fill('zzzzzzz');
  await expect(dialog.getByText('No matching aircraft.')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(open).toBeFocused();
  await scope.getByLabel('Inspect aircraft').click();
  await search.fill('aal739');
  await dialog.getByRole('button', { name: 'Show AAL739 on scope' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(scope.locator('button.aircraft.active')).toHaveAccessibleName('Inspect AAL739');
  await scope.getByRole('button', { name: '50 nautical miles' }).click();
  await expect(scope.locator('button.aircraft.active')).toHaveAccessibleName('Inspect UAL716');
});
test('scope colors follow theme and distinguish hover, keyboard focus and selection', async ({
  page,
}) => {
  await page.goto('./');
  const scope = page.getByRole('region', { name: 'Aircraft scope' });
  const sample = () =>
    scope.evaluate((el) => {
      const style = (query: string) => getComputedStyle(el.querySelector(query)!);
      return {
        surface: getComputedStyle(el).backgroundColor,
        grid: style('.gridlines g').stroke,
        tick: style('.gridlines path[stroke]').stroke,
        north: style('.gridlines text:not(.distance)').fill,
        marker: style('.gridlines > circle[r="6"]').stroke,
        track: style('.aircraft:not(.active)').color,
        selected: style('.aircraft.active').color,
        readout: style('.readout').backgroundColor,
      };
    });
  const theme = async (name: string) => {
    await page.getByRole('button', { name, exact: true }).click();
    return sample();
  };
  const light = await theme('Light');
  const dark = await theme('Dark');
  for (const item of Object.keys(light) as (keyof typeof light)[])
    expect(light[item], item).not.toBe(dark[item]);
  await page.emulateMedia({ colorScheme: 'light' });
  expect(await theme('System')).toEqual(light);
  await page.emulateMedia({ colorScheme: 'dark' });
  expect(await sample()).toEqual(dark);
  const preview = scope.getByRole('button', { name: 'Inspect AAL739' });
  await preview.hover();
  const hover = await preview.evaluate((el) => getComputedStyle(el).color);
  expect(hover).not.toBe(dark.track);
  expect(hover).not.toBe(dark.selected);
  await expect(preview.locator('span')).toBeVisible();
  await expect(preview).toHaveAttribute('aria-pressed', 'false');
  await page.mouse.move(0, 0);
  await scope.locator('.aircraft.active').focus();
  await page.keyboard.press('ArrowRight');
  await expect(preview).toBeFocused();
  await expect(preview).toHaveAttribute('aria-pressed', 'true');
});

test('expanded radar keeps the selected flight, range and keyboard focus', async ({ page }) => {
  await page.goto('./');
  const open = page.getByRole('button', { name: 'Expand radar' });
  await open.click();
  const dialog = page.getByRole('dialog', { name: 'Expanded radar' });
  await expect(dialog.getByRole('button', { name: 'Exit expanded radar' })).toBeFocused();
  const search = dialog.getByLabel('Find aircraft');
  await search.fill('AAL739');
  await dialog.getByRole('button', { name: 'Show AAL739 on scope' }).click();
  await expect(dialog.locator('.aircraft.active')).toHaveAccessibleName('Inspect AAL739');
  await dialog.getByRole('button', { name: '200 nautical miles' }).click();
  await search.focus();
  await page.keyboard.press('Escape');
  await expect(search).toHaveValue('');
  for (const [width, height] of [
    [1280, 720],
    [844, 390],
    [390, 844],
    [320, 568],
  ]) {
    await page.setViewportSize({ width, height });
    expect(await dialog.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
    await expect(dialog.locator('.screen')).toBeInViewport();
    await expect(dialog.getByRole('button', { name: 'Close', exact: true })).toBeInViewport();
    await expect(dialog.locator('.columns').first()).toBeInViewport();
  }
  await page.keyboard.press('Escape');
  await expect(open).toBeFocused();
  await expect(page.locator('.aircraft.active')).toHaveAccessibleName('Inspect AAL739');
  await expect(page.getByRole('button', { name: '200 nautical miles' })).toHaveAttribute(
    'aria-pressed',
    'true',
  );
});
