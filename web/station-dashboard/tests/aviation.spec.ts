import { test, expect, type Page } from '@playwright/test';
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { applications } from '../src/lib/applications';
import { scanReceivers } from '../src/lib/server/usb';
import {
  apps,
  appKeys,
  assignments,
  dependencies,
  direct,
  expandLegacy,
  fields,
  indexConflict,
  invalid,
  legacyFeeds,
  missingReceivers,
  networkStatus,
  type Snapshot,
} from '../src/lib/model';
import legacy from '../../../tests/fixtures/station/hosts/adsb-station/station.json' with { type: 'json' };
import demo from '../src/lib/server/sample.json' with { type: 'json' };

test.afterEach(async ({ page }) => {
  expect(await page.pageErrors()).toEqual([]);
});

const sample = legacy.settings;
const settings = expandLegacy(sample);
const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
const openCatalog = async (page: Page) => {
  await page.goto('./#Applications');
  await button(page, 'Available').click();
};

test('legacy shares migrate independently and only live connection evidence is shown', () => {
  expect(Object.keys(direct)).toHaveLength(17);
  expect(Object.keys(apps)).toHaveLength(23);
  expect(legacyFeeds).toHaveLength(5);
  for (const old of [false, true]) {
    const migrated = expandLegacy({ ...sample, defaults: old, adsbx: false });
    expect(Object.keys(migrated).sort()).toEqual(Object.keys(fields).sort());
    expect(Object.keys(direct).filter((key) => migrated[key])).toEqual(old ? legacyFeeds : []);
    expect(Object.keys(apps).some((key) => migrated[key])).toBe(false);
    expect(invalid(migrated)).toBe('');
  }
  const state = {
    settings,
    mode: 'live',
    telemetry: { unit: { 'docker-ultrafeeder': 'active' } },
  } as unknown as Snapshot;
  expect(networkStatus(state, 'adsbfi')).toBe('unverified');
  state.telemetry.feedStatus = { adsbfi: 'disconnected' };
  expect(networkStatus(state, 'adsbfi')).toBe('disconnected');
  state.telemetry.feedStatus.adsbfi = 'connected';
  expect(networkStatus(state, 'adsbfi')).toBe('connected');
  expect(networkStatus(state, 'avdelphi')).toBe('off');
  expect(appKeys('radar1090', { ...settings, radar1090Secure: true })).toEqual([
    'adsb_radar1090_key',
    'adsb_radar1090_hmac',
  ]);
});

