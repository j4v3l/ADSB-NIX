import { spawn } from 'node:child_process';
import { connect } from 'node:net';
import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import { check, Problem } from './accounts';
import sample from './sample.json';
import {
  changesBetween,
  apps,
  feeds,
  direct,
  selectedSource,
  required,
  type Settings,
  type Job,
  type Mode,
  type Inventory,
  type Contact,
  type Telemetry,
  type OpenDataVersion,
} from '../model';

type Request = {
  op: string;
  version?: OpenDataVersion;
  slug?: string;
  platform?: string;
  public?: string;
  settings?: Settings;
  revision?: string;
  keys?: Record<string, string>;
  id?: string;
  action?: string;
};
export const mode = (process.env.DASHBOARD_MODE || 'demo') as Mode;

// Repeatable, synthetic tracks. Only the local demo uses these contacts.
function demoTraffic(t: number): Contact[] {
  const calls = ['UAL', 'AAL', 'DAL', 'JBU', 'SWA', 'ACA', 'RPA', 'FFT'];
  const types = ['B738', 'B77W', 'A321', 'A20N', 'B38M', 'B789', 'E75L', 'A320'];
  // Staggered arrivals, departures and overflights in the inner 100 NM.
  const nearby = [
    [44, 52, 63],
    [70, 337, 132],
    [30, 215, 157],
    [79, 210, 23],
    [63, 105, 295],
    [69, 260, 110],
    [27, 5, 353],
    [48, 281, 269],
    [80, 78, 224],
    [64, 160, 323],
    [88, 133, 60],
    [51, 178, 12],
    [48, 321, 126],
    [79, 238, 49],
    [29, 116, 140],
    [85, 19, 251],
    [91, 290, 288],
    [86, 182, 223],
    [57, 208, 30],
    [90, 355, 40],
    [69, 128, 251],
    [45, 139, 62],
    [62, 305, 310],
    [53, 86, 198],
    [82, 313, 105],
  ];
  return Array.from({ length: 112 }, (_, i) => {
    const [nm, bearing, track] = nearby[i] ?? [
      106 + ((i * 47) % 90),
      (i * 137.508 + 54) % 360,
      (i * 43 + 57) % 360,
    ];
    const light = i === 6;
    const helicopter = i === 11;
    const speed = helicopter ? 128 : light ? 115 : i === 0 ? 457 : 240 + ((i * 89) % 246);
    const angle = Math.PI / 180;
    const delta = Math.sin(t / 17 + i) * 4;
    const x = nm * Math.sin(bearing * angle) + delta * Math.sin(track * angle);
    const y = nm * Math.cos(bearing * angle) + delta * Math.cos(track * angle);
    return {
      id: 'demo-' + i,
      call: helicopter ? 'N407EX' : light ? 'N172EX' : calls[i % calls.length] + (716 + i * 23),
      typeCode: helicopter ? 'B407' : light ? 'C172' : types[i % types.length],
      category: helicopter ? 'A7' : light ? 'A1' : i % 4 === 1 ? 'A5' : 'A3',
      nm: Math.hypot(x, y),
      bearing: (Math.atan2(x, y) / angle + 360) % 360,
      track: i === 17 ? null : track,
      alt: helicopter ? 1800 : light ? 3500 : 35000 - ((i * 13) % 28) * 1000,
      speed,
    };
  });
}

