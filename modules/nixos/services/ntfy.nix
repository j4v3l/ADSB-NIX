# ntfy push notification server.
#
# Runs binwiederhier/ntfy as a lightweight local notification endpoint.
# Useful for Dozzle webhooks, backup notices, and station health alerts.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.ntfy;
  alertCfg = cfg.alerts;
  adsbImages = lib.attrByPath ["services" "adsb" "images"] {} config;
  pullPolicy = adsbImages.pullPolicy or "always";
  ntfyImage = lib.attrByPath ["ntfy"] "binwiederhier/ntfy:latest" adsbImages;
  topicPublishUrl = "http://127.0.0.1:${toString cfg.port}/${alertCfg.topic}";
  stateDir = "/var/lib/adsb/alerts/state";

  # referencing option-stage values during module option evaluation.

  ntfyHealthCheck =
    lib.optionals cfg.enableHealthcheck [
      "--health-cmd=wget -q -O /dev/null http://127.0.0.1/v1/health || exit 1"
      "--health-interval=30s"
      "--health-timeout=5s"
      "--health-retries=3"
      "--health-start-period=20s"
    ]
    ++ lib.optionals (!cfg.enableHealthcheck) ["--no-healthcheck"];

  boolEnv = value:
    if value
    then "true"
    else "false";
