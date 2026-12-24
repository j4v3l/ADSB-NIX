# Centralized container image references and pull policy.
#
# Lets operators pin images (by tag or digest) in one place and
# optionally enforce digest usage for reproducibility.
#
# Option: services.adsb.images
{
  config,
  options,
  lib,
  ...
}: {
  options.services.adsb.images = let
    catalog = builtins.fromJSON (builtins.readFile ../../../web/station-dashboard/src/lib/catalog.json);
    image = key: let
      spec = catalog.fields."image_${key}";
    in
      lib.mkOption {
        type = lib.types.str;
        default = "${spec.repository}@${spec.default}";
        description = "${spec.label} container image, shared with the dashboard.";
      };
  in
    lib.genAttrs (builtins.attrNames catalog.apps ++ ["sdreSkyStats"]) image
    // {
      pullPolicy = lib.mkOption {
        type = with lib.types;
          enum [
            "always"
            "missing"
            "never"
          ];
        default = "always";
        description = "Global pull policy for ADS-B containers (mapped to virtualisation.oci-containers pull).";
      };

      requireDigests = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Require all enabled ADS-B container images to be pinned by digest (repo@sha256:...).";
      };

      ultrafeeder = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-adsb-ultrafeeder:latest";
        description = "Ultrafeeder container image reference.";
      };

      fr24 = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-flightradar24:latest";
        description = "Flightradar24 sidecar image reference.";
      };

      piaware = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-piaware:latest";
        description = "Piaware sidecar image reference.";
      };

      planefinder = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-planefinder:latest";
        description = "PlaneFinder sidecar image reference.";
      };

      airnavRadar = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-airnavradar:latest";
        description = "AirNav Radar sidecar image reference.";
      };

      planefence = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-planefence:latest";
        description = "Planefence sidecar image reference.";
      };

      skystats = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/tomcarman/skystats:latest";
        description = "Skystats app image reference.";
      };

      skystatsDb = lib.mkOption {
        type = with lib.types; str;
        default = "postgres:17";
        description = "Skystats PostgreSQL image reference.";
      };

      dump978 = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-dump978:latest";
        description = "dump978 sidecar image reference.";
      };

      opensky = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-opensky-network:latest";
        description = "OpenSky sidecar image reference.";
      };

      radarbox = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-radarbox:latest";
        description = "RadarBox sidecar image reference.";
      };

      planewatch = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/plane-watch/docker-plane-watch:latest";
        description = "Plane.watch sidecar image reference.";
      };

      adsbhub = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/sdr-enthusiasts/docker-adsbhub:latest";
        description = "ADSBHub sidecar image reference.";
      };

      dozzle = lib.mkOption {
        type = with lib.types; str;
        default = "amir20/dozzle:latest";
        description = "Dozzle container image reference.";
      };

      wud = lib.mkOption {
        type = with lib.types; str;
        default = "getwud/wud:latest";
        description = "WUD container image reference.";
      };

      ntfy = lib.mkOption {
        type = with lib.types; str;
        default = "binwiederhier/ntfy:latest";
        description = "ntfy notification server image reference.";
      };

      openclaw = lib.mkOption {
        type = with lib.types; str;
        default = "ghcr.io/openclaw/openclaw:latest";
        description = "OpenClaw gateway container image reference.";
      };

      ollama = lib.mkOption {
        type = with lib.types; str;
        default = "ollama/ollama:latest";
        description = "Ollama container image reference.";
      };
    };

  config = let
    cfg = config.services.adsb.images;
    hasUltrafeeder = lib.hasAttrByPath ["services" "adsb" "ultrafeeder"] config;
    hasSidecars = lib.hasAttrByPath ["services" "adsb" "ultrafeeder" "sidecars"] config;
    uCfg = lib.attrByPath ["services" "adsb" "ultrafeeder"] {} config;
    sidecarsCfg = lib.attrByPath ["sidecars"] {} uCfg;
    dozzleCfg = lib.attrByPath ["services" "adsb" "dozzle"] {} config;
    wudCfg = lib.attrByPath ["services" "adsb" "wud"] {} config;
    ntfyCfg = lib.attrByPath ["services" "adsb" "ntfy"] {} config;
    ollamaCfg = lib.attrByPath ["services" "adsb" "ollama"] {} config;
    # Note: avoid resolving `services.openclaw` at top-level to prevent
    # module-evaluation recursion when `openclaw` reads `services.adsb.images`.
    hasOllama = lib.hasAttrByPath ["services" "adsb" "ollama"] config;

    isDigest = image: lib.hasInfix "@sha256:" image;
    mkDigestAssertion = name: image: {
      assertion = (!cfg.requireDigests) || isDigest image;
      message = "services.adsb.images.requireDigests is true, but ${name} image is not pinned by digest: ${image}";
    };

    optionalAssertion = condition: name: image: lib.optional condition (mkDigestAssertion name image);
  in
    lib.mkMerge [
      (lib.mkIf hasUltrafeeder {
        services.adsb.ultrafeeder.image = lib.mkDefault cfg.ultrafeeder;
      })
      (lib.optionalAttrs (options ? services.openclaw.image) (lib.mkIf config.services.openclaw.enable {
        services.openclaw.image = lib.mkDefault cfg.openclaw;
        virtualisation.oci-containers.containers.openclaw.pull = lib.mkDefault cfg.pullPolicy;
      }))
      (lib.optionalAttrs (options ? services.adsb.ollama.image) {
        services.adsb.ollama.image = lib.mkDefault cfg.ollama;
      })
      (lib.mkIf hasSidecars {
        services.adsb.ultrafeeder.sidecars.dump978.image = lib.mkDefault cfg.dump978;
      })
      {
        assertions = lib.flatten (
          lib.optional hasUltrafeeder (optionalAssertion (uCfg.enable or false) "ultrafeeder" (uCfg.image or cfg.ultrafeeder))
          ++ lib.optionals hasSidecars [
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.fr24.enable or false)) "fr24" cfg.fr24)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.piaware.enable or false)) "piaware" cfg.piaware)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.planefinder.enable or false)) "planefinder" cfg.planefinder)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.airnavRadar.enable or false)) "airnavRadar" cfg.airnavRadar)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.planefence.enable or false)) "planefence" cfg.planefence)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.skystats.enable or false)) "skystats" (
              if config.services.adsb.aviation.sdreSkyStats or false
              then cfg.sdreSkyStats
              else cfg.skystats
            ))
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.skystats.enable or false)) "skystatsDb" cfg.skystatsDb)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.dump978.enable or false)) "dump978" cfg.dump978)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.opensky.enable or false)) "opensky" cfg.opensky)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.radarbox.enable or false)) "radarbox" cfg.radarbox)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.planewatch.enable or false)) "planewatch" cfg.planewatch)
            (optionalAssertion ((sidecarsCfg.enable or false) && (sidecarsCfg.adsbhub.enable or false)) "adsbhub" cfg.adsbhub)
          ]
          ++ [
            (optionalAssertion (dozzleCfg.enable or false) "dozzle" cfg.dozzle)
            (optionalAssertion (wudCfg.enable or false) "wud" cfg.wud)
            (optionalAssertion (ntfyCfg.enable or false) "ntfy" cfg.ntfy)
            (optionalAssertion ((lib.hasAttrByPath ["services" "openclaw"] config) && ((lib.attrByPath ["services" "openclaw"] {} config).enable or false)) "openclaw" ((lib.attrByPath ["services" "openclaw"] {} config).image or cfg.openclaw))
            (optionalAssertion (hasOllama && (ollamaCfg.enable or false)) "ollama" (ollamaCfg.image or cfg.ollama))
          ]
        );
      }
    ];
}
