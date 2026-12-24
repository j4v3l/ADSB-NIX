<script lang="ts">
  import {
    Monitor,
    ChevronRight,
    RadioTower,
    Rss,
    Satellite,
    PanelsTopLeft,
    HeartPulse,
    SlidersHorizontal,
    BrainCircuit,
    Cpu,
    CalendarClock,
    Boxes,
    RotateCcw,
    MapPin,
    Container,
    PackageOpen,
    Settings2,
    Timer,
    ShieldCheck,
    Plane,
    RefreshCw,
    Database,
    Download,
    DatabaseZap,
    Bot,
  } from '@lucide/svelte';
  import BrowserNotices from './BrowserNotices.svelte';
  import ServiceIcon, { serviceFor } from './ServiceIcon.svelte';
  import type { Snippet } from 'svelte';
  import Dropdown from './Dropdown.svelte';
  import { getFeedback } from './feedback.svelte';
  import Filter from './Filter.svelte';
  import Equipment from './Equipment.svelte';
  import Secrets from './Secrets.svelte';
  import {
    alternateSources,
    fieldError,
    inputPattern,
    fields,
    type Settings,
    type Snapshot,
  } from './model';

  let {
    page,
    alternate = $bindable(false),
    draft = $bindable(),
    values = $bindable(),
    state: snapshot,
    missing,
    scan,
    go,
    context,
  }: {
    page: string;
    alternate?: boolean;
    draft: Settings;
    values: Record<string, string>;
    state: Snapshot;
    missing: string[];
    scan: () => Promise<void>;
    go: (page: string) => void;
    context?: Snippet;
  } = $props();

  const feedback = getFeedback();
  const choiceLabels: Record<string, string> = {
    autogain: 'Automatic',
    balanced: 'Balanced',
    messages: 'Message count',
    range: 'Range',
    daily: 'Daily',
    weekly: 'Weekly',
    monthly: 'Monthly',
    always: 'Always',
    missing: 'Only if missing',
    never: 'Never',
  };

  let filter = $state('');
  const options = $derived(
    Object.entries(fields).filter(
      ([key, f]) =>
        f.section === (page === 'GPS' ? 'Receiver' : page) &&
        !['sdr', 'uatSerial', 'dump978'].includes(key),
    ),
  );
  const groups = $derived([...new Set(options.map(([, f]) => f.group))]);
  const admin = $derived(snapshot.user?.role === 'Admin');
  const views = $derived(
    page === 'Receiver' ? ['Radios', 'Location & GPS'] : ['Update policy', 'Image versions'],
  );
  const thresholds = ['cpu', 'memoryAlert', 'disk', 'battery'];
  const icons: Record<string, typeof Monitor> = {
    [fields.name.group]: RadioTower,
    [fields.network1090.group]: RadioTower,
    [fields.uatGain.group]: Rss,
    [fields.gps.group]: Satellite,
    [fields.board.group]: PanelsTopLeft,
    [fields.grafana.group]: HeartPulse,
    'Alert thresholds': SlidersHorizontal,
    [fields.ollama.group]: BrainCircuit,
    'Resource limits': Cpu,
    [fields.backup.group]: CalendarClock,
    [fields.pull.group]: Container,
  };
  const fieldIcons: Record<string, typeof Monitor> = {
    retention: Database,
    watchdog: ShieldCheck,
    watchSeconds: Timer,
    minAircraft: Plane,
    restart: RefreshCw,
    model: Bot,
    autoPull: Download,
    collect: DatabaseZap,
    pull: PackageOpen,
  };
  const resources = ['cpus', 'memory'];
</script>

