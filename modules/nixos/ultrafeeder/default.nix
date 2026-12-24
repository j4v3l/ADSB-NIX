# Ultrafeeder container stack.
#
# Bundles the main ultrafeeder container and all feeder sidecar containers.
# Import this module to get both; or import container.nix / sidecars.nix
# individually via the flake's nixosModules outputs.
{...}: {
  imports = [
    ./container.nix
    ./sidecars.nix
  ];
}