function simulation(inventory?: Inventory) {
  let settings: Settings = { ...sample.settings },
    revision = randomUUID(),
    keys = required(settings).filter((k) => k !== 'adsb_opensky_serial');
  // Seed the simulation once. Rescanning must never replace a draft or saved selection.
  if (inventory?.source === 'usb') {
    const named = (band: string) => inventory.devices.filter((d) => !d.problem && d.band === band);
    settings.sdr = named('1090').length === 1 ? named('1090')[0].serial : '0';
    settings.uatSerial = named('978').length === 1 ? named('978')[0].serial : '1';
    settings.dump978 = named('978').length === 1;
  }
  let job: Job = { stage: 'idle', message: '' },
    pending: Request | undefined,
    previous: Request | undefined;
  let generation = 18;
  let backup = Date.now() - 86400000;
  function finish(outcome: NonNullable<Job['outcome']>, message: string) {
    job = {
      id: job.id,
      stage: outcome === 'failed' || outcome === 'expired' ? 'failed' : 'idle',
      outcome,
      message,
      completedAt: Date.now(),
      modified: job.modified,
      undo: !!previous,
    };
    pending = undefined;
  }
  return (r: Request) => {
    const now = Date.now();
    if (job.deadline && now >= job.deadline)
      finish('expired', 'Trial expired. Previous configuration restored.');
    if (r.op === 'prepare' || r.op === 'undo') {
      check(revision === r.revision, 'Reload the latest settings.');
      check(!['ready', 'testing'].includes(job.stage), 'Finish the current trial first.');
      pending =
        r.op === 'undo'
          ? previous
          : { ...r, keys: Object.fromEntries(Object.keys(r.keys || {}).map((k) => [k, ''])) };
      check(pending, 'No earlier revision.');
      const diff = changesBetween(settings, pending.settings!);
      job = {
        stage: 'ready',
        id: randomUUID(),
        message: 'Demo build passed. No station is connected.',
        diff,
        modified: [
          ...Object.keys(diff),
          ...(r.op === 'undo'
            ? ['Previous encrypted credentials']
            : Object.keys(pending.keys || {})),
        ],
        units: ['Ultrafeeder', 'Affected sidecars'],
      };
    }
    if (['test', 'confirm', 'cancel'].includes(r.op)) {
      check(job.id && r.id === job.id && pending, 'Review this change again.');
      if (r.op === 'test') {
        check(job.stage === 'ready');
        job = {
          ...job,
          stage: 'testing',
          message: 'Simulated health checks passed.',
          deadline: now + 300000,
        };
      } else if (r.op === 'cancel') {
        if (job.stage === 'testing') finish('rolledBack', 'Previous configuration restored.');
        else finish('discarded', 'Build discarded.');
      } else {
        check(job.stage === 'testing');
        previous = { op: 'undo', settings, keys: Object.fromEntries(keys.map((k) => [k, ''])) };
        settings = pending.settings!;
        keys =
          pending.op === 'undo'
            ? Object.keys(pending.keys!)
            : [...new Set([...keys, ...Object.keys(pending.keys || {})])];
        revision = randomUUID();
        generation++;
        finish('confirmed', 'Demo changes confirmed.');
      }
    }
    if (r.op === 'action' && r.action === 'notify')
      check(r.revision === revision, 'Settings changed. Review the saved topic and try again.');
    if (r.op === 'action' && r.action === 'backup') backup = now;
    const t = Math.floor(now / 10000);
    const wave = (x: number) => Math.sin(x * 18.2) * 0.5 + Math.cos(x * 4.2) * 0.5;
    const series = Array.from({ length: 121 }, (_, i) =>
      Math.round(
        730 +
          165 * Math.sin((i - 17) / 12) +
          68 * Math.sin(i / 4) +
          44 * wave(i + t / 18) +
          i * 2.4,
      ),
    );
    // Match the enabled units collected by dashboard/telemetry.py. Native
    // readsb is a separate deployment from the simulated Ultrafeeder stack.
    const enabled = new Set([
      'docker-ultrafeeder',
      'prometheus',
      'caddy',
      'docker-ntfy',
      'adsbdb-routeapi',
    ]);
    for (const [key, service] of Object.entries({
      ml: 'adsb-ml-exporter',
      ai: 'adsb-ai-exporter',
      assistant: 'adsb-assistant',
      gps: 'gpsd',
      grafana: 'grafana',
      skyfeed: 'skyfeed',
    })) {
      if (settings[key]) enabled.add(service);
    }
    for (const key of [
      'dump978',
      'ollama',
      'dozzle',
      'wud',
      'skystats',
      'planefence',
      ...Object.keys(apps),
    ])
      if (settings[key]) enabled.add('docker-' + key);
    for (const [key, [, service]] of Object.entries(feeds))
      if (settings[key]) enabled.add('docker-' + service);
    const unit = Object.fromEntries([...enabled].map((name) => [name, 'active']));
    if (settings.opensky && !keys.includes('adsb_opensky_serial'))
      unit['docker-opensky'] = 'failed';
    const feedStatus = Object.fromEntries(
      Object.keys(direct)
        .filter((key) => settings[key])
        .map((key) => [key, 'connected' as const]),
    );
    const contacts = demoTraffic(t);
    const rate = series.at(-1)!;
    const backupDay = 86400000;
    const trial = job.stage === 'testing';
    return {
      settings,
      revision,
      keys,
      keyReady: true,
      locationReady: true,
      system: { version: '26.11', generation, temporary: trial },
      arch: 'x86_64-linux',
      hardware: true,
      job,
      telemetry: {
        time: now,
        contacts,
        feedStatus,
        uatStatus: settings.dump978 ? 'connected' : null,
        inputStatus: selectedSource(settings) ? 'connected' : null,
        unit,
        series,
        metrics: {
          aircraft: Math.round(148 + wave(t) * 7),
          rate,
          positioned: contacts.length,
          gain: settings.autogain ? 25.4 : Number(settings.gain) || 0,
          statsTime: now,
          window: 60,
          samples: 143982592,
          sampleRate: 2.4,
          dropped: 0,
          lost: 0,
          messages: rate * 60,
          uncorrected: rate * 58,
          noise: -35.6,
          signal: -19.8,
          peakSignal: -1.2,
          strong: rate * 2,
        },
        resources: { CPU: Math.round(24 + wave(t) * 6), Memory: 43, Disk: 28, Temperature: 48 },
        models: settings.ollama ? [...new Set([String(settings.model), 'qwen2.5:3b'])] : [],
        training: 'Ready',
        updates: settings.wud
          ? ['ultrafeeder', 'fr24feed'].filter((key) => enabled.has('docker-' + key))
          : [],
        backups: [backup, backup - backupDay, backup - 2 * backupDay].map(
          (d) =>
            'adsb-backup-' +
            new Date(d).toISOString().slice(0, 19).replace(/[-:]/g, '').replace('T', '-'),
        ),
        alerts: unit['docker-opensky'] === 'failed' ? ['OpenSky needs a serial number'] : [],
      },
    };
  };
}
// Use the chart's 30-second buckets. Leave intervals without a reading blank.
const history = new Map<number, number>();
function sampleLocal(t: Telemetry) {
  const bucket = Math.floor(t.time / 30000);
  for (const key of history.keys()) if (key < bucket - 120 || key > bucket) history.delete(key);
  if (t.localReceiver === 'streaming' && Number.isFinite(t.metrics.rate))
    history.set(bucket, t.metrics.rate);
  t.series = Array.from({ length: 121 }, (_, i) => history.get(bucket - 120 + i) ?? null);
}

