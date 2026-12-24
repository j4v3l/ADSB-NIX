# Give each decoder one USB node at its actual libusb bus/device path.
# Resolve the serial again on restart because a reconnect changes the device number.
{
  lib,
  pkgs,
  catalog,
  serial,
}: name: family: let
  ids = lib.concatStringsSep "|" catalog.radioIds.${family};
in ''
  set -euo pipefail
  serial=${lib.escapeShellArg (serial name)}
  device=""
  for path in /sys/bus/usb/devices/[0-9]*-*; do
    [ -r "$path/idVendor" ] && [ -r "$path/idProduct" ] || continue
    case "$(cat "$path/idVendor"):$(cat "$path/idProduct")" in
      ${ids}) ;;
      *) continue ;;
    esac
    identity=$(cat "$path/serial" 2>/dev/null || true)
    case "${family}" in
      airspy|airspyhf)
        identity="''${identity##*SN:}"
        identity="''${identity# }"
        identity="''${identity#0x}"
        ;;
    esac
    if [ "${family}" = sdrplay ] && [ -z "$identity" ]; then
      identity="port-$(basename "$path" | tr . _)"
    fi
    [ "$identity" = "$serial" ] || continue
    if [ -n "$device" ]; then
      echo "More than one ${family} device matches ${name}" >&2
      exit 1
    fi
    device=$path
  done
  if [ -z "$device" ]; then
    echo "Reconnect the receiver assigned to ${name}" >&2
    exit 1
  fi
  bus=$(printf '%03d' "$(cat "$device/busnum")")
  number=$(printf '%03d' "$(cat "$device/devnum")")
  IFS=: read -r major minor < "$device/dev"
  [ "$major" = 189 ]
  # Some decoder images drop privileges. Only root may traverse the parent
  # on the station, while each container sees just its own bind-mounted tree.
  install -d -m 0700 /dev/adsb-radios
  directory=/dev/adsb-radios/${name}
  ${pkgs.coreutils}/bin/rm -rf -- "$directory"
  mkdir -p "$directory/$bus"
  mknod -m 0666 "$directory/$bus/$number" c "$major" "$minor"
''
