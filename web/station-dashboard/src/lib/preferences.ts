export type Preferences = {
  displayName: string;
  units: 'aviation' | 'metric' | 'us';
  range: 'near' | 'standard' | 'far';
  history: 15 | 30 | 60;
  clock: 'utc' | 'local';
  reduceMotion: boolean;
};
export type AccountAction =
  | { op: 'preferences'; patch: Partial<Preferences> }
  | { op: 'changePassword'; current: string; next: string }
  | { op: 'signOutOthers' };
export type SessionInfo = { expires: number; others: number };
export const defaults: Preferences = {
  displayName: '',
  units: 'aviation',
  range: 'standard',
  history: 60,
  clock: 'utc',
  reduceMotion: false,
};

// Personal preferences never enter the station settings, deployment or export.
export function validPreferences(patch: unknown): patch is Partial<Preferences> {
  if (!patch || typeof patch !== 'object' || Array.isArray(patch)) return false;
  return Object.entries(patch).every(([key, value]) => {
    switch (key) {
      case 'displayName':
        return (
          typeof value === 'string' &&
          value.length <= 40 &&
          value.trim() === value &&
          !/[\p{Cc}\p{Cs}\p{Zl}\p{Zp}\p{Bidi_Control}]/u.test(value)
        );
      case 'units':
        return ['aviation', 'metric', 'us'].includes(value);
      case 'range':
        return ['near', 'standard', 'far'].includes(value);
      case 'history':
        return [15, 30, 60].includes(value);
      case 'clock':
        return ['utc', 'local'].includes(value);
      case 'reduceMotion':
        return typeof value === 'boolean';
      default:
        return false;
    }
  });
}

export function readPreferences(encoded?: string | null): Preferences {
  if (encoded) {
    try {
      const saved: unknown = JSON.parse(encoded);
      if (validPreferences(saved)) return { ...defaults, ...saved };
    } catch {
      // A malformed preference should never prevent signing in.
    }
  }
  return { ...defaults };
}

export function displayUnits(mode: Preferences['units']) {
  const metric = mode === 'metric';
  const distanceUnit = metric ? 'km' : mode === 'us' ? 'mi' : 'NM';
  const factor = metric ? 1.852 : mode === 'us' ? 1852 / 1609.344 : 1;
  const step = metric ? 100 : 50;
  return {
    distanceUnit,
    distanceLabel: metric ? 'kilometers' : mode === 'us' ? 'miles' : 'nautical miles',
    ranges: { near: step, standard: step * 2, far: step * 4 },
    distance: (nm: number) => nm * factor,
    range: (nm: number) => (nm * factor).toFixed(1) + ' ' + distanceUnit,
    altitude: (ft: number | null) =>
      ft == null
        ? '—'
        : Math.round(ft * (metric ? 0.3048 : 1)).toLocaleString('en-US') + (metric ? ' m' : ' ft'),
    speed: (kt: number | null) =>
      kt == null
        ? '—'
        : Math.round(kt * factor) + (metric ? ' km/h' : mode === 'us' ? ' mph' : ' kt'),
  };
}

export function clockTime(stamp: number, clock: Preferences['clock'], seconds = true) {
  const date = new Date(stamp);
  return (
    clock === 'utc' ? date.toISOString().slice(11, 19) : date.toTimeString().slice(0, 8)
  ).slice(0, seconds ? 8 : 5);
}
