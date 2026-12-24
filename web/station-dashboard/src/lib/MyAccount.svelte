<script lang="ts">
  import {
    Check,
    ChevronRight,
    CircleUserRound,
    KeyRound,
    LogOut,
    Monitor,
    Pencil,
    RotateCcw,
    ShieldCheck,
    SlidersHorizontal,
  } from '@lucide/svelte';
  import { onDestroy, tick } from 'svelte';
  import AccountDialog, { type AccountDialogName } from './AccountDialog.svelte';
  import Dropdown from './Dropdown.svelte';
  import { getFeedback } from './feedback.svelte';
  import {
    defaults,
    displayUnits,
    type AccountAction,
    type Preferences,
    type SessionInfo,
  } from './preferences';
  import type { User } from './model';
  let {
    user,
    preferences,
    session,
    demo,
    theme,
    setTheme,
    disabled,
    save,
    showNotices,
  }: {
    user: User;
    preferences: Preferences;
    session?: SessionInfo;
    demo: boolean;
    theme: string;
    setTheme: (theme: string) => void;
    disabled: boolean;
    save: (action: AccountAction) => Promise<void>;
    showNotices: () => void;
  } = $props();
  const feedback = getFeedback();
  let dialog = $state<AccountDialogName>();
  let status = $state('');
  let error = $state('');
  let timer: ReturnType<typeof setTimeout> | undefined;
  onDestroy(() => clearTimeout(timer));
  const name = $derived(preferences.displayName || user.name);
  const units = $derived(displayUnits(preferences.units));
  const ranges = ['near', 'standard', 'far'] as const;
  const modified = $derived(
    (Object.keys(defaults) as (keyof Preferences)[]).some(
      (key) => key !== 'displayName' && preferences[key] !== defaults[key],
    ),
  );
  async function update(patch: Partial<Preferences>) {
    if (
      disabled ||
      Object.entries(patch).every(([key, value]) => preferences[key as keyof Preferences] === value)
    )
      return;
    const control = document.activeElement;
    clearTimeout(timer);
    error = '';
    status = 'Saving…';
    try {
      await save({ op: 'preferences', patch });
      status = 'Saved';
      timer = setTimeout(() => (status = ''), 2400);
    } catch (e) {
      status = '';
      error = (e as Error).message;
    } finally {
      // A disabled control can lose keyboard focus during an account save.
      await tick();
      if (
        document.activeElement === document.body &&
        control instanceof HTMLElement &&
        control.isConnected
      )
        control.focus({ preventScroll: true });
    }
  }
</script>

<div class="identity-strip">
  <div class="avatar" aria-hidden="true"><CircleUserRound size={30} strokeWidth={1.5} /></div>
  <div class="grow">
    <h2>{name}</h2>
    <small>
      {preferences.displayName ? user.name + ' · ' : ''}{user.role}{demo ? ' · Demo account' : ''}
    </small>
  </div>
  <button class="secondary" {disabled} onclick={() => (dialog = 'profile')}>
    <Pencil size={14} />Edit profile
  </button>
