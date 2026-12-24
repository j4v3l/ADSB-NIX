# Station applications use the same identifiers, dependencies and defaults as the dashboard.
{
  config,
  lib,
  pkgs,
  ...
}: let
  catalog = builtins.fromJSON (builtins.readFile ../../../web/station-dashboard/src/lib/catalog.json);
  cfg = config.services.adsb.aviation;
  u = config.services.adsb.ultrafeeder;
  sc = u.sidecars;
  images = config.services.adsb.images;
  makeSetting = name: let
    field = catalog.fields.${name};
  in
    lib.mkOption {
      description = field.label;
      inherit (field) default;
      type = with lib.types;
        if field.kind == "toggle"
        then bool
        else if field.kind == "number"
        then ints.between field.min field.max
        else if field ? choices
        then enum field.choices
        else strMatching field.pattern;
    };
  appOptions = key: spec:
    {
      enable = lib.mkEnableOption spec.label;
      settings = lib.genAttrs spec.settings makeSetting;
      environmentFiles = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        description = "Runtime environment files, including SOPS credentials.";
      };
      environment = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = {};
        description = "Advanced non-secret environment overrides from trusted Nix configuration.";
      };
    }
    // lib.optionalAttrs (builtins.elem key ["hfdlobserver" "sdrreceiver" "xng" "airband"]) {
      profileFile = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "/[^:,\r\n]+");
        default = null;
        description = "Optional absolute path to a native configuration file supplied by the operator.";
      };
    };
  enabled = lib.filterAttrs (name: _: cfg.apps.${name}.enable) catalog.apps;
  active = enabled != {} || cfg.network1090.enable;
  sources = builtins.attrNames (lib.filterAttrs (_: spec: spec.source1090 or false) enabled);
  radios = lib.filterAttrs (_: spec: spec ? radio) enabled;
  serial = key: cfg.apps.${key}.settings."${key}Serial";
  baseRadios =
    lib.optional u.readsb.useSdr u.readsb.rtlsdrDevice
    ++ lib.optional (sc.enable && sc.dump978.enable && sc.dump978.deviceType == "rtlsdr") sc.dump978.rtlsdrDevice;
  claims = map serial (builtins.attrNames radios) ++ baseRadios;
  needsSerial = lib.any (app: app.radio == "rtl") (builtins.attrValues radios);
  dependencies = name: spec:
    spec.requires
    ++ lib.optional (spec ? when && cfg.apps.${name}.settings.${spec.when.field} == spec.when.value) spec.when.requires;
  network =
    if u.networkName == null
    then "adsb"
    else u.networkName;
  webApps = lib.filterAttrs (_: spec: spec ? web) enabled;
  appDomain = cfg.applicationDomain;
  privateWeb =
    webApps
    != {}
    && (config.services.adsb.dashboard.enable or false)
    && (config.services.adsb.caddyCrowdsec.enable or false);
  networkUnit = "docker-network-${lib.replaceStrings ["/" " " ":" "."] ["-" "-" "-" "-"] network}.service";
  station = u.containerName;
  state = "/var/lib/adsb/aviation";
  adapters = import ./containers.nix {
    inherit pkgs lib cfg enabled station state;
    uatEnabled = sc.enable && sc.dump978.enable;
  };
  radioSetup = import ./radio.nix {inherit pkgs lib catalog serial;};
  # These images print credentials, contributor details or the exact query
  # location. Suppress both the Docker logger and attached streams.
  privateLogs = name: builtins.elem name ["api2sbs" "radar1090" "radarvirtuel"];
  container = name: spec: let
    app = cfg.apps.${name};
    adapter = adapters.${name};
    usb = spec ? radio && spec.radio != "beast";
    web = lib.optional (spec ? web) "127.0.0.1:${toString spec.web.listen}:${toString spec.web.port}";
  in
    {
      image = images.${name};
      pull = images.pullPolicy;
      environment = {TZ = u.timezone;} // (adapter.environment or {}) // app.environment;
      inherit (app) environmentFiles;
      cmd = adapter.cmd or [];
      ports = web ++ (adapter.ports or []);
      volumes = (adapter.volumes or []) ++ lib.optional usb "/dev/adsb-radios/${name}:/dev/bus/usb:rw";
      devices = lib.optional (name == "beast") "/dev/adsb-beast-${serial name}:/dev/beast";
      dependsOn = dependencies name spec;
      extraOptions =
        [
          "--network=${network}"
          "--tmpfs=/tmp:exec,size=128M"
        ]
        ++ lib.optionals (!(builtins.elem name ["sdrreceiver" "jaero" "acarsbridge"])) [
          "--tmpfs=/run:exec,size=128M"
          "--tmpfs=/var/log:size=32M"
        ]
        ++ lib.optionals usb ["--device-cgroup-rule=c 189:* rw" "--cap-drop=MKNOD"]
        ++ (adapter.extraOptions or []);
      labels."wud.watch.digest" = "true";
    }
    // lib.optionalAttrs (privateLogs name) {log-driver = "none";};
  appChecks = name: spec: let
    app = cfg.apps.${name};
    needs = builtins.filter (key:
      !(
        if key == "planefence"
        then sc.enable && sc.planefence.enable
        else enabled ? ${key}
      )) (dependencies name spec);
  in [
    {
      assertion = needs == [];
      message = "${spec.label} needs ${lib.concatStringsSep ", " needs}.";
    }
    {
      assertion = !images.requireDigests || builtins.match ".+@sha256:[0-9a-f]{64}" images.${name} != null;
      message = "Pin the enabled ${spec.label} image by digest.";
    }
    {
      assertion = name != "api2sbs" || app.settings.apiProvider != "ADSB.fi" || app.environmentFiles != [];
      message = "Supply the station latitude and longitude for ADSB.fi via a runtime environment file.";
    }
    {
      assertion = spec.secrets == [] || app.environmentFiles != [];
      message = "Provide credentials for ${spec.label} via a runtime environment file.";
    }
    {
      assertion = lib.all (k: app.settings.${k} != "unassigned" || (k == "observerHost" && app.profileFile != null)) spec.settings;
      message = "Select the receiver or network source for ${spec.label}.";
    }
  ];
