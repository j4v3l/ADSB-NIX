<script lang="ts">
  import FeederNetworks from './FeederNetworks.svelte';
  import { History, ChevronRight, TriangleAlert, Cpu, FolderGit2 } from '@lucide/svelte';
  import ApplicationShortcuts from './ApplicationShortcuts.svelte';
  import Equipment from './Equipment.svelte';
  import Scope from './Scope.svelte';
  import { watchOpenData, type OpenDataView } from './opendata';
  import Traffic from './Traffic.svelte';
  import { defaults } from './preferences';
  import { type Snapshot, type Telemetry, type RadarFrame, type OpenDataVersion } from './model';

  let {
    state: snapshot,
    sourceOpen = $bindable(false),
    aircraft,
    t,
    stream,
    go,
    scan,
  }: {
    state: Snapshot;
    sourceOpen?: boolean;
    aircraft: number | null;
    t: Telemetry;
    stream?: RadarFrame['status'];
    go: (page: string) => void;
    scan: () => Promise<void>;
  } = $props();
  let source = $state<{ version: OpenDataVersion; revision: string }>();
  const activeSource = $derived(
    snapshot.user?.role === 'Admin' &&
      snapshot.mode === 'live' &&
      snapshot.locationReady &&
      source?.revision === snapshot.revision
      ? source
      : undefined,
  );
  const version = $derived(activeSource?.version);
  let remote = $state.raw<OpenDataView>();
  $effect(() => {
    // A state refresh with an unchanged revision must not restart the poller.
    if (activeSource)
      return watchOpenData(activeSource.version, activeSource.revision, (next) => (remote = next));
    if (source) source = undefined;
  });
  function selectSource(next?: OpenDataVersion) {
    remote = undefined;
    source = next ? { version: next, revision: snapshot.revision } : undefined;
  }

  const viewer = $derived(snapshot.user?.role === 'Viewer');
  const project = $derived(snapshot.mode === 'project');
  const m = $derived(t.metrics);
  const preferences = $derived(snapshot.preferences ?? defaults);
  const failed = $derived(Object.values(t.unit).filter((s) => s === 'failed').length);
  const status = $derived.by(() => {
    if (stream === 'stale') return 'Waiting for fresh readsb data';
    if (stream === 'unavailable') return 'readsb unavailable';
    if (t.localReceiver === 'stale') return 'Decoder offline';
    if (aircraft === null) return 'Receiver data unavailable';
    if (aircraft === 0) return 'Waiting for aircraft';
    if ((t.localReceiver || t.located === false) && m.positioned && !t.contacts.length)
      return 'Waiting for receiver location';
    return 'Waiting for positions';
  });
</script>

