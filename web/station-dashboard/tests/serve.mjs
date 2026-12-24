// Exercise a real adapter-node build. The project server runs in a separate fixture.
import { cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { resolve, dirname } from 'node:path';
import { pathToFileURL } from 'node:url';

const env = process.env;
env.DASHBOARD_MODE = process.argv[2];
// Tests and documentation captures must never inherit a real radio or socket.
env.DASHBOARD_DEMO_USB = '0';
for (const key of ['SOCKET_PATH', 'LISTEN_PID', 'LISTEN_FDS', 'ADSB_READSB_DIR']) delete env[key];
env.HOST = '127.0.0.1';
env.ORIGIN = 'http://127.0.0.1:' + env.PORT;
if (env.DASHBOARD_MODE === 'project') {
  // Only the stream test passes a disposable decoder directory explicitly.
  if (process.argv[3]) env.ADSB_READSB_DIR = resolve(process.argv[3]);
  const root = mkdtempSync(resolve(tmpdir(), 'station-test-'));
  process.on('exit', () => rmSync(root, { recursive: true, force: true }));
  process.on('SIGTERM', () => process.exit());
  env.DASHBOARD_STATE = env.HOME = root;
  env.SOPS_AGE_KEY_FILE = resolve(root, 'unused');
  writeFileSync(resolve(root, 'pair'), 'test-fixture-code');
  for (const name of [
    'dashboard',
    'hosts/adsb-station/station.json',
    'web/station-dashboard/src/lib/catalog.json',
    'web/station-dashboard/build',
    'web/station-dashboard/package.json',
  ]) {
    const path = resolve(root, name);
    mkdirSync(dirname(path), { recursive: true });
    cpSync(resolve('../..', name), path, { recursive: true });
  }
  mkdirSync(resolve(root, 'secrets'));
  writeFileSync(resolve(root, 'secrets/adsb-station.yaml'), '');
  process.chdir(resolve(root, 'web/station-dashboard'));
}
await import(pathToFileURL(resolve('build/index.js')).href);
