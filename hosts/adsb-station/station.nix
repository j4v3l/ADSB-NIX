# Host configuration for the adsb-station.
#
# System-level defaults: boot, networking, Nix settings, SD-card
# optimisations, and the full ADS-B service stack enablement.
# Hardware-specific overrides live in hardware-configuration.nix;
# secret wiring lives in secrets.nix.
{
  config,
  lib,
  pkgs,
  stationSystem ? "x86_64-linux",
  ...
}: let
  profile = import ./profile.nix {inherit lib;};
  s = profile.settings;
  community = builtins.pathExists ./community.json;
  owner =
    if community
    then builtins.fromJSON (builtins.readFile ./community.json)
    else {};
  # Never import x86 microcode and disk IDs into an ARM build.
  hardwareFile =
    if !community && stationSystem == "aarch64-linux"
    then ./hardware-configuration-aarch64-linux.nix
    else ./hardware-configuration.nix;
  hasHardwareConfig = builtins.pathExists hardwareFile;
  # The public source tree has no station or encryption policy. It can be
  # evaluated for CI, but must never be activated as an installed station.
  hasSecretsConfig = builtins.pathExists ../../.sops.yaml;
in {
  imports =
    lib.optional community (
      if owner.platform == "x86_64-linux"
      then ../../modules/nixos/hardware/profiles/x86_64-uefi.nix
      else ../../modules/nixos/hardware/profiles/raspberry-pi-4.nix
    )
    ++ [./dashboard-profile.nix ./secrets.nix]
    ++ lib.optional hasHardwareConfig hardwareFile;

  # The template contains only a comment in place of the SOPS document.
  # The activation guard below requires a real policy and disk layout.
  sops.validateSopsFiles = lib.mkIf (!hasSecretsConfig && !community && !hasHardwareConfig) false;

  warnings = lib.optional (!hasHardwareConfig) ''
    hosts/adsb-station/${baseNameOf hardwareFile} is missing.
    Generate it on-target with: nixos-generate-config --show-hardware-config > hosts/adsb-station/${baseNameOf hardwareFile}
  '';

  system.preSwitchChecks = lib.mkIf (!hasHardwareConfig || !hasSecretsConfig) {
    station-hardware = ''
      echo "Create a private station and install its hardware configuration and SOPS policy before activating." >&2
      exit 1
    '';
  };

  # Placeholder filesystems to keep flake evaluation working before real hardware-config is added.
  fileSystems = lib.mkIf (!hasHardwareConfig) {
    "/" = {
      device = "/dev/disk/by-label/NIXOS";
      fsType = "ext4";
    };
    "/boot" = {
      device = "/dev/disk/by-label/FIRMWARE";
      fsType = "vfat";
    };
  };

  # Parallels and most ARM64 VMs boot via UEFI/systemd-boot.
  # Adjust these directly here if targeting a board that still needs extlinux.
  boot.loader.grub.enable = lib.mkDefault false;
  boot.loader.systemd-boot.enable = lib.mkDefault (!community || owner.platform == "x86_64-linux");
  boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;
  boot.loader.generic-extlinux-compatible.enable = lib.mkDefault (community && owner.platform == "aarch64-linux");

  # Hostname for mDNS (adsb.local).
  networking.hostName = "adsb";
  networking.useDHCP = lib.mkDefault true;
  networking.networkmanager.enable = lib.mkDefault true;

  time.timeZone = "America/New_York";
  services.timesyncd.enable = lib.mkForce true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nix.settings.auto-optimise-store = true;

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # Keep write load low on SD cards while still retaining runtime logs.
  services.journald.extraConfig = ''
    Storage=volatile
    RuntimeMaxUse=128M
  '';

  services.openssh.enable = true;
  users.users.adsb = {
    isNormalUser = true;
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = lib.optional community owner.publicKey;
    extraGroups = [
      "wheel"
      "dialout"
    ];
  };
  programs.zsh.enable = true;

  # Performance and reliability defaults for always-on ADS-B operation.
  zramSwap.enable = true;
  services.fstrim.enable = true;
  powerManagement.cpuFreqGovernor = lib.mkDefault "ondemand";

  # Laptop host: keep running when the lid is closed.
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  boot.kernel.sysctl = {
    "net.core.netdev_max_backlog" = 5000;
    "net.core.rmem_max" = 16777216;
    "net.core.wmem_max" = 16777216;
  };

  services.adsb.tools.enable = true;
  services.adsb.adsbdb.enable = true;
  services.adsb.flightBoard.enable = s.board;
  services.adsb.assistant = {
    enable = s.assistant;
    inherit (s) collect;
    # Promote a versioned adapter here only after HF and GGUF evaluation passes.
    inherit (s) model;
  };
  services.adsb.skyfeedAssistant.enable = s.skyfeed && s.assistant;
  services.adsb.ai.mcp = {
    enable = true;
    actions = {
      enable = lib.mkDefault false;
      sudoUsers = ["adsb"];
    };
  };
  # Enable ML exporter so Grafana ADSB ML panels have live Prometheus data.
  services.adsb.ml.enable = s.ml;
  services.adsb.ai.enable = s.ai;
  services.adsb.ai.model = s.model;
  services.prometheus.enable = true;
  services.adsb.watchdog = {
    enable = s.watchdog;
    # Do not fail Colmena/nixos activation when SDR is unplugged or still
    # starting; warnings remain in the journal.
    failOnUnhealthy = false;
    checkIntervalSeconds = s.watchSeconds;
    minAircraftWarning = s.minAircraft;
    restartUnhealthy = s.restart;
  };
  services.adsb.wud = {
    enable = s.wud;
    port = 3001;
    declarative = {
      enable = true;
    };
    domain = "wud.adsb.local";
  };
  services.adsb.autogain = {
    enable = s.autogain && profile.rtl1090;
    intervalSeconds = s.interval;
    inherit (s) objective;
    initialGain = s.gain;
    candidateGains = ["15.7" "16.6" "19.7" "20.7" "22.9" "25.4" "28.0" "29.7" "32.8"];
    settleSamples = 2;
    measureSamples = 5;
    calibrationPasses = 2;
    maintenanceIntervalHours = 24;
    switchMarginPercent = 5;
    minMessages = 500;
  };
  services.adsb.backup = {
    enable = s.backup;
    inherit (s) schedule;
    retainDays = s.retain;
    includeGlobeHistory = s.history;
  };
  services.adsb.grafana = {
    enable = s.grafana;
    domain = "grafana.adsb.local";
    retentionDays = s.retention;
  };

  environment.etc."skyfeed/skyfeed.env" = lib.mkIf s.skyfeed {
    mode = "0640";
    user = "root";
    group = "skyfeed";
    text = ''
      SKYFEED_DOMESTIC_COUNTRY_ISO=US
      SKYFEED_ADSB_BASE_URL=http://127.0.0.1:8080/data
      SKYFEED_AIRCRAFT_PROVIDER_ORDER=readsb
      SKYFEED_AIRCRAFT_POLL=1s
      SKYFEED_METADATA_POLL=30s
      SKYFEED_ADSBDB_ENABLED=true
      SKYFEED_ADSBDB_ROUTE_ENABLED=false
      SKYFEED_ADSBDB_BASE_URL=https://api.adsbdb.com/v0
      SKYFEED_ADSBDB_TIMEOUT=2s
      SKYFEED_ADSBDB_WORKERS=2
      SKYFEED_ADSBDB_AIRCRAFT_TTL=336h
      SKYFEED_ADSBDB_ROUTE_TTL=8h
      SKYFEED_ADSBDB_NOT_FOUND_TTL=3h
      SKYFEED_ADSBDB_ERROR_TTL=30s
      SKYFEED_ADSBDB_STALE_TTL=24h
      SKYFEED_ADSBLOL_ENABLED=true
      SKYFEED_ADSBLOL_BASE_URL=https://api.adsb.lol
      SKYFEED_ADSBLOL_TIMEOUT=4s
      SKYFEED_PLANE_ALERT_ENABLED=true
      SKYFEED_PLANE_ALERT_TIMEOUT=30s
      SKYFEED_PLANE_ALERT_REFRESH=24h
      SKYFEED_DASHBOARD_INTERVAL=15s
      SKYFEED_LOG_LEVEL=info
      SKYFEED_LOG_FORMAT=json
      SKYFEED_TIMEZONE=UTC
    '';
  };

  services.skyfeed = {
    enable = s.skyfeed;
    environmentFile = "/etc/skyfeed/skyfeed.env";
    dataDir = "/var/lib/skyfeed";
    healthAddress = "127.0.0.1";
    healthPort = 9103;
    openFirewall = false;
    agentIngress.enable = false;
    migrateOnStart = true;
    configCheckOnStart = true;
  };

  systemd.services.skyfeed = lib.mkIf s.skyfeed {
    after = lib.mkAfter ["docker-ultrafeeder.service"];
    wants = lib.mkAfter ["docker-ultrafeeder.service"];
  };

  services.prometheus = {
    scrapeConfigs = lib.mkIf s.skyfeed (lib.mkAfter [
      {
        job_name = "skyfeed";
        metrics_path = "/metrics";
        static_configs = [
          {
            targets = ["127.0.0.1:9103"];
            labels.instance = config.networking.hostName;
          }
        ];
        scrape_interval = "15s";
        scrape_timeout = "3s";
      }
    ]);
    rules = lib.mkIf s.skyfeed (lib.mkAfter [
      (lib.generators.toYAML {} {
        groups = [
          {
            name = "skyfeed";
            rules = [
              {
                alert = "SkyFeedDown";
                expr = ''up{job="skyfeed"} == 0'';
                for = "5m";
                labels = {
                  severity = "warning";
                  service = "skyfeed";
                };
                annotations = {
                  summary = "SkyFeed is unavailable";
                  description = "Prometheus has been unable to scrape SkyFeed for five minutes";
                };
              }
            ];
          }
        ];
      })
    ]);
  };

  services.adsb.ntfy = {
    enable = true;
    baseUrl = "http://ntfy.adsb.local";
    extraOptions = [
      "--network=adsb"
      "--network-alias=ntfy"
    ];
    alerts = {
      enable = s.alerts;
      inherit (s) topic;
      checks.cpu.thresholdPercent = s.cpu;
      checks.disk.thresholdPercent = s.disk;
      checks.memory.thresholdPercent = s.memoryAlert;
      checks.battery.lowThresholdPercent = s.battery;
      checks.wudUpdates.enable = s.wud && s.updateAlerts;
      checks.backupFreshness.enable = s.backup;
      checks.wudUpdates.apiUrl = "http://127.0.0.1:3001/api/containers";
    };
  };

  services.adsb.dozzle = {
    enable = s.dozzle;
    extraOptions = ["--network=adsb"];
    ntfy = {
      enable = true;
      endpoint = "http://ntfy";
      inherit (s) topic;
      dispatcherName = "ntfy-adsb";
      rule.name = "Gain Updated";
      rule.containerExpression = ''name contains "ultrafeeder"'';
      rule.logExpression = ''message contains "tuner gain set to"'';
      rule.cooldownSeconds = 600;
    };
  };

  # Ensure Docker network exists before ntfy/dozzle start (shared `adsb` network).
  systemd.services.docker-ntfy = {
    after = ["docker-network-adsb.service"];
    requires = ["docker-network-adsb.service"];
  };
  systemd.services.docker-dozzle = lib.mkIf s.dozzle {
    after = ["docker-network-adsb.service"];
    requires = ["docker-network-adsb.service"];
  };

  # Example: OpenClaw gateway container (see modules/nixos/services/openclaw.nix)
  services.openclaw = {
    enable = false;
    port = 18789;
    # Persist OpenClaw data here
    dataDir = "/var/lib/openclaw";
    controlUi.allowedOrigins = [
      "http://openclaw.adsb.local"
      "https://openclaw.adsb.local"
    ];
    controlUi.allowInsecureAuth = false;
    controlUi.dangerouslyDisableDeviceAuth = false;
    trustedProxies = [
      "127.0.0.1"
      "::1"
    ];
    autoOnboard.enable = false;
    primaryAgent.timeoutSeconds = 420;
    profiles.ui.mode = "fast";
    profiles.deepAnalysis = {
      enable = true;
      agentId = "analysis";
      model = "ollama/qwen2.5:3b";
      fallbackModel = "ollama/qwen2.5:1.5b";
    };
  };

  # Local Ollama model server (used as an LLM backend for OpenClaw)
  services.adsb.ollama = {
    enable = s.ollama;
    port = 11434;
    storageDir = "/var/lib/ollama";

    # Models you want available on the local Ollama instance. Leave empty to rely
    # on autoRecommend or populate with provider-specific model IDs.
    models = [
      "qwen2.5:0.5b"
      "qwen2.5:3b"
      "qwen3:0.6b"
    ];

    # Try to pull listed models into the running container (optional but handy).
    inherit (s) autoPull;

    # Keep memory below total RAM to leave room for the OS and other services.
    resourceLimits = {
      memory = (toString s.memory) + "g";
      inherit (s) cpus;
      shmSize = "1g";
    };

    # Optional model hints for OpenClaw onboarding.
    autoRecommend = {
      enable = true;
      arch =
        if stationSystem == "aarch64-linux"
        then "aarch64"
        else "x86_64";
      ramGB = 16;
      pref = "small"; # small -> quantized/low-RAM models
    };

    # Other modules can use this conservative default.
    recommendedModel = "qwen2.5:0.5b";
    contextLength = 16384;
  };

  services.adsb.hardening = {
    enable = true;
    ssh.permitRootLogin = "prohibit-password";
    autoUpgrade.enable = false;
  };
  services.adsb.rtlSdr.enable = true;

  services.adsb.sudoers = {
    enable = true;
    dockerUsers = ["adsb"];
    wheelNeedsPassword = false;
  };

  services.adsb.ultrafeeder = {
    enable = true;
    backend = "docker";
    networkName = "adsb";
    readsb = {
      useSdr = profile.rtl1090;
      deviceType = "rtlsdr";
      rtlsdrDevice = s.sdr;
      # Numeric startup gain disables ultrafeeder's built-in controller; the
      # host GPS-aware controller owns all subsequent runtime changes.
      inherit (s) gain ppm;
      maxRangeNm = s.range;
      enableBiasTee = false;
    };

    # GPS (e.g. VK-172 USB dongle): enabled by default when fallback location exists.
    # Uses GPS when available; falls back to hardcoded lat/lon from secrets. Set
    # gpsd.enable = false to disable.
    gpsd = {
      enable = s.gps;
      minDistanceMeters = s.distance;
    };

    # tar1090: enable cool features (route API, heatmap, globe history traces, etc.)
    tar1090 = {
      enableTraces = true;
      globeHistoryDays = 7;
      siteName = s.name;
      # Optional: add Bing aerial layer (get key at https://www.bingmapsportal.com/)
      # bingMapsApiKey = "...";
      # Optional: NEXRAD weather opacity, DWD layers, etc.
      # configJsAppend = "nexradOpacity=0.2;";
    };

    # ADSBExchange feed: uses UUID from SOPS (feeds.adsbExchange.uuidFile in secrets.nix).
    feeds.adsbExchange.enable = s.adsbx;
    feeds.enableDefaults = false;
    feeds.adsbExchange.includeMlat = s.mlat_adsbx;
    feeds.aussiePort = s.aussiePort;
    feeds.networks = lib.mapAttrs (key: spec:
      {
        enable = s.${key};
      }
      // lib.optionalAttrs (spec ? mlatPort) {
        includeMlat = s."mlat_${key}";
      }) (removeAttrs profile.catalog.direct ["adsbx"]);

    ports = {
      web = 8080;
      readsbApi = 30152;
      beastOut = 30005;
    };

    sidecars = {
      enable = true;

      # Secret-backed sidecars are configured in secrets.nix.
      fr24.enable = s.fr24;
      piaware.enable = s.piaware;
      planefinder.enable = s.planefinder;
      airnavRadar.enable = s.airnavRadar;
      dump978 = {
        # Enable 978/UAT via the dedicated FlyCatcher_UAT receiver.
        enable = s.dump978;
        # The UAT/978 dongle is the FlyCatcher_UAT receiver.
        rtlsdrDevice = s.uatSerial;
        gain = s.uatGain;
        ppm = s.uatPpm;
      };

      # Community aggregator feeders (keys in secrets.nix).
      opensky.enable = s.opensky;
      radarbox.enable = s.radarbox;
      planewatch.enable = s.planewatch;
      adsbhub.enable = s.adsbhub;

      # Optional extras.
      planefence.enable = s.planefence;
      skystats.enable = s.skystats;
    };
  };

  services.adsb.caddyCrowdsec = {
    enable = true;
    siteAddress = "adsb.local";
    subdomainBaseDomain = "adsb.local";
    openFirewall = true;
    autoHttps = false;
  };

  # Use Podman as the OCI backend for containers on NixOS (recommended).
  # Use Docker as the OCI backend (you indicated Docker is used on this host).
  virtualisation.oci-containers.backend = "docker";
  virtualisation.docker.enable = true;

  # Publish adsb.local via mDNS so LAN clients can resolve it without extra DNS.
  services.adsb.mdns.enable = true;

  system.stateVersion = "26.05";
}
