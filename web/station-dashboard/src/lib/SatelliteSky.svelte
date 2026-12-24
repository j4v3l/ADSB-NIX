<script lang="ts">
  import { enableKeyboardScrolling } from './scroll';
  import { Orbit, Satellite } from '@lucide/svelte';
  import type { Sky, Satellite as Signal } from './gps';

  let { sky }: { sky?: Sky | null } = $props();
  const signals = $derived(sky?.satellites ?? []);
  const plotted = $derived(signals.filter((s) => s.el != null && s.az != null));
  // The horizon is the outer ring. True north is up and zenith is at the origin.
  function point(az: number, elevation: number) {
    const r = 126 * (1 - elevation / 90);
    const a = (az * Math.PI) / 180;
    return [r * Math.sin(a), -r * Math.cos(a)];
  }
  function label(s: Signal) {
    return s.system + ' ' + String(s.id).padStart(2, '0');
  }
  const dilution = [
    ['hdop', 'Horizontal'],
    ['vdop', 'Vertical'],
    ['pdop', 'Position'],
  ] as const;
  const format = (v: number | null | undefined) => (v == null ? '—' : v.toFixed(1));
</script>

<section class="card sky">
  <div class="row">
    <h2 class="section-title"><Orbit size={17} />Sky view</h2>
    <div class="legend">
      <small><i class="used"></i>In use</small>
      <small><i></i>In view</small>
    </div>
  </div>
  <div class="diagram">
    <svg
      viewBox="-150 -150 300 300"
      role="img"
      aria-label={plotted.length
        ? 'Sky view of ' + plotted.length + ' satellites. North is up.'
        : 'No satellite positions available'}
    >
      <g fill="none" stroke="var(--border)">
        <circle r="126" fill="var(--paper)" />
        <circle r="84" />
        <circle r="42" />
        {#each [0, 30, 60, 90, 120, 150] as angle}
          <path
            d="M0 -126V126"
            transform={'rotate(' + angle + ')'}
            stroke-dasharray={angle % 90 ? '2 4' : 'none'}
          />
        {/each}
        {#each Array(36) as _, i}
          <path
            d="M0 -126v5"
            transform={'rotate(' + i * 10 + ')'}
            stroke="var(--muted)"
            opacity=".55"
          />
        {/each}
      </g>
      {#each ['N', 'E', 'S', 'W'] as direction, i}
        {const loc = $derived(point(i * 90, -10))}
        <text x={loc[0]} y={loc[1] + 4} fill={i === 0 ? 'var(--ink)' : 'var(--muted)'}>
          {direction}
        </text>
      {/each}
      {#each plotted.toReversed() as signal (label(signal))}
        {const loc = $derived(point(signal.az!, signal.el!))}
        <g class="sat" style:transform={'translate(' + loc[0] + 'px,' + loc[1] + 'px)'}>
          <title>{label(signal)} · {signal.az}° azimuth · {signal.el}° elevation</title>
          <circle
            r="9.5"
            fill={signal.used ? 'var(--primary)' : 'var(--panel)'}
            stroke={signal.used ? 'var(--panel)' : 'var(--muted)'}
            stroke-width="1.25"
          />
          <text y="3" fill={signal.used ? 'var(--panel)' : 'var(--ink)'}>{signal.id}</text>
        </g>
      {/each}
    </svg>
    {#if !plotted.length}
      <div class="center"><Satellite size={22} strokeWidth={1.6} /></div>
    {/if}
  </div>
  <dl>
    {#each dilution as [name, meaning]}
      <div>
        <dt title={meaning + ' dilution of precision'}>{name.toUpperCase()}</dt>
        <dd>{format(sky?.[name])}</dd>
      </div>
    {/each}
  </dl>
  {#if signals.length}
    <div
      class="scroll"
      {@attach enableKeyboardScrolling}
      role="region"
      aria-label="Satellite signals"
    >
      <table>
        <thead>
          <tr>
            <th>Satellite ({signals.length})</th><th>Az.</th><th>Elev.</th><th>Signal (dB-Hz)</th>
          </tr>
        </thead>
        <tbody>
          {#each signals as signal (label(signal))}
            <tr>
              <th scope="row">
                <span>
                  <i class={{ used: signal.used }}></i><span class="sr-only">
                    {signal.used ? 'In use' : 'In view'}
                  </span>{label(signal)}
                </span>
              </th>
              <td>{signal.az == null ? '—' : signal.az + '°'}</td>
              <td>{signal.el == null ? '—' : signal.el + '°'}</td>
              <td>
                <span class="strength">
                  <span class="bar">
                    <span
                      style:width={Math.min(100, ((signal.signal ?? 0) * 100) / 55) + '%'}
                      class={{ used: signal.used }}
                    ></span>
                  </span>{signal.signal == null ? '—' : Math.round(signal.signal)}
                </span>
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  {:else}
    <p class="empty">
      {sky?.visible === 0 ? 'No satellites in view.' : 'Waiting for satellite reports.'}
    </p>
  {/if}
  <p class="hint">
    {#if signals.length && !plotted.length}
      The receiver sees signals. Satellites appear on the plot once it reports their azimuth and
      elevation.
    {:else}
      Lower DOP values mean better satellite geometry. The center of the sky view is directly
      overhead.
    {/if}
  </p>
</section>

<style>
  .sky {
    display: flex;
    flex-direction: column;
    min-width: 0;
    container-type: inline-size;
  }
  .legend,
  .legend small,
  tbody th > span,
  .strength {
    display: flex;
    align-items: center;
    gap: 6px;
  }
  .legend {
    gap: 12px;
  }
  i {
    display: inline-block;
    flex: none;
    width: 8px;
    height: 8px;
    border-radius: 50%;
    border: 1.5px solid var(--muted);
  }
  .used {
    background: var(--primary);
    border-color: var(--primary);
  }
  .diagram {
    position: relative;
    margin: auto;
    padding-block: 14px;
    max-width: 300px;
    width: 88%;
  }
  .sky:not(:has(.scroll)) .diagram {
    max-width: 380px;
  }
  .diagram svg {
    width: 100%;
    display: block;
  }
  text {
    font: 12px Plex;
    text-anchor: middle;
  }
  .sat text {
    font-size: 9px;
  }
  .center {
    position: absolute;
    top: 50%;
    left: 50%;
    transform: translate(-50%, -50%);
    display: grid;
    place-items: center;
    color: var(--muted);
    background: var(--paper);
    border: 1px solid var(--border);
    border-radius: 50%;
    width: 46px;
    height: 46px;
  }
  dl {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    text-align: center;
    padding: 14px 0;
    border-block: 1px solid var(--faint);
  }
  dl div + div {
    border-left: 1px solid var(--faint);
  }
  dt,
  thead th {
    font: 500 12px Inter;
    color: var(--muted);
  }
  dd {
    margin-top: 3px;
    font: 16px Plex;
  }
  .empty {
    padding: 25px 0 8px;
    text-align: center;
  }
  .scroll {
    flex: 1 0 236px;
    height: 236px;
    min-height: 0;
    overflow: auto;
    scrollbar-width: thin;
  }
  table {
    width: 100%;
    font: 12px Plex;
  }
  thead {
    position: sticky;
    top: 0;
    background: var(--panel);
  }
  th,
  td {
    text-align: right;
    padding: 8px 0;
    white-space: nowrap;
  }
  th:first-child {
    text-align: left;
  }
  th:last-child {
    width: 36%;
  }
  thead th {
    padding: 14px 0 7px;
  }
  tbody tr + tr {
    border-top: 1px solid var(--faint);
  }
  tbody tr:hover {
    background: var(--rail);
  }
  .strength {
    display: grid;
    grid-template-columns: 1fr 2.3em;
    gap: 2px;
    padding-left: 12px;
  }
  .bar {
    display: block;
    background: var(--faint);
    height: 5px;
    border-radius: 1px;
  }
  .bar span {
    display: block;
    height: 100%;
    border-radius: inherit;
  }
  .bar span:not(.used) {
    background: var(--muted);
  }
  .hint {
    font-size: 12px;
    margin-top: 16px;
  }
  @container (max-width:350px) {
    .row {
      align-items: flex-start;
      flex-direction: column;
    }
    .legend {
      margin-top: 3px;
    }
    th:last-child {
      width: 31%;
    }
    thead th {
      font-size: 11px;
    }
    table {
      font-size: 11px;
    }
  }
  @media (prefers-reduced-motion: no-preference) {
    .sat {
      transition: transform 0.5s ease-out;
    }
    .bar span {
      transition: width 0.4s ease-out;
    }
  }
</style>
