# Ultrafeeder sidecar containers.
#
# Manages FR24, Piaware, PlaneFinder, AirNav, Planefence, Skystats
# and dump978 containers that consume Beast data from ultrafeeder.
# All sidecars share a Docker network for native container DNS.
#
# Option: services.adsb.ultrafeeder.sidecars
{
  config,
  lib,
  pkgs,
  ...
}: let
  uCfg = config.services.adsb.ultrafeeder;
  cfg = config.services.adsb.ultrafeeder.sidecars;
  adsbImages = lib.attrByPath ["services" "adsb" "images"] {} config;
  pullPolicy = adsbImages.pullPolicy or "always";
  imageFrom = name: default: lib.attrByPath [name] default adsbImages;

  dump978Gain =
    if lib.toLower cfg.dump978.gain == "auto"
    then "autogain"
    else cfg.dump978.gain;

  airnavStateDir = "/var/lib/adsb/airnavradar";
  airnavFakeThermalDir = "${airnavStateDir}/thermal";

  planefinderStateDir = "/var/lib/adsb/planefinder";

  cleanEnv = env: lib.filterAttrs (_: v: v != null) env;
  boolEnv = value:
    if value
    then "true"
    else "false";

  requiresLocation =
    cfg.piaware.enable || cfg.planefinder.enable || cfg.airnavRadar.enable || cfg.planefence.enable || cfg.skystats.enable || cfg.dump978.enable || cfg.opensky.enable || cfg.radarbox.enable || cfg.planewatch.enable;

  useSharedDockerNetwork = uCfg.backend == "docker" && uCfg.networkName != null;

  sidecarBeastHost =
    if cfg.beastHost != null
    then cfg.beastHost
    else if useSharedDockerNetwork
    then uCfg.containerName
    else if uCfg.backend == "podman"
    then "host.containers.internal"
    else "host.docker.internal";

  sidecarBeastPort =
    if cfg.beastPort != null
    then cfg.beastPort
    else if useSharedDockerNetwork
    then 30005
    else if uCfg.ports.beastOut != null
    then uCfg.ports.beastOut
    else 30005;

  sidecarMlatHost =
    if cfg.mlatResultsHost != null
    then cfg.mlatResultsHost
    else sidecarBeastHost;

  sidecarMlatPort =
    if cfg.mlatResultsPort != null
    then cfg.mlatResultsPort
    else if useSharedDockerNetwork
    then 31004
    else if uCfg.ports.mlatHubBeastIn != null
    then uCfg.ports.mlatHubBeastIn
    else 31004;

  latStr =
    if cfg.locationFromEnvironmentFiles || cfg.latitude == null
    then null
    else toString cfg.latitude;
  lonStr =
    if cfg.locationFromEnvironmentFiles || cfg.longitude == null
    then null
    else toString cfg.longitude;
  altStr =
    if cfg.locationFromEnvironmentFiles || cfg.altitudeMeters == null
    then null
    else toString cfg.altitudeMeters;

  skystatsAircraftJsonUrl =
    if cfg.skystats.aircraftJsonUrl != null
    then cfg.skystats.aircraftJsonUrl
    else if useSharedDockerNetwork
    then "http://${uCfg.containerName}/data/aircraft.json"
    else if uCfg.ports.web != null
    then "http://${sidecarBeastHost}:${toString uCfg.ports.web}/data/aircraft.json"
    else null;

  skystatsDbHost =
    if useSharedDockerNetwork
    then "skystats-db"
    else sidecarBeastHost;

  skystatsDbPort =
    if useSharedDockerNetwork
    then 5432
    else cfg.skystats.dbHostPort;

  dump978FeedHost =
    if useSharedDockerNetwork
    then "dump978"
    else sidecarBeastHost;

  dump978FeedPort =
    if useSharedDockerNetwork
    then 30978
    else cfg.dump978.rawOutPort;

  dockerHostAliasNeeded =
    !useSharedDockerNetwork
    && (
      cfg.beastHost
      == null
      || cfg.beastHost == "host.docker.internal"
      || cfg.mlatResultsHost == "host.docker.internal"
      || cfg.dump978.enable
    );

  dockerHostAliasOpts = lib.optionals (uCfg.backend == "docker" && dockerHostAliasNeeded) [
    "--add-host=host.docker.internal:host-gateway"
  ];

  dockerNetworkOpts = lib.optionals useSharedDockerNetwork [
    "--network=${uCfg.networkName}"
  ];

  fr24Container = {
    fr24feed = {
      image = imageFrom "fr24" "ghcr.io/sdr-enthusiasts/docker-flightradar24:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        FR24KEY = cfg.fr24.key;
        MLAT =
          if cfg.fr24.enableMlat
          then "yes"
          else "no";
        VERBOSE_LOGGING = boolEnv cfg.fr24.verboseLogging;
      };
      inherit (cfg.fr24) environmentFiles;
      ports = lib.optional (cfg.fr24.webPort != null) "${toString cfg.fr24.webPort}:8754";
      labels = {"wud.watch.digest" = "true";};
      extraOptions = dockerNetworkOpts ++ dockerHostAliasOpts ++ ["--dns-search=."] ++ cfg.fr24.extraOptions;
    };
  };

  piawareContainer = {
    piaware = {
      image = imageFrom "piaware" "ghcr.io/sdr-enthusiasts/docker-piaware:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName] ++ lib.optional cfg.dump978.enable "dump978";
      environment = cleanEnv {
        TZ = cfg.timezone;
        FEEDER_ID = cfg.piaware.feederId;
        LAT = latStr;
        LONG = lonStr;
        ALT = altStr;
        RECEIVER_TYPE = "relay";
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        ALLOW_MLAT =
          if cfg.piaware.allowMlat
          then "yes"
          else "no";
        MLAT_RESULTS =
          if cfg.piaware.allowMlat
          then "yes"
          else "no";
        MLAT_RESULTS_BEASTHOST =
          if cfg.piaware.allowMlat && cfg.piaware.sendMlatToUltrafeeder
          then sidecarMlatHost
          else null;
        MLAT_RESULTS_BEASTPORT =
          if cfg.piaware.allowMlat && cfg.piaware.sendMlatToUltrafeeder
          then toString sidecarMlatPort
          else null;
        UAT_RECEIVER_TYPE =
          if cfg.dump978.enable
          then "relay"
          else null;
        UAT_RECEIVER_HOST =
          if cfg.dump978.enable
          then dump978FeedHost
          else null;
        UAT_RECEIVER_PORT =
          if cfg.dump978.enable
          then toString dump978FeedPort
          else null;
        PIAWARE_MINIMAL = boolEnv cfg.piaware.minimal;
      };
      inherit (cfg.piaware) environmentFiles;
      ports = lib.optional (cfg.piaware.webPort != null) "${toString cfg.piaware.webPort}:80";
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ [
          "--tmpfs=/run:exec,size=64M"
          "--tmpfs=/var/log"
        ]
        ++ cfg.piaware.extraOptions;
    };
  };

  planefinderContainer = {
    planefinder = {
      image = imageFrom "planefinder" "ghcr.io/sdr-enthusiasts/docker-planefinder:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        SHARECODE = cfg.planefinder.shareCode;
        LAT = latStr;
        LONG = lonStr;
      };
      inherit (cfg.planefinder) environmentFiles;
      ports = lib.optional (cfg.planefinder.webPort != null) "${toString cfg.planefinder.webPort}:30053";
      volumes = [
        "${planefinderStateDir}:/config"
      ];
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ [
          "--tmpfs=/run:exec,size=64M"
          "--tmpfs=/var/log"
        ]
        ++ cfg.planefinder.extraOptions;
    };
  };

  airnavContainer = {
    airnavradar = {
      image = imageFrom "airnavRadar" "ghcr.io/sdr-enthusiasts/docker-airnavradar:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        SHARING_KEY = cfg.airnavRadar.sharingKey;
        LAT = latStr;
        LONG = lonStr;
        ALT =
          if cfg.altitudeMeters == null
          then null
          else toString cfg.altitudeMeters;
        ENABLE_MLAT = boolEnv cfg.airnavRadar.enableMlat;
        MLAT_RESULTS_BEASTHOST =
          if cfg.airnavRadar.enableMlat && cfg.airnavRadar.sendMlatToUltrafeeder
          then sidecarMlatHost
          else null;
        MLAT_RESULTS_BEASTPORT =
          if cfg.airnavRadar.enableMlat && cfg.airnavRadar.sendMlatToUltrafeeder
          then toString sidecarMlatPort
          else null;
        RB_SERVER =
          if cfg.airnavRadar.pinKnownServer
          then "true"
          else null;
      };
      inherit (cfg.airnavRadar) environmentFiles;
      volumes = [
        "${airnavFakeThermalDir}:/sys/class/thermal:ro"
      ];
      labels = {"wud.watch.digest" = "true";};
      extraOptions = dockerNetworkOpts ++ dockerHostAliasOpts ++ cfg.airnavRadar.extraOptions;
    };
  };

  planefenceContainer = {
    planefence = {
      image = imageFrom "planefence" "ghcr.io/sdr-enthusiasts/docker-planefence:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        LOGLEVEL = cfg.planefence.logLevel;
        FEEDER_LAT = latStr;
        # Planefence's config/schema uses FEEDER_LON (not FEEDER_LONG).
        FEEDER_LON = lonStr;
        PF_ELEVATION =
          if cfg.locationFromEnvironmentFiles || cfg.altitudeMeters == null
          then null
          else toString cfg.altitudeMeters;
      };
      inherit (cfg.planefence) environmentFiles;
      volumes = [
        "${cfg.planefence.configDir}:/usr/share/planefence/persist"
        "${cfg.planefence.htmlDir}:/usr/share/planefence/html"
      ];
      ports = [
        "${toString cfg.planefence.listenPort}:80"
        "${toString cfg.planefence.configPort}:9999"
      ];
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        [
          "--tmpfs=/run:rw,nosuid,nodev,exec,relatime,size=512M"
          "--tmpfs=/tmp:rw,nosuid,nodev,noexec,relatime,size=128M"
        ]
        ++ dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ cfg.planefence.extraOptions;
    };
  };

  alternateStats = config.services.adsb.aviation.sdreSkyStats or false;
  skystatsDbHealthCheck = [
    "--health-cmd=pg_isready -U ${cfg.skystats.dbUser} -d ${cfg.skystats.dbName}"
    "--health-interval=10s"
    "--health-timeout=5s"
    "--health-retries=3"
    "--health-start-period=15s"
  ];

  skystatsHealthCheck =
    if alternateStats
    then []
    else [
      "--health-cmd=wget -q -O /dev/null http://127.0.0.1/ || exit 1"
      "--health-interval=30s"
      "--health-timeout=5s"
      "--health-retries=3"
      "--health-start-period=30s"
    ];

  skystatsContainers = {
    skystats-db = {
      image = imageFrom "skystatsDb" "postgres:17";
      pull = pullPolicy;
      environment = cleanEnv {
        POSTGRES_USER = cfg.skystats.dbUser;
        POSTGRES_PASSWORD =
          if cfg.skystats.dbEnvironmentFiles != []
          then null
          else cfg.skystats.dbPassword;
        POSTGRES_DB = cfg.skystats.dbName;
      };
      environmentFiles = cfg.skystats.dbEnvironmentFiles;
      volumes = [
        "${cfg.skystats.stateDir}/postgres:/var/lib/postgresql/data"
      ];
      ports = lib.optionals (!useSharedDockerNetwork) ["${toString cfg.skystats.dbHostPort}:5432"];
      labels = {
        "wud.watch.digest" = "true";
        # Stay on postgres:17; without this WUD treats "17" as semver and
        # suggests unrelated major/beta tags like 19beta2-trixie.
        "wud.tag.include" = "^17$";
      };
      extraOptions =
        dockerNetworkOpts
        ++ skystatsDbHealthCheck
        ++ cfg.skystats.dbExtraOptions;
    };

    skystats = {
      image =
        if alternateStats
        then adsbImages.sdreSkyStats
        else imageFrom "skystats" "ghcr.io/tomcarman/skystats:latest";
      pull = pullPolicy;
      dependsOn = [
        "skystats-db"
        uCfg.containerName
      ];
      environment = cleanEnv {
        READSB_AIRCRAFT_JSON = skystatsAircraftJsonUrl;
        DB_HOST = skystatsDbHost;
        DB_PORT = toString skystatsDbPort;
        DB_USER = cfg.skystats.dbUser;
        DB_PASSWORD =
          if cfg.skystats.environmentFiles != []
          then null
          else cfg.skystats.dbPassword;
        DB_NAME = cfg.skystats.activeDbName;
        DOMESTIC_COUNTRY_ISO = cfg.skystats.domesticCountryIso;
        LAT = latStr;
        LON = lonStr;
        RADIUS = toString cfg.skystats.radiusKm;
        ABOVE_RADIUS = toString cfg.skystats.aboveRadiusKm;
        LOG_LEVEL = cfg.skystats.logLevel;
      };
      inherit (cfg.skystats) environmentFiles;
      ports = ["${toString cfg.skystats.listenPort}:80"];
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ skystatsHealthCheck
        ++ cfg.skystats.extraOptions;
    };
  };

  dump978Container = {
    dump978 = {
      inherit (cfg.dump978) image;
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        LAT = latStr;
        LON = lonStr;
        DUMP978_DEVICE_TYPE = cfg.dump978.deviceType;
        DUMP978_RTLSDR_DEVICE =
          if cfg.dump978.deviceType == "rtlsdr"
          then cfg.dump978.rtlsdrDevice
          else null;
        DUMP978_SDR_GAIN = dump978Gain;
        DUMP978_SDR_PPM = toString cfg.dump978.ppm;
        DUMP978_ENABLE_BIASTEE =
          if cfg.dump978.enableBiasTee
          then "true"
          else null;
      };
      inherit (cfg.dump978) environmentFiles;
      volumes =
        [
          "${cfg.dump978.stateDir}:/var/globe_history"
          "/dev/bus/usb:/dev/bus/usb:rw"
        ]
        ++ cfg.dump978.extraVolumes;
      labels = {"wud.watch.digest" = "true";};
      ports =
        lib.optionals (!useSharedDockerNetwork) [
          "${toString cfg.dump978.rawOutPort}:30978"
        ]
        ++ lib.optional (cfg.dump978.webPort != null) "${toString cfg.dump978.webPort}:80"
        ++ cfg.dump978.extraPorts;
      extraOptions =
        [
          "--tmpfs=/run:exec,size=64M"
          "--tmpfs=/tmp:size=64M"
          "--tmpfs=/var/log:size=32M"
        ]
        ++ dockerNetworkOpts
        ++ lib.optionals (uCfg.backend == "docker") [
          "--device-cgroup-rule=c 188:* rwm"
          "--device-cgroup-rule=c 189:* rwm"
        ]
        ++ dockerHostAliasOpts
        ++ cfg.dump978.extraOptions;
    };
  };

  openskyContainer = {
    opensky = {
      image = imageFrom "opensky" "ghcr.io/sdr-enthusiasts/docker-opensky-network:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        OPENSKY_USERNAME = cfg.opensky.username;
        OPENSKY_SERIAL = cfg.opensky.serial;
        LAT = latStr;
        LONG = lonStr;
        ALT = altStr;
      };
      inherit (cfg.opensky) environmentFiles;
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ cfg.opensky.extraOptions;
    };
  };

  radarboxContainer = {
    radarbox = {
      image = imageFrom "radarbox" "ghcr.io/sdr-enthusiasts/docker-radarbox:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        SHARING_KEY = cfg.radarbox.sharingKey;
        LAT = latStr;
        LONG = lonStr;
        ALT = altStr;
        ENABLE_MLAT = boolEnv cfg.radarbox.enableMlat;
        MLAT_RESULTS_BEASTHOST =
          if cfg.radarbox.enableMlat && cfg.radarbox.sendMlatToUltrafeeder
          then sidecarMlatHost
          else null;
        MLAT_RESULTS_BEASTPORT =
          if cfg.radarbox.enableMlat && cfg.radarbox.sendMlatToUltrafeeder
          then toString sidecarMlatPort
          else null;
      };
      inherit (cfg.radarbox) environmentFiles;
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ [
          "--tmpfs=/run:exec,size=64M"
          "--tmpfs=/var/log"
        ]
        ++ cfg.radarbox.extraOptions;
    };
  };

  planewatchContainer = {
    planewatch = {
      image = imageFrom "planewatch" "ghcr.io/plane-watch/docker-plane-watch:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        BEASTHOST = sidecarBeastHost;
        BEASTPORT = toString sidecarBeastPort;
        API_KEY = cfg.planewatch.apiKey;
        LAT = latStr;
        LONG = lonStr;
        ALT = altStr;
      };
      inherit (cfg.planewatch) environmentFiles;
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ cfg.planewatch.extraOptions;
    };
  };

  adsbhubContainer = {
    adsbhub = {
      image = imageFrom "adsbhub" "ghcr.io/sdr-enthusiasts/docker-adsbhub:latest";
      pull = pullPolicy;
      dependsOn = [uCfg.containerName];
      environment = cleanEnv {
        TZ = cfg.timezone;
        SBSHOST = sidecarBeastHost;
        SBSPORT =
          if useSharedDockerNetwork
          then "30003"
          else
            (
              if uCfg.ports.readsbApi != null
              then toString uCfg.ports.readsbApi
              else "30003"
            );
        CLIENTKEY = cfg.adsbhub.clientKey;
      };
      inherit (cfg.adsbhub) environmentFiles;
      labels = {"wud.watch.digest" = "true";};
      extraOptions =
        dockerNetworkOpts
        ++ dockerHostAliasOpts
        ++ cfg.adsbhub.extraOptions;
    };
  };

  containers =
    lib.optionalAttrs cfg.fr24.enable fr24Container
    // lib.optionalAttrs cfg.piaware.enable piawareContainer
    // lib.optionalAttrs cfg.planefinder.enable planefinderContainer
    // lib.optionalAttrs cfg.airnavRadar.enable airnavContainer
    // lib.optionalAttrs cfg.planefence.enable planefenceContainer
    // lib.optionalAttrs cfg.skystats.enable skystatsContainers
    // lib.optionalAttrs cfg.dump978.enable dump978Container
    // lib.optionalAttrs cfg.opensky.enable openskyContainer
    // lib.optionalAttrs cfg.radarbox.enable radarboxContainer
    // lib.optionalAttrs cfg.planewatch.enable planewatchContainer
    // lib.optionalAttrs cfg.adsbhub.enable adsbhubContainer;
