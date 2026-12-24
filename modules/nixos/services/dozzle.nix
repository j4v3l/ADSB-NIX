# Dozzle real-time container log viewer.
#
# Runs the amir20/dozzle container with access to the Docker socket so you can
# view logs of ultrafeeder and sidecar containers in a browser. Supports
# fuzzy search, regex, split view, dark mode, container actions (start/stop/
# restart), and optional shell access for debugging.
#
# Option: services.adsb.dozzle
# See: https://github.com/amir20/dozzle
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.dozzle;
  uCfg = config.services.adsb.ultrafeeder;
  ntfyCfg = cfg.ntfy;
  adsbImages = lib.attrByPath ["services" "adsb" "images"] {} config;
  pullPolicy = adsbImages.pullPolicy or "always";
  dozzleImage = lib.attrByPath ["dozzle"] "amir20/dozzle:latest" adsbImages;
  dozzleBasePrefix =
    if cfg.base != "/"
    then lib.removeSuffix "/" cfg.base
    else "";
  dozzleApiBase = "http://127.0.0.1:${toString cfg.port}${dozzleBasePrefix}/api/notifications";
  dozzleServiceName = "${config.virtualisation.oci-containers.backend}-dozzle.service";
  ntfyTemplate = builtins.toJSON {
    inherit (ntfyCfg) topic;
    title = "{{ .Container.Name }}";
    message = "{{ .Detail }}";
    tags = [
      "warning"
      "dozzle"
    ];
  };

  boolEnv = value:
    if value
    then "true"
    else "false";

  environment = lib.filterAttrs (_: v: v != null) {
    TZ = config.time.timeZone;
    DOZZLE_ADDR = ":8080";
    DOZZLE_NO_ANALYTICS = boolEnv cfg.noAnalytics;
    DOZZLE_BASE =
      if cfg.base != "/"
      then cfg.base
      else null;
    # Identify this feeder in the UI (e.g. when using agent mode or multiple hosts).
    DOZZLE_HOSTNAME = cfg.hostname;
    # Restart stuck feeders from the UI without SSH.
    DOZZLE_ENABLE_ACTIONS = boolEnv cfg.enableActions;
    # Debug inside ultrafeeder/sidecar containers from the browser.
    DOZZLE_ENABLE_SHELL = boolEnv cfg.enableShell;
    # Docker filter syntax; empty = show all containers.
    DOZZLE_FILTER =
      if cfg.filter != ""
      then cfg.filter
      else null;
    # Log level: debug, info, warn, error.
    DOZZLE_LEVEL = cfg.level;
    # Avoid unnecessary release checks on locked-down feeder OS.
    DOZZLE_RELEASE_CHECK_MODE = cfg.releaseCheckMode;
  };

  # Docker healthcheck; same pattern as ultrafeeder sidecars (e.g. skystatsDbHealthCheck).
  # Official Dozzle image is scratch-based (no /bin/sh); docker run --health-cmd uses CMD-SHELL so it fails.
  # When enableHealthcheck is false we pass --no-healthcheck to disable the image's default too.
  dozzleHealthCheck =
    lib.optionals cfg.enableHealthcheck [
      "--health-cmd=/dozzle healthcheck"
      "--health-interval=10s"
      "--health-timeout=5s"
      "--health-retries=3"
      "--health-start-period=30s"
    ]
    ++ lib.optionals (!cfg.enableHealthcheck) ["--no-healthcheck"];
  # Previously labelled for container auto-updates; WUD is configured via its UI/triggers.
  # If you want host-side automation, add appropriate WUD triggers instead.
