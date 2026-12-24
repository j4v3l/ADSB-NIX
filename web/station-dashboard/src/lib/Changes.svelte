<script lang="ts">
  import {
    ArrowRight,
    ChevronRight,
    Check,
    Download,
    History,
    RotateCcw,
    GitPullRequest,
    GitBranch,
    Files,
    MessageSquareText,
  } from '@lucide/svelte';
  import { tick } from 'svelte';
  import { fieldDestination, type Destination } from './navigation';
  import ServiceIcon, { serviceFor } from './ServiceIcon.svelte';
  import ChangeList from './ChangeList.svelte';
  import {
    changesBetween,
    fields,
    secrets,
    type Proposal,
    type Snapshot,
    type SettingDiff,
  } from './model';
  import { running } from './deployment';

  let {
    snapshot,
    diff,
    replacements,
    missing,
    problem,
    busy,
    offline,
    review,
    discard,
    locate,
    revert,
    restore,
    download,
    load,
    dismiss,
    go,
  }: {
    snapshot: Snapshot;
    diff: SettingDiff;
    replacements: string[];
    missing: string[];
    problem: string;
    busy: boolean;
    offline: boolean;
    review: () => void;
    discard: () => void;
    locate: (item: Destination) => void;
    revert: (key: string) => void;
    restore: () => void;
    download: () => void;
    load: (p: Proposal) => void;
    dismiss: (p: Proposal) => void;
    go: (page: string, keys?: string[]) => void;
  } = $props();

  const admin = $derived(snapshot.user?.role === 'Admin');
  const demo = $derived(snapshot.mode === 'demo');
  const project = $derived(snapshot.mode === 'project');
  const job = $derived(snapshot.job);
  const active = $derived(running(job));
  const count = $derived(Object.keys(diff).length + replacements.length);
  let pending = $state<HTMLElement>();
  async function remove(key: string) {
    const index = Array.from(groups.values()).flat().indexOf(key);
    revert(key);
    await tick();
    if (!pending) return;
    const edits = pending.querySelectorAll<HTMLButtonElement>('.edit');
    const next = edits[Math.min(index, edits.length - 1)] ?? pending.querySelector('h2');
    next?.focus();
  }
  const groups = $derived.by(() => {
    const list = new Map<string, string[]>();
    for (const k of [...Object.keys(diff), ...replacements]) {
      const name = fields[k]?.section || 'Secrets';
      if (!list.has(name)) list.set(name, []);
      list.get(name)!.push(k);
    }
    return list;
  });
</script>

