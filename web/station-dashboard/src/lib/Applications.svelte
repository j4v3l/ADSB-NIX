<script lang="ts">
  import {
    ArrowUpRight,
    Radar,
    Radio,
    PanelsTopLeft,
    Mail,
    Satellite,
    Headphones,
    Cable,
    ChevronRight,
    CircleAlert,
    CheckCircle2,
    Plus,
    Usb,
    Search,
    SlidersHorizontal,
    LockKeyhole,
  } from '@lucide/svelte';
  import { applications } from './applications';
  import ServiceIcon from './ServiceIcon.svelte';
  import Filter from './Filter.svelte';
  import AppSetup from './AppSetup.svelte';
  import FeederSetup from './FeederSetup.svelte';
  import { apps, feeds, assignments, type Settings, type Snapshot } from './model';

  let {
    snapshot,
    draft = $bindable(),
    values = $bindable(),
    scan,
    go,
    editor = $bindable(''),
  }: {
    snapshot: Snapshot;
    draft: Settings;
    values: Record<string, string>;
    scan: () => Promise<void>;
    go: (page: string) => void;
    editor?: string;
  } = $props();
  const links = $derived(applications(snapshot));
  const live = $derived(snapshot.mode === 'live');
  const viewer = $derived(snapshot.user?.role === 'Viewer');
  let browse = $state(false);
  let query = $state('');
  const filter = $derived(query.toLowerCase().trim());
  const groups: Record<string, typeof Radar> = {
    'Aircraft messages': Mail,
    'Air traffic': Radar,
    Feeders: Radio,
    'Receiver inputs': Cable,
    Satellite: Satellite,
    'Airband audio': Headphones,
    Operations: PanelsTopLeft,
  };
  const families = {
    rtl: 'RTL-SDR',
    airspy: 'Airspy',
    airspyhf: 'Airspy HF+',
    sdrplay: 'SDRplay',
    beast: 'Mode-S Beast',
  };
  const receivers = $derived(assignments(draft));
  function status(key: string) {
    const app = apps[key];
    if (draft[key] !== snapshot.settings[key] && !viewer)
      return draft[key] ? 'Enable in draft' : 'Disable in draft';
    if (snapshot.settings[key]) {
      if (!live) return snapshot.mode === 'project' ? 'Configured' : 'Demo';
      const unit = snapshot.telemetry.unit['docker-' + key];
      return (
        snapshot.telemetry.health?.[key] ||
        (unit === 'active' ? 'Running' : unit || 'Status unavailable')
      );
    }
    if (app.radio) {
      const family = app.radio;
      const detected = (snapshot.inventory?.devices ?? []).filter(
        (d) => (d.family ?? 'rtl') === family && !d.problem,
      );
      const free = detected.filter((d) => !receivers.some((r) => r.serial === d.serial));
      if (!detected.length) return families[family] + ' required';
      return families[family] + ' · ' + (free.length ? free.length + ' available' : 'All in use');
    }
    if (app.secrets.length) return 'Credentials required';
    if (['acarsbridge', 'hfdlobserver', 'jaero'].includes(key)) return 'Network source';
    if (app.requires.length)
      return 'Uses ' + app.requires.map((k) => apps[k]?.label ?? 'PlaneFence').join(', ');
    return 'Uses station data';
  }
  const installed = $derived(
    links.filter(
      (link) =>
        !apps[link.service] &&
        (!browse || filter) &&
        (link.label + ' ' + link.group + ' ' + link.host).toLowerCase().includes(filter),
    ),
  );
  const matches = $derived(
    Object.entries(apps).filter(([key, app]) => {
      const active = !!snapshot.settings[key];
      if (viewer && (!active || !links.some((link) => link.service === key))) return false;
      if (filter)
        return (app.label + ' ' + app.detail + ' ' + app.group + ' ' + key)
          .toLowerCase()
          .includes(filter);
      return active !== browse || (!viewer && draft[key] !== snapshot.settings[key]);
    }),
  );
</script>

