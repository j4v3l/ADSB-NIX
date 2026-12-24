# Ultrafeeder all-in-one ADS-B container module.
#
# Manages the docker-adsb-ultrafeeder container with readsb, tar1090,
# graphs1090, GPSD integration, feed connectors and Prometheus/InfluxDB
# metrics export. Supports both Docker and Podman backends.
#
# Option: services.adsb.ultrafeeder
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.ultrafeeder;
  adsbImages = lib.attrByPath ["services" "adsb" "images"] {} config;
  pullPolicy = adsbImages.pullPolicy or "always";

  cleanEnv = env: lib.filterAttrs (_: v: v != null) env;
  boolEnv = value:
    if value
    then "true"
    else "false";

  # The catalog pins each destination and a unique, local MLAT return port.
  catalog = builtins.fromJSON (builtins.readFile ../../../web/station-dashboard/src/lib/catalog.json);
  inherit (catalog) direct;
  selected = cfg.feeds.networks // {adsbx = cfg.feeds.adsbExchange;};
  enabled = lib.filterAttrs (name: _: selected.${name}.enable) direct;
  adsbExchangeUuid =
    if cfg.feeds.adsbExchange.uuid != null
    then cfg.feeds.adsbExchange.uuid
    else cfg.uuid;
  uuidFiles =
    lib.optionalAttrs (enabled ? adsbx && cfg.feeds.adsbExchange.uuidFile != null) {
      adsbx = cfg.feeds.adsbExchange.uuidFile;
    }
    // lib.optionalAttrs (enabled ? skydex && cfg.feeds.skydexUuidFile != null) {
      skydex = cfg.feeds.skydexUuidFile;
    };
  fromFiles = uuidFiles != {};
  identity = name:
    if uuidFiles ? ${name}
    then ",uuid=__UUID_${name}__"
    else lib.optionalString (name == "adsbx" && adsbExchangeUuid != null) ",uuid=${adsbExchangeUuid}";
  feedEntries = lib.mapAttrsToList (name: spec: let
    port =
      if name == "aussieadsb"
      then cfg.feeds.aussiePort
      else spec.port;
  in "adsb,${spec.host},${toString port},beast_reduce_plus_out${identity name}")
  enabled;
  mlat = lib.filterAttrs (name: spec: spec ? mlatPort && selected.${name}.includeMlat) enabled;
  mlatEntries = lib.mapAttrsToList (name: spec: "mlat,${spec.mlatHost},${toString spec.mlatPort},${toString spec.resultPort}${identity name}") mlat;
  # Keep existing published return ports. New networks stay inside the station network.
  mlatResultsPorts = [39000 39001 39002 39003 39004 39008];
  ultrafeederConfigEntries =
    feedEntries
    ++ mlatEntries
    ++ lib.optional cfg.gpsd.enable "gpsd,${cfg.gpsd.host},${toString cfg.gpsd.port}"
    ++ cfg.extraConfigEntries;

  ultrafeederConfig =
    if ultrafeederConfigEntries == []
    then null
    else lib.concatStringsSep ";" ultrafeederConfigEntries;

  readsbExtraArgs =
    if cfg.readsb.extraArgs == []
    then null
    else lib.concatStringsSep " " cfg.readsb.extraArgs;

  tar1090RingDistances =
    if cfg.tar1090.rangeRingDistances == []
    then null
    else lib.concatStringsSep "," (map toString cfg.tar1090.rangeRingDistances);

  tar1090RingColors =
    if cfg.tar1090.rangeRingColors == []
    then null
    else lib.concatStringsSep "," (map (color: "'${color}'") cfg.tar1090.rangeRingColors);

  environment = cleanEnv (
    {
      TZ = cfg.timezone;
      LOGLEVEL = cfg.logLevel;

      READSB_LAT =
        if cfg.locationFromEnvironmentFiles || cfg.location.latitude == null
        then null
        else toString cfg.location.latitude;
      READSB_LON =
        if cfg.locationFromEnvironmentFiles || cfg.location.longitude == null
        then null
        else toString cfg.location.longitude;
      READSB_ALT =
        if cfg.locationFromEnvironmentFiles || cfg.location.altitudeMeters == null
        then null
        else "${toString cfg.location.altitudeMeters}m";
      READSB_RX_LOCATION_ACCURACY = toString cfg.readsb.locationAccuracy;
      READSB_MAX_RANGE = toString cfg.readsb.maxRangeNm;
      READSB_STATS_RANGE = boolEnv cfg.readsb.statsRange;
      READSB_STATS_EVERY =
        if cfg.readsb.statsEverySeconds == null
        then null
        else toString cfg.readsb.statsEverySeconds;
      READSB_RANGE_OUTLINE_HOURS = toString cfg.readsb.rangeOutlineHours;
      READSB_EXTRA_ARGS = readsbExtraArgs;
      # With multiple radios the upstream serial-match branch can run
      # rtl_biast -b 1 even for "false". Leave the switch unset unless opted in.
      READSB_ENABLE_BIASTEE =
        if cfg.readsb.enableBiasTee
        then "true"
        else null;

      READSB_NET_ONLY =
        if cfg.readsb.useSdr
        then null
        else "true";
      READSB_DEVICE_TYPE =
        if cfg.readsb.useSdr
        then cfg.readsb.deviceType
        else null;
      READSB_RTLSDR_DEVICE =
        if cfg.readsb.useSdr
        then cfg.readsb.rtlsdrDevice
        else null;
      READSB_RTLSDR_PPM =
        if cfg.readsb.useSdr
        then toString cfg.readsb.ppm
        else null;
      READSB_GAIN =
        if cfg.readsb.useSdr
        then cfg.readsb.gain
        else null;

      ULTRAFEEDER_CONFIG =
        if fromFiles
        then null
        else ultrafeederConfig;
      UUID = cfg.uuid;
      MLAT_USER = cfg.mlatUser;
      ADSBX_STATS =
        if cfg.feeds.adsbExchange.enable && !cfg.feeds.adsbExchange.sendStats
        then "off"
        else null;

      UPDATE_TAR1090 = boolEnv cfg.tar1090.autoUpdate;
      TAR1090_DISABLE = boolEnv (!cfg.tar1090.enable);
      TAR1090_PAGETITLE = cfg.tar1090.pageTitle;
      TAR1090_PLANECOUNTINTITLE = boolEnv cfg.tar1090.planeCountInTitle;
      TAR1090_MESSAGERATEINTITLE = boolEnv cfg.tar1090.messageRateInTitle;
      TAR1090_ENABLE_AC_DB = boolEnv cfg.tar1090.enableAircraftDb;
      TAR1090_FLIGHTAWARELINKS = boolEnv cfg.tar1090.flightAwareLinks;
      TAR1090_USEROUTEAPI = boolEnv cfg.tar1090.routeApi.enable;
      # docker-adsb-ultrafeeder writes routeApiUrl without quoting; JavaScript requires
      # a string literal. Pass URL wrapped in quotes so output is valid:
      # routeApiUrl = "http://..."; instead of routeApiUrl = http://...; (syntax error)
      TAR1090_ROUTEAPIURL =
        if cfg.tar1090.routeApi.enable
        then "\"${cfg.tar1090.routeApi.url}\""
        else null;
      TAR1090_SITESHOW = boolEnv cfg.tar1090.showSiteMarker;
      TAR1090_RANGE_OUTLINE_COLORED_BY_ALTITUDE = boolEnv cfg.tar1090.rangeOutlineByAltitude;
      TAR1090_RANGE_OUTLINE_WIDTH = toString cfg.tar1090.rangeOutlineWidth;
      TAR1090_RANGERINGSDISTANCES = tar1090RingDistances;
      TAR1090_RANGERINGSCOLORS = tar1090RingColors;
      TAR1090_DISPLAYUNITS = cfg.tar1090.displayUnits;
      TAR1090_MAPTYPE_TAR1090 = cfg.tar1090.mapType;
      TAR1090_BINGMAPSAPIKEY = cfg.tar1090.bingMapsApiKey;
      TAR1090_SITENAME = cfg.tar1090.siteName;
      TAR1090_MAPDIM = boolEnv cfg.tar1090.mapDim;
      TAR1090_MAPDIMPERCENTAGE = toString cfg.tar1090.mapDimPercentage;
      TAR1090_ENABLE_ACTUALRANGE = boolEnv cfg.tar1090.enableActualRange;
      TAR1090_CONFIGJS_APPEND = cfg.tar1090.configJsAppend;

      READSB_ENABLE_HEATMAP = boolEnv cfg.tar1090.enableHeatmap;
      READSB_ENABLE_TRACES = boolEnv cfg.tar1090.enableTraces;
      MAX_GLOBE_HISTORY =
        if cfg.tar1090.enableTraces
        then toString cfg.tar1090.globeHistoryDays
        else null;

      GRAPHS1090_DARKMODE = boolEnv cfg.graphs.darkMode;
      ENABLE_978 =
        if cfg.graphs.enable978
        then "yes"
        else null;
      URL_978 =
        if cfg.graphs.enable978
        then cfg.graphs.url978
        else null;

      PROMETHEUS_ENABLE = boolEnv cfg.metrics.prometheus.enable;
      INFLUXDBV2_URL = cfg.metrics.influx.url;
      INFLUXDBV2_TOKEN = cfg.metrics.influx.token;
      INFLUXDBV2_BUCKET = cfg.metrics.influx.bucket;
      INFLUXDBV2_ORG = cfg.metrics.influx.org;

      GPSD_MIN_DISTANCE =
        if cfg.gpsd.enable
        then toString cfg.gpsd.minDistanceMeters
        else null;
      GPSD_MLAT_WAIT =
        if cfg.gpsd.enable
        then toString cfg.gpsd.mlatWaitSeconds
        else null;
      GPSD_CHECK_INTERVAL =
        if cfg.gpsd.enable
        then toString cfg.gpsd.checkIntervalSeconds
        else null;
      GPSD_DEBUG =
        if cfg.gpsd.enable
        then boolEnv cfg.gpsd.debug
        else null;
    }
    // cfg.extraEnvironment
  );

  dockerHostAliasOpts =
    lib.optionals
    (cfg.backend == "docker" && cfg.gpsd.enable && cfg.gpsd.host == "host.docker.internal")
    [
      "--add-host=host.docker.internal:host-gateway"
    ];

  dockerNetworkOpts = lib.optionals (cfg.backend == "docker" && cfg.networkName != null) [
    "--network=${cfg.networkName}"
  ];

  dockerNetworkServiceName = "docker-network-${lib.replaceStrings ["/" " " ":" "."] ["-" "-" "-" "-"] cfg.networkName}";
  runtimeBin =
    if cfg.backend == "docker"
    then "${pkgs.docker}/bin/docker"
    else "${pkgs.podman}/bin/podman";
  tar1090FixupScript = pkgs.writeShellScript "ultrafeeder-tar1090-chunks" ''
    set -euo pipefail

    runtime="${runtimeBin}"
    container="${cfg.containerName}"

    for _ in $(seq 1 20); do
      if "$runtime" exec "$container" sh -c 'mkdir -p /run/tar1090; [ -f /run/tar1090/chunks.json ] || echo "[]" > /run/tar1090/chunks.json' >/dev/null 2>&1; then
        exit 0
      fi
      sleep 1
    done

    exit 0
  '';

  extraOptions =
    [
      "--tmpfs=/run:exec,size=256M"
      "--tmpfs=/tmp:size=128M"
      "--tmpfs=/var/log:size=32M"
    ]
    ++ dockerNetworkOpts
    ++ lib.optionals (cfg.backend == "docker" && cfg.readsb.useSdr) [
      "--device-cgroup-rule=c 189:* rwm"
    ]
    ++ dockerHostAliasOpts
    ++ lib.unique cfg.extraOptions;

  ports =
    lib.optional (cfg.ports.web != null) "${toString cfg.ports.web}:80"
    ++ lib.optional (cfg.ports.readsbApi != null) "${toString cfg.ports.readsbApi}:30152"
    ++ lib.optional (cfg.ports.beastOut != null) "${toString cfg.ports.beastOut}:30005"
    ++ lib.optional (cfg.ports.beastIn != null) "${toString cfg.ports.beastIn}:30004"
    ++ lib.optional (cfg.ports.beastMlatIn != null) "${toString cfg.ports.beastMlatIn}:30104"
    ++ lib.optional (cfg.ports.mlatHubBeastIn != null) "${toString cfg.ports.mlatHubBeastIn}:31004"
    ++ lib.optional (cfg.ports.mlatHubBeastOut != null) "${toString cfg.ports.mlatHubBeastOut}:31005"
    ++ lib.optional (
      cfg.ports.prometheusTelegraf != null
    ) "${toString cfg.ports.prometheusTelegraf}:9273"
    ++ lib.optional (cfg.ports.prometheusReadsb != null) "${toString cfg.ports.prometheusReadsb}:9274"
    # Expose MLAT results ports so remote MLAT servers can connect back (required for MLAT to work).
    ++ map (p: "${toString p}:${toString p}") mlatResultsPorts
    ++ cfg.ports.extra;

  volumes =
    [
      "${cfg.stateDir}/globe_history:/var/globe_history"
      "${cfg.stateDir}/graphs1090:/var/lib/collectd"
      "/proc/diskstats:/proc/diskstats:ro"
    ]
    ++ lib.optionals cfg.fakeThermalZone [
      "${cfg.stateDir}/thermal:/sys/class/thermal:ro"
    ]
    ++ lib.optionals cfg.readsb.useSdr [
      "/dev/bus/usb:/dev/bus/usb:rw"
    ]
    ++ cfg.extraVolumes;
