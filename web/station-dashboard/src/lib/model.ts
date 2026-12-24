import type { Preferences, SessionInfo } from './preferences';
import catalog from './catalog.json' with { type: 'json' };

export type RadioFamily = 'rtl' | 'airspy' | 'airspyhf' | 'sdrplay' | 'beast';
export type Application = {
  label: string;
  group: string;
  detail: string;
  note?: string;
  docs: string;
  settings: string[];
  requires: string[];
  when?: { field: string; value: string; requires: string };
  secrets: string[];
  web?: { port: number; listen: number; path: string; access: string };
  source1090?: boolean;
  radio?: RadioFamily;
};
export type Network = {
  host: string;
  port: number;
  mlatHost?: string;
  mlatPort?: number;
  resultPort?: number;
  note?: string;
  legacy?: boolean;
};
export const { fields, feeds, secrets, apps, direct, radioIds } = catalog as Catalog;
type Catalog = {
  apps: Record<string, Application>;
  direct: Record<string, Network>;
  radioIds: Record<RadioFamily, string[]>;
  fields: Record<
    string,
    {
      default?: Settings[string];
      frequency?: number[];
      label: string;
      section: string;
      group: string;
      kind: string;
      hint?: string;
      min?: number;
      max?: number;
      choices?: string[];
      pattern?: string;
      repository?: string;
    }
  >;
  feeds: Record<string, string[]>;
  secrets: Record<string, string>;
};
export type Settings = Record<string, string | number | boolean>;
export type Role = 'Viewer' | 'Operator' | 'Admin';
export type Mode = 'demo' | 'project' | 'live';
export type User = { name: string; role: Role };
export type Receiver = {
  port: string;
  serial: string;
  model: string;
  manufacturer: string;
  usbId: string;
  family?: RadioFamily;
  band: '1090' | '978' | null;
  problem: string;
  dvb: boolean;
};
export type Inventory = {
  source: 'usb' | 'unavailable' | 'sample';
  time: number;
  devices: Receiver[];
};
export const legacyFeeds = Object.keys(direct).filter((key) => direct[key].legacy);
export const alternateSources = [
  'network1090',
  ...Object.keys(apps).filter((key) => apps[key].source1090),
];
export const selectedSource = (settings: Settings) => alternateSources.find((key) => settings[key]);

// Pre-upgrade proposals may still have the v1 shape.
// Never silently fill gaps in a submitted v2 profile.
export function expandLegacy(settings: Settings): Settings {
  if (!Object.hasOwn(settings, 'defaults')) return settings;
  const { defaults, ...old } = settings;
  const additions = Object.entries(fields).flatMap(([key, field]) =>
    field.default === undefined
      ? []
      : [[key, legacyFeeds.includes(key) ? defaults : field.default]],
  );
  return { ...Object.fromEntries(additions), ...old };
}