in {
  options.services.adsb.aviation = {
    applicationDomain = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9][a-z0-9.-]*[a-z0-9]";
      default = let
        base = config.services.adsb.caddyCrowdsec.subdomainBaseDomain or null;
      in
        if base == null
        then "adsb.local"
        else base;
      description = "DNS suffix for private HTTPS application hosts.";
    };
    apps = lib.mapAttrs appOptions catalog.apps;
    sdreSkyStats = makeSetting "sdreSkyStats";
    network1090 = {
      enable = makeSetting "network1090";
      host = makeSetting "beastHost";
      port = makeSetting "beastPort";
    };
  };
  config = lib.mkMerge [
    # A network-only 1090 source can coexist with separate RTL decoders.
    (lib.mkIf (needsSerial || (sc.enable && sc.dump978.enable && sc.dump978.deviceType == "rtlsdr")) {
      services.adsb.rtlSdr.enable = lib.mkDefault true;
    })
    (lib.mkIf active {
      assertions =
        [
          {
            assertion = u.enable && u.backend == "docker" && u.networkName != null;
            message = "Aviation applications require Ultrafeeder on the shared Docker network.";
          }
          {
            assertion = builtins.length sources + lib.count lib.id [cfg.network1090.enable u.readsb.useSdr] <= 1;
            message = "Only one local receiver or network source can own 1090 MHz.";
          }
          {
            assertion = !cfg.network1090.enable || cfg.network1090.host != "unassigned";
            message = "Set the remote Beast host.";
          }
          {
            assertion = builtins.length claims == builtins.length (lib.unique claims);
            message = "Each decoder must have its own receiver.";
          }
          {
            assertion = !(enabled ? sdrplay) || cfg.apps.sdrplay.settings.sdrplayLicense;
            message = "Review and accept the SDRplay API licence to enable SDRplay.";
          }
          {
            assertion = !needsSerial || lib.all (v: v != null && builtins.match "0|[1-9][0-9]?" v == null) baseRadios;
            message = "Choose RTL-SDR serials before adding another USB decoder.";
          }
        ]
        ++ lib.concatLists (lib.mapAttrsToList appChecks enabled);
      services.adsb.ultrafeeder.extraConfigEntries =
        map (key: "adsb,${key},30005,beast_in") sources
        ++ lib.optional cfg.network1090.enable "adsb,${cfg.network1090.host},${toString cfg.network1090.port},beast_in"
        ++ lib.optional (enabled ? radarvirtuel && cfg.apps.radarvirtuel.settings.radarvirtuelMlat) "mlathub,radarvirtuel,30105,beast_in";
      virtualisation.oci-containers.containers = lib.mapAttrs container enabled;
      systemd.services = lib.mapAttrs' (name: spec:
        lib.nameValuePair "docker-${name}" ({
            requires = [networkUnit];
            after = [networkUnit];
            serviceConfig = lib.optionalAttrs (privateLogs name) {
              StandardOutput = "null";
              StandardError = "null";
            };
          }
          // lib.optionalAttrs (spec ? radio && spec.radio != "beast") {
            preStart = radioSetup name spec.radio;
          }))
      enabled;
      systemd.tmpfiles.rules = lib.concatMap (
        name:
          map (dir: "d ${state}/${dir} 0750 root root -") (adapters.${name}.directories or [])
      ) (builtins.attrNames enabled);
    })
    (lib.mkIf privateWeb {
      systemd.services.adsb-dashboard.environment = {
        DASHBOARD_PRIVATE_APPS = lib.concatStringsSep "," (builtins.attrNames webApps);
        DASHBOARD_PRIVATE_DOMAIN = appDomain;
      };
      services.caddy.virtualHosts = import ../networking/aviation-proxy.nix {
        inherit lib;
        domain = appDomain;
        apps = webApps;
      };
    })
    (lib.mkIf (privateWeb && config.services.avahi.enable && config.services.avahi.publish.enable && config.services.avahi.publish.userServices && lib.hasSuffix ".local" appDomain) {
      systemd.services.adsb-application-names = {
        description = "Publish private aviation application names on the local network";
        wants = ["avahi-daemon.service"];
        after = ["avahi-daemon.service"];
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          ExecStart =
            "${pkgs.go-avahi-cname}/bin/go-avahi-cname cname "
            + lib.concatMapStringsSep " " (name: "view-${name}.${appDomain}.") (builtins.attrNames webApps);
          DynamicUser = true;
          Restart = "on-failure";
          RestartSec = 5;
        };
      };
    })
    (lib.mkIf (enabled ? beast) {
      services.udev.extraRules = ''
        SUBSYSTEM=="tty", ATTRS{idVendor}=="0403", ATTRS{serial}=="${serial "beast"}", SYMLINK+="adsb-beast-${serial "beast"}"
      '';
    })
    (lib.mkIf (enabled ? telegraf && config.services.prometheus.enable) {
      services.prometheus.scrapeConfigs = [
        {
          job_name = "aviation-telegraf";
          static_configs = [{targets = ["127.0.0.1:19273"];}];
        }
      ];
    })
  ];
}
