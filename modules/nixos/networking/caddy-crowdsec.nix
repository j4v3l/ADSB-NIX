# Caddy reverse proxy with CrowdSec bouncer module.
#
# Provides a unified HTTP edge for all ADS-B web interfaces with
# automatic CrowdSec threat intelligence and rate limiting.
# Generates both path-based and subdomain-based virtual hosts.
#
# Option: services.adsb.caddyCrowdsec
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.caddyCrowdsec;
  uCfg = config.services.adsb.ultrafeeder;
  dashboard = config.services.adsb.dashboard.enable or false;
  wudCfg = config.services.adsb.wud;
  sidecarsCfg = config.services.adsb.ultrafeeder.sidecars;
  adsbdbCfg = config.services.adsb.adsbdb;
  dozzleCfg = config.services.adsb.dozzle;
  flightBoardCfg = config.services.adsb.flightBoard;
  ntfyCfg = config.services.adsb.ntfy;
  grafanaCfg = config.services.adsb.grafana;
  # Avoid resolving `services.openclaw` at top-level to prevent module evaluation recursion;
  # use `lib.attrByPath`/`lib.hasAttrByPath` inline where needed instead.
  ollamaCfg = lib.attrByPath ["services" "adsb" "ollama"] {} config;
  crowdsecYaml = pkgs.formats.yaml {};
  crowdsecConfigFile = crowdsecYaml.generate "crowdsec-caddy.yaml" config.services.crowdsec.settings.general;
  crowdsecCredentialsFile = config.services.crowdsec.settings.lapi.credentialsFile;
  crowdsecExecStart = config.systemd.services.crowdsec.serviceConfig.ExecStart;
  crowdsecExecStartCmd =
    if builtins.isList crowdsecExecStart
    then lib.last crowdsecExecStart
    else crowdsecExecStart;
  crowdsecConfigMatch = builtins.match ".* -c ([^ ]+) .*" crowdsecExecStartCmd;
  crowdsecServiceConfigFile =
    if crowdsecConfigMatch == null
    then null
    else builtins.head crowdsecConfigMatch;

  caddyWithCrowdsec =
    (pkgs.caddy.withPlugins {
      plugins = ["github.com/hslatman/caddy-crowdsec-bouncer/http@v0.10.0"];
      hash = "sha256-Rp0wFY0D3aRvC6xVLtnQIyjGZu88eGgFeElbv0EI8I4=";
    }).overrideAttrs {
      doInstallCheck = false;
    };

  bouncerKeyFile = "${cfg.stateDir}/bouncer.key";
  caddyEnvFile = "${cfg.stateDir}/caddy.env";

  lapiPortMatch = builtins.match ".*:([0-9]+)$" cfg.crowdsecLapiListen;
  lapiPort =
    if lapiPortMatch == null
    then null
    else lib.toInt (builtins.head lapiPortMatch);

  mkPathProxy = path: port: ''
    handle_path ${path}* {
      crowdsec
      reverse_proxy 127.0.0.1:${toString port}
    }
  '';

  flightBoardRoot = "/etc/adsb-flight-board";
  flightBoardPrefix = lib.removeSuffix "/" flightBoardCfg.routePrefix;

  mkFlightBoardPath = ''
    handle ${flightBoardPrefix} {
      redir ${flightBoardPrefix}/ 308
    }

    handle_path ${flightBoardPrefix}/* {
      crowdsec
      root * ${flightBoardRoot}
      try_files {path} /index.html
      file_server
    }
  '';

  flightBoardApiRoutes = ''
    ${lib.optionalString (uCfg.ports.readsbApi != null) ''
      handle_path /readsb/* {
        crowdsec
        reverse_proxy 127.0.0.1:${toString uCfg.ports.readsbApi}
      }
    ''}

    ${lib.optionalString adsbdbCfg.enable ''
      handle_path /adsbdb/* {
        crowdsec
        reverse_proxy 127.0.0.1:${toString adsbdbCfg.port}
      }
    ''}
  '';

  flightBoardVirtualHost = mkCustomVirtualHost ''
    encode zstd gzip
    header {
      -Server
    }

    handle /healthz {
      respond "ok" 200
    }

    ${flightBoardApiRoutes}

    handle {
      crowdsec
      root * ${flightBoardRoot}
      try_files {path} /index.html
      file_server
    }
  '';

  # PlaneFinder's JavaScript hard-codes absolute paths for every AJAX
  # call (/ajax/*, /client/*) so the normal handle_path prefix-strip
  # approach breaks: the browser requests /ajax/config instead of
  # /planefinder/ajax/config and the request falls through to the
  # default handler (ultrafeeder) which returns a 404.
  # We solve this by adding extra root-level handlers that forward
  # those absolute paths to the PlaneFinder backend.
  mkPlanefinderPathProxy = port: ''
    handle_path /planefinder/* {
      crowdsec
      reverse_proxy 127.0.0.1:${toString port}
    }

    handle /ajax/* {
      crowdsec
      reverse_proxy 127.0.0.1:${toString port}
    }

    handle /client/* {
      crowdsec
      reverse_proxy 127.0.0.1:${toString port}
    }
  '';

  mkSiteLabel = address:
    if lib.hasPrefix ":" address || lib.hasPrefix "http://" address || lib.hasPrefix "https://" address
    then address
    else "http://${address}";

  mkVirtualHost = port: {
    logFormat = ''
      output stdout
      format json
    '';
    extraConfig = ''
      encode zstd gzip
      header {
        -Server
      }

      handle /healthz {
        respond "ok" 200
      }

      handle {
        crowdsec
        reverse_proxy 127.0.0.1:${toString port}
      }
    '';
  };

  mkCustomVirtualHost = extraConfig: {
    logFormat = ''
      output stdout
      format json
    '';
    inherit extraConfig;
  };

  optionalProxy = condition: path: port: lib.optionalString condition (mkPathProxy path port);
  optionalPlanefinderProxy = condition: port: lib.optionalString condition (mkPlanefinderPathProxy port);

  baseDomain = cfg.subdomainBaseDomain;

  subdomainVirtualHosts = lib.optionalAttrs (baseDomain != null) (
    # Only add a baseDomain vhost when it differs from siteAddress,
    # otherwise the // merge would overwrite the main site's sidecar routes.
    lib.optionalAttrs (mkSiteLabel baseDomain != mkSiteLabel cfg.siteAddress) {
      ${mkSiteLabel baseDomain} = mkVirtualHost uCfg.ports.web;
    }
    // {
      ${mkSiteLabel "tar1090.${baseDomain}"} = mkVirtualHost uCfg.ports.web;
    }
    // lib.optionalAttrs (uCfg.ports.readsbApi != null) {
      ${mkSiteLabel "readsb.${baseDomain}"} = mkCustomVirtualHost ''
        encode zstd gzip
        header {
          -Server
        }

        handle /healthz {
          respond "ok" 200
        }

        handle / {
          respond "readsb API endpoint" 200
        }

        handle {
          crowdsec
          reverse_proxy 127.0.0.1:${toString uCfg.ports.readsbApi}
        }
      '';
    }
    // lib.optionalAttrs adsbdbCfg.enable {
      ${mkSiteLabel "adsbdb.${baseDomain}"} = mkCustomVirtualHost ''
        encode zstd gzip
        header {
          -Server
        }

        handle /healthz {
          crowdsec
          reverse_proxy 127.0.0.1:${toString adsbdbCfg.port}
        }

        handle /stats {
          crowdsec
          reverse_proxy 127.0.0.1:${toString adsbdbCfg.port}
        }

        handle / {
          respond "adsbdb route API bridge" 200
        }

        handle {
          crowdsec
          reverse_proxy 127.0.0.1:${toString adsbdbCfg.port}
        }
      '';
    }
    // lib.optionalAttrs (sidecarsCfg.enable && sidecarsCfg.fr24.enable && sidecarsCfg.fr24.webPort != null) {
      ${mkSiteLabel "fr24.${baseDomain}"} = mkVirtualHost sidecarsCfg.fr24.webPort;
    }
    // lib.optionalAttrs (sidecarsCfg.enable && sidecarsCfg.piaware.enable && sidecarsCfg.piaware.webPort != null) {
      ${mkSiteLabel "piaware.${baseDomain}"} = mkVirtualHost sidecarsCfg.piaware.webPort;
    }
    // lib.optionalAttrs (sidecarsCfg.enable && sidecarsCfg.planefinder.enable && sidecarsCfg.planefinder.webPort != null) {
      ${mkSiteLabel "planefinder.${baseDomain}"} = mkVirtualHost sidecarsCfg.planefinder.webPort;
    }
    // lib.optionalAttrs (sidecarsCfg.enable && sidecarsCfg.planefence.enable) {
      ${mkSiteLabel "planefence.${baseDomain}"} = mkVirtualHost sidecarsCfg.planefence.listenPort;
    }
    // lib.optionalAttrs (sidecarsCfg.enable && sidecarsCfg.skystats.enable) {
      ${mkSiteLabel "skystats.${baseDomain}"} = mkVirtualHost sidecarsCfg.skystats.listenPort;
    }
    // lib.optionalAttrs (sidecarsCfg.enable && sidecarsCfg.dump978.enable && sidecarsCfg.dump978.webPort != null) {
      ${mkSiteLabel "dump978.${baseDomain}"} = mkVirtualHost sidecarsCfg.dump978.webPort;
    }
    // lib.optionalAttrs grafanaCfg.enable {
      ${mkSiteLabel "grafana.${baseDomain}"} = mkVirtualHost grafanaCfg.grafanaPort;
    }
    // lib.optionalAttrs wudCfg.enable {
      # WUD web UI
      ${mkSiteLabel "wud.${baseDomain}"} = mkVirtualHost (
        if wudCfg ? port && wudCfg.port != null
        then wudCfg.port
        else 3000
      );
    }
    // {
      ${mkSiteLabel "openclaw.${baseDomain}"} = mkVirtualHost 18789;
    }
    // lib.optionalAttrs ((ollamaCfg.enable or false) && (ollamaCfg.exposeViaCaddy or false)) {
      ${mkSiteLabel "ollama.${baseDomain}"} = mkVirtualHost (
        if ollamaCfg ? port && ollamaCfg.port != null
        then ollamaCfg.port
        else 11434
      );
    }
    // lib.optionalAttrs grafanaCfg.enable {
      ${mkSiteLabel "prometheus.${baseDomain}"} = mkVirtualHost grafanaCfg.prometheusPort;
    }
    // lib.optionalAttrs dozzleCfg.enable {
      ${mkSiteLabel "dozzle.${baseDomain}"} = mkVirtualHost dozzleCfg.port;
    }
    // lib.optionalAttrs ntfyCfg.enable {
      ${mkSiteLabel "ntfy.${baseDomain}"} = mkVirtualHost ntfyCfg.port;
    }
  );

  sidecarRoutes = lib.concatStringsSep "\n" (lib.filter (route: route != "") [
    (optionalProxy (uCfg.ports.readsbApi != null) "/readsb/" uCfg.ports.readsbApi)
    (optionalProxy adsbdbCfg.enable "/adsbdb/" adsbdbCfg.port)
    (lib.optionalString dashboard ''
      @dashboard path /dashboard /dashboard/*
      handle @dashboard {
        redir ${config.systemd.services.adsb-dashboard.environment.ORIGIN}/dashboard/ 303
      }
    '')
    (lib.optionalString flightBoardCfg.enable mkFlightBoardPath)
    (optionalProxy (sidecarsCfg.enable && sidecarsCfg.fr24.enable && sidecarsCfg.fr24.webPort != null) "/fr24/" sidecarsCfg.fr24.webPort)
    (optionalProxy (sidecarsCfg.enable && sidecarsCfg.piaware.enable && sidecarsCfg.piaware.webPort != null) "/piaware/" sidecarsCfg.piaware.webPort)
    (optionalPlanefinderProxy (sidecarsCfg.enable && sidecarsCfg.planefinder.enable && sidecarsCfg.planefinder.webPort != null) sidecarsCfg.planefinder.webPort)
    (optionalProxy (sidecarsCfg.enable && sidecarsCfg.planefence.enable) "/planefence/" sidecarsCfg.planefence.listenPort)
    (optionalProxy (sidecarsCfg.enable && sidecarsCfg.skystats.enable) "/skystats/" sidecarsCfg.skystats.listenPort)
    (optionalProxy (sidecarsCfg.enable && sidecarsCfg.dump978.enable && sidecarsCfg.dump978.webPort != null) "/dump978/" sidecarsCfg.dump978.webPort)
    (optionalProxy grafanaCfg.enable "/grafana/" grafanaCfg.grafanaPort)
    (optionalProxy grafanaCfg.enable "/prometheus/" grafanaCfg.prometheusPort)
    (optionalProxy ntfyCfg.enable "/ntfy/" ntfyCfg.port)
  ]);
in {
  options.services.adsb.caddyCrowdsec = {
    enable = lib.mkEnableOption "Caddy edge proxy protected by CrowdSec bouncer";

    siteAddress = lib.mkOption {
      type = with lib.types; str;
      default = ":80";
      description = "Caddy site address/host matcher for ADS-B services (examples: :80, adsb.example.com).";
    };

    subdomainBaseDomain = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Optional base domain for host-based service routing such as skystats.<domain>. Requires DNS to resolve those hostnames to the station IP.";
    };

    openFirewall = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Open caddy listen ports in firewall.";
    };

    autoHttps = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Enable Caddy automatic HTTPS for siteAddress.";
    };

    email = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Optional ACME account email for Caddy.";
    };

    tickerInterval = lib.mkOption {
      type = with lib.types; str;
      default = "15s";
      description = "CrowdSec bouncer polling interval in Caddy.";
    };

    crowdsecLapiListen = lib.mkOption {
      type = with lib.types; str;
      default = "127.0.0.1:18080";
      description = "CrowdSec Local API listen address used by the Caddy bouncer plugin.";
    };

    bouncerName = lib.mkOption {
      type = with lib.types; str;
      default = "${config.networking.hostName}-caddy";
      description = "CrowdSec bouncer identity name for Caddy.";
    };

    stateDir = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/adsb/caddy-crowdsec";
      description = "State directory for CrowdSec bouncer key material and generated Caddy environment file.";
    };

    enableHttpCveCollection = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Install CrowdSec HTTP CVE collection in addition to caddy defaults.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = uCfg.enable;
        message = "services.adsb.caddyCrowdsec.enable requires services.adsb.ultrafeeder.enable = true.";
      }
      {
        assertion = uCfg.ports.web != null;
        message = "services.adsb.caddyCrowdsec requires services.adsb.ultrafeeder.ports.web to be non-null.";
      }
      {
        assertion = lapiPort != null;
        message = "services.adsb.caddyCrowdsec.crowdsecLapiListen must be in host:port format.";
      }
      {
        assertion = lapiPort != uCfg.ports.web;
        message = "services.adsb.caddyCrowdsec.crowdsecLapiListen must not conflict with ultrafeeder web port.";
      }
      {
        assertion = crowdsecServiceConfigFile != null;
        message = "Unable to determine the active CrowdSec config file from systemd.services.crowdsec.serviceConfig.ExecStart.";
      }
      {
        assertion = cfg.subdomainBaseDomain == null || cfg.siteAddress != ":80";
        message = "services.adsb.caddyCrowdsec.siteAddress must not be :80 when subdomainBaseDomain is enabled, because the catch-all host matcher overrides the generated subdomain virtual hosts.";
      }
    ];

    services.caddy = {
      enable = true;
      package = caddyWithCrowdsec;
      inherit (cfg) openFirewall;
      environmentFile = caddyEnvFile;
      inherit (cfg) email;
      logFormat = "level INFO";

      globalConfig = lib.mkAfter ''
        ${lib.optionalString (!cfg.autoHttps) (
          if dashboard
          then "auto_https disable_redirects"
          else "auto_https off"
        )}
        order crowdsec first
        crowdsec {
          api_url http://${cfg.crowdsecLapiListen}
          api_key {env.CROWDSEC_BOUNCER_API_KEY}
          ticker_interval ${cfg.tickerInterval}
        }
      '';

      virtualHosts =
        {
          ${mkSiteLabel cfg.siteAddress} = {
            logFormat = ''
              output stdout
              format json
            '';
            extraConfig = ''
              encode zstd gzip
              header {
                -Server
              }

              handle /healthz {
                respond "ok" 200
              }

              ${sidecarRoutes}

              handle {
                crowdsec
                reverse_proxy 127.0.0.1:${toString uCfg.ports.web}
              }
            '';
          };
        }
        // subdomainVirtualHosts
        // lib.optionalAttrs dashboard {
          "https://adsb.local" = mkCustomVirtualHost ''
            tls internal
            @management {
              path /dashboard/*
              remote_ip private_ranges
            }
            redir /dashboard /dashboard/ 308
            handle @management {
              crowdsec
              header {
                -Server
                X-Content-Type-Options nosniff
                Referrer-Policy no-referrer
                X-Frame-Options DENY
              }
              reverse_proxy unix//run/adsb-dashboard.sock
            }
            handle {
              respond 403
            }
          '';
        }
        // lib.optionalAttrs flightBoardCfg.enable {
          ${mkSiteLabel flightBoardCfg.domain} = flightBoardVirtualHost;
        };
    };

    services.crowdsec = {
      enable = true;
      autoUpdateService = lib.mkDefault true;
      settings.lapi.credentialsFile = lib.mkDefault "/var/lib/crowdsec/state/local_api_credentials.yaml";

      settings.general.api.server = {
        enable = true;
        listen_uri = cfg.crowdsecLapiListen;
      };

      hub.collections = lib.mkAfter (
        [
          "crowdsecurity/caddy"
        ]
        ++ lib.optionals cfg.enableHttpCveCollection [
          "crowdsecurity/http-cve"
        ]
      );

      hub.parsers = lib.mkAfter [
        "crowdsecurity/syslog-logs"
        "crowdsecurity/whitelists"
      ];

      localConfig.acquisitions = lib.mkAfter [
        {
          source = "journalctl";
          journalctl_filter = [
            "_SYSTEMD_UNIT=caddy.service"
          ];
          labels = {
            type = "syslog";
          };
        }
      ];
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.stateDir} 0750 root root -"
    ];

    systemd.services.caddy-crowdsec-bouncer-key = {
      description = "Provision CrowdSec bouncer key for Caddy";
      wantedBy = ["multi-user.target"];
      after = ["crowdsec.service"];
      wants = ["crowdsec.service"];
      before = ["caddy.service"];
      serviceConfig = {
        Type = "oneshot";
        ReadWritePaths = [
          "/var/lib/crowdsec"
          cfg.stateDir
        ];
        UMask = "0077";
      };
      script = ''
        set -euo pipefail

        key_file='${bouncerKeyFile}'
        env_file='${caddyEnvFile}'
        cscli_bin='${lib.getExe' config.services.crowdsec.package "cscli"}'
        cscli_config='${crowdsecConfigFile}'
        jq='${lib.getExe pkgs.jq}'
        install_bin='${lib.getExe' pkgs.coreutils "install"}'
        cat_bin='${lib.getExe' pkgs.coreutils "cat"}'
        mktemp_bin='${lib.getExe' pkgs.coreutils "mktemp"}'
        openssl_bin='${lib.getExe' pkgs.openssl "openssl"}'

        bouncer_exists=0
        if "$cscli_bin" -c "$cscli_config" bouncers list --output json | "$jq" -e --arg name ${lib.escapeShellArg cfg.bouncerName} 'any(.[]; .name == $name)' >/dev/null; then
          bouncer_exists=1
        fi

        if [ ! -s "$key_file" ]; then
          "$openssl_bin" rand -hex 24 >"$key_file"
          if [ "$bouncer_exists" -eq 1 ]; then
            "$cscli_bin" -c "$cscli_config" bouncers delete --ignore-missing -- ${lib.escapeShellArg cfg.bouncerName}
            bouncer_exists=0
          fi
        fi

        if [ "$bouncer_exists" -eq 0 ]; then
          "$cscli_bin" -c "$cscli_config" bouncers add --key "$($cat_bin "$key_file")" -- ${lib.escapeShellArg cfg.bouncerName} >/dev/null
        fi

        tmp_env="$("$mktemp_bin")"
        printf 'CROWDSEC_BOUNCER_API_KEY=%s\n' "$("$cat_bin" "$key_file")" >"$tmp_env"
        "$install_bin" -m 0640 -o root -g caddy "$tmp_env" "$env_file"
        rm -f "$tmp_env"
      '';
    };

    systemd.services.crowdsec-lapi-credentials = {
      description = "Reconcile CrowdSec local API credentials";
      requiredBy = ["crowdsec.service"];
      before = ["crowdsec.service"];
      serviceConfig = {
        Type = "oneshot";
        ReadWritePaths = [
          "/var/lib/crowdsec"
        ];
        UMask = "0077";
      };
      script = ''
        set -euo pipefail

        credentials_file='${crowdsecCredentialsFile}'
        machine_name='${config.networking.hostName}'
        cscli_bin='${lib.getExe' config.services.crowdsec.package "cscli"}'
        config_file='${crowdsecServiceConfigFile}'
        jq='${lib.getExe pkgs.jq}'
        chgrp_bin='${lib.getExe' pkgs.coreutils "chgrp"}'
        chmod_bin='${lib.getExe' pkgs.coreutils "chmod"}'
        chown_bin='${lib.getExe' pkgs.coreutils "chown"}'
        dirname_bin='${lib.getExe' pkgs.coreutils "dirname"}'
        mkdir_bin='${lib.getExe' pkgs.coreutils "mkdir"}'
        rm_bin='${lib.getExe' pkgs.coreutils "rm"}'
        state_dir='/var/lib/crowdsec/state'

        if [ ! -s "$credentials_file" ]; then
          "$mkdir_bin" -p "$($dirname_bin "$credentials_file")"

          if "$cscli_bin" -c "$config_file" machines list --output json | "$jq" -e --arg machine "$machine_name" 'any(.[]; .machineId == $machine)' >/dev/null; then
            "$cscli_bin" -c "$config_file" machines delete --ignore-missing -- "$machine_name" >/dev/null
          fi

          "$rm_bin" -f "$credentials_file"
          "$cscli_bin" -c "$config_file" machines add "$machine_name" --auto --force >/dev/null 2>&1
        fi

        if [ -e "$credentials_file" ]; then
          "$chgrp_bin" crowdsec "$credentials_file"
          "$chmod_bin" 0640 "$credentials_file"
        fi

        # cscli runs as root here and may create the SQLite DB as root; crowdsec.service
        # uses DynamicUser=crowdsec and fails chmod on root-owned DB files.
        if [ -d "$state_dir" ]; then
          "$chown_bin" -R crowdsec:crowdsec "$state_dir"
        fi
      '';
    };

    systemd.services.caddy = {
      requires = ["caddy-crowdsec-bouncer-key.service"];
      after = ["caddy-crowdsec-bouncer-key.service"];
    };

    # Avoid update-hub failures when systemd denies reload from the update service.
    systemd.services.crowdsec-update-hub.serviceConfig.ExecStartPost = lib.mkForce [];
  };
}
