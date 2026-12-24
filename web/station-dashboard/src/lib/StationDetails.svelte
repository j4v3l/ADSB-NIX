<script lang="ts">
  import {
    Archive,
    Boxes,
    BrainCircuit,
    ChevronDown,
    ChevronRight,
    DatabaseBackup,
    HardDrive,
    PackageOpen,
    Server,
  } from '@lucide/svelte';
  import ServiceIcon, { serviceId } from './ServiceIcon.svelte';
  import { fields, units, type Telemetry } from './model';
  let {
    page,
    t,
    project,
    editImage,
  }: {
    page: string;
    t: Telemetry;
    project: boolean;
    editImage: (key: string) => void;
  } = $props();

  let expanded = $state(false);
  const limit = 5;
  const items = $derived(
    page === 'Backups' ? t.backups : page === 'Updates' ? t.updates : t.models,
  );
  // Backup names are station wall time with no UTC offset. Keep that clock in
  // the display even when the browser is in a different time zone.
  const date = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeZone: 'UTC' });
  function backupTime(name: string) {
    const match = /^adsb-backup-(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)$/.exec(name);
    if (!match) return;
    const day = match.slice(1, 4).join('-');
    const time = match.slice(4).join(':');
    const datetime = day + 'T' + time;
    const stamp = new Date(datetime + 'Z');
    if (Number.isNaN(stamp.valueOf()) || !stamp.toISOString().startsWith(datetime)) return;
    return { day: date.format(stamp), time, datetime };
  }
</script>

<section class="card">
  {#if page === 'Backups'}
    <div class="row list-title">
      <h2 class="section-title"><DatabaseBackup size={17} />Recent backups</h2>
      {#if items.length}<small>Station time</small>{/if}
    </div>
  {:else if page === 'Updates'}
    <h2 class="section-title"><PackageOpen size={17} />Available updates</h2>
  {:else}
    <h2 class="section-title"><BrainCircuit size={17} />Local models</h2>
  {/if}
  <ul>
    {#each items.slice(0, expanded ? items.length : limit) as item}
      <li>
        {#if page === 'Backups'}
          {const stamp = $derived(backupTime(item))}
          {#if stamp}
            <details>
              <summary>
                <Archive size={16} />
                <time datetime={stamp.datetime}><b>{stamp.day}</b>{stamp.time}</time>
                <ChevronDown size={15} />
              </summary>
              <code>{item}</code>
            </details>
          {:else}
            <code>{item}</code>
          {/if}
        {:else if page === 'Updates'}
          {const key = $derived('image_' + serviceId(item))}
          {const label = $derived(units['docker-' + item] ?? fields[key]?.label ?? item)}
          {#if fields[key]?.repository}
            <button
              class="version"
              aria-label={'Edit image version for ' + label}
              onclick={() => editImage(key)}
            >
              <ServiceIcon name={item} size={18} /><b class="grow">{label}</b><small>
                Edit version
              </small><ChevronRight size={15} />
            </button>
          {:else}
            <div class="identity"><Boxes size={17} />{item}</div>
          {/if}
        {:else}
          <div class="identity"><HardDrive size={16} /><code>{item}</code></div>
        {/if}
      </li>
    {:else}
      <li class="none">
        <Server size={17} />
        {#if project}Available on the deployed station.
        {:else if page === 'Backups'}No recent local backups found.
        {:else if page === 'Updates'}No updates reported.
        {:else}No models reported.{/if}
      </li>
    {/each}
  </ul>
  {#if items.length > limit}
    <button class="link more" aria-expanded={expanded} onclick={() => (expanded = !expanded)}>
      {expanded ? 'Show fewer' : 'Show all ' + items.length}<ChevronDown size={15} />
    </button>
  {/if}
  {#if page === 'Updates'}
    <p>Pin a tag or digest in Image versions, then review and test your changes.</p>
  {:else if page === 'AI & ML' && !project}
    <div class="row training">
      <b>Training</b>
      <p>{t.training}</p>
    </div>
  {/if}
</section>

<style>
  .card {
    container-type: inline-size;
  }
  li,
  .training {
    border-top: 1px solid var(--faint);
    font-size: 13px;
    overflow-wrap: anywhere;
  }
  .version,
  summary,
  .none,
  .identity {
    display: flex;
    align-items: center;
    gap: 10px;
    padding-block: 14px;
    width: 100%;
    text-align: left;
  }
  .none,
  li :global(svg),
  summary,
  .training,
  .more {
    color: var(--muted);
  }
  summary {
    cursor: pointer;
    list-style: none;
  }
  summary::-webkit-details-marker {
    display: none;
  }
  summary time {
    display: flex;
    gap: 6px;
    justify-content: space-between;
    align-items: center;
    flex: 1;
    flex-wrap: wrap;
  }
  summary b {
    font: 520 14px Inter;
    color: var(--ink);
  }
  details code {
    display: block;
    margin: 0 0 12px 26px;
  }
  .version small {
    color: var(--primary);
  }
  .version:hover,
  .version:hover > :global(svg),
  summary:hover b,
  .more:hover {
    color: var(--primary);
  }
  details[open] summary :global(svg:last-child),
  .more[aria-expanded='true'] :global(svg) {
    transform: rotate(180deg);
  }
  .training {
    padding-top: 13px;
  }
  .training p {
    text-align: right;
  }
  .more {
    min-height: 36px;
  }
  .card > p {
    margin-top: 6px;
  }
  @media (prefers-reduced-motion: no-preference) {
    summary :global(svg:last-child),
    .more :global(svg) {
      transition: transform 165ms ease;
    }
  }
  @container (max-width:300px) {
    .version small {
      display: none;
    }
    summary time {
      flex-direction: column;
      align-items: flex-start;
    }
  }
</style>
