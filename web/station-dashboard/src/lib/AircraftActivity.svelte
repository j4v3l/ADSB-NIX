<script lang="ts">
  import { Check, Plane } from '@lucide/svelte';
  import { bands, type aircraftActivity } from './aircraftActivity';
  import Modal from './Modal.svelte';

  let {
    activity,
    demo,
    open,
    show,
    close,
  }: {
    activity: ReturnType<typeof aircraftActivity>;
    demo: boolean;
    open: boolean;
    show: () => void;
    close: () => void;
  } = $props();

  const count = $derived(activity.count?.toLocaleString() ?? '—');
  const label = $derived(
    activity.count === null
      ? 'Aircraft count unavailable'
      : count + ' aircraft · ' + activity.band.name,
  );
</script>

<button
  class="activity-trigger"
  aria-label={'Aircraft activity · ' + label}
  aria-haspopup="dialog"
  aria-expanded={open}
  onclick={show}
>
  <Plane size={16} strokeWidth={1.85} />
  <span>{count}</span>
  <span class="unit">aircraft</span>
</button>

{#if open}
  <Modal
    title="Aircraft activity"
    context={demo ? 'Simulated traffic' : 'Receiver traffic'}
    {close}
  >
    <div class="intro">
      <b>{label}</b>
      <p>
        {activity.count === null
          ? 'The dashboard uses neutral colors until it receives a fresh count.'
          : 'The dashboard color follows all aircraft tracked by the receiver, including those outside the scope or without a position.'}
      </p>
    </div>
    <ul aria-label="Aircraft count and dashboard color">
      {#each bands as band, i}
        {const max = $derived(bands[i + 1] ? bands[i + 1].min - 1 : null)}
        {const selected = $derived(activity.band.name === band.name)}
        <li aria-current={selected ? 'true' : undefined}>
          <i style:background={'light-dark(' + band.day + ',' + band.night + ')'}></i>
          <span>{band.name}</span>
          <span class="value">
            {max === null ? band.min + '+' : max === band.min ? band.min : band.min + '–' + max}
          </span>
          {#if selected}<Check size={16} />{/if}
        </li>
      {/each}
    </ul>
    {#snippet footer()}
      <button class="secondary" onclick={close}>Close</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .activity-trigger {
    display: inline-flex;
    align-items: center;
    flex-shrink: 0;
    padding: 0 10px;
    min-height: 34px;
    gap: 5px;
    color: var(--primary);
    border-radius: 4px;
    background: transparent;
    font-size: 13px;
    font-weight: 570;
    font-variant-numeric: tabular-nums;
  }
  .activity-trigger :global(svg) {
    margin-right: 2px;
  }
  .activity-trigger:is(:hover, :focus-visible) {
    background: var(--tint);
  }
  .intro b {
    color: var(--primary);
    font-size: 16px;
  }
  .intro p {
    margin-top: 5px;
  }
  li {
    display: grid;
    grid-template-columns: 12px minmax(0, 1fr) auto 16px;
    align-items: center;
    border-top: 1px solid var(--faint);
    padding: 12px 0;
    gap: 12px;
    font-size: 14px;
  }
  li:last-child {
    padding-bottom: 0;
  }
  li[aria-current] {
    font-weight: 620;
    color: var(--primary);
  }
  .value {
    font: 13px Plex;
  }
  i {
    width: 12px;
    height: 12px;
    border-radius: 50%;
  }
  @media (max-width: 730px) {
    .unit {
      display: none;
    }
    .activity-trigger {
      padding: 0 8px;
      gap: 4px;
      font-size: 12px;
    }
    .activity-trigger :global(svg) {
      margin: 0;
    }
  }
  @media (max-width: 390px) {
    .activity-trigger {
      padding: 0 5px;
      gap: 3px;
    }
  }
</style>
