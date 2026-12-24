# ADS-B ML exporter service.
#
# Option: services.adsb.ml
{
  lib,
  config,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.ml;
  aiEnabled = lib.attrByPath ["services" "adsb" "ai" "enable"] false config;
  aiMcpEnabled = lib.attrByPath ["services" "adsb" "ai" "mcp" "enable"] false config;
  pythonEnv = pkgs.python3.withPackages (p: [p."prometheus-client"]);
  mlSource = pkgs.lib.cleanSource ../../../ml;
  inherit (lib.types) number;
  stateDirectory = lib.removePrefix "/var/lib/" cfg.dataDir;
in {
  imports = [
    (lib.mkAliasOptionModule ["services" "adsb-ml"] ["services" "adsb" "ml" "enable"])
  ];

  options.services.adsb.ml = {
    enable = lib.mkEnableOption "ML sidecar exporter for ADS-B metrics";

    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 9101;
      description = "TCP port for the ADS-B ML Prometheus exporter.";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/adsb-ml";
      description = "State directory for ML exporter CSV event logs.";
    };

    metricsUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:9274/metrics";
      description = "readsb Prometheus metrics URL consumed by the ML exporter.";
    };

    readsbApiUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:30152/?all_with_pos";
      description = "readsb aircraft JSON API URL consumed by the ML exporter.";
    };

    pollIntervalSeconds = lib.mkOption {
      type = number;
      default = 5;
      description = "Seconds between ML exporter polling loops.";
    };

    highThreshold = lib.mkOption {
      type = number;
      default = 0.7;
      description = "Anomaly score threshold that marks the high-anomaly gauge active.";
    };

    eventThreshold = lib.mkOption {
      type = number;
      default = 0.8;
      description = "Anomaly score threshold that records an anomaly event.";
    };

    eventCooldownSeconds = lib.mkOption {
      type = number;
      default = 300;
      description = "Minimum seconds between repeated event counts for a still-active anomaly.";
    };

    ghostMaxSpeedKmh = lib.mkOption {
      type = number;
      default = 1500;
      description = "Maximum plausible aircraft movement speed before ghost detection triggers.";
    };

    ghostActiveTtlSeconds = lib.mkOption {
      type = number;
      default = 300;
      description = "Seconds to keep an active ghost detection series visible after last detection.";
    };

    ghostMaxActiveSeries = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 50;
      description = "Maximum active ghost detection label series to expose.";
    };

    targetStrongRatio = lib.mkOption {
      type = number;
      default = 0.12;
      description = "Target strong-signal ratio used by the ML autogain suggestion.";
    };

    gainStep = lib.mkOption {
      type = number;
      default = 2;
      description = "Maximum dB step the ML autogain suggestion can move per poll.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/var/lib/" cfg.dataDir;
        message = "services.adsb.ml.dataDir must be under /var/lib so systemd StateDirectory can manage it.";
      }
    ];

    environment.etc = lib.mkIf (!(aiEnabled || aiMcpEnabled)) {
      "ml".source = mlSource;
    };

    systemd.services.adsb-ml-exporter = {
      description = "ADSB ML Prometheus exporter";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target"];
      wants = ["network-online.target"];
      restartTriggers = [mlSource];
      environment = {
        ADSB_ML_DATA_DIR = cfg.dataDir;
        ADSB_ML_LISTEN_PORT = toString cfg.listenPort;
        ADSB_ML_METRICS_URL = cfg.metricsUrl;
        ADSB_ML_READSB_API_URL = cfg.readsbApiUrl;
        ADSB_ML_POLL_INTERVAL_SECONDS = toString cfg.pollIntervalSeconds;
        ADSB_ML_HIGH_THRESHOLD = toString cfg.highThreshold;
        ADSB_ML_EVENT_THRESHOLD = toString cfg.eventThreshold;
        ADSB_ML_EVENT_COOLDOWN_SECONDS = toString cfg.eventCooldownSeconds;
        ADSB_ML_GHOST_MAX_SPEED_KMH = toString cfg.ghostMaxSpeedKmh;
        ADSB_ML_GHOST_ACTIVE_TTL_SECONDS = toString cfg.ghostActiveTtlSeconds;
        ADSB_ML_GHOST_MAX_ACTIVE_SERIES = toString cfg.ghostMaxActiveSeries;
        ADSB_ML_TARGET_STRONG_RATIO = toString cfg.targetStrongRatio;
        ADSB_ML_GAIN_STEP = toString cfg.gainStep;
        ADSB_ML_RECEIVER = config.networking.hostName;
      };
      serviceConfig = {
        ExecStart = "${pythonEnv}/bin/python3 /etc/ml/exporter.py";
        Restart = "on-failure";
        RestartSec = 5;
        DynamicUser = true;
        StateDirectory = stateDirectory;
        WorkingDirectory = cfg.dataDir;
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
  };
}
