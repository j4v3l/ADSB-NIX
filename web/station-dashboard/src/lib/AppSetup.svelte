<script lang="ts">
  import { untrack } from 'svelte';
  import { ArrowUpRight, Check, CircleAlert, RefreshCw, Usb } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import CredentialInputs from './CredentialInputs.svelte';
  import Dropdown from './Dropdown.svelte';
  import {
    apps,
    appKeys,
    alternateSources,
    appRequirements,
    assignments,
    indexConflict,
    dependencies,
    fieldError,
    fields,
    radioLabel,
    selectedSource,
    type Settings,
    type Snapshot,
  } from './model';
  import { getFeedback } from './feedback.svelte';

  let {
    id,
    snapshot,
    draft = $bindable(),
    values = $bindable(),
    scan,
    go,
    close,
  }: {
    id: string;
    snapshot: Snapshot;
    draft: Settings;
    values: Record<string, string>;
    scan: () => Promise<void>;
    go: (page: string) => void;
    close: () => void;
  } = $props();
  const feedback = getFeedback();
  const app = $derived(apps[id]);
  const admin = $derived(snapshot.user?.role === 'Admin');
  const local = $state<Settings>(untrack(() => ({ ...draft, [id]: true })));
  let pending = $state<Record<string, string>>({});
  const original = $derived(!!draft[id]);
  const requiredApps = $derived(dependencies(id, local));
  const keys = $derived(appKeys(id, local));
  const source = $derived(selectedSource(draft));
  const serial = $derived(id + 'Serial');
  const devices = $derived(
    (snapshot.inventory?.devices ?? []).filter((d) => (d.family ?? 'rtl') === app.radio),
  );
  const owners = $derived(
    assignments(draft).filter(
      (owner) =>
        owner.key !== serial &&
        !(app.source1090 && (owner.key === 'sdr' || owner.key === source + 'Serial')),
    ),
  );
  const radios = $derived(
    devices.map((d) => {
      const used = owners.find((o) => o.serial === d.serial);
      return {
        value: d.serial || '!' + d.port,
        label: d.model + (d.serial ? ' · ' + d.serial : ''),
        detail: d.problem || (used ? 'Used by ' + radioLabel(used.band) : 'USB ' + d.port),
        disabled: !!d.problem || !!used,
      };
    }),
  );
  let manual = $state(false);
  const manualEntry = $derived(
    manual ||
      !radios.length ||
      (local[serial] !== 'unassigned' && !radios.some((d) => d.value === local[serial])),
  );
  let scanning = $state(false);
  let attempted = $state(false);
  const replacement = $derived(app.source1090 && source !== id);
  const needs = $derived(
    Object.entries(apps)
      .filter(([k]) => draft[k] && appRequirements(k, draft).includes(id))
      .map(([, a]) => a.label),
  );
  const openData = $derived(id === 'api2sbs' && local.apiProvider === 'ADSB.fi' && local[id]);
  const locationMissing = $derived(openData && !snapshot.locationReady);
  const problem = $derived.by(() => {
    if (locationMissing)
      return 'Save latitude and longitude in Receiver before using ADSB.fi Open Data.';
    if (!local[id]) return needs.length ? 'Disable ' + needs.join(', ') + ' first.' : '';
    for (const name of app.settings) {
      const error = fieldError(name, local[name]);
      if (error) return fields[name].label + ' · ' + error;
      if (local[name] === 'unassigned') return 'Choose the ' + fields[name].label + '.';
    }
    if (app.radio) {
      if (indexConflict(local))
        return 'Choose RTL-SDR serials in Receiver before adding another USB decoder.';
      if (owners.some((owner) => owner.serial === local[serial]))
        return 'This receiver is already assigned.';
      if (snapshot.mode === 'live' && !radios.some((d) => d.value === local[serial] && !d.disabled))
        return 'Connect the selected receiver and scan again.';
    }
    if (id === 'sdrplay' && !local.sdrplayLicense)
      return 'Read and accept the SDRplay licence first.';
    if (id === 'jaero' && requiredApps.includes('sdrreceiver'))
      return 'Set up SDRReceiver first or enter a remote source.';
    return '';
  });
  const quick = $derived(local[id] && requiredApps.length > 0);
  async function rescan() {
    scanning = true;
    try {
      await scan();
    } finally {
      scanning = false;
    }
  }
  function stage() {
    attempted = true;
    if (problem) return;
    if (local[id]) {
      if (app.source1090) for (const key of alternateSources) draft[key] = false;
      for (const dep of requiredApps) draft[dep] = true;
      for (const key of app.settings) draft[key] = local[key];
      if (admin && snapshot.keyReady)
        for (const key of keys) if (pending[key]) values[key] = pending[key];
    }
    draft[id] = local[id];
    feedback.show(app.label + ' updated in your draft.');
    close();
  }
  function changeMode(mode: string) {
    const defaults: Record<string, string> = {
      acars: '131.550',
      vdl2: '136.975',
      hfdl: '10.081',
      aero: '1545',
      'aero-c': '1545',
      adsb: '1090',
      uat: '978',
      'ads-l': '868.2',
    };
    local.xngMode = mode;
    local.xngChannels = defaults[mode];
  }
