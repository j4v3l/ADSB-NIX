import { readdir, readFile, readlink } from 'node:fs/promises';
import { basename, join } from 'node:path';
import { fields, radioIds, type RadioFamily, type Receiver, type Inventory } from '../model';

// Match the USB rules in modules/nixos/hardware/rtl-sdr.nix. Reading sysfs
// descriptors works while readsb/dump978 owns the tuner. Never claim a USB interface.
const supported = new Map(
  Object.entries(radioIds).flatMap(([family, ids]) =>
    ids.map((id) => [id, family as RadioFamily] as const),
  ),
);
const validSerial = new RegExp('^' + fields.sdr.pattern + '$');

async function descriptor(path: string) {
  try {
    return (await readFile(path, 'utf8'))
      .trim()
      .replace(/[\x00-\x1f\x7f]/g, '')
      .slice(0, 96);
  } catch {
    return '';
  } // Descriptors are optional, and USB devices can disappear mid-scan.
}

async function inspect(root: string, port: string): Promise<Receiver | null> {
  const path = join(root, port);
  const get = (key: string) => descriptor(join(path, key));
  const usbId = ((await get('idVendor')) + ':' + (await get('idProduct'))).toLowerCase();
  const family = supported.get(usbId);
  if (!family) return null;
  const [usbSerial, manufacturer, product, driver] = await Promise.all([
    get('serial'),
    get('manufacturer'),
    get('product'),
    readlink(join(root, port + ':1.0', 'driver')).catch(() => ''),
  ]);
  if ((await get('idProduct')) === '') return null;
  // Match the decoder serial, without the vendor prefix reported by sysfs.
  const identity =
    family === 'airspy' || family === 'airspyhf'
      ? usbSerial.replace(/^AIRSPY(?: HF\+?)? SN:\s*/i, '').replace(/^0x/i, '')
      : usbSerial;
  const serial = identity || (family === 'sdrplay' ? 'port-' + port.replaceAll('.', '_') : '');
  const model =
    family === 'beast' && !/beast/i.test(product)
      ? 'FTDI serial adapter · check for Beast'
      : product.replaceAll('_', ' ').replace(/ADS B\b/i, 'ADS-B') ||
        (family === 'rtl' ? 'RTL-SDR' : family.toUpperCase());
  const band =
    family !== 'rtl'
      ? null
      : /UAT|978/i.test(model)
        ? '978'
        : /ADS-?B|1090/i.test(model)
          ? '1090'
          : null;
  const valid =
    family === 'rtl'
      ? validSerial.test(serial)
      : family === 'airspy' || family === 'airspyhf'
        ? /^[0-9a-f]{1,16}$/i.test(serial)
        : /^[A-Za-z0-9_-]{1,64}$/.test(serial);
  const problem = !serial ? 'No serial' : !valid ? 'Unsupported serial' : '';
  return {
    port,
    serial,
    manufacturer,
    model,
    usbId,
    family,
    band,
    problem,
    dvb: basename(driver).startsWith('dvb_'),
  };
}

export async function scanReceivers(root = '/sys/bus/usb/devices'): Promise<Inventory> {
  const time = Date.now();
  let ports;
  try {
    ports = (await readdir(root)).filter((p) => /^\d+-\d+(\.\d+)*$/.test(p)).sort();
  } catch {
    return { source: 'unavailable', time, devices: [] };
  }
  const devices: Receiver[] = [];
  for (const port of ports) {
    const device = await inspect(root, port);
    if (device) devices.push(device);
  }
  for (const d of devices) {
    if (!d.problem && devices.some((other) => other !== d && other.serial === d.serial))
      d.problem = 'Duplicate serial';
  }
  return { source: 'usb', time, devices };
}

export function sampleReceivers(): Inventory {
  return {
    source: 'sample',
    time: Date.now(),
    devices: (['1090', '978'] as const).map((band, i) => ({
      port: '1-' + (i + 1),
      serial: 'DEMO' + band,
      model: band === '1090' ? 'FlyCatcher ADS-B' : 'FlyCatcher UAT',
      manufacturer: 'Nooelec',
      usbId: '0bda:2838',
      band,
      problem: '',
      dvb: false,
    })),
  };
}
