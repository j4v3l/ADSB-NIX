<script lang="ts">
  import AircraftActivity from '../lib/AircraftActivity.svelte';
  import { aircraftActivity } from '../lib/aircraftActivity';
  import { api } from '../lib/api';
  import { overlayRadar, watchRadar } from '../lib/radar';
  import Applications from '../lib/Applications.svelte';
  import Changes from '../lib/Changes.svelte';
  import BrowserNotices from '../lib/BrowserNotices.svelte';
  import NotificationCenter from '../lib/NotificationCenter.svelte';
  import ToastStack from '../lib/ToastStack.svelte';
  import { Feedback, setFeedback } from '../lib/feedback.svelte';
  import {
    remaining,
    running as inProgress,
    titles,
    type Review,
    type DeploymentAction,
  } from '../lib/deployment';
  import Deployment from '../lib/Deployment.svelte';
  import Dropdown from '../lib/Dropdown.svelte';
  import { onMount, tick } from 'svelte';
  import DashboardSearch from '../lib/DashboardSearch.svelte';
  import type { Destination } from '../lib/navigation';
  import HeaderFlight from '../lib/HeaderFlight.svelte';
  import {
    Bell,
    Sun,
    Moon,
    Monitor,
    Menu,
    ChevronRight,
    RefreshCw,
    History,
    Clock3,
    LoaderCircle,
    UserPlus,
    Users,
    UserCog,
    Wrench,
    ShieldCheck,
    Eye,
    GitPullRequest,
    Activity,
    DatabaseBackup,
    BellRing,
    TriangleAlert,
    X,
  } from '@lucide/svelte';
  import StationDetails from '../lib/StationDetails.svelte';
  import StationAlerts from '../lib/StationAlerts.svelte';
  import ApplicationShortcuts from '../lib/ApplicationShortcuts.svelte';
  import ServiceList from '../lib/ServiceList.svelte';
  import Secrets from '../lib/Secrets.svelte';
  import Setup from '../lib/Setup.svelte';
  import SignIn from '../lib/SignIn.svelte';
  import StationGuide from '../lib/StationGuide.svelte';
  import Navigation from '../lib/Navigation.svelte';
  import Access from '../lib/Access.svelte';
  import Modal from '../lib/Modal.svelte';
  import ActivityLog from '../lib/ActivityLog.svelte';
  import MyAccount from '../lib/MyAccount.svelte';
  import {
    clockTime,
    defaults,
    readPreferences,
    validPreferences,
    type AccountAction,
  } from '../lib/preferences';
  import Reception from '../lib/Reception.svelte';
  import Overview from '../lib/Overview.svelte';
  import SettingsPanel from '../lib/Settings.svelte';
  import GPS from '../lib/GPS.svelte';
  import Feeders from '../lib/Feeders.svelte';
  import {
    apps,
    feeds,
    feederSettings,
    selectedSource,
    changesBetween,
    outcomes,
    fields,
    invalid,
    missingReceivers,
    required,
    type User,
    secrets,
    type Settings,
    type Snapshot,
    type RadarFrame,
  } from '../lib/model';
  import './style.css';

  const descriptions: Record<string, string> = {
    Overview: 'Live receiver activity and service health.',
    Receiver: 'Assign USB radios, tune reception and set the station location.',
    GPS: 'Check satellite reception and set the station position.',
    Feeders: 'Choose which networks receive your aircraft data.',
    Services: 'Check service health and choose which applications run on the station.',
    Secrets: 'Saved values stay hidden. Leave a field blank to keep its current value.',
    Monitoring: 'Monitor availability and tune automatic recovery.',
    Notifications: 'Manage station alerts and feedback in this browser.',
    Backups: 'Protect graphs, feeder state and SkyStats data.',
    'AI & ML': 'Configure on-device inference and telemetry.',
    Updates: 'Review available container updates and pin versions.',
    Applications: 'Open installed tools or add an aviation service.',
    Changes: 'Review your draft and proposals before applying them.',
    Activity: 'Station actions and deployment results, newest first.',
    'My account': 'Manage how you use the dashboard and where you’re signed in.',
    Users: 'Control who can access and maintain the station.',
    Setup: 'Check receiver assignments, location and sharing before deployment.',
  };
  const feedback = setFeedback(new Feedback());
  let flow = $state<Review>(),
    following = $state<string>(),
    flowError = $state('');
  let submission:
    { id: string; revision: string; settings: Settings; hasKeys: boolean } | undefined;
  let snapshot = $state<Snapshot>(),
    page = $state('Overview'),
    alternate = $state(false),
    open = $state(false),
    theme = $state('system'),
    busy = $state(false);
  let error = $state(''),
    projectCreated = $state(''),
    now = $state(Date.now()),
    offline = $state(false),
    revision = $state('');
  let clockOffset = 0;
  let draft = $state<Settings>({}),
    values = $state<Record<string, string>>({});
  let panel = $state<'alerts' | 'traffic' | 'access' | 'new' | 'guide' | 'search'>(),
    member = $state<User>(),
    compact = $state(false);
  let slug = $state(''),
    platform = $state('x86_64-linux'),
    publicKey = $state('');
  type Confirmation = {
    title: string;
    detail: string;
    label: string;
    apply: () => void;
    danger?: boolean;
  };
  let reviewedFailure = $state<string>();
  let challenge = $state<Confirmation>(),
    epoch = 0;
  const maintenance = [
    ['Monitoring', 'check', 'Run watchdog', 'The watchdog may restart unhealthy services.'],
    [
      'Backups',
      'backup',
      'Back up now',
      'Use the current backup destination and saved station settings.',
    ],
    ['Notifications', 'notify', 'Test alert', 'Send a test message to the active ntfy topic.'],
  ];
  const roleIcons = { Admin: ShieldCheck, Operator: Wrench, Viewer: Eye };
  const maintenanceIcons: Record<string, typeof Activity> = {
    check: Activity,
    backup: DatabaseBackup,
    notify: BellRing,
  };
  const task = $derived(maintenance.find(([tab]) => tab === page));
  function radioAlerts(state?: Snapshot) {
    return {
      issues: (state?.inventory?.devices ?? []).filter((d) => d.problem || d.dvb),
      missingRadios:
        state?.mode === 'live' ? missingReceivers(state.settings, state.inventory) : [],
    };
  }
  const { issues, missingRadios } = $derived(radioAlerts(snapshot));
  function closePanels() {
    if (panel === 'new' && !offline) error = '';
    open = false;
    panel = undefined;
    member = undefined;
    flow = undefined;
    following = undefined;
    flowError = '';
    challenge = undefined;
  }
  const admin = $derived(snapshot?.user?.role === 'Admin');
  const preferences = $derived(snapshot?.preferences ?? defaults);
  const viewer = $derived(snapshot?.user?.role === 'Viewer');
  const demo = $derived(snapshot?.mode === 'demo'),
    project = $derived(snapshot?.mode === 'project');
  const diff = $derived(changesBetween(snapshot?.settings || {}, draft));
  const replacements = $derived(Object.keys(values).filter((k) => values[k]));
  const count = $derived(Object.keys(diff).length + replacements.length);
  let frame = $state.raw<RadarFrame>();
  let pendingRefresh = false;
  let fetching = 0;
  let nextRefresh = 0;
  let scheduled: ReturnType<typeof setTimeout> | undefined;
  function refreshIfNeeded() {
    if (busy || fetching || (document.hidden && !running)) return;
    if ((snapshot?.user || offline) && (pendingRefresh || Date.now() >= nextRefresh))
      void refresh();
  }
  function stationChanged() {
    pendingRefresh = true;
    // A single atomic write can produce several filesystem events.
    clearTimeout(scheduled);
    scheduled = setTimeout(refreshIfNeeded, 75);
  }
  const account = $derived(
    snapshot?.user ? JSON.stringify([snapshot.mode, snapshot.user.name, snapshot.user.role]) : '',
  );
  $effect(() => {
    if (account) return feedback.connect(account);
  });
  const streamKey = $derived(snapshot?.stream ? account : '');
  $effect(() => {
    if (streamKey)
      return watchRadar(
        (next) => (frame = next),
        stationChanged,
        () => Date.now() + clockOffset,
      );
  });
  const telemetry = $derived(snapshot?.telemetry && overlayRadar(snapshot.telemetry, frame));
  const receiver = $derived(telemetry?.localReceiver);
  const job = $derived(snapshot?.job);
  const running = $derived(inProgress(job));
  const timed = $derived(
    !!job?.deadline && (job.stage === 'testing' || job.stage === 'activating'),
  );
  const flowJob = $derived(flow === 'job' && job?.id === following ? job : undefined);
  // Acknowledging alerts clears only the badge. Resolved issues are forgotten
  // so a later recurrence is visible again, even if the count has not changed.
  const alertIds = $derived([
    ...(snapshot?.telemetry?.alerts ?? []).map((a) => 'station:' + a),
    ...issues.map((d) => JSON.stringify(['usb', d.port, d.problem, d.dvb, d.serial])),
    ...missingRadios.map((r) => JSON.stringify(['missing', r.band, r.serial])),
  ]);
  const alertCount = $derived(alertIds.length);
  let seen = $state.raw<string[]>([]);
  let bell = $state<HTMLButtonElement>();
  let recent = $state(false);
  function openNotices(history = false) {
    // A pop-up disappears on open. Return focus to the persistent bell on close.
    bell?.focus({ preventScroll: true });
    feedback.visible = [];
    recent = history;
    panel = 'alerts';
  }
  const unseen = $derived(alertIds.filter((id) => !seen.includes(id)).length);
  function forgetResolved() {
    if (seen.length) seen = seen.filter((id) => alertIds.includes(id));
  }
  const stale = $derived(!!revision && snapshot?.revision !== revision);
  const problem = $derived(
    stale
      ? 'Settings changed elsewhere. Reload settings before editing.'
      : running && flow !== 'job'
        ? 'Finish the current deployment before starting another.'
        : invalid(draft),
  );
  const missing = $derived(
    required(draft).filter((k) => !snapshot?.keys?.includes(k) && !values[k]),
  );
  function allowed(p: string) {
    if (!snapshot?.user) return true;
    return viewer
      ? ['Overview', 'Applications', 'My account'].includes(p)
      : admin || !['Users', 'Secrets', 'Setup'].includes(p);
  }
  let credentialFilter = $state<{ query: string; keys?: string[] }>({ query: '' });
  function dismissGuide(destination?: string) {
    panel = undefined;
    if (snapshot?.welcome) {
      snapshot.welcome = false;
      void api('finishGuide').catch(() =>
        feedback.show(
          'Could not save your guide preference. It may open again next time.',
          'error',
        ),
      );
    }
    if (destination) go(destination);
  }
  let sourceOpen = $state(false);
  function go(p: string, keys?: string[]) {
    sourceOpen = p === 'Radar source';
    if (sourceOpen) p = 'Overview';
    appEditor = '';
    feederEditor = '';
    alternate = p === 'Location';
    if (alternate) p = 'Receiver';
    page = descriptions[p] && Object.hasOwn(descriptions, p) && allowed(p) ? p : 'Overview';
    // The history now shows these same notices. Pop-ups can cover its controls.
    if (page === 'Notifications') feedback.visible = [];
    else feedback.visible = feedback.visible.filter((notice) => notice.tone !== 'success');
    if (page === 'Secrets') credentialFilter = { query: '', keys };
    closePanels();
    if (page === 'Changes' && job?.stage === 'failed') reviewedFailure = job.id ?? 'current';
    if (!offline) error = '';
    location.hash = encodeURIComponent(page);
    window.scrollTo(0, 0);
  }
  let jump = $state(0);
  let appEditor = $state('');
  let feederEditor = $state('');
  function search() {
    open = false;
    panel = 'search';
  }
  function shortcut(event: KeyboardEvent) {
    if (
      event.defaultPrevented ||
      event.isComposing ||
      event.altKey ||
      event.shiftKey ||
      !(event.ctrlKey || event.metaKey) ||
      event.key.toLowerCase() !== 'k'
    )
      return;
    if (
      !snapshot?.user ||
      document.querySelector('dialog[open], [role="combobox"][aria-expanded="true"]')
    )
      return;
    event.preventDefault();
    search();
  }
  async function locate(item: Destination) {
    if (item.target === 'radar-source') return go('Radar source');
    go(item.page);
    alternate = !!item.alternate;
    if (item.page === 'Applications' && item.target && !viewer) {
      const key = item.target.replace(/^edit-/, '');
      appEditor =
        Object.keys(apps).find((name) => name === key || apps[name].settings.includes(key)) ?? '';
      if (appEditor) return;
    }
    if (item.page === 'Feeders' && item.target && !viewer) {
      const key = item.target.replace(/^edit-/, '');
      feederEditor = Object.keys(feeds).find((name) => feederSettings(name).includes(key)) ?? '';
    }
    // Reset local filters even when jumping within the current page. Drafts live here.
    jump++;
    await tick();
    const field = item.target && document.getElementById(item.target);
    const target = field || document.querySelector<HTMLElement>('main h1');
    if (!target) return;
    if (field) {
      field.scrollIntoView({ block: 'center' });
      if (matchMedia('(prefers-reduced-motion:no-preference)').matches) {
        field
          .closest('.field,.key,.route,.network')
          ?.animate([{ backgroundColor: 'var(--tint)' }, { backgroundColor: 'transparent' }], {
            duration: 850,
            easing: 'ease-out',
          });
      }
      if (field.matches(':disabled')) {
        const row = field.closest<HTMLElement>('.key');
        if (row) {
          row.tabIndex = -1;
          row.focus({ preventScroll: true });
          return;
        }
      }
    }
    target.focus({ preventScroll: true });
  }
  let decoration = $state<{ name: 'snow' | 'flyby' }>();
  function play(name: 'snow' | 'flyby') {
    closePanels();
    decoration = { name };
  }
  // The first edit adds the review bar while a field may already have focus.
  function keepFieldVisible(bar: HTMLElement) {
    function reveal() {
      const control = document.activeElement;
      if (
        control?.matches('main input, main button') &&
        !control.closest('dialog') &&
        control.getBoundingClientRect().bottom > bar.getBoundingClientRect().top - 4
      ) {
        control.scrollIntoView({ block: 'nearest' });
      }
    }
    const frame = requestAnimationFrame(reveal);
    document.addEventListener('focusin', reveal);
    return () => {
      cancelAnimationFrame(frame);
      document.removeEventListener('focusin', reveal);
    };
  }
  function setTheme(value: string) {
    theme = value;
    document.documentElement.dataset.theme = value;
    try {
      localStorage.setItem('adsb-theme', value);
    } catch {
      feedback.show('Appearance will reset when you close this tab.', 'error');
    }
  }
  function reset() {
    draft = { ...snapshot!.settings };
    values = {};
    revision = snapshot!.revision;
  }
  const demoKey = (user: User) => 'adsb-demo-preferences-' + user.role;
  async function manageAccount(action: AccountAction) {
    if (!snapshot?.user || busy) throw new Error('Wait for the current action to finish.');
    const user = snapshot.user;
    if (demo) {
      if (action.op !== 'preferences' || !validPreferences(action.patch))
        throw new Error('Invalid personal preferences.');
      const next = { ...preferences, ...action.patch };
      try {
        sessionStorage.setItem(demoKey(user), JSON.stringify(next));
      } catch {
        feedback.show('Demo preferences will reset when you reload.', 'error');
      }
      snapshot.preferences = next;
      return;
    }
    // Don't rebuild, refresh station drafts or send account data to the worker.
    busy = true;
    epoch++;
    try {
      const { op, ...data } = action;
      const result = await api(op, { ...data, account: user.name });
      if (snapshot.user !== user) return;
      if (result.preferences) snapshot.preferences = result.preferences;
      if (result.session) snapshot.session = result.session;
    } finally {
      busy = false;
    }
  }
  function review(view: Review = 'review') {
    closePanels();
    flow = view;
    if (view === 'job') following = job?.id;
  }
  function showUpdates(previous: Snapshot, fresh: Snapshot) {
    const next = fresh.job;
    const earlier = previous.job;
    const changed = earlier.stage !== next.stage || earlier.id !== next.id;
    if (flow === 'job' && following !== next.id) {
      closePanels();
      feedback.show('The deployment changed. Check the current status in Changes.', 'info');
    }
    if (next.stage !== 'failed') reviewedFailure = undefined;
    if (changed && next.stage === 'failed') {
      if (
        submission &&
        submission.id === next.id &&
        submission.revision === fresh.revision &&
        !count
      ) {
        draft = submission.settings;
        if (submission.hasKeys) flowError = 'Re-enter credential replacements before trying again.';
      }
      if (flow === 'job' || page === 'Changes') reviewedFailure = next.id ?? 'current';
      if (flow !== 'job')
        feedback.show(
          next.outcome === 'expired'
            ? outcomes.expired
            : 'Deployment failed. Open Changes for details.',
          'error',
        );
    }
    if (
      changed &&
      next.stage === 'idle' &&
      (inProgress(earlier) || flow === 'job' || next.outcome)
    ) {
      if (flow === 'job') closePanels();
      feedback.show(
        next.outcome ? outcomes[next.outcome] : 'Deployment finished.',
        next.outcome ? 'success' : 'info',
      );
    }
    if (next.stage !== 'building' || submission?.id !== next.id) submission = undefined;
    if (changed && next.stage === 'ready' && flow !== 'job')
      feedback.show('Build passed. Ready to test.', 'info');
    if (!fresh.user || fresh.user.role === 'Viewer') return;
    const warnings = radioAlerts(fresh);
    const addedRadios =
      warnings.missingRadios.filter(
        (d) => !missingRadios.some((old) => old.band === d.band && old.serial === d.serial),
      ).length +
      warnings.issues.filter(
        (d) =>
          !issues.some(
            (old) => old.port === d.port && old.problem === d.problem && old.dvb === d.dvb,
          ),
      ).length;
    const added =
      addedRadios +
      fresh.telemetry.alerts.filter((a) => !previous.telemetry.alerts.includes(a)).length;
    if (added)
      feedback.show(
        added === 1
          ? addedRadios
            ? 'New receiver warning. Open the bell for details.'
            : 'New station alert. Open the bell for details.'
          : added + ' new station alerts.',
        'info',
      );
    if (
      fresh.user.role === 'Admin' &&
      fresh.proposals.some((p) => !previous.proposals.some((other) => other.id === p.id))
    )
      feedback.show('New proposal available in Changes.', 'info');
  }
  async function scan() {
    if (!snapshot?.user || viewer) return;
    const current = ++epoch;
    error = '';
    try {
      const inventory = await api('scan');
      if (epoch !== current) return;
      snapshot.inventory = inventory;
      forgetResolved();
      const total = inventory.devices.length;
      if (inventory.source === 'unavailable') feedback.show('USB scan unavailable.', 'error');
      else if (issues.length || missingRadios.length)
        feedback.show('USB scan found receiver warnings. Open the bell for details.', 'info');
      else if (!total) feedback.show('No USB receivers detected.', 'info');
      else feedback.show(total + (total === 1 ? ' receiver detected.' : ' receivers detected.'));
    } catch (e) {
      if (epoch === current) feedback.show((e as Error).message, 'error');
    }
  }
  async function refresh() {
    fetching++;
    pendingRefresh = false;
    const current = ++epoch;
    try {
      const fresh: Snapshot = await api('state');
      if (epoch !== current) return;
      // A trial uses the station's deadline, even on a phone with a different clock.
      const received = Date.now();
      now = fresh.serverTime ?? received;
      clockOffset = now - received;
      const identityChanged =
        !fresh.user ||
        fresh.user.role !== snapshot?.user?.role ||
        fresh.user.name !== snapshot?.user?.name;
      if (identityChanged) {
        alternate = false;
        values = {};
        draft = {};
        revision = '';
        reviewedFailure = undefined;
        closePanels();
        feedback.clear();
        decoration = undefined;
        seen = [];
        submission = undefined;
        projectCreated = '';
      } else if (snapshot) {
        showUpdates(snapshot, fresh);
        if (offline) feedback.show('Dashboard reconnected.');
      }
      if (fresh.mode === 'demo' && fresh.user) {
        fresh.preferences = identityChanged ? defaults : preferences;
        if (identityChanged) {
          try {
            fresh.preferences = readPreferences(sessionStorage.getItem(demoKey(fresh.user)));
          } catch {
            /* Use defaults when browser storage is disabled. */
          }
        }
      }
      const reload = !revision || !count;
      if (offline) error = '';
      snapshot = fresh;
      forgetResolved();
      offline = false;
      if (reload && fresh.user) reset();
      if (!allowed(page)) go('Overview');
      if (identityChanged && fresh.user && fresh.welcome && !inProgress(fresh.job)) panel = 'guide';
    } catch (e) {
      if (current === epoch) {
        if (!snapshot?.user) error = (e as Error).message;
        offline = true;
      }
    } finally {
      fetching--;
      nextRefresh = Date.now() + (running ? 3000 : offline ? 5000 : 15000);
    }
  }
  async function reconnect() {
    if (busy) return;
    busy = true;
    try {
      await refresh();
    } finally {
      busy = false;
    }
  }
  async function run(op: string, data: object = {}, message = '') {
    if (busy) return;
    busy = true;
    epoch++;
    error = '';
    flowError = '';
    challenge = undefined;
    try {
      const result = await api(op, data);
      if (op === 'new') {
        closePanels();
        publicKey = '';
        slug = '';
        projectCreated = result.message;
      }
      if (op === 'export') {
        const link = document.createElement('a');
        link.href = URL.createObjectURL(
          new Blob([JSON.stringify(result)], { type: 'application/json' }),
        );
        link.download = 'adsb-station-export.json';
        link.click();
        setTimeout(() => URL.revokeObjectURL(link.href), 1000);
      }
      const starting = (op === 'prepare' && !project) || op === 'undo';
      if (starting) {
        following = result.id;
        flow = 'job';
        if (op === 'prepare') {
          // Only remember non-secret settings while the worker validates this build.
          submission = {
            id: result.id,
            settings: { ...draft },
            revision,
            hasKeys: !!replacements.length,
          };
        }
      } else if (op === 'prepare' || op === 'propose') closePanels();
      const clear = ['role', 'logout', 'prepare', 'propose', 'login'].includes(op);
      if (clear) {
        values = {};
        if (snapshot?.user) reset();
      }
      await refresh();
      if (op === 'logout' || op === 'role') go('Overview');
      if (op === 'new') feedback.show('Project created.');
      else if (op === 'export') feedback.show('Configuration download started.');
      else if (op === 'dismiss') feedback.show('Proposal closed.');
      else if (op === 'action' || message) feedback.show(message || result.message);
    } catch (e) {
      const message = (e as Error).message;
      if (flow) {
        flowError = message;
        await refresh();
      } else if (!snapshot?.user || panel === 'new') error = message;
      else {
        feedback.show(message, 'error');
        if (op === 'action') await refresh();
      }
    } finally {
      busy = false;
    }
  }
  function submit() {
    if (problem || !count || offline || (admin && !demo && !project && missing.length)) return;
    const keys = Object.fromEntries(replacements.map((k) => [k, demo ? 'sample' : values[k]]));
    run(
      admin ? 'prepare' : 'propose',
      { settings: draft, revision, ...(admin ? { keys } : {}) },
      !admin
        ? 'Proposal sent to the administrator.'
        : project
          ? 'Changes saved to this project.'
          : '',
    );
  }
  function ask(title: string, detail: string, label: string, apply: () => void, danger = false) {
    challenge = { title, detail, label, apply, danger };
  }
  function deployment(op: DeploymentAction) {
    if (offline || !admin || busy) return;
    if (op === 'undo') {
      if (!count && !running && job?.undo) run(op, { revision });
    } else if (flowJob?.id && inProgress(flowJob)) {
      run(op, { id: flowJob.id });
    }
  }
  function discardDraft() {
    closePanels();
    reset();
    feedback.show('Draft discarded.', 'info');
  }
  function discard() {
    if (!count) return reset();
    ask(
      'Discard draft?',
      'All unsaved settings and secret replacements in this tab will be lost.',
      'Discard changes',
      discardDraft,
      true,
    );
  }
  function leave(op: 'logout' | 'role', data = {}) {
    const apply = () => run(op, data);
    if (!count) return apply();
    ask(
      'Leave this draft?',
      'Unsaved settings and secret replacements will be lost.',
      op === 'role' ? 'Switch role' : 'Sign out',
      apply,
      true,
    );
  }
  function maintain(id: string, label: string, detail: string) {
    const test = id === 'notify';
    // Bind the send to the saved configuration shown when this dialog opened.
    const action = test ? { action: id, revision: snapshot!.revision } : { action: id };
    if (test) {
      detail = demo
        ? 'Preview a test alert in the dashboard. No notification will be sent.'
        : 'Send one test alert to the saved ntfy topic “' +
          snapshot!.settings.topic +
          '”.' +
          (draft.topic !== snapshot!.settings.topic ? ' Your draft topic will not be used.' : '') +
          (!snapshot!.settings.alerts ? ' Automatic alerts will stay off.' : '');
    }
    ask(label, detail, test ? (demo ? 'Simulate alert' : 'Send test alert') : label, () =>
      run(
        'action',
        action,
        demo ? (test ? 'Test alert simulated. No message was sent.' : 'Action simulated.') : '',
      ),
    );
  }
  async function access(op: string, data: object) {
    const result = await api(op, data);
    await refresh();
    if (op === 'manage') feedback.show('Account access updated.');
    return result;
  }
  onMount(() => {
    const narrow = window.matchMedia('(max-width:960px)');
    const resize = () => {
      compact = narrow.matches;
      open = false;
    };
    resize();
    narrow.addEventListener('change', resize);
    try {
      feedback.quiet = localStorage.getItem('adsb-quiet') === 'true';
    } catch {
      /* Use default preference. */
    }
    const browserPreference = (event: StorageEvent) => {
      if (event.key === 'adsb-theme' || event.key === null) {
        theme = event.newValue === 'dark' || event.newValue === 'light' ? event.newValue : 'system';
        document.documentElement.dataset.theme = theme;
      }
      if (event.key === 'adsb-quiet' || event.key === null)
        feedback.applyQuiet(event.newValue === 'true');
    };
    window.addEventListener('storage', browserPreference);
    theme = document.documentElement.dataset.theme || 'system';
    const hash = () => {
      try {
        const p = decodeURIComponent(location.hash.slice(1));
        if (p !== page) go(p);
      } catch {
        go('Overview');
      }
    };
    hash();
    void refresh();
    window.addEventListener('hashchange', hash);
    const timer = setInterval(() => {
      now = Date.now() + clockOffset;
      refreshIfNeeded();
    }, 1000);
    return () => {
      clearTimeout(scheduled);
      narrow.removeEventListener('change', resize);
      clearInterval(timer);
      window.removeEventListener('hashchange', hash);
      window.removeEventListener('storage', browserPreference);
    };
  });
