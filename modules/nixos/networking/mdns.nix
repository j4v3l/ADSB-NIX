# mDNS/Avahi support for adsb.local and similar hostnames.
#
# Option: services.adsb.mdns
{
  config,
  lib,
  ...
}: let
  cfg = config.services.adsb.mdns;
in {
  options.services.adsb.mdns = {
    enable = lib.mkEnableOption "mDNS host publishing for ADS-B services";

    domain = lib.mkOption {
      type = with lib.types; str;
      default = "local";
      description = "mDNS domain suffix for this host (usually 'local').";
    };
  };

  config = lib.mkIf cfg.enable {
    services.avahi = {
      enable = true;
      openFirewall = true;
      nssmdns4 = true;
      publish = {
        enable = true;
        addresses = true;
        domain = true;
        hinfo = true;
        userServices = true;
        workstation = true;
      };
    };

    networking.domain = lib.mkDefault cfg.domain;
  };
}
