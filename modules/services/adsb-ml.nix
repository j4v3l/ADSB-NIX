# Compatibility shim for the historical module path.
#
# Prefer importing modules/nixos/services/adsb-ml.nix or flake output
# nixosModules.default in new configurations.
{...}: {
  imports = [../nixos/services/adsb-ml.nix];
}
