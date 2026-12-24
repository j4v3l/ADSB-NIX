<script lang="ts">
  import Dropdown from './Dropdown.svelte';
  import { ChevronRight, RefreshCw, Usb, RadioTower, Cable, Link2, Unlink2 } from '@lucide/svelte';
  import {
    inputPattern,
    selectedSource,
    assignments,
    radioLabel,
    fields,
    missingReceivers,
    type Snapshot,
    type Settings,
    type Receiver,
  } from './model';

  let {
    state: snapshot,
    draft = $bindable(),
    go,
    scan,
    editable = false,
  }: {
    state: Snapshot;
    draft: Settings;
    go: (page: string) => void;
    scan: () => Promise<void>;
    editable?: boolean;
  } = $props();
  const inputs = [
    { key: 'sdr', band: '1090', type: 'ADS-B' },
    { key: 'uatSerial', band: '978', type: 'UAT' },
  ] as const;
  let manual = $state<Record<string, boolean>>({});
  let scanning = $state(false);
  const inventory = $derived(snapshot.inventory);
  const uat = $derived(snapshot.telemetry.uatStatus);
  const devices = $derived(inventory?.devices ?? []);
  const source = $derived(selectedSource(draft));
  const rtl = $derived(devices.filter((d) => !d.family || d.family === 'rtl'));
  const choices = $derived([
    ...rtl.map((d) => ({
      value: d.serial || '!' + d.port,
      label: d.model + (d.serial ? ' · ' + d.serial : ''),
      detail: 'USB ' + d.port + (d.problem ? ' · ' + d.problem : ''),
      disabled: !!d.problem,
    })),
    { value: '', label: 'Enter serial manually' },
  ]);
  const suitable = (band: string) => rtl.filter((d) => d.band === band && !d.problem);
  const matches = $derived(
    inputs.filter(
      ({ key, band }) =>
        !(source && key === 'sdr') &&
        suitable(band).length === 1 &&
        draft[key] !== suitable(band)[0].serial,
    ),
  );
  const overlap = $derived(!source && draft.dump978 && draft.sdr === draft.uatSerial);
  function match() {
    for (const { key, band } of matches) {
      draft[key] = suitable(band)[0].serial;
      manual[key] = false;
    }
  }
  function assignment(d: Receiver) {
    if (d.problem) return d.problem;
    if (overlap && draft.sdr === d.serial) return 'Conflict';
    const owners = assignments(draft).filter((item) => item.serial === d.serial);
    if (owners.length > 1) return 'Conflict';
    return owners.length ? radioLabel(owners[0].band) : 'Unassigned';
  }
  async function rescan() {
    scanning = true;
    try {
      await scan();
    } finally {
      scanning = false;
    }
  }
</script>

