<script lang="ts" module>
  export type AccountDialogName = 'profile' | 'password' | 'revoke' | 'reset';
</script>

<script lang="ts">
  import { getFeedback } from './feedback.svelte';
  import Modal from './Modal.svelte';
  import { defaults, validPreferences, type AccountAction, type Preferences } from './preferences';
  import type { User } from './model';

  let {
    view,
    user,
    preferences,
    disabled,
    save,
    close,
  }: {
    view: AccountDialogName;
    user: User;
    preferences: Preferences;
    disabled: boolean;
    save: (action: AccountAction) => Promise<void>;
    close: () => void;
  } = $props();
  const form = $props.id();
  const feedback = getFeedback();
  const labels = {
    profile: ['Edit profile', 'Save name', 'Display name saved.'],
    password: [
      'Change password',
      'Update password',
      'Password changed. Other sessions have ended.',
    ],
    revoke: ['Sign out other sessions?', 'Sign out others', 'Other sessions signed out.'],
    reset: ['Reset preferences?', 'Reset preferences', 'Dashboard preferences reset.'],
  };
  let error = $state('');
  let busy = $state(false);
  let show = $state(false);
  function action(fields: FormData): AccountAction {
    if (view === 'revoke') return { op: 'signOutOthers' };
    if (view === 'reset') {
      const { displayName, ...patch } = defaults;
      return { op: 'preferences', patch };
    }
    if (view === 'profile') {
      const displayName = String(fields.get('displayName') || '').trim();
      if (!validPreferences({ displayName }))
        throw new Error('Use up to 40 characters without control characters.');
      return { op: 'preferences', patch: { displayName } };
    }
    const next = String(fields.get('next') || '');
    if (fields.get('confirm') !== next) throw new Error('The new passwords don’t match.');
    return { op: 'changePassword', current: String(fields.get('current') || ''), next };
  }
  async function submit(event: SubmitEvent & { currentTarget: HTMLFormElement }) {
    event.preventDefault();
    if (busy || disabled) return;
    error = '';
    try {
      const request = action(new FormData(event.currentTarget));
      busy = true;
      await save(request);
      feedback.show(labels[view][2]);
      close();
    } catch (e) {
      error = (e as Error).message;
    } finally {
      busy = false;
    }
  }
</script>

<Modal title={labels[view][0]} context="My account" {close} {busy}>
  <form id={form} onsubmit={submit}>
    {#if view === 'profile'}
      <label>
        Display name
        <input
          name="displayName"
          autocomplete="nickname"
          data-initial
          value={preferences.displayName}
          placeholder={user.name}
          maxlength="40"
          {disabled}
        />
      </label>
      <p>
        Only you see this name. Leave it blank to use your username, <b>{user.name}</b>. Your
        sign-in stays the same.
      </p>
    {:else if view === 'password'}
      <input type="hidden" name="username" autocomplete="username" value={user.name} />
      <label>
        Current password<input
          name="current"
          data-initial
          type={show ? 'text' : 'password'}
          autocomplete="current-password"
          required
          maxlength="256"
          {disabled}
        />
      </label>
      <label>
        New password<input
          name="next"
          type={show ? 'text' : 'password'}
          autocomplete="new-password"
          required
          minlength="12"
          maxlength="256"
          aria-describedby="password-length"
          {disabled}
        />
      </label>
      <small id="password-length">Use 12–256 characters.</small>
      <label>
        Confirm new password<input
          name="confirm"
          type={show ? 'text' : 'password'}
          autocomplete="new-password"
          required
          minlength="12"
          maxlength="256"
          {disabled}
        />
      </label>
      <button class="link" type="button" onclick={() => (show = !show)}>
        {show ? 'Hide passwords' : 'Show passwords'}
      </button>
      <p>Other sessions will end. You’ll stay signed in on this browser.</p>
    {:else if view === 'revoke'}
      <p>
        You’ll stay signed in here. Other browsers and devices will need your password to sign in
        again.
      </p>
    {:else}
      <p>
        Restore aviation units, 100 NM range, one hour of history, UTC and system motion. Your name,
        browser settings and station configuration will stay the same.
      </p>
    {/if}
    {#if error}<div class="bad" role="alert">{error}</div>{/if}
  </form>
  {#snippet footer()}
    <button class="secondary" disabled={busy} onclick={close}>Cancel</button>
    <button class="primary" type="submit" {form} aria-busy={busy} disabled={disabled || busy}>
      {busy ? 'Saving…' : labels[view][1]}
    </button>
  {/snippet}
</Modal>

<style>
  form {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  label {
    display: grid;
    gap: 6px;
  }
  input {
    width: 100%;
  }
  small,
  .link {
    margin-top: -6px;
  }
  .link {
    color: var(--primary);
  }
</style>