</script>

<svelte:window onkeydown={shortcut} />
<svelte:head><title>{page} · ADSB-NIX</title></svelte:head>

{#snippet brand()}
  {#snippet mark()}
    <img src="/dashboard/icon.svg" width="31" height="31" alt="" />ADSB–NIX
  {/snippet}
  {#if snapshot?.user}
    <button
      class="brand"
      title="Launch a paper plane"
      aria-label="ADSB–NIX · Launch a paper plane"
      onclick={() => play('flyby')}
    >
      {@render mark()}
    </button>
  {:else}
    <div class="brand">{@render mark()}</div>
  {/if}
{/snippet}
{#if !snapshot?.user}
  <SignIn {snapshot} {busy} {brand} bind:error login={(credentials) => run('login', credentials)} />
{:else}
  {const user = $derived(snapshot.user)}
  {const t = $derived(telemetry!)}
  {const activity = $derived(aircraftActivity(t, offline && frame?.status !== 'live'))}
  <div
    class={{ dashboard: true, reduced: preferences.reduceMotion }}
    data-traffic={activity.band.name}
    style:--activity-day={activity.band.day}
    style:--activity-night={activity.band.night}
  >
    {#if decoration}
      {#key decoration}<HeaderFlight
          effect={decoration.name}
          done={() => (decoration = undefined)}
        />{/key}
    {/if}
    <Navigation
      {user}
      displayName={preferences.displayName}
      {page}
      {demo}
      {compact}
      bind:open
      {count}
      proposals={snapshot.proposals.length}
      {brand}
      {go}
      {allowed}
      onsearch={search}
      onguide={() => {
        open = false;
        panel = 'guide';
      }}
      onrole={(role) => leave('role', { role })}
      onlogout={() => leave('logout')}
    />
    <div class="workspace">
      <header>
        <button
          class="icon mobile"
          aria-label="Menu"
          aria-expanded={open}
          aria-haspopup="dialog"
          onclick={() => (open = true)}
        >
          <Menu size={22} />
        </button>
        <div class="station">
          <i
            class={{
              offline: offline || receiver === 'stale' || (frame && frame.status !== 'live'),
              demo,
            }}
          ></i>
          <b>{snapshot.settings.name}</b>
          <small>
            {offline
              ? 'Disconnected'
              : demo
                ? 'Demo'
                : frame && frame.status !== 'live'
                  ? 'RX offline'
                  : receiver === 'streaming'
                    ? 'Local RX'
                    : receiver === 'stale'
                      ? 'RX offline'
                      : project
                        ? 'Local project'
                        : 'Live'}
          </small>
        </div>
        <div class="grow"></div>
        {#if !project || receiver}
          <AircraftActivity
            {activity}
            {demo}
            open={panel === 'traffic'}
            show={() => (panel = 'traffic')}
            close={closePanels}
          />
        {/if}
        <time>
          {clockTime(now, preferences.clock)}
          {preferences.clock === 'utc' ? 'UTC' : 'local'}
        </time>
        <div class="seg theme" role="group" aria-label="Appearance">
          {#each ['Light', 'Dark', 'System'] as item, i}
            {const Icon = $derived([Sun, Moon, Monitor][i])}
            <button
              title={item}
              aria-label={item}
              aria-pressed={theme === item.toLowerCase()}
              class={{ chosen: theme === item.toLowerCase() }}
              onclick={() => setTheme(item.toLowerCase())}
            >
              <Icon size={16} />
            </button>
          {/each}
        </div>
        <button
          class="icon alerts"
          bind:this={bell}
          title={viewer ? 'Browser notifications' : 'Station alerts and browser notifications'}
          aria-label={viewer ? 'Browser notifications' : 'Station alerts'}
          aria-haspopup="dialog"
          aria-describedby={viewer ? undefined : 'alert-count'}
          onclick={() => openNotices()}
        >
          <Bell size={19} />
          {#if unseen && !viewer}
            <span class="alert-badge" aria-hidden="true" data-count={unseen > 9 ? '9+' : unseen}
            ></span>
          {/if}
        </button>
        {#if !viewer}
          <span id="alert-count" hidden>
            {alertCount} active station {alertCount === 1 ? 'alert' : 'alerts'}
          </span>
        {/if}
      </header>
      <main class="stack">
        <div class="row heading">
          <div>
            <h1 tabindex="-1">{page === 'Overview' ? 'Station overview' : page}</h1>
            {#if page !== 'Overview'}<p>{descriptions[page]}</p>
            {:else if receiver}<p>
                Local 1090 MHz receiver · Settings are saved to this checkout. Deploy to apply them
                to the station.
              </p>
            {:else if project}<p>
                Editing this checkout. Changes stay local until you deploy.
              </p>{/if}
          </div>
          {#if page === 'Changes' || page === 'Activity'}
            <button
              class="secondary"
              onclick={() => go(page === 'Changes' ? 'Activity' : 'Changes')}
            >
              {#if page === 'Changes'}<History size={15} />View activity{:else}<GitPullRequest
                  size={15}
                />View changes{/if}
            </button>
          {:else if page === 'Users'}
            <button class="primary" onclick={() => (panel = 'access')}>
              <UserPlus size={16} />Invite user
            </button>
          {:else if task && !project}
            {const TaskIcon = $derived(maintenanceIcons[task[1]])}
            <button
              class="secondary"
              disabled={busy || running || offline}
              onclick={() => task && maintain(task[1], task[2], task[3])}
            >
              <TaskIcon size={15} />{task[2]}
            </button>
          {:else if page === 'Overview' || page === 'Receiver'}
            <div class="heading-tools">
              {#if !project || receiver}
                <Reception
                  input={selectedSource(snapshot.settings)}
                  link={t.inputStatus}
                  metrics={t.metrics}
                  {now}
                  {demo}
                  offline={(offline && frame?.status !== 'live') ||
                    receiver === 'stale' ||
                    (frame != null && frame.status !== 'live')}
                  configure={viewer || page === 'Receiver' ? undefined : () => go('Receiver')}
                />
              {/if}
              {#if page === 'Overview'}<button
                  class="refresh"
                  aria-busy={busy}
                  aria-label="Refresh"
                  onclick={async () => {
                    const online = !offline;
                    const previous = feedback.recent[0]?.id;
                    await reconnect();
                    if (online && !offline && previous === feedback.recent[0]?.id)
                      feedback.show('Station data refreshed.');
                  }}
                  disabled={busy}
                >
                  <RefreshCw size={15} />Refresh
                </button>{/if}
            </div>
          {/if}
        </div>
        {#if offline}
          <div class="banner bad" role="alert">
            <span>Connection lost. Showing the last known status while we retry.</span>
            <button class="link" disabled={busy} onclick={reconnect}>Retry now</button>
          </div>
        {/if}
        {#if stale}<div class="banner bad">
            Configuration changed elsewhere.<button onclick={discard}>Reload settings</button>
          </div>{/if}
        {#if job?.stage === 'failed' && page === 'Changes'}
          <div class="banner bad">
            <div>
              <b>{job.outcome === 'expired' ? 'Test timed out' : 'Last deployment failed'}</b>
              {#if job.message || job.outcome === 'expired'}<p>
                  {job.message || outcomes.expired}
                </p>{/if}
              {#if job.modified?.length}
                <p>
                  Attempted changes · {job.modified
                    .map((k) => fields[k]?.label || secrets[k] || k)
                    .join(', ')}
                </p>
              {/if}
            </div>
          </div>
        {:else if job?.stage === 'failed' && reviewedFailure !== (job.id ?? 'current') && !viewer}
          <button class="banner bad" onclick={() => go('Changes')}>
            {job.outcome === 'expired' ? 'Trial expired' : 'Last deployment failed'} · View details <ChevronRight
              size={16}
            />
          </button>
        {/if}
        {#if page === 'Overview'}
          {#if project && admin && !receiver}<button class="banner" onclick={() => go('Setup')}>
              Open the installation checklist <ChevronRight size={16} />
            </button>{/if}
          {#key account}
            <Overview
              bind:sourceOpen
              {scan}
              state={snapshot}
              {t}
              stream={frame?.status}
              aircraft={activity.count}
              {go}
            />
          {/key}
        {:else if page === 'My account'}
          {#key account}
            <MyAccount
              {user}
              {preferences}
              session={snapshot.session}
              {demo}
              {theme}
              {setTheme}
              disabled={busy || offline}
              save={manageAccount}
              showNotices={() => openNotices(true)}
            />
          {/key}
        {:else if page === 'GPS' && !viewer}
          {#key account}
            <GPS
              {snapshot}
              bind:values
              {go}
              {stationChanged}
              stationTime={() => Date.now() + clockOffset}
            >
              <SettingsPanel {scan} {page} bind:draft bind:values state={snapshot} {go} {missing} />
            </GPS>
          {/key}
        {:else if page === 'Feeders'}
          {#key user.name + user.role + jump}
            <Feeders {snapshot} bind:editor={feederEditor} bind:draft bind:values {go} />
          {/key}
        {:else if page === 'Applications'}
          {#key user.name + user.role}
            <Applications {snapshot} bind:editor={appEditor} bind:draft bind:values {scan} {go} />
          {/key}
        {:else if page === 'Secrets' && admin}
          <Secrets {snapshot} {missing} bind:values {go} bind:filter={credentialFilter} />
        {:else if page === 'Setup'}
          {#if projectCreated}
            <div class="banner" role="status">
              {projectCreated}<button
                class="icon"
                aria-label="Dismiss"
                onclick={() => (projectCreated = '')}
              >
                <X size={16} />
              </button>
            </div>
          {/if}
          <Setup
            {snapshot}
            {count}
            {go}
            guide={() => (panel = 'guide')}
            create={() => {
              error = '';
              panel = 'new';
            }}
          />
        {:else if page === 'Users'}
          <section class="card stack">
            <h2 class="section-title"><Users size={17} />Station accounts</h2>
            <p>
              Viewers see status. Operators run maintenance and propose changes. Admins approve
              deployments and manage keys.
            </p>
            {#each demo ? [user, ...snapshot.users] : snapshot.users as account (account.name)}
              {const RoleIcon = $derived(roleIcons[account.role])}
              <div class="field account">
                <b
                  class="person"
                  data-initials={account.name
                    .split(/\s+/)
                    .slice(0, 2)
                    .map((word) => word.charAt(0))
                    .join('')
                    .toUpperCase()}
                >
                  {account.name}{#if account.name === user.name}
                    <small>You</small>{/if}
                </b>
                <span class="identity"><RoleIcon size={15} />{account.role}</span>
                {#if account.name !== user.name}
                  <button
                    class="secondary"
                    aria-label={'Manage ' + account.name}
                    onclick={() => {
                      member = account;
                      panel = 'access';
                    }}
                  >
                    <UserCog size={15} />Manage
                  </button>
                {/if}
              </div>
            {/each}
          </section>
        {:else if page === 'Changes'}
          <Changes
            {snapshot}
            {diff}
            {replacements}
            {missing}
            {problem}
            {busy}
            {offline}
            {go}
            review={() => review()}
            {discard}
            {locate}
            revert={(key) => {
              if (Object.hasOwn(fields, key)) draft[key] = snapshot!.settings[key];
              else delete values[key];
            }}
            restore={() => review('restore')}
            download={() => run('export')}
            load={(proposal) => {
              draft = { ...proposal.settings };
              review();
            }}
            dismiss={(proposal) =>
              ask(
                'Close proposal #' + proposal.id + '?',
                'Remove the proposal from ' + proposal.name + ' without applying it.',
                'Close proposal',
                () => run('dismiss', { id: proposal.id }),
                true,
              )}
          />
        {:else if page === 'Activity'}
          <ActivityLog
            recent={snapshot.activity}
            fetchPage={(before) => api('activity', { before })}
          />
        {:else}
          {#key page + user.role + user.name + jump}
            <SettingsPanel
              {scan}
              {page}
              bind:alternate
              bind:draft
              bind:values
              state={snapshot}
              {go}
              {missing}
            >
              {#snippet context()}
                {#if page === 'Monitoring'}
                  <section class="card stack">
                    <h2 class="section-title"><TriangleAlert size={17} />Active alerts</h2>
                    <StationAlerts {t} {project} {admin} {issues} {missingRadios} {missing} {go} />
                    {#if snapshot}
                      <ApplicationShortcuts {snapshot} {go} services={['grafana', 'prometheus']} />
                    {/if}
                  </section>
                {:else if page === 'Backups' || page === 'Updates' || page === 'AI & ML'}
                  <StationDetails
                    {page}
                    {t}
                    {project}
                    editImage={(key) =>
                      locate({ page: 'Updates', alternate: true, target: 'edit-' + key })}
                  />
                {/if}
                {#if page === 'Services'}
                  <ServiceList {go} services={t.unit} disabled={busy || running} {maintain} />
                {/if}
              {/snippet}
            </SettingsPanel>
          {/key}
        {/if}
      </main>
      {#if running && job && !viewer}
        <footer
          class="footer row progress"
          aria-label="Current deployment"
          {@attach keepFieldVisible}
        >
          <div class="inline">
            {#if timed}
              <Clock3 size={16} /><span class="detail">Automatic rollback in</span><b role="timer">
                {remaining(job, now)}
              </b>
            {:else}
              {#if job.stage !== 'ready'}<LoaderCircle size={16} />{/if}
              <span role="status">{titles[job.stage]}</span>
            {/if}
          </div>
          {#if admin}
            <button class="primary" onclick={() => review('job')} aria-haspopup="dialog">
              Resume deployment <ChevronRight size={16} />
            </button>
          {:else}<small>Administrator deployment</small>{/if}
        </footer>
      {:else if count && page !== 'Changes'}
        <footer class="footer row" aria-label="Pending changes" {@attach keepFieldVisible}>
          <span aria-live="polite">
            {count} unsaved<span class="detail">
              {count === 1 ? ' change' : ' changes'} in this tab
            </span>
          </span>
          <button class="primary" onclick={() => review()} aria-haspopup="dialog">
            Review changes <ChevronRight size={16} />
          </button>
        </footer>
      {/if}
      {#if !flow && !panel && !challenge && !open}
        <ToastStack open={() => openNotices(true)} />
      {/if}
    </div>
    {#if flow && !viewer}
      <Deployment
        {snapshot}
        view={flow}
        job={flowJob}
        {diff}
        {replacements}
        {missing}
        {problem}
        {busy}
        error={flowError}
        {offline}
        {now}
        close={closePanels}
        discard={discardDraft}
        review={() => review()}
        {submit}
        act={deployment}
        {go}
        {reconnect}
      />
    {:else if challenge}
      <Modal
        title={challenge.title}
        context={demo ? 'Demo · ' + page : page}
        close={() => (challenge = undefined)}
      >
        <p>{challenge.detail}</p>
        {#snippet footer()}
          <button class="secondary" data-initial onclick={() => (challenge = undefined)}>
            Cancel
          </button>
          <button
            class={{ primary: true, danger: challenge?.danger }}
            disabled={busy}
            onclick={() => {
              const decision = challenge;
              challenge = undefined;
              decision?.apply();
            }}
          >
            {challenge?.label}
          </button>
        {/snippet}
      </Modal>
    {:else if panel === 'guide'}
      <StationGuide {snapshot} close={() => dismissGuide()} open={dismissGuide} />
    {:else if panel === 'new' && project && admin}
      <Modal title="Create an independent station" context="Setup" {busy} close={closePanels}>
        <p>
          Start in a separate folder with fresh encryption keys and sharing off. Your current
          project stays intact. Requires SOPS and age.
        </p>
        <form
          id="new-station"
          class="modal-form"
          onsubmit={(e) => {
            e.preventDefault();
            run('new', { slug, platform, public: publicKey });
          }}
        >
          <label>
            Project name<input data-initial required bind:value={slug} placeholder="my-receiver" />
          </label>
          <div>
            <label for="platform">Hardware</label>
            <Dropdown
              id="platform"
              label="Hardware"
              value={platform}
              options={[
                { value: 'x86_64-linux', label: 'PC · 64-bit UEFI' },
                { value: 'aarch64-linux', label: 'Raspberry Pi 4/5 · ARM64' },
              ]}
              onchange={(value) => (platform = value)}
            />
          </div>
          <label>
            SSH public key<input required bind:value={publicKey} placeholder="ssh-ed25519 …" />
          </label>
        </form>
        {#if error}<p class="bad" role="alert">{error}</p>{/if}
        {#snippet footer()}
          <button class="secondary" disabled={busy} onclick={closePanels}>Cancel</button>
          <button class="primary" form="new-station" disabled={busy}>
            {busy ? 'Creating…' : 'Create project'}
          </button>
        {/snippet}
      </Modal>
    {:else if panel === 'search'}
      <DashboardSearch {allowed} {play} select={locate} close={closePanels} />
    {:else if panel === 'access' && admin}
      <Access {demo} {member} request={access} close={closePanels} />
    {:else if panel === 'alerts' && viewer}
      <Modal title="Browser notifications" close={closePanels}>
        <BrowserNotices compact />
      </Modal>
    {:else if panel === 'alerts' && !viewer}
      <NotificationCenter
        bind:recent
        {snapshot}
        {unseen}
        markSeen={() => (seen = alertIds)}
        {issues}
        {missingRadios}
        {missing}
        {go}
        close={closePanels}
      />
    {/if}
  </div>
{/if}
