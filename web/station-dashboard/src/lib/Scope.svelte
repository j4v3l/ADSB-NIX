<script lang="ts">
  import { tick, untrack } from 'svelte';
  import { prefersReducedMotion } from 'svelte/motion';
  import Modal from './Modal.svelte';
  import Flights from './Flights.svelte';
  import AircraftIcon from './AircraftIcon.svelte';
  import { aircraftDescription, aircraftSymbol } from './aircraft';
  import RadarSource from './RadarSource.svelte';
  import { formatRate, openDataStatus, type OpenDataView } from './opendata';
  import { List, ChevronDown, Maximize2, Minimize2 } from '@lucide/svelte';
  import type { Contact, RadarFrame, Telemetry, Snapshot, OpenDataVersion } from './model';
  import { displayUnits, clockTime, type Preferences } from './preferences';
  let {
    units: unitMode,
    clock,
    range,
    contacts: localContacts,
    snapshot,
    go,
    sourceOpen = $bindable(false),
    version,
    remote,
    selectSource,
    status: localStatus,
    updated: localUpdated,
    stream: localStream,
    readings,
  }: {
    units: Preferences['units'];
    range: Preferences['range'];
    clock: Preferences['clock'];
    readings: Telemetry['metrics'];
    contacts: Contact[];
    snapshot: Snapshot;
    go: (page: string) => void;
    sourceOpen?: boolean;
    version?: OpenDataVersion;
    remote?: OpenDataView;
    selectSource: (version?: OpenDataVersion) => void;
    status?: string;
    updated: number;
    stream?: RadarFrame['status'];
  } = $props();
  const demo = $derived(snapshot.mode === 'demo');
  const admin = $derived(snapshot.user?.role === 'Admin');
  const fresh = $derived(remote?.frame?.status === 'live' ? remote.frame : undefined);
  const estimate = $derived(version ? remote?.estimate : undefined);
  const contacts = $derived(version ? (fresh?.contacts ?? []) : localContacts);
  const updated = $derived(version ? (fresh?.time ?? 0) : localUpdated);
  const stream = $derived(version ? (fresh ? 'live' : undefined) : localStream);
  const status = $derived(version ? openDataStatus(remote?.frame) : localStatus);

  function switchSource(next?: OpenDataVersion) {
    selection = '';
    trail = [];
    selectSource(next);
    sourceOpen = false;
  }

  let list = $state(false);
  let expanded = $state(false);
  let directory = $state<Flights>();
  function collapse() {
    expanded = false;
  }
  const units = $derived(displayUnits(unitMode));
  const presets = $derived(Object.values(units.ranges));
  function choose(flight: Contact) {
    const distance = units.distance(flight.nm);
    if (distance > radius)
      setRange(
        presets.find((r) => distance <= r) ??
          Math.ceil(distance / units.ranges.near) * units.ranges.near,
      );
    selection = flight.id;
    list = false;
  }
  // State refreshes bring back the saved default. Keep the current zoom
  // while this scope is open, as long as it's in the same distance units.
  let zoom = $state<{ value: number; mode: Preferences['units'] }>();
  const radius = $derived(zoom?.mode === unitMode ? zoom.value : units.ranges[range]);
  function setRange(value: number) {
    zoom = { value, mode: unitMode };
  }
  let selection = $state('');
  const angle = Math.PI / 180;
  const ranges = $derived(radius > units.ranges.far ? [...presets, radius] : presets);
  const visible = $derived(contacts.filter((c) => units.distance(c.nm) <= radius));
  const chosen = $derived(visible.find((c) => c.id === selection) ?? visible[0]);
  const chosenRate = $derived(chosen ? estimate?.byId.get(chosen.id) : undefined);
  let sweeping = $state(false);
  let previous:
    | {
        time: number;
        version?: OpenDataVersion;
        expanded: boolean;
        ids: Set<string>;
      }
    | undefined;
  $effect.pre(() => {
    // A sleeping tab or a disconnected feed has no reading. Keep the last
    // aircraft IDs so reconnecting to the same traffic doesn't replay a scan.
    if (stream === 'stale' || stream === 'unavailable' || (version && !fresh)) {
      sweeping = false;
      return;
    }
    // Remember which aircraft are in range even when zooming. Only a newer
    // reading can trigger a sweep, so opening either view starts still.
    const last = previous;
    previous = { time: updated, version, expanded, ids: new Set(visible.map((c) => c.id)) };
    if (
      !last ||
      last.version !== version ||
      last.expanded !== expanded ||
      !visible.length ||
      prefersReducedMotion.current ||
      snapshot.preferences?.reduceMotion
    ) {
      sweeping = false;
    } else if (updated > last.time && visible.some((c) => !last.ids.has(c.id))) {
      // Arrivals during the same revolution share a sweep.
      sweeping = true;
    }
  });

  const east = (c: Contact) => (units.distance(c.nm) / radius) * Math.sin(c.bearing * angle);
  const south = (c: Contact) => (-units.distance(c.nm) / radius) * Math.cos(c.bearing * angle);
  const markers = $derived(visible.map((c) => ({ c, x: east(c), y: south(c) })));
  // Keep labels clear of aircraft without moving a reported position. Work in
  // fractions of the scope radius so the same rule applies in both views.
  function labelSide(ring: number) {
    const nearby = markers.filter(({ x, y }) => Math.abs(y + ring / 4) < 0.1 && Math.abs(x) < 0.25);
    if (nearby.every(({ x }) => x < -0.06)) return 1;
    if (nearby.every(({ x }) => x > 0.06)) return -1;
    return 0;
  }

  // Retain just the selected track in memory. Never extrapolate a position
  // through a decoder outage or across an aircraft change.
  let trail = $state.raw<{ contact: Contact; time: number }[]>([]);
  $effect(() => {
    const contact = chosen;
    const time = updated;
    const old = untrack(() => trail);
    if (!contact || stream !== 'live') {
      trail = [];
      return;
    }
    const last = old.at(-1);
    if (last?.contact.id === contact.id && last.time === time) return;
    const history =
      last?.contact.id === contact.id &&
      time > last.time &&
      time - last.time < (version ? 12000 : 5000)
        ? old.filter((p) => time - p.time <= 90000 && units.distance(p.contact.nm) <= radius)
        : [];
    trail = [...history.slice(-119), { contact, time }];
  });
  const three = (x: number) => String(x).padStart(3, '0');
  async function step(button: HTMLButtonElement, delta: number) {
    const i = visible.indexOf(chosen);
    if (!visible.length) return;
    selection = visible[(i + visible.length + delta) % visible.length].id;
    await tick();
    button.parentElement
      ?.querySelector<HTMLButtonElement>('.aircraft.active')
      ?.focus({ preventScroll: true });
  }