in {
  options.services.adsb.dozzle = {
    enable = lib.mkEnableOption "Dozzle real-time Docker log viewer";

    port = lib.mkOption {
      type = with lib.types; port;
      default = 8082;
      description = "Host port to bind Dozzle web UI (container listens on 8080).";
    };

    noAnalytics = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Disable anonymous usage analytics (DOZZLE_NO_ANALYTICS).";
    };

    base = lib.mkOption {
      type = with lib.types; str;
      default = "/";
      example = "/dozzle/";
      description = "Base path for the UI when served behind a path-based reverse proxy.";
    };

    hostname = lib.mkOption {
      type = with lib.types; str;
      default = config.networking.hostName;
      defaultText = "config.networking.hostName";
      description = "Hostname shown in Dozzle UI (DOZZLE_HOSTNAME). Helps identify the feeder when running multiple stations or agent mode.";
    };

    enableActions = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Allow start/stop/restart of containers from the UI (DOZZLE_ENABLE_ACTIONS). Useful to restart a stuck feed without SSH.";
    };

    enableShell = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Allow web-based shell access into containers (DOZZLE_ENABLE_SHELL). Useful to run commands inside ultrafeeder or sidecars for debugging.";
    };

    filter = lib.mkOption {
      type = with lib.types; str;
      default = "";
      example = "name=ultrafeeder";
      description = "Docker filter to limit visible containers (DOZZLE_FILTER). Empty = show all. Uses Docker filter syntax (e.g. name=..., label=...).";
    };

    level = lib.mkOption {
      type = with lib.types; enum ["debug" "info" "warn" "error"];
      default = "info";
      description = "Dozzle log level (DOZZLE_LEVEL).";
    };

    releaseCheckMode = lib.mkOption {
      type = with lib.types; enum ["automatic" "manual"];
      default = "manual";
      description = "When to check for new Dozzle releases (DOZZLE_RELEASE_CHECK_MODE). manual = only when user clicks the notifications icon; automatic = on startup.";
    };

    enableHealthcheck = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Enable Docker healthcheck using dozzle healthcheck. Default off: the official amir20/dozzle image is scratch-based (no /bin/sh), and docker run --health-cmd uses CMD-SHELL, so the check fails. Enable only if using an image that includes a shell.";
    };

    extraOptions = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Extra OCI runtime options for the Dozzle container.";
    };

    ntfy = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Automatically create/update a Dozzle ntfy webhook destination and alert rule.";
      };

      endpoint = lib.mkOption {
        type = with lib.types; str;
        default = "http://host.docker.internal:2586";
        description = "ntfy publish endpoint URL used by Dozzle webhook destination. For Docker backend this should target the host from inside the Dozzle container (for example host.docker.internal).";
      };

      topic = lib.mkOption {
        type = with lib.types; str;
        default = "dozzle-${config.networking.hostName}";
        defaultText = "dozzle-${config.networking.hostName}";
        description = "ntfy topic name used for Dozzle alerts.";
      };

      dispatcherName = lib.mkOption {
        type = with lib.types; str;
        default = "ntfy-local";
        description = "Name for the Dozzle webhook destination.";
      };

      headers = lib.mkOption {
        type = with lib.types; attrsOf str;
        default = {
          "Content-Type" = "application/json";
        };
        description = "HTTP headers for the Dozzle webhook destination.";
      };

      rule = {
        enable = lib.mkOption {
          type = with lib.types; bool;
          default = true;
          description = "Enable the generated Dozzle alert rule.";
        };

        name = lib.mkOption {
          type = with lib.types; str;
          default = "Dozzle container alerts";
          description = "Name of the generated Dozzle alert rule.";
        };

        containerExpression = lib.mkOption {
          type = with lib.types; str;
          default = "container.state == 'running'";
          description = "Dozzle container filter expression for the alert rule.";
        };

        logExpression = lib.mkOption {
          type = with lib.types; str;
          default = "log.level == \"error\" || log.level == \"fatal\"";
          description = "Dozzle log expression that triggers ntfy notifications.";
        };

        cooldownSeconds = lib.mkOption {
          type = with lib.types; int;
          default = 120;
          description = "Per-container cooldown for repeated alerts.";
        };

        sampleWindowSeconds = lib.mkOption {
          type = with lib.types; int;
          default = 15;
          description = "Sample window used by Dozzle for rule evaluation.";
        };
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = uCfg.backend == "docker";
            message = "services.adsb.dozzle requires Docker backend (services.adsb.ultrafeeder.backend = \"docker\").";
          }
        ];

        virtualisation.oci-containers.containers.dozzle = {
          image = dozzleImage;
          pull = pullPolicy;
          inherit environment;
          ports = ["${toString cfg.port}:8080"];
          volumes = [
            "/var/run/docker.sock:/var/run/docker.sock"
          ];
          labels = {"wud.watch.digest" = "true";};
          extraOptions = dozzleHealthCheck ++ lib.optionals ntfyCfg.enable ["--add-host=host.docker.internal:host-gateway"] ++ cfg.extraOptions;
        };
      }

      (lib.mkIf ntfyCfg.enable {
        systemd.services.dozzle-ntfy-bootstrap = {
          description = "Ensure Dozzle ntfy dispatcher and alert rule";
          wantedBy = ["multi-user.target"];
          after = [
            "network-online.target"
            dozzleServiceName
          ];
          wants = [
            "network-online.target"
            dozzleServiceName
          ];
          serviceConfig = {
            Type = "oneshot";
            Environment = "PATH=/run/current-system/sw/bin";
          };
          script = ''
            set -euo pipefail

            curl='${lib.getExe pkgs.curl}'
            jq='${lib.getExe pkgs.jq}'
            sleep_bin='${lib.getExe' pkgs.coreutils "sleep"}'
            mktemp_bin='${lib.getExe' pkgs.coreutils "mktemp"}'
            cat_bin='${lib.getExe' pkgs.coreutils "cat"}'
            rm_bin='${lib.getExe' pkgs.coreutils "rm"}'

            api='${dozzleApiBase}'
            dispatchers_url="$api/dispatchers"
            rules_url="$api/rules"

            request_json() {
              method="$1"
              url="$2"
              payload="$3"
              body_file="$($mktemp_bin)"
              code="$($curl --silent --show-error -o "$body_file" -w '%{http_code}' \
                -X "$method" \
                -H 'Content-Type: application/json' \
                -d "$payload" \
                "$url" || true)"
              body="$($cat_bin "$body_file")"
              "$rm_bin" -f "$body_file"

              if [ "$code" -lt 200 ] || [ "$code" -ge 300 ]; then
                echo "dozzle-ntfy-bootstrap: $method $url returned HTTP $code" >&2
                if [ -n "$body" ]; then
                  echo "dozzle-ntfy-bootstrap: response: $body" >&2
                fi
                return 1
              fi

              return 0
            }

            i=0
            while [ "$i" -lt 90 ]; do
              if "$curl" --silent --show-error --fail "$dispatchers_url" >/dev/null 2>&1; then
                break
              fi
              i=$((i + 1))
              "$sleep_bin" 1
            done

            if [ "$i" -ge 90 ]; then
              echo "dozzle-ntfy-bootstrap: Dozzle API not reachable at $dispatchers_url" >&2
              exit 1
            fi

            dispatcher_name=${lib.escapeShellArg ntfyCfg.dispatcherName}
            ntfy_endpoint=${lib.escapeShellArg ntfyCfg.endpoint}
            template=${lib.escapeShellArg ntfyTemplate}
            headers_json=${lib.escapeShellArg (builtins.toJSON ntfyCfg.headers)}

            dispatchers_json="$($curl --silent --show-error --fail "$dispatchers_url")"
            dispatcher_id="$($jq -r --arg name "$dispatcher_name" '[.[] | select(.name == $name)][0].id // empty' <<<"$dispatchers_json")"

            dispatcher_payload="$($jq -cn \
              --arg name "$dispatcher_name" \
              --arg url "$ntfy_endpoint" \
              --arg template "$template" \
              --argjson headers "$headers_json" \
              '{name: $name, type: "webhook", url: $url, template: $template, headers: $headers}')"

            if [ -n "$dispatcher_id" ]; then
              if ! request_json PUT "$dispatchers_url/$dispatcher_id" "$dispatcher_payload"; then
                # Do not fail activation if Dozzle rejects payload; keep host deployable.
                exit 0
              fi
            else
              if ! request_json POST "$dispatchers_url" "$dispatcher_payload"; then
                # Do not fail activation if Dozzle rejects payload; keep host deployable.
                exit 0
              fi
              dispatchers_json="$($curl --silent --show-error --fail "$dispatchers_url")"
              dispatcher_id="$($jq -r --arg name "$dispatcher_name" '[.[] | select(.name == $name)][0].id // empty' <<<"$dispatchers_json")"
            fi

            if [ -z "$dispatcher_id" ]; then
              echo "dozzle-ntfy-bootstrap: failed to resolve dispatcher id" >&2
              exit 1
            fi

            rule_name=${lib.escapeShellArg ntfyCfg.rule.name}
            container_expr=${lib.escapeShellArg ntfyCfg.rule.containerExpression}
            log_expr=${lib.escapeShellArg ntfyCfg.rule.logExpression}

            rules_json="$($curl --silent --show-error --fail "$rules_url")"
            rule_id="$($jq -r --arg name "$rule_name" '[.[] | select(.name == $name)][0].id // empty' <<<"$rules_json")"

            rule_payload="$($jq -cn \
              --arg name "$rule_name" \
              --arg containerExpression "$container_expr" \
              --arg logExpression "$log_expr" \
              --argjson enabled ${
              if ntfyCfg.rule.enable
              then "true"
              else "false"
            } \
              --argjson dispatcherId "$dispatcher_id" \
              '{
                name: $name,
                enabled: $enabled,
                dispatcherId: $dispatcherId,
                containerExpression: $containerExpression,
                logExpression: $logExpression
              }')"

            if [ -n "$rule_id" ]; then
              if ! request_json PUT "$rules_url/$rule_id" "$rule_payload"; then
                # Do not fail activation if Dozzle rejects payload; keep host deployable.
                exit 0
              fi
            else
              if ! request_json POST "$rules_url" "$rule_payload"; then
                # Do not fail activation if Dozzle rejects payload; keep host deployable.
                exit 0
              fi
            fi
          '';
        };
      })
    ]
  );
}
