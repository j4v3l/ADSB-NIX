# RTL-SDR device hardening module.
#
# Blacklists DVB kernel modules that would claim the SDR dongle and
# installs udev rules to grant the readsb group device access.
#
# Option: services.adsb.rtlSdr
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.rtlSdr;
in {
  options.services.adsb.rtlSdr = {
    enable = lib.mkEnableOption "RTL-SDR device hardening (kernel blacklist + udev)";

    blacklistedModules = lib.mkOption {
      type = with lib.types; listOf str;
      default = [
        "dvb_usb_rtl28xxu"
        "rtl2832"
        "rtl2830"
      ];
      description = "Kernel modules to blacklist so the SDR stays free for readsb.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.readsb = {};

    boot.blacklistedKernelModules = cfg.blacklistedModules;
    boot.extraModprobeConfig =
      lib.concatStringsSep "\n" (map (mod: "blacklist ${mod}") cfg.blacklistedModules) + "\n";

    services.udev.packages = [pkgs."rtl-sdr-blog"];

    services.udev.extraRules = ''
      # Typical RTL2832U / RTL2838 USB tuner IDs used for ADS-B
      SUBSYSTEM=="usb", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="2832", MODE="0660", GROUP="readsb"
      SUBSYSTEM=="usb", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="2838", MODE="0660", GROUP="readsb"
      SUBSYSTEM=="usb", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="283f", MODE="0660", GROUP="readsb"
    '';
  };
}