in {
  options.services.adsb.ntfy = {
    enable = lib.mkEnableOption "ntfy push notification server";

    port = lib.mkOption {
      type = with lib.types; port;
      default = 2586;
      description = "Host port to bind ntfy (container listens on 80).";
    };

    baseUrl = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "https://ntfy.example.com";
      description = "Optional externally reachable base URL for ntfy links.";
    };

    behindProxy = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Enable proxy-aware behavior (X-Forwarded-* headers).";
    };

    cacheDir = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/ntfy/cache";
      description = "Directory for ntfy cache database state.";
    };

    attachmentCacheDir = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/ntfy/attachments";
      description = "Directory for cached ntfy attachments.";
    };

    extraOptions = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Extra OCI runtime options for the ntfy container.";
    };

    enableHealthcheck = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Enable Docker healthcheck for ntfy using /v1/health endpoint. This allows Dozzle and Docker tooling to show healthy/unhealthy status.";
    };

    alerts = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable host-level ntfy alerting services and timers.";
      };

      topic = lib.mkOption {
        type = with lib.types; str;
        default = "adsb-alerts";
        description = "Topic used for host-level alert notifications.";
      };

      onFailureUnits = lib.mkOption {
        type = with lib.types; listOf str;
        default = [
          "adsb-watchdog"
          "adsb-backup"
          "adsb-ml-exporter"
          "wud-declarative-apply"
          "dozzle-ntfy-bootstrap"
        ];
        description = "Systemd service names that should trigger an ntfy alert via OnFailure.";
      };

      checks = {
        recovery = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Alert when key units recover from failed to active.";
          };

          units = lib.mkOption {
            type = with lib.types; listOf str;
            default = [
              "docker-ultrafeeder.service"
              "docker-dozzle.service"
              "docker-ntfy.service"
              "adsb-ml-exporter.service"
            ];
            description = "Units monitored for failed->active transitions.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "2m";
            description = "Timer interval for recovery checks.";
          };
        };

        disk = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable disk pressure alerts for /var and Docker storage.";
          };

          mounts = lib.mkOption {
            type = with lib.types; listOf str;
            default = [
              "/"
              "/var"
              "/var/lib/docker"
            ];
            description = "Mount paths checked for disk pressure (missing paths are skipped).";
          };

          thresholdPercent = lib.mkOption {
            type = with lib.types; ints.between 1 99;
            default = 85;
            description = "Usage percentage threshold for disk pressure alerting.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "5m";
            description = "Timer interval for disk checks.";
          };
        };

        inodes = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable inode usage threshold alerts for filesystems.";
          };

          mounts = lib.mkOption {
            type = with lib.types; listOf str;
            default = [
              "/"
              "/var"
              "/var/lib/docker"
            ];
            description = "Mount paths checked for inode usage (missing paths are skipped).";
          };

          thresholdPercent = lib.mkOption {
            type = with lib.types; ints.between 1 99;
            default = 85;
            description = "Inode usage percentage threshold for inode pressure alerting.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "5m";
            description = "Timer interval for inode checks.";
          };
        };

        cpu = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable CPU usage threshold alerts.";
          };

          thresholdPercent = lib.mkOption {
            type = with lib.types; ints.between 1 99;
            default = 85;
            description = "Usage percentage threshold for CPU high alerts.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "2m";
            description = "Timer interval for CPU checks.";
          };
        };

        memory = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable memory pressure threshold alerts.";
          };

          thresholdPercent = lib.mkOption {
            type = with lib.types; ints.between 1 99;
            default = 85;
            description = "Usage percentage threshold for memory pressure alerts.";
          };

          swapThresholdPercent = lib.mkOption {
            type = with lib.types; ints.between 1 99;
            default = 85;
            description = "Swap usage percentage threshold for swap pressure alerts when swap is present.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "2m";
            description = "Timer interval for memory checks.";
          };
        };

        fan = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable fan RPM/level alerts for hosts with fan sensors.";
          };

          # RPM thresholds that define increasing levels. For example
          # [1000 2000 3000] will define: level 0 (stopped), level1: 1-999,
          # level2:1000-1999, level3:2000-2999, level4:3000+
          rpmLevels = lib.mkOption {
            type = with lib.types; listOf int;
            default = [1000 2000 3000];
            description = "RPM breakpoints defining fan speed levels (ascending).";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "1m";
            description = "Timer interval for fan sensor checks.";
          };
        };

        battery = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable dynamic battery transition and low-capacity alerts when battery hardware is present.";
          };

          lowThresholdPercent = lib.mkOption {
            type = with lib.types; ints.between 1 99;
            default = 15;
            description = "Battery capacity threshold for low-battery alerts.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "1m";
            description = "Timer interval for battery checks.";
          };
        };

        oomEvents = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable OOM kill event alerts from system journal.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "2m";
            description = "Timer interval for scanning OOM events.";
          };
        };

        backupFreshness = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable stale or missing local backup notifications.";
          };

          maxAgeHours = lib.mkOption {
            type = with lib.types; ints.between 1 720;
            default = 36;
            description = "Maximum age in hours for the newest local backup before an alert is raised.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "30m";
            description = "Timer interval for backup freshness checks.";
          };
        };

        containerHealth = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable transition-based Docker container health alerts.";
          };

          containers = lib.mkOption {
            type = with lib.types; listOf str;
            default = [
              "ultrafeeder"
              "dozzle"
              "ntfy"
              "wud"
            ];
            description = "Container names monitored for running/health transitions.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "2m";
            description = "Timer interval for container health checks.";
          };
        };

        backupSuccess = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Send low-priority ntfy notification after successful adsb-backup run.";
          };
        };

        configApply = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Send highest-priority ntfy notification after each successful NixOS activation (including Colmena apply).";
          };
        };

        wudUpdates = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable stateful WUD update-available/cleared alerts.";
          };

          apiUrl = lib.mkOption {
            type = with lib.types; str;
            default = "http://127.0.0.1:3001/api/containers";
            description = "WUD API endpoint used to detect pending updates.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "15m";
            description = "Timer interval for WUD update checks.";
          };
        };

        network = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable basic network/connectivity checks (default route + target reachability).";
          };

          targets = lib.mkOption {
            type = with lib.types; listOf str;
            default = ["1.1.1.1" "8.8.8.8"];
            description = "IP addresses or hostnames used to verify outbound connectivity.";
          };

          timeoutSeconds = lib.mkOption {
            type = with lib.types; ints.unsigned;
            default = 5;
            description = "Timeout in seconds for per-target connectivity checks.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "2m";
            description = "Timer interval for network/connectivity checks.";
          };
        };

        osUpdates = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = false;
            description = "Enable a conservative OS update availability check (disabled by default).";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "24h";
            description = "Timer interval for OS update checks.";
          };
        };

        crowdsec = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable CrowdSec/Caddy security alerts (new decisions and Caddy error spikes).";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "5m";
            description = "Timer interval for CrowdSec/Caddy security checks.";
          };

          caddyErrorThreshold = lib.mkOption {
            type = with lib.types; ints.unsigned;
            default = 25;
            description = "Alert when caddy.service logs at least this many error-level entries within the check window.";
          };
        };

        sshAccess = {
          enable = lib.mkOption {
            type = with lib.types; bool;
            default = true;
            description = "Enable SSH access alerts from sshd journal entries.";
          };

          interval = lib.mkOption {
            type = with lib.types; str;
            default = "1m";
            description = "Timer interval for polling SSH access events.";
          };

          priority = lib.mkOption {
            type = with lib.types; ints.between 1 5;
            default = 4;
            description = "ntfy priority used for SSH access notifications.";
          };
        };
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        systemd.tmpfiles.rules = [
          "d ${cfg.cacheDir} 0750 root root -"
          "d ${cfg.attachmentCacheDir} 0750 root root -"
        ];

        virtualisation.oci-containers.containers.ntfy = {
          image = ntfyImage;
          pull = pullPolicy;
          cmd = ["serve"];
          ports = ["${toString cfg.port}:80"];
          volumes = [
            "${cfg.cacheDir}:/var/cache/ntfy"
            "${cfg.attachmentCacheDir}:/var/lib/ntfy/attachments"
          ];
          environment = lib.filterAttrs (_: v: v != null) {
            TZ = config.time.timeZone;
            NTFY_BASE_URL = cfg.baseUrl;
            NTFY_BEHIND_PROXY = boolEnv cfg.behindProxy;
            NTFY_CACHE_FILE = "/var/cache/ntfy/cache.db";
            NTFY_ATTACHMENT_CACHE_DIR = "/var/lib/ntfy/attachments";
          };
          extraOptions = ntfyHealthCheck ++ cfg.extraOptions;
        };
      }

      (lib.mkIf alertCfg.enable {
        systemd.services = lib.mkMerge [
          {
            "ntfy-alert@" = {
              description = "Send ntfy alert for failed unit %I";
              after = ["network-online.target" "docker-ntfy.service"];
              wants = ["network-online.target" "docker-ntfy.service"];
              serviceConfig = {
                Type = "oneshot";
                ExecStart =
                  pkgs.writeShellScript "ntfy-alert-unit-failure" ''
                    set -euo pipefail
                    unit="$1"
                    if [ -z "$unit" ]; then
                      unit="unknown"
                    fi
                    host="${config.networking.hostName}"
                    ${pkgs.curl}/bin/curl --silent --show-error --fail \
                      -X POST "${topicPublishUrl}" \
                      -H "Title: Unit Failed ($host)" \
                      -H "Priority: 5" \
                      -H "Tags: warning,rotating_light" \
                      -d "Systemd unit failed: $unit on $host"
                  ''
                  + " %I";
              };
            };
          }
          (lib.listToAttrs (map (unit: {
              name = unit;
              value.unitConfig.OnFailure = ["ntfy-alert@%n.service"];
            })
            alertCfg.onFailureUnits))
        ];

        systemd.tmpfiles.rules = lib.mkAfter [
          "d /var/lib/adsb/alerts 0750 root root -"
          "d ${stateDir} 0750 root root -"
        ];
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.recovery.enable) {
        systemd.services.adsb-alert-recovery-monitor = {
          description = "Monitor key units and alert on recovery";
          after = ["network-online.target" "docker.service" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-recovery-monitor" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_DIR="${stateDir}"
              CURL='${pkgs.curl}/bin/curl'
              SYSTEMCTL='${pkgs.systemd}/bin/systemctl'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              DATE='${pkgs.coreutils}/bin/date'
              ECHO='${pkgs.coreutils}/bin/echo'
              SED='${pkgs.gnused}/bin/sed'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: 3" \
                  -H "Tags: white_check_mark" \
                  -d "$body" >/dev/null || true
              }

              units='${lib.concatStringsSep " " alertCfg.checks.recovery.units}'
              for unit in $units; do
                unit_sanitized="$($ECHO "$unit" | $SED -e 's/[^A-Za-z0-9_.-]/_/g')"
                state_file="$STATE_DIR/recovery-$unit_sanitized.state"
                prev="unknown"
                if [ -f "$state_file" ]; then
                  prev="$($CAT "$state_file" 2>/dev/null || echo unknown)"
                fi

                current="other"
                if "$SYSTEMCTL" is-failed --quiet "$unit"; then
                  current="failed"
                elif "$SYSTEMCTL" is-active --quiet "$unit"; then
                  current="active"
                fi

                if [ "$prev" = "failed" ] && [ "$current" = "active" ]; then
                  ts="$($DATE -Is)"
                  notify "Unit Recovered ($HOST)" "Recovered: $unit on $HOST at $ts"
                fi

                printf '%s\n' "$current" > "$state_file"
              done
            '';
          };
        };

        systemd.timers.adsb-alert-recovery-monitor = {
          description = "Check for recovered key units";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.recovery.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.disk.enable) {
        systemd.services.adsb-alert-disk-check = {
          description = "Check disk usage and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-disk-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              THRESHOLD=${toString alertCfg.checks.disk.thresholdPercent}
              STATE_DIR="${stateDir}"
              CURL='${pkgs.curl}/bin/curl'
              DF='${pkgs.coreutils}/bin/df'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              TAIL='${pkgs.coreutils}/bin/tail'
              TR='${pkgs.coreutils}/bin/tr'
              CUT='${pkgs.coreutils}/bin/cut'
              SED='${pkgs.gnused}/bin/sed'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: 4" \
                  -H "Tags: warning" \
                  -d "$body" >/dev/null || true
              }

              check_mount() {
                mountpoint="$1"
                [ -e "$mountpoint" ] || return 0
                key="$(echo "$mountpoint" | "$SED" -e 's|^/||' -e 's|/|_|g' -e 's|[^A-Za-z0-9_.-]|_|g')"
                [ -n "$key" ] || key="root"
                used="$($DF -P "$mountpoint" | "$TAIL" -n 1 | "$TR" -s ' ' | "$CUT" -d ' ' -f5 | "$TR" -d '%')"
                [ -n "$used" ] || return 0

                state_file="$STATE_DIR/disk-$key.state"
                prev="ok"
                [ -f "$state_file" ] && prev="$($CAT "$state_file" 2>/dev/null || echo ok)"

                if [ "$used" -ge "$THRESHOLD" ]; then
                  if [ "$prev" != "alert" ]; then
                    notify "Disk Usage High ($HOST)" "$mountpoint is at $used% on $HOST (threshold: $THRESHOLD%)"
                  fi
                  echo alert > "$state_file"
                else
                  if [ "$prev" = "alert" ]; then
                    notify "Disk Usage Normalized ($HOST)" "$mountpoint returned to $used% on $HOST"
                  fi
                  echo ok > "$state_file"
                fi
              }

              mounts='${lib.concatStringsSep " " alertCfg.checks.disk.mounts}'
              for mountpoint in $mounts; do
                check_mount "$mountpoint"
              done
            '';
          };
        };

        systemd.timers.adsb-alert-disk-check = {
          description = "Run disk pressure alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "3m";
            OnUnitActiveSec = alertCfg.checks.disk.interval;
            AccuracySec = "15s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.inodes.enable) {
        systemd.services.adsb-alert-inodes-check = {
          description = "Check inode usage and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-inodes-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              THRESHOLD=${toString alertCfg.checks.inodes.thresholdPercent}
              STATE_DIR="${stateDir}"
              CURL='${pkgs.curl}/bin/curl'
              DF='${pkgs.coreutils}/bin/df'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              TAIL='${pkgs.coreutils}/bin/tail'
              TR='${pkgs.coreutils}/bin/tr'
              CUT='${pkgs.coreutils}/bin/cut'
              SED='${pkgs.gnused}/bin/sed'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: 4" \
                  -H "Tags: warning" \
                  -d "$body" >/dev/null || true
              }

              check_mount() {
                mountpoint="$1"
                [ -e "$mountpoint" ] || return 0
                key="$(echo "$mountpoint" | $SED -e 's|^/||' -e 's|/|_|g' -e 's|[^A-Za-z0-9_.-]|_|g')"
                [ -n "$key" ] || key="root"
                inodes_used="$($DF -Pi "$mountpoint" | "$TAIL" -n 1 | "$TR" -s ' ' | "$CUT" -d ' ' -f5 | "$TR" -d '%')"
                [ -n "$inodes_used" ] || return 0

                state_file="$STATE_DIR/inodes-$key.state"
                prev="ok"
                [ -f "$state_file" ] && prev="$($CAT "$state_file" 2>/dev/null || echo ok)"

                if [ "$inodes_used" -ge "$THRESHOLD" ]; then
                  if [ "$prev" != "alert" ]; then
                    notify "Inode Usage High ($HOST)" "$mountpoint inode usage is $inodes_used% on $HOST (threshold: $THRESHOLD%)"
                  fi
                  echo alert > "$state_file"
                else
                  if [ "$prev" = "alert" ]; then
                    notify "Inode Usage Normalized ($HOST)" "$mountpoint inode usage returned to $inodes_used% on $HOST"
                  fi
                  echo ok > "$state_file"
                fi
              }

              mounts='${lib.concatStringsSep " " alertCfg.checks.inodes.mounts}'
              for mountpoint in $mounts; do
                check_mount "$mountpoint"
              done
            '';
          };
        };

        systemd.timers.adsb-alert-inodes-check = {
          description = "Run inode usage alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "3m";
            OnUnitActiveSec = alertCfg.checks.inodes.interval;
            AccuracySec = "15s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.cpu.enable) {
        systemd.services.adsb-alert-cpu-check = {
          description = "Check CPU usage and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-cpu-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              THRESHOLD=${toString alertCfg.checks.cpu.thresholdPercent}
              STATE_FILE="${stateDir}/cpu.state"
              CURL='${pkgs.curl}/bin/curl'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              SLEEP='${pkgs.coreutils}/bin/sleep'
              AWK='${pkgs.gawk}/bin/awk'

              "$MKDIR" -p "${stateDir}"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: computer,warning" \
                  -d "$body" >/dev/null || true
              }

              read_cpu_totals() {
                "$AWK" '/^cpu /{print $2+$3+$4+$5+$6+$7+$8, $5}' /proc/stat
              }

              set -- $(read_cpu_totals)
              total1="$1"
              [ -z "$total1" ] && total1=0
              idle1="$2"
              [ -z "$idle1" ] && idle1=0
              "$SLEEP" 1
              set -- $(read_cpu_totals)
              total2="$1"
              [ -z "$total2" ] && total2=0
              idle2="$2"
              [ -z "$idle2" ] && idle2=0

              total_delta=$((total2 - total1))
              idle_delta=$((idle2 - idle1))
              [ "$total_delta" -gt 0 ] || exit 0
              cpu_used=$(( (100 * (total_delta - idle_delta)) / total_delta ))

              prev="ok"
              [ -f "$STATE_FILE" ] && prev="$($CAT "$STATE_FILE" 2>/dev/null || echo ok)"

              if [ "$cpu_used" -ge "$THRESHOLD" ]; then
                if [ "$prev" != "alert" ]; then
                  notify "CPU Usage High ($HOST)" "CPU usage is $cpu_used% on $HOST (threshold: $THRESHOLD%)" 4
                fi
                echo alert > "$STATE_FILE"
              else
                if [ "$prev" = "alert" ]; then
                  notify "CPU Usage Normalized ($HOST)" "CPU usage returned to $cpu_used% on $HOST" 2
                fi
                echo ok > "$STATE_FILE"
              fi
            '';
          };
        };

        systemd.timers.adsb-alert-cpu-check = {
          description = "Run CPU usage alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.cpu.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.memory.enable) {
        systemd.services.adsb-alert-memory-check = {
          description = "Check memory pressure and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-memory-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              MEM_THRESHOLD=${toString alertCfg.checks.memory.thresholdPercent}
              SWAP_THRESHOLD=${toString alertCfg.checks.memory.swapThresholdPercent}
              STATE_FILE="${stateDir}/memory.state"
              CURL='${pkgs.curl}/bin/curl'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              AWK='${pkgs.gawk}/bin/awk'

              "$MKDIR" -p "${stateDir}"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: warning,floppy_disk" \
                  -d "$body" >/dev/null || true
              }

              mem_total_kb="$($AWK '/^MemTotal:/{print $2}' /proc/meminfo)"
              mem_avail_kb="$($AWK '/^MemAvailable:/{print $2}' /proc/meminfo)"
              [ -n "$mem_total_kb" ] && [ "$mem_total_kb" -gt 0 ] || exit 0
              [ -n "$mem_avail_kb" ] || mem_avail_kb=0
              mem_used_percent=$(( (100 * (mem_total_kb - mem_avail_kb)) / mem_total_kb ))

              swap_total_kb="$($AWK '/^SwapTotal:/{print $2}' /proc/meminfo)"
              swap_free_kb="$($AWK '/^SwapFree:/{print $2}' /proc/meminfo)"
              swap_used_percent=0
              swap_alert=0
              if [ -n "$swap_total_kb" ] && [ "$swap_total_kb" -gt 0 ]; then
                [ -n "$swap_free_kb" ] || swap_free_kb=0
                swap_used_percent=$(( (100 * (swap_total_kb - swap_free_kb)) / swap_total_kb ))
                if [ "$swap_used_percent" -ge "$SWAP_THRESHOLD" ]; then
                  swap_alert=1
                fi
              fi

              current="ok"
              if [ "$mem_used_percent" -ge "$MEM_THRESHOLD" ] || [ "$swap_alert" -eq 1 ]; then
                current="alert"
              fi

              prev="ok"
              [ -f "$STATE_FILE" ] && prev="$($CAT "$STATE_FILE" 2>/dev/null || echo ok)"

              if [ "$current" = "alert" ] && [ "$prev" != "alert" ]; then
                notify "Memory Pressure High ($HOST)" "Mem usage is $mem_used_percent% (threshold: $MEM_THRESHOLD%), swap usage is $swap_used_percent% (threshold: $SWAP_THRESHOLD%) on $HOST" 4
              elif [ "$current" = "ok" ] && [ "$prev" = "alert" ]; then
                notify "Memory Pressure Normalized ($HOST)" "Mem usage returned to $mem_used_percent% and swap usage is $swap_used_percent% on $HOST" 2
              fi

              echo "$current" > "$STATE_FILE"
            '';
          };
        };

        systemd.timers.adsb-alert-memory-check = {
          description = "Run memory pressure alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.memory.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.battery.enable) {
        systemd.services.adsb-alert-battery-check = {
          description = "Check battery state and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-battery-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              LOW_THRESHOLD=${toString alertCfg.checks.battery.lowThresholdPercent}
              STATE_DIR="${stateDir}"
              POWER_STATE_FILE="$STATE_DIR/battery-power.state"
              LOW_STATE_FILE="$STATE_DIR/battery-low.state"
              CURL='${pkgs.curl}/bin/curl'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              AWK='${pkgs.gawk}/bin/awk'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                tags="$4"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: $tags" \
                  -d "$body" >/dev/null || true
              }

              found_battery=0
              on_battery=0
              min_capacity=101

              for ps in /sys/class/power_supply/*; do
                [ -d "$ps" ] || continue
                [ -f "$ps/type" ] || continue
                type="$($CAT "$ps/type" 2>/dev/null || true)"
                if [ "$type" != "Battery" ]; then
                  continue
                fi

                found_battery=1
                status="$($CAT "$ps/status" 2>/dev/null || echo Unknown)"
                if [ "$status" = "Discharging" ]; then
                  on_battery=1
                fi

                if [ -f "$ps/capacity" ]; then
                  cap="$($CAT "$ps/capacity" 2>/dev/null || echo 101)"
                  if "$AWK" -v v="$cap" 'BEGIN{exit !(v ~ /^[0-9]+$/)}'; then
                    if [ "$cap" -lt "$min_capacity" ]; then
                      min_capacity="$cap"
                    fi
                  fi
                fi
              done

              if [ "$found_battery" -eq 0 ]; then
                exit 0
              fi

              current_power="ac"
              [ "$on_battery" -eq 1 ] && current_power="battery"
              prev_power="unknown"
              [ -f "$POWER_STATE_FILE" ] && prev_power="$($CAT "$POWER_STATE_FILE" 2>/dev/null || echo unknown)"

              if [ "$prev_power" = "ac" ] && [ "$current_power" = "battery" ]; then
                notify "Power Source Changed ($HOST)" "Host switched to battery power on $HOST" 4 "battery,warning"
              elif [ "$prev_power" = "battery" ] && [ "$current_power" = "ac" ]; then
                notify "Power Source Restored ($HOST)" "Host returned to AC power on $HOST" 2 "battery,white_check_mark"
              fi
              echo "$current_power" > "$POWER_STATE_FILE"

              prev_low="ok"
              [ -f "$LOW_STATE_FILE" ] && prev_low="$($CAT "$LOW_STATE_FILE" 2>/dev/null || echo ok)"

              if [ "$min_capacity" -le "$LOW_THRESHOLD" ]; then
                if [ "$prev_low" != "alert" ]; then
                  notify "Battery Low ($HOST)" "Battery capacity is $min_capacity% on $HOST (threshold: $LOW_THRESHOLD%)" 5 "battery,rotating_light"
                fi
                echo alert > "$LOW_STATE_FILE"
              else
                if [ "$prev_low" = "alert" ] && [ "$min_capacity" -le 100 ]; then
                  notify "Battery Level Normalized ($HOST)" "Battery capacity recovered to $min_capacity% on $HOST" 2 "battery,white_check_mark"
                fi
                echo ok > "$LOW_STATE_FILE"
              fi
            '';
          };
        };

        systemd.timers.adsb-alert-battery-check = {
          description = "Run battery state alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.battery.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.oomEvents.enable) {
        systemd.services.adsb-alert-oom-events = {
          description = "Check OOM events and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-oom-events" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_DIR="${stateDir}"
              CURSOR_FILE="$STATE_DIR/oom-journal.cursor"
              CURL='${pkgs.curl}/bin/curl'
              JQ='${pkgs.jq}/bin/jq'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              TAIL='${pkgs.coreutils}/bin/tail'
              RM='${pkgs.coreutils}/bin/rm'
              MKTEMP='${pkgs.coreutils}/bin/mktemp'
              JOURNALCTL='${pkgs.systemd}/bin/journalctl'

              "$MKDIR" -p "$STATE_DIR"
              tmp="$($MKTEMP)"

              if [ -s "$CURSOR_FILE" ]; then
                cursor="$($CAT "$CURSOR_FILE" 2>/dev/null || true)"
                if [ -n "$cursor" ]; then
                  "$JOURNALCTL" --after-cursor "$cursor" --no-pager -o json > "$tmp" || true
                else
                  "$JOURNALCTL" --since "-${alertCfg.checks.oomEvents.interval}" --no-pager -o json > "$tmp" || true
                fi
              else
                "$JOURNALCTL" --since "-${alertCfg.checks.oomEvents.interval}" --no-pager -o json > "$tmp" || true
              fi

              while IFS= read -r message; do
                [ -n "$message" ] || continue
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: OOM Event ($HOST)" \
                  -H "Priority: 5" \
                  -H "Tags: warning,skull" \
                  -d "OOM-related event detected on $HOST: $message" >/dev/null || true
              done < <(
                "$JQ" -r '
                  select(.MESSAGE? and (.MESSAGE | test("Out of memory|OOMKilled|Killed process .* out of memory"; "i"))) |
                  .MESSAGE
                ' "$tmp" 2>/dev/null || true
              )

              last_cursor="$($JQ -r '.__CURSOR // empty' "$tmp" 2>/dev/null | "$TAIL" -n 1 || true)"
              if [ -n "$last_cursor" ]; then
                printf '%s\n' "$last_cursor" > "$CURSOR_FILE"
              fi

              "$RM" -f "$tmp"
            '';
          };
        };

        systemd.timers.adsb-alert-oom-events = {
          description = "Run OOM event alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.oomEvents.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.fan.enable) {
        systemd.services.adsb-alert-fan-check = {
          description = "Check fan sensors and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-fan-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_DIR="${stateDir}"
              CURL='${pkgs.curl}/bin/curl'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              AWK='${pkgs.gawk}/bin/awk'
              ECHO='${pkgs.coreutils}/bin/echo'

              RPM_LEVELS="${lib.concatStringsSep " " (lib.map toString alertCfg.checks.fan.rpmLevels)}"
              SED='${pkgs.gnused}/bin/sed'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                tags="$4"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: $tags" \
                  -d "$body" >/dev/null || true
              }

              # Map RPM to level index (0 = stopped)
              rpm_to_level() {
                local rpm="$1"
                local idx=0
                for v in $RPM_LEVELS; do
                  idx=$((idx + 1))
                  if [ "$rpm" -lt "$v" ]; then
                    echo "$idx"
                    return
                  fi
                done
                # above highest breakpoint
                echo $((idx + 1))
              }

              for sensor in /sys/class/hwmon/*/fan*_input; do
                [ -f "$sensor" ] || continue
                name="$(basename "$sensor")"
                key="fan-$(echo "$sensor" | $SED -e 's#/sys/class/hwmon/##' -e 's#/#_#g' -e 's/[^A-Za-z0-9_.-]/_/g')"
                rpm_raw="$($CAT "$sensor" 2>/dev/null || echo 0)"
                rpm="$rpm_raw"

                state_file="$STATE_DIR/$key.state"
                prev="stopped"
                [ -f "$state_file" ] && prev="$($CAT "$state_file" 2>/dev/null || echo stopped)"

                if [ "$rpm" -le 0 ]; then
                  # fan stopped
                  if [ "$prev" != "stopped" ]; then
                    notify "Fan Stopped ($HOST)" "$name has stopped (rpm=0) on $HOST" 4 "fan,warning"
                  fi
                  echo stopped > "$state_file"
                  continue
                fi

                level="$(rpm_to_level "$rpm")"
                prev_level="unknown"
                if printf '%s' "$prev" | grep -qE '^[0-9]+$'; then
                  prev_level="$prev"
                fi

                # notify on start
                if [ "$prev" = "stopped" ]; then
                  notify "Fan Started ($HOST)" "$name started at rpm $rpm (level $level) on $HOST" 3 "fan,rocket"
                fi

                # notify on level increase
                if [ "$prev_level" = "unknown" ] || [ "$level" -gt "$prev_level" ]; then
                  notify "Fan Level Increased ($HOST)" "$name rpm $rpm moved to level $level on $HOST" 3 "fan,arrow_up"
                fi

                echo "$level" > "$state_file"
              done
            '';
          };
        };

        systemd.timers.adsb-alert-fan-check = {
          description = "Run fan sensor alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.fan.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.network.enable) {
        systemd.services.adsb-alert-network-check = {
          description = "Check network connectivity and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-network-check" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_FILE="${stateDir}/network.state"
              CURL='${pkgs.curl}/bin/curl'
              IP='${pkgs.iproute2}/bin/ip'
              PING='${pkgs.iputils}/bin/ping'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              SED='${pkgs.gnused}/bin/sed'

              TARGETS='${lib.concatStringsSep " " alertCfg.checks.network.targets}'
              TIMEOUT=${toString alertCfg.checks.network.timeoutSeconds}

              "$MKDIR" -p "${stateDir}"

              notify() {
                title="$1"
                body="$2"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: 5" \
                  -H "Tags: signal" \
                  -d "$body" >/dev/null || true
              }

              current="ok"

              # ensure we have a default route
              if ! $IP route show default 2>/dev/null | $SED -n '1p' >/dev/null 2>&1; then
                current="alert"
                detail="No default route configured"
              else
                # check reachability of targets
                for t in $TARGETS; do
                  if ! $PING -c 1 -W $TIMEOUT "$t" >/dev/null 2>&1; then
                    current="alert"
                    detail="Unable to reach $t from $HOST"
                    break
                  fi
                done
              fi

              prev="ok"
              [ -f "$STATE_FILE" ] && prev="$($CAT "$STATE_FILE" 2>/dev/null || echo ok)"

              if [ "$current" = "alert" ] && [ "$prev" != "alert" ]; then
                notify "Network Connectivity Problem ($HOST)" "$detail"
              elif [ "$current" = "ok" ] && [ "$prev" = "alert" ]; then
                notify "Network Connectivity Restored ($HOST)" "Connectivity restored on $HOST"
              fi

              echo "$current" > "$STATE_FILE"
            '';
          };
        };

        systemd.timers.adsb-alert-network-check = {
          description = "Run network/connectivity alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "1m";
            OnUnitActiveSec = alertCfg.checks.network.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.osUpdates.enable) {
        systemd.services.adsb-alert-os-updates = {
          description = "Check for OS channel updates and alert to ntfy (conservative)";
          after = ["network-online.target" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-os-updates" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_FILE="${stateDir}/os-updates.state"
              CURL='${pkgs.curl}/bin/curl'
              NIX_CHANNEL='${pkgs.nix}/bin/nix-channel'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'

              "$MKDIR" -p "${stateDir}"

              notify() {
                title="$1"
                body="$2"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: 3" \
                  -H "Tags: package" \
                  -d "$body" >/dev/null || true
              }

              # Conservative approach: run `nix-channel --update` and treat any output as an indication of updated channels.
              out="$($NIX_CHANNEL --update 2>&1 || true)"
              current="ok"
              detail=""
              if [ -n "$out" ]; then
                current="alert"
                detail="Channel updates detected: $(echo "$out" | ${pkgs.gnused}/bin/sed -n '1,3p')"
              fi

              prev="ok"
              [ -f "$STATE_FILE" ] && prev="$($CAT "$STATE_FILE" 2>/dev/null || echo ok)"

              if [ "$current" = "alert" ] && [ "$prev" != "alert" ]; then
                notify "OS Updates Available ($HOST)" "$detail"
              elif [ "$current" = "ok" ] && [ "$prev" = "alert" ]; then
                notify "OS Updates Cleared ($HOST)" "No channel updates detected"
              fi

              echo "$current" > "$STATE_FILE"
            '';
          };
        };

        systemd.timers.adsb-alert-os-updates = {
          description = "Run OS update availability checks";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "10m";
            OnUnitActiveSec = alertCfg.checks.osUpdates.interval;
            AccuracySec = "30s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.backupFreshness.enable) {
        systemd.services.adsb-alert-backup-freshness = {
          description = "Check backup freshness and alert to ntfy";
          after = ["network-online.target" "docker-ntfy.service" "adsb-backup.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-backup-freshness" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              DESTINATION="${config.services.adsb.backup.destination or ""}"
              MAX_AGE_HOURS=${toString alertCfg.checks.backupFreshness.maxAgeHours}
              STATE_FILE="${stateDir}/backup-freshness.state"
              CURL='${pkgs.curl}/bin/curl'
              CAT='${pkgs.coreutils}/bin/cat'
              FIND='${pkgs.findutils}/bin/find'
              LS='${pkgs.coreutils}/bin/ls'
              HEAD='${pkgs.coreutils}/bin/head'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              ECHO='${pkgs.coreutils}/bin/echo'
              SED='${pkgs.gnused}/bin/sed'

              "$MKDIR" -p "${stateDir}"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: package,warning" \
                  -d "$body" >/dev/null || true
              }

              dest_no_scheme="$($ECHO "$DESTINATION" | $SED -e 's/^[^:]*://')"
              if [ -z "$DESTINATION" ] || [ "$dest_no_scheme" != "$DESTINATION" ]; then
                exit 0
              fi

              latest_dir="$($LS -1dt "$DESTINATION"/adsb-backup-* 2>/dev/null | "$HEAD" -n 1 || true)"
              current="ok"
              detail=""

              if [ -z "$latest_dir" ] || [ ! -d "$latest_dir" ]; then
                current="alert"
                detail="No backup directories found under $DESTINATION"
              else
                if ! "$FIND" "$latest_dir" -maxdepth 1 -mindepth 1 \( -name '*.tar.gz' -o -name '*.sql.gz' \) | ${pkgs.gnugrep}/bin/grep -q .; then
                  current="alert"
                  detail="Latest backup directory $latest_dir does not contain expected archives"
                elif ! "$FIND" "$latest_dir" -maxdepth 0 -mmin -$((MAX_AGE_HOURS * 60)) | ${pkgs.gnugrep}/bin/grep -q .; then
                  current="alert"
                  detail="$(printf \"Latest backup %s is older than %sh\" \"$latest_dir\" \"$MAX_AGE_HOURS\")"
                fi
              fi

              prev="ok"
              [ -f "$STATE_FILE" ] && prev="$($CAT "$STATE_FILE" 2>/dev/null || echo ok)"

              if [ "$current" = "alert" ] && [ "$prev" != "alert" ]; then
                notify "Backup Freshness Alert ($HOST)" "$detail" 4
              elif [ "$current" = "ok" ] && [ "$prev" = "alert" ]; then
                notify "Backup Freshness Normalized ($HOST)" "Latest backup artifacts are present and fresh on $HOST" 2
              fi

              echo "$current" > "$STATE_FILE"
            '';
          };
        };

        systemd.timers.adsb-alert-backup-freshness = {
          description = "Run backup freshness alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "6m";
            OnUnitActiveSec = alertCfg.checks.backupFreshness.interval;
            AccuracySec = "30s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.containerHealth.enable) {
        systemd.services.adsb-alert-container-health = {
          description = "Check container health and alert to ntfy";
          after = ["docker.service" "docker-ntfy.service"];
          requires = ["docker.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-container-health" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_DIR="${stateDir}"
              CURL='${pkgs.curl}/bin/curl'
              DOCKER='${pkgs.docker}/bin/docker'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: rotating_light" \
                  -d "$body" >/dev/null || true
              }

              containers='${lib.concatStringsSep " " alertCfg.checks.containerHealth.containers}'
              for c in $containers; do
                state_file="$STATE_DIR/health-$c.state"
                prev="unknown"
                [ -f "$state_file" ] && prev="$($CAT "$state_file" 2>/dev/null || echo unknown)"

                running="$($DOCKER inspect --format='{{.State.Running}}' "$c" 2>/dev/null || echo false)"
                health="$($DOCKER inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$c" 2>/dev/null || echo missing)"

                if [ "$running" != "true" ]; then
                  current="not-running"
                elif [ "$health" = "healthy" ] || [ "$health" = "none" ]; then
                  current="ok"
                else
                  current="unhealthy"
                fi

                if [ "$prev" != "$current" ]; then
                  if [ "$current" = "unhealthy" ] || [ "$current" = "not-running" ]; then
                    notify "Container Health Alert ($HOST)" "$c is $current (health=$health) on $HOST" 5
                  elif [ "$prev" = "unhealthy" ] || [ "$prev" = "not-running" ]; then
                    notify "Container Recovered ($HOST)" "$c recovered to healthy state on $HOST" 3
                  fi
                fi

                echo "$current" > "$state_file"
              done
            '';
          };
        };

        systemd.timers.adsb-alert-container-health = {
          description = "Run container health alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "2m";
            OnUnitActiveSec = alertCfg.checks.containerHealth.interval;
            AccuracySec = "10s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.backupSuccess.enable) {
        systemd.services.adsb-backup.serviceConfig.ExecStartPost = lib.mkAfter [
          ''${pkgs.runtimeShell} -lc '${pkgs.curl}/bin/curl --silent --show-error --fail -X POST "${topicPublishUrl}" -H "Title: Backup Completed (${config.networking.hostName})" -H "Priority: 2" -H "Tags: package" -d "adsb-backup finished successfully" >/dev/null || true' ''
        ];
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.configApply.enable) {
        system.activationScripts.adsbNtfyConfigApplied = {
          supportsDryActivation = true;
          text = ''
            if [ "''${NIXOS_ACTION:-switch}" = "dry-activate" ]; then
              exit 0
            fi

            host="${config.networking.hostName}"
            now="$(${pkgs.coreutils}/bin/date -Is)"
            # Best-effort only: never fail activation due to notification transport.
            ${pkgs.curl}/bin/curl --silent --show-error --fail \
              -X POST "${topicPublishUrl}" \
              -H "Title: Config Applied ($host)" \
              -H "Priority: 5" \
              -H "Tags: tada,rocket" \
              -d "NixOS activation completed on $host at $now" >/dev/null || true
          '';
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.wudUpdates.enable) {
        systemd.services.adsb-alert-wud-updates = {
          description = "Check WUD updates and alert to ntfy";
          after = ["network-online.target" "docker-wud.service" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-wud.service" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-wud-updates" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_FILE="${stateDir}/wud-updates.state"
              CURL='${pkgs.curl}/bin/curl'
              JQ='${pkgs.jq}/bin/jq'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'

              "$MKDIR" -p "${stateDir}"

              json="$($CURL --silent --show-error --fail --max-time 8 "${alertCfg.checks.wudUpdates.apiUrl}" 2>/dev/null || echo '[]')"
              count="$($JQ -r '[.. | objects | select(has("updateAvailable")) | select(.updateAvailable == true)] | length' <<<"$json" 2>/dev/null || echo 0)"
              [ -n "$count" ] || count=0

              prev="0"
              [ -f "$STATE_FILE" ] && prev="$($CAT "$STATE_FILE" 2>/dev/null || echo 0)"

              if [ "$count" -gt 0 ] && [ "$prev" = "0" ]; then
                names="$($JQ -r '[.. | objects | select((.updateAvailable // false) == true) | (.name // empty)] | unique | map(select(. != "")) | join(", ")' <<<"$json" 2>/dev/null || echo "")"
                msg="WUD reports $count container update(s) available on $HOST"
                if [ -n "$names" ]; then
                  msg="$msg: $names"
                fi
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: Updates Available ($HOST)" \
                  -H "Priority: 2" \
                  -H "Tags: new" \
                  -d "$msg" >/dev/null || true
              elif [ "$count" -eq 0 ] && [ "$prev" != "0" ]; then
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: Updates Cleared ($HOST)" \
                  -H "Priority: 1" \
                  -H "Tags: white_check_mark" \
                  -d "No pending WUD updates on $HOST" >/dev/null || true
              fi

              echo "$count" > "$STATE_FILE"
            '';
          };
        };

        systemd.timers.adsb-alert-wud-updates = {
          description = "Run WUD update alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "5m";
            OnUnitActiveSec = alertCfg.checks.wudUpdates.interval;
            AccuracySec = "1m";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.crowdsec.enable) {
        systemd.services.adsb-alert-crowdsec = {
          description = "Check CrowdSec/Caddy security signals and alert to ntfy";
          after = ["network-online.target" "crowdsec.service" "caddy.service" "docker-ntfy.service"];
          wants = ["network-online.target" "crowdsec.service" "caddy.service" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-crowdsec" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_DIR="${stateDir}"
              CURL='${pkgs.curl}/bin/curl'
              JQ='${pkgs.jq}/bin/jq'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              CAT='${pkgs.coreutils}/bin/cat'
              JOURNALCTL='${pkgs.systemd}/bin/journalctl'

              "$MKDIR" -p "$STATE_DIR"

              notify() {
                title="$1"
                body="$2"
                priority="$3"
                tags="$4"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: $title" \
                  -H "Priority: $priority" \
                  -H "Tags: $tags" \
                  -d "$body" >/dev/null || true
              }

              # A) CrowdSec decisions count transition
              if [ -x "${lib.getExe' config.services.crowdsec.package "cscli"}" ]; then
                decisions_json="$(${lib.getExe' config.services.crowdsec.package "cscli"} decisions list --output json 2>/dev/null || echo '[]')"
                decision_count="$($JQ -r 'if type=="array" then length else 0 end' <<<"$decisions_json" 2>/dev/null || echo 0)"
                [ -n "$decision_count" ] || decision_count=0

                decision_state_file="$STATE_DIR/crowdsec-decisions.state"
                prev_decisions="0"
                [ -f "$decision_state_file" ] && prev_decisions="$($CAT "$decision_state_file" 2>/dev/null || echo 0)"

                if [ "$decision_count" -gt "$prev_decisions" ]; then
                  delta=$((decision_count - prev_decisions))
                  notify "CrowdSec New Decisions ($HOST)" "CrowdSec added $delta new decision(s); total active: $decision_count" 4 "shield,warning"
                elif [ "$decision_count" -eq 0 ] && [ "$prev_decisions" -gt 0 ]; then
                  notify "CrowdSec Decisions Cleared ($HOST)" "CrowdSec active decisions returned to 0 on $HOST" 2 "white_check_mark,shield"
                fi

                echo "$decision_count" > "$decision_state_file"
              fi

              # B) Caddy error spike in last interval window
              caddy_errors="$($JOURNALCTL -u caddy.service --since "-${alertCfg.checks.crowdsec.interval}" --no-pager -o cat 2>/dev/null | ${pkgs.gnugrep}/bin/grep -ic 'error' || true)"
              if [ -z "$caddy_errors" ]; then
                caddy_errors=0
              fi

              caddy_state_file="$STATE_DIR/caddy-error-spike.state"
              prev_spike="0"
              [ -f "$caddy_state_file" ] && prev_spike="$($CAT "$caddy_state_file" 2>/dev/null || echo 0)"

              if [ "$caddy_errors" -ge ${toString alertCfg.checks.crowdsec.caddyErrorThreshold} ]; then
                if [ "$prev_spike" != "1" ]; then
                  notify "Caddy Error Spike ($HOST)" "Detected $caddy_errors caddy error log entries in the last ${alertCfg.checks.crowdsec.interval}" 4 "warning,traffic_light"
                fi
                echo 1 > "$caddy_state_file"
              else
                if [ "$prev_spike" = "1" ]; then
                  notify "Caddy Error Spike Cleared ($HOST)" "Caddy error rate normalized ($caddy_errors errors in last ${alertCfg.checks.crowdsec.interval})" 2 "white_check_mark,traffic_light"
                fi
                echo 0 > "$caddy_state_file"
              fi
            '';
          };
        };

        systemd.timers.adsb-alert-crowdsec = {
          description = "Run CrowdSec/Caddy security alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "4m";
            OnUnitActiveSec = alertCfg.checks.crowdsec.interval;
            AccuracySec = "20s";
          };
        };
      })

      (lib.mkIf (alertCfg.enable && alertCfg.checks.sshAccess.enable) {
        systemd.services.adsb-alert-ssh-access = {
          description = "Check SSH access events and alert to ntfy";
          after = ["network-online.target" "sshd.service" "docker-ntfy.service"];
          wants = ["network-online.target" "docker-ntfy.service"];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "adsb-alert-ssh-access" ''
              set -euo pipefail

              HOST="${config.networking.hostName}"
              STATE_DIR="${stateDir}"
              CURSOR_FILE="$STATE_DIR/ssh-journal.cursor"
              CURL='${pkgs.curl}/bin/curl'
              JQ='${pkgs.jq}/bin/jq'
              MKDIR='${pkgs.coreutils}/bin/mkdir'
              TAIL='${pkgs.coreutils}/bin/tail'
              CAT='${pkgs.coreutils}/bin/cat'
              RM='${pkgs.coreutils}/bin/rm'
              MKTEMP='${pkgs.coreutils}/bin/mktemp'
              JOURNALCTL='${pkgs.systemd}/bin/journalctl'

              "$MKDIR" -p "$STATE_DIR"
              tmp="$($MKTEMP)"

              if [ -s "$CURSOR_FILE" ]; then
                cursor="$($CAT "$CURSOR_FILE" 2>/dev/null || true)"
                if [ -n "$cursor" ]; then
                  "$JOURNALCTL" -u sshd.service --after-cursor "$cursor" --no-pager -o json > "$tmp" || true
                else
                  "$JOURNALCTL" -u sshd.service --since "-${alertCfg.checks.sshAccess.interval}" --no-pager -o json > "$tmp" || true
                fi
              else
                "$JOURNALCTL" -u sshd.service --since "-${alertCfg.checks.sshAccess.interval}" --no-pager -o json > "$tmp" || true
              fi

              # Alert on successful SSH authentication events and include IP/user details.
              while IFS=$'\t' read -r user ip method port; do
                [ -n "$user" ] || continue
                [ -n "$ip" ] || continue
                msg="SSH login: user=$user from ip=$ip method=$method port=$port on $HOST"
                "$CURL" --silent --show-error --fail \
                  -X POST "${topicPublishUrl}" \
                  -H "Title: SSH Access ($HOST)" \
                  -H "Priority: ${toString alertCfg.checks.sshAccess.priority}" \
                  -H "Tags: key,lock" \
                  -d "$msg" >/dev/null || true
              done < <(
                "$JQ" -r '
                  select(.MESSAGE? and (.MESSAGE | test("^Accepted "))) |
                  (.MESSAGE | capture("^Accepted (?<method>\\S+) for (?<user>\\S+) from (?<ip>\\S+) port (?<port>\\d+).*")) |
                  [.user, .ip, .method, .port] | @tsv
                ' "$tmp" 2>/dev/null || true
              )

              last_cursor="$($JQ -r '.__CURSOR // empty' "$tmp" 2>/dev/null | "$TAIL" -n 1 || true)"
              if [ -n "$last_cursor" ]; then
                printf '%s\n' "$last_cursor" > "$CURSOR_FILE"
              fi

              "$RM" -f "$tmp"
            '';
          };
        };

        systemd.timers.adsb-alert-ssh-access = {
          description = "Run SSH access alerts";
          wantedBy = ["timers.target"];
          timerConfig = {
            OnBootSec = "90s";
            OnUnitActiveSec = alertCfg.checks.sshAccess.interval;
            AccuracySec = "10s";
          };
        };
      })
    ]
  );
}
