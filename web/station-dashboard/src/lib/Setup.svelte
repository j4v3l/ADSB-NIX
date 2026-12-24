<script lang="ts">
  import {
    ChevronRight,
    Compass,
    GitPullRequest,
    KeyRound,
    Radio,
    RadioTower,
    Server,
    ListChecks,
    CircleHelp,
    FolderPlus,
  } from '@lucide/svelte';
  import { secrets, type Snapshot } from './model';
  import { setupStatus } from './setup';
  let {
    snapshot,
    count,
    guide,
    create,
    go,
  }: {
    snapshot: Snapshot;
    count: number;
    guide: () => void;
    create: () => void;
    go: (page: string, keys?: string[]) => void;
  } = $props();
  const project = $derived(snapshot.mode === 'project');
  const saved = $derived(setupStatus(snapshot));
  const items = $derived([
    ...(project
      ? [
          {
            icon: Server,
            title: 'Hardware profile',
            page: 'Receiver',
            detail: 'Generate hardware-configuration.nix on the target machine before installing.',
            warning: !snapshot.hardware,
            status: snapshot.hardware ? 'Present · ' + snapshot.arch : 'File missing',
          },
        ]
      : []),
    {
      icon: RadioTower,
      title: 'Identify receivers',
      page: 'Receiver',
      detail: 'Assign the 1090 MHz radio by serial number. Use a second radio for 978 MHz UAT.',
      warning: saved.missingRadio,
      status: saved.radios,
    },
    {
      icon: Compass,
      title: 'Locate the antenna',
      page: 'Location',
      detail: 'Enter coordinates or use a USB GPS fix. Save antenna altitude in meters.',
      warning: saved.missingPosition,
      status: saved.position,
    },
    {
      icon: Radio,
      title: 'Connect networks',
      page: 'Feeders',
      detail: 'Choose which networks to feed, or keep sharing off.',
      warning: false,
      status: saved.networks,
    },
    {
      icon: KeyRound,
      title: 'Protect credentials',
      page: 'Secrets',
      detail: !snapshot.keyReady
        ? 'Install SOPS and restore the matching age key.'
        : saved.missing.length
          ? 'Still needed · ' + saved.missing.map((k) => secrets[k]).join(', ')
          : 'Replace a saved value only when you need to change it.',
      warning: !snapshot.keyReady || !!saved.missing.length,
      status: saved.credentials,
    },
    {
      icon: GitPullRequest,
      title: 'Review and deploy',
      page: 'Changes',
      detail: project
        ? 'Save the project and deploy with Colmena. Trust the local certificate before pairing.'
        : 'Build a test configuration. Check reception and confirm within five minutes to keep it.',
      warning: false,
      status: count
        ? count + ' pending ' + (count === 1 ? 'change' : 'changes')
        : 'No pending changes',
    },
  ]);
</script>

<section class="card stack">
  <div class="row top">
    <div>
      <h2 class="section-title">
        <ListChecks size={17} />{project ? 'First installation' : 'Station checklist'}
      </h2>
      <p>Showing saved settings. Review pending edits in Changes.</p>
    </div>
    <button class="secondary" aria-haspopup="dialog" onclick={guide}>
      <CircleHelp size={15} />Open station guide
    </button>
  </div>
  <div>
    {#each items as { icon: Icon, title, detail, status, page, warning }}
      <button
        class="entry"
        onclick={() =>
          go(page, page === 'Secrets' && saved.missing.length ? saved.missing : undefined)}
      >
        <Icon size={18} strokeWidth={1.7} />
        <span><b>{title}</b><small>{detail}</small></span>
        <span class={{ value: true, bad: warning }}>{status}</span>
        <ChevronRight size={16} />
      </button>
    {/each}
  </div>
</section>
{#if project}
  <section class="card row project">
    <p>
      {snapshot.community
        ? 'Independent community profile.'
        : 'You are editing the existing station. Create an independent station to start with fresh keys and sharing off.'}
    </p>
    <button class="secondary" aria-haspopup="dialog" onclick={create}>
      <FolderPlus size={16} />Create an independent station
    </button>
  </section>
{/if}

<style>
  .top,
  .project {
    flex-wrap: wrap;
  }
  .entry {
    display: grid;
    grid-template-columns: 20px minmax(0, 1fr) minmax(155px, auto) 16px;
    align-items: center;
    width: 100%;
    text-align: left;
    gap: 16px;
    border-top: 1px solid var(--border);
    padding-block: 18px;
  }
  .entry:last-child {
    padding-bottom: 4px;
  }
  .entry :global(svg) {
    color: var(--muted);
  }
  .value.bad {
    color: var(--amber);
  }
  .value {
    text-align: right;
    font: 12px/1.5 Plex;
    color: var(--primary);
  }
  small {
    margin-top: 3px;
    max-width: 68ch;
  }
  .entry:hover b,
  .entry:focus-visible b {
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  @media (max-width: 840px) {
    .entry {
      grid-template-columns: 18px minmax(0, 1fr) 16px;
      gap: 8px 12px;
      align-items: start;
    }
    .value.bad {
      color: var(--amber);
    }
    .value {
      grid-column: 2;
      text-align: left;
    }
    .entry :global(svg:last-child) {
      grid-column: 3;
      grid-row: 1/3;
      align-self: center;
    }
  }
</style>
