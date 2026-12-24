# SOPS secret wiring for adsb-station.
#
# Decrypts secrets/adsb-station.yaml using age and injects feeder keys,
# location data and passwords into per-service environment files that
# are bind-mounted into the corresponding OCI containers.
{
  config,
  lib,
  pkgs,
  ...
}: let
  sc = config.services.adsb.ultrafeeder.sidecars;
  skyfeed = config.services.skyfeed.enable;
  avi = config.services.adsb.aviation.apps;
  p = config.sops.placeholder;
  station = ''
    LAT=${p.adsb_location_latitude}
    LON=${p.adsb_location_longitude}
  '';
  credentials = {
    radarvirtuel = ''
      ${station}ALT_M=${p.adsb_location_altitude_meters}
      RV_CONTRIB_NAME=${p.adsb_rv_name}
      RV_CONTRIB_EMAIL=${p.adsb_rv_email}
    '';
    radar1090 =
      ''
        RADAR1090_KEY=${p.adsb_radar1090_key}
      ''
      + lib.optionalString avi.radar1090.settings.radar1090Secure ''
        HMAC_KEY=${p.adsb_radar1090_hmac}
      '';
    sdrmap = ''
      ${station}ALT=${p.adsb_location_altitude_meters}
      SMUSERNAME=${p.adsb_sdrmap_user}
      SMPASSWORD=${p.adsb_sdrmap_password}
    '';
    api2sbs = ''
      LOCATIONS=${p.adsb_location_latitude},${p.adsb_location_longitude},${toString avi.api2sbs.settings.apiRadius}
    '';
    vrs = "VRS_ADMIN_PASSWORD=${p.adsb_vrs_password}";
    airband = "ICECAST_ADMIN_PASSWORD=${p.adsb_icecast_password}";
    sdrreceiver = "VNC_PASSWORD=${p.adsb_sdrx_password}";
    jaero = "VNC_PASSWORD=${p.adsb_jaero_password}";
    telegraf = station;
    tar1090 = ''
      READSB_LAT=${p.adsb_location_latitude}
      READSB_LON=${p.adsb_location_longitude}
    '';
  };
  inherit (import ./profile.nix {inherit lib;}) catalog;
  appSecrets =
    lib.concatLists (lib.mapAttrsToList (
        key: app:
          lib.optionals avi.${key}.enable app.secrets
      )
      catalog.apps)
    ++ lib.optional (avi.radar1090.enable && avi.radar1090.settings.radar1090Secure) "adsb_radar1090_hmac";
  skydex = config.services.adsb.ultrafeeder.feeds.networks.skydex.enable;
