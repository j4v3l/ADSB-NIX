# Local analytics and MCP

New station projects start with ML metrics, AI inference and OpenClaw disabled. **AI & ML** controls the exporters. [Ollama setup](OLLAMA.md) covers model selection, automatic pulls and resource limits.

## Recommended architecture

1. Enable ML to calculate signal and traffic heuristics from receiver measurements.
2. If the station has enough capacity, enable Ollama and the AI exporter for additional model assessments.
3. Compare both outputs with the original measurements in Grafana's **ADSB ML + AI Overview**. Check service status and message counts directly before taking action.

## What is already wired

The station module enables a local stdio command, `adsb-ai-mcp`. Systemd actions require separate opt-in on a new station. Prometheus scrapes the optional AI exporter at `localhost:9102` when enabled.

- tools:
  - `readsb_snapshot`
  - `readsb_count`
  - `station_health`
  - `prometheus_query`
  - `adsbdb_lookup`
  - `adsbdb_enrich_snapshot`
  - `systemd_unit_status`
  - `systemd_journal_tail`
  - `systemd_unit_action` (only when safe actions are enabled)
  - `skystats_query` (read-only SELECT/WITH)
  - `skystats_tables`
  - `ollama_summarize` (uses local Ollama)

Enable in host config:

```nix
services.adsb.ai.mcp.enable = true;

# Optional: allow exact start/restart actions for configured units only.
services.adsb.ai.mcp.actions = {
  enable = true;
  sudoUsers = [ "adsb" ];
};

# Optional: enable AI metrics and Grafana AI panels.
services.adsb.ai.enable = true;
```

Useful MCP knobs:

```nix
services.adsb.ai.mcp = {
  adsbdb.url = "http://127.0.0.1:30888";
  prometheusUrl = "http://127.0.0.1:9090";
  grafanaUrl = "http://127.0.0.1:3000";
  httpTimeoutSeconds = 8;
  maxAdsbdbLookups = 10;
};
```

The station passes the model selected in **AI & ML** to the exporter. Confirm that it has been downloaded before troubleshooting timeouts.

## Apply configuration

On the target host, run the switch from the [configured private station](STATION_DASHBOARD.md#start-a-separate-community-station) after reviewing the generation.

```bash
sudo nixos-rebuild switch --flake .#adsb-station
```

## Validate services

```bash
systemctl status adsb-ml-exporter --no-pager
systemctl status prometheus --no-pager
systemctl status grafana --no-pager
systemctl status docker-openclaw --no-pager || systemctl status podman-openclaw --no-pager

# Only when services.adsb.ai.enable = true:
systemctl status adsb-ai-exporter --no-pager
```

Quick metric checks when `services.adsb.ai.enable = true`:

```bash
curl -fsSL http://127.0.0.1:9102/metrics | grep '^adsb_ai_' | head
curl -fsSL http://127.0.0.1:9090/api/v1/targets | jq '.data.activeTargets[] | select(.labels.job=="adsb-ai") | {health,lastError}'
```

## Terminal workflows

### Ask AI about live readsb data

```bash
adsb-ai-query "What changed in traffic in the last snapshot and what should I check first?"
```

### Query SkyStats database directly

```bash
adsb-ai-skystats "SELECT NOW(), COUNT(*) FROM flights;"
```

### Exercise MCP tools from the repo

```bash
just mcp-tools
just mcp-health
just mcp-adsbdb-enrich
just mcp-call prometheus_query '{"query":"up","limit":5}'
```

### Ask an MCP-capable AI about enriched live traffic

Useful prompts:

```text
Use adsbdb_enrich_snapshot with 10 aircraft and 5 lookups. Summarize visible routes, aircraft with missing metadata, and any receiver-health checks I should run next.
```

```text
Run station_health and tell me which ADS-B services need attention. If safe actions are enabled, recommend but do not run a restart unless I ask.
```

### Let Ollama suggest a command (with confirmation before execution)

```bash
ollama-cmd "check if ultrafeeder and skystats are healthy"
```

## Notes on safety

- `ollama-cmd` always asks for confirmation before running the generated command.
- `adsb-ai-mcp` has no arbitrary shell tool.
- `systemd_unit_action` is disabled unless `services.adsb.ai.mcp.actions.enable = true`.
- When enabled, action commands are limited to configured `start`/`restart` operations for configured systemd units.
- ADSBDB MCP tools are read-only and use the local bridge cache.
- Treat generated commands as operator suggestions, not autopilot.
- Keep AI local (`127.0.0.1`) to avoid leaking station context externally.

## Next evolution (optional)

1. Add a curated prompt template for your operation profile (airport density, SDR hardware, weather conditions).
2. Add an AI report writer timer that posts summarized recommendations to a text file and/or webhook.
3. Add ntfy reporting for MCP-generated station-health summaries once model quality is stable.
