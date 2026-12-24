# Local management console and restricted deployment worker.
# Option: services.adsb.dashboard
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.dashboard;
  web = pkgs.callPackage ../../../pkgs/station-dashboard.nix {};
  worker = ../../../dashboard;
  python = "${pkgs.python3}/bin/python3";
  account = "adsb-dashboard";
  inherit (cfg) source;
  # Follow the receiver selected by the NixOS configuration. This module can
  # also be imported on its own with an existing local readsb installation.
  ports = config.services.adsb.ultrafeeder.ports or {};
  native = (config.services.adsb.readsb.enable or false) && !(config.services.adsb.ultrafeeder.enable or false);
  port = value:
    if value == null
    then "0"
    else toString value;
  receiverUnit =
    if native
    then "readsb"
    else "docker-ultrafeeder";
  receiverEnv =
    {
      ADSB_RECEIVER_UNIT = receiverUnit;
      ADSB_READSB_PORT = port (ports.readsbApi or 30152);
      ADSB_RECEIVER_PORT = port (ports.web or 8080);
      ADSB_METRICS_PORT =
        if native
        then "0"
        else port (ports.prometheusReadsb or 9274);
    }
    // lib.optionalAttrs native {
      ADSB_READSB_DIR = config.services.adsb.readsb.dataDir;
      ADSB_FRAME_SECONDS = toString config.services.adsb.readsb.writeJsonEvery;
    };
  # Never copy the entire workstation directory. Only the flake inputs needed
  # for a rebuild may be present in the trusted source.
  trusted = lib.cleanSourceWith {
    src = source;
    filter = path: type: let
      rel = lib.removePrefix ((toString source) + "/") (toString path);
      top = builtins.head (lib.splitString "/" rel);
    in
      type
      != "symlink"
      && !(builtins.elem (baseNameOf path) ["node_modules" ".svelte-kit" "dist" "build" "test-results" "playwright-report" ".venv" "work" "__pycache__"])
      && !(lib.hasPrefix "._" (baseNameOf path))
      && (builtins.elem top ["flake.nix" "flake.lock" ".sops.yaml" "modules" "pkgs" "web" "ml" "training" "monitoring" "grafana" "autogain" "dashboard" "homes" "colmena" "tests"]
        || builtins.elem rel ["hosts" "hosts/adsb-station" "secrets" "secrets/adsb-station.yaml" "hosts/adsb-station/station.json" "hosts/adsb-station/community.json"]
        || (lib.hasPrefix "hosts/adsb-station/" rel && lib.hasSuffix ".nix" rel));
  };
  revision = builtins.hashString "sha256" (builtins.hashFile "sha256" (source + "/hosts/adsb-station/station.json") + builtins.hashFile "sha256" (source + "/secrets/adsb-station.yaml"));
  profile = builtins.fromJSON (builtins.readFile (source + "/hosts/adsb-station/station.json"));
  parent = profile.parent or revision;
  pair = pkgs.writeShellApplication {
    name = "adsb-dashboard-pair";
    text = ''
      exec ${pkgs.util-linux}/bin/runuser -u adsb-dashboard -- ${python} ${worker}/pair.py /var/lib/adsb-dashboard
    '';
  };
  readerSocket = name: {
    wantedBy = ["sockets.target"];
    socketConfig = {
      ListenStream = "/run/adsb-dashboard-${name}.sock";
      SocketUser = account;
      SocketMode = "0600";
      Accept = true;
      MaxConnections = 4;
    };
  };
  reader = name: {
    serviceConfig = {
      ExecStart = "${python} -B ${worker}/${name}.py";
      StandardInput = "socket";
      StandardOutput = "socket";
      DynamicUser = true;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateDevices = true;
      PrivateTmp = true;
      CapabilityBoundingSet = "";
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET"];
      IPAddressDeny = "any";
      IPAddressAllow = "localhost";
    };
  };
  workerCmd = "${python} -B ${worker}/worker.py";
  env = {
    SOPS_AGE_KEY_FILE = cfg.ageKeyFile;
    ADSB_RECEIVER_UNIT = receiverUnit;
    ADSB_SKYSTATS_PORT = port (config.services.adsb.ultrafeeder.sidecars.skystats.listenPort or 5173);
    ADSB_JOB_EVENT = "/run/adsb-dashboard-events/deployment";
    STATION_ARCH = pkgs.stdenv.hostPlatform.system;
    PYTHONDONTWRITEBYTECODE = "1";
  };
