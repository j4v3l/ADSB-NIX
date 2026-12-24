# ADS-B AI exporter and MCP helper service wiring.
#
# Option: services.adsb.ai
{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.ai;
  mcpCfg = cfg.mcp;
  adsbdbCfg = lib.attrByPath ["services" "adsb" "adsbdb"] {} config;
  pythonEnv = pkgs.python3.withPackages (p: [p."prometheus-client"]);
  systemctl = lib.getExe' pkgs.systemd "systemctl";
  journalctl = lib.getExe' pkgs.systemd "journalctl";
  mlSource = pkgs.lib.cleanSource ../../../ml;
  defaultStatusUnits = [
    "docker-ultrafeeder.service"
    "podman-ultrafeeder.service"
    "adsbdb-routeapi.service"
    "adsb-ml-exporter.service"
    "adsb-ai-exporter.service"
    "adsb-watchdog.service"
    "adsb-backup.service"
    "adsb-autogain.service"
    "prometheus.service"
    "grafana.service"
    "caddy.service"
    "crowdsec.service"
    "gpsd.service"
    "docker-skystats.service"
    "podman-skystats.service"
    "docker-skystats-db.service"
    "podman-skystats-db.service"
    "docker-ntfy.service"
    "docker-dozzle.service"
  ];
  defaultActionUnits = [
    "adsb-watchdog.service"
    "adsb-backup.service"
    "adsbdb-routeapi.service"
    "adsb-ml-exporter.service"
    "adsb-ai-exporter.service"
    "docker-ultrafeeder.service"
    "podman-ultrafeeder.service"
    "docker-skystats.service"
    "podman-skystats.service"
  ];
  mkSystemctlCommand = action: unit: {
    command = "${systemctl} ${action} ${unit}";
    options = ["NOPASSWD"];
  };
  systemctlActionCommands =
    lib.concatMap (
      unit: map (action: mkSystemctlCommand action unit) mcpCfg.actions.allowedActions
    )
    mcpCfg.actions.allowedUnits;
  userSpec = user: lib.attrByPath [user] null config.users.users;
  validActionUser = user: let
    spec = userSpec user;
  in
    spec
    != null
    && ((spec.isNormalUser or false) || (spec.isSystemUser or false));
  invalidActionUsers = lib.filter (user: !validActionUser user) mcpCfg.actions.sudoUsers;
  mcpRunner = pkgs.writeShellScriptBin "adsb-ai-mcp" ''
    exec ${pkgs.python3}/bin/python3 /etc/ml/adsb_mcp_server.py
  '';
in {
  imports = [
    (lib.mkAliasOptionModule ["services" "adsb-ai"] ["services" "adsb" "ai" "enable"])
    (lib.mkAliasOptionModule ["services" "adsb-ai-mcp"] ["services" "adsb" "ai" "mcp"])
  ];

  options.services.adsb.ai = {
    enable = lib.mkEnableOption "AI sidecar exporter powered by local Ollama";

    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 9102;
      description = "TCP port for the ADS-B AI Prometheus exporter.";
    };

    readsbApiUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:30152/?all_with_pos";
      description = "readsb aircraft JSON API URL consumed by the AI exporter.";
    };

    prometheusMetricsUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:9274/metrics";
      description = "readsb Prometheus metrics URL consumed by the AI exporter.";
    };

    ollamaUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:11434/api/generate";
      description = "Ollama generate endpoint used by the AI exporter.";
    };

    model = lib.mkOption {
      type = lib.types.str;
      default = "qwen2.5:0.5b";
      description = "Ollama model used by the AI exporter.";
    };

    pollIntervalSeconds = lib.mkOption {
      type = lib.types.number;
      default = 60;
      description = "Seconds between AI exporter polling loops.";
    };

    requestTimeoutSeconds = lib.mkOption {
      type = lib.types.number;
      default = 180;
      description = "Timeout in seconds for AI exporter readsb, Prometheus, and Ollama requests.";
    };

    mcp = {
      enable = lib.mkEnableOption "dedicated MCP server for ADS-B station copilot tools";

      readsbUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:30152/?all_with_pos";
        description = "readsb/ultrafeeder API URL used by MCP tools.";
      };

      runtime = lib.mkOption {
        type = lib.types.nullOr (lib.types.enum ["docker" "podman"]);
        default = null;
        description = "Optional forced container runtime for skystats queries.";
      };

      httpTimeoutSeconds = lib.mkOption {
        type = lib.types.ints.between 1 120;
        default = 8;
        description = "HTTP timeout for MCP readsb, ADSBDB, Prometheus, Grafana, and exporter probes.";
      };

      commandTimeoutSeconds = lib.mkOption {
        type = lib.types.ints.between 1 120;
        default = 10;
        description = "Timeout for read-only MCP systemctl and journalctl commands.";
      };

      prometheusUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:9090";
        description = "Prometheus base URL used by MCP prometheus_query and health tools.";
      };

      grafanaUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:3000";
        description = "Grafana base URL used by MCP health tools.";
      };

      mlMetricsUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:9101/metrics";
        description = "ML exporter metrics URL used by MCP station_health.";
      };

      aiMetricsUrl = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:9102/metrics";
        description = "AI exporter metrics URL used by MCP station_health.";
      };

      maxAdsbdbLookups = lib.mkOption {
        type = lib.types.ints.between 1 100;
        default = 10;
        description = "Maximum ADSBDB lookups per adsbdb_enrich_snapshot MCP call.";
      };

      adsbdb = {
        url = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:${toString (adsbdbCfg.port or 30888)}";
          description = "Local ADSBDB bridge base URL used by MCP lookup and enrichment tools.";
        };
      };

      statusAllowedUnits = lib.mkOption {
        type = with lib.types; listOf str;
        default = defaultStatusUnits;
        description = "Systemd units that MCP status and station_health tools may inspect.";
      };

      logAllowedUnits = lib.mkOption {
        type = with lib.types; listOf str;
        default = defaultStatusUnits;
        description = "Systemd units that MCP journal tail tools may inspect.";
      };

      actions = {
        enable = lib.mkEnableOption "safe allowlisted MCP systemd start/restart actions";

        sudoUsers = lib.mkOption {
          type = with lib.types; listOf str;
          default = [];
          description = "Users granted passwordless sudo for exact MCP systemctl action commands.";
        };

        allowedUnits = lib.mkOption {
          type = with lib.types; listOf str;
          default = defaultActionUnits;
          description = "Systemd units that MCP action tools may start or restart.";
        };

        allowedActions = lib.mkOption {
          type = with lib.types; listOf (enum ["start" "restart"]);
          default = [
            "start"
            "restart"
          ];
          description = "Systemctl actions exposed through the MCP systemd_unit_action tool.";
        };

        timeoutSeconds = lib.mkOption {
          type = lib.types.ints.between 1 300;
          default = 30;
          description = "Timeout for MCP systemd action commands.";
        };
      };

      ollama = {
        url = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:11434/api/generate";
          description = "Ollama generate endpoint used by the MCP ollama_summarize tool.";
        };

        model = lib.mkOption {
          type = lib.types.str;
          default = "qwen2.5:0.5b";
          description = "Default Ollama model for the MCP ollama_summarize tool.";
        };

        timeoutSeconds = lib.mkOption {
          type = lib.types.int;
          default = 120;
          description = "Timeout for MCP ollama_summarize requests.";
        };
      };

      skystats = {
        container = lib.mkOption {
          type = lib.types.str;
          default = "skystats-db";
          description = "Container name for the SkyStats PostgreSQL instance.";
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "skystats";
          description = "SkyStats database user for MCP read-only queries.";
        };

        dbName = lib.mkOption {
          type = lib.types.str;
          default = "skystats";
          description = "SkyStats database name for MCP read-only queries.";
        };

        sqlTimeoutSeconds = lib.mkOption {
          type = lib.types.int;
          default = 20;
          description = "Timeout for skystats SQL calls from MCP tools.";
        };
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.enable || mcpCfg.enable) {
      environment.etc."ml".source = lib.mkDefault mlSource;
    })

    (lib.mkIf cfg.enable {
      systemd.services.adsb-ai-exporter = {
        description = "ADSB AI Prometheus exporter";
        wantedBy = ["multi-user.target"];
        after = ["network-online.target"];
        wants = ["network-online.target"];
        restartTriggers = [mlSource];
        environment = {
          ADSB_AI_LISTEN_PORT = toString cfg.listenPort;
          ADSB_AI_READSB_API_URL = cfg.readsbApiUrl;
          ADSB_AI_PROM_METRICS_URL = cfg.prometheusMetricsUrl;
          ADSB_AI_OLLAMA_URL = cfg.ollamaUrl;
          ADSB_AI_MODEL = cfg.model;
          ADSB_AI_POLL_INTERVAL_SECONDS = toString cfg.pollIntervalSeconds;
          ADSB_AI_REQUEST_TIMEOUT_SECONDS = toString cfg.requestTimeoutSeconds;
          ADSB_AI_RECEIVER = config.networking.hostName;
        };
        serviceConfig = {
          ExecStart = "${pythonEnv}/bin/python3 /etc/ml/ai_exporter.py";
          Restart = "on-failure";
          RestartSec = 5;
          DynamicUser = true;
          StateDirectory = "adsb-ai";
          WorkingDirectory = "/var/lib/adsb-ai";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
          MemoryDenyWriteExecute = true;
        };
      };
    })

    (lib.mkIf mcpCfg.enable {
      environment.systemPackages = [mcpRunner];

      environment.variables = lib.filterAttrs (_: value: value != null) {
        ADSB_MCP_READSB_URL = mcpCfg.readsbUrl;
        ADSB_MCP_RUNTIME = mcpCfg.runtime;
        ADSB_MCP_HTTP_TIMEOUT_SECONDS = toString mcpCfg.httpTimeoutSeconds;
        ADSB_MCP_COMMAND_TIMEOUT_SECONDS = toString mcpCfg.commandTimeoutSeconds;
        ADSB_MCP_ADSBDB_URL = mcpCfg.adsbdb.url;
        ADSB_MCP_PROMETHEUS_URL = mcpCfg.prometheusUrl;
        ADSB_MCP_GRAFANA_URL = mcpCfg.grafanaUrl;
        ADSB_MCP_ML_METRICS_URL = mcpCfg.mlMetricsUrl;
        ADSB_MCP_AI_METRICS_URL = mcpCfg.aiMetricsUrl;
        ADSB_MCP_MAX_ADSBDB_LOOKUPS = toString mcpCfg.maxAdsbdbLookups;
        ADSB_MCP_STATUS_ALLOWED_UNITS = builtins.toJSON mcpCfg.statusAllowedUnits;
        ADSB_MCP_LOG_ALLOWED_UNITS = builtins.toJSON mcpCfg.logAllowedUnits;
        ADSB_MCP_ACTIONS_ENABLE = lib.boolToString mcpCfg.actions.enable;
        ADSB_MCP_ACTION_ALLOWED_UNITS = builtins.toJSON mcpCfg.actions.allowedUnits;
        ADSB_MCP_ACTION_ALLOWED_ACTIONS = builtins.toJSON mcpCfg.actions.allowedActions;
        ADSB_MCP_ACTION_TIMEOUT_SECONDS = toString mcpCfg.actions.timeoutSeconds;
        ADSB_MCP_SYSTEMCTL = systemctl;
        ADSB_MCP_JOURNALCTL = journalctl;
        ADSB_MCP_SUDO = "/run/wrappers/bin/sudo";
        ADSB_MCP_OLLAMA_URL = mcpCfg.ollama.url;
        ADSB_MCP_OLLAMA_MODEL = mcpCfg.ollama.model;
        ADSB_MCP_OLLAMA_TIMEOUT_SECONDS = toString mcpCfg.ollama.timeoutSeconds;
        ADSB_MCP_SKYSTATS_CONTAINER = mcpCfg.skystats.container;
        ADSB_MCP_SKYSTATS_USER = mcpCfg.skystats.user;
        ADSB_MCP_SKYSTATS_DB = mcpCfg.skystats.dbName;
        ADSB_MCP_SQL_TIMEOUT_SECONDS = toString mcpCfg.skystats.sqlTimeoutSeconds;
      };
    })

    (lib.mkIf (mcpCfg.enable && mcpCfg.actions.enable) {
      assertions =
        map (user: {
          assertion = validActionUser user;
          message = "services.adsb.ai.mcp.actions.sudoUsers includes '${user}', but users.users.${user} must be defined as a normal or system user.";
        })
        invalidActionUsers;
    })

    (lib.mkIf (mcpCfg.enable && mcpCfg.actions.enable && mcpCfg.actions.sudoUsers != []) {
      security.sudo.extraRules = [
        {
          users = mcpCfg.actions.sudoUsers;
          commands = systemctlActionCommands;
        }
      ];
    })
  ];
}
