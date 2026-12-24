# Local terminal-style ADS-B flight board.
#
# Option: services.adsb.flightBoard
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.flightBoard;
  boardPackage = pkgs.callPackage ../../../pkgs/flight-board.nix {};
  boardConfig = {
    inherit
      (cfg)
      readsbApiUrl
      adsbdbApiUrl
      refreshSeconds
      maxRows
      enableAdsbdbEnrichment
      enrichmentLimit
      themeDefault
      receiverLocation
      ;
  };
  siteRoot = pkgs.runCommand "adsb-flight-board-site" {} ''
    mkdir -p "$out"
    cp -r ${boardPackage}/* "$out"/
    chmod -R u+w "$out"
    cat > "$out/config.json" <<'EOF'
    ${builtins.toJSON boardConfig}
    EOF
  '';
in {
  options.services.adsb.flightBoard = {
    enable = lib.mkEnableOption "terminal-style ADS-B flight board web UI";

    domain = lib.mkOption {
      type = lib.types.str;
      default = "board.adsb.local";
      description = "Host name for the flight board Caddy virtual host.";
    };

    routePrefix = lib.mkOption {
      type = lib.types.str;
      default = "/board/";
      description = "Path prefix for the flight board on the main ADS-B Caddy site.";
    };

    readsbApiUrl = lib.mkOption {
      type = lib.types.str;
      default = "/readsb/?all_with_pos";
      description = "Browser-visible readsb JSON API URL used by the flight board.";
    };

    adsbdbApiUrl = lib.mkOption {
      type = lib.types.str;
      default = "/adsbdb";
      description = "Browser-visible ADSBDB bridge base URL used for optional enrichment.";
    };

    refreshSeconds = lib.mkOption {
      type = lib.types.ints.between 2 300;
      default = 5;
      description = "Seconds between readsb polling attempts.";
    };

    maxRows = lib.mkOption {
      type = lib.types.ints.between 10 500;
      default = 120;
      description = "Maximum aircraft rows rendered by the board.";
    };

    enableAdsbdbEnrichment = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable bounded ADSBDB browser-side enrichment for visible aircraft.";
    };

    enrichmentLimit = lib.mkOption {
      type = lib.types.ints.between 0 100;
      default = 8;
      description = "Maximum ADSBDB lookups per board refresh.";
    };

    themeDefault = lib.mkOption {
      type = lib.types.enum ["dark" "light"];
      default = "dark";
      description = "Default board theme before browser-local preferences are saved.";
    };

    receiverLocation = lib.mkOption {
      type = lib.types.nullOr (lib.types.submodule {
        options = {
          lat = lib.mkOption {
            type = lib.types.float;
            description = "Public receiver latitude used only for distance and bearing display.";
          };

          lon = lib.mkOption {
            type = lib.types.float;
            description = "Public receiver longitude used only for distance and bearing display.";
          };
        };
      });
      default = null;
      description = "Optional public receiver coordinates. Leave null to avoid exposing station location.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.hasPrefix "/" cfg.routePrefix && lib.hasSuffix "/" cfg.routePrefix;
        message = "services.adsb.flightBoard.routePrefix must start and end with '/'.";
      }
      {
        assertion = cfg.enrichmentLimit <= cfg.maxRows;
        message = "services.adsb.flightBoard.enrichmentLimit must be less than or equal to maxRows.";
      }
    ];

    environment.etc."adsb-flight-board".source = siteRoot;
  };
}
