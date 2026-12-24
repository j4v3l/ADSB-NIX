// Disposable loopback server for documentation. No inherited station config,
// USB access, persistent accounts or client-selectable test mode.
import { createServer } from 'node:http';
import { once } from 'node:events';

const server = createServer().listen(0, '127.0.0.1');
await once(server, 'listening');
const origin = 'http://127.0.0.1:' + server.address().port;
process.env.ORIGIN = origin;
process.env.DASHBOARD_MODE = 'demo';
process.env.DASHBOARD_DEMO_USB = '0';
const fixed = Date.parse('2026-11-17T16:42:00Z');
const started = performance.now();
Date.now = process.argv.includes('--videos')
  ? () => fixed + Math.floor(performance.now() - started)
  : () => fixed;
const { handler } = await import('../build/handler.js');
server.on('request', handler);
process.on('disconnect', () => process.exit());
process.send({ origin, fixed });