</div>
<div class="account-layout">
  <section class="card">
    <div class="row">
      <h2 class="section-title"><SlidersHorizontal size={17} />Dashboard preferences</h2>
      <span class="saved" role="status">
        {#if status === 'Saved'}<Check size={14} />{/if}{status}
      </span>
    </div>
    <p class="description">
      {demo
        ? 'Demo changes stay in this tab.'
        : 'Saved automatically to your account on this station.'}
    </p>
    {#if error}<p class="bad" role="alert">{error}</p>{/if}
    <div class="option">
      <div>
        <b>Flight units</b><small>
          {preferences.units === 'metric'
            ? 'Kilometers, meters, km/h'
            : preferences.units === 'us'
              ? 'Miles, feet, mph'
              : 'Nautical miles, feet, knots'}
        </small>
      </div>
      <Dropdown
        label="Flight units"
        value={preferences.units}
        options={[
          { value: 'aviation', label: 'Aviation' },
          { value: 'metric', label: 'Metric' },
          { value: 'us', label: 'US customary' },
        ]}
        {disabled}
        onchange={(units) => update({ units })}
      />
    </div>
    <div class="option">
      <div><b>Radar range</b><small>Initial radius in {units.distanceLabel}</small></div>
      <div class="seg" role="group" aria-label="Default radar range">
        {#each ranges as range}
          <button
            aria-pressed={range === preferences.range}
            class={{ chosen: range === preferences.range }}
            {disabled}
            onclick={() => update({ range })}
          >
            {units.ranges[range]}
            {units.distanceUnit}
          </button>
        {/each}
      </div>
    </div>
    <div class="option">
      <div><b>Message history</b><small>Initial chart period</small></div>
      <div class="seg" role="group" aria-label="Default chart period">
        {#each [15, 30, 60] as const as history}
          <button
            aria-pressed={history === preferences.history}
            class={{ chosen: history === preferences.history }}
            {disabled}
            onclick={() => update({ history })}
          >
            {history === 60 ? '1 hour' : history + ' min'}
          </button>
        {/each}
      </div>
    </div>
    <div class="option">
      <div><b>Clock</b><small>Header, radar and chart</small></div>
      <div class="seg" role="group" aria-label="Clock">
        {#each ['utc', 'local'] as const as clock}
          <button
            aria-pressed={clock === preferences.clock}
            class={{ chosen: clock === preferences.clock }}
            {disabled}
            onclick={() => update({ clock })}
          >
            {clock === 'utc' ? 'UTC' : 'Local time'}
          </button>
        {/each}
      </div>
    </div>
    <div class="option">
      <div><b>Reduce motion</b><small>Follows your system when off</small></div>
      <button
        class="toggle"
        role="switch"
        aria-label="Reduce motion"
        aria-checked={preferences.reduceMotion}
        {disabled}
        onclick={() => update({ reduceMotion: !preferences.reduceMotion })}
      >
        <span></span>
      </button>
    </div>
    <div class="actions">
      <button class="link" disabled={!modified || disabled} onclick={() => (dialog = 'reset')}>
        <RotateCcw size={14} />Reset preferences
      </button>
    </div>
  </section>
  <div class="stack">
    <section class="card">
      <h2 class="section-title"><Monitor size={17} />This browser</h2>
      <div class="option">
        <b>Appearance</b>
        <Dropdown
          label="Color scheme"
          value={theme}
          options={[
            { value: 'system', label: 'System' },
            { value: 'light', label: 'Light' },
            { value: 'dark', label: 'Dark' },
          ]}
          onchange={setTheme}
        />
      </div>
      <div class="option">
        <div>
          <b>Pop-up notifications</b><small>Errors and deployment progress stay visible</small>
        </div>
        <button
          class="toggle"
          role="switch"
          aria-label="Show pop-up notifications"
          aria-checked={!feedback.quiet}
          onclick={() => feedback.setQuiet(!feedback.quiet)}
        >
          <span></span>
        </button>
      </div>
      <button class="link" onclick={showNotices}>Recent notices <ChevronRight size={14} /></button>
    </section>
    <section class="card">
      <h2 class="section-title"><ShieldCheck size={17} />Sign-in &amp; security</h2>
      {#if !demo && session}
        <div class="option">
          <div>
            <b>This session</b>
            <small>
              Expires <time datetime={new Date(session.expires).toISOString()}>
                {new Date(session.expires).toLocaleString(undefined, {
                  month: 'short',
                  day: 'numeric',
                  hour: 'numeric',
                  minute: '2-digit',
                  timeZoneName: 'short',
                })}
              </time>
            </small>
          </div>
          <button class="secondary" {disabled} onclick={() => (dialog = 'password')}>
            <KeyRound size={15} />Change password
          </button>
        </div>
        <div class="option">
          <div>
            <b>Other sessions</b><small>
              {session.others ? session.others + ' signed in' : 'None active'}
            </small>
          </div>
          <button
            class="secondary"
            disabled={disabled || !session.others}
            onclick={() => (dialog = 'revoke')}
          >
            <LogOut size={15} />Sign out others
          </button>
        </div>
      {:else}
        <p>
          The demo has no password. On a paired station, you can change your password and sign out
          other sessions here.
        </p>
      {/if}
    </section>
  </div>
</div>

{#if dialog}
  <AccountDialog
    view={dialog}
    {user}
    {preferences}
    {disabled}
    {save}
    close={() => (dialog = undefined)}
  />
{/if}

<style>
  .identity-strip,
  .avatar,
  .saved,
  .option {
    display: flex;
    align-items: center;
  }
  .identity-strip {
    gap: 14px;
    padding: 4px 0 22px;
    border-bottom: 1px solid var(--border);
  }
  .identity-strip h2 {
    font-size: 20px;
    overflow-wrap: anywhere;
  }
  .identity-strip small {
    margin-top: 3px;
  }
  .avatar {
    background: var(--tint);
    color: var(--primary);
    border-radius: 50%;
    height: 48px;
    width: 48px;
    justify-content: center;
    flex-shrink: 0;
  }
  .avatar + div {
    min-width: 0;
  }
  .identity-strip button {
    align-self: center;
    flex-shrink: 0;
  }
  .account-layout {
    display: grid;
    grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr);
    align-items: start;
    gap: var(--gap);
  }
  .account-layout section {
    container-type: inline-size;
    --control: 165px;
  }
  .option {
    justify-content: space-between;
    gap: 10px 16px;
    padding: 16px 0;
    border-top: 1px solid var(--border);
  }
  .option:last-child {
    padding-bottom: 0;
  }
  .option small {
    margin-top: 3px;
  }
  .option > .secondary {
    min-width: var(--control);
    align-self: center;
    font-size: 12px;
    padding-inline: 10px;
  }
  .option :global(.dropdown),
  .option .secondary,
  .option .seg {
    flex-shrink: 0;
  }
  .description {
    margin: 7px 0 18px;
  }
  .bad {
    margin-bottom: 14px;
  }
  .saved {
    color: var(--healthy);
    gap: 4px;
    font-size: 12px;
  }
  .link {
    color: var(--primary);
    gap: 6px;
    min-height: 28px;
  }
  .link:disabled {
    color: var(--muted);
    opacity: 1;
    text-decoration: none;
  }
  .actions {
    border-top: 1px solid var(--border);
    padding-top: 13px;
  }
  .seg button {
    font: 530 12px Inter;
    min-height: 32px;
    padding: 0 12px;
  }
  @container (max-width:430px) {
    .seg button {
      padding: 0 8px;
    }
    .option:has(.seg) {
      align-items: flex-start;
      flex-direction: column;
    }
    .seg {
      width: 100%;
    }
    .seg button {
      flex: 1;
    }
  }
  @container (max-width:350px) {
    .option:has(.secondary),
    .option:has(:global(.dropdown)) {
      flex-direction: column;
      align-items: stretch;
    }
    .option > .secondary {
      align-self: stretch;
    }
    .option :global(.dropdown) {
      width: 100%;
    }
    .saved:not(:empty) {
      font-size: 11px;
    }
    .saved :global(svg) {
      display: none;
    }
  }
  @media (max-width: 815px), (min-width: 961px) and (max-width: 1040px) {
    .account-layout {
      grid-template-columns: minmax(0, 1fr);
    }
  }
  @media (max-width: 480px) {
    .identity-strip {
      gap: 10px;
      padding-bottom: 16px;
    }
    .avatar {
      width: 40px;
      height: 40px;
    }
    .identity-strip h2 {
      font-size: 17px;
    }
    .identity-strip button {
      font-size: 12px;
      padding-inline: 9px;
    }
  }
</style>
