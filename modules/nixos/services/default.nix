# Native host-level ADS-B service modules.
#
# ADSBDB route-API bridge, native readsb daemon, Dozzle logs, health watchdog,
# container auto-updates, metrics visualisation, SDR autogain, and backups.
{...}: {
  imports = [
    ./images.nix
    ../aviation
    ./adsbdb.nix
    ./adsb-ai.nix
    ./adsb-assistant.nix
    ./skyfeed-assistant.nix
    ./adsb-ml.nix
    ./autogain.nix
    ./openclaw.nix
    ./ollama.nix
    ./ntfy.nix
    ./backup.nix
    ./dozzle.nix
    ./flight-board.nix
    ./dashboard.nix
    ./grafana.nix
    ./readsb.nix
    ./watchdog.nix
    ./wud.nix
  ];
}
