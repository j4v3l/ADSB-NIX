<script lang="ts">
  import { CircleCheck, Info, TriangleAlert, X } from '@lucide/svelte';
  import { getFeedback } from './feedback.svelte';
  let { open }: { open: () => void } = $props();
  const feedback = getFeedback();
  const icons = { success: CircleCheck, info: Info, error: TriangleAlert };

  function expire(id: number, duration: number) {
    return (node: HTMLElement) => {
      let remaining = duration,
        started = 0;
      let timer: ReturnType<typeof setTimeout> | undefined;
      function pause() {
        if (!timer) return;
        clearTimeout(timer);
        timer = undefined;
        remaining = Math.max(750, remaining - (performance.now() - started));
        node.removeAttribute('data-running');
        node.style.setProperty('--progress', String(remaining / duration));
      }
      function resume() {
        if (document.hidden || node.matches(':hover, :focus-within')) return pause();
        if (timer) return;
        node.style.setProperty('--duration', remaining + 'ms');
        node.setAttribute('data-running', '');
        started = performance.now();
        timer = setTimeout(() => feedback.dismiss(id), remaining);
      }
      resume();
      node.addEventListener('pointerenter', pause);
      node.addEventListener('pointerleave', resume);
      node.addEventListener('focusin', pause);
      node.addEventListener('focusout', resume);
      document.addEventListener('visibilitychange', resume);
      return () => {
        pause();
        node.removeEventListener('pointerenter', pause);
        node.removeEventListener('pointerleave', resume);
        node.removeEventListener('focusin', pause);
        node.removeEventListener('focusout', resume);
        document.removeEventListener('visibilitychange', resume);
      };
    };
  }
</script>

<div class="toasts" role="region" aria-label="Notifications">
  {#each feedback.visible as n (n.id)}
    {const Icon = $derived(icons[n.tone])}
    <div class={'toast ' + n.tone} {@attach expire(n.id, n.tone === 'error' ? 9000 : 4500)}>
      <Icon size={17} />
      <span role={n.tone === 'error' ? 'alert' : 'status'}>
        <button class="message" aria-haspopup="dialog" title="Open recent notices" onclick={open}>
          {n.text}
        </button>
      </span>
      <button
        class="icon"
        title="Dismiss pop-up and keep in recent notices"
        aria-label="Dismiss notification"
        onclick={() => feedback.dismiss(n.id)}
      >
        <X size={16} />
      </button>
    </div>
  {/each}
</div>

<style>
  .toasts {
    --offset: max(var(--edge), calc((100% - var(--nav) - var(--content)) / 2 + var(--edge)));
    position: fixed;
    right: var(--offset);
    bottom: calc(24px + env(safe-area-inset-bottom));
    z-index: 6;
    width: min(355px, 100% - 2 * var(--edge));
    display: grid;
    justify-items: end;
    gap: 10px;
    pointer-events: none;
  }
  :global(.workspace:has(.footer)) .toasts {
    bottom: calc(82px + env(safe-area-inset-bottom));
  }
  .toast {
    position: relative;
    overflow: hidden;
    --tone: var(--primary);
    pointer-events: auto;
    background: var(--panel);
    color: var(--ink);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 10px 8px 10px 16px;
    display: grid;
    align-items: center;
    grid-template-columns: auto minmax(0, 1fr) auto;
    gap: 10px;
    font-size: 13px;
    font-weight: 510;
    overflow-wrap: anywhere;
    box-shadow: 0 5px 24px light-dark(#122c2321, #03090866);
  }
  .message {
    display: -webkit-box;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 4;
    line-clamp: 4;
    overflow: hidden;
    text-align: left;
    min-height: 30px;
    width: 100%;
  }
  .message:hover {
    color: var(--primary);
  }
  .success {
    --tone: var(--healthy);
  }
  .error {
    --tone: var(--amber);
  }
  .toast > :global(svg) {
    color: var(--tone);
  }
  @media (prefers-reduced-motion: no-preference) {
    .toast::after {
      content: '';
      position: absolute;
      inset: auto 0 0;
      height: 2px;
      pointer-events: none;
      background: var(--tone);
      opacity: 0.65;
      transform-origin: left;
      transform: scaleX(var(--progress, 1));
    }
    .toast:global([data-running])::after {
      animation: countdown var(--duration) linear forwards;
    }
    .toast {
      animation: arrive 160ms ease-out;
    }
  }
  @keyframes countdown {
    to {
      transform: scaleX(0);
    }
  }
  @keyframes arrive {
    from {
      transform: translateY(5px);
      opacity: 0;
    }
  }
  @media (max-width: 730px) {
    .toasts {
      bottom: calc(14px + env(safe-area-inset-bottom));
      width: calc(100% - 2 * var(--edge));
      justify-items: stretch;
    }
    .toast {
      padding-block: 6px;
    }
  }
</style>