<div class={{ layout: true, sync: admin && !demo }}>
  <div class="stack">
    {#if active}
      <section class="card stack">
        <h2 class="section-title"><GitBranch size={17} />Current deployment</h2>
        <p>
          {admin
            ? 'Resume the deployment to review its status and next steps.'
            : 'An administrator is managing this deployment.'}
        </p>
      </section>
    {/if}
    {#if count || !active}
      <section class="card stack" bind:this={pending}>
        <h2 tabindex="-1" class="section-title">
          <GitPullRequest size={17} />Pending changes · {count}
        </h2>
        {#if count}
          {#each Array.from(groups) as [name, keys] (name)}
            <div class="group">
              <b>{name}</b>
              <ul>
                {#each keys as key (key)}
                  {const field = $derived(fieldDestination(key))}
                  {const service = $derived(serviceFor(key))}
                  {const label = $derived(
                    key === 'ppm' || key === 'uatPpm'
                      ? fields[key].group + ' · ' + fields[key].label
                      : (fields[key]?.label ?? secrets[key]),
                  )}
                  <li>
                    {#if field}
                      <button
                        class="edit"
                        aria-label={'Edit ' + label}
                        onclick={() => locate(field)}
                      >
                        {#if service}<ServiceIcon name={service} size={15} />{/if}
                        {label}<ChevronRight size={14} />
                      </button>
                    {:else}<span>{label}</span>{/if}
                    <button
                      class="icon"
                      disabled={busy}
                      title="Remove this edit from the draft"
                      aria-label={'Revert ' + label}
                      onclick={() => remove(key)}
                    >
                      <RotateCcw size={15} />
                    </button>
                  </li>
                {/each}
              </ul>
            </div>
          {/each}
          {#if problem}<p class="bad">{problem}</p>{/if}
        {:else}
          <div class="clean">
            <Check size={20} />
            <div>
              <b>No unsaved changes</b>
              <p>Edit any setting to start a draft in this tab.</p>
            </div>
          </div>
        {/if}
        {#if admin && missing.length}
          <div class="issue">
            <p>Required for deployment · {missing.map((k) => secrets[k]).join(', ')}</p>
            <button class="link" onclick={() => go('Secrets', missing)}>
              Review missing credentials <ChevronRight size={14} />
            </button>
          </div>
        {/if}
        {#if count}
          <div class="inline actions">
            <button
              class="primary"
              disabled={busy || active}
              onclick={review}
              aria-haspopup="dialog"
            >
              Review changes <ArrowRight size={15} />
            </button>
            <button class="secondary" disabled={busy} onclick={discard}>
              <RotateCcw size={15} />Discard draft
            </button>
          </div>
        {/if}
      </section>
    {/if}
    {#each snapshot.proposals as p (p.id)}
      {const outdated = $derived(p.revision !== snapshot.revision)}
      <section class="card stack">
        <div class="row">
          <h2 class="section-title"><MessageSquareText size={17} />Proposal #{p.id} · {p.name}</h2>
        </div>
        {#if outdated}<p class="bad">Outdated. Request a new proposal.</p>{/if}
        <ChangeList diff={changesBetween(snapshot.settings, p.settings)} />
        {#if admin}
          <div class="inline">
            <button
              class="primary"
              disabled={outdated || !!count || active || busy || offline}
              onclick={() => load(p)}
            >
              Load for review
            </button>
            <button class="secondary" disabled={busy || offline} onclick={() => dismiss(p)}>
              Close proposal
            </button>
          </div>
        {/if}
      </section>
    {/each}
    {#if admin && demo && job.undo && !count && !active}
      <button class="link" onclick={restore}>
        <RotateCcw size={14} />Restore previous configuration
      </button>
    {/if}
  </div>
  {#if admin && !demo}
    <section class="card stack sync-panel">
      <h2 class="section-title">
        <Files size={17} />{project ? 'Project export' : 'Station configuration'}
      </h2>
      {#if !project && job.outcome === 'confirmed'}
        <p>
          Changes confirmed. Export the updated profile and encrypted credentials to sync your
          workstation.
        </p>
      {:else}
        <p>Download the saved profile and encrypted credentials. Your draft stays in this tab.</p>
      {/if}
      <button class="secondary" disabled={active || busy || offline} onclick={download}>
        <Download size={15} />Export configuration
      </button>
      {#if !project}
        <details>
          <summary>Sync with your workstation</summary>
          <p>Before deploying again, import the downloaded file in the matching checkout.</p>
          <code>just dashboard-import FILE</code>
        </details>
      {/if}
      {#if job.undo}
        <button
          class="link restore"
          disabled={active || busy || offline || !!count}
          onclick={restore}
        >
          <History size={14} />Restore previous configuration
        </button>
      {/if}
    </section>
  {/if}
</div>

<style>
  .layout.sync {
    display: grid;
    grid-template-columns: minmax(0, 1.6fr) minmax(295px, 1fr);
    gap: var(--gap);
    align-items: start;
  }
  .group {
    display: grid;
    grid-template-columns: minmax(105px, 0.58fr) minmax(0, 1.42fr);
    gap: 8px 16px;
    padding-top: 14px;
    border-top: 1px solid var(--faint);
    font-size: 13px;
  }
  .group b {
    padding-block: 8px;
  }
  .group li,
  .edit {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .group li {
    justify-content: space-between;
  }
  .group li + li {
    border-top: 1px solid var(--faint);
  }
  .edit {
    color: var(--muted);
    text-align: left;
    min-height: 36px;
  }
  .edit:hover {
    color: var(--primary);
  }
  .edit :global(.lucide-chevron-right) {
    color: var(--muted);
  }
  .group .icon:hover {
    color: var(--amber);
  }
  @media (prefers-reduced-motion: no-preference) {
    .edit :global(.lucide-chevron-right) {
      transition: translate 150ms ease;
    }
    .edit:hover :global(.lucide-chevron-right) {
      translate: 2px 0;
    }
  }
  .actions {
    padding-top: 6px;
  }
  .clean {
    display: flex;
    align-items: flex-start;
    gap: 12px;
    border-top: 1px solid var(--faint);
    padding-block: 18px 6px;
  }
  .clean p {
    margin-top: 4px;
  }
  .clean :global(svg) {
    color: var(--primary);
  }
  .link {
    color: var(--primary);
    font-size: 13px;
    gap: 7px;
  }
  .sync-panel details {
    border-top: 1px solid var(--faint);
    padding-top: 14px;
  }
  .sync-panel summary {
    font-size: 13px;
    font-weight: 550;
  }
  .sync-panel details p {
    margin-block: 9px;
  }
  .restore {
    margin-top: 4px;
  }
  @media (max-width: 1000px) {
    .layout.sync {
      grid-template-columns: minmax(0, 1fr);
    }
  }
  @media (max-width: 540px) {
    .group {
      grid-template-columns: minmax(0, 1fr);
      gap: 3px;
    }
  }
</style>
