<script lang="ts">
  import { Eye, EyeOff, LogIn, UserPlus, MailOpen, ArrowLeft, LoaderCircle } from '@lucide/svelte';
  import type { Snippet } from 'svelte';
  import type { Snapshot } from './model';

  let {
    snapshot,
    busy,
    error = $bindable(),
    brand,
    login,
  }: {
    snapshot?: Pick<Snapshot, 'mode' | 'setup'>;
    busy: boolean;
    error: string;
    brand: Snippet;
    login: (credentials: { name: string; password: string; code: string }) => void;
  } = $props();
  let name = $state(''),
    password = $state(''),
    code = $state(''),
    join = $state(false);
  let reveal = $state(false);
  const project = $derived(snapshot?.mode === 'project');
  const register = $derived(!!snapshot?.setup || join);
  function switchForm() {
    join = !join;
    reveal = false;
    code = '';
    password = '';
    error = '';
  }
</script>

<main class="login">
  <div class="entry">
    <div class="row identity">
      {@render brand()}
      {#if snapshot}<small>{project ? 'Project editor' : 'NixOS station'}</small>{/if}
    </div>
    <form
      class="stack"
      onsubmit={(e) => {
        e.preventDefault();
        reveal = false;
        login({ name, password, code: register ? code.trim() : '' });
      }}
    >
      {#if snapshot}
        <div>
          <h1>
            {snapshot.setup
              ? 'Pair your dashboard'
              : join
                ? 'Accept invitation'
                : project
                  ? 'Project sign-in'
                  : 'Station sign-in'}
          </h1>
          {#if snapshot.setup}
            <p>
              Create the first administrator account. Run this command {project
                ? 'in this checkout'
                : 'on your station'} to get a one-time code.
            </p>
            <code>{project ? 'just dashboard-pair' : 'sudo adsb-dashboard-pair'}</code>
            <small>
              {project ? 'You can also use the startup code. ' : ''}Pairing codes expire after 15
              minutes.
            </small>
          {:else if join}
            <p>
              Use the single-use code from your administrator. Invitations expire after 24 hours.
            </p>
          {/if}
        </div>
        {#if error}<p class="bad" role="alert">{error}</p>{/if}
        {#if register}
          <label>
            One-time code<input
              type="password"
              required
              autocomplete="one-time-code"
              bind:value={code}
            />
          </label>
        {/if}
        <label>
          Username<input
            required
            autocomplete="username"
            autocapitalize="none"
            spellcheck="false"
            minlength="2"
            maxlength="32"
            bind:value={name}
          />
        </label>
        <div>
          <label for="login-password">Password</label>
          <div class="password">
            <input
              id="login-password"
              type={reveal ? 'text' : 'password'}
              autocapitalize="none"
              spellcheck="false"
              required
              minlength="12"
              maxlength="256"
              aria-describedby={register ? 'password-help' : undefined}
              autocomplete={register ? 'new-password' : 'current-password'}
              bind:value={password}
            />
            <button
              type="button"
              class="icon"
              title={reveal ? 'Hide password' : 'Show password'}
              onclick={() => (reveal = !reveal)}
            >
              <span class="sr-only">{reveal ? 'Hide password' : 'Show password'}</span>
              {#if reveal}<EyeOff size={17} />{:else}<Eye size={17} />{/if}
            </button>
          </div>
          {#if register}<small id="password-help">Use at least 12 characters.</small>{/if}
        </div>
        <button class="primary" disabled={busy} aria-busy={busy}>
          {#if busy}<LoaderCircle size={16} />{:else if register}<UserPlus size={16} />{:else}<LogIn
              size={16}
            />{/if}
          {register ? 'Create account' : 'Sign in'}
        </button>
        {#if !snapshot.setup}
          <button type="button" class="link" disabled={busy} onclick={switchForm}>
            {#if join}<ArrowLeft size={15} />Back to sign in{:else}<MailOpen size={15} />I have an
              invitation{/if}
          </button>
        {/if}
      {:else if error}
        <p class="bad" role="alert">{error}</p>
        <small>Trying to reconnect…</small>
      {:else}<p role="status">Connecting to dashboard…</p>{/if}
    </form>
  </div>
</main>

<style>
  main {
    display: grid;
    place-items: center;
    min-height: 100dvh;
    padding: 28px 18px;
  }
  .entry {
    width: min(100%, 410px);
    min-width: 0;
  }
  .identity {
    margin: 0 0 20px;
  }
  .identity small {
    font: 11px Plex;
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
  form {
    --gap: 18px;
    border-block: 1px solid var(--border);
    padding: 28px 0 24px;
  }
  h1 {
    font-size: 26px;
  }
  label {
    display: block;
  }
  input {
    margin-top: 7px;
    width: 100%;
    padding-block: 11px;
  }
  .password {
    position: relative;
  }
  .password input {
    padding-right: 44px;
  }
  .password .icon {
    position: absolute;
    right: 5px;
    bottom: 5px;
  }
  p {
    margin-top: 8px;
  }
  p.bad {
    margin-top: 0;
  }
  code {
    display: block;
    padding: 10px 12px;
    background: var(--rail);
    font-size: 13px;
    margin-top: 10px;
    border-left: 2px solid var(--accent);
    user-select: all;
  }
  form small {
    margin-top: 8px;
  }
  .primary {
    margin-top: 2px;
    width: 100%;
    min-height: 44px;
  }
  .link {
    justify-content: center;
    align-self: center;
    padding: 4px;
    font-size: 13px;
  }
  @media (max-height: 700px) {
    form {
      --gap: 13px;
      padding-block: 20px;
    }
  }
</style>
