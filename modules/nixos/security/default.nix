# Security module aggregator — imports all ADS-B security modules.
{...}: {
  imports = [
    ./hardening.nix
    ./sudoers.nix
  ];
}
