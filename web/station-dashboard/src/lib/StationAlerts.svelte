<script lang="ts">
  import { ChevronRight } from '@lucide/svelte';
  import { radioLabel, type Receiver, type Telemetry } from './model';
  let {
    t,
    project,
    admin,
    issues,
    missingRadios,
    missing,
    go,
  }: {
    t: Telemetry;
    project: boolean;
    admin: boolean;
    issues: Receiver[];
    missingRadios: { band: string; serial: string }[];
    missing: string[];
    go: (page: string, keys?: string[]) => void;
  } = $props();

  // Keep the original Prometheus rule names available for looking up alerts.
  const descriptions: Record<string, string> = {
    ADSBReadsbNoAircraftWithPosition: 'No aircraft positions received',
    ADSBReadsbMessageRateLow: 'Low ADS-B message rate',
    ADSBUATExporterDown: '978 MHz aircraft data unavailable',
    ADSBGPSNo3DFix: 'GPS has no 3D fix',
    ADSBGPSSatellitesLow: 'Too few GPS satellites in use',
    ADSBMLPipelineDown: 'Machine learning pipeline unavailable',
    ADSBMLInferenceLatencyP95High: 'Slow model responses',
    ADSBMLAnomalyBurst: 'Unusual rise in detected anomalies',
    ADSBDBBridgeDown: 'ADSBDB route service unavailable',
    ADSBDBLookupErrorRateHigh: 'Frequent ADSBDB lookup errors',
    ADSBDBCacheHitRatioLow: 'Low ADSBDB cache hit rate',
  };
</script>

{#if !t.alerts.length && !issues.length && !missingRadios.length}
  <p>
    {project && !t.localReceiver
      ? 'Live alerts are available on the deployed station.'
      : 'No active station alerts.'}
  </p>
{/if}
{#each t.alerts as item}
  <div class="issue">
    {#if Object.hasOwn(descriptions, item)}
      <b>{descriptions[item]}</b>
      <small>{item}</small>
    {:else}
      <p>{item}</p>
    {/if}
  </div>
{/each}
{#each issues as device}
  <div class="issue">
    <b>{device.model} · USB {device.port}</b>
    <p>
      {device.problem || 'The DVB driver is attached. The receiver may be unavailable for ADS-B.'}
    </p>
  </div>
{/each}
{#each missingRadios as radio}
  <div class="issue">
    <b>{radioLabel(radio.band)} receiver disconnected</b>
    <p>USB scan could not find {radio.serial}. Check the connection and rescan.</p>
  </div>
{/each}
{#if t.alerts.some((name) => name.startsWith('ADSBGPS'))}
  <button class="link" onclick={() => go('GPS')}>Check GPS <ChevronRight size={15} /></button>
{/if}
{#if issues.length || missingRadios.length}<button class="link" onclick={() => go('Receiver')}>
    Check receivers <ChevronRight size={15} />
  </button>{/if}
{#if admin && missing.length}<button class="link" onclick={() => go('Secrets', missing)}>
    Review missing credentials ({missing.length}) <ChevronRight size={15} />
  </button>{/if}
