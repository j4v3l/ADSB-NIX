# Networking modules.
#
# Caddy reverse proxy with CrowdSec threat intelligence.
{...}: {
  imports = [
    ./caddy-crowdsec.nix
    ./mdns.nix
  ];
}
