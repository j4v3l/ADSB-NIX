<script lang="ts">
  import { tick } from 'svelte';
  import { CornerDownLeft, Search, SearchX, Snowflake, Send, X } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import ServiceIcon, { serviceFor } from './ServiceIcon.svelte';
  import { findDestinations, type Destination } from './navigation';
  let {
    allowed,
    select,
    play,
    close,
  }: {
    allowed: (page: string) => boolean;
    select: (item: Destination) => void;
    play: (name: 'snow' | 'flyby') => void;
    close: () => void;
  } = $props();
  const id = $props.id();
  let input: HTMLInputElement;
  let list: HTMLDivElement;
  let query = $state('');
  let cursor = $state(0);
  const word = $derived(query.trim().toLowerCase());
  const results = $derived.by(() => {
    if (word === 'snow' || word === 'flyby')
      return [
        {
          page: '',
          label: word === 'snow' ? 'Let it snow' : 'Paper plane',
          detail: 'Just for fun',
          icon: word === 'snow' ? Snowflake : Send,
          key: '',
        },
      ];
    return findDestinations(query, allowed);
  });
  function choose(index: number) {
    if (!results[index]) return;
    if (word === 'snow' || word === 'flyby') play(word);
    else select(results[index]);
  }
  function update(value: string) {
    query = value;
    cursor = 0;
    list.scrollTop = 0;
    input.focus();
  }
  async function navigate(event: KeyboardEvent) {
    if (event.isComposing || !results.length) return;
    if (event.key === 'Enter') {
      event.preventDefault();
      choose(cursor);
    } else if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
      event.preventDefault();
      cursor = (cursor + (event.key === 'ArrowDown' ? 1 : -1) + results.length) % results.length;
      await tick();
      list.children[cursor]?.scrollIntoView({ block: 'nearest' });
    }
  }
</script>

<Modal search title="Search dashboard" {close}>
  {#snippet toolbar()}
    <div class="query">
      <Search size={17} />
      <input
        bind:this={input}
        data-initial
        role="combobox"
        aria-label="Search pages and settings"
        aria-expanded="true"
        aria-controls={id}
        aria-autocomplete="list"
        aria-activedescendant={results.length ? id + '-' + cursor : undefined}
        inputmode="search"
        autocomplete="off"
        spellcheck="false"
        placeholder="Find a page or setting"
        value={query}
        oninput={(e) => update(e.currentTarget.value)}
        onkeydown={navigate}
      />
      {#if query}<button class="icon" aria-label="Clear search" onclick={() => update('')}>
          <X size={15} />
        </button>{/if}
    </div>
  {/snippet}
  <div class="matches" bind:this={list} {id} role="listbox" aria-label="Search results">
    {#each results as result, i}
      {const Icon = $derived(result.icon)}
      {const service = $derived(result.key && serviceFor(result.key))}
      <button
        type="button"
        tabindex="-1"
        id={id + '-' + i}
        role="option"
        aria-selected={cursor === i}
        onpointermove={() => (cursor = i)}
        onmousedown={(event) => event.preventDefault()}
        onclick={() => choose(i)}
      >
        {#if service}<ServiceIcon name={service} size={17} />{:else}<Icon
            size={17}
            strokeWidth={1.75}
          />{/if}
        <span>{result.label}</span><small>{result.detail}</small>
        <CornerDownLeft size={14} />
      </button>
    {/each}
    {#if results.length === 0}
      <div role="option" aria-selected="false" aria-disabled="true" class="nothing">
        <SearchX size={22} />No matches. Try another name.
      </div>
    {/if}
  </div>
  <div class="meta">
    <small role="status">{results.length} {results.length === 1 ? 'result' : 'results'}</small>
    <small class="keys">
      <kbd>↑</kbd><kbd>↓</kbd> Move <kbd>Enter</kbd> Open <kbd>Esc</kbd> Close
    </small>
  </div>
</Modal>

<style>
  .query {
    position: relative;
    display: flex;
    align-items: center;
    color: var(--muted);
  }
  .query input {
    width: 100%;
    height: 44px;
    padding-inline: 38px;
    color: var(--ink);
    font-size: 16px;
  }
  .query > :global(svg) {
    position: absolute;
    left: 13px;
    pointer-events: none;
  }
  .query button {
    position: absolute;
    right: 5px;
  }
  .matches {
    max-height: min(345px, 45dvh);
    overflow: auto;
    overscroll-behavior: contain;
    scrollbar-width: thin;
  }

  .nothing {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 12px;
    min-height: 86px;
    font-size: 14px;
    color: var(--muted);
  }
  .matches button {
    width: 100%;
    display: grid;
    align-items: center;
    grid-template-columns: 20px minmax(0, 1fr) auto 14px;
    gap: 10px;
    padding: 11px 12px;
    text-align: left;
    border-radius: var(--radius);
    color: var(--muted);
    min-height: 46px;
  }
  .matches span {
    color: var(--ink);
    font-weight: 520;
    overflow-wrap: anywhere;
  }
  .matches button[aria-selected='true'] {
    background: var(--tint);
    color: var(--primary);
  }
  .matches button[aria-selected='true'] span {
    color: var(--primary);
  }
  .matches button:not([aria-selected='true']) > :global(svg:last-child) {
    visibility: hidden;
  }
  .meta,
  .meta small {
    display: flex;
    gap: 6px;
    align-items: center;
  }
  .meta {
    justify-content: space-between;
  }
  kbd {
    font: 11px Plex;
    border: 1px solid var(--border);
    border-radius: 4px;
    padding: 1px 4px;
  }
  kbd:nth-child(n + 3) {
    margin-left: 6px;
  }
  @media (max-width: 520px) {
    .matches button {
      grid-template-columns: 20px minmax(0, 1fr) 14px;
      gap: 2px 9px;
      padding-block: 8px;
    }
    .matches small {
      grid-area: 2/2;
    }
    .matches button :global(svg:last-child) {
      grid-area: 1/3/3;
    }
    .meta .keys {
      display: none;
    }
  }
</style>
