<script lang="ts">
  import {
    ArrowRight,
    Check,
    ChevronDown,
    Play,
    Hammer,
    Save,
    Send,
    Undo2,
    Clock3,
    LoaderCircle,
    TriangleAlert,
  } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import ChangeList from './ChangeList.svelte';
  import { remaining, titles, type DeploymentAction, type Review } from './deployment';
  import { secrets, type SettingDiff, type Snapshot, type Job } from './model';

  let {
    snapshot,
    view,
    job,
    diff,
    replacements,
    missing,
    problem,
    busy,
    error,
    offline,
    now,
    close,
    discard,
    review,
    submit,
    act,
    go,
    reconnect,
  }: {
    snapshot: Snapshot;
    view: Review;
    job?: Job;
    diff: SettingDiff;
    replacements: string[];
    missing: string[];
    problem: string;
    busy: boolean;
    error: string;
    offline: boolean;
    now: number;
    close: () => void;
    discard: () => void;
    review: () => void;
    submit: () => void;
    act: (op: DeploymentAction) => void;
    go: (page: string, keys?: string[]) => void;
    reconnect: () => void;
  } = $props();

  const admin = $derived(snapshot.user?.role === 'Admin');
  const demo = $derived(snapshot.mode === 'demo');
  const project = $derived(snapshot.mode === 'project');
  const deploy = $derived(admin && !project);
  const stage = $derived(view === 'job' ? job?.stage || 'waiting' : view);
  const reviewing = $derived(stage === 'review' || stage === 'restore');
  const working = $derived(
    ['waiting', 'building', 'activating', 'confirming', 'reverting'].includes(stage),
  );
  const step = $derived(
    reviewing
      ? 0
      : stage === 'ready' || stage === 'activating'
        ? 2
        : stage === 'testing' || stage === 'confirming'
          ? 3
          : 1,
  );
  const count = $derived(Object.keys(diff).length + replacements.length);
  const needsKeys = $derived(admin && !demo && missing.length > 0);
  const expired = $derived(!!job?.deadline && now >= job.deadline);
  let confirmStage = $state('');
  const cancelling = $derived(stage === confirmStage);
  const cancelLabel = $derived(
    stage === 'review' ? 'Discard changes' : stage === 'testing' ? 'Roll back' : 'Discard build',
  );
  const title = $derived(
    cancelling
      ? cancelLabel + '?'
      : stage === 'review'
        ? 'Review changes'
        : stage === 'restore'
          ? 'Restore previous configuration'
          : job?.outcome === 'expired'
            ? 'Test timed out'
            : titles[stage] || 'Checking deployment',
  );
  const action = $derived(
    !admin ? 'Submit proposal' : project ? 'Save project' : 'Build configuration',
  );

  function dismiss() {
    if (cancelling) confirmStage = '';
    else close();
  }
</script>

<Modal
  wide
  guided
  {title}
  {busy}
  close={dismiss}
  context={(demo ? 'Demo' : project ? 'Local project' : 'Station') + ' · ' + snapshot.settings.name}
