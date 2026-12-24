export type Satellite = {
  system: string;
  id: number;
  az: number | null;
  el: number | null;
  signal: number | null;
  used: boolean;
};

export type Sky = {
  visible: number | null;
  used: number | null;
  hdop: number | null;
  vdop: number | null;
  pdop: number | null;
  satellites: Satellite[];
};

export type Position = { lat: number; lon: number; altitude: number | null };
export type GPSFrame = {
  time: number;
  connected: boolean;
  status:
    'absent' | 'offline' | 'waiting' | 'searching' | 'stale' | 'invalid' | 'clock' | '2d' | '3d';
  device: {
    name: string;
    usbId?: string;
    port?: string;
    path: string | null;
    driver?: string;
    baud?: number;
  } | null;
  sky: Sky | null;
  position: Position | null;
  fixTime?: number;
  age?: number;
  horizontal?: number | null;
  vertical?: number | null;
  speed?: number | null;
  track?: number | null;
};

export const altitudeKey = 'adsb_location_altitude_meters';
export const latitudeKey = 'adsb_location_latitude';
export const longitudeKey = 'adsb_location_longitude';

export const statusText = {
  absent: [
    'No GPS detected',
    'Plug a u-blox USB receiver into the station. For a VM, pass the device through to the guest.',
  ],
  offline: [
    'GPSD offline',
    'USB detected. Check that gpsd can open the serial device and that no other program is using it.',
  ],
  waiting: [
    'Waiting for data',
    'GPSD is connected. Waiting for a position report from the receiver.',
  ],
  searching: [
    'Searching for a fix',
    'Data is arriving. Give the receiver a clear view of the sky and allow a few minutes for the first fix.',
  ],
  stale: ['Data stopped', 'The receiver stopped reporting. Check the USB connection.'],
  invalid: ['Unusable fix', 'Waiting for a complete satellite position with valid coordinates.'],
  clock: [
    'Check GPS time',
    'The fix has a missing or outdated timestamp. Check the station clock and wait for a new fix.',
  ],
  '2d': ['2D fix', 'Latitude and longitude are available. A 3D fix is needed for altitude.'],
  '3d': ['3D fix', ''],
};

export function currentFix(frame: GPSFrame | undefined, now: number) {
  if (
    !frame?.connected ||
    !frame.position ||
    !frame.fixTime ||
    !['2d', '3d'].includes(frame.status) ||
    now - frame.time > 5000 ||
    now - frame.fixTime > 10000 ||
    frame.fixTime - now > 5000
  )
    return false;
  const { lat, lon } = frame.position;
  return (
    Number.isFinite(lat) && Math.abs(lat) <= 90 && Number.isFinite(lon) && Math.abs(lon) <= 180
  );
}

// The demo never connects to the computer's GPS or submits real coordinates.
export function sampleGPS(time: number): GPSFrame {
  const points = [
    [3, 326, 50, 48],
    [7, 104, 66, 46],
    [12, 251, 35, 44],
    [14, 32, 23, 43],
    [17, 174, 25, 40],
    [19, 105, 18, 39],
    [21, 12, 74, 36],
    [24, 211, 45, 34],
    [26, 299, 13, 29],
    [29, 64, 11, 25],
    [30, 146, 9, 19],
  ];
  return {
    time,
    connected: true,
    status: '3d',
    fixTime: time - 400,
    age: 0.4,
    device: {
      name: 'u-blox 7 - GPS/GNSS Receiver',
      usbId: '1546:01a7',
      port: '1-3',
      path: '/dev/ttyACM0',
      driver: 'NMEA0183',
      baud: 9600,
    },
    position: { lat: 40.641311, lon: -73.778139, altitude: 4.2 },
    horizontal: 3.1,
    vertical: 5.8,
    speed: 0,
    track: null,
    sky: {
      visible: points.length,
      used: 8,
      hdop: 0.9,
      vdop: 1.5,
      pdop: 1.7,
      satellites: points.map(([id, az, el, signal], i) => ({
        system: 'GPS',
        id,
        az,
        el,
        signal,
        used: i < 8,
      })),
    },
  };
}
