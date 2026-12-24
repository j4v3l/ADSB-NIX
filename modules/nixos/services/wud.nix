{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.wud;
  uCfg = config.services.adsb.ultrafeeder;
  adsbImages = lib.attrByPath ["services" "adsb" "images"] {} config;
  pullPolicy = adsbImages.pullPolicy or "always";
  wudImage = lib.attrByPath ["wud"] "getwud/wud:latest" adsbImages;

  # embedded reconciler script (stored in the Nix store via writeShellScriptBin)
  reconcileScript = ''
    #!/bin/sh
    set -eu
    LOGTAG="wud-declarative-reconcile"
    CONFIG_PATH="/etc/var/lib/wud/declared-config.json"
    if [ -n "$1" ]; then
      CONFIG_PATH="$1"
    fi

    log() {
      if command -v logger >/dev/null 2>&1; then
        logger -t "$LOGTAG" "$@"
      else
        printf '%s: %s\n' "$LOGTAG" "$*" >&2
      fi
    }

    log "Starting reconcile (config=$CONFIG_PATH)"
    if [ ! -r "$CONFIG_PATH" ]; then
      log "Config file $CONFIG_PATH not readable"
      exit 1
    fi
    HOST="$(jq -r '.api.host // empty' "$CONFIG_PATH")"
    PORT="$(jq -r '.api.port // empty' "$CONFIG_PATH")"
    TOKEN="$(jq -r '.auth.token // empty' "$CONFIG_PATH" 2>/dev/null || true)"
    [ -n "$HOST" ] || HOST=127.0.0.1
    [ -n "$PORT" ] || PORT=8000
    BASE="http://$HOST:$PORT"
    CURL="curl --silent --show-error --fail --retry 2"
    if [ -n "$TOKEN" ] && [ "$TOKEN" != "null" ]; then
      AUTH_HEADER="Authorization: Bearer $TOKEN"
    else
      AUTH_HEADER=
    fi
    probe_endpoint() {
      for ep in /api/health /api/status /api/containers /api/version; do
        if [ -n "$AUTH_HEADER" ]; then
          if $CURL -H "$AUTH_HEADER" "$BASE$ep" >/dev/null 2>&1; then
            echo "$ep"
            return 0
          fi
        else
          if $CURL "$BASE$ep" >/dev/null 2>&1; then
            echo "$ep"
            return 0
          fi
        fi
      done
      return 1
    }
    READY=0
    for i in $(seq 1 60); do
      if probe_endpoint >/dev/null 2>&1; then
        READY=1
        break
      fi
      sleep 1
    done
    if [ "$READY" -ne 1 ]; then
      log "WUD API did not respond at $BASE"
      exit 2
    fi
    http_get() {
      if [ -n "$AUTH_HEADER" ]; then
        $CURL -H "$AUTH_HEADER" "$@"
      else
        $CURL "$@"
      fi
    }
    reconcile_collection() {
      collPath="$1"
      itemJq="$2"
      idField="$3"
      nameField="$4"
      existingJSON="$(http_get "$BASE$collPath" 2>/dev/null || echo '[]')"
      jq -c "$itemJq" "$CONFIG_PATH" 2>/dev/null | while IFS= read -r desired; do
        name="$(echo "$desired" | jq -r --arg nf "$nameField" '.[$nf]')"
        if [ -z "$name" ] || [ "$name" = "null" ]; then
          log "Skipping item with missing $nameField in $collPath"
          continue
        fi
        existingItem="$(echo "$existingJSON" | jq -c --arg name "$name" --arg nf "$nameField" '.[] | select(.[$nf] == $name) | .' || true)"
        if [ -z "$existingItem" ]; then
          log "Creating $collPath item: $name"
          if [ -n "$AUTH_HEADER" ]; then
            http_get -X POST -H "$AUTH_HEADER" -H "Content-Type: application/json" -d "$desired" "$BASE$collPath" >/dev/null 2>&1 && \
              log "Created $name" || log "Failed creating $name"
          else
            http_get -X POST -H "Content-Type: application/json" -d "$desired" "$BASE$collPath" >/dev/null 2>&1 && \
              log "Created $name" || log "Failed creating $name"
          fi
        else
          desiredNorm="$(echo "$desired" | jq 'del(.id, .created_at, .updated_at)' 2>/dev/null || echo "$desired")"
          existingNorm="$(echo "$existingItem" | jq 'del(.id, .created_at, .updated_at)' 2>/dev/null || echo "$existingItem")"
          if [ "$(echo "$desiredNorm" | jq -S .)" = "$(echo "$existingNorm" | jq -S .)" ]; then
            log "No change for $collPath item: $name"
          else
            id="$(echo "$existingItem" | jq -r --arg idf "$idField" '.[$idf]')"
            if [ -z "$id" ] || [ "$id" = "null" ]; then
              log "Existing $name missing id, skipping update"
              continue
            fi
            log "Updating $collPath item: $name (id=$id)"
            if [ -n "$AUTH_HEADER" ]; then
              http_get -X PUT -H "$AUTH_HEADER" -H "Content-Type: application/json" -d "$desired" "$BASE$collPath/$id" >/dev/null 2>&1 && \
                log "Updated $name" || log "Failed updating $name"
            else
              http_get -X PUT -H "Content-Type: application/json" -d "$desired" "$BASE$collPath/$id" >/dev/null 2>&1 && \
                log "Updated $name" || log "Failed updating $name"
            fi
          fi
        fi
      done
    }
    reconcile_templates() {
      if jq -e '.templates // empty' "$CONFIG_PATH" >/dev/null 2>&1; then
        reconcile_collection "/api/templates" '.templates[]' "id" "name"
        else
        log "No templates defined in declared-config.json"
      fi
    }
    reconcile_triggers() {
      if jq -e '.triggers // empty' "$CONFIG_PATH" >/dev/null 2>&1; then
        reconcile_collection "/api/triggers" '.triggers[]' "id" "name"
        else
        log "No triggers defined in declared-config.json"
      fi
    }
    reconcile_templates
    reconcile_triggers
    log "Reconciliation finished"
    exit 0
  '';
in {
  options.services.adsb.wud = {
    enable = lib.mkEnableOption "WUD container service (web UI for container updates)";

    port = lib.mkOption {
      type = with lib.types; port;
      default = 3000;
      description = "Host port to bind the WUD web UI (container listens on 3000).";
    };

    domain = lib.mkOption {
      type = with lib.types; str;
      default = "localhost";
      description = "Domain name for the WUD web UI (used by reverse proxies / DNS).";
    };

    extraOptions = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Extra OCI runtime options for the WUD container.";
    };

    declarative = lib.mkOption {
      type = lib.types.attrs;
      default = {
        enable = false;
        api = {
          host = null;
          port = null;
        };
        templates = [];
        triggers = [];
        auth = {token = null;};
      };
      description = "Declarative synchronization of templates and triggers to the WUD API. When enabled, renders /var/lib/wud/declared-config.json and runs an idempotent reconciler.";
    };
  };

  config = lib.mkIf cfg.enable (
    let
      decl = cfg.declarative or {};
      scriptDrv = pkgs.writeShellScriptBin "wud-declarative-reconcile" reconcileScript;
    in
      lib.mkMerge [
        {
          assertions = [
            {
              assertion = uCfg.backend == "docker";
              message = "services.adsb.wud requires Docker backend (services.adsb.ultrafeeder.backend = \"docker\").";
            }
          ];

          virtualisation.oci-containers.containers.wud = {
            image = wudImage;
            pull = pullPolicy;
            ports = ["${toString cfg.port}:3000"];
            volumes = [
              "/var/run/docker.sock:/var/run/docker.sock"
            ];
            inherit (cfg) extraOptions;
          };
        }
        # declarative section
        (lib.mkIf (decl.enable or false) {
          environment.etc."var/lib/wud/declared-config.json".text = builtins.toJSON {
            api = {
              host =
                if decl ? api && decl.api.host != null
                then decl.api.host
                else "127.0.0.1";
              port =
                if decl ? api && decl.api.port != null
                then decl.api.port
                else cfg.port;
            };
            templates = decl.templates or [];
            triggers = decl.triggers or [];
            auth =
              if decl ? auth && decl.auth.token != null
              then (let _auth = decl.auth; in {inherit (_auth) token;})
              else null;
          };

          environment.systemPackages = [pkgs.curl pkgs.jq pkgs.util-linux scriptDrv];

          systemd.services.wud-declarative-apply = {
            description = "Apply declarative WUD configuration";
            wantedBy = ["multi-user.target"];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${scriptDrv}/bin/wud-declarative-reconcile /etc/var/lib/wud/declared-config.json";
              Environment = "PATH=/run/current-system/sw/bin:/bin:/usr/bin";
              RemainAfterExit = "yes";
            };
            wants = ["network-online.target" "wud.service"];
            after = ["network-online.target" "wud.service"];
          };

          systemd.paths.wud-declarative-apply = {
            description = "Watch declared WUD config and trigger apply service";
            pathConfig = {
              PathChanged = "/etc/var/lib/wud/declared-config.json";
              Unit = "wud-declarative-apply.service";
            };
            wantedBy = ["multi-user.target"];
          };
        })
      ]
  );
}
