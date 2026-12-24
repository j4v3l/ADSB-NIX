# Force every adapter, including mutually exclusive radio front ends, without
# starting containers, opening devices, or registering with external networks.
{
  pkgs,
  station,
}: let
  inherit (pkgs) lib;
  catalog = builtins.fromJSON (builtins.readFile ../web/station-dashboard/src/lib/catalog.json);
  fixture = source:
    (station.extendModules {
      modules = [
        {
          services.adsb = {
            autogain.enable = lib.mkForce false;
            aviation = {
              apps =
                lib.mapAttrs (key: app: {
                  enable = lib.mkForce (!(app.source1090 or false) || key == source);
                  settings =
                    lib.optionalAttrs (key == "radarvirtuel") {radarvirtuelLabel = lib.mkForce "STATION1";}
                    // lib.optionalAttrs (key == "api2sbs") {apiProvider = lib.mkForce "ADSB.fi";}
                    // lib.optionalAttrs (app ? radio) {
                      "${key}Serial" = lib.mkForce (
                        if builtins.elem key ["airspy" "dumphfdl"]
                        then
                          (
                            if key == "airspy"
                            then "abcdef01"
                            else "abcdef02"
                          )
                        else "test-${key}"
                      );
                    }
                    // lib.optionalAttrs (key == "acarsbridge") {bridgeHost = lib.mkForce "messages.test";}
                    // lib.optionalAttrs (key == "hfdlobserver") {observerHost = lib.mkForce "receiver.test";}
                    // lib.optionalAttrs (key == "sdrplay") {sdrplayLicense = lib.mkForce true;};
                })
                catalog.apps;
              network1090.enable = lib.mkForce false;
              sdreSkyStats = lib.mkForce true;
            };
            ultrafeeder = {
              readsb.useSdr = lib.mkForce false;
              sidecars.planefence.enable = lib.mkForce true;
              sidecars.skystats.enable = lib.mkForce true;
              feeds = {
                aussiePort = lib.mkForce 30123;
                adsbExchange.enable = lib.mkForce true;
                adsbExchange.includeMlat = lib.mkForce true;
                networks = lib.mapAttrs (_: spec:
                  {
                    enable = lib.mkForce true;
                  }
                  // lib.optionalAttrs (spec ? mlatPort) {
                    includeMlat = lib.mkForce true;
                  }) (removeAttrs catalog.direct ["adsbx"]);
              };
            };
          };
        }
      ];
    }).config;
  system = fixture "airspy";
  containers = system.virtualisation.oci-containers.containers;
  script = system.systemd.services.adsb-ultrafeeder-config.script;
  hub = "https://view-acarshub.${system.services.adsb.aviation.applicationDomain}";
  checkApp = name: let
    service =
      if builtins.elem name ["sdrplay" "beast"]
      then (fixture name).virtualisation.oci-containers.containers.${name}
      else containers.${name};
  in
    builtins.deepSeq [service.environment service.volumes service.devices service.cmd service.extraOptions service.environmentFiles] (
      lib.hasPrefix "ghcr.io/sdr-enthusiasts/" service.image
      && lib.all (lib.hasPrefix "127.0.0.1:") service.ports
    );
in
  assert builtins.length (builtins.attrNames catalog.apps) == 23;
  assert lib.all checkApp (builtins.attrNames catalog.apps);
  assert builtins.length (builtins.attrNames catalog.direct) == 17;
  assert lib.all (network: lib.hasInfix "adsb,${network.host}," script) (builtins.attrValues catalog.direct);
  assert lib.hasInfix "aussieadsb.com,30123," script;
  assert lib.hasInfix "__UUID_skydex__" script && lib.hasInfix "__UUID_adsbx__" script;
  assert lib.hasInfix "adsb,airspy,30005,beast_in" script;
  assert !lib.hasInfix "api2sbs" script;
  assert system.services.caddy.virtualHosts ? ${hub};
  assert lib.hasInfix "forward_auth" system.services.caddy.virtualHosts.${hub}.extraConfig;
  assert containers.api2sbs.environment.SBS_SERVER == "tar1090";
  assert containers.api2sbs.environment.API_URL == "https://opendata.adsb.fi/api/v2/lat/{LAT}/lon/{LON}/dist/{DIST}";
  assert containers.api2sbs.environment.STATS_INTERVAL == "0";
  assert containers.api2sbs.environmentFiles == [system.sops.templates."adsb-api2sbs.env".path];
  assert !(containers.api2sbs.environment ? LOCATIONS);
  assert lib.hasInfix "station_position" system.systemd.services.docker-api2sbs.preStart;
  assert containers.acarshub.environment.ALLOW_REMOTE_UPDATES == "false";
  assert containers.acarsrouter.environment.AR_SEND_UDP_ACARS == "acarshub:5550";
  assert containers.xng.environment.XNG_FEED_AIRFRAMES == "false";
  assert containers.acarsrouter.environment.AR_RECV_ZMQ_XNG == "xng:45559";
  assert containers.xng.environment.XNG_ZMQ == "tcp://0.0.0.0:45559";
  assert containers.acarsbridge.cmd == ["/runtime/loader" "--library-path" "/runtime" "/acars-bridge"];
  assert containers.skystats.environment.DB_NAME == "skystats_sdre";
  assert containers.skystats-db.environment.POSTGRES_DB == "skystats";
  assert lib.hasInfix "prepare-skystats.sh" system.systemd.services.docker-skystats.preStart;
  assert containers.sdrmap.environment.SEND_SYSINFO == "false";
  assert containers.radarvirtuel.environment.RV_STATION_LABEL == "STATION1";
  assert lib.all (
    name:
      containers.${name}.log-driver
      == "none"
      && system.systemd.services."docker-${name}".serviceConfig.StandardOutput == "null"
      && system.systemd.services."docker-${name}".serviceConfig.StandardError == "null"
  ) ["api2sbs" "radar1090" "radarvirtuel"];
  assert lib.assertMsg (lib.all (check: check.assertion) system.assertions) (lib.concatMapStringsSep "\n" (check: check.message) (builtins.filter (check: !check.assertion) system.assertions));
    pkgs.runCommand "aviation-integrations" {} "touch $out"
