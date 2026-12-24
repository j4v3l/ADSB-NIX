# Native readsb ADS-B decoder daemon (non-containerised).
#
# Runs readsb directly on the host with optional GPSD integration
# and feed connectors for ADSB.lol / Airplanes.live.
#
# Option: services.adsb.readsb
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.readsb;

  adsbLolConnector =
    "feed.adsb.lol,30004,beast_reduce_plus_out,in.adsb.lol,1337"
    + lib.optionalString (cfg.feeds.adsbLol.uuid != null) ",uuid=${cfg.feeds.adsbLol.uuid}";

  airplanesLiveConnector =
    "feed.airplanes.live,30004,beast_reduce_plus_out,feed.airplanes.live,64004"
    + lib.optionalString (cfg.feeds.airplanesLive.uuid != null) ",uuid=${cfg.feeds.airplanesLive.uuid}";

  feedConnectors =
    lib.optional cfg.feeds.adsbLol.enable adsbLolConnector
    ++ lib.optional cfg.feeds.airplanesLive.enable airplanesLiveConnector;

  fallbackLat =
    if cfg.gpsd.fallbackLat != null
    then cfg.gpsd.fallbackLat
    else cfg.lat;

  fallbackLon =
    if cfg.gpsd.fallbackLon != null
    then cfg.gpsd.fallbackLon
    else cfg.lon;

  readsbArgs =
    [
      "--net"
      "--device-type=${cfg.deviceType}"
      "--device=${cfg.device}"
      "--gain=${cfg.gain}"
      "--freq=${toString cfg.frequencyHz}"
      "--ppm=${toString cfg.ppm}"
      "--max-range=${toString cfg.maxRangeNm}"
      "--write-json=${cfg.dataDir}"
      "--write-state=${cfg.stateDir}"
      "--write-json-every=${toString cfg.writeJsonEvery}"
      "--json-location-accuracy=${toString cfg.jsonLocationAccuracy}"
      "--net-bind-address=${cfg.netBindAddress}"
      "--net-bi-port=${cfg.netBiPort}"
      "--net-bo-port=${cfg.netBoPort}"
      "--net-ro-port=${cfg.netRoPort}"
      "--net-sbs-port=${cfg.netSbsPort}"
      "--net-beast-reduce-out-port=${cfg.netBeastReduceOutPort}"
      "--net-api-port=${toString cfg.netApiPort}"
      "--stats-every=${toString cfg.statsEverySeconds}"
      "--range-outline-hours=${toString cfg.rangeOutlineHours}"
      "--net-ro-size=${toString cfg.netRoSize}"
      "--net-ro-interval=${toString cfg.netRoInterval}"
    ]
    ++ lib.optional cfg.quiet "--quiet"
    ++ lib.optional cfg.writeJsonGlobeIndex "--write-json-globe-index"
    ++ lib.optional cfg.enableModeAC "--modeac"
    ++ lib.optional (cfg.decodeThreads != null) "--decode-threads=${toString cfg.decodeThreads}"
    ++ lib.optional (cfg.uuidFile != null) "--uuid-file=${cfg.uuidFile}"
    ++ map (connector: "--net-connector=${connector}") (cfg.netConnectors ++ feedConnectors)
    ++ cfg.extraArgs;

  readsbLauncher = pkgs.writeShellApplication {
    name = "readsb-launch";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gpsd
      pkgs.jq
    ];
    text = ''
      set -euo pipefail

      lat=""
      lon=""

      ${lib.optionalString cfg.gpsd.enable ''
        gps_endpoint=${lib.escapeShellArg "${cfg.gpsd.host}:${toString cfg.gpsd.port}"}
        gps_fix="$(
          timeout ${toString cfg.gpsd.timeoutSeconds}s \
            gpspipe -w -n ${toString cfg.gpsd.packetCount} "$gps_endpoint" 2>/dev/null \
          | jq -r 'select(.class == "TPV" and ((.mode // 0) >= ${toString cfg.gpsd.minFixMode}) and .lat != null and .lon != null) | "\(.lat) \(.lon)"' \
          | head -n1 || true
        )"

        if [ -n "$gps_fix" ]; then
          lat="''${gps_fix%% *}"
          lon="''${gps_fix##* }"
          echo "readsb: using gpsd fix"
        else
          echo "readsb: no gpsd fix available, using fallback coordinates if configured" >&2
          ${lib.optionalString (fallbackLat != null && fallbackLon != null) ''
          lat=${lib.escapeShellArg (toString fallbackLat)}
          lon=${lib.escapeShellArg (toString fallbackLon)}
        ''}
        fi
      ''}

      ${lib.optionalString (!cfg.gpsd.enable && cfg.lat != null && cfg.lon != null) ''
        lat=${lib.escapeShellArg (toString cfg.lat)}
        lon=${lib.escapeShellArg (toString cfg.lon)}
      ''}

      args=()
      ${lib.concatMapStringsSep "\n" (arg: "args+=(${lib.escapeShellArg arg})") readsbArgs}

      if [ -n "$lat" ] && [ -n "$lon" ]; then
        args+=( "--lat=$lat" "--lon=$lon" )
      else
        echo "readsb: starting without receiver coordinates" >&2
      fi

      exec ${cfg.package}/bin/readsb "''${args[@]}"
    '';
  };
