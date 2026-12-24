# Stateful GPS-aware SDR gain calibration service.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.autogain;
  uCfg = config.services.adsb.ultrafeeder;

  gainSteps = [
    "0.0"
    "0.9"
    "1.4"
    "2.7"
    "3.7"
    "7.7"
    "8.7"
    "12.5"
    "14.4"
    "15.7"
    "16.6"
    "19.7"
    "20.7"
    "22.9"
    "25.4"
    "28.0"
    "29.7"
    "32.8"
    "33.8"
    "36.4"
    "37.2"
    "38.6"
    "40.2"
    "42.1"
    "43.4"
    "43.9"
    "44.5"
    "48.0"
    "49.6"
  ];
  defaultCandidates = [
    "15.7"
    "16.6"
    "19.7"
    "20.7"
    "22.9"
    "25.4"
    "28.0"
    "29.7"
    "32.8"
  ];
  sortGains = lib.sort (left: right: builtins.fromJSON left < builtins.fromJSON right);
  stateDir = builtins.dirOf cfg.stateFile;
  runtime =
    if uCfg.backend == "podman"
    then "${pkgs.podman}/bin/podman"
    else "${pkgs.docker}/bin/docker";
  controllerSource = pkgs.writeText "adsb-autogain-controller.py" (
    builtins.readFile ../../../autogain/controller.py
  );
  legacyHysteresis =
    if cfg.hysteresisPercent == null
    then 3.0
    else cfg.hysteresisPercent;
  effectiveStrongLow =
    if cfg.targetStrongSignalPercent == null
    then cfg.strongSignal.lowPercent
    else lib.max 0.0 (cfg.targetStrongSignalPercent - legacyHysteresis);
  effectiveStrongHigh =
    if cfg.targetStrongSignalPercent == null
    then cfg.strongSignal.highPercent
    else cfg.targetStrongSignalPercent + legacyHysteresis;
  autogainScript = pkgs.writeShellApplication {
    name = "adsb-autogain";
    runtimeInputs = [pkgs.python3];
    text = ''
      exec ${pkgs.python3}/bin/python3 ${controllerSource} \
        --runtime ${lib.escapeShellArg runtime} \
        --container ${lib.escapeShellArg uCfg.containerName} \
        --state-file ${lib.escapeShellArg cfg.stateFile} \
        --objective ${lib.escapeShellArg cfg.objective} \
        --initial-gain ${lib.escapeShellArg cfg.initialGain} \
        --candidate-gains ${lib.escapeShellArg (builtins.toJSON cfg.candidateGains)} \
        --settle-samples ${toString cfg.settleSamples} \
        --measure-samples ${toString cfg.measureSamples} \
        --calibration-passes ${toString cfg.calibrationPasses} \
        --maintenance-interval-hours ${toString cfg.maintenanceIntervalHours} \
        --switch-margin-percent ${toString cfg.switchMarginPercent} \
        --min-messages ${toString cfg.minMessages} \
        --strong-low-percent ${toString effectiveStrongLow} \
        --strong-high-percent ${toString effectiveStrongHigh} \
        --overload-strong-percent ${toString cfg.strongSignal.overloadPercent} \
        --max-noise-dbfs ${toString cfg.maxNoiseDbfs} \
        ${lib.optionalString cfg.gps.enable "--gps-enabled"} \
        ${lib.optionalString (!cfg.gps.enable) "--no-gps-enabled"} \
        --gps-max-horizontal-error-meters ${toString cfg.gps.maxHorizontalErrorMeters} \
        --gps-max-age-seconds ${toString cfg.gps.maxAgeSeconds} \
        --far-threshold-nm ${toString cfg.gps.farThresholdNm} \
        --apply-timeout-seconds ${toString cfg.applyTimeoutSeconds}
    '';
  };
