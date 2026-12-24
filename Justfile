set shell := ["bash", "-euo", "pipefail", "-c"]

sops_key_file := env("SOPS_AGE_KEY_FILE", "$HOME/.config/sops/age/keys.txt")
sops_plaintext_file := env("SOPS_PLAINTEXT_FILE", "secrets/adsb-station.dec.yaml")
# Override via ADSB_STATION_HOST; use "local" when running on the server itself
adsb_station_host := env("ADSB_STATION_HOST", "adsb.local")
adsb_station_user := env("ADSB_STATION_USER", "adsb")

default:
  @just --list

audit:
  just fmt-check
  just lint
  just test
  just dashboard-unit
  just workflow-check
  just docs-check
  just eval

fmt-check:
  alejandra --check .

lint:
  deadnix --fail .
  statix check .

test:
  PYTHONPATH=ml:autogain python3 -m unittest discover -s tests

eval:
  nix flake check --no-build --all-systems --no-write-lock-file

# Run checks in the development shell. Private station projects omit GitHub files.
workflow-check:
  if [ -d .github/workflows ]; then actionlint .github/workflows/*.yml; fi
  shellcheck scripts/release.sh

docs-check:
  python3 -B scripts/check_docs.py

# Review the output before initializing a new public repository.
public-source target="dist/ADSB-NIX-public":
  python3 -B scripts/public_source.py --output {{quote(target)}}

# Run these training commands on the x86 station, after enabling CUDA and rebooting.
ai-image:
  bash training/run.sh build

ai-check:
  bash training/run.sh check

ai-smoke:
  bash training/run.sh smoke

ai-seed:
  python3 training/dataset.py seed --output training/work/seed-review.jsonl

ai-prepare input:
  python3 training/dataset.py prepare --input "{{input}}" --output training/work/dataset

ai-train *args:
  bash training/run.sh train {{args}}

ai-evaluate *args:
  bash training/run.sh evaluate {{args}}

ai-export *args:
  bash training/run.sh export {{args}}

ai-export-image:
  bash training/run.sh export-image

ai-import *args:
  python3 training/import_ollama.py {{args}}

ai-query *question:
  python3 ml/assistant_cli.py {{question}}

update-lock:
  nix flake update
  just audit

board-dev port="5173":
  #!/usr/bin/env bash
  cd web/adsb-board
  npm install
  npm run dev -- --port "{{port}}"

board-build:
  #!/usr/bin/env bash
  cd web/adsb-board
  npm ci
  npm run build

board-preview port="4173":
  #!/usr/bin/env bash
  cd web/adsb-board
  npm install
  npm run preview -- --port "{{port}}"

board-adsbdb-test hex="AD13E4" callsign="AAL100":
  #!/usr/bin/env bash
  curl -fsSL "http://127.0.0.1:30888/api/v0/aircraft/{{hex}}?callsign={{callsign}}" | jq '.response | {aircraft, flightroute}'

sops-key-path:
  @printf '%s\n' "{{sops_key_file}}"

sops-recipient key_file=sops_key_file:
  #!/usr/bin/env bash
  if ! [ -f "{{key_file}}" ]; then
    echo "Missing age key: {{key_file}}" >&2
    exit 1
  fi

  if command -v age-keygen >/dev/null 2>&1; then
    age-keygen -y "{{key_file}}"
  else
    nix shell nixpkgs#age --command age-keygen -y "{{key_file}}"
  fi

sops-init-key key_file=sops_key_file:
  #!/usr/bin/env bash
  if [ -f "{{key_file}}" ]; then
    echo "Age key already exists at {{key_file}}"
    exit 0
  fi

  mkdir -p "$(dirname "{{key_file}}")"

  if command -v age-keygen >/dev/null 2>&1; then
    age-keygen -o "{{key_file}}"
  else
    nix shell nixpkgs#age --command age-keygen -o "{{key_file}}"
  fi

  chmod 600 "{{key_file}}"
  echo
  echo "Recipient:"
  just sops-recipient "{{key_file}}"

# Verify the SSH host first. Explicitly choose a single station identity.
sops-install-host-key target local_key remote_key="/var/lib/sops-nix/age/keys.txt":
  @python3 -B scripts/install_host_key.py {{quote(target)}} {{quote(local_key)}} {{quote(remote_key)}}

sops-edit file="secrets/adsb-station.yaml" key_file=sops_key_file:
  SOPS_AGE_KEY_FILE="{{key_file}}" sops "{{file}}"

sops-decrypt file="secrets/adsb-station.yaml" output=sops_plaintext_file key_file=sops_key_file:
  #!/usr/bin/env bash
  encrypted_file="{{file}}"
  plaintext_file="{{output}}"
  key_file="{{key_file}}"

  if ! [ -f "$encrypted_file" ]; then
    echo "Missing encrypted input: $encrypted_file" >&2
    exit 1
  fi
  if ! [ -f "$key_file" ]; then
    echo "Missing age key: $key_file" >&2
    exit 1
  fi
  if [ "$encrypted_file" = "$plaintext_file" ]; then
    echo "Encrypted input and plaintext output must be different files." >&2
    exit 1
  fi

  plaintext_dir="$(dirname "$plaintext_file")"
  if ! [ -d "$plaintext_dir" ]; then
    echo "Missing plaintext output directory: $plaintext_dir" >&2
    exit 1
  fi

  umask 077
  temporary_file="$(mktemp "$plaintext_dir/.sops-decrypt.XXXXXX")"
  case "$temporary_file" in
    "$plaintext_dir"/.sops-decrypt.*) ;;
    *) echo "Unexpected temporary file path: $temporary_file" >&2; exit 1 ;;
  esac
  cleanup() {
    if [ -n "${temporary_file:-}" ] && [ -f "$temporary_file" ]; then
      rm -f -- "$temporary_file"
    fi
  }
  trap cleanup EXIT

  SOPS_AGE_KEY_FILE="$key_file" sops decrypt --output-type yaml --output "$temporary_file" "$encrypted_file"
  chmod 0600 "$temporary_file"
  mv -f -- "$temporary_file" "$plaintext_file"
  temporary_file=""
  trap - EXIT

  echo "Decrypted $encrypted_file -> $plaintext_file"
  echo "Edit $plaintext_file, then run: just sops-encrypt"

sops-encrypt input=sops_plaintext_file output="secrets/adsb-station.yaml" key_file=sops_key_file:
  #!/usr/bin/env bash
  plaintext_file="{{input}}"
  encrypted_file="{{output}}"
  key_file="{{key_file}}"

  if ! [ -f "$plaintext_file" ]; then
    echo "Missing plaintext input: $plaintext_file" >&2
    exit 1
  fi
  if ! [ -f "$key_file" ]; then
    echo "Missing age key: $key_file" >&2
    exit 1
  fi
  if [ "$plaintext_file" = "$encrypted_file" ]; then
    echo "Plaintext input and encrypted output must be different files." >&2
    exit 1
  fi

  encrypted_dir="$(dirname "$encrypted_file")"
  if ! [ -d "$encrypted_dir" ]; then
    echo "Missing encrypted output directory: $encrypted_dir" >&2
    exit 1
  fi

  umask 077
  temporary_file="$(mktemp "$encrypted_dir/.sops-encrypt.XXXXXX")"
  case "$temporary_file" in
    "$encrypted_dir"/.sops-encrypt.*) ;;
    *) echo "Unexpected temporary file path: $temporary_file" >&2; exit 1 ;;
  esac
  cleanup() {
    if [ -n "${temporary_file:-}" ] && [ -f "$temporary_file" ]; then
      rm -f -- "$temporary_file"
    fi
  }
  trap cleanup EXIT

  SOPS_AGE_KEY_FILE="$key_file" sops encrypt --input-type yaml --output-type yaml --output "$temporary_file" "$plaintext_file"
  SOPS_AGE_KEY_FILE="$key_file" sops decrypt --input-type yaml --output-type yaml "$temporary_file" >/dev/null
  chmod 0644 "$temporary_file"
  mv -f -- "$temporary_file" "$encrypted_file"
  temporary_file=""
  trap - EXIT

  echo "Encrypted $plaintext_file -> $encrypted_file"
  echo "Plaintext remains at $plaintext_file; remove it when you are finished editing."

sops-updatekeys file="secrets/adsb-station.yaml" key_file=sops_key_file:
  SOPS_AGE_KEY_FILE="{{key_file}}" sops updatekeys "{{file}}"

generate-feeder-uuids count="4":
  #!/usr/bin/env bash
  if ! [[ "{{count}}" =~ ^[0-9]+$ ]] || [[ "{{count}}" -lt 1 ]]; then
    echo "Usage: just generate-feeder-uuids [count>=1]" >&2
    exit 1
  fi
  echo "Generated UUIDs:"
  for i in $(seq 1 "{{count}}"); do
    printf '  %s\n' "$(cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen)"
  done

apply-colmena target="adsb-station":
  colmena apply -f . --on "{{target}}"

adsb-health:
  #!/usr/bin/env bash
  runtime=""
  if command -v docker >/dev/null 2>&1; then
    runtime="docker"
  elif command -v podman >/dev/null 2>&1; then
    runtime="podman"
  fi

  echo "== ultrafeeder service units =="
  systemctl --no-pager --full status docker-ultrafeeder 2>/dev/null | sed -n '1,20p' || true
  systemctl --no-pager --full status podman-ultrafeeder 2>/dev/null | sed -n '1,20p' || true
  systemctl --no-pager --full status caddy 2>/dev/null | sed -n '1,20p' || true
  systemctl --no-pager --full status crowdsec 2>/dev/null | sed -n '1,20p' || true

  echo
  echo "== ultrafeeder container =="
  if [ -n "$runtime" ]; then
    "$runtime" ps --format 'table {{{{.Names}}}}\t{{{{.Status}}}}\t{{{{.Ports}}}}' \
      | (head -n1; grep -E '^(ultrafeeder|fr24feed|piaware|planefinder|airnavradar|dump978|planefence|skystats|skystats-db)\b' || true)
  else
    echo "No docker/podman CLI detected"
  fi

  echo
  echo "== ADS-B ports =="
  ss -ltnp | grep -E ':(80|8080|9103|18080|30004|30005|30104|30152|30888|31004|31005|9273|9274)\b' || true

  echo
  echo "== API sample =="
  if command -v jq >/dev/null 2>&1; then
    curl -fsSL 'http://127.0.0.1:30152/?all_with_pos' | jq '{ timestamp: .now, aircraft: .resultCount }' || true
  else
    curl -fsSL 'http://127.0.0.1:30152/?all_with_pos' | head -c 300 || true
    echo
  fi

  echo
  echo "== recent ultrafeeder logs =="
  if [ -n "$runtime" ]; then
    "$runtime" logs --tail 40 ultrafeeder || true
  else
    journalctl -u docker-ultrafeeder -u podman-ultrafeeder --no-pager -n 40 || true
  fi

  echo
  echo "== gpsd service (if enabled) =="
  systemctl --no-pager --full status gpsd | sed -n '1,20p' || true

  echo
  echo "== Grafana + Prometheus (if enabled) =="
  systemctl --no-pager --full status grafana prometheus 2>/dev/null | sed -n '1,25p' || true
  curl -fsSL "http://127.0.0.1:9090/-/healthy" 2>/dev/null && echo " Prometheus OK" || echo " Prometheus not reachable"
  curl -fsSL "http://127.0.0.1:3000/api/health" 2>/dev/null | head -c 80 && echo " ... Grafana OK" || echo " Grafana not reachable"

  echo
  echo "== adsbdb route bridge =="
  systemctl --no-pager --full status adsbdb-routeapi | sed -n '1,20p' || true
  curl -fsSL 'http://127.0.0.1:30888/healthz' 2>/dev/null | jq . 2>/dev/null || true

  echo
  echo "== crowdsec bouncers =="
  cscli bouncers list 2>/dev/null || true

# Check the native SkyFeed service on the ADS-B station.
skyfeed-check:
  #!/usr/bin/env bash
  set -uo pipefail
  failed=0

  echo "== SOPS credential =="
  if [ -s /run/secrets/discord_token ]; then
    echo "discord_token is installed"
  else
    echo "discord_token is missing; add it with: just sops-edit" >&2
    failed=1
  fi

  echo
  echo "== systemd service =="
  if ! systemctl is-active --quiet skyfeed; then
    failed=1
  fi
  systemctl --no-pager --full status skyfeed 2>/dev/null | sed -n '1,24p' || true

  echo
  echo "== health endpoints =="
  for endpoint in livez readyz healthz; do
    printf '%-8s ' "$endpoint"
    if ! curl -fsSL --max-time 5 "http://127.0.0.1:9103/$endpoint"; then
      echo " unavailable"
      failed=1
    else
      echo
    fi
  done

  echo
  echo "== metrics sample =="
  if ! curl -fsSL --max-time 5 http://127.0.0.1:9103/metrics | sed -n '1,20p'; then
    echo "metrics unavailable" >&2
    failed=1
  fi

  echo
  echo "== recent logs =="
  journalctl -u skyfeed --no-pager -n 30 2>/dev/null || true

  exit "$failed"

gps-check host=adsb_station_host:
  #!/usr/bin/env bash
  h="{{host}}"
  run_remote() { ssh "root@$h" "$@"; }
  if [ "$h" = "local" ] || [ "$h" = "localhost" ]; then
    run_remote() { eval "$@"; }
    echo "Checking USB GPS locally (on this host)"
  else
    echo "Checking USB GPS on root@$h"
  fi
  echo
  echo "== USB devices (lsusb) =="
  run_remote "lsusb 2>/dev/null || true"
  echo
  echo "== Serial/GPS devices =="
  run_remote "ls -la /dev/ttyACM* /dev/ttyUSB* /dev/gps* 2>/dev/null || true"
  echo
  echo "== Serial by-id (u-blox / GNSS) =="
  run_remote "ls -la /dev/serial/by-id/*u-blox* /dev/serial/by-id/*GNSS* 2>/dev/null || true"
  echo
  echo "== Kernel messages (usb/tty/gps) =="
  run_remote "dmesg 2>/dev/null | grep -iE 'usb|tty|gps|1546|u-blox|cdc_acm' | tail -20 || true"
  echo
  echo "== gpsd service =="
  run_remote "systemctl --no-pager status gpsd 2>/dev/null || true"
  echo
  echo "== GPS fix test (gpspipe -n 3) =="
  run_remote "timeout 5 gpspipe -n 3 2>/dev/null || echo 'gpspipe not available or no GPS fix yet'"

# Debug why the VK-172 GPS Grafana dashboard shows no data. Run on target:
#   just gps-dashboard-debug
# Or remotely: just gps-dashboard-debug host=adsb.local
gps-dashboard-debug host="local":
  #!/usr/bin/env bash
  h="{{host}}"
  run_remote() { ssh "root@$h" "$@"; }
  if [ "$h" = "local" ] || [ "$h" = "localhost" ]; then
    run_remote() { eval "$@"; }
  fi
  echo "=== VK-172 GPS dashboard diagnostics ==="
  echo
  echo "1. gpsd-exporter service (must be active):"
  run_remote "systemctl is-active gpsd-exporter 2>/dev/null || echo 'NOT FOUND (gpsd.enable may be false)'"
  run_remote "systemctl --no-pager status gpsd-exporter 2>/dev/null | head -15" || true
  echo
  echo "2. gpsd-exporter metrics (port 9978, expect gpsd_* lines):"
  run_remote "curl -sf http://127.0.0.1:9978/metrics 2>/dev/null | grep -E '^gpsd_' | head -20" || echo "No metrics or exporter not reachable"
  echo
  echo "3. Prometheus scrape of gpsd-exporter:"
  run_remote "curl -sf http://127.0.0.1:9090/api/v1/targets 2>/dev/null | grep -A5 gpsd-exporter" || echo "Check Prometheus targets in Grafana"
  echo
  echo "4. gpsd status (GPS device + fix):"
  run_remote "systemctl --no-pager status gpsd 2>/dev/null | head -10" || true
  run_remote "timeout 2 gpspipe -n 2 2>/dev/null | head -5" || echo "gpspipe: no fix or gpsd not running"
  echo
  echo "Common causes of empty dashboard:"
  echo "  - No GPS fix: VK-172 needs clear sky view; may take 1-5 min outdoors"
  echo "  - gpsd.enable=false: Set services.adsb.ultrafeeder.gpsd.enable = true"
  echo "  - USB GPS not connected or wrong udev: run 'just gps-check host=$h'"
  echo "  - Dashboard time range: try 'Last 15 minutes' in Grafana"

adsbdb-aircraft hex:
  curl -fsSL "https://api.adsbdb.com/v0/aircraft/{{hex}}" | jq

adsbdb-callsign callsign:
  curl -fsSL "https://api.adsbdb.com/v0/callsign/{{callsign}}" | jq

adsbdb-stats:
  curl -fsSL "https://api.adsbdb.com/v0/stats" | jq

adsbdb-route-test callsign="AAL100":
  #!/usr/bin/env bash
  curl -fsSL \
    -H 'Content-Type: application/json' \
    -X POST \
    --data "{\"planes\":[{\"callsign\":\"{{callsign}}\",\"lat\":0,\"lng\":0}]}" \
    "http://127.0.0.1:30888/api/0/routeset" | jq

adsbdb-metrics-test:
  #!/usr/bin/env bash
  set -euo pipefail
  echo "1) ADSBDB bridge /metrics sample:"
  curl -fsSL "http://127.0.0.1:30888/metrics" | head -20
  echo
  echo "2) Prometheus target status for adsbdb-routeapi:"
  curl -fsSL "http://127.0.0.1:9090/api/v1/targets" \
    | jq '.data.activeTargets[] | select(.labels.job=="adsbdb-routeapi") | {health, scrapeUrl, lastError}'

adsbdb-local-proxy-test callsign="AAL100" hex="AD13E4" airline="AAL":
  #!/usr/bin/env bash
  set -euo pipefail
  echo "1) Local callsign proxy"
  curl -fsSL "http://127.0.0.1:30888/api/v0/callsign/{{callsign}}" | jq
  echo
  echo "2) Local aircraft proxy"
  curl -fsSL "http://127.0.0.1:30888/api/v0/aircraft/{{hex}}" | jq
  echo
  echo "3) Local airline proxy"
  curl -fsSL "http://127.0.0.1:30888/api/v0/airline/{{airline}}" | jq

mcp-tools:
  #!/usr/bin/env bash
  set -euo pipefail
  PYTHONPATH=ml python3 - <<'PY'
  import json
  from adsb_mcp_server import _tools
  print(json.dumps([tool["name"] for tool in _tools()], indent=2))
  PY

mcp-call tool args="{}":
  #!/usr/bin/env bash
  set -euo pipefail
  MCP_TOOL='{{tool}}' MCP_ARGS='{{args}}' PYTHONPATH=ml python3 - <<'PY'
  import json
  import os
  from adsb_mcp_server import _tool_call

  payload = _tool_call(os.environ["MCP_TOOL"], json.loads(os.environ["MCP_ARGS"]))
  print(json.dumps(json.loads(payload["content"][0]["text"]), indent=2, sort_keys=True))
  PY

mcp-health:
  #!/usr/bin/env bash
  set -euo pipefail
  MCP_ARGS='{"includeUnits":true}' PYTHONPATH=ml python3 - <<'PY'
  import json
  import os
  from adsb_mcp_server import _tool_call

  payload = _tool_call("station_health", json.loads(os.environ["MCP_ARGS"]))
  print(json.dumps(json.loads(payload["content"][0]["text"]), indent=2, sort_keys=True))
  PY

mcp-adsbdb-enrich limit="10" lookup_limit="5":
  #!/usr/bin/env bash
  set -euo pipefail
  MCP_ARGS='{"limit":{{limit}},"lookupLimit":{{lookup_limit}}}' PYTHONPATH=ml python3 - <<'PY'
  import json
  import os
  from adsb_mcp_server import _tool_call

  payload = _tool_call("adsbdb_enrich_snapshot", json.loads(os.environ["MCP_ARGS"]))
  print(json.dumps(json.loads(payload["content"][0]["text"]), indent=2, sort_keys=True))
  PY

# Verify tar1090 route API: adsbdb bridge, Caddy proxy, ultrafeeder env.
# Run on server: just route-diagnostics
# Or remotely: just route-diagnostics host=adsb.local
route-diagnostics host="local":
  #!/usr/bin/env bash
  h="{{host}}"
  run_remote() { ssh "root@$h" "$@"; }
  if [ "$h" = "local" ] || [ "$h" = "localhost" ]; then
    run_remote() { eval "$@"; }
  fi
  echo "=== tar1090 Route API diagnostics ==="
  echo
  echo "1. adsbdb bridge (direct host:30888):"
  run_remote "curl -sf --max-time 3 -X POST -H 'Content-Type: application/json' -d '{\"planes\":[{\"callsign\":\"AAL100\"}]}' http://127.0.0.1:30888/api/0/routeset 2>/dev/null | head -c 200" || echo "FAIL"
  echo
  echo
  echo "2. via Caddy /adsbdb/ (Host: adsb.local):"
  run_remote "curl -sf --max-time 3 -H 'Host: adsb.local' -X POST -H 'Content-Type: application/json' -d '{\"planes\":[{\"callsign\":\"AAL100\"}]}' http://127.0.0.1/adsbdb/api/0/routeset 2>/dev/null | head -c 200" || echo "FAIL"
  echo
  echo
  echo "3. OPTIONS preflight (CORS):"
  run_remote "curl -sf --max-time 3 -X OPTIONS -H 'Origin: http://tar1090.adsb.local' -H 'Access-Control-Request-Method: POST' -H 'Access-Control-Request-Headers: Content-Type' -H 'Host: adsb.local' -i http://127.0.0.1/adsbdb/api/0/routeset 2>/dev/null | head -15" || echo "FAIL"
  echo
  echo "4. ultrafeeder env (TAR1090_USEROUTEAPI, TAR1090_ROUTEAPIURL):"
  run_remote "docker exec ultrafeeder env 2>/dev/null | grep -E '^TAR1090_(USEROUTEAPI|ROUTEAPIURL)=' || podman exec ultrafeeder env 2>/dev/null | grep -E '^TAR1090_(USEROUTEAPI|ROUTEAPIURL)=' || echo 'Container not running or no match'"
  echo
  echo "Flow: Browser -> Caddy :80 -> adsbdb :30888. Route API is fetched client-side per docker-adsb-ultrafeeder docs."

set-rtl-serial device_index new_serial:
  #!/usr/bin/env bash
  if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    echo "Run as root (sudo)." >&2
    exit 1
  fi

  if ! [[ "{{device_index}}" =~ ^[0-9]+$ ]]; then
    echo "device-index must be numeric" >&2
    exit 1
  fi

  if ! [[ "{{new_serial}}" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "new-serial must match [A-Za-z0-9._-]+" >&2
    exit 1
  fi

  if ! command -v rtl_eeprom >/dev/null 2>&1; then
    echo "rtl_eeprom not found. Install rtl-sdr tools first." >&2
    exit 1
  fi

  echo "Programming device index {{device_index}} with serial '{{new_serial}}'..."
  rtl_eeprom -d "{{device_index}}" -s "{{new_serial}}"

  echo
  echo "Done. Unplug/replug the SDR (or reboot), then verify with:"
  echo "  rtl_test -t"

# Simulated, local and installed dashboards have separate data and sessions.
dashboard-demo port="4174":
  DASHBOARD_DEMO_USB=0 python3 -B dashboard/start.py demo {{quote(port)}}

# Optional local USB detection. The normal demo is safe to screen-share.
dashboard-demo-usb port="4174":
  DASHBOARD_DEMO_USB=1 python3 -B dashboard/start.py demo {{quote(port)}}

dashboard-project port="4175":
  python3 -B dashboard/start.py project {{quote(port)}}

# Issue a fresh local bootstrap code if the project has no accounts yet.
dashboard-pair:
  python3 -B dashboard/start.py pair

dashboard-new port="4175":
  python3 -B dashboard/start.py project {{quote(port)}} new

dashboard-dev port="5174":
  python3 -B dashboard/start.py dev {{quote(port)}}

dashboard-build:
  cd web/station-dashboard && npm ci --ignore-scripts && npm run build

dashboard-unit:
  python3 -B -m unittest discover -s dashboard -p 'test_*.py'

dashboard-test: dashboard-unit
  cd web/station-dashboard && npm ci --ignore-scripts && npm test

# Build and capture an isolated gallery. Install Playwright Chromium first.
dashboard-gallery:
  cd web/station-dashboard && npm ci --ignore-scripts && npm run screenshots

dashboard-import file:
  python3 -B dashboard/worker.py import {{quote(file)}}
