<script lang="ts">
  import ServiceIcon, { serviceFor } from './ServiceIcon.svelte';
  import {
    Check,
    LockKeyhole,
    MapPin,
    RadioTower,
    Radio,
    PanelsTopLeft,
    ListFilter,
  } from '@lucide/svelte';
  import { credentialHint, feeds, secrets, type Snapshot } from './model';
  import Filter from './Filter.svelte';

  let {
    snapshot,
    missing,
    filter = $bindable({ query: '' }),
    values = $bindable(),
    locationOnly = false,
    go,
  }: {
    snapshot: Snapshot;
    missing: string[];
    filter?: { query: string; keys?: string[] };
    values: Record<string, string>;
    locationOnly?: boolean;
    go: (page: string) => void;
  } = $props();

  const icons: Record<string, typeof MapPin> = {
    'Fallback location': MapPin,
    Station: RadioTower,
    'Feeder networks': Radio,
    Applications: PanelsTopLeft,
  };
  const location = Object.keys(secrets).filter((k) => k.startsWith('adsb_location_'));
  const station = [...location, 'adsb_ultrafeeder_uuid'];
  const network = new Set([
    'adsb_radar1090_hmac',
    ...Object.values(feeds).flatMap((feed) => feed.slice(5)),
  ]);
  const groups = $derived(
    locationOnly
      ? [{ label: 'Fallback location', keys: location }]
      : [
          { label: 'Station', keys: station },
          {
            label: 'Feeder networks',
            keys: Object.keys(secrets).filter((k) => network.has(k) && !station.includes(k)),
          },
          {
            label: 'Applications',
            keys: Object.keys(secrets).filter((k) => !network.has(k) && !station.includes(k)),
          },
        ],
  );
  // Keep the selected fields in place as typing removes keys from the missing list.
  const visible = $derived(
    groups
      .map(({ label, keys }) => ({
        label,
        keys: keys.filter(
          (k) =>
            (!filter.keys || filter.keys.includes(k)) &&
            (label + ' ' + secrets[k] + ' ' + k)
              .toLowerCase()
              .includes(filter.query.trim().toLowerCase()),
        ),
      }))
      .filter((group) => group.keys.length),
  );
</script>

{#snippet note()}
  <div class={{ note: true, locked: !snapshot.keyReady }}>
    <LockKeyhole size={15} />
    {#if !snapshot.keyReady}
      <p>
        Secret editing is locked. Install SOPS and restore the matching age key. <button
          class="link"
          onclick={() => go('Setup')}
        >
          Open setup
        </button>
      </p>
    {:else if snapshot.mode === 'demo'}
      <p>Practice with sample values only. Never enter a real key in the demo.</p>
    {:else}
      <p>
        {locationOnly
          ? 'Enter decimal degrees and altitude in meters. Leave fields blank to keep the saved values.'
          : 'SOPS encrypts replacements when you save.'}
      </p>
    {/if}
  </div>
{/snippet}

{#if !locationOnly}
  <div class="tools row">
    <Filter bind:query={filter.query} label="Filter credentials" />
    {#if missing.length || filter.keys}
      <button
        aria-pressed={!!filter.keys}
        class="secondary"
        onclick={() => (filter = { query: '', keys: filter.keys ? undefined : missing })}
      >
        <ListFilter size={15} />{filter.keys
          ? 'Show all credentials'
          : 'Missing required (' + missing.length + ')'}
      </button>
    {/if}
    {@render note()}
  </div>
{/if}
{#each visible as group (group.label)}
  <section class={{ card: true, locationOnly }}>
    {const Icon = $derived(icons[group.label])}
    <h2 class="section-title"><Icon size={17} />{group.label}</h2>
    {#if locationOnly}{@render note()}{/if}
    <div class={{ keys: true, stationKeys: group.label === 'Station' }}>
      {#each group.keys as key (key)}
        {const configured = $derived(snapshot.keys.includes(key))}
        {const db = $derived(key === 'adsb_skystats_db_password' && configured)}
        <div class="key">
          <div class="row">
            {const service = $derived(serviceFor(key))}
            <label for={'sec-' + key}>
              {#if service}<ServiceIcon name={service} size={16} />{/if}
              {secrets[key]}
            </label>
            {#if values[key]}<small class="saved">In draft</small>
            {:else if configured}<small class="saved"><Check size={13} />Saved</small>
            {:else if missing.includes(key)}<small class="bad">Required</small>
            {:else}<small>Not set</small>{/if}
          </div>
          <div class="value">
            <input
              id={'sec-' + key}
              type="password"
              disabled={!snapshot.keyReady || (db && snapshot.mode === 'project')}
              bind:value={values[key]}
              placeholder={configured ? '••••••••' : 'Enter value'}
              autocomplete="new-password"
              maxlength="2048"
            />
            {#if credentialHint(key)}<p>{credentialHint(key)}</p>{/if}
            {#if db}
              <p>
                {snapshot.mode === 'project'
                  ? 'Rotate from the live station.'
                  : 'Rotate separately with SkyStats running. Back up the database first.'}
              </p>
            {/if}
          </div>
        </div>
      {/each}
    </div>
  </section>
{:else}
  <section class="card empty">
    <p>No matching credentials.</p>
    <button class="link" onclick={() => (filter = { query: '' })}> Clear filters </button>
  </section>
{/each}

<style>
  .tools {
    justify-content: flex-start;
    flex-wrap: wrap;
    gap: 12px;
  }
  .tools :global(.filter) {
    width: min(300px, 100%);
  }
  .tools .secondary {
    align-self: center;
    min-height: 41px;
  }
  .tools .secondary[aria-pressed='true'] {
    color: var(--primary);
    border-color: var(--primary);
    background: var(--tint);
  }
  .note {
    display: flex;
    align-items: flex-start;
    gap: 8px;
    color: var(--muted);
  }
  .note :global(svg) {
    margin-top: 2px;
  }
  .tools .note {
    margin-left: auto;
    flex: 0 1 auto;
  }
  .note .link {
    color: var(--primary);
    font-size: inherit;
    text-decoration: underline;
  }
  .locked,
  .locked p {
    color: var(--amber);
  }
  .keys {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 20px 24px;
  }
  .locationOnly .keys {
    grid-template-columns: minmax(0, 1fr);
    margin-top: 20px;
  }
  .key {
    display: grid;
    grid-template-rows: subgrid;
    grid-row: span 2;
    min-width: 0;
    row-gap: 7px;
  }
  .value {
    min-width: 0;
  }
  @media (min-width: 1221px) {
    .stationKeys {
      grid-template-columns: repeat(4, minmax(0, 1fr));
    }
  }
  .key label {
    display: flex;
    gap: 7px;
    align-items: center;
    line-height: 1.42;
    min-width: 0;
    cursor: pointer;
  }
  .key .row {
    align-items: center;
  }
  .key:focus {
    outline: 2px solid var(--accent);
    outline-offset: 4px;
  }
  .key input {
    width: 100%;
  }
  .key small {
    white-space: nowrap;
    display: inline-flex;
    align-items: center;
    gap: 4px;
  }
  .saved {
    color: var(--healthy);
  }
  .key p {
    font-size: 12px;
    margin-top: 7px;
  }
  @media (max-width: 1220px) {
    .keys {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
    .tools .note {
      margin-left: 0;
      flex-basis: 100%;
    }
  }
  @media (max-width: 710px) {
    .keys {
      grid-template-columns: minmax(0, 1fr);
      gap: 16px;
    }
    .tools :global(.filter) {
      width: 100%;
    }
    .key label {
      font-size: 13px;
    }
  }
</style>