<div class="tools">
  {#if !viewer}
    <div class="seg" role="group" aria-label="Application catalog">
      {#each ['Installed', 'Available'] as name, i}
        <button
          class={{ chosen: !filter && browse === !!i }}
          aria-pressed={!filter && browse === !!i}
          onclick={() => {
            browse = !!i;
            query = '';
          }}
        >
          {name}
        </button>
      {/each}
    </div>
  {/if}
  <Filter bind:query label="Search applications" />
</div>
{#if installed.length}
  <div class="apps">
    {#each ['Air traffic', 'Feeders', 'Operations'] as label}
      {const Icon = $derived(groups[label])}
      {const group = $derived(installed.filter((app) => app.group === label))}
      {#if group.length}
        <section class="card">
          <h2 class="section-title"><Icon size={17} />{label}</h2>
          {#each group as app (app.service)}
            {#snippet identity()}
              <ServiceIcon name={app.service} size={26} />
              <span class="grow"><b>{app.label}</b><small title={app.href}>{app.host}</small></span>
            {/snippet}
            {#if live}
              <a class="app" href={app.href} rel="noopener noreferrer" target="_blank">
                {@render identity()}<ArrowUpRight size={16} />
              </a>
            {:else}<div class="app">{@render identity()}</div>{/if}
          {/each}
        </section>
      {/if}
    {/each}
  </div>
{/if}
{#if matches.length}
  <div class="directory">
    {#each Object.entries(groups) as [group, Icon]}
      {const rows = $derived(matches.filter(([, app]) => app.group === group))}
      {#if rows.length}
        <section class="card">
          <h2 class="section-title">
            <Icon size={17} />{group}<span class="group-count">{rows.length}</span>
          </h2>
          {#each rows as [key, app] (key)}
            {const state = $derived(status(key))}
            {const open = $derived(links.find((link) => link.service === key))}
            {const failed = $derived(
              ['failed', 'unhealthy', 'dead', 'exited', 'restarting', 'inactive'].includes(state),
            )}
            {const good = $derived(['healthy', 'Running', 'running'].includes(state))}
            <div class="entry">
              <ServiceIcon name={key} size={24} />
              <div>
                <b>{app.label}</b>
                <p>{app.detail}</p>
                <span class={{ meta: true, good, notice: failed }}>
                  {#if failed}<CircleAlert size={13} />{:else if good}<CheckCircle2 size={13} />
                  {:else if app.radio}<Usb size={13} />{:else if app.secrets.length}<LockKeyhole
                      size={13}
                    />{/if}
                  {state}
                </span>
              </div>
              <div class="actions">
                {#if live && open && !failed}
                  <a
                    class="link"
                    href={open.href}
                    target="_blank"
                    rel="noopener noreferrer"
                    aria-label={'Open ' + app.label}
                  >
                    Open <ArrowUpRight size={14} />
                  </a>
                {/if}
                {#if !viewer}
                  <button
                    class="secondary"
                    aria-haspopup="dialog"
                    aria-label={(draft[key] ? 'Configure ' : 'Set up ') + app.label}
                    onclick={() => (editor = key)}
                  >
                    {#if draft[key]}<SlidersHorizontal
                        size={14}
                      />{#if !open || !live}Configure{/if}
                    {:else}<Plus size={14} />Set up{/if}
                  </button>
                {/if}
              </div>
            </div>
          {/each}
        </section>
      {/if}
    {/each}
  </div>
{/if}
{#if !matches.length && !installed.length}
  <div class="card empty">
    <Search size={18} />
    <p>No matching applications.</p>
    <button
      class="link"
      onclick={() => {
        query = '';
        browse = false;
      }}
    >
      Show installed <ChevronRight size={14} />
    </button>
  </div>
{:else if !live}
  <p class="hint">
    <LockKeyhole size={14} /> Application links become available on the live station.
  </p>
{/if}
{#if editor && apps[editor] && !viewer}
  {#key editor}
    {#if feeds[editor]}
      <FeederSetup
        id={editor}
        {snapshot}
        bind:draft
        bind:values
        {go}
        enable
        close={() => (editor = '')}
      />
    {:else}
      <AppSetup
        id={editor}
        {snapshot}
        bind:draft
        bind:values
        {scan}
        {go}
        close={() => (editor = '')}
      />
    {/if}
  {/key}
{/if}

<style>
  .apps {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(min(273px, 100%), 1fr));
    gap: var(--gap);
    align-items: start;
  }
  .card {
    container-type: inline-size;
  }
  .app {
    display: flex;
    align-items: center;
    gap: 13px;
    padding: 15px 0;
    border-top: 1px solid var(--faint);
  }
  .app:last-child {
    padding-bottom: 0;
  }
  small {
    margin-top: 3px;
    font: 12px/1.4 Plex;
    overflow-wrap: anywhere;
  }
  a > :global(svg) {
    color: var(--muted);
  }
  a:is(:hover, :focus-visible) b,
  a:is(:hover, :focus-visible) > :global(svg) {
    color: var(--primary);
  }
  a:hover b {
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  @media (prefers-reduced-motion: no-preference) {
    a > :global(svg) {
      transition: transform 160ms ease;
    }
    a:is(:hover, :focus-visible) > :global(svg) {
      transform: translate(2px, -2px);
    }
  }
  @media (min-width: 731px) and (max-width: 1160px) {
    .card {
      padding: 16px;
    }
  }
  @container (max-width: 290px) {
    .app {
      display: grid;
      grid-template-columns: auto minmax(0, 1fr) auto;
      gap: 3px 8px;
    }
    .app :global(.service-icon) {
      grid-row: 1/3;
    }
    .app .grow {
      display: contents;
    }
    a > :global(svg) {
      grid-column: 3;
      grid-row: 1;
    }
    small {
      grid-column: 2/-1;
      margin-top: 0;
    }
  }
  @container (max-width: 250px) {
    .app :global(.service-icon) {
      grid-row: 1;
    }
    small {
      grid-column: 1/-1;
      font-size: 11px;
      letter-spacing: -0.028em;
    }
  }

  .tools {
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 12px;
  }
  .tools :global(.filter) {
    width: min(var(--control), 100%);
  }
  .tools .seg button {
    padding-inline: 13px;
    font-size: 13px;
  }
  .directory {
    columns: 2 433px;
    column-gap: var(--gap);
  }
  .directory section {
    break-inside: avoid;
    margin-bottom: var(--gap);
  }
  .directory section:only-child {
    column-span: all;
  }
  .directory section:last-child {
    margin-bottom: 0;
  }
  .entry {
    padding: 15px 0;
    display: grid;
    grid-template-columns: auto 1fr auto;
    gap: 13px;
    align-items: center;
    border-top: 1px solid var(--faint);
  }
  .entry:last-child {
    padding-bottom: 0;
  }
  .entry b {
    display: block;
  }
  .entry p {
    font-size: 13px;
    margin: 3px 0;
    line-height: 1.5;
    color: var(--muted);
  }
  .entry .meta {
    display: flex;
    align-items: center;
    gap: 5px;
    color: var(--muted);
    font-size: 12px;
    margin-top: 6px;
  }
  .entry .meta.good {
    color: var(--healthy);
  }
  .entry .meta.notice {
    color: var(--amber);
  }
  .actions {
    display: flex;
    align-items: center;
    gap: 9px;
  }
  .actions .secondary {
    font-size: 13px;
    min-height: 32px;
    padding: 6px 11px;
  }
  .hint {
    display: flex;
    gap: 7px;
    align-items: center;
    font-size: 13px;
  }
  .group-count {
    margin-left: auto;
    color: var(--muted);
    font: 12px Plex;
  }
  .tools + .empty {
    padding: 42px 18px;
  }
  @container (max-width: 398px) {
    .entry {
      grid-template-columns: auto minmax(0, 1fr);
      gap: 10px;
      align-items: start;
    }
    .entry .actions {
      grid-column: 2;
    }
    .entry :global(.service-icon) {
      margin-top: 1px;
    }
  }
  @media (max-width: 730px) {
    .apps {
      grid-template-columns: 1fr;
    }
  }
</style>
