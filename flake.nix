# ADSB-NIX — Ultrafeeder-first ADS-B station flake.
#
# Inputs: nixpkgs, home-manager, sops-nix, colmena.
# Outputs: NixOS configurations, reusable modules, Colmena hive, devShell.
{
  description = "Ultrafeeder-first ADS-B Nix flake (NixOS + Home Manager + Colmena)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Keep SkyFeed on its tested nixpkgs revision for its Go toolchain.
    skyfeed.url = "github:j4v3l/SkyFeed/v0.1.3";

    colmena = {
      url = "github:zhaofengli/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    home-manager,
    sops-nix,
    skyfeed,
    colmena,
    ...
  }: let
    inherit (nixpkgs) lib;

    systems = lib.intersectLists lib.systems.flakeExposed [
      "x86_64-linux"
      "aarch64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];

    forAllSystems = lib.genAttrs systems;

    mkPkgs = system:
      import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

    linuxSystems = [
      "x86_64-linux"
      "aarch64-linux"
    ];

    mkNixosSystem = {
      system,
      hostname,
      username ? "adsb",
    }:
      lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit inputs self;
          stationSystem = system;
        };
        modules = [
          sops-nix.nixosModules.sops
          skyfeed.nixosModules.default
          self.nixosModules.default
          ./hosts/${hostname}/default.nix
          home-manager.nixosModules.home-manager
          {
            nixpkgs.hostPlatform = lib.mkOverride 900 system;
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.users.${username} = import ./homes/${username}.nix;
          }
        ];
      };

    perArchConfigs = lib.listToAttrs (map (sys: {
        name = "adsb-station-${sys}";
        value = mkNixosSystem {
          system = sys;
          hostname = "adsb-station";
          username = "adsb";
        };
      })
      linuxSystems);
  in {
    nixosModules = {
      default = import ./modules/nixos;
      readsb = import ./modules/nixos/services/readsb.nix;
      rtl-sdr = import ./modules/nixos/hardware/rtl-sdr.nix;
      hardware-x86_64-uefi = import ./modules/nixos/hardware/profiles/x86_64-uefi.nix;
      hardware-raspberry-pi-4 = import ./modules/nixos/hardware/profiles/raspberry-pi-4.nix;
      hardware-raspberry-pi-5 = import ./modules/nixos/hardware/profiles/raspberry-pi-5.nix;
      adsbdb = import ./modules/nixos/services/adsbdb.nix;
      caddy-crowdsec = import ./modules/nixos/networking/caddy-crowdsec.nix;
      ultrafeeder = import ./modules/nixos/ultrafeeder/container.nix;
      ultrafeeder-sidecars = import ./modules/nixos/ultrafeeder/sidecars.nix;
      feeders = import ./modules/nixos/ultrafeeder;
      aviation = {
        imports = [
          ./modules/nixos/aviation
          ./modules/nixos/hardware/gps-vk172.nix
          ./modules/nixos/hardware/rtl-sdr.nix
          ./modules/nixos/services/images.nix
          ./modules/nixos/ultrafeeder
        ];
      };
      tools = import ./modules/nixos/tools;
      watchdog = import ./modules/nixos/services/watchdog.nix;
      wud = import ./modules/nixos/services/wud.nix;
      ntfy = import ./modules/nixos/services/ntfy.nix;
      hardening = import ./modules/nixos/security/hardening.nix;
      sudoers = import ./modules/nixos/security/sudoers.nix;
      grafana = import ./modules/nixos/services/grafana.nix;
      dozzle = import ./modules/nixos/services/dozzle.nix;
      autogain = import ./modules/nixos/services/autogain.nix;
      backup = import ./modules/nixos/services/backup.nix;
      adsb-ml = import ./modules/nixos/services/adsb-ml.nix;
      adsb-ai = import ./modules/nixos/services/adsb-ai.nix;
      station-dashboard = import ./modules/nixos/services/dashboard.nix;
      flight-board = import ./modules/nixos/services/flight-board.nix;
      skyfeed = skyfeed.nixosModules.default;
    };

    homeModules = {
      default = import ./modules/home;
    };

    nixosConfigurations =
      {
        adsb-station = mkNixosSystem {
          system =
            if builtins.pathExists ./hosts/adsb-station/community.json
            then (builtins.fromJSON (builtins.readFile ./hosts/adsb-station/community.json)).platform
            else "x86_64-linux";
          hostname = "adsb-station";
          username = "adsb";
        };
      }
      // perArchConfigs;

    # Backwards-compatible colmena output + modern colmenaHive output.
    colmena = import ./colmena {
      inherit
        self
        nixpkgs
        lib
        home-manager
        sops-nix
        skyfeed
        ;
    };

    colmenaHive = colmena.lib.makeHive self.outputs.colmena;

    devShells = forAllSystems (
      system: let
        pkgs = mkPkgs system;
      in {
        default = pkgs.mkShell {
          packages = [
            pkgs.actionlint
            pkgs.age
            pkgs.alejandra
            colmena.packages.${system}.colmena
            pkgs.deadnix
            pkgs.git
            pkgs.gitleaks
            pkgs.just
            pkgs.jq
            pkgs.nodejs
            pkgs.pre-commit
            (pkgs.python3.withPackages (p: [p."prometheus-client" p.pyyaml]))
            pkgs.ripgrep
            pkgs.shellcheck
            pkgs.sops
            pkgs.ssh-to-age
            pkgs.statix
          ];

          shellHook = ''
            if [ -d .git ]; then
              pre-commit install --install-hooks --hook-type pre-commit >/dev/null 2>&1 || true
            fi
          '';
        };
      }
    );

    packages = forAllSystems (system: let
      pkgs = mkPkgs system;
    in
      {
        default = pkgs.writeShellApplication {
          name = "adsb-json-summary";
          runtimeInputs = with pkgs; [
            curl
            jq
          ];
          text = ''
            set -euo pipefail
            curl -fsSL "http://127.0.0.1:30152/?all_with_pos" | jq '{ timestamp: .now, aircraft: .resultCount }'
          '';
        };
        flight-board = pkgs.callPackage ./pkgs/flight-board.nix {};
        station-dashboard = pkgs.callPackage ./pkgs/station-dashboard.nix {};
      }
      // lib.optionalAttrs (system == "x86_64-linux") {
        aviation-stack = import ./tests/aviation-stack.nix {
          inherit pkgs;
          inherit (self.nixosModules) aviation;
        };
      });

    formatter = forAllSystems (system: (mkPkgs system).alejandra);

    checks = lib.genAttrs linuxSystems (system: let
      pkgs = mkPkgs system;
      pythonEnv = pkgs.python3.withPackages (p: [p."prometheus-client"]);
    in {
      aviation = import ./tests/aviation.nix {
        inherit pkgs;
        station = self.nixosConfigurations."adsb-station-${system}";
      };
      dashboard-vm = import ./dashboard/vm-test.nix {inherit pkgs;};
      grafana-vm = import ./tests/grafana.nix {inherit pkgs;};
      ml-unit-tests = pkgs.runCommand "adsb-ml-unit-tests" {} ''
        export PYTHONPATH=${self}/ml:${self}/autogain
        ${pythonEnv}/bin/python3 -m unittest discover -s ${self}/tests
        touch $out
      '';
      "adsb-station-${system}" = self.nixosConfigurations."adsb-station-${system}".config.system.build.toplevel;
    });
  };
}
