<script lang="ts">
  import { onMount, type Snippet } from 'svelte';
  import {
    Search,
    LogOut,
    PanelLeftClose,
    PanelLeftOpen,
    X,
    CircleHelp,
    UserRoundCog,
  } from '@lucide/svelte';
  import { nav } from './navigation';
  import { roles, type Role, type User } from './model';
  import Dropdown from './Dropdown.svelte';
  import Modal from './Modal.svelte';

  let {
    user,
    displayName,
    page,
    demo,
    compact,
    open = $bindable(),
    count,
    proposals,
    brand,
    go,
    allowed,
    onrole,
    onlogout,
    onguide,
    onsearch,
  }: {
    user: User;
    displayName: string;
    page: string;
    demo: boolean;
    compact: boolean;
    open: boolean;
    count: number;
    proposals: number;
    brand: Snippet;
    go: (p: string) => void;
    allowed: (p: string) => boolean;
    onrole: (role: Role) => void;
    onlogout: () => void;
    onguide: () => void;
    onsearch: () => void;
  } = $props();
  const changeHint = $props.id();
  const changeSummary = $derived(
    [
      count ? count + (count === 1 ? ' unsaved change' : ' unsaved changes') : '',
      proposals ? proposals + (proposals === 1 ? ' proposal' : ' proposals') : '',
    ]
      .filter(Boolean)
      .join(', '),
  );
  let collapsed = $state(false);
  let shortcut = $state('Ctrl K');
  onMount(() => {
    if (/Mac|iPhone|iPad/.test(navigator.platform)) shortcut = '⌘ K';
    try {
      collapsed = localStorage.getItem('adsb-sidebar') === 'collapsed';
    } catch {
      /* Keep the labels visible. */
    }
  });
  function revealCurrent(node: HTMLElement) {
    node.scrollIntoView({ block: 'nearest' });
  }
  function toggle() {
    collapsed = !collapsed;
    try {
      localStorage.setItem('adsb-sidebar', collapsed ? 'collapsed' : 'expanded');
    } catch {
      /* Still works for this tab. */
    }
  }
</script>

