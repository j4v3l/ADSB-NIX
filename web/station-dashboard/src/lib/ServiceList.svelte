<script lang="ts">
  import ServiceIcon from './ServiceIcon.svelte';
  import { ChevronDown, ChevronRight, ChevronUp, RotateCw, Server } from '@lucide/svelte';
  import Filter from './Filter.svelte';
  import { units } from './model';
  let {
    services,
    go,
    disabled,
    maintain,
  }: {
    services: Record<string, string>;
    go: (page: string) => void;
    disabled: boolean;
    maintain: (id: string, label: string, detail: string) => void;
  } = $props();
  const actions: Record<string, string> = {
    'adsb-ml-exporter': 'ml',
    'adsb-ai-exporter': 'ai',
    'adsbdb-routeapi': 'adsbdb',
  };
  let query = $state(''),
    expanded = $state(false);
  const limit = 10;
  const rows = $derived(
    Object.entries(services)
      .filter(([key, status]) =>
        [key, units[key], status].join(' ').toLowerCase().includes(query.trim().toLowerCase()),
      )
      .sort(
        ([a, x], [b, y]) =>
          Number(y === 'failed') - Number(x === 'failed') ||
          (units[a] || a).localeCompare(units[b] || b),
      ),
  );
  const visible = $derived(query.trim() || expanded ? rows : rows.slice(0, limit));
</script>

<section class="card services">
  <div class="row list-title">
    <h2 class="section-title"><Server size={17} />System services</h2>
    {#if Object.keys(services).length}
      <Filter bind:query label="Filter by service or status" placeholder="Service or status" />
    {/if}
  </div>
  {#each visible as [unit, status] (unit)}
    <div class="field service">
      <div class="identity"><ServiceIcon name={unit} size={19} /><b>{units[unit] || unit}</b></div>
      <span class={{ health: true, active: status === 'active', bad: status === 'failed' }}>
        {status}
      </span>
      {#if unit === 'gpsd'}
        <button class="link" aria-label="Open GPS diagnostics" onclick={() => go('GPS')}>
          Details <ChevronRight size={14} />
        </button>
      {:else if actions[unit]}
        <button
          class="link"
          {disabled}
          aria-label={'Restart ' + (units[unit] || unit)}
          onclick={() =>
            maintain(
              actions[unit],
              'Restart ' + (units[unit] || unit),
              'This service will be unavailable briefly while it restarts.',
            )}
        >
          <RotateCw size={13} /> Restart
        </button>
      {/if}
    </div>
  {:else}
    <p>{query ? 'No matching services.' : 'Service state is available on the live station.'}</p>
  {/each}
  {#if !query.trim() && rows.length > limit}
    <button class="more" aria-expanded={expanded} onclick={() => (expanded = !expanded)}>
      {#if expanded}Show fewer services <ChevronUp size={15} />{:else}Show all {rows.length} services
        <ChevronDown size={15} />{/if}
    </button>
  {/if}
</section>

<style>
  .list-title :global(.filter) {
    width: min(56%, 242px);
  }
  .more {
    display: flex;
    justify-content: center;
    align-items: center;
    width: 100%;
    gap: 6px;
    font-size: 13px;
    font-weight: 550;
    padding: 14px 0 0;
    color: var(--primary);
    border-top: 1px solid var(--border);
  }
  .more:hover {
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .services .service {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(96px, 24%) 76px;
    min-height: var(--service-height);
    padding: 10px 0;
    border-color: var(--faint);
  }
  .service .health {
    font: 480 13px Inter;
    text-transform: capitalize;
  }
  .services .service:last-child {
    min-height: calc(var(--service-height) - 10px);
    padding-bottom: 0;
  }
  @media (max-width: 730px) {
    .services .service {
      grid-template-columns: minmax(0, 1fr) auto;
      row-gap: 3px;
    }
    .service .health {
      margin-left: 30px;
    }
    .list-title :global(.filter) {
      width: 100%;
    }
  }
</style>
