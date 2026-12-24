# ADS-B health watchdog service.
#
# Runs a systemd timer that monitors SDR device presence, ultrafeeder
# container health, sidecar container status, and aircraft message rate.
# Optionally restarts unhealthy containers and logs warnings to the journal.
#
# Option: services.adsb.watchdog
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.watchdog;
  uCfg = config.services.adsb.ultrafeeder;

  runtime =
    if uCfg.backend == "docker"
    then "${pkgs.docker}/bin/docker"
    else "${pkgs.podman}/bin/podman";

  inherit (uCfg) sidecars;
  aviation = config.services.adsb.aviation.apps or {};
  enabledApps = lib.filterAttrs (_: app: app.enable) aviation;
  catalog = builtins.fromJSON (builtins.readFile ../../../web/station-dashboard/src/lib/catalog.json);
  usesRtl =
    (uCfg.readsb.useSdr && uCfg.readsb.deviceType == "rtlsdr")
    || (sidecars.enable && sidecars.dump978.enable && sidecars.dump978.deviceType == "rtlsdr")
    || lib.any (key: (catalog.apps.${key}.radio or null) == "rtl") (builtins.attrNames enabledApps);
  # A standalone 1090 MHz receiver can run without any optional containers.
  enabledSidecars =
    lib.optionals sidecars.enable (
      lib.optional sidecars.fr24.enable "fr24feed"
      ++ lib.optional sidecars.piaware.enable "piaware"
      ++ lib.optional sidecars.planefinder.enable "planefinder"
      ++ lib.optional sidecars.airnavRadar.enable "airnavradar"
      ++ lib.optional sidecars.planefence.enable "planefence"
      ++ lib.optionals sidecars.skystats.enable ["skystats-db" "skystats"]
      ++ lib.optional sidecars.dump978.enable "dump978"
      ++ lib.optional sidecars.opensky.enable "opensky"
      ++ lib.optional sidecars.radarbox.enable "radarbox"
      ++ lib.optional sidecars.planewatch.enable "planewatch"
      ++ lib.optional sidecars.adsbhub.enable "adsbhub"
    )
    ++ builtins.attrNames enabledApps;

  watchdogScript = pkgs.writeShellApplication {
    name = "adsb-watchdog";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gnugrep
      jq
      systemd
      usbutils
    ];
    text = ''
      set -euo pipefail

      STATUS=0
      RUNTIME="${runtime}"
      READSB_API="http://127.0.0.1:${toString (uCfg.ports.readsbApi or 30152)}/?all_with_pos"
      MIN_AIRCRAFT=${toString cfg.minAircraftWarning}
      RESTART=${
        if cfg.restartUnhealthy
        then "1"
        else "0"
      }
      RESTART_WAIT_SECONDS=${toString cfg.restartWaitSeconds}
      FAIL_ON_UNHEALTHY=${
        if cfg.failOnUnhealthy
        then "1"
        else "0"
      }

      log_warn() { echo "WATCHDOG WARNING: $*" >&2; }
      log_info() { echo "WATCHDOG: $*"; }
      log_ok()   { echo "WATCHDOG OK: $*"; }

      wait_for_container_running() {
        local name="$1"
        local waited=0

        while [ "$waited" -lt "$RESTART_WAIT_SECONDS" ]; do
          if "$RUNTIME" inspect --format='{{.State.Running}}' "$name" 2>/dev/null | grep -q true; then
            return 0
          fi
          sleep 1
          waited=$((waited + 1))
        done

        return 1
      }

      # 1. A network receiver or alternate front end can run without RTL hardware.
      ${lib.optionalString usesRtl ''
        if lsusb 2>/dev/null | grep -qiE '(0bda:(2832|2838|283f))'; then
          log_ok "RTL-SDR device detected"
        else
          log_warn "No RTL-SDR device found on USB bus"
          STATUS=1
        fi
      ''}

      # 2. Check ultrafeeder container
      container_name="${uCfg.containerName}"
      if "$RUNTIME" inspect --format='{{.State.Running}}' "$container_name" 2>/dev/null | grep -q true; then
        log_ok "Container $container_name is running"
      else
        log_warn "Container $container_name is NOT running"
        if [ "$RESTART" = "1" ]; then
          log_info "Starting $container_name"
          systemctl start "docker-$container_name.service" 2>/dev/null \
            || systemctl start "podman-$container_name.service" 2>/dev/null \
            || true
          if wait_for_container_running "$container_name"; then
            log_ok "Container $container_name recovered after start attempt"
          else
            STATUS=1
          fi
        else
          STATUS=1
        fi
      fi

      # 3. Check aircraft message rate
      if aircraft_json=$(curl -fsSL --max-time 5 "$READSB_API" 2>/dev/null); then
        count=$(echo "$aircraft_json" | jq -r '.resultCount // 0')
        log_info "Aircraft with position: $count"
        if [ "$count" -lt "$MIN_AIRCRAFT" ]; then
          log_warn "Aircraft count ($count) below minimum threshold ($MIN_AIRCRAFT)"
          STATUS=1
        fi
      else
        log_warn "Failed to reach readsb API at $READSB_API"
        STATUS=1
      fi

      # 4. Check enabled sidecar containers
      sidecars=(${lib.escapeShellArgs enabledSidecars})
      for name in "''${sidecars[@]}"; do
        if "$RUNTIME" inspect --format='{{.State.Running}}' "$name" 2>/dev/null | grep -q true; then
          log_ok "Sidecar $name is running"
        else
          log_warn "Sidecar $name is NOT running"
          if [ "$RESTART" = "1" ]; then
            log_info "Starting $name"
            systemctl start "docker-$name.service" 2>/dev/null \
              || systemctl start "podman-$name.service" 2>/dev/null \
              || true
            if wait_for_container_running "$name"; then
              log_ok "Sidecar $name recovered after start attempt"
            else
              STATUS=1
            fi
          else
            STATUS=1
          fi
        fi
      done

      # 5. Check ADSBDB health (if enabled)
      ${lib.optionalString config.services.adsb.adsbdb.enable ''
        if curl -fsSL --max-time 3 "http://127.0.0.1:${toString config.services.adsb.adsbdb.port}/healthz" >/dev/null 2>&1; then
          log_ok "ADSBDB route bridge is healthy"
        else
          log_warn "ADSBDB route bridge health check failed"
          STATUS=1
        fi
      ''}

      # 6. Check Grafana and Prometheus (if enabled)
      ${lib.optionalString config.services.adsb.grafana.enable ''
        if curl -fsSL --max-time 3 "http://127.0.0.1:${toString config.services.adsb.grafana.prometheusPort}/-/healthy" >/dev/null 2>&1; then
          log_ok "Prometheus is healthy"
        else
          log_warn "Prometheus health check failed"
          STATUS=1
        fi
        if curl -fsSL --max-time 3 "http://127.0.0.1:${toString config.services.adsb.grafana.grafanaPort}/api/health" >/dev/null 2>&1; then
          log_ok "Grafana is healthy"
        else
          log_warn "Grafana health check failed"
          STATUS=1
        fi
      ''}

      if [ "$STATUS" -eq 0 ]; then
        log_ok "All checks passed"
      fi

      if [ "$FAIL_ON_UNHEALTHY" = "1" ]; then
        exit "$STATUS"
      else
        exit 0
      fi
    '';
  };
