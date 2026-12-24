{
  config,
  lib,
  options,
  ...
}: let
  cfg = config.services.adsb.skyfeedAssistant;
in {
  options.services.adsb.skyfeedAssistant.enable = lib.mkEnableOption "SkyFeed slash-command and mention access to the grounded assistant";
  config = lib.mkIf cfg.enable ({
      assertions = [
        {
          assertion = config.services.adsb.assistant.enable && (config.services.skyfeed.enable or false);
          message = "SkyFeed assistant integration requires SkyFeed and the ADS-B assistant.";
        }
      ];
      systemd.services.skyfeed = {
        after = ["adsb-assistant-credential.service"];
        requires = ["adsb-assistant-credential.service"];
        environment = {
          SKYFEED_ASSISTANT_URL = "http://127.0.0.1:${toString config.services.adsb.assistant.port}";
          SKYFEED_ASSISTANT_TOKEN_FILE = "%d/assistant-token";
        };
        serviceConfig.LoadCredential = ["assistant-token:${config.services.adsb.assistant.tokenFile}"];
      };
    }
    // lib.optionalAttrs (options.services ? skyfeed) {
      services.skyfeed.package = options.services.skyfeed.package.default.overrideAttrs (old: {
        patches = (old.patches or []) ++ [../../../pkgs/skyfeed-assistant.patch];
      });
    });
}