{#if !project || t.localReceiver}
  <div class="primary-grid">
    <Scope
      updated={t.radarTime ?? t.time}
      {stream}
      readings={m}
      units={preferences.units}
      clock={preferences.clock}
      range={preferences.range}
      contacts={aircraft ? t.contacts : []}
      {snapshot}
      {go}
      {version}
      {remote}
      {selectSource}
      bind:sourceOpen
      {status}
    />
    <div class="signal card">
      <Traffic
        {version}
        {remote}
        clock={preferences.clock}
        history={preferences.history}
        values={t.series}
        now={t.radarTime ?? t.time}
        rate={m.rate}
      />
      <div class="indicators" role="group" aria-label="Receiver statistics">
        {#each [[aircraft, version ? 'Local total' : 'Aircraft'], [m.positioned, 'Positioned'], [m.gain, 'Gain', 'dB']] as [value, label, unit]}
          <div>
            <small>{label}</small>
            <strong>{value?.toLocaleString() ?? '—'}</strong>{#if unit && value != null}
              <span>{unit}</span>{/if}
          </div>
        {/each}
      </div>
    </div>
  </div>
  {#if t.localReceiver}
    {#each t.alerts as alert}<p class="banner bad">{alert}</p>{/each}
  {/if}
{/if}
<div class="summaries">
  {#if !viewer}
    <Equipment state={snapshot} draft={snapshot.settings} {scan} {go} />
  {/if}
  {#if !project}
    <section class="card">
      <div class="row">
        <h2 class="section-title"><Cpu size={17} />System</h2>
        {#if !viewer}
          <button
            class={{ link: true, bad: !!failed || t.alerts.length > 0 }}
            onclick={() => go(failed ? 'Services' : 'Monitoring')}
          >
            {#if failed}<TriangleAlert size={13} />{failed} failed
            {:else if t.alerts.length}<TriangleAlert size={13} />{t.alerts.length}
              {t.alerts.length === 1 ? 'alert' : 'alerts'}
            {:else}Monitoring{/if}
            <ChevronRight size={14} />
          </button>
        {:else if failed}<small class="bad">{failed} failed</small>{/if}
      </div>
      <div class="resources">
        {#each ['CPU', 'Memory', 'Disk', 'Temperature'] as label, i}
          {const n = $derived(t.resources[label])}
          <div>
            <div class="row">
              <small>{label}</small>
              <b>{n != null ? n + (i === 3 ? '°C' : '%') : '—'}</b>
            </div>
            <div class="meter">
              <i class={{ warn: n >= 85 }} style:width={Math.max(0, Math.min(100, n || 0)) + '%'}
              ></i>
            </div>
          </div>
        {/each}
      </div>
      {#if snapshot.system}
        <div class="generation">
          <span title={snapshot.system.version}>
            NixOS {snapshot.system.version.split('.').slice(0, 2).join('.')}
          </span>
          {#if snapshot.system.temporary}<span class="bad">Test system</span>
          {:else if snapshot.system.generation}<span>
              Generation {snapshot.system.generation}
            </span>{/if}
        </div>
      {/if}
    </section>
  {:else if !viewer}
    <section class="card project-info">
      <h2 class="section-title"><FolderGit2 size={17} />Project</h2>
      <div class="row">Target <code>{snapshot.arch}</code></div>
      <div class="row">Hardware file <b>{snapshot.hardware ? 'Present' : 'Missing'}</b></div>
      <div class="row">Secret editing <b>{snapshot.keyReady ? 'Available' : 'Locked'}</b></div>
    </section>
  {/if}
  <section class="card networks">
    <FeederNetworks {snapshot} {go} />
  </section>
</div>
<ApplicationShortcuts {snapshot} {go} services={['map', 'board', 'grafana']}>
  {#if !viewer}<button class="link" onclick={() => go('Activity')}>
      <History size={16} />Recent activity <ChevronRight size={14} />
    </button>{/if}
</ApplicationShortcuts>

<style>
  .primary-grid,
  .summaries {
    display: grid;
    grid-template-columns: minmax(0, 1.12fr) minmax(0, 1fr);
    gap: var(--gap);
  }
  .summaries {
    grid-template-columns: repeat(3, minmax(0, 1fr));
  }
  .generation {
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 4px 10px;
    margin-top: 16px;
    font: 11px Plex;
    color: var(--muted);
  }
  .summaries :global(.card) {
    container-type: inline-size;
    padding: 20px;
    min-height: 168px;
  }
  @media (min-width: 731px) {
    .summaries:not(:has(> :nth-child(3))) {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
  }
  .signal,
  .networks {
    display: flex;
    flex-direction: column;
    justify-content: space-between;
  }
  .signal {
    padding-bottom: 0;
    gap: 22px;
  }
  @media (min-width: 731px) {
    .primary-grid {
      grid-template-rows: auto auto;
      gap: 0;
      background: var(--panel);
      border: 1px solid var(--border);
      border-radius: var(--radius);
      overflow: hidden;
    }
    .primary-grid > .signal {
      border: 0;
      border-left: 1px solid var(--border);
      border-radius: 0;
    }
    .summaries {
      gap: 1px;
      background: var(--border);
      border-block: 1px solid var(--border);
    }
    .summaries :global(.card) {
      border: 0;
      border-radius: 0;
      background: var(--paper);
    }
    .primary-grid > :global(.scope),
    .primary-grid > .signal {
      display: grid;
      grid-template-rows: subgrid;
      grid-template-columns: minmax(0, 1fr);
      grid-row: span 2;
      row-gap: 0;
    }
    .signal > :global(.chart) {
      margin-bottom: 22px;
    }
    .indicators {
      margin-inline: calc(-1 * var(--inset));
      padding-inline: var(--inset);
    }
  }
  .indicators,
  .resources {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
  }
  .indicators {
    border-top: 1px solid var(--border);
    padding-block: 16px 18px;
  }
  .indicators div + div {
    border-left: 1px solid var(--border);
    padding-left: clamp(12px, 1.6vw, 25px);
  }
  .indicators small {
    font: 11px Plex;
    margin-bottom: 5px;
    white-space: nowrap;
  }
  strong {
    font-size: clamp(22px, 1.8vw, 29px);
    font-weight: 535;
    line-height: 1.1;
    letter-spacing: -0.045em;
    font-variant-numeric: tabular-nums;
  }
  .indicators span {
    margin-left: 4px;
    font: 13px Plex;
    color: var(--muted);
  }
  .resources {
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 18px 24px;
    margin-top: 23px;
  }
  .resources b {
    font: 13px Plex;
  }
  .meter {
    height: 4px;
    border-radius: 2px;
    background: var(--faint);
    margin-top: 7px;
  }
  .meter i {
    background: var(--primary);
    display: block;
    height: 100%;
    border-radius: inherit;
  }
  @media (prefers-reduced-motion: no-preference) {
    .meter i {
      transition: width 420ms ease-out;
    }
  }
  .meter i.warn {
    background: var(--accent);
  }
  .project-info .row {
    margin-top: 12px;
    font-size: 13px;
  }
  @container (max-width:260px) {
    .resources {
      gap: 16px 12px;
    }
    .resources .row {
      gap: 4px;
    }
    .resources b {
      font-size: 12px;
    }
  }
  @media (min-width: 731px) and (max-width: 1100px) {
    .summaries:has(> :nth-child(3)) {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
    .summaries:has(> :nth-child(3)) .networks {
      grid-column: 1/-1;
      min-height: auto;
    }
  }
  @media (min-width: 731px) and (max-width: 1140px) {
    .primary-grid {
      grid-template-columns: 1fr 1fr;
    }
    .indicators small {
      font-size: 11px;
    }
    .indicators div + div {
      padding-left: 9px;
    }
    .indicators {
      gap: 6px;
    }
  }
  @media (max-width: 730px) {
    .primary-grid,
    .summaries {
      grid-template-columns: minmax(0, 1fr);
    }
    .summaries :global(.card) {
      min-height: 0;
      padding: var(--inset);
    }

    .indicators {
      gap: 6px;
      padding-block: 13px;
    }
    .indicators small {
      font-size: 11px;
    }
    .indicators span {
      font-size: 10px;
    }
    .indicators div + div {
      padding-left: 10px;
    }
    .resources {
      margin-top: 17px;
    }
  }
</style>
