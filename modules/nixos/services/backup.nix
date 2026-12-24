# ADS-B state backup service.
#
# Runs a systemd timer to back up critical ADS-B state directories
# including globe_history, graphs1090, and optional PostgreSQL dumps.
# Supports local directory targets and rsync remote destinations.
#
# Option: services.adsb.backup
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.backup;
  uCfg = config.services.adsb.ultrafeeder;

  backupScript = pkgs.writeShellApplication {
    name = "adsb-backup";
    runtimeInputs = with pkgs; [
      coreutils
      docker
      findutils
      gnutar
      gzip
      rsync
    ];
    text = ''
      set -euo pipefail

      DESTINATION="${cfg.destination}"
      RETAIN_DAYS=${toString cfg.retainDays}
      TIMESTAMP=$(date +%Y%m%d-%H%M%S)
      BACKUP_DIR="$DESTINATION/adsb-backup-$TIMESTAMP"

      echo "backup: starting ADS-B state backup to $BACKUP_DIR"

      if [[ "$DESTINATION" == *:* ]]; then
        REMOTE=1
        TEMP_DIR=$(mktemp -d)
        BACKUP_DIR="$TEMP_DIR/adsb-backup-$TIMESTAMP"
      else
        REMOTE=0
        mkdir -p "$DESTINATION"
      fi

      mkdir -p "$BACKUP_DIR"

      backup_dir_if_exists() {
        local src="$1"
        local name="$2"
        if [ -d "$src" ]; then
          echo "backup: archiving $name from $src"
          tar -czf "$BACKUP_DIR/$name.tar.gz" -C "$(dirname "$src")" "$(basename "$src")" 2>/dev/null || \
            echo "backup: warning - failed to archive $name" >&2
        else
          echo "backup: skipping $name (directory $src not found)"
        fi
      }

      ${lib.optionalString cfg.includeGlobeHistory ''
        backup_dir_if_exists "${uCfg.stateDir}/globe_history" "globe_history"
      ''}

      backup_dir_if_exists "${uCfg.stateDir}/graphs1090" "graphs1090"

      ${lib.optionalString (uCfg.sidecars.enable && uCfg.sidecars.planefinder.enable) ''
        backup_dir_if_exists "${uCfg.sidecars.planefinder.stateDir}" "planefinder"
      ''}

      ${lib.optionalString (uCfg.sidecars.enable && uCfg.sidecars.skystats.enable) ''
        if docker exec skystats-db pg_dump -U "${uCfg.sidecars.skystats.dbUser}" "${uCfg.sidecars.skystats.activeDbName}" > "$BACKUP_DIR/skystats.sql" 2>/dev/null; then
          gzip "$BACKUP_DIR/skystats.sql"
          echo "backup: PostgreSQL dump for skystats completed"
        else
          echo "backup: skipping skystats PostgreSQL dump (container not reachable)"
          rm -f "$BACKUP_DIR/skystats.sql"
        fi
      ''}

      if [ "$REMOTE" = "1" ]; then
        echo "backup: syncing to remote $DESTINATION"
        rsync -az "$BACKUP_DIR" "$DESTINATION/" || \
          echo "backup: warning - rsync to $DESTINATION failed" >&2
        rm -rf "$TEMP_DIR"
      fi

      # Prune old backups
      if [ "$REMOTE" = "0" ] && [ "$RETAIN_DAYS" -gt 0 ]; then
        echo "backup: pruning backups older than $RETAIN_DAYS days"
        find "$DESTINATION" -maxdepth 1 -name 'adsb-backup-*' -type d -mtime +"$RETAIN_DAYS" -exec rm -rf {} + 2>/dev/null || true
      fi

      echo "backup: completed"
    '';
  };
in {
  options.services.adsb.backup = {
    enable = lib.mkEnableOption "ADS-B state backup service";

    schedule = lib.mkOption {
      type = with lib.types; str;
      default = "daily";
      example = "weekly";
      description = "Systemd calendar schedule for backups.";
    };

    destination = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/adsb/backups";
      example = "user@backup-host:/backups/adsb";
      description = "Local directory path or rsync remote target (user@host:/path) for backups.";
    };

    retainDays = lib.mkOption {
      type = with lib.types; ints.between 0 365;
      default = 14;
      description = "Number of days to retain local backups. Set to 0 to disable pruning.";
    };

    includeGlobeHistory = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "Include globe_history in backups. This can be very large (gigabytes).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = uCfg.enable;
        message = "services.adsb.backup requires services.adsb.ultrafeeder.enable = true.";
      }
    ];

    systemd.tmpfiles.rules = lib.optionals (! lib.hasInfix ":" cfg.destination) [
      "d ${cfg.destination} 0755 root root -"
    ];

    systemd.services.adsb-backup = {
      description = "ADS-B state backup";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${backupScript}/bin/adsb-backup";
      };
    };

    systemd.timers.adsb-backup = {
      description = "Run ADS-B state backup on schedule";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = cfg.schedule;
        Persistent = true;
        RandomizedDelaySec = "1h";
      };
    };
  };
}
