import { randomBytes } from 'node:crypto';
import { error, type RequestHandler } from '@sveltejs/kit';
import { accounts, cookie } from '../../../lib/server/session';
import { mode } from '../../../lib/server/backend';
import { apps, type User } from '../../../lib/model';

const accessCookie = '__Host-adsb-app';
const headers = { 'cache-control': 'no-store', 'referrer-policy': 'no-referrer' };
const dashboard = process.env.ORIGIN;

function destination(key: string) {
  const web = Object.hasOwn(apps, key) && apps[key].web;
  const domain = process.env.DASHBOARD_PRIVATE_DOMAIN;
  if (
    mode !== 'live' ||
    !web ||
    !dashboard ||
    !domain ||
    !process.env.DASHBOARD_PRIVATE_APPS?.split(',').includes(key)
  )
    error(404);
  const target = new URL(dashboard);
  target.hostname = 'view-' + key + '.' + domain;
  if (target.protocol !== 'https:' || target.origin === dashboard) error(403);
  return { web, target };
}
function authorize(user: User | undefined, admin: boolean) {
  if (!user) error(401, 'Open this application from the station dashboard.');
  if (admin && user.role !== 'Admin') error(403, 'Administrator access required.');
}

export const GET: RequestHandler = ({ params, request, cookies }) => {
  const key = params.app ?? '';
  const { web, target } = destination(key);
  const store = accounts();
  const host = request.headers.get('host');
  if (host === target.host && request.headers.get('x-station-check') === key) {
    const user = store.appUser(cookies.get(accessCookie) ?? '', key);
    const uri = request.headers.get('x-forwarded-uri');
    const method = request.headers.get('x-forwarded-method');
    if (!uri?.startsWith('/') || !method) error(403);
    let path: string;
    try {
      path = decodeURIComponent(uri.split('?')[0]);
    } catch {
      error(400);
    }
    const origin = request.headers.get('origin');
    if (origin && origin !== target.origin) error(403);
    // ACARS Hub uses polling POSTs to establish its read-only Socket.IO stream.
    const polling = key === 'acarshub' && method === 'POST' && /^\/socket\.io\/?$/.test(path);
    const control =
      (key === 'vrs' && /webadmin/i.test(path)) ||
      (key === 'airband' && /\/admin/i.test(path)) ||
      (!['GET', 'HEAD', 'OPTIONS'].includes(method) && !polling);
    authorize(user, web.access === 'admin' || control);
    return new Response(null, { status: 204, headers });
  }
  if (host !== new URL(dashboard!).host || request.headers.get('sec-fetch-site') === 'cross-site')
    error(403);
  const sid = cookies.get(cookie) ?? '';
  authorize(store.user(sid), web.access === 'admin');
  const ticket = store.launch(sid, key);
  const nonce = randomBytes(18).toString('base64url');
  // The ticket is posted in the body. It never appears in URLs, browser history
  // or the upstream app's headers. Only this page sends the HTTPS origin.
  // With the dashboard's default no-referrer, Chromium posts a null Origin.
  return new Response(
    `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="referrer" content="strict-origin">
    <title>Opening ${apps[key].label}</title>
    <form method="post" action="${target.origin}/.station/open">
      <input type="hidden" name="ticket" value="${ticket}">
      <button>Open ${apps[key].label}</button>
    </form><script nonce="${nonce}">document.forms[0].submit()</script></html>`,
    {
      headers: {
        ...headers,
        'content-type': 'text/html; charset=utf-8',
        'content-security-policy': `default-src 'none'; script-src 'nonce-${nonce}'; form-action ${target.origin}; frame-ancestors 'none'`,
      },
    },
  );
};

export const POST: RequestHandler = async ({ params, request, cookies }) => {
  const key = params.app ?? '';
  const { web, target } = destination(key);
  if (
    request.headers.get('host') !== target.host ||
    request.headers.get('origin') !== dashboard ||
    request.headers.get('x-station-redeem') !== key ||
    !request.headers.get('content-type')?.startsWith('application/x-www-form-urlencoded')
  )
    error(403);
  const ticket = (await request.formData()).get('ticket');
  if (typeof ticket !== 'string') error(400);
  const store = accounts();
  const lease = store.exchange(ticket, key);
  if (!lease) error(401, 'This link expired. Reopen the application from the dashboard.');
  authorize(store.appUser(lease, key), web.access === 'admin');
  cookies.set(accessCookie, lease, {
    path: '/',
    secure: true,
    httpOnly: true,
    sameSite: 'lax',
    maxAge: 900,
  });
  return new Response(null, {
    status: 303,
    headers: { ...headers, location: target.origin + web.path },
  });
};
