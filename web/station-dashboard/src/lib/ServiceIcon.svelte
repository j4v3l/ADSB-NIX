<script lang="ts" module>
  import {
    AudioLines,
    AudioWaveform,
    Cable,
    Camera,
    Compass,
    DatabaseZap,
    Earth,
    Globe,
    Headphones,
    Mail,
    Map,
    MessageSquareText,
    Radio,
    Route,
    Send,
    TowerControl,
    Telescope,
    Usb,
    Waves,
    Bot,
    BrainCircuit,
    ChartColumn,
    Cloud,
    Cpu,
    Database,
    MapPinned,
    Network,
    Orbit,
    Package,
    PlaneTakeoff,
    Rss,
    Radar,
    RadioTower,
    ScanLine,
    Satellite,
    Waypoints,
  } from '@lucide/svelte';

  import { apps, fields, feeds } from './model';

  const providers: Record<string, string> = {
    ...Object.fromEntries(
      Object.entries(feeds).flatMap(([name, feed]) => feed.slice(5).map((key) => [key, name])),
    ),
    ...Object.fromEntries(
      Object.entries(apps).flatMap(([id, app]) =>
        [...app.secrets, ...app.settings].map((k) => [k, id]),
      ),
    ),
    ...Object.fromEntries(Object.keys(feeds).map((key) => ['mlat_' + key, key])),
    aussiePort: 'aussieadsb',
    sdreSkyStats: 'skystats',
    adsb_radar1090_hmac: 'radar1090',
    adsb_skystats_db_password: 'skystats',
    adsb_influxdb_token: 'influxdb',
    discord_token: 'skyfeed',
    adsb_ultrafeeder_uuid: 'ultrafeeder',
  };
  // Use the same artwork for a service's settings, credentials and search results.
  export function serviceFor(key: string) {
    if (Object.hasOwn(providers, key)) return providers[key];
    if (
      fields[key]?.repository ||
      ['Services', 'Feeders', 'Applications'].includes(fields[key]?.section) ||
      ['grafana', 'ollama', 'assistant', 'ml', 'ai', 'wud'].includes(key)
    )
      return key;
    return undefined;
  }
  // The same service can appear as a profile field, a Docker unit, or a shortcut.
  const aliases: Record<string, string> = {
    fr24feed: 'fr24',
    airnavradar: 'airnavRadar',
    ml: 'adsb-ml-exporter',
    ai: 'adsb-ai-exporter',
    assistant: 'adsb-assistant',
  };
  export function serviceId(name: string) {
    const service = name.replace(/^(?:docker-|image_)/, '');
    return Object.hasOwn(aliases, service) ? aliases[service] : service;
  }
  const artwork: Record<string, string> = {
    fr24: 'flightradar24.svg',
    piaware: 'flightaware.png',
    planefinder: 'plane-finder.svg',
    adsbx: 'ads-b-exchange.png',
    planewatch: 'plane-watch.svg',
    grafana: 'grafana.svg',
    prometheus: 'prometheus.svg',
    ntfy: 'ntfy.svg',
    caddy: 'caddy.svg',
    dozzle: 'dozzle.svg',
    wud: 'whats-up-docker.svg',
    ollama: 'ollama.svg',
    skyfeed: 'discord.svg',
  };
  const symbols: Record<string, [typeof Package, string]> = {
    map: [MapPinned, '#00847b'],
    board: [PlaneTakeoff, '#2b66ba'],
    dump978: [Rss, '#ae6920'],
    planefence: [ScanLine, '#8052ad'],
    skystats: [ChartColumn, '#098064'],
    influxdb: [Database, '#7050bf'],
    skystatsDb: [Database, '#326ca1'],
    airnavRadar: [Orbit, '#008980'],
    opensky: [Cloud, '#3477bd'],
    radarbox: [Radar, '#9952ae'],
    adsbhub: [Waypoints, '#068271'],
    planealert: [Database, '#2763b7'],
    screenshot: [Camera, '#8254ae'],
    airband: [Headphones, '#0c8672'],
    acarsrouter: [Route, '#167b91'],
    acarsbridge: [Cable, '#7050bf'],
    acarshub: [Mail, '#2469b6'],
    acarsdec: [MessageSquareText, '#365aba'],
    dumpvdl2: [AudioLines, '#9d5319'],
    dumphfdl: [Waves, '#047f72'],
    hfdlobserver: [Telescope, '#91539f'],
    sdrreceiver: [Satellite, '#247497'],
    jaero: [Orbit, '#2367be'],
    xng: [AudioWaveform, '#b44e2e'],
    telegraf: [ChartColumn, '#146477'],
    api2sbs: [DatabaseZap, '#3169b1'],
    tar1090: [Map, '#178077'],
    vrs: [Radar, '#9d4a8e'],
    airspy: [Radio, '#a65021'],
    sdrplay: [Usb, '#4c68be'],
    beast: [Cable, '#546576'],
    radarvirtuel: [Radar, '#3273be'],
    radar1090: [TowerControl, '#a84931'],
    sdrmap: [MapPinned, '#277869'],
    sdreSkyStats: [ChartColumn, '#098064'],
    adsbfi: [RadioTower, '#16769c'],
    adsblol: [Orbit, '#8052ad'],
    airplanes: [PlaneTakeoff, '#267498'],
    planespotters: [Telescope, '#358667'],
    airtraffic: [Waypoints, '#5a56aa'],
    avdelphi: [Send, '#2c6198'],
    flyitaly: [PlaneTakeoff, '#258563'],
    aussieadsb: [Earth, '#a65e19'],
    adsbitalia: [Radio, '#227c5c'],
    planetrack: [Route, '#365bc6'],
    skydex: [Network, '#8956ae'],
    mapflights: [Globe, '#1e7d9a'],
    avioadsb: [Compass, '#536ba9'],
    planedata: [Database, '#21776d'],
    ulster: [Radar, '#a15123'],
    squawk: [AudioLines, '#3274b4'],
    ultrafeeder: [RadioTower, '#16769c'],
    readsb: [RadioTower, '#16769c'],
    gpsd: [Satellite, '#298269'],
    'adsb-ml-exporter': [Cpu, '#4971c6'],
    'adsb-ai-exporter': [BrainCircuit, '#8254be'],
    'adsb-assistant': [Bot, '#6474b2'],
    'adsbdb-routeapi': [Database, '#487eb1'],
  };
