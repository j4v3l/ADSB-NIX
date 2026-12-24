import { expect, test } from '@playwright/test';
import { aircraftSymbol } from '../src/lib/aircraft';
import { airframes } from '../src/lib/airframes';

test('silhouettes and relative sizes use the reported class and representative wingspans', () => {
  const symbol = (typeCode?: string, category?: string) =>
    aircraftSymbol({ typeCode, category, track: 0 });
  const bySpan = ['C172', 'B738', 'B763', 'B77W', 'A388'].map((t) => symbol(t).scale);
  for (let i = 1; i < bySpan.length; i++) expect(bySpan[i]).toBeGreaterThan(bySpan[i - 1]);
  const byCategory = ['A1', 'A2', 'A3', 'A4', 'A5'].map((c) => symbol(undefined, c).scale);
  for (let i = 1; i < byCategory.length; i++)
    expect(byCategory[i]).toBeGreaterThan(byCategory[i - 1]);
  expect(symbol('B738', 'A0')).toMatchObject({ shape: 'jet', angle: 0, hollow: false });
  expect(symbol('C172')).toMatchObject({ shape: 'light', angle: 0 });
  expect(symbol('DH8D')).toMatchObject({ shape: 'turboprop' });
  expect(symbol('B77W')).toMatchObject({ shape: 'heavy' });
  expect(symbol('F16')).toMatchObject({ shape: 'fighter' });
  expect(symbol('R44')).toMatchObject({ shape: 'rotor' });
  expect(symbol('C172', 'A7')).toEqual(
    expect.objectContaining({ shape: 'rotor', scale: symbol('R44').scale }),
  );
  expect(symbol(undefined, 'B1').shape).toBe('glider');
  expect(symbol('TWR', 'C0')).toMatchObject({ shape: 'tower', angle: null, hollow: false });
  expect(symbol('GND').shape).toBe('vehicle');
  expect(symbol(undefined, 'C2').shape).toBe('vehicle');
  expect(symbol(undefined, 'B2')).toMatchObject({ shape: 'balloon', angle: null, hollow: false });
  expect(symbol('ZZZZ', 'D0').description).toContain('size unknown');
  expect(symbol('toString', 'constructor').shape).toBe('jet');
  for (const [type, [span, weight]] of Object.entries(airframes)) {
    expect(type).toMatch(/^[A-Z0-9]{2,4}$/);
    expect(span).toBeGreaterThan(0);
    expect(weight).toBeGreaterThan(0);
    expect(symbol(type).scale).toBeGreaterThanOrEqual(0.78);
    expect(symbol(type).scale).toBeLessThanOrEqual(1.55);
  }
});

test('direction prefers ground track, then true heading, then calculated track, even for north', () => {
  const values = { track: 0, heading: 230, calculatedTrack: 15 };
  expect(aircraftSymbol(values)).toMatchObject({ angle: 0, hollow: false });
  expect(aircraftSymbol({ ...values, track: null }).description).toContain('True heading 230°');
  expect(aircraftSymbol({ track: null, calculatedTrack: 15 }).description).toContain(
    'Calculated track 015°',
  );
  expect(aircraftSymbol({ track: null })).toMatchObject({
    shape: 'jet',
    angle: null,
    hollow: true,
  });
});

test('each positioned contact has a visible icon at both sizes, in the flight list and on mobile', async ({
  page,
}) => {
  await page.goto('./');
  const checkIcons = async () => {
    const markers = page.locator('.aircraft');
    await expect(markers).toHaveCount(25);
    await expect(markers.locator('svg.aircraft-icon path')).toHaveCount(25);
    await expect(markers.locator('[data-direction="unknown"]')).toBeVisible();
    const widths = await markers
      .locator('svg.aircraft-icon')
      .evaluateAll((icons) =>
        Object.fromEntries(
          icons.map((el) => [el.getAttribute('data-shape'), el.getBoundingClientRect().width]),
        ),
      );
    expect(widths.light).toBeGreaterThan(10);
    expect(widths.jet).toBeGreaterThan(widths.light);
    expect(widths.heavy).toBeGreaterThan(widths.jet);
  };
  await checkIcons();
  await page.getByRole('button', { name: 'Expand radar' }).click();
  await checkIcons();
  await page.getByRole('button', { name: 'Exit expanded radar' }).click();
  await page.setViewportSize({ width: 360, height: 780 });
  await checkIcons();
  await page.getByRole('button', { name: 'Flights · Aircraft list' }).click();
  const dialog = page.getByRole('dialog', { name: 'Aircraft list' });
  const key = dialog.getByRole('button', { name: 'Aircraft symbols' });
  await key.click();
  const legend = page.getByRole('dialog', { name: 'Aircraft symbols' });
  await expect(legend.locator('.examples svg')).toHaveCount(5);
  await expect(legend).toContainText('An outline means the direction is unknown');
  await page.keyboard.press('Escape');
  await expect(key).toBeFocused();
  await dialog.getByLabel('Find aircraft').fill('c172');
  const light = dialog.locator('button.columns');
  await expect(light).toHaveCount(1);
  await expect(light.locator('[data-shape="light"]')).toBeVisible();
  await light.click();
  await expect(page.locator('.aircraft.active [data-shape="light"]')).toBeVisible();
  await expect(page.locator('.readout')).toContainText('C172');
  expect(await page.evaluate(() => document.body.scrollWidth)).toBe(360);
  expect(await page.pageErrors()).toEqual([]);
});
