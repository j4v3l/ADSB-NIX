export async function api(op: string, data: object = {}, signal?: AbortSignal) {
  const res = await fetch('/dashboard/api', {
    method: 'POST',
    signal,
    headers: { 'Content-Type': 'application/json', 'X-Dashboard': '1' },
    body: JSON.stringify({ op, ...data }),
  });
  if (!res.headers.get('content-type')?.includes('application/json'))
    throw Error('Dashboard unavailable. Retrying…');
  const body = await res.json();
  if (!res.ok) throw Error(body.error || 'Request failed.');
  return body;
}
