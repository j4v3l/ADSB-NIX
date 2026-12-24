# Generic x86_64 UEFI hardware profile.
#
# Suitable for most modern PCs/NUCs/servers with UEFI firmware.
{lib, ...}: {
  config = {
    boot.loader.grub.enable = lib.mkDefault false;
    boot.loader.systemd-boot.enable = lib.mkDefault true;
    boot.loader.efi.canTouchEfiVariables = lib.mkDefault true;
    boot.loader.generic-extlinux-compatible.enable = lib.mkDefault false;

    hardware.enableRedistributableFirmware = lib.mkDefault true;
  };
}
