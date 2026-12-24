<script lang="ts">
  import { Info, Search } from '@lucide/svelte';
  import AircraftIcon from './AircraftIcon.svelte';
  import { aircraftDescription, aircraftSymbol } from './aircraft';
  import { formatRate, type OpenDataView } from './opendata';
  import type { Contact } from './model';
  import Modal from './Modal.svelte';
  import LoadMore from './LoadMore.svelte';
  import type { displayUnits } from './preferences';
  let {
    units,
    contacts,
    selected,
    choose,
    close,
    demo,
    openData = false,
    estimate,
    status,
    docked = false,
  }: {
    units: ReturnType<typeof displayUnits>;
    contacts: Contact[];
    selected?: string;
    choose: (flight: Contact) => void;
    close: () => void;
    demo: boolean;
    openData?: boolean;
    estimate?: OpenDataView['estimate'];
    status?: string;
    docked?: boolean;
  } = $props();
  let search = $state<HTMLInputElement>();
  let symbolsOpen = $state(false);
  const examples = [
    ['C172', 'Light plane', 0],
    ['B738', 'Airliner', 0],
    ['A388', 'Heavy jet', 0],
    ['R44', 'Helicopter', 0],
    ['B738', 'Direction unknown', null],
  ] as const;
  export function focusSearch() {
    search?.focus();
  }
  const batch = 24;
  let query = $state(''),
    limit = $state(batch);
  const matches = $derived(
    contacts
      .filter((c) =>
        [c.call, c.id, c.typeCode].some((value) =>
          value?.toUpperCase().includes(query.trim().toUpperCase()),
        ),
      )
      .sort((a, b) => a.nm - b.nm),
  );
</script>