in {
  options.services.adsb.watchdog = {
    enable = lib.mkEnableOption "ADS-B health watchdog timer";

    checkIntervalSeconds = lib.mkOption {
      type = with lib.types; ints.between 10 3600;
      default = 60;
      description = "Interval in seconds between watchdog health checks.";
    };

    minAircraftWarning = lib.mkOption {
      type = with lib.types; ints.unsigned;
      default = 0;
      description = "Log a warning when the aircraft-with-position count drops below this value. Set to 0 to disable.";
    };

    restartUnhealthy = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Automatically restart containers detected as not running.";
    };

    restartWaitSeconds = lib.mkOption {
      type = with lib.types; ints.between 1 300;
      default = 30;
      description = ''
        Seconds to wait after starting a missing container before considering
        the recovery attempt failed. This avoids false failures during image
        pulls or first-start initialization.
      '';
    };

    failOnUnhealthy = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = ''
        When true, the watchdog exits non-zero when any check fails, causing
        systemd to mark the service as failed (and Colmena activation to fail).
        When false (default), the watchdog always exits 0 so deployment succeeds
        even if sidecars are still starting or temporarily down.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = uCfg.enable;
        message = "services.adsb.watchdog requires services.adsb.ultrafeeder.enable = true.";
      }
    ];

    systemd.services.adsb-watchdog = {
      description = "ADS-B health watchdog";
      after = ["network-online.target" "docker.service"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${watchdogScript}/bin/adsb-watchdog";
      };
    };

    systemd.timers.adsb-watchdog = {
      description = "Run ADS-B health watchdog periodically";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "120s";
        OnUnitActiveSec = "${toString cfg.checkIntervalSeconds}s";
        AccuracySec = "5s";
      };
    };
  };
}
