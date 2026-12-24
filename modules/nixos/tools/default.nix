# System-wide ADS-B operator CLI toolset.
#
# Installs diagnostic packages and wrapper scripts (adsb-api, adsb-count,
# ultrafeeder-log, etc.) into the system PATH for all users.
# The Home Manager module (modules/home/default.nix) provides equivalent
# shell aliases for the "adsb" user session.
#
# Option: services.adsb.tools
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.tools;
  ultrafeederCfg = config.services.adsb.ultrafeeder;
  autogainStateFile = lib.attrByPath ["services" "adsb" "autogain" "stateFile"] "/var/lib/adsb/autogain/gain_index" config;
  containerRuntime =
    if ultrafeederCfg.backend == "podman"
    then "${pkgs.podman}/bin/podman"
    else "${pkgs.docker}/bin/docker";
  adsbCliHelpers = [
    (pkgs.writeShellScriptBin "adsb-api" ''
      url="http://127.0.0.1:30152/?all_with_pos"
      if output="$(${lib.getExe pkgs.curl} -fsSL --max-time 5 "$url" 2>/dev/null)"; then
        echo "ADS-B API snapshot (readsb)"
        echo "$output" | ${lib.getExe pkgs.jq}
      else
        echo "ADS-B API: unavailable (readsb not responding on 30152)" >&2
        exit 2
      fi
    '')
    (pkgs.writeShellScriptBin "adsb-count" ''
      url="http://127.0.0.1:30152/?all_with_pos"
      if output="$(${lib.getExe pkgs.curl} -fsSL --max-time 5 "$url" 2>/dev/null)"; then
        count="$(echo "$output" | ${lib.getExe pkgs.jq} -r .resultCount 2>/dev/null || echo "unknown")"
        echo "Aircraft count (readsb): $count"
      else
        echo "Aircraft count (readsb): unavailable (API not reachable)"
        exit 2
      fi
    '')
    (pkgs.writeShellScriptBin "ultrafeeder-log" ''
      echo "Tailing ultrafeeder logs (docker/podman)"
      exec ${lib.getExe' pkgs.systemd "journalctl"} -u docker-ultrafeeder -u podman-ultrafeeder -f
    '')
    (pkgs.writeShellScriptBin "ultrafeeder-status" ''
      if ${lib.getExe' pkgs.systemd "systemctl"} is-active --quiet docker-ultrafeeder; then
        echo "Ultrafeeder service: docker-ultrafeeder (active)"
        exec ${lib.getExe' pkgs.systemd "systemctl"} status docker-ultrafeeder --no-pager
      fi
      if ${lib.getExe' pkgs.systemd "systemctl"} is-active --quiet podman-ultrafeeder; then
        echo "Ultrafeeder service: podman-ultrafeeder (active)"
        exec ${lib.getExe' pkgs.systemd "systemctl"} status podman-ultrafeeder --no-pager
      fi
      echo "Ultrafeeder service not active (docker-ultrafeeder/podman-ultrafeeder)"
      ${lib.getExe' pkgs.systemd "systemctl"} status docker-ultrafeeder --no-pager || \
        exec ${lib.getExe' pkgs.systemd "systemctl"} status podman-ultrafeeder --no-pager
    '')
    (pkgs.writeShellScriptBin "rtl-test" ''
      if [ "$(id -u)" -eq 0 ]; then
        exec ${lib.getExe' pkgs."rtl-sdr-blog" "rtl_test"} -t "$@"
      fi

      if [ -x /run/wrappers/bin/sudo ] && /run/wrappers/bin/sudo -n true >/dev/null 2>&1; then
        exec /run/wrappers/bin/sudo -n ${lib.getExe' pkgs."rtl-sdr-blog" "rtl_test"} -t "$@"
      fi

      echo "rtl-test requires root or a user with access to the SDR device nodes." >&2
      echo "Try: sudo rtl_test -t" >&2
      exit 1
    '')
    (pkgs.writeShellScriptBin "feeders-log" ''
      echo "Tailing feeder container logs (docker/podman)"
      exec ${lib.getExe' pkgs.systemd "journalctl"} -u 'docker-*' -u 'podman-*' -f
    '')
    (pkgs.writeShellScriptBin "adsb-watchdog" ''
      echo "Triggering watchdog check..."
      ${lib.getExe' pkgs.systemd "systemctl"} start adsb-watchdog --no-block
      ${lib.getExe' pkgs.systemd "journalctl"} -u adsb-watchdog --no-pager -n 50
    '')
    (pkgs.writeShellScriptBin "adsb-backup-now" ''
      echo "Triggering backup..."
      ${lib.getExe' pkgs.systemd "systemctl"} start adsb-backup --no-block
      ${lib.getExe' pkgs.systemd "journalctl"} -u adsb-backup --no-pager -n 50
    '')
    (pkgs.writeShellScriptBin "adsb-health" ''
      set -euo pipefail
      header() {
        echo
        echo "== $1 =="
      }
      unit_status() {
        local unit="$1"
        if ${lib.getExe' pkgs.systemd "systemctl"} is-active --quiet "$unit"; then
          echo "$unit: active"
        else
          echo "$unit: inactive"
        fi
      }
      runtime=""
      if command -v docker >/dev/null 2>&1; then
        runtime="docker"
      elif command -v podman >/dev/null 2>&1; then
        runtime="podman"
      fi

      header "Service Summary"
      unit_status docker-ultrafeeder
      unit_status podman-ultrafeeder
      unit_status caddy
      unit_status crowdsec

      header "Ultrafeeder Containers"
      if [ -n "$runtime" ]; then
        if output="$("$runtime" ps --format '{{.Names}}\t{{.Status}}' 2>&1)"; then
          echo "$output" | ${lib.getExe pkgs.gnugrep} -E '^(ultrafeeder|fr24feed|piaware|planefinder|airnavradar|dump978|planefence|skystats|skystats-db)\b' || \
            echo "No feeder containers found"
        else
          echo "Cannot access $runtime API (permission denied)."
          echo "Tip: add your user to the docker group or run with sudo (docker only)."
        fi
      else
        echo "No docker/podman CLI detected"
      fi

      header "API Check"
      if ${lib.getExe pkgs.curl} -fsSL --max-time 5 'http://127.0.0.1:30152/?all_with_pos' >/dev/null 2>&1; then
        echo "readsb API: OK"
      else
        echo "readsb API: unavailable"
      fi

      header "gpsd"
      unit_status gpsd

      header "Grafana + Prometheus"
      unit_status grafana
      unit_status prometheus
      if ${lib.getExe pkgs.curl} -fsSL --max-time 3 "http://127.0.0.1:9090/-/healthy" >/dev/null 2>&1; then
        echo "Prometheus: OK"
      else
        echo "Prometheus: not reachable"
      fi
      if ${lib.getExe pkgs.curl} -fsSL --max-time 3 "http://127.0.0.1:3000/api/health" >/dev/null 2>&1; then
        echo "Grafana API: OK"
      else
        echo "Grafana API: not reachable"
      fi

      header "ADSBDB Route Bridge"
      unit_status adsbdb-routeapi
      if ${lib.getExe pkgs.curl} -fsSL --max-time 3 'http://127.0.0.1:30888/healthz' >/dev/null 2>&1; then
        echo "adsbdb API: OK"
      else
        echo "adsbdb API: not reachable"
      fi
    '')
    (pkgs.writeShellScriptBin "adsb-gain" ''
      gain_file="${autogainStateFile}"
      if ! [ -r "$gain_file" ]; then
        echo "Autogain state file not found. Autogain may not be enabled."
        exit 1
      fi

      state="$(${lib.getExe pkgs.jq} -c . "$gain_file" 2>/dev/null || true)"
      if [ -z "$state" ] || ! echo "$state" | ${lib.getExe pkgs.jq} -e 'type == "object"' >/dev/null 2>&1; then
        echo "Autogain state is still in the legacy index format: $(head -n1 "$gain_file")"
        exit 0
      fi

      live_gain="$(${containerRuntime} exec ${lib.escapeShellArg ultrafeederCfg.containerName} \
        cat /run/readsb/stats.json 2>/dev/null \
        | ${lib.getExe pkgs.jq} -r '.gain_db // "unavailable"' 2>/dev/null || echo unavailable)"

      echo "$state" | ${lib.getExe pkgs.jq} -r --arg live "$live_gain" '
        "Autogain phase: \(.phase // "unknown")",
        "Live gain: \($live) dB",
        "Controller gain: \(.current_gain // "unknown") dB",
        "Selected gain: \(.selected_gain // "pending") dB",
        "Selected score: \(if .selected_score == null then "pending" else (.selected_score | tostring) end)",
        "GPS source: \(.last_gps_source // .last_sample.gps_source // "unknown")",
        "Last verified change: \(if (.last_verified_change | type) == "number" then (.last_verified_change | todateiso8601) else "none" end)",
        "Calibration progress: \((.sequence_index // 0) | tostring)/\((.sequence | length) | tostring)"
      '
    '')
    (pkgs.writeShellScriptBin "adsb-ai-query" ''
            set -euo pipefail

            if [ $# -lt 1 ]; then
              echo "Usage: adsb-ai-query \"your question\""
              exit 1
            fi

            question="$*"
            model="''${ADSB_OLLAMA_MODEL:-qwen2.5:0.5b}"
            readsb_url="''${ADSB_READSB_URL:-http://127.0.0.1:30152/?all_with_pos}"
            ollama_url="''${ADSB_OLLAMA_URL:-http://127.0.0.1:11434/api/generate}"

            snapshot="$(${lib.getExe pkgs.curl} -fsSL --max-time 8 "$readsb_url")"
            compact="$(${lib.getExe pkgs.jq} -c '{
              now,
              resultCount,
              aircraft: ((.aircraft // [])
                | map({hex,flight,lat,lon,alt_baro,gs,track,seen,seen_pos,rssi})
                | sort_by(.seen // 9999)
                | .[:30])
            }' <<< "$snapshot")"

            rules="$(cat <<'EOF'
      You are ADS-B OPS ANALYST running on a local station.

      Rules:
      1) Use only provided ADS-B snapshot data. If data is missing, say so explicitly.
      2) Be operational and concrete. No generic aviation tutorial text.
      3) Never invent aircraft details, routes, or causes.
      4) Prioritize safety and receiver health checks over speculation.
      5) Keep output concise and structured for human operators.
      6) Use UTC timestamps when referencing time.
      7) If confidence is low, state why and what data is needed next.

      Output contract:
      Return STRICT JSON with this shape:
      {
        "summary": "short 1-2 sentence status",
        "traffic": {
          "aircraft_count": number,
          "hotspots": ["short bullet", "..."]
        },
        "notable_aircraft": [
          {"hex":"...","flight":"...","reason":"..."}
        ],
        "alerts": ["..."],
        "recommended_actions": [
          {"priority":"high|medium|low","action":"...","reason":"..."}
        ],
        "confidence": number,
        "limits": ["..."]
      }

      Do not include markdown. Do not include extra keys.
      EOF
            )"

            prompt="$rules\n\nOperator question:\n$question\n\nADS-B snapshot JSON:\n$compact"

            payload="$(${lib.getExe pkgs.jq} -cn --arg model "$model" --arg prompt "$prompt" '{model:$model,prompt:$prompt,stream:false,format:"json",options:{temperature:0.2}}')"
            response="$(${lib.getExe pkgs.curl} -fsSL --max-time 120 -H 'Content-Type: application/json' -d "$payload" "$ollama_url")"

            raw="$(${lib.getExe pkgs.jq} -r '.response // "{}"' <<< "$response")"

            if parsed="$(${lib.getExe pkgs.jq} -e . <<< "$raw" 2>/dev/null)"; then
              normalized="$(${lib.getExe pkgs.jq} -c '
                def norm_priority:
                  (ascii_downcase | gsub("\\s+"; "") ) as $p
                  | if ($p|test("^high$")) then "high"
                    elif ($p|test("^medium$")) then "medium"
                    elif ($p|test("^low$")) then "low"
                    elif ($p|test("high\\|medium\\|low|low\\|medium\\|high|medium\\|high\\|low|medium\\|low\\|high|high,medium,low|low,medium,high")) then "medium"
                    else "medium"
                    end;

                . as $root
                | {
                    summary: ($root.summary // "No summary provided."),
                    traffic: {
                      aircraft_count: ($root.traffic.aircraft_count // "unknown"),
                      hotspots: (($root.traffic.hotspots // []) | map(tostring))
                    },
                    notable_aircraft: (($root.notable_aircraft // [])
                      | map({
                          hex: (.hex // "?"),
                          flight: (.flight // ""),
                          reason: (.reason // "")
                        })),
                    alerts: (($root.alerts // []) | map(tostring)),
                    recommended_actions: (($root.recommended_actions // [])
                      | map({
                          priority: ((.priority // "medium") | tostring | norm_priority),
                          action: (.action // ""),
                          reason: (.reason // "")
                        })),
                    confidence: (
                      ($root.confidence // "unknown") as $c
                      | if ($c|type)=="number" then (if $c > 1 then ($c/100) else $c end)
                        else "unknown"
                        end
                    ),
                    limits: (($root.limits // []) | map(tostring))
                  }
              ' <<< "$parsed")"

              echo "== ADS-B Summary =="
              ${lib.getExe pkgs.jq} -r '.summary // "(none)"' <<< "$normalized"

              echo
              echo "== Traffic =="
              ${lib.getExe pkgs.jq} -r '"Aircraft: \(.traffic.aircraft_count // "unknown")"' <<< "$normalized"
              ${lib.getExe pkgs.jq} -r '(.traffic.hotspots // [])[] | "- " + .' <<< "$normalized"

              echo
              echo "== Notable Aircraft =="
              if [ "$(${lib.getExe pkgs.jq} -r '(.notable_aircraft // []) | length' <<< "$normalized")" = "0" ]; then
                echo "- none"
              else
                ${lib.getExe pkgs.jq} -r '(.notable_aircraft // [])[] | "- [\(.hex // "?")] \(.flight // "") :: \(.reason // "")"' <<< "$normalized"
              fi

              echo
              echo "== Alerts =="
              if [ "$(${lib.getExe pkgs.jq} -r '(.alerts // []) | length' <<< "$normalized")" = "0" ]; then
                echo "- none"
              else
                ${lib.getExe pkgs.jq} -r '(.alerts // [])[] | "- " + .' <<< "$normalized"
              fi

              echo
              echo "== Recommended Actions =="
              if [ "$(${lib.getExe pkgs.jq} -r '(.recommended_actions // []) | length' <<< "$normalized")" = "0" ]; then
                echo "- none"
              else
                ${lib.getExe pkgs.jq} -r '(.recommended_actions // [])[] | "- [\(.priority // "medium")] \(.action // "") :: \(.reason // "")"' <<< "$normalized"
              fi

              echo
              echo "== Confidence =="
              ${lib.getExe pkgs.jq} -r 'if (.confidence|type)=="number" then ("\(.confidence * 100 | floor)%") else "unknown" end' <<< "$normalized"

              echo
              echo "== Limits =="
              if [ "$(${lib.getExe pkgs.jq} -r '(.limits // []) | length' <<< "$normalized")" = "0" ]; then
                echo "- none"
              else
                ${lib.getExe pkgs.jq} -r '(.limits // [])[] | "- " + .' <<< "$normalized"
              fi
            else
              echo "Model returned non-JSON output; showing raw response:"
              echo "$raw"
            fi
    '')
    (pkgs.writeShellScriptBin "adsb-ai-skystats" ''
      set -euo pipefail

      if [ $# -lt 1 ]; then
        echo "Usage: adsb-ai-skystats \"SELECT ...\""
        exit 1
      fi

      sql="$*"
      db_user="''${SKYSTATS_DB_USER:-skystats}"
      db_name="''${SKYSTATS_DB_NAME:-skystats}"
      runtime=""

      if command -v docker >/dev/null 2>&1; then
        runtime="docker"
      elif command -v podman >/dev/null 2>&1; then
        runtime="podman"
      else
        echo "docker/podman not found"
        exit 2
      fi

      if ! "$runtime" ps --format '{{.Names}}' | ${lib.getExe pkgs.gnugrep} -qx 'skystats-db'; then
        echo "skystats-db container is not running"
        exit 3
      fi

      exec "$runtime" exec -i skystats-db psql -U "$db_user" -d "$db_name" -At -F $'\t' -c "$sql"
    '')
    (pkgs.writeShellScriptBin "ollama-cmd" ''
      set -euo pipefail

      if [ $# -lt 1 ]; then
        echo "Usage: ollama-cmd \"what command should I run\""
        exit 1
      fi

      ask="$*"
      model="''${ADSB_OLLAMA_MODEL:-qwen2.5:0.5b}"
      ollama_url="''${ADSB_OLLAMA_URL:-http://127.0.0.1:11434/api/generate}"

      prompt="Generate one safe shell command for this NixOS ADS-B station task. Return strict JSON only with keys: command, explanation, risk. Task: $ask"
      payload="$(${lib.getExe pkgs.jq} -cn --arg model "$model" --arg prompt "$prompt" '{model:$model,prompt:$prompt,stream:false,format:"json"}')"
      raw="$(${lib.getExe pkgs.curl} -fsSL --max-time 120 -H 'Content-Type: application/json' -d "$payload" "$ollama_url")"
      obj="$(${lib.getExe pkgs.jq} -r '.response // "{}"' <<< "$raw")"

      cmd="$(${lib.getExe pkgs.jq} -r '.command // empty' <<< "$obj" 2>/dev/null || true)"
      explanation="$(${lib.getExe pkgs.jq} -r '.explanation // ""' <<< "$obj" 2>/dev/null || true)"
      risk="$(${lib.getExe pkgs.jq} -r '.risk // "unknown"' <<< "$obj" 2>/dev/null || true)"

      if [ -z "$cmd" ]; then
        echo "Model did not return a usable command."
        echo "$raw" | ${lib.getExe pkgs.jq}
        exit 2
      fi

      echo "Command : $cmd"
      echo "Why     : $explanation"
      echo "Risk    : $risk"
      printf "Execute now? [y/N] "
      read -r confirm
      if [ "$confirm" = "y" ] || [ "$confirm" = "Y" ]; then
        exec ${pkgs.runtimeShell} -lc "$cmd"
      fi
      echo "Skipped."
    '')
  ];
in {
  options.services.adsb.tools = {
    enable = lib.mkEnableOption "common ADS-B operations CLI tooling";

    extraPackages = lib.mkOption {
      type = with lib.types; listOf package;
      default = [];
      description = "Extra packages added on top of the default ADS-B toolset.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      [
        pkgs.bc
        pkgs.btop
        pkgs.caddy
        pkgs.colmena
        pkgs.crowdsec
        pkgs.curl
        pkgs.docker-client
        pkgs.dig
        pkgs.ethtool
        pkgs.fd
        pkgs.git
        pkgs.gnumake
        pkgs.gpsd
        pkgs.htop
        pkgs.iftop
        pkgs.iotop
        pkgs.iperf3
        pkgs.iproute2
        pkgs.networkmanager
        pkgs.jq
        pkgs.just
        pkgs.lm_sensors
        pkgs.mtr
        pkgs.nmap
        pkgs.netcat-openbsd
        pkgs.pciutils
        pkgs.podman
        pkgs.procps
        pkgs.python3
        pkgs.readsb
        pkgs.ripgrep
        pkgs."rtl-sdr-blog"
        pkgs.ollama
        pkgs.socat
        pkgs.strace
        pkgs.sysstat
        pkgs.tcpdump
        pkgs.traceroute
        pkgs.tmux
        pkgs.usbutils
        pkgs.vim
        pkgs.wget
      ]
      ++ adsbCliHelpers
      ++ cfg.extraPackages;

    programs.mtr.enable = true;
  };
}
