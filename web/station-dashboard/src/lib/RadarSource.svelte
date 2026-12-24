<script lang="ts">
  import { untrack } from 'svelte';
  import { ArrowUpRight, Globe2, MapPin, RadioTower } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import Dropdown from './Dropdown.svelte';
  import type { OpenDataVersion, Snapshot } from './model';

  let {
    snapshot,
    selected,
    choose,
    close,
    go,
  }: {
    snapshot: Snapshot;
    selected?: OpenDataVersion;
    choose: (version?: OpenDataVersion) => void;
    close: () => void;
    go: (page: string) => void;
  } = $props();
  let version = $state<OpenDataVersion>(untrack(() => selected ?? 'v3'));
</script>

<Modal title="Radar source" context="Overview" {close}>
  <div class="source">
    <RadioTower size={18} />
    <div>
      <b>This receiver</b>
      {#if !selected}<span>Current</span>{/if}
      <p>
        {snapshot.mode === 'demo'
          ? 'Simulated traffic in this demo.'
          : 'Local aircraft directly from readsb.'}
      </p>
    </div>
  </div>
  <div class="source">
    <Globe2 size={18} />
    <div>
      <b>ADSB.fi Open Data</b>
      {#if selected}<span>Current · {selected}</span>{/if}
      <p>
        Show nearby traffic and estimated messages per second from
        <a href="https://adsb.fi/" target="_blank" rel="noreferrer">adsb.fi</a>. Your receiver
        statistics and sharing settings stay unchanged.
      </p>
    </div>
  </div>
  {#if snapshot.mode !== 'live'}
    <p class="notice">Open Data requires a live station with a saved latitude and longitude.</p>
  {:else if !snapshot.locationReady}
    <p class="notice">
      Save and apply both latitude and longitude in Receiver before using Open Data.
    </p>
  {:else}
    <div class="choice">
      <b>Location API</b>
      <Dropdown
        label="Location API"
        value={version}
        options={[
          { value: 'v3', label: 'v3 · Recommended' },
          { value: 'v2', label: 'v2 · Legacy' },
        ]}
        onchange={(value: OpenDataVersion) => (version = value)}
      />
    </div>
    <p class="privacy">
      While this radar is visible, the station sends your saved coordinates rounded to two decimal
      places to adsb.fi every five seconds. Personal, non-commercial use only.
      <a href="https://github.com/adsbfi/opendata#terms" target="_blank" rel="noreferrer">
        Terms <ArrowUpRight size={13} />
      </a>
    </p>
  {/if}
  {#snippet footer()}
    {#if selected}
      <button class="primary" onclick={() => choose()}>Use receiver</button>
      {#if version !== selected}<button class="secondary" onclick={() => choose(version)}>
          Switch to {version}
        </button>{/if}
    {:else}
      <button class="secondary" onclick={close}>Cancel</button>
      {#if snapshot.mode === 'live' && !snapshot.locationReady}
        <button class="primary" onclick={() => go('Location')}>
          <MapPin size={15} />Location &amp; GPS
        </button>
      {:else}
        <button class="primary" disabled={snapshot.mode !== 'live'} onclick={() => choose(version)}>
          Use ADSB.fi
        </button>
      {/if}
    {/if}
  {/snippet}
</Modal>

<style>
  .source {
    display: flex;
    gap: 12px;
    align-items: flex-start;
  }
  .source > :global(svg) {
    color: var(--muted);
    margin-top: 2px;
  }
  .source + .source {
    padding-top: 16px;
    border-top: 1px solid var(--faint);
  }
  .source p {
    margin-top: 4px;
  }
  span {
    margin-left: 8px;
    font-size: 12px;
    color: var(--healthy);
  }
  a {
    color: var(--primary);
    text-decoration: underline;
    text-underline-offset: 2px;
  }
  .choice :global(.dropdown) {
    width: 100%;
  }
  .choice {
    display: grid;
    gap: 7px;
  }
  .notice,
  .privacy {
    background: var(--rail);
    padding: 12px 14px;
    border-radius: var(--radius);
  }
  p.privacy {
    font-size: 13px;
  }
  .privacy a {
    display: inline-flex;
    align-items: center;
    gap: 3px;
  }
</style>
