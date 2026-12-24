<script lang="ts">
  import { Check, RefreshCw } from '@lucide/svelte';
  import { untrack } from 'svelte';
  import Modal from './Modal.svelte';
  import { clockTime, defaults } from './preferences';
  import { currentFix, latitudeKey, longitudeKey, altitudeKey, type GPSFrame } from './gps';
  import type { Snapshot } from './model';
  import { getFeedback } from './feedback.svelte';

  let {
    snapshot,
    live,
    captured,
    values = $bindable(),
    stationTime,
    close,
  }: {
    snapshot: Snapshot;
    live?: GPSFrame;
    captured: GPSFrame;
    values: Record<string, string>;
    stationTime: () => number;
    close: () => void;
  } = $props();

  const feedback = getFeedback();
  let sample = $state.raw<GPSFrame>(untrack(() => captured));
  const point = $derived(sample.position!);
  const hasAltitude = $derived(sample.status === '3d' && point.altitude != null);
  let include = $state(untrack(() => hasAltitude && !values[altitudeKey]));
  let offset = $state<number | undefined>(0);
  const altitude = $derived(
    hasAltitude && include && offset != null ? point.altitude! + offset : null,
  );
  const invalidAltitude = $derived(
    include &&
      (altitude == null || !Number.isFinite(altitude) || altitude < -500 || altitude > 9000),
  );
  const replacing = $derived(
    values[latitudeKey] || values[longitudeKey] || (include && values[altitudeKey]),
  );
  const clock = $derived((snapshot.preferences ?? defaults).clock);

  // Freeze the numbers under review. A disconnected or stale receiver cannot
  // silently confirm a previously good sample. Refreshing is explicit.
  function usable(now: number) {
    return (
      snapshot.user?.role === 'Admin' &&
      snapshot.keyReady &&
      currentFix(live, now) &&
      live?.device?.path === sample.device?.path &&
      live?.device?.port === sample.device?.port &&
      now - sample.fixTime! <= 60000 &&
      (!include || (live?.status === '3d' && live.position?.altitude != null))
    );
  }
  const expired = $derived(!usable(live?.time ?? stationTime()));

  function refresh() {
    if (!live || !currentFix(live, stationTime())) return;
    sample = live;
    if (!hasAltitude) include = false;
  }
  function add() {
    if (!usable(stationTime()) || invalidAltitude) return;
    values[latitudeKey] = point.lat.toFixed(6);
    values[longitudeKey] = point.lon.toFixed(6);
    if (include && altitude != null) values[altitudeKey] = altitude.toFixed(1);
    feedback.show('GPS position added to your draft. Review changes to apply it.');
    close();
  }
</script>

<Modal
  title="Review GPS fix"
  context={snapshot.mode === 'demo' ? 'Sample position' : 'Station position'}
  {close}
>
  <div class="row">
    <p>Captured at {clockTime(sample.fixTime!, clock)} {clock === 'utc' ? 'UTC' : 'local time'}</p>
    <button class="link" onclick={refresh} disabled={!currentFix(live, stationTime())}>
      <RefreshCw size={13} />Refresh fix
    </button>
  </div>
  <dl>
    <div>
      <dt>Latitude</dt>
      <dd>{point.lat.toFixed(6)}°</dd>
    </div>
    <div>
      <dt>Longitude</dt>
      <dd>{point.lon.toFixed(6)}°</dd>
    </div>
    {#if sample.horizontal != null}
      <div>
        <dt>Horizontal error</dt>
        <dd>{sample.horizontal.toFixed(1)} m</dd>
      </div>
    {/if}
    {#if hasAltitude}
      <div>
        <dt>GPS altitude above sea level</dt>
        <dd>{point.altitude!.toFixed(1)} m</dd>
      </div>
    {/if}
  </dl>
  {#if hasAltitude}
    <div class="row">
      <label for="use-altitude">Update antenna altitude</label>
      <button
        class="toggle"
        id="use-altitude"
        aria-label="Update antenna altitude"
        role="switch"
        aria-checked={include}
        onclick={() => (include = !include)}
      >
        <span></span>
      </button>
    </div>
    {#if include}
      <div class="row">
        <div>
          <label for="gps-offset">Height offset (m)</label>
          <p>Use a positive value if the ADS-B antenna is higher than the GPS.</p>
        </div>
        <input
          id="gps-offset"
          type="number"
          step="0.1"
          bind:value={offset}
          aria-invalid={invalidAltitude}
        />
      </div>
      {#if invalidAltitude}
        <p class="bad">Enter an offset that puts the antenna between −500 and 9,000 m.</p>
      {:else}
        <div class="row total"><b>Antenna altitude</b><code>{altitude!.toFixed(1)} m</code></div>
      {/if}
    {/if}
  {/if}
  {#if !include}
    <p>
      {hasAltitude ? '' : 'No 3D altitude above sea level is available. '}{values[altitudeKey] ||
      snapshot.keys.includes(altitudeKey)
        ? 'Your antenna altitude will stay unchanged.'
        : 'Enter antenna altitude in Location settings before applying.'}
    </p>
  {/if}
  {#if expired}
    <p class="bad" role="status">
      This fix is no longer current. Wait for a valid position and refresh the fix.
    </p>
  {:else if replacing}
    <p class="bad">This will replace pending location edits in your draft.</p>
  {:else if (sample.horizontal ?? 0) > 50}
    <p class="bad">Horizontal error is high. Consider waiting for better reception.</p>
  {/if}
  <p>
    After you apply the draft, the station and configured feeders use this encrypted fallback.
    Automatic GPS positioning is a separate setting.
  </p>
  {#snippet footer()}
    <button class="secondary" onclick={close}>Cancel</button>
    <button class="primary" disabled={expired || invalidAltitude} onclick={add}>
      <Check size={15} />Add to draft
    </button>
  {/snippet}
</Modal>

<style>
  dl {
    padding: 10px 0;
    border-block: 1px solid var(--faint);
  }
  dl div {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: 12px;
    padding: 4px 0;
  }
  dd,
  code {
    font: 14px Plex;
    white-space: nowrap;
  }
  dt {
    color: var(--muted);
    font-size: 13px;
  }
  input {
    width: 90px;
    flex-shrink: 0;
  }
  .row p {
    margin-top: 3px;
    font-size: 12px;
  }
  .row .link {
    flex-shrink: 0;
  }
  .total {
    background: var(--tint);
    color: var(--primary);
    padding: 10px 12px;
    border-radius: var(--radius);
  }
</style>