in {
  options.services.adsb.dashboard = {
    enable = lib.mkEnableOption "ADS-B station administration console";
    source = lib.mkOption {
      type = lib.types.path;
      description = "Trusted ADSB-NIX flake root for rebuilding this station.";
    };
    ageKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/sops-nix/age/keys.txt";
      description = "Root-only age identity used by the station worker.";
    };
  };
  config = lib.mkIf cfg.enable {
    users.groups.${account} = {};
    users.users.${account} = {
      isSystemUser = true;
      group = account;
    };
    environment.systemPackages = [pair];
    environment.etc."adsb-dashboard/source".source = trusted;
    environment.etc."adsb-dashboard/revision".text = revision;
    systemd.tmpfiles.rules = [
      "d /var/lib/adsb-deploy 0700 root root -"
      "d /var/lib/adsb-dashboard 0700 adsb-dashboard adsb-dashboard -"
      "d /run/adsb-dashboard-events 0750 root adsb-dashboard -"
    ];
    system.preSwitchChecks.adsb-dashboard = ''
      file=/var/lib/adsb-deploy/confirmed
      if [ -s "$file" ] && ${pkgs.gnugrep}/bin/grep -Fxq -f "$file" /etc/adsb-dashboard/revision 2>/dev/null; then
        read -r current < "$file"
        if [ "$current" != "${revision}" ] && [ "$current" != ${lib.escapeShellArg parent} ] &&
           ! ${pkgs.gnugrep}/bin/grep -Fxq "$1" /run/adsb-dashboard-allowed 2>/dev/null; then
          echo "Station changes conflict. Import the latest dashboard export before deploying." >&2
          exit 1
        fi
      fi
    '';
    systemd.sockets.adsb-dashboard = {
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenStream = "/run/adsb-dashboard.sock";
        SocketUser = "caddy";
        SocketMode = "0600";
      };
    };
    systemd.services.adsb-dashboard = {
      requires = ["adsb-dashboard.socket" "adsb-dashboard-radar.socket" "adsb-dashboard-gps.socket" "adsb-dashboard-adsbfi.socket"];
      after = ["adsb-dashboard.socket" "adsb-dashboard-radar.socket" "adsb-dashboard-gps.socket" "adsb-dashboard-adsbfi.socket"];
      environment = {
        DASHBOARD_MODE = "live";
        ORIGIN = "https://adsb.local";
        BODY_SIZE_LIMIT = "64K";
      };
      serviceConfig = {
        ExecStart = "${pkgs.nodejs}/bin/node ${web}/build";
        User = account;
        Group = account;
        StateDirectory = account;
        StateDirectoryMode = "0700";
        UMask = "0077";
        Restart = "on-failure";
        ProtectSystem = "strict";
        ProtectHome = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        RestrictAddressFamilies = ["AF_UNIX"];
        CapabilityBoundingSet = "";
      };
    };
    # The web server stays AF_UNIX-only. Each source has one socket-activated
    # reader shared across tabs, which stops after the last subscriber leaves.
    systemd.sockets.adsb-dashboard-radar = readerSocket "radar";
    systemd.services."adsb-dashboard-radar@" =
      reader "radar"
      // {
        description = "Read local readsb tracks for the station dashboard";
        environment = receiverEnv;
      };
    systemd.sockets.adsb-dashboard-gps = readerSocket "gps";
    systemd.services."adsb-dashboard-gps@" =
      reader "gps"
      // {
        description = "Watch local GPSD for the station dashboard";
        environment.ADSB_GPSD_PORT = toString config.services.gpsd.port;
      };
    # Each opt-in request gets a fresh copy of just the two SOPS credentials.
    # Neither the web process nor the local readsb reader needs internet access.
    systemd.sockets.adsb-dashboard-adsbfi = {
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenStream = "/run/adsb-dashboard-adsbfi.sock";
        SocketUser = account;
        SocketMode = "0600";
        Accept = true;
        MaxConnections = 1;
      };
    };
    systemd.services."adsb-dashboard-adsbfi@" = {
      description = "Read nearby ADSB.fi aircraft for the station dashboard";
      environment.SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
      serviceConfig = {
        ExecStart = "${python} -B ${worker}/opendata.py";
        LoadCredential = [
          "adsb_location_latitude:/run/secrets/adsb_location_latitude"
          "adsb_location_longitude:/run/secrets/adsb_location_longitude"
        ];
        StandardInput = "socket";
        StandardOutput = "socket";
        DynamicUser = true;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateDevices = true;
        PrivateTmp = true;
        CapabilityBoundingSet = "";
        RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
        MemoryMax = "128M";
        RuntimeMaxSec = 10;
      };
    };
    systemd.sockets.adsb-dashboard-worker = {
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenStream = "/run/adsb-dashboard-worker/submit.sock";
        SocketUser = account;
        SocketMode = "0600";
        Accept = true;
      };
    };
    systemd.services."adsb-dashboard-worker@" = {
      environment = env // receiverEnv;
      path = with pkgs; [sops age systemd docker];
      serviceConfig = {
        ExecStart = "${workerCmd} request";
        StandardInput = "socket";
        StandardOutput = "socket";
        UMask = "0077";
        RuntimeMaxSec = 65;
      };
    };
    systemd.services.adsb-dashboard-apply = {
      environment = env // receiverEnv;
      path = with pkgs; [config.nix.package config.system.build.nixos-rebuild docker sops age systemd coreutils];
      restartIfChanged = false;
      stopIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${workerCmd} execute";
        TimeoutStartSec = "45min";
        UMask = "0077";
      };
    };
    systemd.services.adsb-dashboard-recover = {
      restartIfChanged = false;
      stopIfChanged = false;
      environment = env;
      path = with pkgs; [config.nix.package config.system.build.nixos-rebuild docker sops age systemd coreutils];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${workerCmd} recover";
        TimeoutStartSec = "6min";
        UMask = "0077";
      };
    };
    systemd.timers.adsb-dashboard-recover = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "15s";
        OnUnitInactiveSec = "5s";
        AccuracySec = "1s";
      };
    };
  };
}
