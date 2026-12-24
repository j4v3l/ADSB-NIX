[ADSB-NIX](../README.md) / Operations

# Station operations

Start with the [installation and pairing instructions](STATION_DASHBOARD.md#start-a-separate-community-station). This reference covers the NixOS host and tools available after deployment. Use the dashboard for everyday edits. The Nix fragments below illustrate module options for people composing their own host.

[Platform](#architecture-selection) · [Secrets](#secrets-with-sops-and-age) · [Receivers](#receivers) · [Sharing](#feed-strategy) · [Monitoring](#health-watchdog) · [Access](#lan-access-via-caddy) · [Data](#adsbdb-enrichment) · [Modules](#reuse-in-another-flake) · [Diagnostics](#troubleshooting)

## Architecture selection

| Flake target | Purpose |
| --- | --- |
| `nixosConfigurations.adsb-station` | Uses the platform chosen during project creation. Evaluation defaults to x86_64 in the public source. |
| `nixosConfigurations.adsb-station-x86_64-linux` | Explicit 64-bit PC target |
| `nixosConfigurations.adsb-station-aarch64-linux` | Explicit 64-bit ARM target |

Use the generated private project for deployment. Review the board firmware, bootloader, disk mounts and network configuration on the target. The generic ARM boot profile may need changes for your board. Cross-platform evaluation cannot verify physical hardware or guarantee that every upstream image supports your CPU.

```sh
nix flake show
nix build .#nixosConfigurations.adsb-station.config.system.build.toplevel
```

The [Colmena hive](../colmena/default.nix) builds on the target. Set `ADSB_STATION_HOST`, `ADSB_STATION_USER` and, if necessary, `ADSB_STATION_SYSTEM` for the initial deployment. Verify the SSH host and privileges before using `just apply-colmena`. Keep a recovery console available.

## Secrets with SOPS and age

[Credential wiring](../hosts/adsb-station/secrets.nix) maps encrypted keys to runtime files. The receiver uses its own age identity at `/var/lib/sops-nix/age/keys.txt`. Back it up separately from the station repository. A fresh identity cannot decrypt old secrets.

- Use **Receiver → Location & GPS** for fallback coordinates and altitude. Review **Secrets** for missing provider credentials. Leaving a replacement blank preserves an existing value.
- Use `just sops-edit` in the **private** project for keys outside the dashboard. Verify `SOPS_AGE_KEY_FILE` before changing recipients with `just sops-updatekeys`.
- The optional `just sops-decrypt` and `just sops-encrypt` recipes use a plaintext file on disk. Prefer editing through SOPS. Never include plaintext in a flake source, build log, screenshot or support ticket.
- Keep roles, app permissions, deployment credentials and data sharing under review. [Security policy](../SECURITY.md)

## Receivers

Use [Receiver](STATION_DASHBOARD.md#choose-your-receivers) to map each radio to one purpose. A single RTL-SDR cannot decode two different bands at once. For a two-radio setup, give each device a unique serial and keep it assigned across reboots. These identifiers are examples.

```nix
services.adsb.ultrafeeder = {
  readsb.rtlsdrDevice = "adsb_1090";
  sidecars = {
    enable = true;
    dump978 = {
      enable = true;
      rtlsdrDevice = "adsb_978";
    };
  };
};
```

If the serials collide, `sudo just set-rtl-serial INDEX NEW_SERIAL` writes to a radio's EEPROM. Stop the decoder, disconnect other radios, verify the device index and record the original value first. Reconnect and rescan the device afterwards.

With dump978 enabled, Ultrafeeder receives UAT through `uat_in`. The stack also connects PiAware's UAT relay when PiAware is enabled. Inspect the readsb link on **Receiver**, then check the Graphs1090 UAT panels and the dump978 Prometheus metrics.

### GPS and fallback location

A supported u-blox USB receiver such as a VK-172 gets a `/dev/gps0` alias. The station can show satellite diagnostics even when automatic positioning is off. The decoder uses the saved encrypted position if a fix is unavailable. Open [GPS](STATION_DASHBOARD.md#use-a-usb-gps) to review a 2D position or 3D fix and antenna offset before updating the fallback. Use `just gps-dashboard-debug` locally to investigate missing metrics. Inspect the output privately.

### SDR autogain

A single controller calibrates gain from message yield, position yield, overload and range, then rechecks nearby settings. Select a numeric starting gain for readsb when this controller is active. `auto` and `autogain` would start a second controller. Inspect the current state with `adsb-gain`.

```nix
services.adsb.ultrafeeder.readsb.gain = "22.9";
services.adsb.autogain = {
  enable = true;
  objective = "balanced";
  intervalSeconds = 60;
  initialGain = "22.9";
  candidateGains = [ "15.7" "16.6" "19.7" "20.7" "22.9" "25.4" "28.0" "29.7" "32.8" ];
};
```

## Feed strategy

New dashboard projects start with sharing off. Use **Feeders → Configure** for each provider's [settings and credential requirements](AVIATION.md#direct-feed-destinations). The catalog separates direct readsb destinations from sidecar containers. A running container alone cannot prove that a provider accepted your data. Check the provider's own station page when available.

For a standalone module, explicitly choose which networks to enable. This example sends to ADSB.fi with MLAT.

```nix
services.adsb.ultrafeeder.feeds = {
  enableDefaults = false;
  networks.adsbfi = {
    enable = true;
    includeMlat = true;
  };
};
```

ADS-B Exchange uses `feeds.adsbExchange`. Custom destinations use `services.adsb.ultrafeeder.extraConfigEntries`. Keep credentials in runtime files. The [ADSB.fi radar source](STATION_DASHBOARD.md#use-adsbfi-open-data) requests nearby aircraft independently of all outbound feeds.

### Sidecars and shared networking

The [sidecar module](../modules/nixos/ultrafeeder/sidecars.nix) groups FlightAware, Flightradar24, Plane Finder, AirNav Radar and other clients. Each enabled provider needs its own account or registration where required. Inject provider credentials with `environmentFiles`. The station's Docker bridge lets services resolve each other by container name.

```nix
services.adsb.ultrafeeder = {
  networkName = "adsb";
  sidecars = {
    enable = true;
    fr24.enable = true;
    fr24.environmentFiles = [ "/run/secrets/rendered/fr24.env" ];
  };
};
```

### Image versions and updates

Use **Updates → Image versions** to review image tags and digests. A locked flake still permits mutable container tags. For fixed images configure `services.adsb.images` with digests, set `requireDigests = true` and `pullPolicy = "missing"`, and leave automatic updates off. The optional WUD service uses port 3001 in this profile. Audit triggers and Docker access before enabling it.

## Health watchdog

The station's timer checks USB presence, Ultrafeeder, readsb message rate, enabled sidecars and the ADSBDB bridge. Adjust the minimum aircraft threshold for quiet locations. Check **Services** before enabling restarts so a configuration problem is visible.

```nix
services.adsb.watchdog = {
  enable = true;
  checkIntervalSeconds = 60;
  restartUnhealthy = true;
};
```

### Grafana and Prometheus

Use **Monitoring** for the retention period and dashboard links. Prometheus listens on port 9090 in this configuration and Grafana uses 3000. Keep administrative access authenticated and review anonymous permissions. The [provisioned dashboards](../grafana) cover receiver activity and optional exporters. Check scrape health and timestamps before treating an empty chart as a zero reading.

On a new database, Grafana reads a random, station-specific initial password from a systemd credential. Retrieve it as root at `/var/lib/adsb-grafana/initial-password` on a private console. Use an authenticated tunnel or trusted local connection to sign in as `admin` and change it immediately. Keep the file out of screenshots and logs. [Grafana applies the initial password once](https://grafana.com/docs/grafana/latest/setup-grafana/configure-grafana/#admin_password). Existing installations keep the password stored in their database. Change any shared default manually.

### Host alerts and browser notices

`services.adsb.ntfy.alerts` controls outbound host alerts. Review CPU, memory, swap, disk mounts and battery thresholds. Fan alerts require RPM sensors under `/sys/class/hwmon`. Choose a private destination. The dashboard's [browser notices](STATION_DASHBOARD.md#notifications-and-activity) have separate permissions and history.

```nix
services.adsb.ntfy.alerts = {
  enable = true;
  checks.cpu.thresholdPercent = 85;
  checks.memory.thresholdPercent = 85;
  checks.disk.mounts = [ "/" "/var" "/var/lib/docker" ];
  checks.battery.lowThresholdPercent = 15;
};
```

### State backup

Select the schedule, retention and optional globe history under **Backups**. History can consume substantial space. Keep an independent off-host copy and rehearse restoring a snapshot. Store your private project and age identity separately.

```nix
services.adsb.backup = {
  enable = true;
  schedule = "daily";
  destination = "/var/lib/adsb/backups";
  retainDays = 14;
  includeGlobeHistory = false;
};
```

The destination can also be an rsync target such as `user@backup-host:/backups/adsb`. Verify the target's permissions and SSH host key first.

## LAN access via Caddy

Open [the station dashboard](https://adsb.local/dashboard/) on a trusted network after [verifying the Caddy root](STATION_DASHBOARD.md#pair-the-live-dashboard). Check that your resolver knows `adsb.local` and the enabled service subdomains. A dashboard login does not protect every upstream application.

| Service | Typical local route when enabled |
| --- | --- |
| tar1090 | `http://adsb.local/` or `http://tar1090.adsb.local/` |
| readsb and ADSBDB APIs | `/readsb/` and `/adsbdb/` |
| Flight board | `http://board.adsb.local/` or `/board/` |
| Metrics | `http://grafana.adsb.local/` and `http://prometheus.adsb.local/` |
| Logs | `http://dozzle.adsb.local/` |
| Provider views | `/fr24/`, `/piaware/`, `/planefinder/` and `/dump978/` |
| Additional aviation applications | [Temporary HTTPS sessions](AVIATION.md#access-and-data-handling) opened from Applications |

The [hardening](../modules/nixos/security/hardening.nix) and [sudoers](../modules/nixos/security/sudoers.nix) modules control the firewall, SSH and privileged access. Inspect local SSH keys and recovery options before restricting authentication. Treat Docker access and passwordless sudo as administrative privileges.

### SkyFeed Discord bot

[SkyFeed](https://github.com/j4v3l/SkyFeed) is pinned by [the flake](../flake.nix) and runs as a native systemd service when enabled. Configure your Discord application, server and roles in your private host. Add `discord_token` through SOPS. The token is delivered as a systemd credential. Keep it out of the Nix environment definition.

The station reads local data from `http://127.0.0.1:8080/data`. Metadata and routes can involve external providers. Review those settings before enabling the bot. Check `just skyfeed-check` and `http://127.0.0.1:9103/metrics` on the host.

### Flight board

The [flight board](../web/adsb-board) polls readsb for positioned aircraft, then can enrich visible rows with registration and route information from the local ADSBDB bridge. Set `services.adsb.flightBoard.enable` in a custom module. Use `just board-dev` for local development, `just board-build` for a production bundle and `just board-preview` to view it.

### Local analytics

The optional ML and AI exporters use ports 9101 and 9102. Configure the local Ollama model and check available memory before enabling inference. Review MCP action permissions before allowing service control. See [local integration](OLLAMA_AI_INTEGRATION.md), [Ollama](OLLAMA.md) and [model training](ADSB_MODEL_TRAINING.md).

## ADSBDB enrichment

The local route bridge listens on `127.0.0.1:30888`. Cache misses can send identifiers to upstream services. Its `POST /api/0/routeset` endpoint supports tar1090. The `/api/v0/` routes include `callsign`, `aircraft`, `airline`, `mode-s` and `n-number` lookups. Check `/healthz`, `/stats` and `/metrics` locally.

```sh
just adsbdb-route-test AAL100
just adsbdb-local-proxy-test
just adsbdb-metrics-test
curl -fsSL http://127.0.0.1:9090/api/v1/targets | jq '.data.activeTargets[] | select(.labels.job=="adsbdb-routeapi") | {health, scrapeUrl}'
```

### Prometheus queries

Inspect the bridge, cache size and lookup rate. Run the queries separately.

```promql
adsbdb_routeapi_up
adsbdb_routeapi_cache_entries
sum(rate(adsbdb_routeapi_stat_total{key=~"lookup_success|lookup_not_found|lookup_http_error|lookup_error|lookup_decode_error|lookup_worker_error"}[5m]))
```

Use this expression to check the cache hit ratio.

```promql
100 * (
  (sum(rate(adsbdb_routeapi_stat_total{key=~"^(cache_hit|negative_cache_hit)$|(_cache_hit|_negative_cache_hit)$"}[5m])) or vector(0))
  /
  clamp_min((sum(rate(adsbdb_routeapi_stat_total{key=~"^(cache_hit|negative_cache_hit|cache_miss)$|(_cache_hit|_negative_cache_hit|_cache_miss)$"}[5m])) or vector(0)), 0.0001)
)
```

After a restart, sparse counters can produce an empty chart or zero until requests arrive. Generate a few lookups with the route and local proxy tests before interpreting the result.

## Reuse in another flake

Use `nix flake show` and the [module list](../flake.nix) to choose an integration. `nixosModules.default` imports the complete local module set. The `aviation` and `feeders` bundles cover narrower use cases. The project also exports the `station-dashboard`, `flight-board`, `watchdog`, `backup`, `skyfeed` and other individual modules, plus `homeModules.default`.

For a local source alongside your flake, add an input at `inputs.adsb-nix.url = "path:../ADSB-NIX"` and pass `adsb-nix` into your outputs. Use only the clean source there. Add this fragment to the module list of an existing NixOS host if you want to start configuring the receiver without default feeds.

```nix
modules = [
  adsb-nix.nixosModules.default
  {
    services.adsb.ultrafeeder.feeds.enableDefaults = false;
  }
];
```

Configure your own hardware, runtime credentials, network, receiver and optional services before enabling them. The [station module](../hosts/adsb-station/station.nix) shows how the complete host connects the components. Importing modules alone does not create local accounts, a dashboard project or a hardware layout.

## Troubleshooting

| Symptom | First checks on the station |
| --- | --- |
| No aircraft | Check the USB assignment and antenna. Compare `adsb-count`, `ultrafeeder-status` and `adsb-gain` with the [signal guide](STATION_DASHBOARD.md#check-local-reception). Avoid starting another process on a busy tuner. |
| Feeder stopped | Look for missing keys in **Secrets** and inspect `journalctl -u docker-SERVICE --no-pager -n 50` locally. Check the provider's registration and the configured source. |
| Caddy returns 502 | Check the target unit and its listening port. Read `journalctl -u caddy --no-pager -n 50` locally. Verify the service hostname. |
| GPS charts blank | Check for a fix on **GPS**, then verify GPSD, USB passthrough and Prometheus scrape status. |
| Failed live change | Open **Changes** and **Activity**. Follow the [deployment recovery instructions](STATION_DASHBOARD.md#change-a-running-station) before trying another activation. |
| Logs needed for support | Use `ultrafeeder-log` or the relevant journal privately. Share only a minimal, redacted diagnostic. [Support guide](../SUPPORT.md) |

Run `just --list` for workstation and maintenance commands. Tools such as `adsb-backup-now` and `adsb-watchdog` can write state or restart services. Review their configuration first.

[Back to the dashboard guide](STATION_DASHBOARD.md) · [Integration catalog and upstream links](AVIATION.md) · [Development](../CONTRIBUTING.md)
