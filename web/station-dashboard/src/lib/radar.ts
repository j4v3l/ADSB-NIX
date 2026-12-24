import { watchReceiver } from './watchReceiver';
import type { RadarFrame, Telemetry } from './model';

// The configuration snapshot is never mutated by receiver data. A slow state
// refresh must not rewind a selected aircraft or discard an unsaved field.
export function overlayRadar(base: Telemetry, frame: RadarFrame | undefined): Telemetry {
  if (!frame) return base;
  const live = frame.status === 'live';
  const metrics: Telemetry['metrics'] = {};
  // A current count and valid samples are separate signals. Never carry old
  // radio diagnostics over an outage, even if the last deployment is visible.
  if (live && !base.localReceiver && frame.time - base.time < 20000) {
    for (const name of ['rate', 'gain'])
      if (base.metrics[name] != null) metrics[name] = base.metrics[name];
  }
  let series = base.series;
  if (live) {
    Object.assign(metrics, frame.metrics);
    if (frame.metrics.rate != null && series.length) {
      series = [...series.slice(0, -1), frame.metrics.rate];
    }
  }
  return {
    ...base,
    metrics,
    series,
    resources: frame.resources ?? base.resources,
    contacts: live ? frame.contacts : [],
    radarTime: live ? frame.time : undefined,
    located: live ? frame.located : false,
    localReceiver: base.localReceiver ? (live ? 'streaming' : 'stale') : undefined,
  };
}

export function watchRadar(
  update: (frame: RadarFrame | undefined) => void,
  stationChanged: () => void,
  stationTime: () => number,
) {
  const stop = watchReceiver<RadarFrame>(
    'radar',
    (frame) => update(frame ?? { status: 'stale' }),
    stationChanged,
    stationTime,
  );
  return () => {
    stop();
    update(undefined);
  };
}