export function assignments(settings: Settings) {
  const radios: { key: string; band: string; serial: string; family: RadioFamily }[] = [];
  if (!selectedSource(settings))
    radios.push({ key: 'sdr', band: '1090', serial: String(settings.sdr), family: 'rtl' });
  if (settings.dump978)
    radios.push({
      key: 'uatSerial',
      band: '978',
      serial: String(settings.uatSerial),
      family: 'rtl',
    });
  for (const [key, app] of Object.entries(apps)) {
    if (!settings[key] || !app.radio) continue;
    radios.push({
      key: key + 'Serial',
      band: app.label,
      serial: String(settings[key + 'Serial']),
      family: app.radio,
    });
  }
  return radios;
}
export const radioLabel = (band: string) => (/^\d+$/.test(band) ? band + ' MHz' : band);
export function missingReceivers(settings: Settings, inventory?: Inventory) {
  if (inventory?.source !== 'usb') return [];
  return assignments(settings)
    .filter(({ key, serial, family }) => {
      const devices = inventory.devices.filter((d) => (d.family ?? 'rtl') === family);
      // Only the original two decoders accept indices. Preserve leading zeroes in serials.
      if (
        ['sdr', 'uatSerial'].includes(key) &&
        /^(0|[1-9]\d*)$/.test(serial) &&
        Number(serial) < devices.length
      )
        return false;
      return !devices.some((d) => d.serial === serial && !d.problem);
    })
    .map(({ band, serial }) => ({ band, serial }));
}
const credentialHints: Record<string, string> = {
  adsb_rv_email: 'Use a plain email address. RadarVirtuel replaces + with an underscore.',
  adsb_radar1090_key: 'Enter 0x followed by the 16 hexadecimal digits of your sharing key.',
  adsb_radar1090_hmac: 'Use the passphrase issued for this station.',
  adsb_skydex_uuid: 'Use the UUID from your Skydex station page.',
  adsb_sdrmap_password: 'Use the password assigned by SDR Map.',
  adsb_sdrx_password: '8 letters or digits for the remote desktop.',
  adsb_jaero_password: '8 letters or digits for the remote desktop.',
  adsb_vrs_password: '12–96 letters, digits or _ . ! @ + -',
  adsb_icecast_password: '12–96 letters, digits or _ . ! @ + -',
};
export const credentialHint = (name: string) => credentialHints[name];
export function appKeys(key: string, settings: Settings) {
  return [
    ...(apps[key]?.secrets ?? feeds[key]?.slice(5) ?? []),
    ...(key === 'radar1090' && settings.radar1090Secure ? ['adsb_radar1090_hmac'] : []),
  ];
}
// Search and both feeder entry points share these settings.
export function feederSettings(key: string): string[] {
  return [
    ...(apps[key]?.settings ?? []),
    ...(direct[key]?.mlatPort ? ['mlat_' + key] : []),
    ...(key === 'aussieadsb' ? ['aussiePort'] : []),
  ];
}
export function appRequirements(key: string, settings: Settings) {
  const { requires = [], when } = apps[key] ?? {};
  return when && settings[when.field] === when.value ? [...requires, when.requires] : requires;
}

export function indexConflict(settings: Settings) {
  const claims = assignments(settings).filter((c) => c.family === 'rtl');
  return (
    claims.some((c) => !['sdr', 'uatSerial'].includes(c.key)) &&
    claims.some((c) => ['sdr', 'uatSerial'].includes(c.key) && /^(0|[1-9][0-9]?)$/.test(c.serial))
  );
}

export function dependencies(key: string, settings: Settings): string[] {
  const needed = new Set<string>();
  function visit(k: string) {
    for (const dep of appRequirements(k, settings)) {
      if (needed.has(dep)) continue;
      visit(dep);
      if (!settings[dep]) needed.add(dep);
    }
  }
  visit(key);
  return [...needed];
}

export type Contact = {
  id: string;
  call: string;
  nm: number;
  bearing: number;
  track: number | null;
  heading?: number;
  calculatedTrack?: number;
  category?: string;
  typeCode?: string;
  alt: number | null;
  speed: number | null;
};
export type Telemetry = {
  radarTime?: number;
  located?: boolean;
  localReceiver?: 'streaming' | 'stale';
  health?: Record<string, string>;
  inputStatus?: 'connected' | 'disconnected' | null;
  uatStatus?: 'connected' | 'disconnected' | null;
  feedStatus?: Record<string, 'connected' | 'disconnected'>;
  contacts: Contact[];
  unit: Record<string, string>;
  metrics: Record<string, number>;
  series: (number | null)[];
  resources: Record<string, number>;
  models: string[];
  updates: string[];
  backups: string[];
  alerts: string[];
  training: string;
  time: number;
};
export function networkStatus(snapshot: Snapshot, key: string) {
  if (!snapshot.settings[key]) return 'off';
  if (snapshot.mode === 'project') return 'enabled';
  const service = snapshot.telemetry.unit['docker-' + feeds[key][1]];
  if (service === 'failed') return service;
  if (direct[key]) return snapshot.telemetry.feedStatus?.[key] ?? 'unverified';
  return service ?? 'unknown';
}

