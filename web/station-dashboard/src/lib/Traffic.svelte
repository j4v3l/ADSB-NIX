<script lang="ts">
  import { Activity, ChartNoAxesCombined, Info } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import { formatRate, openDataStatus, type OpenDataView } from './opendata';
  import type { OpenDataVersion } from './model';
  import { clockTime, type Preferences } from './preferences';
  let {
    values,
    now,
    rate,
    history,
    clock,
    version,
    remote,
  }: {
    values: (number | null)[];
    now: number;
    rate?: number;
    history: Preferences['history'];
    clock: Preferences['clock'];
    version?: OpenDataVersion;
    remote?: OpenDataView;
  } = $props();
  const gradient = $props.id();
  // Temporary chart choices last until the user leaves the overview.
  let details = $state(false);
  let period = $state<number>(),
    networkPeriod = $state(1),
    index = $state(-1);
  $effect(() => {
    // A station revision change can end Open Data while its dialog is open.
    if (!version) details = false;
  });
  const minutes = $derived(version ? networkPeriod : (period ?? history));
  const live = $derived(version && remote?.frame?.status === 'live' ? remote.frame : undefined);
  const estimate = $derived(live ? remote?.estimate : undefined);
  const end = $derived(live?.time ?? now);
  // Provider updates have irregular intervals. Put each sample at its real
  // timestamp instead of treating it as one of the receiver's 30-second bins.
  const recent = $derived(
    live && remote ? remote.history.filter((p) => p.time >= end - minutes * 60000) : [],
  );
  const v = $derived(version ? recent.map((p) => p.rate) : values.slice(-2 * minutes - 1));
  const selected = $derived(index < 0 || index >= v.length ? v.length - 1 : index);
  const current = $derived(version ? estimate?.rate : rate);
  const status = $derived.by(() => {
    if (!version)
      return rate == null ? 'No recent receiver samples' : 'Collecting 30-second samples…';
    if (!live?.contacts.length) return openDataStatus(remote?.frame);
    if (!live.contacts.some((c) => c.messages != null))
      return 'No message counters in this snapshot';
    return recent.length < 2
      ? 'Waiting for a second ADSB.fi snapshot…'
      : 'Waiting for matching aircraft counters…';
  });
  const peak = $derived(Math.max(...v.map((n) => n ?? 0), 0));
  // Four readable intervals, including fractional rates on quiet stations.
  const top = $derived.by(() => {
    if (!peak) return 1;
    const base = 10 ** Math.floor(Math.log10(peak / 4));
    const step = [1, 2, 2.5, 4, 5, 10].find((n) => n * base * 4 >= peak) ?? 10;
    return 4 * Math.max(0.01, step * base);
  });
  const tick = (n: number) => Number(((n * top) / 4).toPrecision(4)).toString();
  const sample = (i: number) =>
    clockTime(recent[i]?.time ?? now - (v.length - i - 1) * 30000, clock) +
    (clock === 'utc' ? ' UTC · ' : ' local · ') +
    (v[i] == null ? 'No data' : (version ? '≈ ' : '') + formatRate(v[i]) + ' msg/s');
  const x = (i: number) =>
    version
      ? (1 - (end - recent[i].time) / (minutes * 60000)) * 800
      : (i / Math.max(v.length - 1, 1)) * 800;
  const y = (n: number) => 198 - (n / top) * 196;
  const segments = $derived.by(() => {
    const lines: { from: number; to: number; d: string }[] = [];
    v.forEach((n, i) => {
      if (n === null) return;
      if (!i || v[i - 1] === null) lines.push({ from: i, to: i, d: 'M' + x(i) + ' ' + y(n) });
      else {
        const s = lines.at(-1)!;
        s.d += ' L' + x(i) + ' ' + y(n);
        s.to = i;
      }
    });
    return lines;
  });
  function pointAt(fraction: number) {
    if (!version) return Math.max(0, Math.min(v.length - 1, Math.round(fraction * (v.length - 1))));
    if (!recent.length) return -1;
    const target = end - (1 - fraction) * minutes * 60000;
    const nearest = recent.reduce(
      (best, point, i) =>
        Math.abs(point.time - target) < Math.abs(recent[best].time - target) ? i : best,
      0,
    );
    return Math.abs(recent[nearest].time - target) <= 6000 ? nearest : -1;
  }
  function inspect(e: PointerEvent & { currentTarget: HTMLInputElement }) {
    const r = e.currentTarget.getBoundingClientRect();
    index = pointAt((e.clientX - r.left) / r.width);
  }
</script>

