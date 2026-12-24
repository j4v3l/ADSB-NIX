# Translate the dashboard's data-only station profile into typed NixOS options.
{
  lib,
  pkgs,
  ...
}: let
  profile = import ./profile.nix {inherit lib;};
  inherit (profile) catalog;
  s = profile.settings;
  valid = key: spec: let
    v = s.${key};
  in
    if spec.kind == "toggle"
    then builtins.isBool v
    else if spec.kind == "number"
    then builtins.isInt v && v >= spec.min && v <= spec.max
    else if spec ? choices
    then builtins.elem v spec.choices
    else builtins.isString v && builtins.match spec.pattern v != null;
  images = lib.filterAttrs (_: spec: spec ? repository) catalog.fields;
  community = builtins.pathExists ./community.json;
in {
  assertions = [
    {
      assertion = builtins.attrNames s == builtins.attrNames catalog.fields && lib.all lib.id (lib.mapAttrsToList valid catalog.fields);
      message = "station.json must match the station dashboard schema.";
    }
    {
      assertion = (!s.dump978 || !profile.rtl1090 || s.uatSerial != s.sdr) && (s.ollama || !(s.ai || s.assistant)) && (!s.collect || s.assistant);
      message = "Check the two receiver serials and the dependencies for Ollama, the assistant and collection.";
    }
    {
      assertion = !community || (builtins.pathExists ./hardware-configuration.nix && (builtins.fromJSON (builtins.readFile ./community.json)).platform == pkgs.stdenv.hostPlatform.system);
      message = "Install this machine's hardware-configuration.nix and select the matching architecture.";
    }
  ];
  services.adsb.images =
    {pullPolicy = s.pull;}
    // lib.mapAttrs' (key: spec:
      lib.nameValuePair (lib.removePrefix "image_" key)
      (spec.repository
        + (
          if lib.hasPrefix "sha256:" s.${key}
          then "@"
          else ":"
        )
        + s.${key}))
    images;
  services.adsb.aviation = {
    apps =
      lib.mapAttrs (key: app: {
        enable = s.${key};
        settings = lib.genAttrs app.settings (name: s.${name});
      })
      catalog.apps;
    network1090 = {
      enable = s.network1090;
      host = s.beastHost;
      port = s.beastPort;
    };
    inherit (s) sdreSkyStats;
  };
  services.adsb.dashboard = {
    enable = true;
    source = ../..;
    ageKeyFile = "/var/lib/sops-nix/age/keys.txt";
  };
  # A connected USB GPS can be inspected and used for one-time setup even
  # when the decoder is configured for a fixed site. Only dynamic positioning
  # needs the container-facing listener configured by ultrafeeder.
  services.adsb.gpsVk172.enable = true;
  services.gpsd = lib.mkIf (!s.gps) {
    enable = true;
    devices = ["/dev/gps0"];
    readonly = true;
    nowait = true;
    listenany = false;
  };
  systemd.services.gpsd.unitConfig.ConditionPathExists = lib.mkIf (!s.gps) "/dev/gps0";
  # readsb telemetry remains available even when Grafana is off.
  services.adsb.ultrafeeder.metrics.prometheus.enable = true;
  services.adsb.ultrafeeder.ports.prometheusReadsb = 9274;
}