in {
  options.services.adsb.ultrafeeder = {
    enable = lib.mkEnableOption "sdr-enthusiasts ultrafeeder all-in-one ADS-B service";

    backend = lib.mkOption {
      type = with lib.types;
        enum [
          "docker"
          "podman"
        ];
      default = "docker";
      description = "OCI backend for running ultrafeeder.";
    };

    containerName = lib.mkOption {
      type = with lib.types; str;
      default = "ultrafeeder";
      description = "Container name used by virtualisation.oci-containers.";
    };

    networkName = lib.mkOption {
      type = with lib.types; nullOr str;
      default = "adsb";
      description = "Docker bridge network name shared by ultrafeeder and sidecars. Set null to skip explicit network attachment.";
    };

    image = lib.mkOption {
      type = with lib.types; str;
      default = "ghcr.io/sdr-enthusiasts/docker-adsb-ultrafeeder:latest";
      description = "Ultrafeeder container image reference.";
    };

    timezone = lib.mkOption {
      type = with lib.types; str;
      default =
        if config.time.timeZone == null
        then "UTC"
        else config.time.timeZone;
      description = "Timezone passed to the container via TZ.";
    };

    logLevel = lib.mkOption {
      type = with lib.types;
        enum [
          "verbose"
          "error"
          "none"
        ];
      default = "verbose";
      description = "Ultrafeeder LOGLEVEL.";
    };

    stateDir = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/adsb/ultrafeeder";
      description = "Persistent data root for globe_history and graphs1090.";
    };

    fakeThermalZone = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = ''
        Mount a fake /sys/class/thermal (with thermal_zone0/temp) into the container so collectd
        (graphs1090) table plugin does not error when the host has no thermal zone (e.g. some VMs).
        Disable if your host already exposes real thermal zones and you prefer to use them.
      '';
    };

    uuid = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Global UUID sent to aggregators that expect beast_reduce_plus or MLAT IDs.";
    };

    mlatUser = lib.mkOption {
      type = with lib.types; nullOr str;
      default = config.networking.hostName;
      description = "Friendly MLAT station name (MLAT_USER).";
    };

    location = {
      latitude = lib.mkOption {
        type = with lib.types; nullOr float;
        default = null;
        description = "Hardcoded receiver latitude used as baseline and fallback when GPS is absent.";
      };

      longitude = lib.mkOption {
        type = with lib.types; nullOr float;
        default = null;
        description = "Hardcoded receiver longitude used as baseline and fallback when GPS is absent.";
      };

      altitudeMeters = lib.mkOption {
        type = with lib.types; nullOr int;
        default = null;
        description = "Hardcoded antenna altitude above sea level in meters.";
      };
    };

    locationFromEnvironmentFiles = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Expect READSB location variables to be supplied via environmentFiles instead of Nix options.";
    };

    readsb = {
      useSdr = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Attach local SDR hardware to ultrafeeder (device mode).";
      };

      deviceType = lib.mkOption {
        type = with lib.types; str;
        default = "rtlsdr";
        description = "READSB_DEVICE_TYPE value for ultrafeeder.";
      };

      rtlsdrDevice = lib.mkOption {
        type = with lib.types; str;
        default = "0";
        description = "READSB_RTLSDR_DEVICE value (numeric index or EEPROM serial string) for any compatible RTL-SDR.";
      };

      gain = lib.mkOption {
        type = with lib.types; str;
        default = "auto";
        description = "READSB_GAIN value. Use `auto` for adaptive gain or a manual dB value such as `36.4` when tuning a specific receiver/LNA chain.";
      };

      ppm = lib.mkOption {
        type = with lib.types; int;
        default = 0;
        description = "READSB_RTLSDR_PPM correction.";
      };

      maxRangeNm = lib.mkOption {
        type = with lib.types; int;
        default = 450;
        description = "READSB_MAX_RANGE in nautical miles.";
      };

      locationAccuracy = lib.mkOption {
        type = with lib.types; ints.between 0 4;
        default = 2;
        description = "READSB_RX_LOCATION_ACCURACY value.";
      };

      statsRange = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable READSB_STATS_RANGE for range plotting.";
      };

      statsEverySeconds = lib.mkOption {
        type = with lib.types; nullOr int;
        default = null;
        description = "Optional READSB_STATS_EVERY override.";
      };

      rangeOutlineHours = lib.mkOption {
        type = with lib.types; float;
        default = 24.0;
        description = "READSB_RANGE_OUTLINE_HOURS value.";
      };

      enableBiasTee = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable READSB_ENABLE_BIASTEE inside ultrafeeder.";
      };

      extraArgs = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Additional arguments passed through READSB_EXTRA_ARGS.";
      };
    };

    feeds = {
      enableDefaults = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable default ultrafeeder direct-feed set (adsb.fi, adsb.lol, airplanes.live, planespotters, theairtraffic + matching MLAT).";
      };

      networks = lib.mapAttrs (key: spec:
        {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = (spec.legacy or false) && cfg.feeds.enableDefaults;
            description = "Send local ADS-B data to ${builtins.head catalog.feeds.${key}}.";
          };
        }
        // lib.optionalAttrs (spec ? mlatPort) {
          includeMlat = lib.mkOption {
            type = lib.types.bool;
            default = spec.legacy or false;
            description = "Send multilateration data when this network is enabled.";
          };
        }) (removeAttrs direct ["adsbx"]);
      aussiePort = lib.mkOption {
        type = lib.types.ints.between 0 65535;
        default = 0;
        description = "AussieADSB port allocated during registration.";
      };
      skydexUuidFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Runtime path to the station UUID issued by Skydex.";
      };

      adsbExchange = {
        enable = lib.mkEnableOption "ADSBExchange direct feed via ultrafeeder";

        uuid = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "ADSBExchange UUID override; defaults to services.adsb.ultrafeeder.uuid when unset.";
        };

        uuidFile = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          example = "config.sops.secrets.adsb_ultrafeeder_uuid.path";
          description = ''
            Path to a file containing the ADSBExchange UUID (e.g. sops secret path).
            When set, UUID is read at runtime so the secret is never stored in the Nix config.
            Use with feeds.adsbExchange.enable and config.sops.secrets.adsb_ultrafeeder_uuid.path.
          '';
        };

        includeMlat = lib.mkOption {
          type = with lib.types; bool;
          default = true;
          description = "Enable ADSBExchange MLAT uplink in addition to ADS-B uplink.";
        };

        sendStats = lib.mkOption {
          type = with lib.types; bool;
          default = true;
          description = "Whether ADSBExchange stats sharing remains enabled (ADSBX_STATS).";
        };
      };
    };

    gpsd = {
      enable = lib.mkEnableOption "GPSD-based dynamic location updates for ultrafeeder";

      preferWhenAvailable = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = ''
          When true and a fallback location exists (from location or environmentFiles),
          default gpsd.enable to true so a USB GPS dongle (e.g. VK-172) is used when
          present. Falls back to hardcoded location when GPS is absent or has no fix.
        '';
      };

      autoEnableService = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Automatically configure NixOS services.gpsd when GPSD integration is enabled.";
      };

      devices = lib.mkOption {
        type = with lib.types; listOf str;
        default = [
          "/dev/gps0"
          "/dev/ttyUSB0"
        ];
        example = ["/dev/serial/by-id/usb-u-blox_GNSS_receiver-if00"];
        description = ''
          Device list for services.gpsd.devices. Defaults cover VK-172/u-blox USB GPS
          via /dev/gps0 (udev symlink) and generic USB GPS dongles via /dev/ttyUSB0.
          gpsd skips paths that are absent at runtime.
        '';
      };

      readonly = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set services.gpsd.readonly when auto-enabled.";
      };

      nowait = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set services.gpsd.nowait when auto-enabled.";
      };

      listenAny = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set services.gpsd.listenany when auto-enabled so the container can reach gpsd.";
      };

      host = lib.mkOption {
        type = with lib.types; str;
        default = "host.docker.internal";
        description = "GPSD host consumed by ultrafeeder gpsd connector.";
      };

      port = lib.mkOption {
        type = with lib.types; port;
        default = 2947;
        description = "GPSD TCP port consumed by ultrafeeder.";
      };

      minDistanceMeters = lib.mkOption {
        type = with lib.types; ints.between 1 1000;
        default = 20;
        description = "GPSD_MIN_DISTANCE value used before mlat restarts.";
      };

      mlatWaitSeconds = lib.mkOption {
        type = with lib.types; ints.between 90 86400;
        default = 90;
        description = "GPSD_MLAT_WAIT value.";
      };

      checkIntervalSeconds = lib.mkOption {
        type = with lib.types; ints.between 5 3600;
        default = 30;
        description = "GPSD_CHECK_INTERVAL value.";
      };

      debug = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable GPSD debug logging in ultrafeeder/readsb.";
      };
    };

    tar1090 = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable tar1090 web/map stack inside ultrafeeder.";
      };

      autoUpdate = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set UPDATE_TAR1090.";
      };

      pageTitle = lib.mkOption {
        type = with lib.types; str;
        default = config.networking.hostName;
        description = "TAR1090_PAGETITLE value.";
      };

      planeCountInTitle = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set TAR1090_PLANECOUNTINTITLE.";
      };

      messageRateInTitle = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set TAR1090_MESSAGERATEINTITLE.";
      };

      enableAircraftDb = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set TAR1090_ENABLE_AC_DB.";
      };

      flightAwareLinks = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set TAR1090_FLIGHTAWARELINKS.";
      };

      showSiteMarker = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set TAR1090_SITESHOW.";
      };

      displayUnits = lib.mkOption {
        type = with lib.types;
          enum [
            "nautical"
            "metric"
            "imperial"
          ];
        default = "nautical";
        description = "TAR1090_DISPLAYUNITS value.";
      };

      mapType = lib.mkOption {
        type = with lib.types; str;
        default = "carto_light_all";
        description = "TAR1090_MAPTYPE_TAR1090 value.";
      };

      rangeOutlineByAltitude = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Set TAR1090_RANGE_OUTLINE_COLORED_BY_ALTITUDE.";
      };

      rangeOutlineWidth = lib.mkOption {
        type = with lib.types; float;
        default = 2.0;
        description = "Set TAR1090_RANGE_OUTLINE_WIDTH.";
      };

      rangeRingDistances = lib.mkOption {
        type = with lib.types; listOf int;
        default = [
          50
          100
          150
          200
        ];
        description = "Range ring distances for TAR1090_RANGERINGSDISTANCES.";
      };

      rangeRingColors = lib.mkOption {
        type = with lib.types; listOf str;
        default = [
          "#1A237E"
          "#0D47A1"
          "#42A5F5"
          "#64B5F6"
        ];
        description = "Range ring colors for TAR1090_RANGERINGSCOLORS.";
      };

      routeApi = {
        enable = lib.mkOption {
          type = with lib.types; bool;
          default = true;
          description = "Enable TAR1090_USEROUTEAPI.";
        };

        url = lib.mkOption {
          type = with lib.types; str;
          default = "https://api.adsb.lol/api/0/routeset";
          description = "TAR1090_ROUTEAPIURL value.";
        };
      };

      bingMapsApiKey = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Bing Maps API key for aerial imagery layer. Get a free key at https://www.bingmapsportal.com/.";
      };

      siteName = lib.mkOption {
        type = with lib.types; str;
        default = "My Radar Site";
        description = "TAR1090_SITENAME: tooltip for the center marker.";
      };

      mapDim = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "TAR1090_MAPDIM: default map dim state (dimmed map improves aircraft visibility).";
      };

      mapDimPercentage = lib.mkOption {
        type = with lib.types; float;
        default = 0.45;
        description = "TAR1090_MAPDIMPERCENTAGE: dimming amount when map is dimmed (0–1).";
      };

      enableActualRange = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "TAR1090_ENABLE_ACTUALRANGE: show actual range outline based on received aircraft.";
      };

      enableHeatmap = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "READSB_ENABLE_HEATMAP: enable Heatmap at ?Heatmap URL.";
      };

      enableTraces = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "READSB_ENABLE_TRACES: save detailed globe history traces (1 gzip json per day per aircraft). Uses disk; globeHistoryDays limits retention.";
      };

      globeHistoryDays = lib.mkOption {
        type = with lib.types; ints.positive;
        default = 7;
        description = "MAX_GLOBE_HISTORY: days of globe history to retain when enableTraces is true.";
      };

      configJsAppend = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        example = "nexradOpacity=0.2; MapDim=false;";
        description = "TAR1090_CONFIGJS_APPEND: append arbitrary JavaScript to config.js for expert settings (DWD layers, NEXRAD opacity, etc).";
      };
    };

    graphs = {
      darkMode = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Set GRAPHS1090_DARKMODE.";
      };

      enable978 = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable UAT overlay support via ENABLE_978.";
      };

      url978 = lib.mkOption {
        type = with lib.types; nullOr str;
        default = "http://dump978/skyaware978";
        description = "URL_978 value when enable978 is true.";
      };
    };

    metrics = {
      prometheus.enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable internal Prometheus endpoint export.";
      };

      influx = {
        url = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "INFLUXDBV2_URL.";
        };

        token = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "INFLUXDBV2_TOKEN.";
        };

        bucket = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "INFLUXDBV2_BUCKET.";
        };

        org = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "INFLUXDBV2_ORG.";
        };
      };
    };

    ports = {
      web = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 8080;
        description = "Host port for tar1090 (container port 80).";
      };

      readsbApi = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 30152;
        description = "Host port mapped to readsb API output (container 30152).";
      };

      beastOut = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 30005;
        description = "Host port mapped to Beast output (container 30005).";
      };

      beastIn = lib.mkOption {
        type = with lib.types; nullOr port;
        default = null;
        description = "Optional host port mapped to Beast input (container 30004).";
      };

      beastMlatIn = lib.mkOption {
        type = with lib.types; nullOr port;
        default = null;
        description = "Optional host port mapped to MLAT Beast input (container 30104).";
      };

      mlatHubBeastIn = lib.mkOption {
        type = with lib.types; nullOr port;
        default = null;
        description = "Optional host port mapped to mlathub Beast input (container 31004).";
      };

      mlatHubBeastOut = lib.mkOption {
        type = with lib.types; nullOr port;
        default = null;
        description = "Optional host port mapped to mlathub Beast output (container 31005).";
      };

      prometheusTelegraf = lib.mkOption {
        type = with lib.types; nullOr port;
        default = null;
        description = "Optional host port mapped to telegraf Prometheus endpoint (container 9273).";
      };

      prometheusReadsb = lib.mkOption {
        type = with lib.types; nullOr port;
        default = null;
        description = "Optional host port mapped to readsb Prometheus endpoint (container 9274).";
      };

      extra = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Additional raw OCI port mapping strings.";
      };
    };

    extraConfigEntries = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      example = [
        "adsb,data.avdelphi.com,24999,beast_reduce_plus_out"
        "mlathub,piaware,30105,beast_in"
      ];
      description = "Extra ULTRAFEEDER_CONFIG entries appended after defaults.";
    };

    environmentFiles = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Environment files passed to the ultrafeeder container, useful for secrets managed outside the Nix store.";
    };

    extraEnvironment = lib.mkOption {
      type = with lib.types; attrsOf str;
      default = {};
      description = "Additional environment variables merged into the container environment.";
    };

    extraVolumes = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Additional OCI volume mounts for ultrafeeder.";
    };

    extraOptions = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Additional raw OCI runtime options for ultrafeeder.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion =
              cfg.locationFromEnvironmentFiles
              || ((cfg.location.latitude != null) && (cfg.location.longitude != null));
            message = "Set services.adsb.ultrafeeder.location.latitude and longitude or provide READSB_LAT and READSB_LON through environmentFiles when locationFromEnvironmentFiles is enabled.";
          }
          {
            assertion = cfg.locationFromEnvironmentFiles || cfg.location.altitudeMeters != null;
            message = "Set services.adsb.ultrafeeder.location.altitudeMeters or provide READSB_ALT through environmentFiles when locationFromEnvironmentFiles is enabled.";
          }
          {
            assertion = !cfg.locationFromEnvironmentFiles || cfg.environmentFiles != [];
            message = "services.adsb.ultrafeeder.locationFromEnvironmentFiles requires at least one environment file.";
          }
          {
            assertion =
              !cfg.feeds.adsbExchange.enable
              || adsbExchangeUuid != null
              || cfg.feeds.adsbExchange.uuidFile != null;
            message = "Set services.adsb.ultrafeeder.uuid, feeds.adsbExchange.uuid, or feeds.adsbExchange.uuidFile when ADSBExchange feed is enabled.";
          }
          {
            assertion = !(enabled ? skydex) || cfg.feeds.skydexUuidFile != null;
            message = "Set feeds.skydexUuidFile to the station UUID file for Skydex.";
          }
          {
            assertion = !(enabled ? aussieadsb) || cfg.feeds.aussiePort > 0;
            message = "Set feeds.aussiePort to the assigned port for AussieADSB.";
          }
          {
            assertion = !cfg.graphs.enable978 || cfg.graphs.url978 != null;
            message = "services.adsb.ultrafeeder.graphs.url978 must be set when graphs.enable978=true.";
          }
        ];

        services.adsb.rtlSdr.enable = lib.mkIf cfg.readsb.useSdr (lib.mkDefault true);

        virtualisation.oci-containers.backend = cfg.backend;
        virtualisation.oci-containers.containers.${cfg.containerName} = {
          inherit (cfg) image;
          pull = pullPolicy;
          inherit environment;
          inherit (cfg) environmentFiles;
          inherit volumes;
          inherit ports;
          inherit extraOptions;
          labels = {"wud.watch.digest" = "true";};
        };

        systemd.tmpfiles.rules =
          [
            "d ${cfg.stateDir} 0755 root root -"
            "d ${cfg.stateDir}/globe_history 0755 root root -"
            "d ${cfg.stateDir}/graphs1090 0755 root root -"
          ]
          ++ lib.optionals cfg.fakeThermalZone [
            "d ${cfg.stateDir}/thermal 0755 root root -"
            "d ${cfg.stateDir}/thermal/thermal_zone0 0755 root root -"
            "f ${cfg.stateDir}/thermal/thermal_zone0/temp 0644 root root - 24000"
          ];
      }

      (lib.mkIf (cfg.backend == "docker") {
        virtualisation.docker.enable = true;
      })

      (lib.mkIf (cfg.backend == "docker" && cfg.networkName != null) {
        systemd.services.${dockerNetworkServiceName} = {
          description = "Create Docker network ${cfg.networkName} for ADS-B services";
          wantedBy = ["multi-user.target"];
          after = ["docker.service"];
          requires = ["docker.service"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            set -euo pipefail
            if ! ${pkgs.docker}/bin/docker network inspect ${lib.escapeShellArg cfg.networkName} >/dev/null 2>&1; then
              ${pkgs.docker}/bin/docker network create --driver bridge ${lib.escapeShellArg cfg.networkName}
            fi
          '';
        };

        systemd.services."docker-${cfg.containerName}" = {
          after = ["${dockerNetworkServiceName}.service"];
          requires = ["${dockerNetworkServiceName}.service"];
        };
      })

      # When fakeThermalZone is enabled, run systemd-tmpfiles --create before the container starts
      # so the fake thermal dir and file exist (collectd table plugin otherwise errors on missing thermal).
      (lib.mkIf cfg.fakeThermalZone {
        systemd.services.ultrafeeder-ensure-tmpfiles = {
          description = "Create ultrafeeder state dirs (e.g. fake thermal) before container start";
          requiredBy = ["${cfg.backend}-${cfg.containerName}.service"];
          before = ["${cfg.backend}-${cfg.containerName}.service"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            ${config.systemd.package}/bin/systemd-tmpfiles --create
          '';
        };

        systemd.services."${cfg.backend}-${cfg.containerName}" = {
          after = lib.mkAfter ["ultrafeeder-ensure-tmpfiles.service"];
          requires = lib.mkAfter ["ultrafeeder-ensure-tmpfiles.service"];
        };
      })

      # Credentials enter the final connector string only on the running host.
      (lib.mkIf fromFiles (let
        runtimeConfigPath = "/run/adsb/ultrafeeder-config.env";
        unit = "${cfg.backend}-${cfg.containerName}";
      in {
        systemd.services.adsb-ultrafeeder-config = {
          description = "Resolve station UUIDs for Ultrafeeder";
          before = ["${unit}.service"];
          requiredBy = ["${unit}.service"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            UMask = "0077";
          };
          script = ''
            set -euo pipefail
            mkdir -p /run/adsb
            connectors=${lib.escapeShellArg ultrafeederConfig}
            ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: path: ''
                uuid="$(cat ${lib.escapeShellArg path})"
                if ! [[ "$uuid" =~ ^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$ ]]; then
                  echo "Invalid ${name} station UUID" >&2
                  exit 1
                fi
                connectors="''${connectors//__UUID_${name}__/$uuid}"
              '')
              uuidFiles)}
            printf 'ULTRAFEEDER_CONFIG=%s\n' "$connectors" > ${runtimeConfigPath}
          '';
        };
        systemd.services.${unit} = {
          requires = ["adsb-ultrafeeder-config.service"];
          after = ["adsb-ultrafeeder-config.service"];
          restartTriggers = [config.systemd.services.adsb-ultrafeeder-config.script];
        };
        virtualisation.oci-containers.containers.${cfg.containerName}.environmentFiles =
          lib.mkAfter [runtimeConfigPath];
      }))

      (lib.mkIf (cfg.backend == "podman") {
        virtualisation.podman.enable = true;
      })

      # Ensure tar1090 chunks.json exists early to avoid nginx 404s right after boot.
      (lib.mkIf cfg.tar1090.enable {
        systemd.services."${cfg.backend}-${cfg.containerName}".serviceConfig.ExecStartPost = lib.mkAfter [
          "${tar1090FixupScript}"
        ];
      })

      # When preferWhenAvailable and fallback location exists, default gpsd to true
      # so a USB GPS (e.g. VK-172) is used when present; fallback to hardcoded location otherwise.
      (lib.mkIf (
          cfg.gpsd.preferWhenAvailable
          && (cfg.locationFromEnvironmentFiles || (cfg.location.latitude != null && cfg.location.longitude != null))
        ) {
          services.adsb.ultrafeeder.gpsd.enable = lib.mkDefault true;
        })

      # Enable VK-172 udev rules when gpsd is used, creating /dev/gps0 for u-blox dongles.
      (lib.mkIf cfg.gpsd.enable {
        services.adsb.gpsVk172.enable = lib.mkDefault true;
      })

      (lib.mkIf (cfg.gpsd.enable && cfg.gpsd.autoEnableService) {
        services.gpsd.enable = lib.mkDefault true;
        services.gpsd.devices = lib.mkDefault cfg.gpsd.devices;
        services.gpsd.readonly = lib.mkDefault cfg.gpsd.readonly;
        services.gpsd.nowait = lib.mkDefault cfg.gpsd.nowait;
        services.gpsd.listenany = lib.mkDefault cfg.gpsd.listenAny;
        services.gpsd.port = lib.mkDefault cfg.gpsd.port;
      })
      # Avoid activation failures when no GPS device is attached by
      # skipping gpsd start unless at least one configured device exists.
      (lib.mkIf (cfg.gpsd.enable && cfg.gpsd.autoEnableService && cfg.gpsd.devices != []) (let
        deviceChecks =
          lib.concatMapStringsSep " -o " (d: "-e ${lib.escapeShellArg d}") cfg.gpsd.devices;
        conditionCmd = "test ${deviceChecks}";
      in {
        systemd.services.gpsd.serviceConfig.ExecCondition = [
          "${pkgs.runtimeShell} -c ${lib.escapeShellArg conditionCmd}"
        ];
      }))
    ]
  );
}