let demo: ReturnType<typeof simulation> | undefined;

export async function backend(request: Request, inventory?: Inventory) {
  if (mode === 'demo') return (demo ??= simulation(inventory))(request);
  check(mode === 'project' || mode === 'live');
  const payload = JSON.stringify(request) + '\n';
  return await new Promise<any>((ok, fail) => {
    const remote = request.op === 'adsbfi';
    const socket = remote
      ? '/run/adsb-dashboard-adsbfi.sock'
      : '/run/adsb-dashboard-worker/submit.sock';
    const client = mode === 'live' ? connect(socket) : null;
    const proc = client
      ? null
      : spawn('python3', ['-B', resolve('../../dashboard/worker.py'), 'project'], {
          stdio: ['pipe', 'pipe', 'ignore'],
        });
    const input = client || proc!.stdin,
      output = client || proc!.stdout;
    let data = '';
    const error = () => {
      clearTimeout(timer);
      client?.destroy();
      proc?.kill();
      fail(new Problem('Station helper unavailable. Check the dashboard service.', 503));
    };
    const timer = setTimeout(error, remote ? 11000 : 60000);
    proc?.on('error', error);
    output.on('error', error);
    input.on('error', error);
    output.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1000000) error();
    });
    output.on('end', () => {
      clearTimeout(timer);
      try {
        const result = JSON.parse(data);
        if (result.error) fail(new Problem(result.error));
        else {
          if (mode === 'project' && result.telemetry?.localReceiver) sampleLocal(result.telemetry);
          ok(result);
        }
      } catch {
        error();
      }
    });
    input.end(payload);
  });
}
