<script lang="ts">
  import Dropdown from './Dropdown.svelte';
  import { untrack } from 'svelte';
  import Modal from './Modal.svelte';
  import { roles, type User, type Role } from './model';
  import { Copy, Check } from '@lucide/svelte';
  let {
    member,
    request,
    close,
    demo,
  }: {
    member?: User;
    request: (op: string, data: object) => Promise<{ code?: string }>;
    close: () => void;
    demo: boolean;
  } = $props();
  const help = {
    Viewer: 'Can view station status and open applications.',
    Operator: 'Can run maintenance and propose configuration changes.',
    Admin: 'Can deploy changes, replace secrets and manage accounts.',
    Remove: 'Deletes this account and ends all its sessions immediately.',
  };
  let role = $state<Role | 'Remove'>(untrack(() => member?.role ?? 'Viewer'));
  let code = $state(''),
    error = $state(''),
    busy = $state(false),
    copied = $state(false);
  let output = $state<HTMLInputElement>();
  const title = $derived(code ? 'Invitation code' : member ? 'Manage access' : 'Invite user');
  async function submit() {
    if (busy) return;
    busy = true;
    error = '';
    try {
      if (member) {
        await request('manage', { name: member.name, role });
        close();
      } else {
        const result = await request('invite', { role });
        code = result.code!;
      }
    } catch (e) {
      error = (e as Error).message;
    } finally {
      busy = false;
    }
  }
  async function copy() {
    try {
      await navigator.clipboard.writeText(code);
      copied = true;
      error = '';
    } catch {
      output?.focus();
      output?.select();
      error = 'Copy the selected code manually.';
    }
  }
  function selectCode(node: HTMLInputElement) {
    node.focus();
    node.select();
  }
</script>

<Modal {title} {busy} {close} context={demo ? 'Station accounts · Demo' : 'Station accounts'}>
  {#if code}
    <p role="status">{role} access · Single use · Expires in 24 hours</p>
    <input
      readonly
      aria-label="Invitation code"
      value={code}
      bind:this={output}
      {@attach selectCode}
    />
    <p>
      {demo
        ? 'This sample invitation works only as a preview.'
        : 'Share this code privately. You cannot view it again after closing this dialog.'}
    </p>
  {:else}
    {#if member}<div><b>{member.name}</b><small>Current role · {member.role}</small></div>{/if}
    <div class="role">
      <label for="access-level">Access level</label>
      <Dropdown
        initial
        id="access-level"
        label={member ? 'New role' : 'Invite role'}
        value={role}
        options={[
          ...roles.map((value) => ({ value })),
          ...(member ? [{ value: 'Remove' as const, label: 'Remove user', danger: true }] : []),
        ]}
        disabled={busy}
        onchange={(value) => (role = value)}
      />
    </div>
    <p>
      {help[role]}{member && role !== member.role && role !== 'Remove'
        ? ' Changing access signs this user out.'
        : ''}
    </p>
  {/if}
  {#if error}<p role="alert" class="bad">{error}</p>{/if}
  {#snippet footer()}
    {#if code}
      <button class="secondary" onclick={copy}>
        {#if copied}<Check size={15} />Copied{:else}<Copy size={15} />Copy code{/if}
      </button>
      <button class="primary" onclick={close}>Done</button>
    {:else}
      <button class="secondary" disabled={busy} onclick={close}>Cancel</button>
      <button
        class={{ primary: true, danger: role === 'Remove' }}
        disabled={busy || role === member?.role}
        onclick={submit}
      >
        {member ? (role === 'Remove' ? 'Remove user' : 'Save role') : 'Create invitation'}
      </button>
    {/if}
  {/snippet}
</Modal>

<style>
  input {
    font: 14px Plex;
  }
  .role,
  label {
    display: grid;
    gap: 8px;
  }
  .role :global(.dropdown),
  input {
    width: 100%;
  }
</style>