in {
  options.services.adsb.autogain = {
    enable = lib.mkEnableOption "stateful GPS-aware SDR gain calibration";

    intervalSeconds = lib.mkOption {
      type = lib.types.ints.between 30 3600;
      default = 60;
      description = "Seconds between controller samples; readsb publishes rolling one-minute statistics.";
    };

    objective = lib.mkOption {
      type = lib.types.enum ["balanced" "messages" "range"];
      default = "balanced";
      description = "Calibration objective used to weight messages, positions, aircraft, and GPS-derived range.";
    };

    initialGain = lib.mkOption {
      type = lib.types.enum gainSteps;
      default = "22.9";
      description = "Numeric gain used to start readsb and disable ultrafeeder's competing built-in autogain.";
    };

    candidateGains = lib.mkOption {
      type = lib.types.listOf (lib.types.enum gainSteps);
      default = defaultCandidates;
      description = "Sorted unique numeric tuner gains included in calibration.";
    };

    settleSamples = lib.mkOption {
      type = lib.types.ints.between 1 30;
      default = 2;
      description = "One-minute samples discarded after changing gain.";
    };

    measureSamples = lib.mkOption {
      type = lib.types.ints.between 1 60;
      default = 5;
      description = "Valid one-minute samples measured for each gain occurrence.";
    };

    calibrationPasses = lib.mkOption {
      type = lib.types.ints.between 1 6;
      default = 2;
      description = "Alternating forward/reverse candidate passes used for initial calibration.";
    };

    maintenanceIntervalHours = lib.mkOption {
      type = lib.types.number;
      default = 24.0;
      description = "Hours between interleaved incumbent/neighbor maintenance comparisons.";
    };

    switchMarginPercent = lib.mkOption {
      type = lib.types.number;
      default = 5.0;
      description = "Required maintenance improvement and initial lower-gain tie margin.";
    };

    minMessages = lib.mkOption {
      type = lib.types.ints.positive;
      default = 500;
      description = "Minimum local valid messages in a one-minute window before it can be measured.";
    };

    strongSignal = {
      lowPercent = lib.mkOption {
        type = lib.types.number;
        default = 2.5;
        description = "Lower nominal percentage of local messages stronger than -3 dBFS.";
      };
      highPercent = lib.mkOption {
        type = lib.types.number;
        default = 6.0;
        description = "Upper nominal strong-message percentage before a soft score penalty.";
      };
      overloadPercent = lib.mkOption {
        type = lib.types.number;
        default = 10.0;
        description = "Strong-message percentage that rejects a candidate or triggers an overload guard.";
      };
    };

    maxNoiseDbfs = lib.mkOption {
      type = lib.types.number;
      default = -15.0;
      description = "Noise above this dBFS level rejects a candidate or triggers an overload guard.";
    };

    gps = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Use qualified GPS fixes for aircraft distance scoring.";
      };
      maxHorizontalErrorMeters = lib.mkOption {
        type = lib.types.number;
        default = 50.0;
        description = "Maximum GPS horizontal error accepted for distance scoring.";
      };
      maxAgeSeconds = lib.mkOption {
        type = lib.types.number;
        default = 10.0;
        description = "Maximum age of a GPS fix accepted for distance scoring.";
      };
      farThresholdNm = lib.mkOption {
        type = lib.types.number;
        default = 100.0;
        description = "Distance threshold used to count long-range aircraft.";
      };
    };

    applyTimeoutSeconds = lib.mkOption {
      type = lib.types.number;
      default = 15.0;
      description = "Seconds allowed for readsb to confirm a requested runtime gain.";
    };

    stateFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/adsb/autogain/gain_index";
      description = "Atomic JSON controller state; a legacy integer gain index is migrated automatically.";
    };

    targetStrongSignalPercent = lib.mkOption {
      type = lib.types.nullOr lib.types.number;
      default = null;
      description = "Deprecated target; when set, combines with hysteresisPercent to form the strong-signal band.";
    };

    hysteresisPercent = lib.mkOption {
      type = lib.types.nullOr lib.types.number;
      default = null;
      description = "Deprecated hysteresis around targetStrongSignalPercent.";
    };

    cooldownMinutes = lib.mkOption {
      type = lib.types.nullOr lib.types.number;
      default = null;
      description = "Deprecated; the calibration state machine now controls change timing.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.adsb.ultrafeeder.readsb.gain = lib.mkDefault cfg.initialGain;

    warnings =
      lib.optional (cfg.targetStrongSignalPercent != null) "services.adsb.autogain.targetStrongSignalPercent is deprecated; use strongSignal.lowPercent/highPercent"
      ++ lib.optional (cfg.hysteresisPercent != null) "services.adsb.autogain.hysteresisPercent is deprecated; use strongSignal.lowPercent/highPercent"
      ++ lib.optional (cfg.cooldownMinutes != null) "services.adsb.autogain.cooldownMinutes is deprecated and ignored by the calibration state machine";

    assertions = [
      {
        assertion = uCfg.enable;
        message = "services.adsb.autogain requires services.adsb.ultrafeeder.enable = true.";
      }
      {
        assertion = uCfg.readsb.useSdr;
        message = "services.adsb.autogain requires services.adsb.ultrafeeder.readsb.useSdr = true.";
      }
      {
        assertion = builtins.elem uCfg.readsb.gain gainSteps;
        message = "services.adsb.autogain requires a numeric ultrafeeder readsb gain so only one controller is active; use services.adsb.autogain.initialGain.";
      }
      {
        assertion = cfg.candidateGains != [] && cfg.candidateGains == sortGains (lib.unique cfg.candidateGains);
        message = "services.adsb.autogain.candidateGains must be sorted, unique, and non-empty.";
      }
      {
        assertion = builtins.elem cfg.initialGain cfg.candidateGains;
        message = "services.adsb.autogain.initialGain must be included in candidateGains.";
      }
      {
        assertion = effectiveStrongLow < effectiveStrongHigh && effectiveStrongHigh < cfg.strongSignal.overloadPercent;
        message = "services.adsb.autogain strong-signal thresholds must satisfy low < high < overload.";
      }
      {
        assertion = cfg.maintenanceIntervalHours > 0 && cfg.switchMarginPercent >= 0;
        message = "services.adsb.autogain maintenance interval must be positive and switch margin non-negative.";
      }
    ];

    systemd.tmpfiles.rules = ["d ${stateDir} 0755 root root -"];

    systemd.services.adsb-autogain = {
      description = "GPS-aware ADS-B SDR gain calibration";
      after = ["network-online.target" "docker.service" "docker-ultrafeeder.service" "podman-ultrafeeder.service"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        # readsb's JSON files live in the ultrafeeder container, not on the
        # host.  Skip early timer ticks until the container has initialized
        # both files so activation remains successful without masking runtime
        # decoder failures.
        ExecCondition = "${runtime} exec ${lib.escapeShellArg uCfg.containerName} test -s /run/readsb/stats.json -a -s /run/readsb/aircraft.json";
        ExecStart = "${autogainScript}/bin/adsb-autogain";
        TimeoutStartSec = "45s";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [stateDir];
      };
    };

    systemd.timers.adsb-autogain = {
      description = "Sample and maintain ADS-B SDR gain";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitActiveSec = "${toString cfg.intervalSeconds}s";
        AccuracySec = "1s";
      };
    };
  };
}
