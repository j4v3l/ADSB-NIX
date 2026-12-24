<script lang="ts">
  import { untrack } from 'svelte';
  import { ArrowUpRight, Check, CircleAlert, RadioTower } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import CredentialInputs from './CredentialInputs.svelte';
  import { getFeedback } from './feedback.svelte';
  import {
    apps,
    appKeys,
    direct,
    fields,
    feeds,
    feederSettings,
    fieldError,
    type Settings,
    type Snapshot,
  } from './model';

  let {
    id,
    snapshot,
    draft = $bindable(),
    values = $bindable(),
    enable = false,
    go,
    close,
  }: {
    id: string;
    snapshot: Snapshot;
    draft: Settings;
    values: Record<string, string>;
    enable?: boolean;
    go: (page: string) => void;
    close: () => void;
  } = $props();

  const feedback = getFeedback();
  const label = $derived(fields[id].label);
  const app = $derived(apps[id]);
  const network = $derived(direct[id]);
  const legacy = $derived(id === 'radarbox' && !snapshot.settings.radarbox);
  const options = $derived(feederSettings(id));
  // The open dialog owns its edits. Closing it discards just this session.
  const local = $state<Settings>(untrack(() => ({ ...draft, [id]: enable || !!draft[id] })));
  let pending = $state<Record<string, string>>({});
  const keys = $derived(appKeys(id, local));
  const changed = $derived(
    [id, ...options].some((key) => draft[key] !== local[key]) ||
      (snapshot.user?.role === 'Admin' && snapshot.keyReady && keys.some((key) => pending[key])),
  );
  const problem = $derived.by(() => {
    if (id === 'aussieadsb' && local[id] && !local.aussiePort)
      return 'Enter the port assigned by AussieADSB.';
    for (const key of options) {
      if (!fieldError(key, local[key])) continue;
      if (key === 'radarvirtuelLabel')
        return 'Use 1–48 letters, digits, dots, underscores or hyphens for the station label.';
      return fields[key].label + ' · ' + fieldError(key, local[key]);
    }
    return '';
  });

  function stage() {
    if (!changed || problem || legacy) return;
    for (const key of [id, ...options]) draft[key] = local[key];
    if (snapshot.user?.role === 'Admin' && snapshot.keyReady)
      for (const key of keys) if (pending[key]) values[key] = pending[key];
    feedback.show(label + ' updated in your draft.');
    close();
  }
</script>

<Modal title={label} context="Feeder settings" {close}>
  <form
    id="setup-feeder"
    class="modal-form"
    onsubmit={(event) => {
      event.preventDefault();
      stage();
    }}
  >
    <div class="info">
      {#if legacy}
        <p>RadarBox is a legacy integration. Choose AirNav Radar for a new station.</p>
      {:else if app}
        <p>{app.detail} {app.note ?? ''}</p>
      {:else if network?.note || fields[id].hint}
        <p>{network?.note} {fields[id].hint ?? ''}</p>
      {/if}
      <div class="row inline">
        <a href={feeds[id][4]} target="_blank" rel="noreferrer">
          Provider website <ArrowUpRight size={14} />
        </a>
        {#if app}<a href={app.docs} target="_blank" rel="noreferrer">
            Setup guide <ArrowUpRight size={14} />
          </a>{/if}
      </div>
    </div>
    {#if !legacy}
      <div class="controls">
        <div class="row">
          <b>Share receiver data</b>
          <button
            type="button"
            class="toggle"
            role="switch"
            aria-label={'Share with ' + label}
            aria-checked={!!local[id]}
            onclick={() => (local[id] = !local[id])}
          >
            <span></span>
          </button>
        </div>
        {#each options as key (key)}
          {const field = $derived(fields[key])}
          {#if field.kind === 'toggle'}
            <div class="row">
              <b>{key === 'radar1090Secure' ? field.label : 'Multilateration (MLAT)'}</b>
              <button
                type="button"
                class="toggle"
                role="switch"
                id={'edit-' + key}
                aria-label={field.label}
                aria-checked={!!local[key]}
                onclick={() => (local[key] = !local[key])}
              >
                <span></span>
              </button>
            </div>
          {:else if key === 'aussiePort'}
            <label>
              Assigned port
              <input
                id="edit-aussiePort"
                type="number"
                min="1"
                max={field.max}
                aria-label={field.label}
                required={!!local[id]}
                value={local[key] || ''}
                oninput={(e) => (local[key] = Number(e.currentTarget.value))}
              />
            </label>
          {:else}
            <label>
              {field.label}
              <input
                id={'edit-' + key}
                aria-label={label + ' ' + field.label}
                maxlength="48"
                autocomplete="off"
                bind:value={local[key]}
              />
              {#if field.hint}<small>{field.hint}</small>{/if}
            </label>
          {/if}
        {/each}
      </div>
      {#if problem}<p role="alert" class="warn"><CircleAlert size={15} />{problem}</p>{/if}
      {#if network}
        <div class="destination">
          <RadioTower size={15} />
          <div>
            <span>
              {network.host}{#if network.port || local.aussiePort}:{network.port ||
                  local.aussiePort}{/if}
            </span>
            {#if network.mlatPort && local['mlat_' + id]}
              <span>MLAT · {network.mlatHost}:{network.mlatPort}</span>
            {/if}
          </div>
        </div>
      {/if}
      {#if id === 'adsbfi'}
        <div class="info">
          <p>View nearby aircraft with ADSB.fi Open Data independently of this feed.</p>
          {#if snapshot.user?.role === 'Admin' && snapshot.mode === 'live' && !changed}
            <button type="button" class="link" onclick={() => go('Radar source')}>
              Choose radar source <ArrowUpRight size={14} />
            </button>
          {/if}
        </div>
      {/if}
      {#if keys.length}
        <CredentialInputs {snapshot} {keys} {values} bind:pending {go} />
      {:else}
        <small>No provider key needed.</small>
      {/if}
    {/if}
  </form>
  {#snippet footer()}
    <button class="secondary" onclick={close}>{legacy ? 'Close' : 'Cancel'}</button>
    {#if !legacy}
      <button class="primary" form="setup-feeder" disabled={!changed || !!problem}>
        <Check size={16} /> Add to draft
      </button>
    {/if}
  {/snippet}
</Modal>

<style>
  .info,
  .controls {
    display: grid;
    gap: 12px;
  }
  .info a,
  .destination,
  .warn {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 13px;
    color: var(--primary);
  }
  .info .row {
    justify-content: flex-start;
    gap: 10px 18px;
  }
  .info a:hover {
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .controls {
    padding-top: 14px;
    border-top: 1px solid var(--faint);
  }
  .controls .row {
    min-height: 32px;
  }
  .destination {
    gap: 10px;
    background: var(--rail);
    border-radius: var(--radius);
    padding: 10px 12px;
    font: 12px/1.7 Plex;
    color: var(--muted);
  }
  .destination span,
  small {
    display: block;
  }
  small {
    color: var(--muted);
    font-size: 12px;
    font-weight: 400;
  }
  label small {
    margin-top: 6px;
  }
  .warn {
    color: var(--amber);
  }
</style>
