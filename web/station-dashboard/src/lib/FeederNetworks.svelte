<script lang="ts">
  import {
    ChevronUp,
    ChevronDown,
    ChevronRight,
    Radio,
    RadioTower,
    RadioReceiver,
    TriangleAlert,
    Unplug,
  } from '@lucide/svelte';
  import { feeds, networkStatus, type Snapshot } from './model';
  import { enableKeyboardScrolling } from './scroll';
  import Modal from './Modal.svelte';
  import ServiceIcon from './ServiceIcon.svelte';

  let { snapshot, go }: { snapshot: Snapshot; go: (page: string) => void } = $props();
  let details = $state(false);
  let list = $state<HTMLDivElement>();
  const listId = $props.id();
  let listHeight = $state(56);
  const viewer = $derived(snapshot.user?.role === 'Viewer');
  const project = $derived(snapshot.mode === 'project');
  const title = $derived(project ? 'Configured networks' : 'Feeder networks');

  function network(key: string) {
    const status = networkStatus(snapshot, key) || 'unknown';
    const up = status === 'active' || status === 'connected';
    const down = status === 'failed' || status === 'disconnected';
    return {
      key,
      label: feeds[key][0],
      status,
      up,
      down,
      text: status === 'active' ? 'Running' : status[0].toUpperCase() + status.slice(1),
    };
  }
  // Keep the catalog order within each group while putting issues in sight first.
  const priority = (feed: ReturnType<typeof network>) => (feed.down ? 0 : feed.up ? 2 : 1);
  const enabled = $derived(
    Object.keys(feeds)
      .filter((key) => snapshot.settings[key])
      .map(network)
      .sort((a, b) => priority(a) - priority(b)),
  );
  const active = $derived(enabled.filter((f) => f.up).length);
  const issues = $derived(enabled.some((feed) => feed.down));
  // Use complete rows even when the adjacent receiver panel changes height.
  const rows = $derived(Math.min(enabled.length, listHeight >= 93 ? 3 : listHeight >= 52 ? 2 : 1));
  const scrollable = $derived(enabled.length > rows);
  const close = () => (details = false);

  function pageNetworks(direction: 1 | -1) {
    if (!list) return;
    const { scrollTop, clientHeight, scrollHeight } = list;
    const end = scrollHeight - clientHeight;
    // The buttons can wrap without duplicating or automatically moving rows.
    if (direction === 1 && scrollTop >= end - 1) list.scrollTop = 0;
    else if (direction === -1 && scrollTop <= 1) list.scrollTop = end;
    else list.scrollBy(0, direction * clientHeight);
  }
</script>