{#snippet toolbar()}
  <label class="filter">
    <Search size={16} />
    <input
      bind:this={search}
      data-initial={!docked || undefined}
      type="search"
      aria-label="Find aircraft"
      placeholder="Callsign, hex ID or type"
      onkeydown={(e) => {
        if (e.key === 'Escape' && !e.isComposing) {
          if (docked && query) {
            e.preventDefault();
            query = '';
            limit = batch;
            return;
          }
          e.preventDefault();
          close();
        }
      }}
      bind:value={query}
      oninput={() => (limit = batch)}
    />
  </label>
{/snippet}
{#snippet rows()}
  {#key query}
    <div class="flights">
      <div class="columns labels">
        <span>Flight</span><span>Altitude</span><span>Speed</span><span>Range</span>
        <button
          class="key"
          aria-label="Aircraft symbols"
          aria-haspopup="dialog"
          title="Aircraft symbols"
          onclick={() => (symbolsOpen = true)}
        >
          <Info size={15} />
        </button>
      </div>
      {#each matches.slice(0, limit) as flight (flight.id)}
        {const symbol = $derived(aircraftSymbol(flight))}
        {const description = $derived(
          aircraftDescription(symbol.description, estimate?.byId.get(flight.id)),
        )}
        <button
          class={{ columns: true, selected: selected === flight.id }}
          title={description}
          onclick={() => choose(flight)}
          aria-pressed={selected === flight.id}
        >
          <span>
            <b>
              <span class="sr-only">Show </span>{flight.call}<span class="sr-only"> on scope</span>
            </b>
            {#if flight.typeCode || (flight.id !== flight.call && !demo)}
              <small>
                {[flight.typeCode, !demo && flight.call !== flight.id && flight.id]
                  .filter(Boolean)
                  .join(' · ')}
              </small>
            {/if}
          </span>
          <span>{units.altitude(flight.alt)}</span>
          <span>{units.speed(flight.speed)}</span>
          <span>{units.range(flight.nm)}</span>
          <AircraftIcon {symbol} />
        </button>
      {:else}
        <p>{query ? 'No matching aircraft.' : (status ?? 'Waiting for aircraft positions.')}</p>
      {/each}
      {#if limit < matches.length}
        {#key limit}<LoadMore load={() => (limit += batch)} label="Show more aircraft" />{/key}
      {/if}
    </div>
  {/key}
{/snippet}
{#snippet footer()}
  <small class="grow">
    {#if openData}<a href="https://adsb.fi/" target="_blank" rel="noreferrer">adsb.fi</a> ·
    {/if}
    <span role="status">{Math.min(matches.length, limit)} of {matches.length} aircraft</span>
    {#if estimate}
      <span class="rate">≈ {formatRate(estimate.rate)} msg/s</span>
    {/if}
  </small>
  <button class="secondary" onclick={close}>Close</button>
{/snippet}

{#if docked}
  <section class="directory" aria-label="Aircraft list">
    <div class="list-heading">
      <h2>Flights <span>{contacts.length}</span></h2>
      {@render toolbar()}
    </div>
    <div class="flight-scroll" role="region" aria-label="Flight results">
      {@render rows()}
    </div>
    <div class="list-footer">{@render footer()}</div>
  </section>
{:else}
  <Modal
    {close}
    title="Aircraft list"
    context={openData ? 'ADSB.fi Open Data' : demo ? 'Simulated traffic' : 'Receiver traffic'}
    wide
    {toolbar}
    {footer}
  >
    {@render rows()}
  </Modal>
{/if}

{#if symbolsOpen}
  <Modal title="Aircraft symbols" context="Radar" close={() => (symbolsOpen = false)}>
    <p>
      Icon size follows the typical wingspan for a known aircraft type. When the type is missing,
      the radar uses the reported aircraft class.
    </p>
    <div class="examples">
      {#each examples as [typeCode, label, track]}
        <AircraftIcon symbol={aircraftSymbol({ typeCode, track })} />
        <div>{label}</div>
        <small>{typeCode}</small>
      {/each}
    </div>
    <p>
      An outline means the direction is unknown. A solid aircraft points along its track, true
      heading or calculated track, in that order.
    </p>
    <p>
      The receiver can count aircraft before it has their positions. Only flights with a recent
      position appear on the radar and in this list.
    </p>
  </Modal>
{/if}

<style>
  .key {
    display: grid;
    place-items: center;
    justify-self: center;
    height: 28px;
    width: 28px;
    margin-block: -6px;
    border-radius: 50%;
  }
  .key:is(:hover, :focus-visible) {
    color: var(--primary);
    background: var(--tint);
  }
  .examples {
    display: grid;
    grid-template-columns: 35px 1fr auto;
    gap: 10px 14px;
    align-items: center;
    font-size: 14px;
    --icon-size: 19px;
  }
  .examples :global(svg) {
    justify-self: center;
    color: var(--primary);
  }
  .examples small {
    font: 12px Plex;
  }
  a {
    color: var(--primary);
    text-decoration: underline;
  }
  .directory {
    container-type: inline-size;
    display: grid;
    grid-template-rows: auto minmax(0, 1fr) auto;
    min-height: 0;
    background: var(--panel);
    border-left: 1px solid var(--border);
  }
  .list-heading {
    display: grid;
    gap: 16px;
    padding: 20px;
  }
  h2 {
    display: flex;
    align-items: baseline;
    gap: 8px;
    font-size: 19px;
    white-space: nowrap;
  }
  h2 span {
    font: 14px Plex;
    color: var(--muted);
  }
  .list-footer {
    display: flex;
    align-items: center;
    padding: 12px 20px;
    border-top: 1px solid var(--border);
  }
  .rate {
    display: block;
    color: var(--ink);
    font: 12px Plex;
    margin-top: 2px;
  }
  .flight-scroll {
    overflow: auto;
    overscroll-behavior: contain;
    scrollbar-gutter: stable;
    padding-inline: 14px 0;
    border-top: 1px solid var(--border);
    outline-offset: -3px;
  }
  .directory .columns {
    gap: 6px;
    font-size: 12px;
  }
  .directory .labels {
    font-size: 10px;
    min-height: 40px;
  }
  .directory .columns small {
    font: 11px Plex;
    margin-top: 4px;
  }
  @media (max-width: 900px) {
    a {
      color: var(--primary);
      text-decoration: underline;
    }
    .directory {
      border: 0;
      border-top: 1px solid var(--border);
    }
    .list-heading {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 12px 16px;
    }
    h2 {
      font-size: 16px;
    }
    .list-heading label {
      max-width: 240px;
      min-width: 0;
    }
    .list-heading input {
      min-width: 0;
    }
    .flight-scroll {
      padding-inline: 10px;
      scrollbar-gutter: auto;
    }
    .list-footer {
      padding: 8px 16px;
    }
  }

  .columns {
    display: grid;
    grid-template-columns: 1.4fr 1fr 1fr 1fr 24px;
    text-align: right;
    gap: 12px;
    align-items: center;
    padding: 13px 6px;
    width: 100%;
    font: 13px Plex;
    border-bottom: 1px solid var(--border);
    font-variant-numeric: tabular-nums;
  }
  .columns > span:first-child {
    text-align: left;
    overflow-wrap: anywhere;
  }
  .columns small {
    display: block;
    margin-top: 3px;
    font-size: 11px;
    color: var(--muted);
  }
  b {
    font-weight: 500;
  }
  .labels {
    background: var(--panel);
    position: sticky;
    top: 0;
    font-size: 11px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: var(--muted);
  }
  button.columns:is(:hover, :focus-visible) {
    background: var(--tint);
  }
  button.columns.selected {
    background: light-dark(#f9e9df, #3c2c24);
    box-shadow: inset 3px 0 var(--accent);
  }
  button.columns :global(svg) {
    color: var(--muted);
    justify-self: center;
  }
  button.columns.selected b,
  button.columns.selected :global(svg) {
    color: var(--amber);
  }
  button:focus-visible {
    outline-offset: -2px;
  }
  .flights p {
    padding-block: 24px;
    text-align: center;
  }
  @media (max-width: 550px) {
    .columns {
      grid-template-columns: 1.15fr 1fr 1fr 22px;
      font-size: 11px;
      gap: 5px;
      padding-inline: 6px;
    }
    .columns > span:nth-child(3) {
      display: none;
    }
    .labels {
      font-size: 10px;
    }
  }
  @container (max-width:435px) {
    .directory .columns {
      grid-template-columns: minmax(0, 1.15fr) 1fr 1fr 22px;
      font-size: 11px;
      padding-inline: 6px;
    }
    .directory .columns > span:nth-child(3) {
      display: none;
    }
    .directory .labels {
      font-size: 10px;
    }
  }
</style>
