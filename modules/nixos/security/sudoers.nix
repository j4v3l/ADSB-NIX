# Sudoers and operator access helpers.
#
# Adds configured users to the docker group so they can run docker
# commands without sudo. This is equivalent to typical distro guidance.
{
  config,
  lib,
  ...
}: let
  cfg = config.services.adsb.sudoers;
  userSpec = user: lib.attrByPath [user] null config.users.users;
  userHasType = user: let
    spec = userSpec user;
  in
    spec
    != null
    && ((spec.isNormalUser or false) || (spec.isSystemUser or false));
  invalidUsers = lib.filter (user: !userHasType user) cfg.dockerUsers;
in {
  options.services.adsb.sudoers = {
    enable = lib.mkEnableOption "sudoers defaults and docker access for ADS-B operators";

    wheelNeedsPassword = lib.mkOption {
      type = with lib.types; nullOr bool;
      default = null;
      description = "Override security.sudo.wheelNeedsPassword when set.";
    };

    dockerUsers = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Users to add to the docker group so they can run docker without sudo.";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    (lib.mkIf (cfg.wheelNeedsPassword != null) {
      security.sudo.wheelNeedsPassword = cfg.wheelNeedsPassword;
    })
    {
      assertions =
        map (user: {
          assertion = userHasType user;
          message = "services.adsb.sudoers.dockerUsers includes '${user}', but users.users.${user} must be defined as a normal or system user.";
        })
        invalidUsers;
    }
    {
      users.groups.docker = {};
      users.users = lib.genAttrs cfg.dockerUsers (_: {
        extraGroups = lib.mkAfter ["docker"];
      });
    }
  ]);
}
