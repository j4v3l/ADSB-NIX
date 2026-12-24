_: {
  # Enable the ML exporter sidecar module (keeps exporter under /etc/ml/exporter.py)
  services.adsb.ml.enable = true;

  # Ensure Prometheus is enabled so the scrape config from the module is merged
  services.prometheus.enable = true;

  # Optional: adjust service resource limits for Raspberry Pi
  systemd.services.adsb-ml-exporter.serviceConfig = {
    CPUQuota = "50%"; # example: limit CPU
    MemoryMax = "200M"; # example memory cap
  };

  # If you manage hosts with a host-specific file like hosts/adsb-station/default.nix,
  # add the above lines (without the outer { config, pkgs, ... }:) into that file.
}
