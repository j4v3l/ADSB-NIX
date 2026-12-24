<script lang="ts">
  import { Cable, ChevronRight, RadioTower } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import { limits, reception } from './reception';
  import { fields, type Telemetry } from './model';

  let {
    metrics: m,
    now,
    offline,
    demo,
    configure,
    input,
    link,
  }: {
    metrics: Telemetry['metrics'];
    now: number;
    offline: boolean;
    demo: boolean;
    configure?: () => void;
    input?: string;
    link?: Telemetry['inputStatus'];
  } = $props();
  let open = $state(false);
  const close = () => (open = false);
  const id = $props.id();
  const source = $derived(input ? fields[input].label : demo ? 'Simulated' : 'Local readsb');
  const signal = $derived(
    input
      ? {
          label:
            offline || !link ? 'Link unknown' : link === 'connected' ? 'Connected' : 'Disconnected',
          tone: offline || !link ? 'idle' : link === 'connected' ? 'good' : 'warn',
          detail:
            'This shows the Beast connection to readsb. Check signal strength and noise on the source receiver.',
          valid: false,
          bars: 0,
          strong: null,
          margin: null,
        }
      : reception(m, now, offline),
  );
  const age = $derived(Math.max(0, Math.round((now - m.statsTime) / 1000)));
  const number = (value?: number) => value?.toLocaleString() ?? '—';
  const power = (value?: number) => (value != null ? value.toFixed(1) + ' dBFS' : '—');
</script>

