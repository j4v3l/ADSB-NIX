<script lang="ts">
  import {
    ArrowRight,
    CircleCheck,
    Compass,
    GitPullRequest,
    PanelsTopLeft,
    RadioTower,
    Radio,
    Radar,
  } from '@lucide/svelte';
  import Modal from './Modal.svelte';
  import type { Snapshot } from './model';
  import { setupStatus } from './setup';

  let {
    snapshot,
    close,
    open,
  }: {
    snapshot: Snapshot;
    close: () => void;
    open: (page: string) => void;
  } = $props();

  let step = $state(0);
  const project = $derived(snapshot.mode === 'project');
  const admin = $derived(snapshot.user?.role === 'Admin');
  const viewer = $derived(snapshot.user?.role === 'Viewer');
  const status = $derived(setupStatus(snapshot));
  const steps = $derived.by(() => {
    const scope = {
      title: 'Read the scope',
      icon: Radar,
      action: 'Open overview',
      page: 'Overview',
      status:
        project && !snapshot.telemetry.localReceiver
          ? 'No local decoder selected'
          : 'Aircraft positions',
      text:
        project && !snapshot.telemetry.localReceiver
          ? 'The project editor shows settings for a future station. Open the installed dashboard on the receiver to watch live traffic.'
          : 'Select the signal bars to check local reception. The header counts aircraft from all sources, even outside the radar range. Find an aircraft in Flights and choose your preferred units and range in My account.',
    };
    const tools = {
      title: 'Open station tools',
      icon: PanelsTopLeft,
      action: 'View applications',
      page: 'Applications',
      status: 'Your access · Viewer',
      text: 'Applications lists the tools enabled on this station. The map and flight board have their own links. Your viewer account can follow flights and check status without changing the station.',
    };
    if (viewer) return [scope, tools];
    const setup = {
      title: 'Identify your radios',
      icon: RadioTower,
      action: 'Open receiver',
      page: 'Receiver',
      status: status.radios,
      text: 'In Receiver, choose your 1090 MHz radio or a network Beast source. Enable 978 MHz UAT only with a second radio. For Airspy, SDRplay, Beast or aircraft messages, open Applications and choose Available.',
    };
    const review = {
      title: !admin
        ? 'Propose a change'
        : project
          ? 'Save your project'
          : 'Test before you keep it',
      icon: GitPullRequest,
      action: 'Open changes',
      page: 'Changes',
      status: !admin
        ? 'Your access · Operator'
        : project
          ? 'Local project'
          : snapshot.mode === 'demo'
            ? 'Simulated deployment'
            : 'NixOS deployment',
      text: !admin
        ? 'Edits stay in this tab. Open Changes to review your draft and submit it to an administrator. Only an administrator can apply a configuration or replace credentials.'
        : project
          ? 'Edits stay in this tab until you review them in Changes and choose Save project. Deploy the saved configuration to the station separately. Setup lists the installation steps.'
          : 'Open Changes to review your draft and build the configuration. Start a test, then check the receiver. Confirm within five minutes to keep it. If you lose access, the station rolls back automatically.',
    };
    if (!admin) return [setup, scope, review];
    return [
      setup,
      {
        title: 'Locate the antenna',
        icon: Compass,
        action: 'Open Location & GPS',
        page: 'Location',
        status: status.position,
        text: 'Use the GPS page to copy a USB receiver fix or enter latitude, longitude and antenna altitude manually. Save all three as a fallback. Leave a saved value blank to keep it.',
      },
      {
        title: 'Choose where to share',
        icon: Radio,
        action: 'Open feeders',
        page: 'Feeders',
        status: status.networks,
        text: 'Sharing is optional. Open Feeders to register with a provider and add its key. Secrets shows which credentials are saved. Values are encrypted when you apply your changes.',
      },
      scope,
      review,
    ];
  });
  const current = $derived(steps[step]);
  const Icon = $derived(current.icon);
</script>

<Modal
  title={step === 0 ? 'Welcome to ' + snapshot.settings.name : current.title}
  context={'Station guide · ' + (step + 1) + ' of ' + steps.length}
  {close}
  guided
>
  <div class="steps" aria-hidden="true">
    {#each steps as _, i}
      <i class={{ active: i <= step }}></i>
    {/each}
  </div>
  {#key step}
    <div class="guide">
      {#if step === 0}<h3>{current.title}</h3>{/if}
      <div class="line"><Icon size={16} />{current.status}</div>
      <p>{current.text}</p>
      <button class="link" onclick={() => open(current.page)}>
        {current.action}<ArrowRight size={14} />
      </button>
    </div>
  {/key}
  {#if step === 0}<small>Reopen Station guide from the sidebar at any time.</small>{/if}
  {#snippet footer()}
    {#if step === 0}
      <button class="link skip" onclick={close}>Skip guide</button>
    {:else}
      <button class="secondary" onclick={() => step--}>Back</button>
    {/if}
    {#if step < steps.length - 1}
      <button class="primary" data-initial onclick={() => step++}>
        Next <ArrowRight size={15} />
      </button>
    {:else}
      <button class="primary" onclick={close}><CircleCheck size={15} />Finish</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .steps {
    display: flex;
    gap: 5px;
  }
  i {
    position: relative;
    flex: 1;
    height: 3px;
    background: var(--border);
  }
  i::after {
    content: '';
    position: absolute;
    inset: 0;
    background: var(--primary);
    transform: scaleX(0);
    transform-origin: left;
  }
  i.active::after {
    transform: scaleX(1);
  }
  @media (prefers-reduced-motion: no-preference) {
    i::after {
      transition: transform 190ms ease-out;
    }
    .guide {
      animation: reveal 170ms ease-out;
    }
  }
  @keyframes reveal {
    from {
      opacity: 0.4;
      transform: translateY(3px);
    }
  }
  h3 {
    font-size: 18px;
    font-weight: 600;
    letter-spacing: -0.025em;
    margin: 0 0 12px;
  }
  .line {
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--primary);
    font-size: 13px;
    font-weight: 560;
    margin-bottom: 10px;
  }
  .guide .link {
    color: var(--primary);
    font-size: 14px;
    margin-top: 14px;
    min-height: 30px;
  }
  small {
    border-top: 1px solid var(--faint);
    padding-top: 13px;
  }
  .skip {
    align-self: center;
    margin-right: auto;
    font-size: 13px;
    min-height: 36px;
  }
</style>