</script>

<Modal title={app.label} context={app.group} {close}>
  <form
    id="setup-app"
    class="modal-form"
    onsubmit={(e) => {
      e.preventDefault();
      stage();
    }}
  >
    <div class="intro">
      <p>{app.detail} {app.note ?? ''}</p>
      <a href={app.docs} target="_blank" rel="noopener noreferrer">
        Setup guide <ArrowUpRight size={14} />
      </a>
    </div>
    {#if original}
      <div class="row setting">
        <b>Enabled</b>
        <button
          type="button"
          role="switch"
          id={'edit-' + id}
          aria-checked={!!local[id]}
          aria-label={app.label}
          class="toggle"
          onclick={() => (local[id] = !local[id])}
        >
          <span></span>
        </button>
      </div>
    {/if}
    {#if local[id]}
      {#if replacement}
        <p class="notice">
          Replaces {source ? fields[source].label : 'the RTL-SDR'} as the 1090 MHz input. RTL autogain
          is suspended while this source is active.
        </p>
      {/if}
      {#if app.radio}
        <div class="device">
          <div class="row">
            <b><Usb size={15} /> Receiver</b>
            <button type="button" class="link" onclick={rescan} disabled={scanning}>
              <RefreshCw size={14} />{scanning ? 'Scanning…' : 'Rescan USB'}
            </button>
          </div>
          {#if radios.length}
            <Dropdown
              label={fields[serial].label}
              id={manualEntry ? undefined : 'edit-' + serial}
              value={manualEntry
                ? '!manual'
                : radios.some((d) => d.value === local[serial])
                  ? String(local[serial])
                  : ''}
              options={[
                { value: '', label: 'Select a receiver' },
                ...radios,
                { value: '!manual', label: 'Enter serial manually' },
              ]}
              onchange={(v) => {
                manual = v === '!manual';
                local[serial] = manual || !v ? 'unassigned' : v;
              }}
            />
          {:else}<p>No compatible device detected.</p>{/if}
          {#if manualEntry}
            <input
              id={'edit-' + serial}
              aria-label={fields[serial].label + ' serial'}
              placeholder="Enter serial"
              autocomplete="off"
              value={local[serial] === 'unassigned' ? '' : String(local[serial])}
              oninput={(e) => {
                manual = true;
                local[serial] = e.currentTarget.value || 'unassigned';
              }}
            />
          {/if}
          <small>{fields[serial].hint}</small>
        </div>
      {/if}
      {#each app.settings.filter((key) => key !== serial) as key (key)}
        {const f = $derived(fields[key])}
        {#if f.kind === 'toggle'}
          {#if key === 'sdrplayLicense'}
            <a
              href="https://github.com/sdr-enthusiasts/docker-sdrplay-beast1090/blob/main/LICENSE-SDRplay"
              target="_blank"
              rel="noreferrer"
            >
              Read SDRplay licence <ArrowUpRight size={14} />
            </a>
          {/if}
          <div class="row">
            <b>{f.label}</b><button
              type="button"
              role="switch"
              class="toggle"
              id={'edit-' + key}
              aria-label={f.label}
              aria-checked={!!local[key]}
              onclick={() => (local[key] = !local[key])}
            >
              <span></span>
            </button>
          </div>
        {:else if f.choices}
          <div>
            <b>{f.label}</b>
            <Dropdown
              id={'edit-' + key}
              label={f.label}
              value={String(local[key])}
              options={f.choices.map((value) => ({ value }))}
              onchange={(v) => (key === 'xngMode' ? changeMode(v) : (local[key] = v))}
            />
          </div>
        {:else}
          <label>
            {f.label}
            {#if f.kind === 'number'}
              <input
                id={'edit-' + key}
                type="number"
                min={f.min}
                max={f.max}
                bind:value={local[key]}
              />
            {:else}
              <input
                id={'edit-' + key}
                value={local[key] === 'unassigned' ? '' : String(local[key])}
                autocomplete="off"
                oninput={(e) => (local[key] = e.currentTarget.value)}
              />
            {/if}
            {#if f.hint}<small>{f.hint}</small>{/if}
          </label>
        {/if}
      {/each}
      {#if openData}
        <div class="intro">
          <p>
            Data from <a
              class="inline-credit"
              href="https://adsb.fi/"
              target="_blank"
              rel="noreferrer"
            >
              adsb.fi
            </a> is for personal, non-commercial use. This service sends your saved latitude and longitude
            while enabled.
          </p>
          <a href="https://github.com/adsbfi/opendata#terms" target="_blank" rel="noreferrer">
            Open Data terms <ArrowUpRight size={14} />
          </a>
        </div>
      {/if}
      {#if quick}
        <p class="notice">
          Also enables {requiredApps.map((k) => fields[k].label).join(' and ')} in this draft.
        </p>
      {/if}
      <CredentialInputs {keys} {snapshot} {values} bind:pending {go} />
    {:else if app.source1090}
      <p>Restores the 1090 MHz RTL-SDR assignment.</p>
    {/if}
    {#if problem && (attempted || locationMissing || !local[id] || id === 'jaero')}
      <p class="warn" role="alert"><CircleAlert size={16} />{problem}</p>
    {/if}
  </form>
  {#snippet footer()}
    <button class="secondary" onclick={close}>Cancel</button>
    {#if locationMissing && admin}
      <button class="primary" onclick={() => go('Location')}>Location &amp; GPS</button>
    {:else}
      <button
        disabled={!!locationMissing}
        class="primary"
        form="setup-app"
        type="submit"
        id={original ? undefined : 'edit-' + id}
      >
        <Check size={16} />{quick
          ? 'Add ' + (requiredApps.length + 1) + ' to draft'
          : original
            ? 'Update draft'
            : 'Add to draft'}
      </button>
    {/if}
  {/snippet}
</Modal>

<style>
  .intro a,
  b:has(:global(svg)),
  .warn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
  }
  .intro a {
    font-size: 13px;
    margin: 6px 16px 0 0;
    color: var(--primary);
  }
  .intro a.inline-credit {
    display: inline;
    margin: 0;
    font-size: inherit;
  }
  a:hover {
    text-decoration: underline;
  }
  .setting {
    border-top: 1px solid var(--faint);
    padding-top: 15px;
  }
  .notice {
    background: var(--rail);
    border-left: 2px solid var(--primary);
    padding: 11px 14px;
    color: var(--ink);
    font-size: 13px;
  }
  .warn {
    color: var(--amber);
  }
  .device p,
  small {
    display: block;
    color: var(--muted);
    font-weight: 400;
    font-size: 12px;
    margin-top: 6px;
  }
</style>