</script>

{#snippet scope(large: boolean)}
  <section
    class={{ scope: true, large, dense: visible.length > 100, direct: stream === 'live' }}
    aria-label="Aircraft scope"
  >
    <div class="scope-part">
      <div class="display">
        <div class="screen">
          {#if sweeping && large === expanded}
            <div class="sweep" aria-hidden="true" onanimationend={() => (sweeping = false)}></div>
          {/if}
          <svg class="gridlines" viewBox="-200 -200 400 400" aria-hidden="true">
            <circle r="172" fill="var(--disc)" />
            <g fill="none" stroke="currentColor">
              {#each [43, 86, 129, 172] as r}
                <circle {r} opacity={r === 172 ? 0.85 : 0.58} />
              {/each}
              {#each [0, 30, 60, 90, 120, 150] as a}
                <path
                  d="M0 -172V172"
                  transform={'rotate(' + a + ')'}
                  stroke-dasharray={a % 90 ? '2 5' : 'none'}
                  opacity=".6"
                />
              {/each}
              {#each Array(120) as _, i}
                <path
                  d={'M0 -172v' + (i % 10 === 0 ? 10 : i % 5 === 0 ? 6 : 2.5)}
                  transform={'rotate(' + i * 3 + ')'}
                  stroke={i % 5 === 0 ? 'var(--scale)' : 'currentColor'}
                />
              {/each}
            </g>
            {#each [1, 2, 3] as n}
              {const side = $derived(labelSide(n))}
              {#if side}
                <text
                  class="distance"
                  x={side * 5}
                  text-anchor={side > 0 ? 'start' : 'end'}
                  y={-43 * n + 3}
                >
                  {(radius * n) / 4}
                </text>
              {/if}
            {/each}
            {#each ['N', '030', '060', 'E', '120', '150', 'S', '210', '240', 'W', '300', '330'] as label, i}
              <text
                x={187 * Math.sin(i * 30 * angle)}
                y={-187 * Math.cos(i * 30 * angle) + 3}
                fill={i % 3 ? 'var(--scale)' : 'var(--text)'}
                text-anchor="middle"
              >
                {label}
              </text>
            {/each}
            <circle r="6" stroke="var(--text)" fill="var(--surface)" /><circle
              r="2.4"
              fill="var(--text)"
            />
            {#if trail.length > 1}
              <polyline
                points={trail
                  .map(({ contact }) => [east(contact) * 172, south(contact) * 172].join(','))
                  .join(' ')}
                fill="none"
                stroke="var(--highlight)"
                stroke-width="1.6"
                stroke-linecap="round"
                opacity=".72"
              />
            {/if}
          </svg>
          {#each large || !expanded ? markers : [] as { c, x, y } (c.id)}
            {const active = $derived(c.id === chosen?.id)}
            {const symbol = $derived(aircraftSymbol(c))}
            {const description = $derived(
              aircraftDescription(symbol.description, estimate?.byId.get(c.id)),
            )}
            <button
              class={{ aircraft: true, active }}
              style:left={50 + x * 43 + '%'}
              style:top={50 + y * 43 + '%'}
              aria-label={'Inspect ' + c.call}
              title={description}
              aria-pressed={active}
              tabindex={active ? 0 : -1}
              onkeydown={(e) => {
                if (['ArrowRight', 'ArrowLeft'].includes(e.key)) {
                  e.preventDefault();
                  step(e.currentTarget, e.key === 'ArrowRight' ? 1 : -1);
                }
              }}
              onclick={() => (selection = c.id)}
            >
              <AircraftIcon {symbol} />
              <span class={{ left: x > 0.53, below: y < -0.6 }}>
                {c.call}
              </span>
            </button>
          {/each}
        </div>
        <div
          class="legend"
          data-source={version ? 'adsbfi' : demo ? 'demo' : (stream ?? 'snapshot')}
        >
          {#if admin}
            <button
              class="source"
              aria-haspopup="dialog"
              title="Choose radar source"
              aria-label={'Radar source · ' + (version ? 'ADSB.fi' : 'Receiver')}
              onclick={() => (sourceOpen = true)}
            >
              {version ? 'ADSB.fi / ' + version : (demo ? 'SIM' : 'readsb') + ' / 1090'}
              <ChevronDown size={13} />
            </button>
          {:else}
            <span>{demo ? 'SIM' : 'readsb'} / 1090</span>
          {/if}
          {#if stream === 'live'}
            <time
              title={version
                ? 'Time of the ADSB.fi snapshot'
                : 'Time of the latest readsb snapshot'}
              datetime={new Date(updated).toISOString()}
            >
              {#key updated}<i></i>{/key}
              {clockTime(updated, clock)}{clock === 'utc' ? 'Z' : ' local'}
            </time>
          {:else if version}
            <small>{remote?.frame ? 'Offline' : 'Connecting'}</small>
          {:else if !demo}
            <small>{stream ? 'Offline' : 'Connecting'}</small>
          {/if}
        </div>
        <div class="tools">
          {#if large}
            <button
              class="directory"
              data-initial
              aria-label="Exit expanded radar"
              title="Exit expanded radar (Esc)"
              onclick={collapse}
            >
              <Minimize2 size={15} /> Exit
            </button>
          {:else}
            <button
              class="directory"
              onclick={() => (list = true)}
              aria-haspopup="dialog"
              aria-label="Flights · Aircraft list"
            >
              <List size={14} /> Flights
            </button>
            <button
              class="directory"
              aria-haspopup="dialog"
              aria-label="Expand radar"
              title="Expand radar"
              onclick={() => (expanded = true)}
            >
              <Maximize2 size={14} />
            </button>
          {/if}
        </div>
        <div class="scope-footer">
          <div class="amount">
            {#if version}<a href="https://adsb.fi/" target="_blank" rel="noreferrer">
                Via adsb.fi
              </a>{/if}
            {visible.length} IN RANGE
          </div>
          <div class="range seg" role="group" aria-label="Scope range">
            {#each ranges as r}
              <button
                class={{ chosen: r === radius }}
                aria-label={r + ' ' + units.distanceLabel}
                aria-pressed={r === radius}
                onclick={() => setRange(r)}
              >
                {r}
              </button>
            {/each}
            <span aria-hidden="true">{units.distanceUnit}</span>
          </div>
        </div>
        {#if !chosen}<div class="empty-scope">
            {contacts.length ? 'No aircraft in range' : (status ?? 'Waiting for positions')}
          </div>{/if}
      </div>
    </div>
    <div class="scope-part">
      <div class={{ readout: true, network: !!version && !!chosen }}>
        {#if chosen}
          <div>
            <span>
              Flight{#if chosen.typeCode}
                · {chosen.typeCode}{/if}
            </span>
            <button
              class="call"
              aria-label={'Inspect aircraft ' + chosen.call}
              title={aircraftDescription(aircraftSymbol(chosen).description, chosenRate)}
              aria-haspopup={large ? undefined : 'dialog'}
              onclick={() => (large ? directory?.focusSearch() : (list = true))}
            >
              {chosen.call}
              <ChevronDown size={13} />
            </button>
          </div>
          <div>
            <span>Altitude</span>{units.altitude(chosen.alt)}
          </div>
          <div><span>Speed</span>{units.speed(chosen.speed)}</div>
          <div><span>Bearing</span>{three(Math.round(chosen.bearing) % 360)}°</div>
          <div><span>Range</span>{units.range(chosen.nm)}</div>
          {#if version}
            <div class="track-rate" title="Estimated ADSB.fi messages per second for this aircraft">
              <span>Est. msg/s</span>{chosenRate == null ? '—' : formatRate(chosenRate)}
            </div>
          {/if}
        {:else if !version && readings.samples != null}
          <div><span>Radio input</span>{readings.sampleRate.toFixed(2)} MS/s</div>
          <div><span>Window</span>{readings.window} s</div>
          <div><span>Accepted</span>{readings.messages.toLocaleString()}</div>
          <div><span>Uncorrected</span>{readings.uncorrected.toLocaleString()}</div>
          {#if readings.noise != null}
            <div><span>Noise</span>{readings.noise} dBFS</div>
          {/if}
        {:else}
          <div class="no-track">
            {#if contacts.length}Increase the range or select a flight from the list.
            {:else if version}Select the radar source to return to your receiver.
            {:else if stream === 'unavailable' || stream === 'stale'}Reconnecting to the decoder…
            {:else if readings.positioned && !demo}Check the receiver location in Location & GPS.
            {:else}Select an aircraft to see its altitude, speed and bearing.{/if}
          </div>
        {/if}
      </div>
    </div>
  </section>
{/snippet}

{@render scope(false)}
{#if expanded}
  <Modal title="Expanded radar" fullscreen close={collapse}>
    <div class="radar-view">
      {@render scope(true)}
      <Flights
        bind:this={directory}
        {contacts}
        {units}
        selected={chosen?.id}
        {demo}
        openData={!!version}
        {estimate}
        {status}
        {choose}
        docked
        close={collapse}
      />
    </div>
  </Modal>
{:else if list}<Flights
    {contacts}
    {units}
    selected={chosen?.id}
    {demo}
    openData={!!version}
    {estimate}
    {status}
    {choose}
    close={() => (list = false)}
  />{/if}

{#if sourceOpen && admin}
  <RadarSource
    {snapshot}
    selected={version}
    {go}
    choose={switchSource}
    close={() => (sourceOpen = false)}
  />
{/if}

<style>
  .scope {
    --surface: light-dark(
      color-mix(in srgb, var(--primary) 3%, #fcfdfe),
      color-mix(in srgb, var(--primary) 4%, #0a1116)
    );
    --text: light-dark(#182a33, #edf5f8);
    --scale: color-mix(in srgb, var(--primary) 36%, var(--muted));
    --line: color-mix(in srgb, var(--primary) 58%, var(--surface));
    --disc: color-mix(in srgb, var(--primary) 3%, var(--surface));
    --track: color-mix(in srgb, var(--primary) 64%, var(--text));
    --highlight: light-dark(#b33d0a, #ff965d);
    --preview: light-dark(#00685b, #6cf2d3);
    --on-highlight: light-dark(#fff, #0c1c18);
    --hover: color-mix(in srgb, var(--primary) 14%, var(--surface));
    --rule: color-mix(in srgb, var(--primary) 19%, var(--surface));
    background: var(--surface);
    color: var(--text);
    border-radius: var(--radius);
    overflow: hidden;
    outline: 1px solid var(--rule);
    outline-offset: -1px;
    min-width: 0;
    display: flex;
    flex-direction: column;
    font: 500 11px/1.45 Plex;
  }
  @media (min-width: 731px) {
    .scope {
      border-radius: 0;
      outline: none;
    }
  }
  /* Keep size containment off the subgrid so the two overview footers share a row. */
  .scope-part {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    container-type: inline-size;
  }
  .display {
    --clear-at: 600px;
    position: relative;
    min-height: clamp(356px, 43dvh, 480px);
    flex: 1;
    isolation: isolate;
    overflow: hidden;
  }
  /* Selecting a distant flight can add a fourth range button. */
  .display:where(:has(.range button:nth-child(4))) {
    --clear-at: 700px;
  }
  .screen {
    /* Leave space above and below the compass as the corner controls close in. */
    --clearance: clamp(0px, (var(--clear-at) - 100cqw) / 2, var(--max-clearance, 66px));
    height: calc(100% - var(--clearance));
    aspect-ratio: 1;
    position: absolute;
    left: 50%;
    top: 50%;
    transform: translate(-50%, -50%);
    max-width: 100cqw;
    max-height: 100cqw;
    container-type: inline-size;
  }
  @media (prefers-reduced-motion: no-preference) {
    .sweep {
      position: absolute;
      inset: 7%;
      border-radius: 50%;
      background: conic-gradient(
        from -65deg,
        transparent 0deg,
        color-mix(in srgb, var(--primary) 10%, transparent) 64deg,
        color-mix(in srgb, var(--primary) 32%, transparent) 65deg,
        transparent 65.5deg
      );
      pointer-events: none;
      animation: scan 2s linear forwards;
    }
    .aircraft {
      transition:
        left 380ms linear,
        top 380ms linear;
    }
    .direct .aircraft {
      transition-duration: 100ms;
    }
    .dense .aircraft {
      transition: none;
    }
    .aircraft.active :global(.aircraft-icon) {
      animation: locate 250ms ease-out;
    }
    .legend i {
      animation: received 420ms ease-out;
    }
    .range button {
      transition:
        background-color 130ms ease,
        color 130ms ease;
    }
  }
  @keyframes received {
    from {
      box-shadow: 0 0 0 0 var(--healthy);
    }
    to {
      box-shadow: 0 0 0 4px transparent;
    }
  }
  @keyframes scan {
    0% {
      opacity: 0;
    }
    10%,
    77% {
      opacity: 1;
    }
    100% {
      transform: rotate(1turn);
      opacity: 0;
    }
  }
  @keyframes locate {
    from {
      scale: 0.77;
    }
    60% {
      scale: 1.12;
    }
  }
  .gridlines {
    width: 100%;
    height: 100%;
    color: var(--line);
    font-size: 10px;
  }
  .distance {
    font-size: 9px;
    fill: var(--scale);
    paint-order: stroke;
    stroke: var(--disc);
    stroke-width: 4;
  }
  .gridlines :is(path, circle, polyline) {
    vector-effect: non-scaling-stroke;
  }
  @container (max-width: 280px) {
    .gridlines {
      font-size: 14px;
    }
    .distance {
      font-size: 12px;
    }
  }
  @container (min-width:570px) {
    .gridlines {
      font-size: 8px;
    }
    .distance {
      font-size: 7px;
    }
    .screen .aircraft {
      --icon-size: 18px;
    }
    .aircraft span {
      font-size: 12px;
    }
  }
  @container (min-width:760px) {
    .gridlines {
      font-size: 6.5px;
    }
    .distance {
      font-size: 6px;
    }
  }
  @container (min-width:990px) {
    .gridlines {
      font-size: 5px;
    }
    .distance {
      font-size: 4.5px;
    }
  }
  .legend,
  .scope-footer {
    position: absolute;
    color: var(--scale);
    letter-spacing: 0.045em;
  }
  .legend {
    top: 16px;
    left: 17px;
  }
  .legend span,
  .source {
    color: var(--text);
  }
  .source {
    display: flex;
    gap: 4px;
    align-items: center;
    font: inherit;
    letter-spacing: inherit;
    border: 1px solid var(--line);
    border-radius: 4px;
    background: var(--surface);
    padding: 5px 6px;
    margin: -4px 0 5px -4px;
  }
  .source:hover {
    background: var(--hover);
  }
  .amount a {
    display: block;
    pointer-events: auto;
    width: fit-content;
    margin-bottom: 3px;
    text-decoration: underline;
    text-underline-offset: 2px;
    color: var(--text);
  }
  .legend time,
  .legend small {
    display: flex;
    align-items: center;
    gap: 6px;
    color: var(--scale);
    font: inherit;
    margin-top: 3px;
  }
  .legend i {
    height: 5px;
    width: 5px;
    border-radius: 50%;
    background: var(--healthy);
  }
  .scope-footer {
    inset: auto 12px 10px 17px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    pointer-events: none;
  }
  .amount {
    font-size: 10px;
  }
  .range {
    pointer-events: auto;
    border-color: var(--rule);
    background: var(--surface);
    letter-spacing: normal;
  }
  .range button {
    color: var(--text);
    font: inherit;
    padding-inline: 5px;
    border-radius: 3px;
  }
  .range button:is(:hover, :focus-visible),
  .directory:is(:hover, :focus-visible) {
    background: var(--hover);
    color: var(--text);
  }
  .range button[aria-pressed='true'] {
    background: color-mix(in srgb, var(--primary) 19%, var(--surface));
    color: var(--track);
    font-weight: 600;
  }
  .range span {
    padding-inline: 8px 6px;
    margin-left: 2px;
    border-left: 1px solid var(--rule);
  }
  .scope button:focus-visible {
    outline: 2px solid var(--highlight);
    outline-offset: 2px;
  }
  .range button:focus-visible {
    outline-offset: -2px;
  }
  .aircraft {
    width: 26px;
    height: 26px;
    position: absolute;
    display: grid;
    place-items: center;
    transform: translate(-50%, -50%);
    color: var(--track);
    border-radius: 50%;
    --icon-surface: var(--disc);
  }
  .dense .screen .aircraft {
    --icon-size: 13px;
  }
  .dense .aircraft.active {
    background: var(--disc);
    box-shadow: 0 0 0 1px currentColor;
  }
  .aircraft.active {
    color: var(--highlight);
    z-index: 1;
  }
  .aircraft:is(:hover, :focus-visible) {
    z-index: 2;
    background: var(--surface);
    box-shadow: 0 0 0 1px currentColor;
  }
  .aircraft:not(.active):is(:hover, :focus-visible) {
    color: var(--preview);
  }
  .aircraft span {
    display: none;
    position: absolute;
    bottom: calc(100% + 5px);
    left: calc(100% + 5px);
    padding: 2px 5px;
    --tag: var(--preview);
    background: var(--tag);
    color: var(--on-highlight);
    white-space: nowrap;
    pointer-events: none;
  }
  .aircraft.active span {
    --tag: var(--highlight);
  }
  .aircraft:is(.active, :hover, :focus-visible) span {
    display: block;
  }
  .screen:has(.aircraft:not(.active):hover) .aircraft.active span {
    display: none;
  }
  .aircraft span:before {
    content: '';
    position: absolute;
    width: 12px;
    bottom: 0;
    right: 100%;
    border-top: 1px solid var(--tag);
    transform-origin: right;
    transform: rotate(-45deg);
  }
  .aircraft span.left {
    left: auto;
    right: calc(100% + 5px);
  }
  .aircraft span.left:before {
    left: 100%;
    transform-origin: left;
    transform: rotate(45deg);
  }
  .aircraft span.below {
    top: calc(100% + 5px);
    bottom: auto;
  }
  .aircraft span.below:before {
    top: 0;
    bottom: auto;
    scale: 1 -1;
  }
  .readout {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 17px 20px 18px;
    gap: 6px;
    border-top: 1px solid var(--border);
    background: light-dark(
      color-mix(in srgb, var(--primary) 3%, var(--surface)),
      color-mix(in srgb, black 15%, var(--surface))
    );
    font-size: 13px;
  }
  .readout .no-track {
    grid-column: 1/-1;
    font:
      13px/1.5 Inter,
      sans-serif;
    color: var(--scale);
  }
  .readout span {
    display: block;
    font-size: 10px;
    letter-spacing: 0.08em;
    text-transform: uppercase;
    color: var(--scale);
    margin-bottom: 4px;
  }
  .directory,
  .call {
    display: flex;
    align-items: center;
    gap: 5px;
    color: var(--highlight);
  }
  .tools {
    position: absolute;
    display: flex;
    align-items: stretch;
    gap: 5px;
    right: 12px;
    top: 12px;
  }
  .directory {
    padding: 6px;
    background: var(--surface);
    color: var(--text);
    border: 1px solid var(--line);
    border-radius: 3px;
  }
  .call:is(:hover, :focus-visible) {
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .empty-scope {
    position: absolute;
    top: 66%;
    left: 50%;
    transform: translate(-50%, -50%);
    padding: 4px 8px;
    background: var(--disc);
    width: max-content;
    max-width: 94%;
    text-align: center;
    font-size: 12px;
    letter-spacing: -0.02em;
  }
  @container (max-width:550px) {
    .display {
      min-height: clamp(374px, 100cqw + 90px, 438px);
    }
    .legend {
      left: 10px;
      top: 9px;
      font-size: 9px;
    }
    .scope-footer {
      inset: auto 7px 6px 10px;
    }
    .tools {
      right: 7px;
      top: 6px;
      gap: 4px;
    }
  }
  @container (max-width:490px) {
    .amount {
      font-size: 9px;
    }
    .aircraft {
      --icon-size: 14px;
    }
    .directory {
      padding: 4px;
      font-size: 10px;
    }
    .readout {
      font-size: clamp(10px, 2.9cqw, 12px);
      padding: 12px 10px;
      gap: 3px;
    }
    .readout span {
      font-size: 9px;
      letter-spacing: 0.035em;
    }
    .call {
      gap: 2px;
    }
  }
  @container (max-width: 400px) {
    .screen {
      --max-clearance: 96px;
    }
  }
  @container (max-width: 525px) {
    .readout.network {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 6px;
    }
    .readout.network div:first-child {
      grid-area: 1 / 1 / 2 / -1;
      justify-self: start;
      display: flex;
      align-items: center;
      gap: 8px;
    }
    .readout.network div:first-child span {
      margin: 0;
    }
    .readout.network div:nth-child(5) {
      text-align: right;
    }
    .network .track-rate {
      grid-area: 1 / 1 / 2 / -1;
      justify-self: end;
      display: flex;
      align-items: baseline;
      gap: 5px;
      white-space: nowrap;
    }
    .track-rate span {
      margin: 0;
    }
  }
  @container (max-width: 357px) {
    .readout {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 6px;
      padding: 9px 12px 11px;
    }
    .readout div:first-child {
      grid-column: 1/-1;
      display: flex;
      align-items: center;
      gap: 8px;
      font-size: 12px;
    }
    .readout div:first-child span {
      margin-bottom: 0;
    }
    .readout div:last-child {
      text-align: right;
    }
    .readout div:not(:first-child) {
      white-space: nowrap;
    }
    .readout div:nth-child(2) {
      min-width: max-content;
    }
  }
  .radar-view {
    display: grid;
    grid-template-columns: minmax(0, 1fr) clamp(410px, 34vw, 600px);
    grid-template-rows: minmax(0, 1fr);
    height: 100%;
    flex: none;
    min-height: 420px;
  }
  .scope.large {
    display: grid;
    grid-template-rows: minmax(0, 1fr) auto;
    border-radius: 0;
    outline: none;
  }
  .large .display {
    --clear-at: 840px;
    min-height: 0;
  }
  .large .readout {
    padding-inline: clamp(18px, 3vw, 72px);
  }
  @container (min-width:640px) {
    .large .readout {
      font-size: 16px;
      padding-block: 22px;
    }
    .large .legend,
    .large .range,
    .large .amount,
    .large .directory {
      font-size: 13px;
    }
    .large .legend {
      left: 22px;
      top: 20px;
    }
    .large .tools {
      right: 20px;
      top: 18px;
    }
    .large .directory {
      padding: 8px 12px;
    }
    .large .scope-footer {
      inset: auto 20px 16px 22px;
    }
    .large .range button {
      min-width: 42px;
      min-height: 32px;
    }
  }
  @media (max-width: 900px) {
    .radar-view {
      grid-template-columns: minmax(0, 1fr);
      grid-template-rows: minmax(346px, min(63dvh, calc(100vw + 150px))) minmax(214px, 1fr);
      min-height: 560px;
    }
    .large .readout {
      padding-inline: 12px;
    }
  }
  @media (max-width: 900px) and (orientation: landscape) and (min-width: 655px) {
    .radar-view {
      grid-template-columns: minmax(0, 1fr) 335px;
      grid-template-rows: minmax(0, 1fr);
      min-height: 350px;
    }
  }
</style>
