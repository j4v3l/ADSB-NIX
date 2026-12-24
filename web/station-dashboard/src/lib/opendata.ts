import { api } from './api';
import type { OpenDataFrame, OpenDataVersion } from './model';

const freshness = 12000;
export type RatePoint = { time: number; rate: number | null };
export type OpenDataView = {
  frame?: OpenDataFrame;
  estimate?: { rate: number; seconds: number; byId: Map<string, number> };
  history: RatePoint[];
};

// Each source selection has its own baseline. A counter is cumulative for one
// aircraft, so subtracting the totals of two changing lists would create spikes.
export function createOpenDataMonitor() {
  let view: OpenDataView = { history: [] };
  const valid = (n?: number): n is number => n != null && Number.isSafeInteger(n) && n >= 0;
  return (frame?: OpenDataFrame): OpenDataView => {
    if (frame?.status !== 'live') {
      view = { frame, history: frame ? view.history : [] };
      return view;
    }
    if (!valid(frame.time)) {
      view = { frame: { status: 'stale' }, history: view.history };
      return view;
    }
    const last = view.frame;
    let estimate: OpenDataView['estimate'];
    if (last?.status === 'live') {
      const elapsed = frame.time - last.time;
      // Multiple tabs can receive the same cached snapshot.
      if (elapsed <= 0) return view;
      if (elapsed <= freshness) {
        const previous = new Map(last.contacts.map((c) => [c.id, c.messages]));
        const byId = new Map<string, number>();
        const seconds = elapsed / 1000;
        let total = 0;
        for (const { id, messages } of frame.contacts) {
          const before = previous.get(id);
          if (!valid(before) || !valid(messages) || messages < before || byId.has(id)) continue;
          const delta = messages - before;
          total += delta;
          byId.set(id, delta / seconds);
        }
        if (byId.size) estimate = { rate: total / seconds, seconds, byId };
      }
    }
    const history = view.history.filter(
      (point) => point.time >= frame.time - 15 * 60000 && point.time < frame.time,
    );
    history.push({ time: frame.time, rate: estimate?.rate ?? null });
    view = { frame, estimate, history };
    return view;
  };
}

const rateFormat = new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 });
export function formatRate(rate: number) {
  return rateFormat.format(rate);
}

export function openDataStatus(frame?: OpenDataFrame) {
  switch (frame?.status) {
    case 'live':
      return 'No nearby aircraft';
    case 'missing':
      return 'Set latitude and longitude first';
    case 'changed':
      return 'Station changed · reselect source';
    case 'denied':
      return 'ADSB.fi declined this request';
    case 'limited':
      return 'Rate limited · waiting to retry';
    case 'stale':
      return 'Waiting for fresh ADSB.fi data';
    case 'unavailable':
      return 'ADSB.fi unavailable · retrying';
    default:
      return 'Loading ADSB.fi traffic…';
  }
}

// The selected radar and chart share this stream. Do not merge it into the
// readsb snapshot, activity history, notifications or receiver statistics.
export function watchOpenData(
  version: OpenDataVersion,
  revision: string,
  update: (view: OpenDataView) => void,
) {
  const monitor = createOpenDataMonitor();
  let next: ReturnType<typeof setTimeout> | undefined;
  let expiry: ReturnType<typeof setTimeout> | undefined;
  let active: AbortController | undefined;

  function pause() {
    clearTimeout(next);
    clearTimeout(expiry);
    active?.abort();
    update(monitor());
  }
  async function poll() {
    if (document.hidden) return;
    const controller = new AbortController();
    active = controller;
    const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(12000)]);
    const result: OpenDataFrame & { serverTime: number } = await api(
      'adsbfi',
      { version, revision },
      signal,
    ).catch(() => ({ status: 'unavailable' }));
    if (controller.signal.aborted) return;
    clearTimeout(expiry);
    if (result.status === 'live') {
      const remaining = freshness - Math.max(0, result.serverTime - result.time);
      if (remaining > 0) {
        update(monitor(result));
        expiry = setTimeout(() => update(monitor({ status: 'stale' })), remaining);
      } else update(monitor({ status: 'stale' }));
    } else update(monitor(result));
    if (['denied', 'missing', 'changed'].includes(result.status)) return;
    const delay =
      result.status === 'limited' ? result.retryAfter : result.status === 'unavailable' ? 30 : 5;
    next = setTimeout(poll, delay * 1000);
  }
  function visibility() {
    pause();
    if (!document.hidden) void poll();
  }
  document.addEventListener('visibilitychange', visibility);
  void poll();
  return () => {
    document.removeEventListener('visibilitychange', visibility);
    pause();
  };
}
