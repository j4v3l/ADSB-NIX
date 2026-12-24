# Home Manager module for ADS-B station users.
#
# Provides a curated shell environment with useful packages and aliases
# for interacting with the ADS-B stack. The system-wide equivalents
# (wrapper scripts) live in modules/nixos/tools/default.nix.
{
  lib,
  pkgs,
  ...
}: {
  home.stateVersion = lib.mkDefault "26.05";

  home.packages = with pkgs; [
    curl
    fd
    jq
    just
    ripgrep
    tmux
    wget
  ];

  programs.git.enable = true;
  programs.zsh.enable = true;

  home.shellAliases = {
    adsb-api = "curl -fsSL 'http://127.0.0.1:30152/?all_with_pos' | jq";
    adsb-count = "curl -fsSL 'http://127.0.0.1:30152/?all_with_pos' | jq .resultCount";
    ultrafeeder-log = "journalctl -u docker-ultrafeeder -u podman-ultrafeeder -f";
    ultrafeeder-status = "systemctl status docker-ultrafeeder --no-pager || systemctl status podman-ultrafeeder --no-pager";
    rtl-test = "command rtl-test -t";
    feeders-log = "journalctl -u 'docker-*' -u 'podman-*' -f";
    watchdog-log = "journalctl -u adsb-watchdog --no-pager -n 50";
    watchdog-run = "sudo systemctl start adsb-watchdog";
    backup-now = "sudo systemctl start adsb-backup";
    backup-log = "journalctl -u adsb-backup --no-pager -n 50";
    autogain-log = "journalctl -u adsb-autogain --no-pager -n 50";
  };
}
