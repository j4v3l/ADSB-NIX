import type { Telemetry } from './model';

// Receiver totals include aircraft with no plotted position and those outside the scope.
export const bands = [
  { min: 0, name: 'Quiet', day: '#47627e', night: '#aec5dc' },
  { min: 1, name: 'Light', day: '#654bad', night: '#c0b1ff' },
  { min: 5, name: 'Moderate', day: '#205eb2', night: '#91beff' },
  { min: 20, name: 'Active', day: '#006c81', night: '#6dd6ea' },
  { min: 50, name: 'Busy', day: '#0a6c52', night: '#79dbb3' },
];
const unavailable = { name: 'Unavailable', day: '#59636c', night: '#b8c3cb' };

export function aircraftActivity(telemetry: Telemetry, offline: boolean) {
  const count = telemetry.metrics.aircraft;
  if (offline || telemetry.localReceiver === 'stale' || !Number.isSafeInteger(count) || count < 0)
    return { count: null, band: unavailable };
  return { count, band: bands.findLast((band) => count >= band.min)! };
}