<section class={{ equipment: true, card: true, editable }}>
  <div class="row">
    <h2 class="section-title">
      <RadioTower size={17} />{editable ? 'USB receivers' : 'Receivers'}
    </h2>
    {#if editable}
      <button class="secondary scan" aria-busy={scanning} disabled={scanning} onclick={rescan}>
        <RefreshCw size={14} />{scanning ? 'Scanning…' : 'Rescan USB'}
      </button>
    {:else}
      <button class="link" onclick={() => go('Receiver')}>
        Configure <ChevronRight size={14} />
      </button>
    {/if}
  </div>
  {#if editable}
    <div class="scan-info" role="status">
      <span>
        {inventory?.source === 'sample'
          ? 'Simulated devices'
          : snapshot.mode === 'live'
            ? 'Station USB'
            : snapshot.mode === 'demo'
              ? 'This computer · demo'
              : 'This computer'} · {devices.length} detected
      </span>
      {#if inventory}<span>Checked {new Date(inventory.time).toLocaleTimeString()}</span>{/if}
    </div>
  {/if}
  {#each devices as device (device.port)}
    <div class="device">
      <Usb size={18} strokeWidth={1.6} />
      <div class="grow">
        <b><span class={{ manufacturer: !editable }}>{device.manufacturer}</span>{device.model}</b>
        <small>
          {device.serial || 'No serial'} · USB {device.port}{editable ? ' · ' + device.usbId : ''}
        </small>
      </div>
      <span
        class={{
          assignment: true,
          unassigned: assignment(device) === 'Unassigned',
          problem: !!device.problem || assignment(device) === 'Conflict',
        }}
      >
        {assignment(device)}
      </span>
    </div>
  {:else}
    <p class="no-devices">
      {inventory?.source === 'unavailable'
        ? 'USB discovery is unavailable on this host.'
        : 'No supported receivers detected.'}
      {editable
        ? 'Connect a radio and rescan, or enter its serial below.'
        : 'Check the cables or configure a serial manually.'}
    </p>
  {/each}
  {#if snapshot.mode === 'live'}
    {#if snapshot.settings.dump978}
      <div class="row uat-link">
        <span>978 MHz · readsb link</span>
        <span class={{ connected: uat === 'connected', bad: uat === 'disconnected' }}>
          {#if uat === 'connected'}<Link2 size={15} /> Connected
          {:else if uat === 'disconnected'}<Unlink2 size={15} /> Disconnected
          {:else}Unknown{/if}
        </span>
      </div>
    {/if}
    {#each missingReceivers(draft, inventory) as radio}
      <p class="bad">{radioLabel(radio.band)} receiver {radio.serial} was not detected on USB.</p>
    {/each}
  {/if}
  {#if editable}
    {#if devices.some((d) => d.dvb)}
      <p class="hint">
        Linux’s DVB driver is attached on USB {devices
          .filter((d) => d.dvb)
          .map((d) => d.port)
          .join(', ')}. It can block decoding. The station’s NixOS configuration blacklists it on
        boot.
      </p>
    {/if}
    {#if devices.some((d) => d.problem)}
      <p class="hint">
        Automatic selection needs a unique serial on each radio. Connect one at a time to identify
        them. Scanning never reprograms a receiver.
      </p>
    {/if}
    <div class="row routing">
      <h2 class="section-title"><Cable size={17} />Frequency assignments</h2>
      {#if matches.length}<button class="link" onclick={match}>Match by device name</button>{/if}
    </div>
    {#if source}
      <div class="row">
        <b>1090 MHz · {fields[source].label}</b>
        <button class="link" onclick={() => (draft[source] = false)}>Use RTL-SDR</button>
      </div>
    {/if}
    {#each inputs.filter((input) => !source || input.key !== 'sdr') as { key, band, type }}
      {const selected = $derived(rtl.find((d) => d.serial === draft[key] && !d.problem))}
      {const custom = $derived(manual[key] || !selected)}
      <div class="route">
        <div class="band">
          <b>{band} MHz</b>
          {type}
          {#if key === 'uatSerial'}
            <button
              role="switch"
              aria-checked={!!draft.dump978}
              aria-label="Second receiver"
              class="toggle"
              id="edit-dump978"
              onclick={() => (draft.dump978 = !draft.dump978)}
            >
              <span></span>
            </button>
          {/if}
        </div>
        <div class="choice">
          {#if rtl.length}
            <Dropdown
              id={custom ? undefined : 'edit-' + key}
              value={custom ? '' : String(draft[key])}
              label={band + ' MHz receiver'}
              options={choices}
              onchange={(value) => {
                manual[key] = !value;
                if (value) draft[key] = value;
              }}
            />
          {/if}
          {#if custom}
            <input
              id={'edit-' + key}
              aria-label={band + ' MHz serial'}
              bind:value={draft[key]}
              pattern={inputPattern(fields[key].pattern)}
              autocomplete="off"
            />
          {/if}
          {#if key === 'uatSerial' && !draft.dump978}
            <small>UAT is off. Turn it on to use this receiver.</small>
          {:else if !selected}
            <small>Manual serial · no matching USB receiver detected</small>
          {:else if selected.band && selected.band !== band}
            <small class="problem">
              The device name suggests {selected.band} MHz. Check the assignment.
            </small>
          {/if}
        </div>
      </div>
    {/each}
    {#if overlap}<p class="hint" role="alert">
        Select a different radio for each frequency before saving.
      </p>{/if}
  {:else if devices.length && devices.some((d) => d.dvb)}
    <button class="link warning" onclick={() => go('Receiver')}>
      DVB driver attached · Check receiver settings <ChevronRight size={13} />
    </button>
  {/if}
</section>

<style>
  .equipment {
    container-type: inline-size;
    min-width: 0;
  }
  .equipment:not(.editable) .device {
    padding-block: 11px;
    border: none;
  }
  .equipment:not(.editable) .row + .device {
    margin-top: 6px;
  }
  .equipment:not(.editable) .device:last-of-type {
    padding-bottom: 0;
  }
  .equipment:not(.editable) .device b {
    font-size: 13px;
  }
  .equipment:not(.editable) .device small {
    font-size: 11px;
  }
  .equipment:not(.editable) .device :global(svg) {
    display: none;
  }
  .equipment:not(.editable) .assignment {
    font-size: 11px;
  }
  .scan-info,
  .device,
  .route,
  .band {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .scan-info {
    font: 12px Inter;
    color: var(--muted);
    margin: 10px 0 0;
    row-gap: 5px;
    padding-bottom: 12px;
    border-bottom: 1px solid var(--border);
    flex-wrap: wrap;
    justify-content: space-between;
  }
  .device {
    padding: 13px 0;
  }
  .device + .device {
    border-top: 1px solid var(--faint);
  }
  .uat-link {
    border-top: 1px solid var(--faint);
    padding-top: 10px;
    color: var(--muted);
    font-size: 12px;
    flex-wrap: wrap;
    gap: 5px;
  }
  .uat-link span {
    display: flex;
    align-items: center;
    gap: 5px;
  }
  .uat-link .connected {
    color: var(--healthy);
  }
  .device + .routing {
    margin-top: 14px;
  }
  .device :global(svg) {
    color: var(--muted);
  }
  .device b span:not(:empty) {
    margin-right: 0.27em;
  }
  .device b {
    font-size: 14px;
    overflow-wrap: anywhere;
  }
  .device small,
  .assignment,
  .warning {
    font: 12px/1.45 Plex;
    overflow-wrap: anywhere;
  }
  .assignment {
    display: flex;
    align-items: center;
    gap: 7px;
    text-align: right;
    max-width: 35%;
  }
  .assignment::before {
    content: '';
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--healthy);
    flex-shrink: 0;
  }
  .assignment.unassigned::before {
    background: var(--muted);
  }
  .assignment.problem::before {
    background: var(--amber);
  }
  .hint,
  .warning,
  .problem {
    color: var(--amber);
  }
  .hint,
  .warning {
    margin-top: 12px;
  }
  button.warning {
    color: var(--amber);
  }
  .hint {
    border-left: 2px solid var(--accent);
    padding-left: 12px;
  }
  .routing {
    margin: 24px 0 4px;
    flex-wrap: wrap;
  }
  .route {
    padding: 12px 0;
    justify-content: space-between;
  }
  .route:last-of-type {
    padding-bottom: 0;
  }
  .route + .route {
    border-top: 1px solid var(--border);
  }
  .band {
    font: 13px Plex;
    color: var(--muted);
  }
  .band b {
    color: var(--ink);
    font-weight: 500;
  }
  .choice {
    display: grid;
    gap: 6px;
    width: min(54%, var(--control));
    min-width: 0;
  }
  .choice input,
  .choice :global(.dropdown) {
    width: 100%;
    min-width: 0;
  }
  .no-devices {
    margin: 17px 0;
  }
  @container (max-width: 295px) {
    .manufacturer {
      display: none;
    }
  }
  @container (max-width: 418px) {
    .route {
      align-items: stretch;
      flex-direction: column;
    }
    .choice {
      width: 100%;
    }
    .band .toggle {
      margin-left: auto;
    }
    .scan-info {
      font-size: 11px;
    }
    .device {
      gap: 8px;
    }
    .device small,
    .assignment {
      font-size: 11px;
    }
    .device :global(svg) {
      display: none;
    }
    .device b {
      font-size: 13px;
    }
  }
</style>