{#snippet state(feed: ReturnType<typeof network>)}
  <span class={{ state: true, up: feed.up, failure: feed.down }}>
    {#if feed.status === 'failed'}<TriangleAlert size={13} />
    {:else if feed.status === 'disconnected'}<Unplug size={13} />
    {:else}<i></i>{/if}
    {feed.text}
  </span>
{/snippet}

<div class="row feed-heading">
  <h2 class="section-title"><Radio size={17} />{title}</h2>
  {#if !viewer}
    <button class="link" onclick={() => go('Feeders')}>Manage <ChevronRight size={14} /></button>
  {/if}
</div>
{#if enabled.length}
  <div class={{ 'network-body': true, issues }}>
    {#if enabled.length === 1}
      {const feed = $derived(enabled[0])}
      <div class="route">
        <div
          class={{
            path: true,
            up: feed.up,
            failure: feed.down,
            connected: feed.status === 'connected',
          }}
          aria-hidden="true"
        >
          <div class="tower"><RadioTower size={22} strokeWidth={1.65} /></div>
          <span></span><ChevronRight size={12} strokeWidth={2.5} />
        </div>
        <ServiceIcon name={feed.key} size={32} />
        <div class="destination">
          <b>{feed.label}</b>
          {@render state(feed)}
        </div>
      </div>
    {:else}
      <div class={{ 'feed-window': true, compact: rows === 1 }} bind:clientHeight={listHeight}>
        <div
          class="feed-scroll"
          bind:this={list}
          role="region"
          id={listId}
          aria-label="Enabled feeder status"
          {@attach enableKeyboardScrolling}
          style:--row-height={listHeight / rows + 'px'}
        >
          <ul>
            {#each enabled as feed (feed.key)}
              <li>
                <ServiceIcon name={feed.key} size={18} />
                <b title={feed.label}>{feed.label}</b>
                {@render state(feed)}
              </li>
            {/each}
          </ul>
        </div>
        {#if scrollable}
          <div class="paging">
            <button
              aria-label="Previous networks"
              aria-controls={listId}
              title="Previous networks"
              onclick={() => pageNetworks(-1)}
            >
              <ChevronUp size={15} />
            </button>
            <button
              aria-label="Next networks"
              aria-controls={listId}
              title="Next networks"
              onclick={() => pageNetworks(1)}
            >
              <ChevronDown size={15} />
            </button>
          </div>
        {/if}
      </div>
    {/if}
    <div class="summary">
      <div class="count">
        <strong>{project ? enabled.length : active}</strong>
        {project ? 'enabled' : 'of ' + enabled.length + ' active'}
      </div>
      {#if !project && enabled.length > 1}
        <div class="strip" aria-hidden="true">
          {#each enabled as feed (feed.key)}<i class={{ up: feed.up, failure: feed.down }}
            ></i>{/each}
        </div>
      {/if}
      <button class="link detail" aria-haspopup="dialog" onclick={() => (details = true)}>
        View networks <ChevronRight size={14} />
      </button>
    </div>
  </div>
{:else}
  <div class="private">
    <RadioReceiver size={26} strokeWidth={1.6} />
    <div>
      <b>Sharing is off</b>
      <p>No feeder networks enabled.</p>
    </div>
  </div>
{/if}

{#if details}
  <Modal {title} context={String(snapshot.settings.name)} {close}>
    {#if snapshot.mode === 'demo'}
      <p>These services and links are simulated. The demo sends no aircraft data.</p>
    {:else if snapshot.mode === 'live'}
      <p>
        Running means the local feeder service is active. Connected means readsb has an open link to
        the network. The provider can confirm whether it received your data.
      </p>
    {/if}
    <div class="rows">
      {#each enabled as feed (feed.key)}
        <div class="row">
          <b class="identity"><ServiceIcon name={feed.key} size={20} />{feed.label}</b>
          {@render state(feed)}
        </div>
      {:else}<p>No feeder networks enabled.</p>{/each}
    </div>
    {#snippet footer()}
      <button class="secondary" onclick={close}>Close</button>
      {#if !viewer}<button class="primary" onclick={() => go('Feeders')}>
          <Radio size={15} />Manage feeders
        </button>{/if}
    {/snippet}
  </Modal>
{/if}

<style>
  .feed-heading .link {
    white-space: nowrap;
  }
  .network-body {
    display: flex;
    flex-direction: column;
    flex: 1;
    gap: 10px;
    padding-top: 10px;
    min-height: 0;
  }
  .route {
    flex: 1;
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 40px;
  }
  .path {
    flex: 1;
    display: flex;
    align-items: center;
    color: var(--muted);
  }
  .tower {
    display: grid;
    place-items: center;
    width: 36px;
    aspect-ratio: 1;
    margin-left: 5px;
    border-radius: 50%;
    background: color-mix(in srgb, currentColor 5%, transparent);
    border: 1px solid color-mix(in srgb, currentColor 13%, transparent);
    outline: 1px solid color-mix(in srgb, currentColor 10%, transparent);
    outline-offset: 4px;
  }
  .path span {
    flex: 1;
    position: relative;
    margin: 0 -9px 0 10px;
    border-top: 1px dashed currentColor;
    opacity: 0.65;
  }
  .path.up span::after {
    content: '';
    position: absolute;
    top: -3px;
    left: 68%;
    width: 5px;
    height: 5px;
    background: currentColor;
    border-radius: 50%;
    box-shadow: 0 0 0 4px color-mix(in srgb, currentColor 16%, transparent);
  }
  .path.connected span {
    border-top-style: solid;
  }
  .destination {
    display: grid;
    gap: 3px;
  }
  .destination b {
    font-size: 15px;
    letter-spacing: -0.02em;
  }
  .feed-window {
    display: flex;
    gap: 7px;
    /* Give the scrollport a definite height even when its grid row is auto-sized. */
    flex: 1 0 auto;
    height: 56px;
  }
  .feed-scroll {
    flex: 1;
    min-width: 0;
    overflow-y: auto;
    scrollbar-width: none;
    scroll-snap-type: y proximity;
  }
  .paging {
    display: flex;
    flex-direction: column;
    justify-content: space-evenly;
    border-left: 1px solid var(--faint);
    padding-left: 3px;
    margin-right: -4px;
  }
  .compact .paging {
    flex-direction: row;
    align-items: center;
  }
  .compact .paging button {
    height: 100%;
  }
  .paging button {
    width: 24px;
    height: 50%;
    max-height: 36px;
    display: grid;
    place-items: center;
    color: var(--muted);
    border-radius: 4px;
  }
  .paging button:is(:hover, :focus-visible) {
    color: var(--primary);
    background: var(--tint);
  }
  @media (prefers-reduced-motion: no-preference) {
    .feed-scroll {
      scroll-behavior: smooth;
    }
    .path.connected span::after {
      animation: connect 900ms ease-out;
    }
  }
  @keyframes connect {
    from {
      left: 0;
      opacity: 0;
    }
    to {
      left: 68%;
      opacity: 1;
    }
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    display: flex;
    gap: 10px;
    align-items: center;
    height: var(--row-height);
    scroll-snap-align: start;
  }
  li b {
    flex: 1;
    font-size: 13px;
    font-weight: 520;
    overflow: hidden;
    white-space: nowrap;
    text-overflow: ellipsis;
  }
  .state {
    display: inline-flex;
    align-items: center;
    flex: none;
    gap: 6px;
    color: var(--muted);
    font: 12px Plex;
  }
  .state i {
    width: 6px;
    height: 6px;
    background: currentColor;
    border-radius: 50%;
  }
  .up {
    color: var(--healthy);
  }
  .failure {
    color: var(--amber);
  }
  .summary {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 13px;
  }
  .count {
    font-size: 12px;
    white-space: nowrap;
    color: var(--muted);
    font-variant-numeric: tabular-nums;
  }
  strong {
    margin-right: 2px;
    font: 560 17px/1.1 Inter;
    color: var(--ink);
  }
  .strip {
    flex: 1;
    display: flex;
    gap: 2px;
    min-width: 0;
    border-radius: 2px;
    overflow: hidden;
  }
  .strip i {
    flex: 1;
    height: 4px;
    color: var(--border);
    background: currentColor;
  }
  .strip i.up {
    color: var(--healthy);
  }
  .strip i.failure {
    color: var(--accent);
  }
  .detail {
    align-self: center;
    color: var(--primary);
    white-space: nowrap;
  }
  .private {
    display: flex;
    align-items: center;
    flex: 1;
    gap: 14px;
    padding-block: 16px;
    color: var(--muted);
  }
  .private b {
    color: var(--ink);
  }
  .rows .row {
    padding-block: 12px;
  }
  .rows .row + .row {
    border-top: 1px solid var(--faint);
  }
  .rows .row:first-child {
    padding-top: 0;
  }
  .rows .row:last-child {
    padding-bottom: 0;
  }
  @container (max-width: 285px) {
    .feed-heading .section-title {
      line-height: 19px;
      font-size: 15px;
      gap: 6px;
    }
    .feed-window {
      gap: 4px;
    }
    .paging {
      padding-left: 0;
      margin-right: -7px;
      border-left: none;
    }
    .state {
      font: 500 11px Inter;
      gap: 4px;
    }
    li {
      gap: 6px;
    }
    li b {
      font-size: 12px;
    }
    .strip {
      display: none;
    }
    .route {
      gap: 9px;
    }
  }
  @media (max-width: 730px) {
    .network-body {
      padding-top: 7px;
      gap: 8px;
    }
    .network-body:not(.issues) {
      padding-top: 5px;
      gap: 5px;
    }
    .network-body:not(.issues) .feed-window {
      height: 41px;
    }
    .network-body.issues .route {
      min-height: 56px;
    }
    .private {
      padding-bottom: 0;
    }
  }
  @media (min-width: 731px) and (max-width: 1100px) {
    @container (min-width: 560px) {
      .network-body {
        display: grid;
        grid-template-columns: auto 1fr auto;
        align-items: center;
        gap: 30px;
        padding-top: 9px;
      }
      .summary {
        display: contents;
      }
      .strip {
        display: none;
      }
      .feed-window,
      .route {
        grid-area: 1 / 2;
        height: 24px;
      }
      .issues .feed-window,
      .issues .route {
        height: 52px;
      }
      .route {
        min-height: 0;
      }
      .destination {
        display: flex;
        align-items: center;
        gap: 14px;
      }
      .tower,
      .route :global(.service-icon) {
        scale: 0.75;
      }
      .private {
        padding-block: 10px;
      }
    }
  }
</style>
