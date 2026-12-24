# Colmena deployment target for the ADS-B station.
#
# Supports ADSB_STATION_HOST, ADSB_STATION_USER, and ADSB_STATION_SYSTEM
# environment variables to override the default deploy target and Linux system.
{
  self,
  nixpkgs,
  lib,
  home-manager,
  sops-nix,
  skyfeed,
}: let
  supportedSystems = [
    "x86_64-linux"
    "aarch64-linux"
    "armv7l-linux"
    "riscv64-linux"
  ];

  systemAliases = {
    amd64 = "x86_64-linux";
    x86_64 = "x86_64-linux";
    arm64 = "aarch64-linux";
    aarch64 = "aarch64-linux";
    armv7 = "armv7l-linux";
    armhf = "armv7l-linux";
    riscv64 = "riscv64-linux";
  };

  normalizeNixosSystem = systemOrAlias: let
    resolved = systemAliases.${systemOrAlias} or systemOrAlias;
    supportedValues = lib.concatStringsSep ", " supportedSystems;
    aliasValues = lib.concatStringsSep ", " (lib.attrNames systemAliases);
  in
    if lib.elem resolved supportedSystems
    then resolved
    else throw "Unsupported system '${systemOrAlias}'. Supported values: ${supportedValues}. Supported aliases: ${aliasValues}";

  community = builtins.pathExists ../hosts/adsb-station/community.json;
  owner =
    if community
    then builtins.fromJSON (builtins.readFile ../hosts/adsb-station/community.json)
    else {};
  system = let
    envValue = lib.strings.trim (builtins.getEnv "ADSB_STATION_SYSTEM");
  in
    if envValue != ""
    then normalizeNixosSystem envValue
    else owner.platform or "x86_64-linux";
  targetHost = let
    envValue = lib.strings.trim (builtins.getEnv "ADSB_STATION_HOST");
  in
    if envValue != ""
    then envValue
    else "adsb.local";
  targetUser = let
    envValue = lib.strings.trim (builtins.getEnv "ADSB_STATION_USER");
  in
    if envValue != ""
    then envValue
    else "adsb";
in {
  meta = {
    specialArgs.stationSystem = system;
    nixpkgs = import nixpkgs {
      inherit system;
      config.allowUnfree = true;
    };
  };

  defaults = {
    deployment = {
      inherit targetUser;
      # Build on target: required when deployer is darwin (Mac) and target is linux;
      # darwin cannot build linux packages without a configured remote builder.
      buildOnTarget = true;
    };
  };

  adsb-station = {name, ...}: {
    imports = [
      sops-nix.nixosModules.sops
      skyfeed.nixosModules.default
      self.nixosModules.default
      ../hosts/adsb-station/default.nix
      home-manager.nixosModules.home-manager
      {
        nixpkgs.hostPlatform = lib.mkOverride 900 {inherit system;};
        # Allow host config to override hostname (e.g. adsb.local via mDNS).
        networking.hostName = lib.mkDefault name;
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.users.adsb = import ../homes/adsb.nix;
      }
    ];

    deployment = {
      inherit targetHost;
      tags = [
        "adsb"
        "edge"
      ];
    };
  };
}
