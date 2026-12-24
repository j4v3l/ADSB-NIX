<script lang="ts">
  import { Bell, CheckCheck, Settings2, History, Activity } from '@lucide/svelte';
  import BrowserNotices from './BrowserNotices.svelte';
  import Modal from './Modal.svelte';
  import StationAlerts from './StationAlerts.svelte';
  import type { Receiver, Snapshot } from './model';
  let {
    snapshot,
    issues,
    missingRadios,
    missing,
    go,
    unseen,
    recent = $bindable(),
    markSeen,
    close,
  }: {
    snapshot: Snapshot;
    issues: Receiver[];
    missingRadios: { band: string; serial: string }[];
    missing: string[];
    go: (page: string, keys?: string[]) => void;
    unseen: number;
    recent: boolean;
    markSeen: () => void;
    close: () => void;
  } = $props();

  const admin = $derived(snapshot.user?.role === 'Admin');
  const project = $derived(snapshot.mode === 'project');
  const t = $derived(snapshot.telemetry);
  const active = $derived(t.alerts.length + issues.length + missingRadios.length);
</script>

<Modal title="Station alerts" context={String(snapshot.settings.name)} {close}>
  {#snippet toolbar()}
    <div class="seg" role="group" aria-label="Notification views">
      <button aria-pressed={!recent} class={{ chosen: !recent }} onclick={() => (recent = false)}>
        <Bell size={14} />Active ({active})
      </button>
      <button aria-pressed={recent} class={{ chosen: recent }} onclick={() => (recent = true)}>
        <History size={15} />Recent notices
      </button>
    </div>
  {/snippet}
  {#if recent}
    <BrowserNotices compact />
  {:else}
    {#if active}
      <div class="row seen">
        {#if unseen}
          <small>{unseen} new in this tab</small>
          <button class="link" onclick={markSeen} title="Clear the bell badge in this tab">
            <CheckCheck size={16} />Mark as seen
          </button>
        {:else}
          <small role="status" class="identity">
            <CheckCheck size={16} />All alerts seen in this tab
          </small>
        {/if}
      </div>
    {/if}
    <StationAlerts {t} {project} {admin} {issues} {missingRadios} {missing} {go} />
  {/if}
  {#snippet footer()}
    <button class="secondary" onclick={() => go('Notifications')}>
      <Settings2 size={15} /> Settings
    </button>
    {#if recent}
      <button class="primary" onclick={() => go('Activity')}>
        <History size={15} /> Open activity
      </button>
    {:else}
      <button class="primary" onclick={() => go('Monitoring')}>
        <Activity size={15} /> Open monitoring
      </button>
    {/if}
  {/snippet}
</Modal>

<style>
  .seg {
    margin-bottom: 6px;
  }
  .seg button {
    font: 530 13px Inter;
    display: flex;
    gap: 7px;
    flex: 1;
    justify-content: center;
    height: 34px;
  }
  .link {
    color: var(--primary);
  }
  .seen {
    min-height: 32px;
  }
  .seen .link {
    min-height: 32px;
    gap: 6px;
  }
  @media (max-width: 390px) {
    .seg button {
      font-size: 12px;
      gap: 4px;
    }
  }
  @media (max-width: 350px) {
    .secondary :global(svg),
    .primary :global(svg) {
      display: none;
    }
    .secondary,
    .primary {
      padding-inline: 9px;
      font-size: 12px;
    }
  }
</style>
