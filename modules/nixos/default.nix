# NixOS module aggregator — imports all ADS-B service modules.
#
# Import this single module to get the full option tree under services.adsb.*.
# Individual modules can also be imported separately via the flake's
# nixosModules outputs (e.g. nixosModules.ultrafeeder).
{...}: {
  imports = [
    ./hardware
    ./networking
    ./security
    ./services
    ./ultrafeeder
    ./tools
  ];
}
