import { homedir } from 'node:os';
import { Accounts, check } from './accounts';
import { mode } from './backend';

export const cookie = mode === 'live' ? '__Host-adsb' : 'adsb-' + mode;
let db: Accounts | undefined;
export function accounts() {
  return (db ??= new Accounts(
    mode === 'demo'
      ? ''
      : mode === 'live'
        ? '/var/lib/adsb-dashboard'
        : process.env.DASHBOARD_STATE || homedir() + '/.local/state/adsb-dashboard',
  ));
}

export function checkOrigin(request: Request, url: URL) {
  const origin = process.env.ORIGIN || url.origin;
  const supplied = request.headers.get('origin');
  // Browsers may omit Origin on same-origin EventSource GET requests.
  check(
    (supplied === origin || (request.method === 'GET' && !supplied)) &&
      request.headers.get('host') === new URL(origin).host &&
      (mode === 'live'
        ? origin.startsWith('https://')
        : ['127.0.0.1', 'localhost'].includes(url.hostname)),
    'Untrusted request.',
    403,
  );
}
