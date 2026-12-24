<script lang="ts">
  import { LockKeyhole } from '@lucide/svelte';
  import { credentialHint, secrets, type Snapshot } from './model';

  let {
    keys,
    snapshot,
    values,
    pending = $bindable(),
    go,
  }: {
    keys: string[];
    snapshot: Snapshot;
    values: Record<string, string>;
    pending: Record<string, string>;
    go: (page: string) => void;
  } = $props();
</script>

{#if keys.length}
  <div class="section-title"><LockKeyhole size={15} /><b>Credentials</b></div>
  {#if snapshot.user?.role !== 'Admin'}
    <p>An administrator adds credentials during review.</p>
  {:else if !snapshot.keyReady}
    <p>
      Secret editing is locked. Restore the station’s SOPS key.
      <button type="button" class="link" onclick={() => go('Setup')}>Open setup</button>
    </p>
  {:else}
    {#if snapshot.mode === 'demo'}<p>Use sample values only in the demo.</p>{/if}
    {#each keys as key (key)}
      <label>
        {secrets[key]}
        <input
          type="password"
          autocomplete="new-password"
          maxlength="2048"
          bind:value={pending[key]}
          placeholder={values[key]
            ? 'In draft · leave blank to keep'
            : snapshot.keys.includes(key)
              ? 'Configured · leave blank to keep'
              : 'Enter value'}
        />
        {#if credentialHint(key)}<small>{credentialHint(key)}</small>{/if}
      </label>
    {/each}
  {/if}
{/if}

<style>
  .section-title {
    border-top: 1px solid var(--faint);
    padding-top: 15px;
  }
  .link {
    display: inline-flex;
  }
  small {
    display: block;
    color: var(--muted);
    font-weight: 400;
    font-size: 12px;
    margin-top: 6px;
  }
</style>