>
  {#snippet toolbar()}
    {#if deploy && !['failed', 'reverting'].includes(stage)}
      <ol aria-label="Deployment progress">
        {#each ['Review', 'Build', 'Test', 'Confirm'] as name, i}
          <li
            class={{ past: i < step, current: i === step }}
            aria-current={i === step ? 'step' : undefined}
          >
            <span>
              {#if i < step}<Check size={15} strokeWidth={2.25} /><span class="sr-only">
                  Complete
                </span>{:else}{i + 1}{/if}
            </span>
            {name}
          </li>
        {/each}
      </ol>
    {/if}
  {/snippet}
  {#if cancelling}
    <p>
      {stage === 'review'
        ? 'All unsaved settings and credential replacements in this tab will be lost.'
        : stage === 'testing'
          ? 'Restore the last confirmed configuration now. Affected services may restart.'
          : 'Discard this build. Your current configuration will keep running.'}
    </p>
  {:else if stage === 'review'}
    <div class="intro">
      <b>{count} {count === 1 ? 'change' : 'changes'}</b>
      <p>
        {demo
          ? 'This is a simulation. No station will be changed.'
          : !admin
            ? 'An administrator will review this proposal before applying it.'
            : project
              ? 'Save to this checkout. Deploy separately to update the running station.'
              : 'Build and check the configuration first. Your station keeps running until you start the test.'}
      </p>
    </div>
    {#if problem}<p class="bad" role="alert">{problem}</p>{/if}
    {#if needsKeys}
      <div class="issue">
        <p>Required for deployment · {missing.map((k) => secrets[k]).join(', ')}</p>
        <button class="link" onclick={() => go('Secrets', missing)}>
          Review missing credentials <ArrowRight size={14} />
        </button>
      </div>
    {/if}
    <ChangeList {diff} names={replacements} />
  {:else if stage === 'restore'}
    <p>
      Build the previous settings and encrypted credentials for review. The current configuration
      stays active until you start a test.
    </p>
  {:else if stage === 'failed'}
    <div class="issue" role="alert">
      <p>{job?.message || 'The station could not finish this deployment.'}</p>
    </div>
    {#if count}
      <p>Your draft is still in this tab. Review it or close this dialog to edit your settings.</p>
    {/if}
  {:else if working}
    <div class="working" role="status">
      <LoaderCircle size={24} />
      <div>
        <b>{stage === 'waiting' ? 'Waiting for station status' : titles[stage]}</b>
        <p>{job?.message || 'Waiting for the station to respond.'}</p>
      </div>
    </div>
    <small>You can close this dialog and follow progress from the bar below.</small>
  {:else if stage === 'ready'}
    <div class="intro">
      <b>Build passed</b>
      <p>
        {demo
          ? 'Try these settings in a simulated five-minute test.'
          : 'Start a five-minute test on the station. Affected services may restart. If you lose access or leave the test unconfirmed, the station will try to restore the previous configuration.'}
      </p>
    </div>
  {:else if stage === 'testing'}
    <div class="intro">
      <b>{demo ? 'Simulated checks passed' : 'Station checks passed'}</b>
      <p>
        Check the receiver, map and feeds. Confirm to make these changes permanent, or roll back to
        the previous configuration.
      </p>
    </div>
  {/if}
  {#if job?.deadline && ['activating', 'testing'].includes(stage)}
    <div class={{ clock: true, urgent: job.deadline - now < 60000 }}>
      <Clock3 size={17} /><span>{expired ? 'Waiting for rollback' : 'Automatic rollback in'}</span>
      <b role="timer">{remaining(job, now)}</b>
    </div>
  {/if}
  {#if !reviewing && !cancelling && job?.modified?.length}
    <details open={stage === 'failed'}>
      <summary>Configuration changes ({job.modified.length}) <ChevronDown size={15} /></summary>
      <ChangeList
        diff={job.diff || {}}
        names={job.modified}
        testing={stage === 'testing' || stage === 'confirming'}
      />
    </details>
  {/if}
  {#if !reviewing && !cancelling && job?.units?.length}
    <details>
      <summary>Affected services ({job.units.length}) <ChevronDown size={15} /></summary>
      {#each job.units as unit}<code>{unit}</code>{/each}
    </details>
  {/if}

  {#snippet footer()}
    {#if offline}
      <div class="problem" role="alert">
        <TriangleAlert size={16} /><span>Connection lost. Retrying…</span>
        <button class="link" disabled={busy} onclick={reconnect}>Retry now</button>
      </div>
    {:else if error}
      <div class="problem" role="alert"><TriangleAlert size={16} /><span>{error}</span></div>
    {/if}
    <div class="buttons">
      {#if cancelling}
        <button class="secondary" disabled={busy} onclick={() => (confirmStage = '')}>Back</button>
        <button
          class="primary danger"
          disabled={busy || (!reviewing && offline)}
          onclick={() => (stage === 'review' ? discard() : act('cancel'))}
        >
          {cancelLabel}
        </button>
      {:else if reviewing}
        {#if stage === 'review'}
          <button class="link destructive" disabled={busy} onclick={() => (confirmStage = stage)}>
            Discard draft
          </button>
        {:else}
          <button class="secondary" disabled={busy} onclick={close}>Cancel</button>
        {/if}
        <button
          class="primary"
          disabled={busy ||
            offline ||
            !!problem ||
            (stage === 'review' && (!count || (needsKeys && !project)))}
          onclick={() => (stage === 'restore' ? act('undo') : submit())}
        >
          {#if busy}<LoaderCircle size={15} />{:else if stage === 'restore'}<Undo2 size={15} />
          {:else if !admin}<Send size={15} />{:else if project}<Save size={15} />{:else}<Hammer
              size={15}
            />{/if}
          {busy ? 'Submitting…' : stage === 'restore' ? 'Prepare restore' : action}
        </button>
      {:else if admin && (stage === 'ready' || stage === 'testing')}
        <button class="secondary" disabled={busy || offline} onclick={() => (confirmStage = stage)}>
          {stage === 'ready' ? 'Discard build' : 'Roll back now'}
        </button>
        <button
          class="primary"
          disabled={busy || offline || (stage === 'testing' && expired)}
          onclick={() => act(stage === 'ready' ? 'test' : 'confirm')}
        >
          {#if busy}<LoaderCircle size={15} />{:else if stage === 'ready'}<Play
              size={15}
            />{:else}<Check size={16} />{/if}
          {busy ? 'Submitting…' : stage === 'ready' ? 'Start test' : 'Confirm and keep'}
        </button>
      {:else}
        <button class="secondary" disabled={busy} onclick={close}>
          {working ? 'Hide progress' : 'Close'}
        </button>
        {#if stage === 'failed' && count}
          <button class="primary" disabled={busy} onclick={review}>Review draft</button>
        {/if}
      {/if}
    </div>
  {/snippet}
</Modal>

<style>
  ol {
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    margin: 6px 0 8px;
    padding-bottom: 20px;
    border-bottom: 1px solid var(--faint);
  }
  li {
    position: relative;
    display: grid;
    justify-items: center;
    gap: 7px;
    color: var(--muted);
    font-size: 13px;
    font-weight: 520;
  }
  li > span {
    display: grid;
    place-items: center;
    width: 28px;
    height: 28px;
    background: var(--paper);
    border: 1px solid var(--border);
    border-radius: 50%;
    font: 12px Plex;
  }
  li:not(:first-child)::before {
    content: '';
    height: 1px;
    width: calc(100% - 44px);
    top: 14px;
    right: calc(50% + 22px);
    background: var(--border);
    position: absolute;
  }
  li.past,
  li.current {
    color: var(--primary);
    font-weight: 610;
  }
  li.past > span {
    background: var(--tint);
    border-color: transparent;
  }
  li.current > span {
    background: var(--primary);
    color: var(--panel);
    border-color: transparent;
  }
  li.past::before,
  li.current::before {
    background: var(--primary);
  }
  .intro p,
  .working p {
    margin-top: 5px;
  }
  .working,
  .clock,
  .buttons,
  .problem {
    display: flex;
    gap: 12px;
    align-items: center;
  }
  .buttons {
    justify-content: flex-end;
    width: 100%;
    flex-wrap: wrap;
  }
  .working {
    padding: 12px 0;
    gap: 16px;
  }
  .working :global(svg) {
    color: var(--primary);
  }
  @media (prefers-reduced-motion: no-preference) {
    li.current > span,
    li.past :global(svg) {
      animation: milestone 220ms ease-out;
    }
    li.current::before {
      animation: connect 210ms ease-out;
      transform-origin: left;
    }
    summary :global(svg) {
      transition: transform 160ms ease-out;
    }
    .buttons :global(.lucide-loader-circle),
    .working :global(svg) {
      animation: spin 1s linear infinite;
    }
  }
  @keyframes milestone {
    from {
      transform: scale(0.82);
    }
    60% {
      transform: scale(1.08);
    }
  }
  @keyframes connect {
    from {
      transform: scaleX(0);
    }
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .destructive {
    color: var(--amber);
    margin-right: auto;
    padding: 9px 0;
    font-size: 13px;
  }
  .clock {
    padding: 12px 16px;
    font-size: 13px;
    background: var(--tint);
    border-radius: 8px;
    color: var(--primary);
  }
  .clock.urgent {
    color: var(--amber);
    background: color-mix(in srgb, var(--accent) 9%, var(--panel));
  }
  .clock b {
    font: 16px Plex;
    margin-left: auto;
  }
  .problem {
    flex: 1 0 100%;
    font-size: 13px;
    color: var(--amber);
    padding-bottom: 6px;
    max-height: 18dvh;
    overflow: auto;
  }
  .problem span {
    flex: 1;
    min-width: 0;
  }
  details {
    border-top: 1px solid var(--border);
    padding-top: 14px;
  }
  summary {
    display: flex;
    align-items: center;
    justify-content: space-between;
    font-weight: 550;
    font-size: 13px;
    min-height: 26px;
    list-style: none;
  }
  summary::-webkit-details-marker {
    display: none;
  }
  summary:hover {
    color: var(--primary);
  }
  details[open] summary :global(svg) {
    transform: rotate(180deg);
  }
  details[open] summary {
    margin-bottom: 14px;
  }
  details code {
    display: block;
    color: var(--muted);
    margin-top: 4px;
  }
  @media (max-width: 500px) {
    ol {
      padding-bottom: 14px;
      margin: 0 0 4px;
    }
    li {
      font-size: 12px;
      gap: 4px;
    }
    .buttons {
      gap: 8px;
    }
    .buttons button {
      gap: 6px;
      font-size: 12px;
      padding-inline: 10px;
    }
    .buttons .destructive {
      padding-inline: 0;
    }
    .clock {
      gap: 7px;
      padding: 10px;
      font-size: 12px;
    }
  }
  @media (max-width: 379px) {
    .buttons {
      display: grid;
      grid-template-columns: 1fr;
    }
    .buttons .destructive {
      margin: 0;
    }
    .buttons .primary {
      grid-row: 1;
    }
  }
  @media (max-height: 480px) {
    ol {
      padding-bottom: 8px;
      margin: 0;
    }
    li {
      display: flex;
      justify-content: center;
    }
    li:not(:first-child)::before {
      display: none;
    }
    li > span {
      height: 19px;
      width: 19px;
      font-size: 11px;
    }
  }
</style>