export type OpenDataVersion = 'v3' | 'v2';
export type OpenDataFrame =
  | { status: 'live'; time: number; contacts: (Contact & { messages?: number })[] }
  | { status: 'stale' | 'unavailable' | 'missing' | 'changed' | 'denied' }
  | { status: 'limited'; retryAfter: number };

export type RadarFrame = { resources?: Telemetry['resources'] } & (
  | {
      status: 'live';
      time: number;
      located: boolean;
      metrics: Record<string, number>;
      contacts: Contact[];
    }
  | { status: 'unavailable' | 'stale' }
);
export type Proposal = { id: number; name: string; settings: Settings; revision: string };
export type SettingDiff = Record<string, [Settings[string], Settings[string]]>;
export const outcomes = {
  confirmed: 'Configuration confirmed',
  discarded: 'Build discarded',
  rolledBack: 'Previous configuration restored',
  expired: 'Trial expired. Previous configuration restored.',
  failed: 'Deployment failed',
};
export type Job = {
  stage: string;
  message: string;
  deadline?: number;
  id?: string;
  modified?: string[];
  diff?: SettingDiff;
  outcome?: keyof typeof outcomes;
  completedAt?: number;
  units?: string[];
  undo?: boolean;
};
export function changesBetween(saved: Settings, draft: Settings): SettingDiff {
  return Object.fromEntries(
    Object.keys(draft)
      .filter((key) => saved[key] !== draft[key] && Object.hasOwn(fields, key))
      .map((key) => [key, [saved[key], draft[key]]]),
  );
}
export type ActivityEntry = { id: number; name: string; action: string; time: number };
export type ActivityPage = { entries: ActivityEntry[]; more: boolean };
export type Snapshot = {
  preferences?: Preferences;
  session?: SessionInfo;
  stream?: boolean;
  welcome?: boolean;
  system?: { version: string; generation?: number; temporary: boolean };
  serverTime?: number;
  applicationHost?: string;
  mode: Mode;
  user?: User;
  setup?: boolean;
  settings: Settings;
  keys: string[];
  revision: string;
  paired?: boolean;
  keyReady: boolean;
  locationReady?: boolean;
  inventory?: Inventory;
  hardware: boolean;
  arch: string;
  community: boolean;
  telemetry: Telemetry;
  job: Job;
  activity: ActivityPage;
  proposals: Proposal[];
  users: User[];
};
export const roles: Role[] = ['Viewer', 'Operator', 'Admin'];
export const units: Record<string, string> = {
  ...Object.fromEntries(Object.entries(apps).map(([name, app]) => ['docker-' + name, app.label])),
  'docker-ultrafeeder': 'Ultrafeeder',
  readsb: 'readsb',
  'docker-dump978': 'UAT receiver',
  gpsd: 'GPS',
  grafana: 'Grafana',
  prometheus: 'Prometheus',
  caddy: 'Caddy',
  'docker-ntfy': 'ntfy',
  'docker-skystats': 'SkyStats',
  'docker-planefence': 'PlaneFence',
  'docker-wud': 'WUD',
  'docker-dozzle': 'Dozzle',
  'adsb-ml-exporter': 'ML exporter',
  'adsb-ai-exporter': 'AI exporter',
  'docker-ollama': 'Ollama',
  'adsb-assistant': 'Assistant',
  skyfeed: 'SkyFeed',
  'adsbdb-routeapi': 'ADSBDB',
  ...Object.fromEntries(
    Object.values(feeds)
      .filter((f) => f[1] !== 'ultrafeeder')
      .map((f) => ['docker-' + f[1], f[0]]),
  ),
};
export function fieldError(key: string, value: Settings[string]) {
  const field = fields[key];
  if (field.kind === 'toggle') return typeof value === 'boolean' ? '' : 'Choose on or off.';
  if (field.kind === 'number') {
    return typeof value === 'number' &&
      Number.isInteger(value) &&
      value >= field.min! &&
      value <= field.max!
      ? ''
      : 'Enter a whole number from ' + field.min + ' to ' + field.max + '.';
  }
  if (typeof value !== 'string' || !value) return 'Enter a value.';
  if (field.choices) return field.choices.includes(value) ? '' : 'Choose an available option.';
  if (!/[\r\n]/.test(value) && new RegExp('^(?:' + field.pattern + ')$').test(value)) {
    if (field.frequency) {
      const [min, max] = field.frequency;
      if (value.split(' ').some((v) => Number(v) < min || Number(v) > max))
        return 'Use frequencies between ' + min + ' and ' + max + '.';
    }
    return '';
  }
  if (field.frequency) return 'Separate up to 32 frequencies with spaces.';
  if (key === 'airspySerial' || key === 'dumphfdlSerial')
    return 'Enter up to 16 hexadecimal digits.';
  if (key.endsWith('Host')) return 'Enter a hostname or IPv4 address.';
  if (field.repository) return 'Use an image tag or a full sha256 digest.';
  if (key === 'name')
    return 'Start with a letter or number. Use up to 48 letters, numbers, spaces, dots, underscores or hyphens.';
  return 'Use up to ' + (key === 'topic' ? 64 : 32) + ' letters, numbers, underscores or hyphens.';
}

