# Hardware support modules.
#
# RTL-SDR, u-blox VK-172 GPS, and related hardware.
{...}: {
  imports = [
    ./gps-vk172.nix
    ./rtl-sdr.nix
    ./nvidia-training.nix
  ];
}
