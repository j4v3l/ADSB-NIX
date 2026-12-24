# One origin per upstream keeps third-party applications away from the
# dashboard session. Only the front proxy may redeem tickets and check grants.
{
  lib,
  domain,
  apps,
  crowdsec ? true,
}:
lib.mapAttrs' (key: spec:
    lib.nameValuePair "https://view-${key}.${domain}" {
      extraConfig = ''
        tls internal
        @private remote_ip private_ranges
        handle @private {
          ${lib.optionalString crowdsec "crowdsec"}
          header {
            -Server
            Referrer-Policy same-origin
            X-Content-Type-Options nosniff
            X-Frame-Options SAMEORIGIN
            >Cache-Control "private, no-store"
          }
          handle /.station/open {
            rewrite * /dashboard/apps/${key}
            reverse_proxy unix//run/adsb-dashboard.sock {
              header_up Host {http.request.hostport}
              header_up X-Station-Redeem ${key}
              header_up -X-Station-Check
              header_up -Cookie
            }
          }
          handle {
            forward_auth unix//run/adsb-dashboard.sock {
              uri /dashboard/apps/${key}
              header_up Host {http.request.hostport}
              header_up X-Station-Check ${key}
              header_up -X-Station-Redeem
            }
            reverse_proxy 127.0.0.1:${toString spec.web.listen} {
              header_up Cookie "(^|; *)__Host-adsb-app=[^;]*" "$1"
              header_up -X-Station-Check
              header_up -X-Station-Redeem
              stream_timeout 15m
            }
          }
        }
        handle {
          respond 403
        }
      '';
    })
apps