test('only compatible receivers can satisfy an assignment, including USB port identities', async () => {
  const root = mkdtempSync(join(tmpdir(), 'aviation-usb-'));
  try {
    for (const [port, id, serial] of [
      ['1-1', '1d50:60a1', 'AIRSPY SN:abcdef1234567890'],
      ['1-2', '03eb:800c', 'AIRSPY HF+ SN: 123a'],
      ['1-3.1', '1df7:3060', ''],
      ['1-4', '0403:6001', 'FT99'],
      ['1-5', '0bda:2838', 'DEMO978'],
      ['1-6', '0bda:2838', 'DEMO1090'],
    ]) {
      const dir = join(root, port);
      mkdirSync(dir);
      const [idVendor, idProduct] = id.split(':');
      for (const [file, value] of Object.entries({ idVendor, idProduct, serial }))
        writeFileSync(join(dir, file), value + '\n');
    }
    const inventory = await scanReceivers(root);
    expect(inventory.devices.map((d) => [d.family, d.serial, d.problem])).toEqual([
      ['airspy', 'abcdef1234567890', ''],
      ['airspyhf', '123a', ''],
      ['sdrplay', 'port-1-3_1', ''],
      ['beast', 'FT99', ''],
      ['rtl', 'DEMO978', ''],
      ['rtl', 'DEMO1090', ''],
    ]);
    const alternate = { ...settings, airspy: true, airspySerial: 'abcdef1234567890' };
    expect(missingReceivers(alternate, inventory)).toHaveLength(0);
    expect(missingReceivers({ ...alternate, airspySerial: 'FT99' }, inventory)).toHaveLength(1);
    expect(assignments(alternate).some((d) => d.key === 'sdr')).toBe(false);
    expect(invalid({ ...alternate, network1090: true })).toContain('one 1090');
    expect(indexConflict({ ...settings, sdr: '0', xng: true, xngSerial: 'DEMO1090' })).toBe(true);
    expect(dependencies('jaero', settings)).toContain('sdrreceiver');
    expect(dependencies('jaero', { ...settings, jaeroHost: 'remote.test' })).not.toContain(
      'sdrreceiver',
    );
    expect(dependencies('xng', { ...settings, xngMode: 'vdl2' })).toEqual([
      'acarshub',
      'acarsrouter',
    ]);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test('viewers can open installed read-only tools and cannot edit or open remote desktops', async ({
  page,
}) => {
  const live: Pick<Snapshot, 'user' | 'settings'> = {
    settings: { ...settings, acarshub: true, jaero: true },
    user: { name: 'operator', role: 'Viewer' },
  };
  const links = applications(live);
  expect(links.find((l) => l.service === 'acarshub')?.href).toBe('/dashboard/apps/acarshub');
  expect(links.find((l) => l.service === 'jaero')).toBeUndefined();
  live.user!.role = 'Admin';
  expect(applications(live).find((l) => l.service === 'jaero')?.href).toBe('/dashboard/apps/jaero');
  await page.route('**/dashboard/api', async (r) => {
    const response = await r.fetch();
    const data: Snapshot = await response.json();
    data.user!.role = 'Viewer';
    data.settings.acarshub = true;
    data.settings.jaero = true;
    await r.fulfill({ response, json: data });
  });
  await page.goto('./#Applications');
  await expect(page.getByText('ACARS Hub', { exact: true })).toBeVisible();
  await expect(page.getByText('JAERO', { exact: true })).toHaveCount(0);
  await expect(button(page, 'Available')).toHaveCount(0);
  await expect(page.locator('.entry button')).toHaveCount(0);
});

test('receiver setup respects occupied devices, stages dependencies once and supports cancellation', async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 690 });
  await openCatalog(page);
  await page.getByLabel('Search applications').fill('acarsdec');
  const setup = button(page, 'Set up acarsdec');
  await setup.click();
  const modal = page.getByRole('dialog');
  await expect(modal).toContainText('ACARS Hub and ACARS Router');
  await modal.locator('#edit-acarsdecSerial').click();
  await expect(page.getByRole('option', { name: /DEMO1090/ })).toBeDisabled();
  await page.getByRole('option', { name: 'Enter serial manually' }).click();
  await modal.locator('input#edit-acarsdecSerial').fill('DEMO978');
  await button(page, 'Add 3 to draft').click();
  await expect(modal.getByRole('alert')).toContainText('already assigned');
  await button(page, 'Cancel').click();
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await setup.click();
  await modal.locator('#edit-acarsdecSerial').click();
  await page.getByRole('option', { name: 'Enter serial manually' }).click();
  await modal.locator('input#edit-acarsdecSerial').fill('DEMO3');
  await button(page, 'Add 3 to draft').click();
  await expect(modal).toHaveCount(0);
  await expect(page.locator('.toast')).toContainText('acarsdec updated in your draft.');
  await button(page, 'Installed').click();
  const installed = Object.keys(apps).filter(
    (key) => demo.settings[key as keyof typeof demo.settings],
  );
  await expect(page.locator('.entry')).toHaveCount(installed.length + 3);
  for (const name of ['acarsdec', 'ACARS Hub', 'ACARS Router'])
    await expect(button(page, 'Configure ' + name)).toBeVisible();
  await button(page, 'Configure ACARS Router').click();
  await modal.locator('#edit-acarsrouter').click();
  await expect(modal.getByRole('alert')).toContainText('Disable acarsdec first');
  await button(page, 'Cancel').click();
  expect(await page.evaluate(() => document.body.scrollWidth)).toBe(375);
  await button(page, 'Review changes').click();
  await expect(modal).toContainText('DEMO3');
  await expect(modal).toContainText('ACARS Hub');
});

