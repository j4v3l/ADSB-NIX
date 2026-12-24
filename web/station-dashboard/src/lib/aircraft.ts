import { airframes } from './airframes';
import type { Contact } from './model';
import { formatRate } from './opendata';

// ADS-B emitter categories describe broad classes, not exact wingspans.
// The designator is a fallback for transponders that omit their category.
const categories = {
  A1: ['Light aircraft', 0.82, 'light'],
  A2: ['Small aircraft', 0.96, 'small'],
  A3: ['Large aircraft', 1.1, 'jet'],
  A4: ['High-vortex large aircraft', 1.2, 'jet'],
  A5: ['Heavy aircraft', 1.38, 'heavy'],
  A6: ['High-performance aircraft', 1, 'fighter'],
  A7: ['Rotorcraft', 1.03, 'rotor'],
  B1: ['Glider', 0.94, 'glider'],
  B2: ['Lighter than air', 0.95, 'balloon'],
  B3: ['Parachutist', 0.8, 'parachute'],
  B4: ['Ultralight', 0.8, 'glider'],
  B6: ['Unmanned aircraft', 0.86, 'drone'],
  B7: ['Space vehicle', 1.1, 'fighter'],
  C1: ['Emergency vehicle', 0.86, 'vehicle'],
  C2: ['Service vehicle', 0.86, 'vehicle'],
  C3: ['Point obstacle', 0.8, 'obstacle'],
  C4: ['Cluster obstacle', 0.8, 'obstacle'],
  C5: ['Line obstacle', 0.8, 'obstacle'],
  tower: ['Ground station', 0.86, 'tower'],
  unknown: ['Aircraft size unknown', 1, 'jet'],
} as const;

type Category = keyof typeof categories;
// Special classes and common designators outside the FAA airport table.
const special = new Map<string, Category>();
function register(category: Category, codes: string) {
  for (const code of codes.split(' ')) special.set(code, category);
}
register('A1', 'PA28 RV7');
register('A3', 'B3XM');
register('A4', 'B752 B753');
register('A5', 'C5M');
register('A6', 'F15 F16 F18 F18H F18S F22 F35');
register(
  'A7',
  'R22 R44 R66 AS50 AS55 B06 B407 B412 B429 EC30 EC35 EC45 H60 H64 H47 A109 A139 S76 S92',
);
register('B1', 'GLID');
register('B2', 'BALL BLIM');
register('C2', 'GRND GND');
register('tower', 'TWR');

function weightClass(lb?: number): Category {
  if (!lb) return 'unknown';
  if (lb < 15500) return 'A1';
  if (lb < 75000) return 'A2';
  if (lb < 300000) return 'A3';
  return 'A5';
}

export type AircraftInfo = Pick<
  Contact,
  'category' | 'typeCode' | 'track' | 'heading' | 'calculatedTrack'
>;

export function aircraftSymbol(aircraft: AircraftInfo) {
  const { category, typeCode, track, heading, calculatedTrack } = aircraft;
  const model = typeCode && Object.hasOwn(airframes, typeCode) ? airframes[typeCode] : undefined;
  const code =
    category && Object.hasOwn(categories, category)
      ? (category as Category)
      : (special.get(typeCode ?? '') ?? (model?.[2] === 'rotor' ? 'A7' : weightClass(model?.[1])));
  const [label, defaultScale, defaultShape] = categories[code];
  let scale: number = defaultScale;
  let shape: (typeof categories)[Category][2] | 'turboprop' = defaultShape;
  if (model && code >= 'A1' && code <= 'A6') {
    const [span, , engine] = model;
    // Compress real wingspans into a readable range on a dense or mobile scope.
    scale = Math.min(1.55, Math.max(0.78, 0.7 + span / 295));
    if (engine === 'prop' && (code === 'A2' || code === 'A3')) shape = 'turboprop';
    if (engine === 'jet' && code === 'A1') shape = 'small';
  }
  const fixed = ['balloon', 'parachute', 'drone', 'obstacle', 'tower'].includes(shape);
  const angle = fixed ? null : (track ?? heading ?? calculatedTrack ?? null);
  const direction = fixed
    ? ''
    : angle == null
      ? 'Direction unknown'
      : (track != null ? 'Track ' : heading != null ? 'True heading ' : 'Calculated track ') +
        String(angle % 360).padStart(3, '0') +
        '°';
  return {
    shape,
    scale,
    angle,
    hollow: !fixed && angle == null,
    description: [typeCode, label, direction].filter(Boolean).join(' · '),
  };
}

export function aircraftDescription(description: string, rate?: number) {
  return rate == null
    ? description
    : description + ' · ADSB.fi estimate ' + formatRate(rate) + ' msg/s';
}