in {
  options.services.adsb.readsb = {
    enable = lib.mkEnableOption "native readsb daemon";

    package = lib.mkPackageOption pkgs "readsb" {};

    deviceType = lib.mkOption {
      type = with lib.types; str;
      default = "rtlsdr";
      description = "Receiver type passed to --device-type.";
    };

    device = lib.mkOption {
      type = with lib.types; str;
      default = "0";
      description = "Device index or serial passed to --device.";
    };

    gain = lib.mkOption {
      type = with lib.types; str;
      default = "auto";
      description = "RTL gain setting. Use auto or a specific dB value like 36.4.";
    };

    frequencyHz = lib.mkOption {
      type = with lib.types; int;
      default = 1090000000;
      description = "Readsb frequency in Hz.";
    };

    ppm = lib.mkOption {
      type = with lib.types; int;
      default = 0;
      description = "SDR PPM correction.";
    };

    maxRangeNm = lib.mkOption {
      type = with lib.types; int;
      default = 450;
      description = "Absolute max decode range in nautical miles.";
    };

    lat = lib.mkOption {
      type = with lib.types; nullOr float;
      default = null;
      description = "Receiver latitude. Also used as fallback when gpsd mode is enabled.";
    };

    lon = lib.mkOption {
      type = with lib.types; nullOr float;
      default = null;
      description = "Receiver longitude. Also used as fallback when gpsd mode is enabled.";
    };

    gpsd = {
      enable = lib.mkEnableOption "obtain receiver coordinates from gpsd before starting readsb";

      autoEnableService = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Automatically enable/configure NixOS services.gpsd from this module.";
      };

      devices = lib.mkOption {
        type = with lib.types; listOf str;
        default = ["/dev/ttyUSB0"];
        example = ["/dev/serial/by-id/usb-u-blox_GNSS_receiver-if00"];
        description = "GPS device list passed to services.gpsd.devices when autoEnableService is true.";
      };

      readonly = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Whether gpsd should run in readonly mode when auto-enabled.";
      };

      nowait = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Whether gpsd should poll without waiting for clients when auto-enabled.";
      };

      host = lib.mkOption {
        type = with lib.types; str;
        default = "127.0.0.1";
        description = "Host used by readsb launcher when querying gpsd.";
      };

      port = lib.mkOption {
        type = with lib.types; port;
        default = 2947;
        description = "Port used by gpsd and by the readsb launcher.";
      };

      timeoutSeconds = lib.mkOption {
        type = with lib.types; ints.positive;
        default = 15;
        description = "Maximum seconds to wait for a gpsd fix before fallback.";
      };

      packetCount = lib.mkOption {
        type = with lib.types; ints.positive;
        default = 30;
        description = "Maximum gpsd packets to read while searching for a fix.";
      };

      minFixMode = lib.mkOption {
        type = with lib.types; ints.between 2 3;
        default = 2;
        description = "Minimum TPV mode accepted from gpsd (2=2D, 3=3D).";
      };

      fallbackLat = lib.mkOption {
        type = with lib.types; nullOr float;
        default = null;
        description = "Explicit fallback latitude if no gpsd fix is available.";
      };

      fallbackLon = lib.mkOption {
        type = with lib.types; nullOr float;
        default = null;
        description = "Explicit fallback longitude if no gpsd fix is available.";
      };
    };

    uuidFile = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "/var/lib/adsb/uuid";
      description = "Optional readsb UUID file, used by beast_reduce_plus_out connectors.";
    };

    writeJsonEvery = lib.mkOption {
      type = with lib.types; float;
      default = 1.0;
      description = "Seconds between json writes.";
    };

    writeJsonGlobeIndex = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Enable --write-json-globe-index for tar1090-style globe files.";
    };

    jsonLocationAccuracy = lib.mkOption {
      type = with lib.types; ints.between 0 4;
      default = 2;
      description = "readsb --json-location-accuracy value.";
    };

    dataDir = lib.mkOption {
      type = with lib.types; str;
      default = "/run/readsb";
      description = "Directory for readsb runtime json output.";
    };

    stateDir = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/readsb";
      description = "Directory for readsb persisted state/history.";
    };

    netBindAddress = lib.mkOption {
      type = with lib.types; str;
      default = "0.0.0.0";
      description = "Bind address for readsb network services.";
    };

    netBiPort = lib.mkOption {
      type = with lib.types; str;
      default = "30004,30104";
      description = "readsb --net-bi-port value (comma-separated list allowed).";
    };

    netBoPort = lib.mkOption {
      type = with lib.types; str;
      default = "30005";
      description = "readsb --net-bo-port value (comma-separated list allowed).";
    };

    netRoPort = lib.mkOption {
      type = with lib.types; str;
      default = "30002";
      description = "readsb --net-ro-port value (comma-separated list allowed).";
    };

    netSbsPort = lib.mkOption {
      type = with lib.types; str;
      default = "30003";
      description = "readsb --net-sbs-port value (comma-separated list allowed).";
    };

    netBeastReduceOutPort = lib.mkOption {
      type = with lib.types; str;
      default = "30006";
      description = "readsb --net-beast-reduce-out-port value.";
    };

    netApiPort = lib.mkOption {
      type = with lib.types; port;
      default = 30152;
      description = "readsb --net-api-port value.";
    };

    netRoSize = lib.mkOption {
      type = with lib.types; int;
      default = 1280;
      description = "readsb --net-ro-size value.";
    };

    netRoInterval = lib.mkOption {
      type = with lib.types; float;
      default = 0.05;
      description = "readsb --net-ro-interval value.";
    };

    statsEverySeconds = lib.mkOption {
      type = with lib.types; int;
      default = 60;
      description = "readsb --stats-every value.";
    };

    rangeOutlineHours = lib.mkOption {
      type = with lib.types; float;
      default = 24.0;
      description = "readsb --range-outline-hours value.";
    };

    quiet = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Run readsb with --quiet.";
    };

    enableModeAC = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Enable Mode A/C decoding.";
    };

    decodeThreads = lib.mkOption {
      type = with lib.types; nullOr (ints.between 1 2);
      default = null;
      description = "Optional decode threads (1 or 2).";
    };

    enableBiasTee = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Run rtl_biast before readsb starts.";
    };

    biasTeeArgs = lib.mkOption {
      type = with lib.types; listOf str;
      default = [
        "-b"
        "1"
      ];
      example = [
        "-d"
        "0"
        "-b"
        "1"
      ];
      description = "Arguments for rtl_biast when enableBiasTee is true.";
    };

    netConnectors = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      example = [
        "feed.example.com,30004,beast_reduce_plus_out,uuid=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
      ];
      description = "Additional readsb --net-connector entries.";
    };

    extraArgs = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Extra raw readsb CLI arguments.";
    };

    feeds = {
      adsbLol = {
        enable = lib.mkEnableOption "native ADS-B forwarding to ADSB.lol";
        uuid = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "Optional UUID for ADSB.lol beast_reduce_plus_out feed.";
        };
      };

      airplanesLive = {
        enable = lib.mkEnableOption "native ADS-B forwarding to Airplanes.live";
        uuid = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "Optional UUID for Airplanes.live beast_reduce_plus_out feed.";
        };
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = (cfg.lat == null) == (cfg.lon == null);
          message = "services.adsb.readsb.lat and services.adsb.readsb.lon must be set together.";
        }
        {
          assertion = (cfg.gpsd.fallbackLat == null) == (cfg.gpsd.fallbackLon == null);
          message = "services.adsb.readsb.gpsd.fallbackLat and fallbackLon must be set together.";
        }
      ];

      services.adsb.rtlSdr.enable = lib.mkDefault (cfg.deviceType == "rtlsdr");

      users.groups.readsb = {};
      users.users.readsb = {
        isSystemUser = true;
        description = "readsb service account";
        group = "readsb";
      };

      systemd.tmpfiles.rules = [
        "d ${cfg.stateDir} 0750 readsb readsb -"
      ];

      systemd.services.readsb = {
        description = "readsb ADS-B receiver";
        wantedBy = ["multi-user.target"];
        after = ["network-online.target"] ++ lib.optional cfg.gpsd.enable "gpsd.service";
        wants =
          [
            "network-online.target"
          ]
          ++ lib.optional (cfg.gpsd.enable && cfg.gpsd.autoEnableService) "gpsd.service";

        serviceConfig = {
          Type = "simple";
          User = "readsb";
          Group = "readsb";
          RuntimeDirectory = "readsb";
          WorkingDirectory = cfg.stateDir;
          ExecStartPre = lib.optional cfg.enableBiasTee "+${pkgs."rtl-sdr-blog"}/bin/rtl_biast ${lib.escapeShellArgs cfg.biasTeeArgs}";
          ExecStart = "${readsbLauncher}/bin/readsb-launch";
          Restart = "always";
          RestartSec = "3s";
          LimitNOFILE = 1048576;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelTunables = true;
          ProtectControlGroups = true;
          ProtectKernelModules = true;
          ReadWritePaths = [
            cfg.dataDir
            cfg.stateDir
          ];
        };
      };
    })

    (lib.mkIf (cfg.enable && cfg.gpsd.enable && cfg.gpsd.autoEnableService) {
      services.gpsd.enable = lib.mkDefault true;
      services.gpsd.devices = lib.mkDefault cfg.gpsd.devices;
      services.gpsd.readonly = lib.mkDefault cfg.gpsd.readonly;
      services.gpsd.nowait = lib.mkDefault cfg.gpsd.nowait;
      services.gpsd.port = lib.mkDefault cfg.gpsd.port;
    })
  ];
}
