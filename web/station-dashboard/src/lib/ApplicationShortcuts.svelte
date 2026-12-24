<script lang="ts">
  import { ArrowUpRight, ChevronRight } from '@lucide/svelte';
  import type { Snippet } from 'svelte';
  import { applications } from './applications';
  import type { Snapshot } from './model';
  import ServiceIcon from './ServiceIcon.svelte';

  let {
    snapshot,
    services,
    go,
    children,
  }: {
    snapshot: Snapshot;
    services: string[];
    go: (page: string) => void;
    children?: Snippet;
  } = $props();
  const links = $derived(
    snapshot.mode === 'project'
      ? []
      : applications(snapshot).filter((app) => services.includes(app.service)),
  );
</script>

{#if links.length || children}
  <div class="shortcuts">
    {#each links as { label, href, service } (service)}
      {#snippet identity()}
        <ServiceIcon name={service} size={16} />{label}
      {/snippet}
      {#if snapshot.mode === 'live'}
        <a class="link" target="_blank" rel="noopener noreferrer" {href}>
          {@render identity()}
          <ArrowUpRight size={14} />
        </a>
      {:else}
        <button class="link" onclick={() => go('Applications')}>
          {@render identity()}
          <ChevronRight size={14} />
        </button>
      {/if}
    {/each}
    {@render children?.()}
  </div>
{/if}

<style>
  .shortcuts {
    display: flex;
    flex-wrap: wrap;
    gap: 10px 24px;
  }
  .shortcuts :global(.link) {
    font-size: 13px;
    min-height: 32px;
    gap: 6px;
    justify-content: flex-start;
  }
  @media (max-width: 730px) {
    .shortcuts {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 4px 12px;
    }
  }
</style>
