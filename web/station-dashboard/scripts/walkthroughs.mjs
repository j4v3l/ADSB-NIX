// Silent, paced browser recordings. The caller enforces the sample inventory
// and same-origin request policy used by the screenshot gallery.
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { join } from 'node:path';

export async function walkthrough(page, go, scratch, clip) {
  const watch = (ms) => page.waitForTimeout(ms);
  const visit = async (target, ms) => {
    await target.hover();
    await watch(300);
    await target.click();
    await watch(ms);
  };
  const click = (name, ms = 1400) => visit(page.getByRole('button', { name, exact: true }), ms);
  const close = async () => {
    await page.keyboard.press('Escape');
    await watch(550);
  };
  const begin = async (name) => {
    await go('Overview');
    await page.evaluate(() => document.fonts.ready);
    await page.locator('.aircraft.active').waitFor();
    await page.screencast.start({
      path: join(scratch, name + '.webm'),
      size: page.viewportSize(),
      quality: 95,
      fps: 24,
    });
    await page.screencast.showActions({
      cursor: 'pointer',
      duration: 480,
      style: {
        highlight: 'outline: 2px solid #e85422; border-radius: 5px',
        point: 'background:#e85422; width:7px; height:7px; border-radius:50%',
        title: 'display:none',
      },
    });
    await watch(2000);
  };
  const end = async (name) => {
    await page.screencast.hideActions();
    await page.screencast.stop();
    await promisify(execFile)('ffmpeg', [
      '-nostdin',
      '-v',
      'error',
      '-i',
      join(scratch, name + '.webm'),
      '-an',
      '-map_metadata',
      '-1',
      '-pix_fmt',
      'yuv420p',
      '-c:v',
      'libx264',
      '-crf',
      '18',
      '-preset',
      'veryfast',
      '-threads',
      '4',
      '-movflags',
      '+faststart',
      join(scratch, 'station-' + name + '.mp4'),
    ]);
    console.log('Recorded ' + name);
  };

  await begin(clip);
  if (clip === 'preferences') {
    await click('1090 MHz reception', 2800);
    await close();
    await click('My account', 1600);
    await visit(page.getByRole('combobox', { name: 'Flight units' }), 750);
    await visit(page.getByRole('option', { name: 'Metric', exact: true }), 1000);
    await click('400 km', 800);
    await click('15 min', 1000);
    await visit(page.getByRole('combobox', { name: 'Color scheme' }), 750);
    await visit(page.getByRole('option', { name: 'Dark', exact: true }), 1300);
    await click('Overview', 2300);
    await click('Flights · Aircraft list', 2400);
    await close();
    return end(clip);
  }
  await click('Expand radar', 1700);
  const radar = page.getByRole('dialog', { name: 'Expanded radar' });
  await visit(radar.getByLabel('200 nautical miles'), 2000);
  await visit(radar.getByLabel('100 nautical miles'), 1600);
  await click('Exit expanded radar', 700);
  await click('View networks', 2100);
  await close();
  await click('Feeders', 1500);
  await click('Configure OpenSky Network', 2250);
  await close();
  await click('GPS', 1900);
  await click('Use GPS fix', 1850);
  await close();
  await click('Applications', 1300);
  await click('Available', 1900);
  await click('Dark', 800);
  await click('Receiver', 1200);
  await page.locator('#edit-range').fill('240');
  await watch(1000);
  await click('Changes', 1350);
  await click('Review changes', 1650);
  await click('Build configuration', 1550);
  await click('Start test', 2000);
  await click('Roll back now', 1150);
  await click('Roll back', 1400);
  await click('Overview', 2400);
  await end(clip);
}