export function invalid(settings: Settings) {
  for (const [key, field] of Object.entries(fields)) {
    if (fieldError(key, settings[key]))
      return 'Check ' + field.label + ' in ' + field.section + '.';
  }
  if (Object.keys(settings).some((key) => !Object.hasOwn(fields, key)))
    return 'Unexpected setting.';
  if (alternateSources.filter((key) => settings[key]).length > 1)
    return 'Choose one 1090 MHz source.';
  if (!selectedSource(settings) && settings.dump978 && settings.sdr === settings.uatSerial)
    return 'Choose different serials for the two receivers.';
  if (settings.aussieadsb && !settings.aussiePort) return 'Enter your assigned AussieADSB port.';
  if (settings.sdrplay && !settings.sdrplayLicense)
    return 'Review the SDRplay licence before enabling it.';
  if (settings.network1090 && settings.beastHost === 'unassigned')
    return 'Enter a Beast source host.';
  for (const [key, app] of Object.entries(apps)) {
    if (!settings[key]) continue;
    const missing = dependencies(key, settings);
    if (missing.length)
      return app.label + ' requires ' + missing.map((dep) => fields[dep].label).join(', ') + '.';
    for (const name of app.settings) {
      if (settings[name] === 'unassigned')
        return 'Choose the ' + fields[name].label + ' in Applications.';
    }
  }
  if (indexConflict(settings))
    return 'Choose RTL-SDR serials in Receiver before adding another USB decoder.';
  const claims = assignments(settings);
  if (new Set(claims.map((d) => d.serial)).size !== claims.length)
    return 'Assign a different receiver to each decoder.';
  if (!settings.ollama && (settings.assistant || settings.ai))
    return 'Enable Ollama or disable the assistant and AI exporter.';
  if (settings.collect && !settings.assistant) return 'Training samples require the assistant.';
  return '';
}
export function required(settings: Settings) {
  return [
    'adsb_location_latitude',
    'adsb_location_longitude',
    'adsb_location_altitude_meters',
    'adsb_ultrafeeder_uuid',
    ...[...new Set([...Object.keys(feeds), ...Object.keys(apps)])]
      .filter((k) => settings[k] && k !== 'adsbx')
      .flatMap((k) => appKeys(k, settings)),
    ...(settings.skyfeed ? ['discord_token'] : []),
    ...(settings.skystats ? ['adsb_skystats_db_password'] : []),
  ];
}

// HTML pattern uses Unicode sets, which require literal hyphens to be escaped.
export function inputPattern(pattern?: string) {
  return pattern?.replaceAll('-]', '\\-]');
}