<section class="chart">
  <div class="row">
    <h2 class="section-title">
      <ChartNoAxesCombined size={17} />{version ? 'ADSB.fi rate' : 'Message rate'}
    </h2>
    <div class="seg" role="group" aria-label="Chart period">
      {#each version ? [1, 5, 15] : [15, 30, 60] as m}<button
          class={{ chosen: minutes === m }}
          aria-pressed={minutes === m}
          onclick={() => {
            if (version) networkPeriod = m;
            else period = m;
            index = -1;
          }}
        >
          {m === 60 ? '1h' : m + 'm'}
        </button>{/each}
    </div>
  </div>
  <div class="legend row">
    <div><strong>{current == null ? '—' : formatRate(current)}</strong> msg/s</div>
    {#if version}
      <button
        class="about"
        aria-haspopup="dialog"
        aria-label="About the ADSB.fi estimate"
        onclick={() => (details = true)}
      >
        Estimate{#if estimate}
          <span>· {estimate.byId.size} {estimate.byId.size === 1 ? 'track' : 'tracks'}</span>
        {/if}
        <Info size={14} />
      </button>
    {/if}
  </div>
  {#if v.filter((n) => n !== null).length >= (version ? 1 : 2)}
    <div class="plot">
      {#each [4, 3, 2, 1, 0] as n}<div class="guide" style:top={100 - n * 25 + '%'}>
          <span>{tick(n)}</span>
        </div>{/each}
      {#key minutes}<svg
          aria-label={version
            ? 'Estimated ADSB.fi message rate over the selected period'
            : 'Message rate over the selected period'}
          role="img"
          viewBox="0 0 800 200"
          preserveAspectRatio="none"
        >
          <defs>
            <linearGradient id={gradient} x1="0" x2="0" y1="0" y2="1">
              <stop offset="0" stop-color="var(--primary)" stop-opacity=".18" />
              <stop offset="1" stop-color="var(--primary)" stop-opacity=".025" />
            </linearGradient>
          </defs>
          {#each segments as s}
            {#if s.from !== s.to}
              <path
                d={s.d + ' L' + x(s.to) + ' 200 L' + x(s.from) + ' 200Z'}
                fill={'url(#' + gradient + ')'}
              />
              <path
                d={s.d}
                fill="none"
                stroke="var(--primary)"
                stroke-width="1.8"
                stroke-linejoin="round"
                vector-effect="non-scaling-stroke"
              />
            {/if}
          {/each}
        </svg>{/key}
      {#each segments as s}
        {#if s.from === s.to || (version && s.to === v.length - 1)}
          <i class="point" style:left={x(s.to) / 8 + '%'} style:top={y(v[s.to] ?? 0) / 2 + '%'}></i>
        {/if}
      {/each}
      <input
        type="range"
        aria-label={version ? 'Inspect estimated ADSB.fi message rate' : 'Inspect message rate'}
        min="0"
        max={v.length - 1}
        step="1"
        value={selected}
        aria-valuetext={sample(selected)}
        oninput={(e) => (index = e.currentTarget.valueAsNumber)}
        onfocus={() => {
          if (index < 0) index = v.length - 1;
        }}
        onblur={() => (index = -1)}
        onpointerdown={(e) => {
          if (!version) return;
          // Native slider positions assume equal spacing. Remote points are
          // timestamped, and part of the selected interval can still be empty.
          e.preventDefault();
          e.currentTarget.focus({ preventScroll: true });
          e.currentTarget.setPointerCapture(e.pointerId);
          inspect(e);
        }}
        onpointermove={(e) => {
          if (version || !e.buttons) inspect(e);
        }}
        onpointerleave={(e) => {
          if (e.pointerType !== 'touch' && !e.currentTarget.matches(':focus-visible')) index = -1;
        }}
        onkeydown={(e) => {
          if (e.key === 'Escape') index = -1;
        }}
      />
      {#if index >= 0 && index < v.length}
        <div class="cursor" style:left={x(index) / 8 + '%'}>
          {#if v[index] != null}<i style:top={y(v[index]!) / 2 + '%'}></i>{/if}
        </div>
        <b
          class="tooltip"
          style:left={'clamp(min(50%, 101px), ' + x(index) / 8 + '%, max(50%, 100% - 101px))'}
        >
          {sample(index)}
        </b>
      {/if}
    </div>
    <div class="row times">
      {#each [4, 3, 2, 1, 0] as n}
        <span>{clockTime(end - (minutes * n * 60000) / 4, clock, !!version)}</span>
      {/each}
    </div>
  {:else}<div class="empty">
      <Activity />
      {status}
    </div>{/if}
</section>

{#if details && version}
  <Modal title="ADSB.fi message rate" context="Estimated traffic" close={() => (details = false)}>
    <p>
      Each update compares the message counters for the same tracks in two snapshots from
      <a href="https://adsb.fi/" target="_blank" rel="noreferrer">adsb.fi</a>. The chart divides the
      increase by the elapsed time.
    </p>
    {#if estimate && live}
      <p>
        <b>
          {estimate.byId.size} of {live.contacts.length}
          {live.contacts.length === 1 ? 'track' : 'tracks'}
        </b>
        contributed over
        {Number(estimate.seconds.toFixed(2))}
        {estimate.seconds === 1 ? 'second' : 'seconds'}.
      </p>
    {:else}<p>{status}</p>{/if}
    <p>
      The estimate covers up to 400 nearby tracks within 220 NM, independent of zoom. New tracks,
      missing counters and resets are skipped. Gaps mean no comparable readings.
    </p>
    <p>
      Your receiver's own rate is {rate == null ? 'unavailable' : formatRate(rate) + ' msg/s'}.
      Switch the radar source to your receiver to see its history.
    </p>
  </Modal>
{/if}

<style>
  .legend {
    margin: 12px 0 28px;
    flex-wrap: wrap;
    font: 14px Plex;
    color: var(--muted);
  }
  .legend strong {
    font: 500 clamp(44px, 4vw, 64px)/1.05 Inter;
    letter-spacing: -0.065em;
    color: var(--ink);
    font-variant-numeric: tabular-nums;
  }
  .about {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font:
      12px Inter,
      sans-serif;
    min-height: 30px;
  }
  .about:hover {
    color: var(--primary);
  }
  a {
    color: var(--primary);
    text-decoration: underline;
  }
  .chart {
    container-type: inline-size;
    flex: 1;
    display: flex;
    flex-direction: column;
    overflow-wrap: normal;
  }
  .empty {
    flex: 1;
    text-align: center;
  }
  @container (max-width: 375px) {
    .about span {
      display: none;
    }
    .legend:has(.about) strong {
      font-size: clamp(29px, 11.5cqw, 41px);
    }
    .times span:nth-child(even) {
      display: none;
    }
  }
  .plot input {
    position: absolute;
    inset: 0;
    padding: 0;
    border: 0;
    width: 100%;
    height: 100%;
    opacity: 0;
    cursor: crosshair;
    touch-action: pan-y;
  }
  .plot:has(:focus-visible) {
    outline: 2px solid var(--primary);
    outline-offset: 4px;
  }
  .plot {
    margin: 0 7px 12px 40px;
    position: relative;
    min-height: clamp(132px, 10vw, 176px);
    flex: 1;
  }
  svg {
    position: absolute;
    width: 100%;
    height: 100%;
    overflow: visible;
  }
  @media (prefers-reduced-motion: no-preference) {
    .plot svg {
      animation: draw 400ms ease-out;
    }
  }
  @keyframes draw {
    from {
      clip-path: inset(-4px 100% -4px -4px);
    }
    to {
      clip-path: inset(-4px);
    }
  }
  .guide {
    position: absolute;
    width: 100%;
    border-top: 1px dashed var(--border);
  }
  .guide span {
    position: absolute;
    white-space: nowrap;
    right: calc(100% + 10px);
    transform: translateY(-50%);
  }
  .times {
    margin-left: 34px;
  }
  .plot,
  .times {
    font-family: Plex;
    font-variant-numeric: tabular-nums;
    color: var(--muted);
    font-size: 11px;
  }
  .cursor {
    position: absolute;
    top: 0;
    bottom: 0;
    border-left: 1px dashed var(--primary);
    pointer-events: none;
  }
  .point,
  .cursor i {
    position: absolute;
    width: 9px;
    height: 9px;
    border-radius: 50%;
    transform: translate(-50%, -50%);
    background: var(--primary);
    border: 2px solid var(--panel);
  }
  .point {
    pointer-events: none;
    width: 8px;
    height: 8px;
    border-width: 1px;
  }
  .tooltip {
    position: absolute;
    background: var(--ink);
    color: var(--panel);
    padding: 6px 9px;
    width: max-content;
    max-width: 100%;
    border-radius: 6px;
    top: 8%;
    transform: translateX(-50%);
    pointer-events: none;
  }
  @media (max-width: 730px) {
    .legend {
      margin: 10px 0 22px;
    }
    .legend strong {
      font-size: 38px;
    }
    .times,
    .plot {
      font-size: 10px;
    }
    .plot {
      margin-left: 32px;
    }
    .times {
      margin-left: 25px;
    }
    .times span:nth-child(even) {
      display: none;
    }
    .seg button {
      min-width: 30px;
    }
  }
</style>
