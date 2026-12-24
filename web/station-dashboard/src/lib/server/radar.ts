import { watch, type FSWatcher } from 'node:fs';
import { mode } from './backend';
import { scanReceivers } from './usb';
import { receiverStream } from './stream';

export const streaming = mode === 'live' || (mode === 'project' && !!process.env.ADSB_READSB_DIR);

function watchStation(stationChanged: () => void) {
  let watcher: FSWatcher | undefined;
  let previousUSB: string | undefined;
  let scanning = false;
  let closed = false;
  if (mode === 'live') {
    try {
      watcher = watch('/run/adsb-dashboard-events', () => stationChanged());
      watcher.on('error', () => watcher?.close());
    } catch {
      // The regular state refresh also covers older systems during upgrades.
    }
  }

  // Only notify the browser that state changed. USB serials and deployment
  // details are returned by the role-filtered state request, never this stream.
  async function checkUSB() {
    if (scanning || closed) return;
    scanning = true;
    try {
      const { devices } = await scanReceivers();
      const current = JSON.stringify(devices);
      if (previousUSB !== undefined && previousUSB !== current) stationChanged();
      previousUSB = current;
    } finally {
      scanning = false;
    }
  }
  void checkUSB();
  const usb = setInterval(checkUSB, 2000);

  return () => {
    closed = true;
    clearInterval(usb);
    watcher?.close();
  };
}

export const { get: radar, stationChanged } = receiverStream('radar', streaming, watchStation);
