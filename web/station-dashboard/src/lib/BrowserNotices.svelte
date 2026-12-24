<script lang="ts">
  import {
    BellOff,
    CircleCheck,
    Info,
    ListX,
    TriangleAlert,
    X,
    ChevronDown,
    ChevronUp,
  } from '@lucide/svelte';
  import { tick } from 'svelte';
  import { getFeedback } from './feedback.svelte';

  let { compact = false }: { compact?: boolean } = $props();
  const feedback = getFeedback();
  const icons = { success: CircleCheck, info: Info, error: TriangleAlert };
  const date = new Intl.DateTimeFormat(undefined, {
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
  const preview = 3;
  let expanded = $state(false);
  let list = $state<HTMLElement>();
  const total = $derived(feedback.recent.length);
  const items = $derived(compact || expanded ? feedback.recent : feedback.recent.slice(0, preview));
  async function clear(index?: number) {
    if (index === undefined) feedback.clearAll();
    else feedback.remove(items[index].id);
    await tick();
    const next = list?.querySelectorAll<HTMLButtonElement>('li button');
    const focus = next?.length
      ? next[Math.min(index ?? 0, next.length - 1)]
      : list?.querySelector<HTMLElement>('.no-notices');
    focus?.focus({ preventScroll: true });
  }
</script>

<section bind:this={list} aria-label="Browser notifications" class={{ history: true, compact }}>
  <div class="row">
    <span class="title">
      {compact ? 'In this tab' : 'Browser notifications'}{#if total}<span class="count">
          {total}
        </span>{/if}
    </span>
    {#if total}
      <button
        class="link clear"
        title="Clear notifications for this account in open tabs"
        onclick={() => clear()}
      >
        <ListX size={16} />{compact ? 'Clear notices' : 'Clear all'}
      </button>
    {/if}
  </div>
  {#if total}
    <ol aria-label="Recent notices">
      {#each items as item, i (item.id)}
        {const Icon = $derived(icons[item.tone])}
        <li class={item.tone}>
          <Icon size={16} />
          <span class="message">
            {item.text}{#if item.repeats > 1}<span class="count">×{item.repeats}</span>{/if}
          </span>
          <time
            datetime={new Date(item.time).toISOString()}
            title={new Date(item.time).toLocaleString()}
          >
            {date.format(item.time)}
          </time>
          <button
            class="icon"
            title="Clear this notification"
            aria-label={'Clear notification · ' + item.text}
            onclick={() => clear(i)}
          >
            <X size={15} />
          </button>
        </li>
      {/each}
    </ol>
    {#if !compact && total > preview}
      <button class="link more" aria-expanded={expanded} onclick={() => (expanded = !expanded)}>
        {#if expanded}<ChevronUp size={15} />Show fewer{:else}<ChevronDown size={15} />Show {total -
            preview} more{/if}
      </button>
    {/if}
    <small>Clearing notices leaves active alerts and station activity intact.</small>
  {:else}
    <p class="no-notices" tabindex="-1" role="status">
      <BellOff size={16} />There are no recent notices in this tab.
    </p>
  {/if}
</section>

<style>
  .history {
    container-type: inline-size;
    min-width: 0;
  }
  @media (prefers-reduced-motion: no-preference) {
    li {
      animation: notice 180ms ease-out;
    }
  }
  @keyframes notice {
    from {
      opacity: 0.4;
      translate: 0 3px;
    }
  }
  .title {
    font-weight: 550;
    font-size: 14px;
  }
  .compact .title {
    font-size: 12px;
    color: var(--muted);
  }
  .row {
    min-height: 32px;
    gap: 8px;
  }
  .count {
    font: 11px Plex;
    color: var(--muted);
    margin-left: 8px;
  }
  .clear,
  .more {
    color: var(--primary);
    min-height: 32px;
    white-space: nowrap;
    gap: 6px;
    font-size: 13px;
  }
  .more {
    margin: 4px auto;
  }
  ol {
    margin-block: 6px;
  }
  li {
    display: grid;
    grid-template-columns: 18px minmax(0, 1fr) auto 32px;
    gap: 4px 10px;
    align-items: center;
    border-top: 1px solid var(--faint);
    padding: 8px 0;
    font-size: 13px;
    overflow-wrap: anywhere;
  }
  li > :global(svg) {
    color: var(--primary);
  }
  li.success > :global(svg) {
    color: var(--healthy);
  }
  li.error > :global(svg) {
    color: var(--amber);
  }
  time {
    color: var(--muted);
    font-size: 11px;
  }
  .no-notices {
    display: flex;
    align-items: center;
    gap: 9px;
    padding-block: 8px 2px;
    outline: none;
  }
  .no-notices :global(svg) {
    flex: none;
  }
  @container (max-width:510px) {
    li {
      grid-template-columns: 18px minmax(0, 1fr) 32px;
      padding-block: 11px;
    }
    li > :global(svg) {
      align-self: start;
      margin-top: 2px;
    }
    time {
      grid-row: 2;
      grid-column: 2;
    }
    li button {
      grid-column: 3;
      grid-row: 1/3;
    }
  }
  @container (max-width:310px) {
    .title {
      font-size: 13px;
    }
    .clear {
      font-size: 12px;
    }
    .clear :global(svg) {
      display: none;
    }
  }
</style>
