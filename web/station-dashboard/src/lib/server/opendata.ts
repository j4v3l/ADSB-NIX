import type { OpenDataFrame, OpenDataVersion } from '../model';

type Reader = (version: OpenDataVersion, revision: string) => Promise<OpenDataFrame>;
type Entry = { revision: string; result: Promise<OpenDataFrame>; expires: number };

// Coalesce tabs and honour the provider's limit across both API versions.
// A new station revision cannot reuse tracks projected around the old location.
export function createOpenDataReader(read: Reader): Reader {
  const cache = new Map<OpenDataVersion, Entry>();
  let next = 0;
  return async (version, revision) => {
    const now = Date.now();
    const existing = cache.get(version);
    if (existing?.revision === revision && now < existing.expires) return existing.result;
    if (now < next) {
      return {
        status: 'limited',
        retryAfter: Number.isFinite(next) ? Math.ceil((next - now) / 1000) : 2,
      };
    }
    next = Infinity;
    const entry: Entry = {
      revision,
      expires: Infinity,
      result: read(version, revision)
        .catch((): OpenDataFrame => ({ status: 'unavailable' }))
        .then((frame) => {
          const delay =
            frame.status === 'limited'
              ? frame.retryAfter
              : frame.status === 'denied'
                ? 300
                : frame.status === 'unavailable'
                  ? 30
                  : 1;
          next = Date.now() + delay * 1000;
          entry.expires = Date.now() + Math.max(5, delay) * 1000;
          return frame;
        }),
    };
    cache.set(version, entry);
    return entry.result;
  };
}