test('a community feed subset is independent of other networks and keeps its MLAT switches', async ({
  page,
}) => {
  await page.goto('./#Feeders');
  const group = page.getByRole('checkbox', { name: 'Community feeds' });
  await expect(group).toHaveAttribute('aria-checked', 'true');
  await page.locator('#edit-adsbfi').click();
  await expect(group).toHaveAttribute('aria-checked', 'mixed');
  await group.click();
  await group.click();
  await expect(group).toHaveAttribute('aria-checked', 'false');
  await expect(page.locator('#edit-adsbx')).toHaveAttribute('aria-checked', 'true');
  await page.getByLabel('Search networks').fill('aussie');
  await expect(page.locator('.provider')).toHaveCount(1);
  await page.locator('#edit-aussieadsb').click();
  await expect(page.getByRole('dialog', { name: 'AussieADSB' })).toBeVisible();
  await expect(button(page, 'Add to draft')).toBeDisabled();
  await page.locator('#edit-aussiePort').fill('31020');
  await page.locator('#edit-mlat_aussieadsb').click();
  await button(page, 'Add to draft').click();
  await expect(page.locator('#edit-aussieadsb')).toHaveAttribute('aria-checked', 'true');
  await button(page, 'Review changes').click();
  await expect(page.getByRole('dialog')).toContainText('31020');
});

test('credential values stay masked and XNG shows its local routing for the chosen mode', async ({
  page,
}) => {
  await openCatalog(page);
  await button(page, 'Set up Virtual Radar Server').click();
  const dialog = page.getByRole('dialog');
  const password = dialog.locator('input[type=password]');
  await password.fill('dummy-vrs-password');
  await button(page, 'Add to draft').click();
  await button(page, 'Set up XNG').click();
  await dialog.locator('#edit-xngMode').click();
  await page.getByRole('option', { name: 'vdl2', exact: true }).click();
  await expect(dialog.locator('#edit-xngChannels')).toHaveValue('136.975');
  await expect(dialog).toContainText('ACARS Hub and ACARS Router');
  await button(page, 'Cancel').click();
  await button(page, 'Review changes').click();
  await expect(dialog).toContainText('Virtual Radar Server');
  await expect(dialog).not.toContainText('dummy-vrs-password');
  expect(await page.evaluate(() => JSON.stringify(localStorage))).not.toContain(
    'dummy-vrs-password',
  );
});

test('the UAT indicator follows readsb while the container is still healthy', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 750 });
  let link: 'disconnected' | 'connected' = 'disconnected';
  await page.route('**/dashboard/api', async (route) => {
    const response = await route.fetch();
    const data: Snapshot = await response.json();
    if (data.telemetry) {
      data.mode = 'live';
      data.settings.dump978 = true;
      data.telemetry.health = { dump978: 'healthy' };
      data.telemetry.uatStatus = link;
    }
    await route.fulfill({ response, json: data });
  });
  await page.goto('./#Receiver');
  const indicator = page.locator('.uat-link');
  await expect(indicator).toContainText('Disconnected');
  link = 'connected';
  await page.reload();
  await expect(indicator).toContainText('Connected');
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
});

