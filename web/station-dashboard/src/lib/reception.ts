import type { Telemetry } from './model';

// A short-window check of the local demodulator, independent of the aircraft
// list, message-rate graph, network feeders and SDR gain setting.
export const limits = { clean: 20, good: 10, fair: 6, noise: -15, strong: 10, loss: 0.1 };

export function reception(m: Telemetry['metrics'], now: number, offline: boolean) {
  const age = now - m.statsTime;
  const stale = m.statsTime != null && (age > 25000 || age < -2000);
  const valid =
    !offline && !stale && m.samples != null && m.messages != null && m.uncorrected != null;
  const margin =
    valid && m.messages > 0 && m.signal != null && m.noise != null
      ? Math.round((m.signal - m.noise) * 10) / 10
      : null;
  const strong = valid && m.messages > 0 && m.strong != null ? (m.strong * 100) / m.messages : null;
  const loss = (m.dropped ?? 0) + (m.lost ?? 0);

  function verdict(
    label: string,
    detail: string,
    bars = 0,
    tone: 'idle' | 'warn' | 'good' = 'idle',
  ) {
    return { label, detail, bars, tone, valid, margin, strong };
  }
  if (offline)
    return verdict(
      'RX offline',
      'The live connection to readsb is down. Reception will update when it reconnects.',
    );
  if (!valid)
    return verdict(
      'Awaiting data',
      'Waiting for fresh local statistics from readsb. Network traffic alone cannot tell us how your antenna is receiving.',
    );
  if (!m.samples)
    return verdict(
      'No samples',
      'readsb received no radio samples. Check the USB connection and the receiver assigned to 1090 MHz.',
      0,
      'warn',
    );
  if (!m.messages)
    return verdict(
      'No decodes',
      m.messages15m > 0
        ? 'No local messages this minute. The radio decoded ' +
            m.messages15m.toLocaleString() +
            ' in the past 15 minutes. Traffic may be quiet.'
        : 'The radio is sampling, but no local Mode S messages were decoded' +
            (m.messages15m === 0 ? ' in 15 minutes.' : '.') +
            ' If you expect traffic, check the 1090 MHz antenna, cable and receiver assignment.',
      0,
      'warn',
    );
  if ((100 * loss) / (m.samples + loss) > limits.loss)
    return verdict(
      'Sample loss',
      'The radio stream has gaps. Check USB power, bandwidth and CPU load before adjusting the gain.',
      1,
      'warn',
    );
  if (m.noise > limits.noise)
    return verdict(
      'High noise',
      'The noise floor is high. Check for nearby interference and review the receiver gain.',
      1,
      'warn',
    );
  if (!m.uncorrected)
    return verdict(
      'Corrected only',
      'Every local message needed error correction. Wait for more traffic and check the antenna if this continues.',
      1,
      'warn',
    );
  if (m.uncorrected < limits.clean)
    return verdict(
      'Low traffic',
      'A few clean messages came through. We need more to judge the signal.',
      0,
    );
  if (strong != null && strong > limits.strong)
    return verdict(
      'Check gain',
      'Many messages are close to full scale. If this persists, review the gain for possible overload.',
      1,
      'warn',
    );
  if (margin == null)
    return verdict(
      'Receiving',
      'Local messages are coming through. readsb has not reported both signal power and noise, so the signal cannot be rated yet.',
    );
  if (margin < limits.fair)
    return verdict(
      'Weak signal',
      'Decoded signals are close to the noise floor. Check the antenna placement, cable losses and nearby interference.',
      1,
      'warn',
    );
  if (margin < limits.good)
    return verdict(
      'Fair signal',
      'Local messages are coming through with a modest margin above noise. A clearer view of the sky may help.',
      2,
      'warn',
    );
  return verdict(
    'Good signal',
    'Local messages are coming through clearly above the noise floor.',
    4,
    'good',
  );
}
