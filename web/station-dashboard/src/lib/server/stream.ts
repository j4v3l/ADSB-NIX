import { spawn } from 'node:child_process';
import { error, type RequestHandler } from '@sveltejs/kit';
import { accounts, cookie, checkOrigin } from './session';
import { connect } from 'node:net';
import { resolve } from 'node:path';
import { mode } from './backend';
import type { Role } from '../model';

type Event = 'frame' | 'station' | 'end';
type Listener = (event: Event, data: string) => void;
// The two sources never share listeners. In particular, the public-facing
// receiver overview must never receive a private station position.
export function receiverStream(
  name: 'radar' | 'gps',
  enabled: boolean,
  watchStation?: (changed: () => void) => () => void,
) {
  const listeners = new Set<Listener>();
  let stop: (() => void) | undefined;

  // Mutations from another signed-in tab only invalidate the restricted state
  // endpoint. Do not include any account, draft or key data in the event.
  function stationChanged() {
    for (const listener of listeners) listener('station', '');
  }

  function start() {
    const socket = mode === 'live' ? connect('/run/adsb-dashboard-' + name + '.sock') : undefined;
    const child = socket
      ? undefined
      : spawn('python3', ['-B', resolve('../../dashboard/' + name + '.py')], {
          stdio: ['ignore', 'pipe', 'ignore'],
        });
    const input = socket ?? child!.stdout;
    let buffer = '';
    let closed = false;

    function broadcast(event: Event, data = '') {
      if (!closed) for (const listener of listeners) listener(event, data);
    }
    function failed() {
      broadcast('end');
    }
    // A receiver outage normally publishes an unavailable frame. A stopped
    // reader or blocked pipe needs a new socket, not an indefinitely open SSE.
    const watchdog = setTimeout(failed, 6500);
    input.setEncoding('utf8');
    input.on('data', (chunk: string) => {
      buffer += chunk;
      for (let i = buffer.indexOf('\n'); i >= 0; i = buffer.indexOf('\n')) {
        const line = buffer.slice(0, i);
        buffer = buffer.slice(i + 1);
        if (line.length > 131072 || !line.startsWith('{')) return failed();
        watchdog.refresh();
        broadcast('frame', line);
      }
      if (buffer.length > 131072) failed();
    });
    input.on('error', failed);
    input.on('close', failed);
    child?.on('error', failed);

    const unwatch = watchStation?.(stationChanged);
    return () => {
      closed = true;
      clearTimeout(watchdog);
      unwatch?.();
      socket?.destroy();
      child?.kill();
    };
  }

  function subscribe(listener: Listener) {
    listeners.add(listener);
    stop ??= start();
    return () => {
      listeners.delete(listener);
      if (!listeners.size) {
        stop?.();
        stop = undefined;
      }
    };
  }

  const encoder = new TextEncoder();
  function stream(signal: AbortSignal, authorized: () => boolean, role: Role) {
    let unsubscribe: (() => void) | undefined;
    function cleanup() {
      signal.removeEventListener('abort', cleanup);
      unsubscribe?.();
      unsubscribe = undefined;
    }
    return new ReadableStream<Uint8Array>({
      start(controller) {
        if (signal.aborted) {
          controller.close();
          return;
        }
        controller.enqueue(encoder.encode('retry: 1500\n\n'));
        unsubscribe = subscribe((event, data) => {
          if (event === 'end' || !authorized()) {
            cleanup();
            if (event !== 'end') controller.enqueue(encoder.encode('event: expired\ndata: {}\n\n'));
            controller.close();
            return;
          }
          if (event === 'station' && role === 'Viewer') return;
          // Never queue a backlog of obsolete positions for a slow tab.
          if (event === 'frame' && (controller.desiredSize ?? 0) <= 0) return;
          if (name === 'gps' && role !== 'Admin') {
            // Exact coordinates and altitude are confined to one field by gps.py.
            // Re-encode before delivery, including when an admin shares this reader.
            data = JSON.stringify({ ...JSON.parse(data), position: null });
          }
          controller.enqueue(
            encoder.encode('event: ' + event + '\ndata: ' + (data || '{}') + '\n\n'),
          );
        });
        signal.addEventListener('abort', cleanup, { once: true });
      },
      cancel: cleanup,
    });
  }

  const get: RequestHandler = ({ request, url, cookies }) => {
    try {
      checkOrigin(request, url);
    } catch {
      error(403, 'Untrusted request.');
    }
    const site = request.headers.get('sec-fetch-site');
    if (site && site !== 'same-origin') error(403, 'Use the station dashboard.');
    if (!enabled) error(404, 'No receiver configured.');
    const sid = cookies.get(cookie);
    if (!sid || !request.headers.get('accept')?.includes('text/event-stream'))
      error(401, 'Sign in to continue.');
    const store = accounts();
    const user = store.user(sid);
    if (!user) error(401, 'Sign in to continue.');
    if (name === 'gps' && user.role === 'Viewer') error(403, 'Station access required.');
    return new Response(
      stream(request.signal, () => store.user(sid)?.role === user.role, user.role),
      {
        headers: {
          'content-type': 'text/event-stream',
          'cache-control': 'no-store, no-transform',
          'cross-origin-resource-policy': 'same-origin',
          'x-content-type-options': 'nosniff',
        },
      },
    );
  };
  return { get, stationChanged };
}