</script>

<script lang="ts">
  let { name, size = 20 }: { name: string; size?: number } = $props();
  const id = $derived(serviceId(name));
  const file = $derived(Object.hasOwn(artwork, id) ? artwork[id] : undefined);
  const symbol = $derived(Object.hasOwn(symbols, id) ? symbols[id] : undefined);
</script>

<span
  class="service-icon"
  data-service={id}
  aria-hidden="true"
  style:width={size + 'px'}
  style:height={size + 'px'}
>
  {#if file}
    {#if id === 'fr24' || id === 'ollama'}
      <i style:mask={'url(/dashboard/marks/' + file + ') center / contain no-repeat'}></i>
    {:else}
      <img src={'/dashboard/marks/' + file} alt="" width={size} height={size} />
    {/if}
  {:else}
    {const SymbolIcon = $derived(symbol?.[0] ?? Package)}
    <SymbolIcon
      {size}
      strokeWidth={1.9}
      color={symbol
        ? 'light-dark(' + symbol[1] + ',color-mix(in srgb,' + symbol[1] + ' 60%, white))'
        : 'var(--muted)'}
    />
  {/if}
</span>

<style>
  .service-icon {
    display: inline-grid;
    place-items: center;
    flex-shrink: 0;
    vertical-align: middle;
  }
  img,
  i {
    width: 100%;
    height: 100%;
    object-fit: contain;
  }
  i {
    background: var(--ink);
  }
</style>
