<script lang="ts">
  import ServiceIcon from './ServiceIcon.svelte';
  import {
    ExternalLink,
    SlidersHorizontal,
    KeyRound,
    Radio,
    Layers,
    Check,
    Minus,
  } from '@lucide/svelte';
  import Filter from './Filter.svelte';
  import FeederSetup from './FeederSetup.svelte';
  import {
    appKeys,
    direct,
    fields,
    feeds,
    feederSettings,
    legacyFeeds,
    networkStatus,
    type Settings,
    type Snapshot,
  } from './model';
  let {
    snapshot,
    draft = $bindable(),
    values = $bindable(),
    editor = $bindable(''),
    go,
  }: {
    snapshot: Snapshot;
    draft: Settings;
    values: Record<string, string>;
    editor?: string;
    go: (page: string) => void;
  } = $props();
  const admin = $derived(snapshot.user?.role === 'Admin');
  const project = $derived(snapshot.mode === 'project');
  let filter = $state('All');
  let query = $state('');
  const legacyCount = $derived(legacyFeeds.filter((key) => draft[key]).length);
  const groupLabel = legacyFeeds.map((key) => fields[key].label).join(', ');
  function toggleGroup() {
    const next = legacyCount !== legacyFeeds.length;
    for (const key of legacyFeeds) draft[key] = next;
  }
  const networks = Object.entries(feeds);
  const enabled = $derived(networks.filter(([key]) => draft[key]).length);
  const rows = $derived(
    networks.filter(
      ([key, feed]) =>
        (filter === 'All' || (filter === 'Enabled') === !!draft[key]) &&
        [feed[0], direct[key]?.host, key, ...feederSettings(key).map((k) => fields[k].label)]
          .join(' ')
          .toLowerCase()
          .includes(query.trim().toLowerCase()),
    ),
  );
  let enable = $state(false);
  function toggle(key: string) {
    if (key === 'aussieadsb' && !draft[key] && !draft.aussiePort) {
      enable = true;
      editor = key;
    } else draft[key] = !draft[key];
  }
</script>

