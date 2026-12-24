# System hardening module for ADS-B feeder OS.
#
# Configures firewall rules, SSH hardening, kernel network security
# parameters, and optional automatic NixOS upgrades. All subsystems
# can be toggled independently.
#
# Option: services.adsb.hardening
{
  config,
  lib,
  ...
}: let
  cfg = config.services.adsb.hardening;
  uCfg = config.services.adsb.ultrafeeder;
  sidecarsCfg = config.services.adsb.ultrafeeder.sidecars;

  # MLAT results ports: remote MLAT servers connect back to the feeder.
  mlatResultsPorts = [39000 39001 39002 39003 39004 39008];

  allServicePorts = lib.filter (p: p != null) (
    [
      22
      uCfg.ports.web
      uCfg.ports.readsbApi
      uCfg.ports.beastOut
      uCfg.ports.beastIn
      uCfg.ports.beastMlatIn
      uCfg.ports.mlatHubBeastIn
      uCfg.ports.mlatHubBeastOut
      uCfg.ports.prometheusTelegraf
      uCfg.ports.prometheusReadsb
    ]
    ++ mlatResultsPorts
    ++ lib.optionals sidecarsCfg.enable [
      (
        if sidecarsCfg.fr24.enable
        then sidecarsCfg.fr24.webPort
        else null
      )
      (
        if sidecarsCfg.piaware.enable
        then sidecarsCfg.piaware.webPort
        else null
      )
      (
        if sidecarsCfg.planefinder.enable
        then sidecarsCfg.planefinder.webPort
        else null
      )
      (
        if sidecarsCfg.planefence.enable
        then sidecarsCfg.planefence.listenPort
        else null
      )
      (
        if sidecarsCfg.skystats.enable
        then sidecarsCfg.skystats.listenPort
        else null
      )
      (
        if sidecarsCfg.dump978.enable
        then sidecarsCfg.dump978.webPort
        else null
      )
    ]
  );

  adsbdbCfg = config.services.adsb.adsbdb;
  caddyEnabled = config.services.adsb.caddyCrowdsec.enable or false;
  dozzleCfg = config.services.adsb.dozzle;
  grafanaEnabled = config.services.adsb.grafana.enable or false;

  # When Caddy is enabled we only open 80/443 for HTTP; MLAT results ports must
  # stay open because remote MLAT servers connect directly to the host (no proxy).
  # Planefence's setup UI listens on a separate port that Caddy does not proxy.
  externalPorts =
    [22]
    ++ lib.optionals caddyEnabled [80 443]
    ++ lib.optionals (caddyEnabled && uCfg.enable) (lib.filter (p: p != 22) mlatResultsPorts)
    ++ lib.optionals (caddyEnabled && sidecarsCfg.enable && sidecarsCfg.planefence.enable) [sidecarsCfg.planefence.configPort]
    ++ lib.optionals (!caddyEnabled) (lib.filter (p: p != null && p != 22) allServicePorts)
    ++ lib.optionals grafanaEnabled [(config.services.adsb.grafana.grafanaPort or 3000)]
    ++ cfg.firewall.extraAllowedTCPPorts;

  gpsdPort = config.services.gpsd.port or 2947;
  dockerInternalPorts = lib.filter (p: p != null) (
    allServicePorts
    ++ lib.optional adsbdbCfg.enable adsbdbCfg.port
    ++ lib.optionals dozzleCfg.enable [dozzleCfg.port]
    ++ lib.optionals grafanaEnabled [
      config.services.adsb.grafana.grafanaPort
      config.services.adsb.grafana.prometheusPort
    ]
    # ultrafeeder reads position from host gpsd via host.docker.internal
    ++ lib.optionals (uCfg.gpsd.enable && config.services.gpsd.enable) [gpsdPort]
  );
in {
  options.services.adsb.hardening = {
    enable = lib.mkEnableOption "ADS-B system hardening defaults";

    firewall = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Enable NixOS firewall with only required ADS-B ports open.";
      };

      extraAllowedTCPPorts = lib.mkOption {
        type = with lib.types; listOf port;
        default = [];
        description = "Additional TCP ports to open in the firewall beyond the auto-detected ADS-B services.";
      };
    };

    ssh = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Apply SSH hardening settings.";
      };

      permitRootLogin = lib.mkOption {
        type = with lib.types;
          enum [
            "yes"
            "prohibit-password"
            "forced-commands-only"
            "no"
          ];
        default = "prohibit-password";
        description = "SSH PermitRootLogin setting. Use 'yes' for Colmena root deployments with key auth.";
      };

      passwordAuthentication = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Allow SSH password authentication.";
      };

      maxAuthTries = lib.mkOption {
        type = with lib.types; ints.between 1 10;
        default = 3;
        description = "SSH MaxAuthTries.";
      };
    };

    kernel = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "Apply kernel network security sysctl settings.";
      };
    };

    autoUpgrade = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Enable automatic NixOS system upgrades.";
      };

      schedule = lib.mkOption {
        type = with lib.types; str;
        default = "04:00";
        description = "Time of day for automatic upgrades (systemd calendar format).";
      };

      allowReboot = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Allow automatic reboot after upgrade if required.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf cfg.firewall.enable {
      networking.firewall = {
        enable = true;
        allowedTCPPorts = lib.unique externalPorts;
        allowedUDPPorts = [];
        interfaces = let
          dockerPorts = lib.unique dockerInternalPorts;
        in {
          "docker0".allowedTCPPorts = dockerPorts;
          "br-+".allowedTCPPorts = dockerPorts;
        };
      };
    })

    (lib.mkIf cfg.ssh.enable {
      services.openssh.settings = {
        PermitRootLogin = cfg.ssh.permitRootLogin;
        PasswordAuthentication = cfg.ssh.passwordAuthentication;
        KbdInteractiveAuthentication = false;
        MaxAuthTries = cfg.ssh.maxAuthTries;
        LoginGraceTime = 30;
        X11Forwarding = false;
      };
    })

    (lib.mkIf cfg.kernel.enable {
      boot.kernel.sysctl = {
        "net.ipv4.conf.all.rp_filter" = 1;
        "net.ipv4.conf.default.rp_filter" = 1;
        "net.ipv4.tcp_syncookies" = 1;
        "net.ipv4.conf.all.accept_redirects" = 0;
        "net.ipv4.conf.default.accept_redirects" = 0;
        "net.ipv4.conf.all.send_redirects" = 0;
        "net.ipv4.conf.default.send_redirects" = 0;
        "net.ipv4.conf.all.accept_source_route" = 0;
        "net.ipv4.conf.default.accept_source_route" = 0;
        "net.ipv4.conf.all.log_martians" = 1;
        "net.ipv6.conf.all.accept_redirects" = 0;
        "net.ipv6.conf.default.accept_redirects" = 0;
      };
    })

    (lib.mkIf cfg.autoUpgrade.enable {
      system.autoUpgrade = {
        enable = true;
        dates = cfg.autoUpgrade.schedule;
        inherit (cfg.autoUpgrade) allowReboot;
      };
    })
  ]);
}