{#snippet navigation()}
  <div class="rail-brand">
    {#if compact || !collapsed}{@render brand()}{/if}
    {#if compact}<button class="icon" aria-label="Close navigation" onclick={() => (open = false)}>
        <X size={19} />
      </button>{:else}
      <button
        class="icon"
        aria-label={collapsed ? 'Expand sidebar' : 'Collapse sidebar'}
        title={collapsed ? 'Expand sidebar' : 'Collapse sidebar'}
        onclick={toggle}
      >
        {#if collapsed}<PanelLeftOpen size={17} />{:else}<PanelLeftClose size={17} />{/if}
      </button>
    {/if}
  </div>
  <button
    class="find"
    aria-label="Search dashboard"
    aria-haspopup="dialog"
    title={'Search dashboard · ' + shortcut}
    aria-keyshortcuts="Control+k Meta+k"
    onclick={onsearch}
  >
    <Search size={16} strokeWidth={1.8} />{#if compact || !collapsed}Search{#if !compact}<kbd>
          {shortcut}
        </kbd>{/if}{/if}
  </button>
  {#if changeSummary}<span hidden id={changeHint}>{changeSummary}</span>{/if}
  <nav aria-label="Station navigation">
    {#each nav as group}
      {#if Object.keys(group.items).some(allowed)}
        <div class="caption">{group.label}</div>
        {#each Object.entries(group.items) as [p, Icon]}
          {#if allowed(p)}
            <button
              {@attach page === p ? revealCurrent : undefined}
              class={{ active: page === p }}
              title={!compact && collapsed ? p : undefined}
              onclick={() => go(p)}
              aria-current={page === p ? 'page' : undefined}
              aria-describedby={p === 'Changes' && changeSummary ? changeHint : undefined}
            >
              <Icon size={17} strokeWidth={1.7} /><span>
                {p}
              </span>{#if p === 'Changes' && (count || proposals)}<em aria-hidden="true">
                  {count || proposals}
                </em>{/if}
            </button>
          {/if}
        {/each}
      {/if}
    {/each}
  </nav>
  <button
    class="guide-link"
    aria-haspopup="dialog"
    aria-label="Station guide"
    title="Station guide"
    onclick={onguide}
  >
    <CircleHelp size={17} strokeWidth={1.75} />{#if compact || !collapsed}Station guide{/if}
  </button>
  <div class="profile">
    <div class={{ 'account-menu': true, demo }}>
      <button
        class="personal"
        title={'My account · ' + user.name}
        aria-label="My account"
        aria-current={page === 'My account' ? 'page' : undefined}
        onclick={() => go('My account')}
      >
        <UserRoundCog size={19} strokeWidth={1.65} />
        <span>
          <b>{displayName || user.name}</b>
          {#if !demo}<small>{user.role}</small>{/if}
        </span>
      </button>
      {#if demo}
        <Dropdown
          compact
          label="Demo role"
          value={user.role}
          options={roles.map((value) => ({ value }))}
          onchange={(role) => onrole(role)}
        />
      {/if}
    </div>
    {#if !demo}<button class="icon" aria-label="Sign out" onclick={() => onlogout()}>
        <LogOut size={17} />
      </button>{/if}
  </div>
{/snippet}
{#if compact}
  {#if open}<Modal drawer title="Navigation" close={() => (open = false)}>
      {@render navigation()}
    </Modal>{/if}
{:else}
  <aside class={{ slim: collapsed }}>{@render navigation()}</aside>
{/if}

<style>
  .account-menu {
    flex: 1;
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    position: relative;
  }
  .personal {
    display: flex;
    align-items: center;
    min-height: 42px;
    gap: 10px;
    margin: -4px -7px;
    border-radius: var(--radius);
    padding: 4px 7px;
    text-align: left;
  }
  .personal span {
    min-width: 0;
  }
  .personal:is(:hover, :focus-visible, [aria-current]) {
    background: var(--tint);
    color: var(--primary);
  }
  .personal :global(svg) {
    color: var(--muted);
  }
  .personal:is(:hover, :focus-visible, [aria-current]) :global(svg) {
    color: var(--primary);
  }
  .demo .personal {
    min-height: 32px;
    margin-bottom: 0;
  }
  .account-menu :global(.dropdown) {
    justify-self: start;
    margin-left: 29px;
  }
  .slim .profile {
    flex-direction: column;
    gap: 4px;
  }
  .slim .account-menu {
    flex: none;
    justify-items: center;
  }
  .slim .personal {
    justify-content: center;
    align-items: center;
    gap: 0;
    width: 42px;
    padding: 0;
    margin: 0;
  }
  .slim .account-menu :global(.dropdown) {
    margin: 0;
    justify-self: center;
  }
  .find {
    display: flex;
    align-items: center;
    gap: 10px;
    margin: 16px 15px 0;
    padding: 0 9px;
    height: 35px;
    flex-shrink: 0;
    font-size: 13px;
    color: var(--muted);
    border: 1px solid var(--border);
    background: var(--panel);
    border-radius: var(--radius);
  }
  .find:hover {
    border-color: var(--primary);
    color: var(--primary);
  }
  .find kbd {
    margin-left: auto;
    font: 11px Plex;
    letter-spacing: -0.03em;
    color: var(--muted);
  }
  .slim .find {
    margin-inline: 12px;
    justify-content: center;
  }
  @media (max-height: 830px) {
    .find {
      margin-top: 10px;
    }
  }
  @media (max-width: 960px) {
    .find {
      height: 42px;
    }
  }

  .guide-link {
    display: flex;
    align-items: center;
    gap: 12px;
    flex-shrink: 0;
    color: var(--muted);
    font-size: 13px;
    font-weight: 500;
    padding: 11px 26px;
  }
  .guide-link:hover {
    color: var(--primary);
    background: var(--tint);
  }
  .guide-link:focus-visible {
    outline-offset: -3px;
  }
  .slim .guide-link {
    justify-content: center;
    padding-inline: 0;
  }
  @media (max-width: 1140px) {
    .guide-link {
      padding-inline: 20px;
    }
  }
</style>