<section class="card feeders">
  <div class="row list-title">
    <h2 class="section-title"><Radio size={17} />Networks <span>{enabled} enabled</span></h2>
    <Filter bind:query label="Search networks" />
    <div class="seg" role="group" aria-label="Filter networks">
      {#each ['All', 'Enabled', 'Off'] as name}
        <button
          class={{ chosen: filter === name }}
          aria-pressed={filter === name}
          onclick={() => (filter = name)}
        >
          {name}
        </button>
      {/each}
    </div>
  </div>
  <div class="community">
    <Layers size={17} />
    <div class="grow"><b>Community feeds</b><small>{groupLabel}</small></div>
    <button
      role="checkbox"
      aria-checked={legacyCount === legacyFeeds.length ? true : legacyCount ? 'mixed' : false}
      class="secondary"
      aria-label="Community feeds"
      onclick={toggleGroup}
    >
      {#if legacyCount === legacyFeeds.length}<Check size={15} />{:else if legacyCount}<Minus
          size={15}
        />{/if}
      {legacyCount} of {legacyFeeds.length}
    </button>
  </div>
  {#if snapshot.mode === 'live'}<p class="legend">
      Connected means readsb has an open link. Running describes a local service. Neither confirms
      that the network accepted your data.
    </p>{/if}
  <div class="network labels" aria-hidden="true">
    <span>Provider</span><span>{project ? 'Configuration' : 'Service'}</span>
    <span>Settings</span><span>Share</span>
  </div>
  {#each rows as [key, feed] (key)}
    {const f = $derived(fields[key])}
    {const changed = $derived(snapshot.settings[key] !== draft[key])}
    {const status = $derived(networkStatus(snapshot, key))}
    {const keys = $derived(appKeys(key, draft))}
    {const edited = $derived(
      keys.some((k) => values[k]) ||
        feederSettings(key).some((k) => draft[k] !== snapshot.settings[k]),
    )}
    {const missing = $derived(admin && keys.some((k) => !snapshot.keys.includes(k) && !values[k]))}
    {const legacy = $derived(key === 'radarbox' && !snapshot.settings.radarbox)}
    <div class="network">
      <div class="provider identity">
        <ServiceIcon name={key} size={22} />
        <div class="grow">
          <a href={feed[4]} target="_blank" rel="noreferrer">
            {f.label}<ExternalLink size={12} />
          </a>
          {#if legacy}<small>Choose AirNav Radar for a new station.</small>{/if}
        </div>
      </div>
      <span
        class={{
          health: true,
          active: (status === 'active' || status === 'connected') && !changed,
          bad: (status === 'failed' || status === 'disconnected') && !changed,
        }}
      >
        {changed
          ? draft[key]
            ? 'Enable in draft'
            : 'Disable in draft'
          : status === 'active'
            ? 'Running'
            : status[0].toUpperCase() + status.slice(1)}
      </span>
      <button
        class={{ credentials: true, edited, missing: missing && !!draft[key] }}
        aria-label={'Configure ' + f.label}
        aria-haspopup="dialog"
        title={edited
          ? 'Settings in draft'
          : missing
            ? 'Missing credentials'
            : admin && keys.length
              ? 'Credentials saved'
              : 'Feeder settings'}
        onclick={() => (editor = key)}
      >
        {#if missing && draft[key]}<KeyRound size={15} />{:else}<SlidersHorizontal size={15} />{/if}
        <span>{edited ? 'In draft' : missing && draft[key] ? 'Set up key' : 'Configure'}</span>
      </button>
      <button
        role="switch"
        aria-checked={!!draft[key]}
        aria-label={f.label}
        disabled={legacy}
        class="toggle"
        id={'edit-' + key}
        onclick={() => toggle(key)}
      >
        <span></span>
      </button>
    </div>
  {:else}
    <div class="empty">
      <p>No matching networks.</p>
      <button
        class="link"
        onclick={() => {
          filter = 'All';
          query = '';
        }}
      >
        Show all networks
      </button>
    </div>
  {/each}
</section>

{#if editor && feeds[editor]}
  {#key editor}
    <FeederSetup
      id={editor}
      {snapshot}
      bind:draft
      bind:values
      {go}
      {enable}
      close={() => {
        enable = false;
        editor = '';
      }}
    />
  {/key}
{/if}

<style>
  .community {
    display: flex;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
    padding: 12px 15px;
    background: var(--rail);
    border-radius: var(--radius);
    margin: 10px 0 14px;
  }
  .community small {
    display: block;
    color: var(--muted);
    margin-top: 3px;
  }
  .community .grow {
    flex: 1 1 160px;
  }
  .community .secondary {
    font-size: 12px;
    min-height: 30px;
    padding-inline: 11px;
    font-variant-numeric: tabular-nums;
  }
  .legend {
    font-size: 12px;
    margin: 12px 0;
  }
  .list-title :global(.filter) {
    width: min(260px, 100%);
    margin-left: auto;
  }
  @media (max-width: 860px) {
    .list-title :global(.filter) {
      order: 3;
      flex-basis: 100%;
      margin-left: 0;
    }
  }

  h2 span {
    font-size: 13px;
    margin-left: 8px;
    color: var(--muted);
    font-weight: 430;
    letter-spacing: normal;
  }
  .seg button {
    padding-inline: 12px;
    font: 500 13px Inter;
  }
  .network {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(130px, 24%) 119px 48px;
    align-items: center;
    column-gap: 14px;
    padding-block: 9px;
    border-top: 1px solid var(--faint);
    min-height: 54px;
  }
  .network:last-child {
    padding-bottom: 0;
    min-height: 44px;
  }
  .network.labels {
    color: var(--muted);
    font-size: 12px;
    padding-block: 6px 10px;
    min-height: 0;
    border: none;
  }
  .network.labels span:last-child,
  .toggle {
    justify-self: end;
  }
  .provider a {
    display: flex;
    width: fit-content;
    max-width: 100%;
    align-items: center;
    gap: 7px;
    font-weight: 570;
  }
  .provider a :global(svg) {
    color: var(--muted);
    opacity: 0.7;
  }
  .provider a:hover,
  .provider a:hover :global(svg) {
    color: var(--primary);
    opacity: 1;
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .provider small {
    display: block;
    color: var(--muted);
    font-size: 12px;
    margin-top: 3px;
  }
  .health {
    font: 480 13px Inter;
  }
  .credentials {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--muted);
    font-size: 13px;
    font-weight: 520;
    width: fit-content;
    min-height: 34px;
    padding: 5px 9px;
    margin-left: -9px;
    border-radius: 6px;
  }
  .credentials.missing {
    color: var(--amber);
  }
  .credentials.edited {
    color: var(--primary);
  }
  .credentials:is(:hover, :focus-visible) {
    background: var(--tint);
    color: var(--primary);
  }
  @media (max-width: 730px) {
    .list-title {
      margin-bottom: 10px;
    }
    .network.labels {
      display: none;
    }
    .network {
      grid-template-columns: minmax(0, 1fr) 38px 42px;
      gap: 3px 10px;
      padding-block: 12px;
    }
    .network .provider {
      align-items: flex-start;
    }
    .network .health {
      margin-left: 33px;
      font-size: 12px;
      gap: 6px;
    }
    .network .credentials,
    .network .toggle {
      grid-row: 1/3;
    }
    .network .toggle {
      grid-column: 3;
    }
    .network .credentials {
      margin-left: 0;
      grid-column: 2;
      width: 38px;
      height: 38px;
      justify-content: center;
      border: 1px solid var(--border);
    }
    .credentials :global(svg) {
      width: 17px;
      height: 17px;
    }
    .credentials span {
      display: none;
    }
    .provider a {
      font-size: 14px;
      gap: 5px;
    }
    .provider a :global(svg) {
      display: none;
    }
  }
</style>