in {
  sops = {
    defaultSopsFile = ../../secrets/adsb-station.yaml;
    defaultSopsFormat = "yaml";

    age.keyFile = lib.mkDefault "/var/lib/sops-nix/age/keys.txt";

    secrets =
      {
        adsb_location_latitude = {};
        adsb_location_longitude = {};
        adsb_location_altitude_meters = {};
        adsb_ultrafeeder_uuid.restartUnits = lib.optional config.services.adsb.ultrafeeder.feeds.adsbExchange.enable "adsb-ultrafeeder-config.service";
        adsb_fr24_key = lib.mkIf sc.fr24.enable {};
        adsb_piaware_feeder_id = lib.mkIf sc.piaware.enable {};
        adsb_planefinder_share_code = lib.mkIf sc.planefinder.enable {};
        adsb_airnav_sharing_key = lib.mkIf sc.airnavRadar.enable {};
        adsb_skystats_db_password = lib.mkIf sc.skystats.enable {};
        adsb_influxdb_token = {};
        discord_token = lib.mkIf skyfeed {
          owner = "root";
          group = "root";
          mode = "0400";
          restartUnits = ["skyfeed.service"];
        };
      }
      // lib.genAttrs appSecrets (_: {})
      // lib.optionalAttrs skydex {
        adsb_skydex_uuid.restartUnits = ["adsb-ultrafeeder-config.service" "docker-ultrafeeder.service"];
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.opensky.enable {
        adsb_opensky_username = {};
        adsb_opensky_serial = {};
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.radarbox.enable {
        adsb_radarbox_sharing_key = {};
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.planewatch.enable {
        adsb_planewatch_api_key = {};
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.adsbhub.enable {
        adsb_adsbhub_client_key = {};
      };

    templates =
      {
        "adsb-ultrafeeder.env" = {
          restartUnits = ["docker-ultrafeeder.service"];
          content = ''
            READSB_LAT=${config.sops.placeholder.adsb_location_latitude}
            READSB_LON=${config.sops.placeholder.adsb_location_longitude}
            READSB_ALT=${config.sops.placeholder.adsb_location_altitude_meters}m
            UUID=${config.sops.placeholder.adsb_ultrafeeder_uuid}
            INFLUXDBV2_TOKEN=${config.sops.placeholder.adsb_influxdb_token}
            TAR1090_DEFAULTCENTERLAT=${config.sops.placeholder.adsb_location_latitude}
            TAR1090_DEFAULTCENTERLON=${config.sops.placeholder.adsb_location_longitude}
            TAR1090_DEFAULTZOOMLVL=8
          '';
        };

        "adsb-fr24.env" = lib.mkIf sc.fr24.enable {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.fr24.enable ["docker-fr24feed.service"];
          content = ''
            FR24KEY=${config.sops.placeholder.adsb_fr24_key}
          '';
        };

        "adsb-piaware.env" = lib.mkIf sc.piaware.enable {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.piaware.enable ["docker-piaware.service"];
          content = ''
            FEEDER_ID=${config.sops.placeholder.adsb_piaware_feeder_id}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LONG=${config.sops.placeholder.adsb_location_longitude}
            ALT=${config.sops.placeholder.adsb_location_altitude_meters}
          '';
        };

        "adsb-planefinder.env" = lib.mkIf sc.planefinder.enable {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.planefinder.enable ["docker-planefinder.service"];
          content = ''
            SHARECODE=${config.sops.placeholder.adsb_planefinder_share_code}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LONG=${config.sops.placeholder.adsb_location_longitude}
          '';
        };

        "adsb-airnav.env" = lib.mkIf sc.airnavRadar.enable {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.airnavRadar.enable ["docker-airnavradar.service"];
          content = ''
            SHARING_KEY=${config.sops.placeholder.adsb_airnav_sharing_key}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LONG=${config.sops.placeholder.adsb_location_longitude}
            ALT=${config.sops.placeholder.adsb_location_altitude_meters}
          '';
        };

        "adsb-planefence.env" = {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.planefence.enable ["docker-planefence.service"];
          content = ''
            FEEDER_LAT=${config.sops.placeholder.adsb_location_latitude}
            FEEDER_LON=${config.sops.placeholder.adsb_location_longitude}
            PF_ELEVATION=${config.sops.placeholder.adsb_location_altitude_meters}
          '';
        };

        "adsb-skystats-db.env" = lib.mkIf sc.skystats.enable {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.skystats.enable ["docker-skystats-db.service"];
          content = ''
            POSTGRES_PASSWORD=${config.sops.placeholder.adsb_skystats_db_password}
          '';
        };

        "adsb-skystats.env" = lib.mkIf sc.skystats.enable {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.skystats.enable ["docker-skystats.service"];
          content = ''
            DB_PASSWORD=${config.sops.placeholder.adsb_skystats_db_password}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LON=${config.sops.placeholder.adsb_location_longitude}
          '';
        };

        "adsb-dump978.env" = {
          restartUnits = lib.optionals config.services.adsb.ultrafeeder.sidecars.dump978.enable ["docker-dump978.service"];
          content = ''
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LON=${config.sops.placeholder.adsb_location_longitude}
          '';
        };
      }
      // lib.mapAttrs' (key: content:
        lib.nameValuePair "adsb-${key}.env" (lib.mkIf avi.${key}.enable {
          inherit content;
          restartUnits = ["docker-${key}.service"];
        }))
      credentials
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.opensky.enable {
        "adsb-opensky.env" = {
          restartUnits = ["docker-opensky.service"];
          content = ''
            OPENSKY_USERNAME=${config.sops.placeholder.adsb_opensky_username}
            OPENSKY_SERIAL=${config.sops.placeholder.adsb_opensky_serial}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LONG=${config.sops.placeholder.adsb_location_longitude}
            ALT=${config.sops.placeholder.adsb_location_altitude_meters}
          '';
        };
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.radarbox.enable {
        "adsb-radarbox.env" = {
          restartUnits = ["docker-radarbox.service"];
          content = ''
            SHARING_KEY=${config.sops.placeholder.adsb_radarbox_sharing_key}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LONG=${config.sops.placeholder.adsb_location_longitude}
            ALT=${config.sops.placeholder.adsb_location_altitude_meters}
          '';
        };
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.planewatch.enable {
        "adsb-planewatch.env" = {
          restartUnits = ["docker-planewatch.service"];
          content = ''
            API_KEY=${config.sops.placeholder.adsb_planewatch_api_key}
            LAT=${config.sops.placeholder.adsb_location_latitude}
            LONG=${config.sops.placeholder.adsb_location_longitude}
            ALT=${config.sops.placeholder.adsb_location_altitude_meters}
          '';
        };
      }
      // lib.optionalAttrs config.services.adsb.ultrafeeder.sidecars.adsbhub.enable {
        "adsb-adsbhub.env" = {
          restartUnits = ["docker-adsbhub.service"];
          content = ''
            CLIENTKEY=${config.sops.placeholder.adsb_adsbhub_client_key}
          '';
        };
      };
  };

  # sops-nix can deliver an empty or invalid value from a manually edited
  # secrets file. Check both coordinates before starting an external lookup.
  systemd.services.docker-api2sbs = lib.mkIf (avi.api2sbs.enable && avi.api2sbs.settings.apiProvider == "ADSB.fi") {
    preStart = lib.mkBefore ''
      PYTHONPATH=${../../dashboard} ${pkgs.python3}/bin/python3 -B - <<'PY'
      from pathlib import Path
      from station_profile import station_position
      if station_position(Path("/run/secrets")) is None:
          raise SystemExit("ADSB.fi requires valid station latitude and longitude.")
      PY
    '';
  };

  services.adsb.aviation.apps =
    lib.mapAttrs (key: _: {
      environmentFiles = lib.mkIf avi.${key}.enable [config.sops.templates."adsb-${key}.env".path];
    })
    credentials;

  services.skyfeed.tokenFile = lib.mkIf skyfeed config.sops.secrets.discord_token.path;

  services.adsb.ultrafeeder = {
    locationFromEnvironmentFiles = true;
    environmentFiles = [config.sops.templates."adsb-ultrafeeder.env".path];
    # ADSBExchange: read UUID from SOPS secret at runtime (never stored in Nix config).
    feeds.skydexUuidFile = lib.mkIf skydex config.sops.secrets.adsb_skydex_uuid.path;
    feeds.adsbExchange.uuidFile = config.sops.secrets.adsb_ultrafeeder_uuid.path;
  };

  services.adsb.ultrafeeder.sidecars = {
    locationFromEnvironmentFiles = true;
    fr24 = {
      environmentFiles = lib.mkIf sc.fr24.enable [config.sops.templates."adsb-fr24.env".path];
    };
    piaware.environmentFiles = lib.mkIf sc.piaware.enable [config.sops.templates."adsb-piaware.env".path];
    planefinder = {
      environmentFiles = lib.mkIf sc.planefinder.enable [config.sops.templates."adsb-planefinder.env".path];
    };
    airnavRadar = {
      environmentFiles = lib.mkIf sc.airnavRadar.enable [config.sops.templates."adsb-airnav.env".path];
    };
    dump978.environmentFiles = [config.sops.templates."adsb-dump978.env".path];
    opensky.environmentFiles = lib.mkIf config.services.adsb.ultrafeeder.sidecars.opensky.enable [config.sops.templates."adsb-opensky.env".path];
    radarbox.environmentFiles = lib.mkIf config.services.adsb.ultrafeeder.sidecars.radarbox.enable [config.sops.templates."adsb-radarbox.env".path];
    planewatch.environmentFiles = lib.mkIf config.services.adsb.ultrafeeder.sidecars.planewatch.enable [config.sops.templates."adsb-planewatch.env".path];
    adsbhub.environmentFiles = lib.mkIf config.services.adsb.ultrafeeder.sidecars.adsbhub.enable [config.sops.templates."adsb-adsbhub.env".path];
    planefence = {
      environmentFiles = [config.sops.templates."adsb-planefence.env".path];
    };
    skystats = {
      domesticCountryIso = "US";
      dbEnvironmentFiles = lib.mkIf sc.skystats.enable [config.sops.templates."adsb-skystats-db.env".path];
      environmentFiles = lib.mkIf sc.skystats.enable [config.sops.templates."adsb-skystats.env".path];
    };
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/sops-nix 0755 root root -"
    "d /var/lib/sops-nix/age 0700 root root -"
  ];
}
