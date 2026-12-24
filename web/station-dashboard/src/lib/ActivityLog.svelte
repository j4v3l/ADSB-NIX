<script lang="ts">
  import {
    History,
    ListOrdered,
    CircleCheck,
    TriangleAlert,
    Undo2,
    CircleMinus,
    UserRound,
    ChevronUp,
    Clock3,
  } from '@lucide/svelte';
  import LoadMore from './LoadMore.svelte';
  import { outcomes, type ActivityPage } from './model';
  let {
    recent,
    fetchPage,
  }: { recent: ActivityPage; fetchPage: (before: number) => Promise<ActivityPage> } = $props();
  const results: Record<string, typeof History> = {
    [outcomes.confirmed]: CircleCheck,
    [outcomes.failed]: TriangleAlert,
    [outcomes.expired]: TriangleAlert,
    [outcomes.rolledBack]: Undo2,
    [outcomes.discarded]: CircleMinus,
  };
  // Once someone browses older pages, keep their place during station polling.
  let loaded = $state<ActivityPage>(),
    loading = $state(false),
    failure = $state('');
  const page = $derived(loaded ?? recent);
  const newer = $derived(loaded && loaded.entries[0]?.id !== recent.entries[0]?.id);
  const cursor = $derived(page.entries.at(-1)?.id);
  const date = new Intl.DateTimeFormat(undefined, {
    month: 'short',
    day: 'numeric',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
  async function older() {
    if (loading || !cursor) return;
    const before = cursor;
    const previous = page.entries;
    loading = true;
    failure = '';
    try {
      const next = await fetchPage(before);
      loaded = { entries: [...previous, ...next.entries], more: next.more };
    } catch (e) {
      failure = (e as Error).message;
    } finally {
      loading = false;
    }
  }
</script>

<section class="card activity" aria-label="Recent activity">
  <div class="row list-title">
    <h2 class="section-title"><ListOrdered size={17} />Recent activity</h2>
    {#if newer}<button
        class="link"
        disabled={loading}
        onclick={() => {
          loaded = undefined;
          failure = '';
        }}
      >
        <ChevronUp size={14} />Show latest activity
      </button>{/if}
  </div>
  {#if page.entries.length}
    <div class="labels" aria-hidden="true">
      <span>Action</span><span>By</span><span class="stamp"><Clock3 size={13} />Local time</span>
    </div>
  {/if}
  {#each page.entries as event (event.id)}
    {const Icon = $derived(
      Object.hasOwn(results, event.action) ? results[event.action] : UserRound,
    )}
    <div class="entry">
      <b
        class={{ identity: true, confirmed: Icon === CircleCheck, failed: Icon === TriangleAlert }}
      >
        <Icon size={16} />{event.action}
      </b><span>{event.name}</span>
      <time datetime={new Date(event.time).toISOString()}>{date.format(event.time)}</time>
    </div>
  {:else}
    <div class="empty">
      <History size={22} />
      <b>No activity yet</b>
      <p>Deployments, maintenance and account changes will appear here.</p>
    </div>
  {/each}
  {#if page.more}
    {#key cursor}<LoadMore label="Load older activity" load={older} {failure} {loading} />{/key}
  {:else if loaded}<small>End of activity history</small>{/if}
</section>

<style>
  .labels,
  .entry {
    display: grid;
    grid-template-columns: minmax(0, 2fr) minmax(115px, 1fr) 222px;
    align-items: baseline;
    gap: 16px;
    font-size: 13px;
  }
  .labels {
    color: var(--muted);
    font-size: 12px;
    padding-block: 4px 10px;
  }
  .entry {
    border-top: 1px solid var(--faint);
    padding: 15px 0;
  }
  .identity :global(svg) {
    color: var(--muted);
  }
  .identity.confirmed :global(svg) {
    color: var(--healthy);
  }
  .identity.failed :global(svg) {
    color: var(--amber);
  }
  .stamp {
    display: flex;
    align-items: center;
    justify-content: flex-end;
    gap: 6px;
  }
  .entry:last-child {
    padding-bottom: 0;
  }
  .labels span:last-child,
  time {
    text-align: right;
  }
  time,
  .entry span {
    color: var(--muted);
  }
  .activity small {
    text-align: center;
    padding-top: 12px;
  }
  .empty {
    text-align: center;
  }
  @media (max-width: 780px) {
    .labels {
      display: none;
    }
    .entry {
      grid-template-columns: minmax(0, 1fr) auto;
      gap: 5px 12px;
    }
    .entry b {
      grid-column: 1/-1;
    }
    .entry span {
      padding-left: 27px;
    }
    .entry span,
    time {
      font-size: 11px;
    }
  }
</style>