{#snippet bars()}
  {#if input}<Cable size={18} />{:else}
    <svg class="bars" width="19" height="18" viewBox="0 0 19 18" aria-hidden="true">
      {#each [4, 8, 12, 16] as height, i}
        <rect
          x={1 + 4.5 * i}
          y={17 - height}
          width="3.3"
          {height}
          rx="1"
          fill="currentColor"
          opacity={i < signal.bars ? 1 : 0.28}
        />
      {/each}
      {#if !signal.bars && signal.tone === 'warn'}
        <path d="m1.5 2 16 14" stroke="currentColor" stroke-width="2" stroke-linecap="round" />
      {/if}
    </svg>
  {/if}
{/snippet}

<button
  class="reception"
  data-tone={signal.tone}
  title={'1090 MHz reception · ' + signal.label}
  aria-label="1090 MHz reception"
  aria-describedby={id}
  aria-haspopup="dialog"
  onclick={() => (open = true)}
>
  {@render bars()}<span {id}>{signal.label}</span><ChevronRight size={14} />
</button>

{#if open}
  <Modal
    title="1090 MHz reception"
    context={signal.valid ? source + ' · Last ' + m.window + ' seconds' : source}
    {close}
  >
    <div class="verdict" data-tone={signal.tone}>
      <div class="row">
        <b aria-live="polite">{@render bars()}{signal.label}</b>
        {#if signal.valid && !demo && m.statsTime}
          <small class="age" title={new Date(m.statsTime).toLocaleString()}>{age}s ago</small>
        {/if}
      </div>
      <p>{signal.detail}</p>
    </div>
    {#if signal.valid}
      <div class="powers">
        <div><small>Mean signal</small><b>{power(m.signal)}</b></div>
        <div><small>Noise floor</small><b>{power(m.noise)}</b></div>
        <div>
          <small>Margin</small><b>
            {signal.margin == null ? '—' : signal.margin.toFixed(1) + ' dB'}
          </b>
        </div>
      </div>
      <div class="readings">
        <div class="row">Accepted messages <b>{number(m.messages)}</b></div>
        <div class="row">Without error correction <b>{number(m.uncorrected)}</b></div>
        <div class="row">
          Strong messages <b>{signal.strong != null ? signal.strong.toFixed(1) + '%' : '—'}</b>
        </div>
        <div class="row">Peak signal <b>{power(m.peakSignal)}</b></div>
        <div class="row">Samples processed <b>{number(m.samples)}</b></div>
        <div class="row">Sample rate <b>{m.sampleRate?.toFixed(2) ?? '—'} MS/s</b></div>
        <div class="row">Dropped / lost <b>{number(m.dropped)} / {number(m.lost)}</b></div>
      </div>
    {/if}
    {#if !input}
      <details>
        <summary><ChevronRight size={14} />How is this rated?</summary>
        <p>
          Only local 1090 MHz messages count. Samples are raw radio input. Traffic from other
          receivers is excluded.
        </p>
        <p>
          After {limits.clean} messages without error correction, we compare mean decoded power with the
          noise floor. A margin of {limits.good} dB or more is good, {limits.fair} to under {limits.good}
          dB is fair, and less is weak.
        </p>
        <p>
          Warnings take priority if noise exceeds {limits.noise} dBFS, more than {limits.strong}% of
          messages exceed −3 dBFS or sample loss exceeds {limits.loss}%.
        </p>
        <p>
          This estimate describes recent messages. It cannot measure coverage or rule out a quiet
          sky.
        </p>
      </details>
    {/if}
    {#snippet footer()}
      <button class="secondary" onclick={close}>Close</button>
      {#if configure}
        <button
          class="primary"
          onclick={() => {
            close();
            configure?.();
          }}
        >
          <RadioTower size={15} />Receiver settings
        </button>
      {/if}
    {/snippet}
  </Modal>
{/if}

<style>
  [data-tone='good'] {
    color: var(--healthy);
  }
  [data-tone='warn'] {
    color: var(--amber);
  }
  [data-tone='idle'] {
    color: var(--muted);
  }
  .reception,
  .verdict b,
  summary {
    display: flex;
    align-items: center;
    gap: 8px;
    font-weight: 570;
  }
  .reception {
    justify-content: center;
    font-size: 13px;
    border-radius: var(--radius);
    padding: 0 9px;
    min-height: 38px;
    white-space: nowrap;
  }
  .reception :global(svg:last-child) {
    margin-left: -4px;
  }
  .reception:is(:hover, :focus-visible) {
    background: color-mix(in srgb, currentColor 9%, transparent);
  }
  .verdict b {
    font-size: 18px;
    letter-spacing: -0.03em;
  }
  .verdict p,
  details p {
    margin: 6px 0 0;
    font-size: 13px;
    color: var(--muted);
  }
  .powers {
    display: grid;
    grid-template-columns: 1fr 1fr 0.82fr;
    border-block: 1px solid var(--border);
    padding-block: 14px;
    gap: 8px;
  }
  .powers small {
    margin-bottom: 4px;
  }
  .readings,
  .powers {
    font-size: 13px;
  }
  .readings b,
  .powers b {
    font: 13px Plex;
    text-align: right;
    white-space: nowrap;
  }
  .readings .row + .row {
    margin-top: 9px;
  }
  .age {
    font: 11px Plex;
    white-space: nowrap;
  }
  summary {
    cursor: pointer;
    color: var(--primary);
    list-style: none;
    font-size: 13px;
    min-height: 28px;
    gap: 4px;
  }
  summary::-webkit-details-marker {
    display: none;
  }
  details[open] summary :global(svg) {
    transform: rotate(90deg);
  }
  @media (prefers-reduced-motion: no-preference) {
    .bars rect,
    summary :global(svg) {
      transition:
        opacity 240ms,
        transform 150ms;
    }
  }
  @media (max-width: 440px) {
    .reception {
      font-size: 12px;
      padding-inline: 4px;
      gap: 5px;
    }
    .powers b,
    .readings b {
      font-size: 11px;
    }
    .powers small {
      font-size: 11px;
    }
  }
  @media (max-width: 365px) {
    .powers {
      grid-template-columns: 1fr;
      padding-block: 10px;
    }
    .powers div {
      display: flex;
      align-items: center;
      justify-content: space-between;
    }
    .powers small {
      font-size: 13px;
      margin-bottom: 0;
    }
  }
</style>
