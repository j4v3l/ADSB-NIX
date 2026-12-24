<script lang="ts">
  import { onMount, type Snippet } from 'svelte';
  import {
    ArrowUpRight,
    ChevronRight,
    Eye,
    EyeOff,
    LocateFixed,
    MapPin,
    RadioReceiver,
    Usb,
  } from '@lucide/svelte';
  import { applications } from './applications';
  import ServiceIcon from './ServiceIcon.svelte';
  import { watchReceiver } from './watchReceiver';
  import {
    currentFix,
    sampleGPS,
    statusText,
    latitudeKey,
    longitudeKey,
    altitudeKey,
    type GPSFrame,
  } from './gps';
  import { clockTime, defaults, displayUnits } from './preferences';
  import type { Snapshot } from './model';
  import GPSReview from './GPSReview.svelte';
  import SatelliteSky from './SatelliteSky.svelte';

  let {
    snapshot,
    values = $bindable(),
    go,
    stationChanged,
    stationTime,
    children,
  }: {
    snapshot: Snapshot;
    values: Record<string, string>;
    go: (page: string) => void;
    stationChanged: () => void;
    stationTime: () => number;
    children: Snippet;
  } = $props();

  const admin = $derived(snapshot.user?.role === 'Admin');
  const demo = $derived(snapshot.mode === 'demo');
  const history = $derived(
    snapshot.mode === 'live' && snapshot.settings.gps && admin
      ? applications(snapshot).find((item) => item.service === 'grafana')
      : undefined,
  );
  const preference = $derived(snapshot.preferences ?? defaults);
  const units = $derived(displayUnits(preference.units));
  let frame = $state.raw<GPSFrame>();
  let captured = $state.raw<GPSFrame>();
  let show = $state(false);
  let connecting = $state(true);

  onMount(() => {
    if (demo) {
      frame = sampleGPS(stationTime());
      const timer = setInterval(() => (frame = sampleGPS(stationTime())), 1000);
      return () => clearInterval(timer);
    }
    return watchReceiver<GPSFrame>(
      'gps',
      (next) => {
        connecting = false;
        frame = next;
        if (!next?.position) show = false;
        if (!next) captured = undefined;
      },
      stationChanged,
      stationTime,
    );
  });
  const device = $derived(frame?.device);
  const sky = $derived(frame?.sky);
  const status = $derived(frame?.status);
  const fixed = $derived(status === '3d' || status === '2d');
  const message = $derived(
    status
      ? statusText[status]
      : connecting
        ? ['Connecting…', '']
        : ['Reconnecting', 'Waiting for the station GPS stream.'],
  );
  const position = $derived(admin ? frame?.position : null);
  const canUse = $derived(admin && snapshot.keyReady && currentFix(frame, stationTime()));
  const location = [latitudeKey, longitudeKey, altitudeKey];
  const saved = $derived(location.filter((k) => snapshot.keys.includes(k)).length);
  const draft = $derived(location.filter((k) => values[k]).length);
  const descriptor = $derived(
    [
      device?.path,
      device?.driver,
      device?.baud ? device.baud.toLocaleString('en-US') + ' baud' : '',
    ]
      .filter(Boolean)
      .join(' · '),
  );
  const error = (v?: number | null) => (v == null ? '—' : v.toFixed(1) + ' m');

  function review() {
    if (canUse && currentFix(frame, stationTime())) captured = frame;
  }
</script>

