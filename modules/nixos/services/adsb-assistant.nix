{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.assistant;
  source = pkgs.linkFarm "adsb-assistant-source" [
    {
      name = "ml";
      path = pkgs.lib.cleanSource ../../../ml;
    }
    {
      name = "training";
      path = lib.cleanSourceWith {
        src = ../../../training;
        filter = path: type: !(builtins.elem (baseNameOf path) ["work" ".venv" "__pycache__"]) && lib.cleanSourceFilter path type;
      };
    }
  ];
  python = "${pkgs.python3}/bin/python3";
  environment = {
    PYTHONPATH = "${source}/ml";
    PYTHONDONTWRITEBYTECODE = "1";
    ADSB_ASSISTANT_MODEL = cfg.model;
    ADSB_ASSISTANT_MODEL_DIGEST = cfg.modelDigest;
    ADSB_ASSISTANT_READSB_URL = cfg.readsbUrl;
    ADSB_ASSISTANT_ADSBDB_URL = cfg.adsbdbUrl;
    ADSB_ASSISTANT_UAT_URL = cfg.uatMetricsUrl;
    ADSB_ASSISTANT_AUTOGAIN_STATE = config.services.adsb.autogain.stateFile;
    ADSB_ASSISTANT_TOKEN_FILE = "%d/assistant-token";
  };
  sandbox = {
    User = "adsb-assistant";
    Group = "adsb-assistant";
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    PrivateDevices = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
    CapabilityBoundingSet = "";
    UMask = "0077";
  };
in {
  options.services.adsb.assistant = {
    enable = lib.mkEnableOption "grounded local ADS-B assistant";
    model = lib.mkOption {
      type = lib.types.str;
      default = "qwen3:0.6b";
      description = "Validated Ollama model name; set to the versioned adapter after promotion.";
    };
    modelDigest = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Expected Ollama digest after GGUF evaluation; mismatches use evidence fallback.";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 11435;
    };
    tokenFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/adsb-assistant/token";
      description = "Root-owned bearer credential; generated locally if absent.";
    };
    readsbUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:30152/?all_with_pos";
    };
    adsbdbUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:${toString config.services.adsb.adsbdb.port}";
    };
    uatMetricsUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:9979/metrics";
    };
    collect = lib.mkEnableOption "one-minute allowlisted training telemetry";
  };
  config = lib.mkIf cfg.enable {
    users.users.adsb-assistant = {
      isSystemUser = true;
      group = "adsb-assistant";
    };
    users.groups.adsb-assistant = {};
    systemd.tmpfiles.rules = [
      "d /var/lib/adsb-assistant 0700 root root -"
      "d /var/lib/adsb-training 0750 adsb-assistant adsb-assistant -"
    ];
    systemd.services.adsb-assistant-credential = {
      description = "Create the local ADS-B assistant credential";
      before = ["adsb-assistant.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
      };
      script = ''
        if ! test -s ${lib.escapeShellArg cfg.tokenFile}; then
          ${python} -c 'import secrets; print(secrets.token_urlsafe(48))' > ${lib.escapeShellArg cfg.tokenFile}
        fi
        chmod 0600 ${lib.escapeShellArg cfg.tokenFile}
      '';
    };
    systemd.services.adsb-assistant = {
      description = "Grounded ADS-B assistant API";
      wantedBy = ["multi-user.target"];
      after = ["network.target" "adsb-assistant-credential.service"];
      requires = ["adsb-assistant-credential.service"];
      inherit environment;
      path = [pkgs.systemd];
      serviceConfig =
        sandbox
        // {
          ExecStart = "${python} ${source}/ml/assistant_service.py --port ${toString cfg.port}";
          LoadCredential = ["assistant-token:${cfg.tokenFile}"];
          Restart = "on-failure";
          MemoryMax = "512M";
        };
    };
    systemd.services.adsb-training-collect = lib.mkIf cfg.collect {
      description = "Collect a bounded ADS-B training feature window";
      inherit environment;
      path = [pkgs.systemd];
      serviceConfig =
        sandbox
        // {
          Type = "oneshot";
          ExecStart = "${python} ${source}/training/dataset.py collect --directory /var/lib/adsb-training/windows";
          ReadWritePaths = ["/var/lib/adsb-training"];
          MemoryMax = "128M";
          TimeoutStartSec = 45;
        };
    };
    systemd.timers.adsb-training-collect = lib.mkIf cfg.collect {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "*-*-* *:*:00";
        AccuracySec = "1s";
      };
    };
    environment.systemPackages = [
      (pkgs.writeShellScriptBin "adsb-assistant-query" ''
        export PYTHONPATH=${source}/ml
        export ADSB_ASSISTANT_TOKEN_FILE=${lib.escapeShellArg cfg.tokenFile}
        exec ${python} ${source}/ml/assistant_cli.py --url http://127.0.0.1:${toString cfg.port} "$@"
      '')
    ];
    services.prometheus.scrapeConfigs = lib.mkIf config.services.prometheus.enable [
      {
        job_name = "adsb-assistant";
        static_configs = [{targets = ["127.0.0.1:${toString cfg.port}"];}];
      }
    ];
  };
}
