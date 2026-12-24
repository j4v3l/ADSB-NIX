<script lang="ts">
  import { ArrowRight, LockKeyhole } from '@lucide/svelte';
  import { fields, secrets, type SettingDiff, type Settings } from './model';
  let {
    diff,
    names = [],
    testing = false,
  }: { diff: SettingDiff; names?: string[]; testing?: boolean } = $props();
  const other = $derived(names.filter((k) => !Object.hasOwn(diff, k)));
  const beforeLabel = $derived(testing ? 'Previous' : 'Current');
  const afterLabel = $derived(testing ? 'In test' : 'Proposed');
  function value(v: Settings[string]) {
    if (typeof v === 'boolean') return v ? 'On' : 'Off';
    return v == null || v === '' ? 'Empty' : String(v);
  }
</script>

<div class="changes-list">
  {#if Object.keys(diff).length}
    <div class="labels" aria-hidden="true">
      <span>Setting</span><span>{beforeLabel}</span><span></span><span>{afterLabel}</span>
    </div>
  {/if}
  {#each Object.entries(diff) as [key, [before, after]] (key)}
    <div class="difference">
      <div class="name">
        <b>{fields[key]?.label ?? key}</b><small>{fields[key]?.section}</small>
      </div>
      <div class="before"><span class="sr-only">{beforeLabel} </span>{value(before)}</div>
      <ArrowRight size={14} />
      <div class="after"><span class="sr-only">{afterLabel} </span>{value(after)}</div>
    </div>
  {/each}
  {#each other as key (key)}
    <div class="difference">
      <div class="name"><b>{secrets[key] || fields[key]?.label || key}</b></div>
      <span class="private">
        {#if fields[key]}Setting changed{:else}<LockKeyhole size={13} />Replace · hidden{/if}
      </span>
    </div>
  {/each}
</div>

<style>
  .changes-list {
    container-type: inline-size;
  }
  .labels,
  .difference {
    display: grid;
    grid-template-columns: minmax(0, 1.25fr) minmax(0, 1fr) 14px minmax(0, 1fr);
    align-items: center;
    gap: 8px 16px;
  }
  .labels {
    color: var(--muted);
    font-size: 12px;
    padding-bottom: 10px;
  }
  .difference {
    border-top: 1px solid var(--faint);
    padding-block: 13px;
    overflow-wrap: anywhere;
    font-size: 13px;
  }
  .difference:first-child {
    border-top: none;
    padding-top: 0;
  }
  .difference:last-child {
    padding-bottom: 0;
  }
  .name small {
    margin-top: 2px;
  }
  .before,
  .after {
    font: 12.5px/1.5 Plex;
  }
  .before,
  .difference > :global(svg) {
    color: var(--muted);
  }
  .after {
    color: var(--primary);
  }
  .private {
    grid-column: 2/-1;
    display: flex;
    align-items: center;
    gap: 6px;
    color: var(--muted);
  }
  @container (max-width: 460px) {
    .labels {
      display: none;
    }
    .difference {
      grid-template-columns: minmax(0, 1fr) 14px minmax(0, 1fr);
      column-gap: 10px;
    }
    .labels + .difference {
      border-top: 0;
      padding-top: 0;
    }
    .name,
    .private {
      grid-column: 1/-1;
    }
    .name {
      display: flex;
      justify-content: space-between;
      gap: 8px;
      align-items: baseline;
    }
    .name small {
      margin-top: 0;
    }
  }
</style>
