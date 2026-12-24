# u-blox VK-172 USB GPS/GLONASS dongle support.
#
# Adds udev rules for the VK-172 (u-blox 7) and compatible u-blox USB GNSS
# receivers. Creates /dev/gps0 symlink when the device is connected.
#
# Option: services.adsb.gpsVk172
{
  config,
  lib,
  ...
}: let
  watch = config.services.gpsd.enable && builtins.elem "/dev/gps0" config.services.gpsd.devices;
in {
  options.services.adsb.gpsVk172 = {
    enable = lib.mkEnableOption "u-blox VK-172 USB GPS/GLONASS dongle udev rules";
  };

  config = lib.mkIf config.services.adsb.gpsVk172.enable {
    # A rebuild reloads rules without reapplying them to existing devices.
    # Replay only matching USB ttys, including upgrades where gps0 already
    # existed but its systemd hotplug dependency did not.
    systemd.services.adsb-gps-discover = lib.mkIf watch {
      description = "Apply GPS rules to connected u-blox receivers";
      after = ["systemd-udevd.service"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${config.systemd.package}/bin/udevadm trigger --action=add --subsystem-match=tty --property-match=ID_VENDOR_ID=1546";
      };
    };

    # GPSD may keep an open, stale descriptor after USB removal. Re-evaluate
    # all configured devices on both edges. The station's GPSD start condition
    # skips the daemon when the last receiver has disappeared. Binding GPSD
    # itself to gps0 would also block stations using a second serial device.
    systemd.services.adsb-gps-connected = lib.mkIf watch {
      description = "Reconnect GPSD when the USB receiver changes";
      bindsTo = ["dev-gps0.device"];
      after = ["dev-gps0.device"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${config.systemd.package}/bin/systemctl --no-block restart gpsd.service";
        ExecStop = "${config.systemd.package}/bin/systemctl --no-block try-restart gpsd.service";
      };
    };

    services.udev.extraRules = ''
      # u-blox USB GNSS receivers (VK-172 and clones).
      # Match any product under vendor 1546 so newer/alternate IDs still get /dev/gps0.
      # Common products: 01a5 (u-blox 5), 01a6 (6), 01a7 (7/VK-172), 01a8 (8), 01a9 (7 alt).
      SUBSYSTEM=="tty", SUBSYSTEMS=="usb", ATTRS{idVendor}=="1546", SYMLINK+="gps0", MODE="0660", GROUP="dialout", ENV{ID_MM_DEVICE_IGNORE}="1"${lib.optionalString watch '', TAG+="systemd", ENV{SYSTEMD_WANTS}+="adsb-gps-connected.service"''}
    '';
  };
}
