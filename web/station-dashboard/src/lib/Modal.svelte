<script lang="ts">
  import { enableKeyboardScrolling } from './scroll';
  import { type Snippet } from 'svelte';
  import { X } from '@lucide/svelte';
  let {
    title,
    context,
    close,
    children,
    toolbar,
    footer,
    wide = false,
    guided = false,
    search = false,
    busy = false,
    drawer = false,
    fullscreen = false,
  }: {
    title: string;
    context?: string;
    close: () => void;
    children: Snippet;
    toolbar?: Snippet;
    footer?: Snippet;
    wide?: boolean;
    guided?: boolean;
    search?: boolean;
    busy?: boolean;
    drawer?: boolean;
    fullscreen?: boolean;
  } = $props();
  const id = $props.id();
  let heading = $state<HTMLHeadingElement>();
  let body = $state<HTMLDivElement>();
  let lastTitle = '';
  $effect(() => {
    if (!guided || !body || !heading) return;
    if (lastTitle && lastTitle !== title) {
      body.scrollTop = 0;
      heading.focus({ preventScroll: true });
    }
    lastTitle = title;
  });
  function mount(node: HTMLDialogElement) {
    const opener = document.activeElement;
    node.showModal();
    node.querySelector<HTMLElement>('[data-initial]')?.focus({ preventScroll: true });
    return () => {
      node.close();
      if (opener instanceof HTMLElement && opener.isConnected)
        opener.focus({ preventScroll: true });
    };
  }
  let outside = false;
  function backdrop(event: PointerEvent) {
    const target = event.currentTarget as HTMLDialogElement;
    if (event.target !== target) return false;
    const bounds = target.getBoundingClientRect();
    return (
      event.clientX < bounds.left ||
      event.clientX > bounds.right ||
      event.clientY < bounds.top ||
      event.clientY > bounds.bottom
    );
  }
</script>

<dialog
  {@attach mount}
  class={{ modal: true, wide, drawer, guided, search, fullscreen }}
  aria-labelledby={id}
  oncancel={(e) => {
    e.preventDefault();
    if (!busy) close();
  }}
  onpointerdown={(e) => (outside = backdrop(e))}
  onpointerup={(e) => {
    if (outside && backdrop(e) && !busy) close();
    outside = false;
  }}
>
  {#if drawer || fullscreen}
    <span {id} class="sr-only">{title}</span>
    {@render children()}
  {:else}
    <div class="modal-heading">
      <div>
        {#if context}<small>{context}</small>{/if}
        <h2 {id} bind:this={heading} tabindex="-1">{title}</h2>
      </div>
      <button class="icon" type="button" aria-label="Close dialog" disabled={busy} onclick={close}>
        <X size={18} />
      </button>
    </div>
    {#if toolbar}<div class="modal-tools">{@render toolbar()}</div>{/if}
    <div
      class="modal-body"
      bind:this={body}
      {@attach enableKeyboardScrolling}
      role="region"
      aria-label="Dialog content"
    >
      <div class="modal-content">{@render children()}</div>
    </div>
    {#if footer}<div class="modal-actions">{@render footer()}</div>{/if}
  {/if}
</dialog>

<style>
  :global(html:has(dialog[open])) {
    overflow: hidden;
    overscroll-behavior: none;
  }
  dialog {
    --inset: 24px;
    margin: auto;
    padding: 0;
    width: min(464px, calc(100vw - 32px));
    max-width: none;
    max-height: calc(100dvh - 40px);
    overflow: hidden;
    color: var(--ink);
    background: var(--panel);
    box-shadow: 0 20px 75px #07120e42;
    border: 1px solid var(--border);
    border-radius: var(--radius);
    overflow-wrap: anywhere;
  }
  dialog[open] {
    display: flex;
    flex-direction: column;
  }
  @media (prefers-reduced-motion: no-preference) {
    /* Keep the action buttons in their final position from the first frame. */
    dialog[open],
    dialog::backdrop {
      animation: modal-in 150ms ease-out;
    }
    dialog.drawer[open] {
      animation: drawer-in 200ms ease-out;
    }
  }
  @keyframes modal-in {
    from {
      opacity: 0;
    }
  }
  @keyframes drawer-in {
    from {
      transform: translateX(-100%);
    }
  }
  dialog::backdrop {
    background: #0a161397;
  }
  /* Growing search results must not move the input under the pointer. */
  dialog.search {
    --top: clamp(12px, calc((100dvh - 555px) / 2), 18dvh);
    margin: var(--top) auto auto;
    max-height: calc(100dvh - var(--top) - 12px);
    width: min(528px, calc(100vw - 28px));
  }
  dialog.wide {
    width: min(700px, calc(100vw - 32px));
  }
  dialog.fullscreen {
    width: 100%;
    height: 100dvh;
    max-height: 100dvh;
    border: 0;
    border-radius: 0;
    overflow: auto;
    overscroll-behavior: contain;
  }
  dialog.drawer {
    width: min(286px, calc(100vw - 48px));
    height: 100dvh;
    max-height: 100dvh;
    margin: 0 auto 0 0;
    border: none;
    border-radius: 0;
    background: var(--rail);
  }
  .modal-heading,
  .modal-actions {
    display: flex;
    gap: 12px;
    align-items: center;
    flex-shrink: 0;
  }
  .modal-heading {
    justify-content: space-between;
    padding: 20px var(--inset);
    border-bottom: 1px solid var(--border);
  }
  .modal-heading small {
    display: flex;
    align-items: center;
    gap: 7px;
    font: 11px Plex;
    letter-spacing: 0.07em;
    text-transform: uppercase;
    margin-bottom: 6px;
  }
  .modal-heading > div {
    min-width: 0;
  }
  .modal-heading small {
    overflow-wrap: anywhere;
  }
  .modal-heading small::before {
    content: '';
    flex-shrink: 0;
    width: 10px;
    height: 2px;
    background: var(--accent);
  }
  .modal-heading h2 {
    font-size: 21px;
  }
  .modal-heading .icon {
    flex-shrink: 0;
    margin-right: -6px;
  }
  .modal-tools {
    padding: 16px var(--inset) 12px;
  }
  .modal-body {
    padding: 20px var(--inset);
    overflow: auto;
    overscroll-behavior: contain;
    scrollbar-width: thin;
    min-height: 0;
  }
  .modal-body:focus-visible {
    outline-offset: -3px;
  }
  .modal-content {
    display: flex;
    flex-direction: column;
    gap: 16px;
  }
  .modal-tools:empty {
    display: none;
  }
  .modal-heading h2:focus {
    outline: none;
  }
  .modal-tools:not(:empty) + .modal-body {
    padding-top: 0;
  }
  .modal-body :global(p) {
    font-size: 14px;
    line-height: 1.6;
  }
  .modal-actions {
    padding: 16px var(--inset);
    gap: 10px;
    border-top: 1px solid var(--border);
    justify-content: flex-end;
    flex-wrap: wrap;
  }
  .modal-actions :global(button) {
    align-self: center;
  }
  @media (max-width: 520px), (max-height: 480px) {
    dialog {
      --inset: 16px;
      max-height: calc(100dvh - 20px);
    }
    .modal-heading,
    .modal-body {
      padding-block: 16px;
    }
    .modal-actions {
      padding-block: 12px;
    }
    .modal-heading h2 {
      font-size: 19px;
    }
  }
  @media (max-height: 440px) {
    .modal-heading small {
      display: none;
    }
    .modal-heading,
    .modal-tools,
    .modal-actions {
      padding-block: 8px;
    }
  }
</style>