<div class="gps">
  <div class="stack">
    <section class="card stack receiver">
      <div class="row heading-line">
        <h2 class="section-title">
          <RadioReceiver size={17} />{demo ? 'Sample GPS' : 'GPS receiver'}
        </h2>
        <small
          class={{
            health: true,
            active: fixed,
            bad: ['clock', 'invalid', 'stale', 'offline'].includes(status ?? ''),
          }}
          role="status"
        >
          {message[0]}
        </small>
      </div>
      <div class="device">
        <div>
          <b>{device?.name ?? (frame?.connected ? 'GPSD' : 'USB GPS')}</b>
          {#if descriptor}<p>{descriptor}</p>{/if}
        </div>
        {#if device?.usbId}
          <div class="port">
            <span><Usb size={14} />USB {device.port}</span>
            <code>{device.usbId}</code>
          </div>
        {/if}
      </div>
      {#if message[1]}<p>{message[1]}</p>{/if}
      <dl class="summary">
        <div>
          <dt>Satellites used <span class="sr-only">out of satellites in view</span></dt>
          <dd>{sky?.used ?? '—'} <span>/ {sky?.visible ?? '—'}</span></dd>
        </div>
        <div>
          <dt>Horizontal error</dt>
          <dd>{error(frame?.horizontal)}</dd>
        </div>
        <div>
          <dt>Vertical error</dt>
          <dd>{error(frame?.vertical)}</dd>
        </div>
      </dl>
      <dl class="details">
        <div>
          <dt>GPSD</dt>
          <dd>{!frame ? '—' : frame.connected ? 'Connected' : 'Offline'}</dd>
        </div>
        <div>
          <dt>Last report</dt>
          <dd>
            {frame?.age == null
              ? '—'
              : frame.age < 1
                ? 'Just now'
                : Math.floor(frame.age) + ' s ago'}
          </dd>
        </div>
        <div>
          <dt>Ground speed</dt>
          <dd>{frame?.speed == null ? '—' : units.speed((frame.speed * 3600) / 1852)}</dd>
        </div>
        <div>
          <dt>True course</dt>
          <dd>{frame?.track == null ? '—' : Math.round(frame.track) + '°'}</dd>
        </div>
      </dl>
    </section>

    {#if admin}
      <section class="card stack position">
        <div class="row">
          <h2 class="section-title"><MapPin size={17} />Live position</h2>
          {#if position}
            <button class="link" aria-pressed={show} onclick={() => (show = !show)}>
              {#if show}<EyeOff size={15} />Hide{:else}<Eye size={15} />Show{/if} coordinates
            </button>
          {/if}
        </div>
        <dl class="position-values">
          <div>
            <dt>Latitude</dt>
            <dd>{!position ? '—' : show ? position.lat.toFixed(6) + '°' : '••••••'}</dd>
          </div>
          <div>
            <dt>Longitude</dt>
            <dd>{!position ? '—' : show ? position.lon.toFixed(6) + '°' : '••••••'}</dd>
          </div>
          <div>
            <dt>Altitude (MSL)</dt>
            <dd>
              {position?.altitude == null
                ? '—'
                : show
                  ? units.altitude(position.altitude / 0.3048)
                  : '••••••'}
            </dd>
          </div>
        </dl>
        {#if frame?.fixTime}
          <small>
            Fix at {clockTime(frame.fixTime, preference.clock)}
            {preference.clock === 'utc' ? 'UTC' : 'local time'} · {frame.age?.toFixed(1)} s old
          </small>
        {/if}
        <div class="row controls">
          <button class="primary" onclick={review} disabled={!canUse} aria-haspopup="dialog">
            <LocateFixed size={16} />Use GPS fix
          </button>
          <button class="link" onclick={() => go('Location')}>
            Location settings<ChevronRight size={15} />
          </button>
        </div>
        {#if !snapshot.keyReady}
          <p>
            Secret editing is locked. <button class="link" onclick={() => go('Setup')}>
              Open setup
            </button>
          </p>
        {:else if draft}
          <p>
            {draft} of 3 location values in draft.
            <button class="link" onclick={() => go('Changes')}>View draft</button>
          </p>
        {:else}
          <p>
            {saved === 3 ? 'Encrypted fallback saved.' : saved + ' of 3 fallback values saved.'}
            {fixed ? 'Review a fix before applying it.' : 'Waiting for a fresh GPS fix.'}
          </p>
        {/if}
      </section>
    {:else}
      <p>Only administrators can see or update the station coordinates.</p>
    {/if}

    {@render children()}
    {#if history}
      <a
        class="link self-start"
        href={history.href + 'd/gps-vk172/vk-172-gps'}
        target="_blank"
        rel="noopener noreferrer"
      >
        <ServiceIcon name="grafana" size={16} />GPS history in Grafana<ArrowUpRight size={14} />
      </a>
    {/if}
  </div>
  <SatelliteSky {sky} />
</div>
{#if captured && admin}
  <GPSReview
    {snapshot}
    {captured}
    live={frame}
    bind:values
    {stationTime}
    close={() => (captured = undefined)}
  />
{/if}

<style>
  .gps {
    display: grid;
    grid-template-columns: minmax(0, 1.23fr) minmax(0, 1fr);
    gap: var(--gap);
  }
  section {
    container-type: inline-size;
  }
  .row {
    flex-wrap: wrap;
  }
  .device {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    border-top: 1px solid var(--faint);
    padding-top: 15px;
  }
  .device p {
    margin-top: 4px;
    font: 12px/1.6 Plex;
    text-wrap: balance;
  }
  .port {
    flex-shrink: 0;
    color: var(--muted);
    text-align: right;
  }
  .port span {
    display: flex;
    align-items: center;
    gap: 4px;
    justify-content: flex-end;
    font-size: 12px;
  }
  dl {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
    font-variant-numeric: tabular-nums;
  }
  dt {
    font-size: 12px;
    color: var(--muted);
  }
  dd {
    margin-top: 4px;
    font: 14px/1.4 Plex;
  }
  .summary {
    border-block: 1px solid var(--faint);
    padding-block: 14px;
  }
  .summary dd {
    font: 550 clamp(17px, 4cqi, 23px)/1.3 Inter;
    letter-spacing: -0.035em;
  }
  .summary span {
    font-size: 15px;
    color: var(--muted);
  }
  .details {
    grid-template-columns: repeat(2, minmax(0, 1fr));
    column-gap: clamp(15px, 6cqi, 42px);
    row-gap: 9px;
  }
  .details div {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 4px;
  }
  .details dd {
    margin: 0;
    text-align: right;
    font-size: 12px;
  }
  .position .controls {
    padding-top: 14px;
    border-top: 1px solid var(--faint);
  }
  .position p {
    font-size: 12px;
  }
  @container (max-width:420px) {
    .details {
      column-gap: 12px;
    }
    .details div {
      flex-direction: column;
    }
    .position-values {
      display: flex;
      flex-direction: column;
      gap: 8px;
    }
    .position-values div {
      display: flex;
      align-items: baseline;
      justify-content: space-between;
    }
    .position-values dd {
      margin: 0;
    }
  }
  @container (max-width:350px) {
    .summary {
      grid-template-columns: 1fr;
      gap: 8px;
    }
    .summary div {
      display: flex;
      justify-content: space-between;
      align-items: baseline;
    }
    .summary dd {
      font-size: 15px;
      margin-top: 0;
    }
    .controls {
      gap: 12px;
    }
    .device {
      flex-direction: column;
      align-items: flex-start;
    }
    .port {
      display: flex;
      align-items: center;
      gap: 8px;
    }
  }
  @media (max-width: 960px) {
    .gps {
      grid-template-columns: minmax(0, 1fr);
    }
  }
</style>