in {
  options.services.adsb.ultrafeeder.sidecars = {
    enable = lib.mkEnableOption "legacy feeder sidecars using ultrafeeder as the ADS-B source";

    timezone = lib.mkOption {
      type = with lib.types; str;
      default =
        if config.time.timeZone == null
        then "UTC"
        else config.time.timeZone;
      description = "Timezone passed to sidecar containers.";
    };

    beastHost = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Host/IP sidecars use to reach ultrafeeder Beast output. Defaults to ultrafeeder container name on shared docker network, otherwise host.docker.internal (docker) or host.containers.internal (podman).";
    };

    beastPort = lib.mkOption {
      type = with lib.types; nullOr port;
      default = null;
      description = "Port sidecars use to reach ultrafeeder Beast output. Defaults to 30005 on shared docker network, otherwise ultrafeeder.ports.beastOut.";
    };

    mlatResultsHost = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Host/IP sidecars use to send MLAT results back into ultrafeeder mlathub. Defaults to ultrafeeder container name on shared docker network.";
    };

    mlatResultsPort = lib.mkOption {
      type = with lib.types; nullOr port;
      default = null;
      description = "Port sidecars use to send MLAT results back into ultrafeeder mlathub. Defaults to 31004 on shared docker network.";
    };

    locationFromEnvironmentFiles = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Expect sidecar location variables to be supplied via per-sidecar environmentFiles instead of Nix options.";
    };

    latitude = lib.mkOption {
      type = with lib.types; nullOr float;
      default = uCfg.location.latitude;
      description = "Receiver latitude for sidecars requiring location.";
    };

    longitude = lib.mkOption {
      type = with lib.types; nullOr float;
      default = uCfg.location.longitude;
      description = "Receiver longitude for sidecars requiring location.";
    };

    altitudeMeters = lib.mkOption {
      type = with lib.types; nullOr int;
      default = uCfg.location.altitudeMeters;
      description = "Receiver altitude in meters for sidecars requiring altitude.";
    };

    fr24 = {
      enable = lib.mkEnableOption "Flightradar24 feeder sidecar";

      key = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "FR24 sharing key (FR24KEY).";
      };

      webPort = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 8754;
        description = "Host port mapped to FR24 web UI (null disables mapping).";
      };

      enableMlat = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable FR24-internal MLAT mode (usually keep disabled when feeding multiple networks).";
      };

      verboseLogging = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable verbose FR24 logging.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for FR24 sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the FR24 container, useful for secrets managed outside the Nix store.";
      };
    };

    piaware = {
      enable = lib.mkEnableOption "FlightAware Piaware sidecar";

      feederId = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "FlightAware feeder ID (FEEDER_ID).";
      };

      webPort = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 8081;
        description = "Host port mapped to piaware web UI (null disables mapping).";
      };

      allowMlat = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable MLAT in piaware.";
      };

      sendMlatToUltrafeeder = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Send piaware MLAT results back to ultrafeeder mlathub input.";
      };

      minimal = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable piaware minimal mode.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for piaware sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the piaware container, useful for secrets managed outside the Nix store.";
      };
    };

    planefinder = {
      enable = lib.mkEnableOption "PlaneFinder sidecar";

      shareCode = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "PlaneFinder share code (SHARECODE).";
      };

      webPort = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 30053;
        description = "Host port mapped to PlaneFinder web UI (null disables mapping).";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for PlaneFinder sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the PlaneFinder container, useful for secrets managed outside the Nix store.";
      };

      stateDir = lib.mkOption {
        type = with lib.types; str;
        default = planefinderStateDir;
        description = "Persistent PlaneFinder data directory (mounted at /config in the container).";
      };
    };

    airnavRadar = {
      enable = lib.mkEnableOption "AirNav Radar sidecar";

      sharingKey = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "AirNav sharing key (SHARING_KEY).";
      };

      enableMlat = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable MLAT in AirNav feeder.";
      };

      sendMlatToUltrafeeder = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Send AirNav MLAT results back to ultrafeeder mlathub input.";
      };

      pinKnownServer = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Set RB_SERVER=true in AirNav container.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for AirNav sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the AirNav container, useful for secrets managed outside the Nix store.";
      };
    };

    planefence = {
      enable = lib.mkEnableOption "Planefence sidecar";

      listenPort = lib.mkOption {
        type = with lib.types; port;
        default = 8088;
        description = "Host port for Planefence UI.";
      };

      configPort = lib.mkOption {
        type = with lib.types; port;
        default = 9999;
        description = "Host port for Planefence configuration UI (container PF_CONFIG_HTTP_PORT).";
      };

      configDir = lib.mkOption {
        type = with lib.types; str;
        default = "/var/lib/adsb/planefence/config";
        description = "Planefence persistent configuration directory.";
      };

      htmlDir = lib.mkOption {
        type = with lib.types; str;
        default = "/var/lib/adsb/planefence/html";
        description = "Planefence exported html directory.";
      };

      logLevel = lib.mkOption {
        type = with lib.types;
          enum [
            "INFO"
            "ERROR"
          ];
        default = "INFO";
        description = "Planefence LOGLEVEL.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for Planefence sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the Planefence container, useful for secrets managed outside the Nix store.";
      };
    };

    skystats = {
      enable = lib.mkEnableOption "Skystats sidecar";

      listenPort = lib.mkOption {
        type = with lib.types; port;
        default = 5173;
        description = "Host port for Skystats UI.";
      };

      aircraftJsonUrl = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Aircraft JSON source URL for Skystats. Defaults to ultrafeeder tar1090 /data/aircraft.json on shared docker network, else via host mapping.";
      };

      dbUser = lib.mkOption {
        type = with lib.types; str;
        default = "skystats";
        description = "PostgreSQL user for Skystats.";
      };

      dbPassword = lib.mkOption {
        type = with lib.types; str;
        default = "change-me";
        description = "PostgreSQL password for Skystats.";
      };

      dbName = lib.mkOption {
        type = with lib.types; str;
        default = "skystats";
        description = "PostgreSQL database name for Skystats.";
      };

      activeDbName = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = cfg.skystats.dbName + lib.optionalString alternateStats "_sdre";
        description = "Database used by the selected SkyStats build and scheduled backups.";
      };

      dbHostPort = lib.mkOption {
        type = with lib.types; port;
        default = 15432;
        description = "Host port for internal Skystats PostgreSQL service when not using shared docker-network DB access.";
      };

      stateDir = lib.mkOption {
        type = with lib.types; str;
        default = "/var/lib/adsb/skystats";
        description = "Skystats persistent data directory root.";
      };

      domesticCountryIso = lib.mkOption {
        type = with lib.types; str;
        default = "US";
        description = "Skystats DOMESTIC_COUNTRY_ISO.";
      };

      radiusKm = lib.mkOption {
        type = with lib.types; int;
        default = 500;
        description = "Skystats capture radius in km.";
      };

      aboveRadiusKm = lib.mkOption {
        type = with lib.types; int;
        default = 20;
        description = "Skystats above-me radius in km.";
      };

      logLevel = lib.mkOption {
        type = with lib.types; str;
        default = "INFO";
        description = "Skystats log level.";
      };

      dbExtraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for the Skystats PostgreSQL container.";
      };

      dbEnvironmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the Skystats PostgreSQL container, useful for secrets managed outside the Nix store.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for the Skystats app container.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the Skystats app container, useful for secrets managed outside the Nix store.";
      };
    };

    dump978 = {
      enable = lib.mkEnableOption "dump978 sidecar for UAT 978 decoding";

      image = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-dump978:latest";
        description = "dump978 container image reference.";
      };

      deviceType = lib.mkOption {
        type = with lib.types; str;
        default = "rtlsdr";
        description = "DUMP978_DEVICE_TYPE value.";
      };

      rtlsdrDevice = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Numeric index or EEPROM serial for the UAT SDR (DUMP978_RTLSDR_DEVICE).";
      };

      gain = lib.mkOption {
        type = with lib.types; str;
        default = "autogain";
        description = "DUMP978_SDR_GAIN value. Use `autogain` for adaptive gain or a manual dB value such as `49.6`. Legacy `auto` is accepted and normalized to `autogain`.";
      };

      ppm = lib.mkOption {
        type = with lib.types; int;
        default = 0;
        description = "DUMP978_SDR_PPM value.";
      };

      enableBiasTee = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable DUMP978 bias tee.";
      };

      rawOutPort = lib.mkOption {
        type = with lib.types; port;
        default = 30978;
        description = "Host port mapped to dump978 raw/UAT output when not using shared docker networking.";
      };

      webPort = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 30980;
        description = "Optional host port mapped to dump978 web endpoint (null disables mapping).";
      };

      stateDir = lib.mkOption {
        type = with lib.types; str;
        default = "/var/lib/adsb/dump978";
        description = "Persistent dump978 data directory.";
      };

      extraVolumes = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Additional volume mounts for dump978 container.";
      };

      extraPorts = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Additional raw OCI port mappings for dump978 container.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for dump978 sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the dump978 container, useful for secrets managed outside the Nix store.";
      };
    };

    opensky = {
      enable = lib.mkEnableOption "OpenSky Network feeder sidecar";

      username = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "OpenSky Network username (OPENSKY_USERNAME).";
      };

      serial = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "OpenSky Network feeder serial (OPENSKY_SERIAL). Obtain from https://opensky-network.org/my-opensky.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for OpenSky sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the OpenSky container, useful for secrets managed outside the Nix store.";
      };
    };

    radarbox = {
      enable = lib.mkEnableOption "RadarBox (AirNav) rbfeeder sidecar";

      sharingKey = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "RadarBox sharing key (SHARING_KEY). Obtain from https://www.radarbox.com/sharing-data.";
      };

      enableMlat = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable MLAT in RadarBox feeder.";
      };

      sendMlatToUltrafeeder = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Send RadarBox MLAT results back to ultrafeeder mlathub input.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for RadarBox sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the RadarBox container, useful for secrets managed outside the Nix store.";
      };
    };

    planewatch = {
      enable = lib.mkEnableOption "Plane.watch feeder sidecar";

      apiKey = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Plane.watch API key (API_KEY). Obtain from https://plane.watch.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for Plane.watch sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the Plane.watch container, useful for secrets managed outside the Nix store.";
      };
    };

    adsbhub = {
      enable = lib.mkEnableOption "ADSBHub feeder sidecar";

      clientKey = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "ADSBHub client key (CLIENTKEY). Obtain from https://www.adsbhub.org.";
      };

      extraOptions = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Extra OCI runtime options for ADSBHub sidecar.";
      };

      environmentFiles = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Environment files passed to the ADSBHub container, useful for secrets managed outside the Nix store.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = uCfg.enable;
        message = "services.adsb.ultrafeeder.sidecars.enable requires services.adsb.ultrafeeder.enable = true.";
      }
      {
        assertion = !cfg.fr24.enable || cfg.fr24.key != null || cfg.fr24.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.fr24.key must be set when FR24 sidecar is enabled.";
      }
      {
        assertion = !cfg.piaware.enable || cfg.piaware.feederId != null || cfg.piaware.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.piaware.feederId must be set when piaware sidecar is enabled.";
      }
      {
        assertion = !cfg.planefinder.enable || cfg.planefinder.shareCode != null || cfg.planefinder.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.planefinder.shareCode must be set when PlaneFinder sidecar is enabled.";
      }
      {
        assertion = !cfg.airnavRadar.enable || cfg.airnavRadar.sharingKey != null || cfg.airnavRadar.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.airnavRadar.sharingKey must be set when AirNav sidecar is enabled.";
      }
      {
        assertion = !requiresLocation || cfg.locationFromEnvironmentFiles || (cfg.latitude != null && cfg.longitude != null);
        message = "Set services.adsb.ultrafeeder.sidecars.latitude and longitude or provide sidecar location variables through environmentFiles when locationFromEnvironmentFiles is enabled.";
      }
      {
        assertion = !cfg.airnavRadar.enable || cfg.locationFromEnvironmentFiles || cfg.altitudeMeters != null;
        message = "services.adsb.ultrafeeder.sidecars.altitudeMeters is required when AirNav is enabled unless ALT is provided through environmentFiles.";
      }
      {
        assertion = !cfg.piaware.enable || cfg.locationFromEnvironmentFiles || cfg.altitudeMeters != null;
        message = "services.adsb.ultrafeeder.sidecars.altitudeMeters is required when Piaware is enabled unless ALT is provided through environmentFiles.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.piaware.enable || cfg.piaware.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.piaware.environmentFiles must be set when locationFromEnvironmentFiles is enabled and Piaware is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.planefinder.enable || cfg.planefinder.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.planefinder.environmentFiles must be set when locationFromEnvironmentFiles is enabled and PlaneFinder is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.airnavRadar.enable || cfg.airnavRadar.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.airnavRadar.environmentFiles must be set when locationFromEnvironmentFiles is enabled and AirNav is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.planefence.enable || cfg.planefence.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.planefence.environmentFiles must be set when locationFromEnvironmentFiles is enabled and Planefence is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.skystats.enable || cfg.skystats.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.skystats.environmentFiles must be set when locationFromEnvironmentFiles is enabled and Skystats is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.dump978.enable || cfg.dump978.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.dump978.environmentFiles must be set when locationFromEnvironmentFiles is enabled and dump978 is enabled.";
      }
      {
        assertion = !cfg.opensky.enable || cfg.opensky.username != null || cfg.opensky.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.opensky.username must be set when OpenSky sidecar is enabled.";
      }
      {
        assertion = !cfg.radarbox.enable || cfg.radarbox.sharingKey != null || cfg.radarbox.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.radarbox.sharingKey must be set when RadarBox sidecar is enabled.";
      }
      {
        assertion = !cfg.planewatch.enable || cfg.planewatch.apiKey != null || cfg.planewatch.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.planewatch.apiKey must be set when Plane.watch sidecar is enabled.";
      }
      {
        assertion = !cfg.adsbhub.enable || cfg.adsbhub.clientKey != null || cfg.adsbhub.environmentFiles != [];
        message = "services.adsb.ultrafeeder.sidecars.adsbhub.clientKey must be set when ADSBHub sidecar is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.opensky.enable || cfg.opensky.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.opensky.environmentFiles must be set when locationFromEnvironmentFiles is enabled and OpenSky is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.radarbox.enable || cfg.radarbox.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.radarbox.environmentFiles must be set when locationFromEnvironmentFiles is enabled and RadarBox is enabled.";
      }
      {
        assertion = !cfg.locationFromEnvironmentFiles || (!cfg.planewatch.enable || cfg.planewatch.environmentFiles != []);
        message = "services.adsb.ultrafeeder.sidecars.planewatch.environmentFiles must be set when locationFromEnvironmentFiles is enabled and Plane.watch is enabled.";
      }
      {
        assertion = !cfg.radarbox.enable || cfg.locationFromEnvironmentFiles || cfg.altitudeMeters != null;
        message = "services.adsb.ultrafeeder.sidecars.altitudeMeters is required when RadarBox is enabled unless ALT is provided through environmentFiles.";
      }
      {
        assertion = !cfg.opensky.enable || cfg.locationFromEnvironmentFiles || cfg.altitudeMeters != null;
        message = "services.adsb.ultrafeeder.sidecars.altitudeMeters is required when OpenSky is enabled unless ALT is provided through environmentFiles.";
      }
      {
        assertion = !cfg.planewatch.enable || cfg.locationFromEnvironmentFiles || cfg.altitudeMeters != null;
        message = "services.adsb.ultrafeeder.sidecars.altitudeMeters is required when Plane.watch is enabled unless ALT is provided through environmentFiles.";
      }
      {
        assertion =
          !(cfg.skystats.enable && alternateStats)
          || (uCfg.backend == "docker" && builtins.match "[a-zA-Z0-9_]{1,58}" cfg.skystats.dbName != null);
        message = "SDR-E SkyStats requires Docker and a database name of at most 58 letters, digits or underscores.";
      }
      {
        assertion = !cfg.skystats.enable || skystatsAircraftJsonUrl != null;
        message = "Skystats needs aircraftJsonUrl explicitly, ultrafeeder shared docker network, or ultrafeeder.ports.web enabled.";
      }
      {
        assertion =
          !(cfg.dump978.enable && cfg.dump978.deviceType == "rtlsdr") || cfg.dump978.rtlsdrDevice != null;
        message = "Set services.adsb.ultrafeeder.sidecars.dump978.rtlsdrDevice when dump978 is enabled with deviceType=rtlsdr.";
      }
    ];

    services.adsb.ultrafeeder.extraConfigEntries = lib.mkIf cfg.dump978.enable (
      lib.mkAfter ["adsb,${dump978FeedHost},${toString dump978FeedPort},uat_in"]
    );

    services.adsb.ultrafeeder.extraOptions = lib.mkIf (
      uCfg.backend == "docker" && dockerHostAliasNeeded
    ) (lib.mkAfter ["--add-host=host.docker.internal:host-gateway"]);

    services.adsb.ultrafeeder.graphs.enable978 = lib.mkIf cfg.dump978.enable (lib.mkDefault true);
    services.adsb.ultrafeeder.graphs.url978 =
      lib.mkIf (
        cfg.dump978.enable && cfg.dump978.webPort != null
      ) (
        lib.mkDefault (
          if useSharedDockerNetwork
          then "http://dump978/skyaware978"
          else "http://${sidecarBeastHost}:${toString cfg.dump978.webPort}/skyaware978"
        )
      );

    services.adsb.ultrafeeder.ports.mlatHubBeastIn = lib.mkIf (
      (cfg.piaware.enable && cfg.piaware.allowMlat && cfg.piaware.sendMlatToUltrafeeder)
      || (cfg.airnavRadar.enable && cfg.airnavRadar.enableMlat && cfg.airnavRadar.sendMlatToUltrafeeder)
      || (cfg.radarbox.enable && cfg.radarbox.enableMlat && cfg.radarbox.sendMlatToUltrafeeder)
    ) (lib.mkDefault 31004);

    virtualisation.oci-containers.containers = containers;

    systemd.services.docker-skystats = lib.mkIf (cfg.skystats.enable && alternateStats) {
      path = [pkgs.docker];
      preStart = lib.mkBefore ''
        ${pkgs.bash}/bin/bash ${./prepare-skystats.sh} skystats-db \
          ${lib.escapeShellArgs [cfg.skystats.dbUser cfg.skystats.dbName cfg.skystats.activeDbName cfg.skystats.stateDir]}
      '';
    };

    systemd.services.docker-planefence.preStart = lib.mkIf cfg.planefence.enable ''
      config_file=${lib.escapeShellArg "${cfg.planefence.configDir}/planefence.config"}

      if [ ! -e "$config_file" ] && [ -e ${lib.escapeShellArg "${cfg.planefence.configDir}/planefence.config.RENAME-and-EDIT-me"} ]; then
        install -D -m 0644 \
          ${lib.escapeShellArg "${cfg.planefence.configDir}/planefence.config.RENAME-and-EDIT-me"} \
          "$config_file"
      fi

      set -a
      for env_file in ${lib.concatMapStringsSep " " lib.escapeShellArg cfg.planefence.environmentFiles}; do
        if [ -f "$env_file" ]; then
          . "$env_file"
        fi
      done
      set +a

      if [ -f "$config_file" ]; then
        if [ -n "''${FEEDER_LAT:-}" ]; then
          sed -i "s|^[[:space:]]*FEEDER_LAT=.*|FEEDER_LAT=''${FEEDER_LAT}|" "$config_file"
        fi

        # Planefence persists FEEDER_LON; accept FEEDER_LON or legacy FEEDER_LONG.
        feeder_lon="''${FEEDER_LON:-''${FEEDER_LONG:-}}"
        if [ -n "$feeder_lon" ]; then
          sed -i "s|^[[:space:]]*FEEDER_LON=.*|FEEDER_LON=$feeder_lon|" "$config_file"
        fi

        if [ -n "''${PF_ELEVATION:-}" ]; then
          sed -i "s|^[[:space:]]*PF_ELEVATION=.*|PF_ELEVATION=''${PF_ELEVATION}|" "$config_file"
        fi
      fi
    '';

    systemd.tmpfiles.rules =
      (lib.optionals cfg.planefinder.enable [
        "d ${cfg.planefinder.stateDir} 0755 root root -"
      ])
      ++ (lib.optionals cfg.airnavRadar.enable [
        "d ${airnavFakeThermalDir} 0755 root root -"
        "d ${airnavFakeThermalDir}/thermal_zone0 0755 root root -"
        "f ${airnavFakeThermalDir}/thermal_zone0/temp 0644 root root - 24000"
      ])
      ++ (lib.optionals cfg.planefence.enable [
        "d ${cfg.planefence.configDir} 0755 root root -"
        "d ${cfg.planefence.htmlDir} 0755 root root -"
      ])
      ++ (lib.optionals cfg.skystats.enable [
        "d ${cfg.skystats.stateDir} 0755 root root -"
        "d ${cfg.skystats.stateDir}/postgres 0755 root root -"
      ])
      ++ (lib.optionals cfg.dump978.enable [
        "d ${cfg.dump978.stateDir} 0755 root root -"
      ]);
  };
}