{#snippet field(key: string)}
  {const f = $derived(fields[key])}
  {const modified = $derived(draft[key] !== snapshot.settings[key])}
  {const problem = $derived(fieldError(key, draft[key]))}
  {const service = $derived(serviceFor(key))}
  {const Icon = $derived(fieldIcons[key])}
  <div class={{ field: true, setting: true, modified }}>
    <div class="grow identity">
      {#if service}<ServiceIcon
          name={service}
          size={page === 'Services' || f.repository ? 20 : 17}
        />{:else if Icon}<Icon size={17} strokeWidth={1.7} />{/if}
      <div class="grow">
        <div class="field-label">
          <label for={'edit-' + key}>{f.label}</label>
          {#if modified && f.kind !== 'toggle'}
            <button
              class="icon undo"
              type="button"
              aria-label={'Revert ' + f.label}
              title="Restore saved value"
              onclick={() => {
                draft[key] = snapshot.settings[key];
                document.getElementById('edit-' + key)?.focus({ preventScroll: true });
              }}
            >
              <RotateCcw size={14} />
            </button>
          {/if}
        </div>
        {#if problem}<p class="bad" id={'error-' + key}>{problem}</p>
        {:else if f.hint}<p>{f.hint.replace(' · tag or sha256 digest', '')}</p>{/if}
      </div>
    </div>
    {#if f.kind === 'toggle'}
      <button
        role="switch"
        aria-checked={!!draft[key]}
        aria-label={f.label}
        class="toggle"
        id={'edit-' + key}
        onclick={() => {
          if (key === 'network1090' && !draft[key]) {
            for (const source of alternateSources) draft[source] = false;
          }
          draft[key] = !draft[key];
        }}
      >
        <span></span>
      </button>
    {:else if f.choices}
      <Dropdown
        id={'edit-' + key}
        label={f.label}
        value={String(draft[key])}
        options={f.choices.map((value) => ({ value, label: choiceLabels[value] }))}
        onchange={(value) => (draft[key] = value)}
      />
    {:else if f.kind === 'number'}
      <input
        id={'edit-' + key}
        type="number"
        aria-invalid={!!problem}
        aria-describedby={problem ? 'error-' + key : undefined}
        min={f.min}
        max={f.max}
        bind:value={draft[key]}
      />
    {:else}
      <input
        id={'edit-' + key}
        aria-invalid={!!problem}
        aria-describedby={problem ? 'error-' + key : undefined}
        pattern={inputPattern(f.pattern)}
        placeholder={key === 'beastHost' ? 'receiver.local' : undefined}
        value={key === 'beastHost' && draft[key] === 'unassigned' ? '' : String(draft[key])}
        oninput={(event) =>
          (draft[key] = event.currentTarget.value || (key === 'beastHost' ? 'unassigned' : ''))}
        autocomplete="off"
      />
    {/if}
  </div>
{/snippet}

{#snippet group(title: string, keys: string[])}
  <section class="card settings-group">
    {const Icon = $derived(icons[title] ?? Settings2)}
    {#if title === fields.gps.group && page === 'Receiver'}
      <div class="row list-title flex-wrap">
        <h2 class="section-title"><Icon size={17} />{title}</h2>
        <button class="link" onclick={() => go('GPS')}>Open GPS <ChevronRight size={15} /></button>
      </div>
    {:else}
      <h2 class="section-title"><Icon size={17} />{title}</h2>
    {/if}
    {#each keys as key (key)}
      {@render field(key)}
    {/each}
  </section>
{/snippet}

{#snippet form(name: string)}
  {@render group(
    name,
    options.filter(([, f]) => f.group === name).map(([key]) => key),
  )}
{/snippet}

{#if page === 'Receiver' || page === 'Updates'}
  <div class="switcher" role="group" aria-label={page + ' sections'}>
    {#each views as title, i}
      {const Icon = $derived((page === 'Receiver' ? [RadioTower, MapPin] : [Settings2, Boxes])[i])}
      <button aria-pressed={alternate === !!i} onclick={() => (alternate = !!i)}>
        <Icon size={16} />{title}
      </button>
    {/each}
  </div>
{/if}

{#if page === 'GPS'}
  {@render form(fields.gps.group)}
{:else if page === 'Receiver'}
  {#if alternate}
    <div class={{ split: admin }}>
      {#if admin}<Secrets {snapshot} {missing} bind:values {go} locationOnly />{/if}
      {@render form(fields.gps.group)}
    </div>
  {:else}
    <div class="split radios">
      <Equipment state={snapshot} {go} {scan} bind:draft editable />
      {@render form(fields.name.group)}
      {@render form(fields.uatGain.group)}
      {@render form(fields.network1090.group)}
    </div>
  {/if}
{:else if page === 'Updates'}
  {#if alternate}
    <section class="card settings-group images">
      <div class="row list-title">
        <h2 class="section-title"><Boxes size={17} />Image versions</h2>
        <Filter bind:query={filter} label="Filter images" />
      </div>
      <p>
        Enter a tag or SHA-256 digest. A changing tag like latest cannot guarantee rollback to the
        same image.
      </p>
      {#each options.filter(([, f]) => f.repository && (f.label + ' ' + f.repository)
            .toLowerCase()
            .includes(filter.trim().toLowerCase())) as [key] (key)}
        {@render field(key)}
      {:else}
        <p>No matching images.</p>
      {/each}
    </section>
  {:else}
    <div class="split">
      {@render form(fields.pull.group)}
      {@render context?.()}
    </div>
  {/if}
{:else if page === 'Notifications'}
  <div class="split delivery">
    <section class="card settings-group">
      <div class="row list-title">
        <h2 class="identity"><ServiceIcon name="ntfy" />ntfy alerts</h2>
        {#if snapshot.mode !== 'project'}
          <small class={{ health: true, active: snapshot.settings.alerts === true }}>
            {snapshot.settings.alerts ? 'Saved · On' : 'Saved · Off'}
          </small>
        {/if}
      </div>
      {#each options.map(([key]) => key).filter((key) => !thresholds.includes(key)) as key}
        {@render field(key)}
      {/each}
      <div class="delivery-note">
        {#if snapshot.mode === 'project'}
          <p>Apply the configuration on the station to start sending alerts.</p>
        {:else if snapshot.mode === 'demo'}
          <p>Test alerts are simulated in the demo.</p>
        {:else}
          <p>
            Test alerts use the saved topic <code>{snapshot.settings.topic}</code>, even when
            automatic alerts are off.
          </p>
        {/if}
        {#if draft.updateAlerts && !draft.wud}
          <p class="bad">
            Turn on “Watch for new versions” in Updates to receive container update alerts.
          </p>
        {/if}
      </div>
    </section>
    {@render group('Alert thresholds', thresholds)}
  </div>
  <section class="card settings-group">
    <h2 class="section-title"><Monitor size={17} />This browser</h2>
    <div class="field setting">
      <div class="grow">
        <label for="show-toasts">Show pop-up notifications</label>
        <p>Errors and deployment progress still appear when pop-ups are off.</p>
      </div>
      <button
        class="toggle"
        id="show-toasts"
        role="switch"
        aria-label="Show pop-up notifications"
        aria-checked={!feedback.quiet}
        onclick={() => {
          feedback.setQuiet(!feedback.quiet);
          if (!feedback.quiet) feedback.show('Pop-up notifications enabled.');
        }}
      >
        <span></span>
      </button>
    </div>
    <div class="notice-history"><BrowserNotices /></div>
  </section>
{:else if page === 'AI & ML'}
  <div class="split">
    {@render group(
      fields.ollama.group,
      options.map(([key]) => key).filter((key) => !resources.includes(key)),
    )}
    <div class="stack">
      {@render context?.()}
      {@render group('Resource limits', resources)}
    </div>
  </div>
{:else}
  <div class={{ split: true, services: page === 'Services' }}>
    {#each groups as name}
      {@render form(name)}
    {/each}
    {@render context?.()}
  </div>
{/if}

<style>
  .notice-history {
    border-top: 1px solid var(--faint);
    padding-top: 12px;
  }
  .switcher {
    display: flex;
    gap: 24px;
    border-bottom: 1px solid var(--border);
  }
  .switcher button {
    position: relative;
    display: flex;
    align-items: center;
    gap: 8px;
    border-bottom: 2px solid transparent;
    margin-bottom: -1px;
    padding: 4px 2px 12px;
    color: var(--muted);
    font-size: 14px;
    font-weight: 540;
  }
  .switcher button[aria-pressed='true'] {
    color: var(--primary);
  }
  .switcher button::after {
    content: '';
    position: absolute;
    bottom: -2px;
    left: 0;
    right: 0;
    height: 2px;
    background: var(--primary);
    transform: scaleX(0);
    transform-origin: center;
  }
  .switcher button[aria-pressed='true']::after {
    transform: scaleX(1);
  }
  .switcher button:hover {
    color: var(--ink);
  }
  .split {
    display: grid;
    gap: var(--gap);
    grid-template-columns: repeat(2, minmax(0, 1fr));
    align-items: start;
  }
  .services,
  .radios {
    --title-height: 40px;
  }
  .services .setting {
    min-height: var(--service-height);
    padding-block: 10px;
  }
  .services .setting:last-child {
    min-height: calc(var(--service-height) - 10px);
    padding-bottom: 0;
  }
  .services {
    --service-height: 52px;
    grid-template-columns: minmax(0, 0.8fr) minmax(0, 1.25fr);
  }
  .radios {
    grid-template-rows: auto auto;
  }
  .radios .settings-group:nth-child(2) {
    grid-column: 2;
    grid-row: 1/3;
  }
  .settings-group {
    container-type: inline-size;
  }
  .delivery {
    align-items: stretch;
  }
  @media (min-width: 961px) {
    .delivery {
      row-gap: 0;
    }
    .delivery .settings-group {
      container-type: normal;
      display: grid;
      grid-row: span 5;
      grid-template-rows: subgrid;
    }
  }
  .delivery .setting {
    min-height: 70px;
  }
  .delivery .setting:last-child {
    min-height: 56px;
  }
  .delivery-note {
    border-top: 1px solid var(--faint);
    padding-top: 14px;
  }
  .delivery-note p + p {
    margin-top: 6px;
  }
  .settings-group .setting {
    border-color: var(--faint);
  }
  .field-label {
    display: flex;
    gap: 6px;
    align-items: center;
  }
  .field-label .undo {
    width: 26px;
    height: 26px;
    flex: none;
    margin-block: -3px;
    color: var(--primary);
  }
  .setting .identity > :global(svg) {
    color: var(--muted);
  }
  .setting input[aria-invalid='true'] {
    border-color: var(--amber);
  }
  .setting label {
    font-weight: 520;
    cursor: pointer;
  }
  .setting.modified label {
    color: var(--primary);
  }
  .setting.modified:has(.toggle) label::after {
    content: '';
    display: inline-block;
    width: 6px;
    height: 6px;
    border-radius: 50%;
    margin-left: 6px;
    vertical-align: middle;
    background: var(--accent);
  }
  .setting p {
    font-size: 12px;
  }
  .setting :global(.dropdown),
  .setting input:not([type='number']) {
    width: min(47%, var(--control));
  }
  .setting input[type='number'] {
    width: 96px;
  }
  .images .setting input {
    font-family: Plex;
    font-size: 13px;
  }
  @container (max-width:405px) {
    .settings-group .setting:has(:global(.dropdown), input:not([type='number'])) {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      gap: 8px;
    }
    .setting :global(.dropdown),
    .setting input:not([type='number']) {
      width: 100%;
    }
  }
  @media (prefers-reduced-motion: no-preference) {
    .switcher button::after {
      transition: transform 170ms ease-out;
    }
    .undo {
      animation: appear 160ms ease-out;
    }
    .undo:hover :global(svg) {
      transform: rotate(-25deg);
    }
    .undo :global(svg) {
      transition: transform 180ms ease-out;
    }
  }
  @keyframes appear {
    from {
      opacity: 0;
      transform: scale(0.85) rotate(25deg);
    }
  }
  @media (max-width: 400px) {
    .switcher {
      gap: 17px;
    }
    .switcher button {
      font-size: 13px;
      gap: 6px;
    }
  }
  @media (max-width: 960px) {
    .split {
      --title-height: 24px;
      grid-template-columns: minmax(0, 1fr);
    }
    .radios .settings-group:nth-child(2) {
      grid-area: auto;
    }
  }
</style>