test('feeder settings stay in their dialog until staged and can be revisited from Changes or search', async ({
  page,
}) => {
  await page.goto('./#Feeders');
  const open = button(page, 'Configure ADSB.fi');
  const mlat = page.locator('#edit-mlat_adsbfi');
  await expect(mlat).toHaveCount(0);
  await open.click();
  const sharing = page.getByRole('switch', { name: 'Share with ADSB.fi' });
  await expect(sharing).toHaveAttribute('aria-checked', 'true');
  await mlat.click();
  await sharing.click();
  await button(page, 'Cancel').click();
  await expect(open).toBeFocused();
  await expect(button(page, 'Review changes')).toHaveCount(0);
  await open.click();
  await expect(sharing).toHaveAttribute('aria-checked', 'true');
  await expect(mlat).toHaveAttribute('aria-checked', 'true');
  await mlat.click();
  await button(page, 'Add to draft').click();
  await expect(open).toContainText('In draft');
  await page.locator('nav').getByRole('button', { name: 'Changes' }).click();
  await button(page, 'Edit ADSB.fi MLAT').click();
  await expect(mlat).toBeFocused();
  await expect(mlat).toHaveAttribute('aria-checked', 'false');
  await page.keyboard.press('Escape');
  await page.keyboard.press('Control+k');
  const query = page.getByRole('combobox', { name: 'Search pages and settings' });
  await query.fill('aussieadsb assigned port');
  await query.press('Enter');
  await expect(page.locator('#edit-aussiePort')).toBeFocused();
  await expect(page.getByRole('dialog')).toContainText('Register first');
});

test('a feeder configured from Applications has the same masked draft on the Feeder page', async ({
  page,
}) => {
  await openCatalog(page);
  await button(page, 'Set up Radar1090 UK').click();
  await page.locator('#edit-radar1090Secure').click();
  const pass = page.getByLabel('Radar1090 passphrase');
  await expect(pass).toHaveAttribute('type', 'password');
  await pass.fill('example-passphrase');
  await page.getByLabel('Radar1090 sharing key').fill('0x0123456789ABCDEF');
  await button(page, 'Add to draft').click();
  await page.locator('nav').getByRole('button', { name: 'Feeders' }).click();
  await expect(page.locator('#edit-radar1090')).toHaveAttribute('aria-checked', 'true');
  await button(page, 'Configure Radar1090 UK').click();
  await expect(pass).toHaveValue('');
  await expect(pass).toHaveAttribute('placeholder', /In draft/);
  await pass.fill('discard-me');
  await page.keyboard.press('Escape');
  await page.locator('nav').getByRole('button', { name: 'Secrets' }).click();
  await expect(page.locator('#sec-adsb_radar1090_hmac')).toHaveValue('example-passphrase');
  await button(page, 'Review changes').click();
  await expect(page.getByRole('dialog')).not.toContainText('example-passphrase');
  await expect(page.getByRole('dialog')).not.toContainText('0x0123456789ABCDEF');
});

test('operator can adjust a feeder on mobile without seeing or changing its secrets', async ({
  page,
}) => {
  await page.goto('./#Feeders');
  await page.getByRole('combobox', { name: 'Demo role' }).click();
  await page.getByRole('option', { name: 'Operator' }).click();
  await expect(button(page, 'Expand radar')).toBeVisible();
  await page.locator('nav').getByRole('button', { name: 'Feeders' }).click();
  await page.setViewportSize({ width: 320, height: 535 });
  await button(page, 'Configure RadarVirtuel').click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.locator('input[type=password]')).toHaveCount(0);
  await expect(dialog).toContainText('An administrator adds credentials');
  await page.locator('#edit-radarvirtuelLabel').fill('bad name');
  await expect(button(page, 'Add to draft')).toBeDisabled();
  await page.locator('#edit-radarvirtuelLabel').fill('STATION1');
  await page.locator('#edit-radarvirtuelMlat').click();
  await expect(button(page, 'Add to draft')).toBeInViewport({ ratio: 1 });
  expect(await dialog.evaluate((d) => d.scrollWidth <= d.clientWidth)).toBe(true);
  await button(page, 'Add to draft').click();
  await button(page, 'Configure RadarVirtuel').click();
  await expect(page.locator('#edit-radarvirtuelLabel')).toHaveValue('STATION1');
  await expect(page.getByRole('switch', { name: 'Share with RadarVirtuel' })).toHaveAttribute(
    'aria-checked',
    'false',
  );
});
