# Raspberry Pi 5 hardware profile (minimal defaults).
#
# This is intentionally conservative and should be combined with a
# machine-specific hardware-configuration.nix.
{lib, ...}: {
  config = {
    boot.loader.grub.enable = lib.mkDefault false;
    boot.loader.systemd-boot.enable = lib.mkDefault false;
    boot.loader.generic-extlinux-compatible.enable = lib.mkDefault true;

    hardware.enableRedistributableFirmware = lib.mkDefault true;
  };
}
