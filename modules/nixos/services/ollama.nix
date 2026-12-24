{
  config,
  lib,
  pkgs,
  ...
}: {
  options.services.adsb.ollama = {
    enable = lib.mkEnableOption "Ollama local model server container";

    exposeViaCaddy = lib.mkEnableOption "access to the Ollama API through the station's Caddy host";

    containerName = lib.mkOption {
      type = with lib.types; str;
      default = "ollama";
      description = "Container name used by virtualisation.oci-containers.containers.";
    };

    image = lib.mkOption {
      type = with lib.types; str;
      default = "ollama/ollama:latest";
      description = "Ollama container image reference.";
    };

    port = lib.mkOption {
      type = with lib.types; port;
      default = 11434;
      description = "Host port to bind the Ollama API (container listens on 11434).";
    };

    storageDir = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/ollama";
      description = "Persistent storage directory for Ollama models and state (mounted into container).";
    };

    models = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "List of model ids to ensure are available (e.g. ['small-model']). If non-empty and autoPull is true, the module will attempt to pull them into the running Ollama instance.";
    };

    autoPull = lib.mkOption {
      type = with lib.types; bool;
      default = false;
      description = "When true, attempt to pull models from `services.adsb.ollama.models` into the running Ollama instance using the container runtime exec.";
    };

    autoRecommend = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "When true, compute a conservative recommendedModel based on provided hardware hints (arch/ram/pref).";
      };

      arch = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Optional architecture hint (x86_64 or aarch64). If null, configuration system will be used when possible.";
      };

      ramGB = lib.mkOption {
        type = with lib.types; nullOr int;
        default = null;
        description = "Approximate RAM in GB to use when recommending models.";
      };

      pref = lib.mkOption {
        type = with lib.types; enum ["small" "balanced" "high"];
        default = "small";
        description = "Preference for recommended model size: small (quantized), balanced, or high (quality).";
      };
    };

    extraOptions = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Extra OCI runtime options for the Ollama container.";
    };

    resourceLimits = lib.mkOption {
      type = with lib.types; attrsOf types.anything;
      default = {
        memory = null;
        cpus = null;
        shmSize = null;
      };
      description = ''
        Optional resource limits for the Ollama container. Supported keys:
        - `memory` (string) e.g. "12g"
        - `cpus` (int) e.g. 4
        - `shmSize` (string) e.g. "1g"
        These are translated to the appropriate Docker/Podman flags and
        appended to `extraOptions` for the container runtime.
      '';
    };

    recommendedModel = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Optional recommended model id to expose to other modules (if null and `models` non-empty the first model is used).";
    };

    # Maximum context length to expose to the Ollama server process (characters/tokens
    # depending on Ollama). This will be set as `OLLAMA_CONTEXT_LENGTH` in the
    # container environment so clients and the server can agree on the context size.
    contextLength = lib.mkOption {
      type = with lib.types; int;
      default = 8192;
      description = "OLLAMA_CONTEXT_LENGTH value to pass to the Ollama container environment.";
    };
  };

  config = let
    cfg = config.services.adsb.ollama;
    # Do not resolve services.adsb.images at top-level to avoid module evaluation cycles;
    # any pull-policy wiring is handled centrally in modules/nixos/services/images.nix.
    containerService = "${config.virtualisation.oci-containers.backend}-${cfg.containerName}.service";
    selectedModel =
      if cfg.recommendedModel != null
      then cfg.recommendedModel
      else if cfg.models != []
      then lib.head cfg.models
      else null;
    openclawDefaultModel =
      if selectedModel == null
      then null
      else if lib.hasPrefix "ollama/" selectedModel
      then selectedModel
      else "ollama/${selectedModel}";
    runtimeBin =
      if config.virtualisation.oci-containers.backend == "docker"
      then "${pkgs.docker}/bin/docker"
      else "${pkgs.podman}/bin/podman";
  in
    lib.mkMerge [
      (lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = (!config.services.openclaw.enable) || (cfg.contextLength >= 16000);
            message = "services.adsb.ollama.contextLength must be >= 16000 when services.openclaw.enable is true.";
          }
        ];

        virtualisation.oci-containers.containers.${cfg.containerName} = let
          _limitOpts = lib.filter (x: x != null) [
            (
              if cfg.resourceLimits.memory != null
              then "--memory=" + toString cfg.resourceLimits.memory
              else null
            )
            (
              if cfg.resourceLimits.cpus != null
              then "--cpus=" + toString cfg.resourceLimits.cpus
              else null
            )
            (
              if cfg.resourceLimits.shmSize != null
              then "--shm-size=" + toString cfg.resourceLimits.shmSize
              else null
            )
          ];
          containerExtraOptions = cfg.extraOptions ++ _limitOpts;
        in {
          inherit (cfg) image;
          # pull policy centrally managed by services.adsb.images module
          ports = ["127.0.0.1:${toString cfg.port}:11434"];
          volumes = ["${toString cfg.storageDir}:/root/.ollama"];
          environment = lib.filterAttrs (_: v: v != null) {
            OLLAMA_CONTEXT_LENGTH = toString cfg.contextLength;
            OLLAMA_LLM_LIBRARY = "cpu";
            # Expose thread hint to Ollama if cpus limit set
            OLLAMA_THREADS =
              if cfg.resourceLimits.cpus != null
              then toString cfg.resourceLimits.cpus
              else null;
          };
          extraOptions = containerExtraOptions;
        };

        # ensure storage dir exists
        systemd.tmpfiles.rules = ["d ${toString cfg.storageDir} 0755 root root -"];
      })

      (lib.mkIf (cfg.enable && cfg.autoPull) (let
        script = pkgs.writeShellScriptBin "ollama-pull-models" ''
          #!/usr/bin/env bash
          set -eu
          container="${cfg.containerName}"
          # Prefer docker if available, otherwise podman; fallback to build-time runtime
          runtime="$(command -v docker || command -v podman || echo ${runtimeBin})"

          # wait for API to come up
          for i in $(seq 1 60); do
            if $runtime exec "$container" sh -c 'curl -fsS http://127.0.0.1:11434/api/tags >/dev/null 2>&1' >/dev/null 2>&1; then
              break
            fi
            sleep 1
          done

          for m in ${lib.concatStringsSep " " cfg.models}; do
            echo "ollama: pulling model $m"
            $runtime exec "$container" sh -c "ollama pull $m" || echo "warning: failed to pull $m"
          done
        '';
      in {
        environment.systemPackages = [pkgs.curl pkgs.jq pkgs.docker pkgs.podman script];

        systemd.services.ollama-pull-models = {
          description = "Pull declared Ollama models into the Ollama container";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target" containerService];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${script}/bin/ollama-pull-models";
          };
          wants = ["network-online.target" containerService];
        };
      }))

      (lib.mkIf cfg.enable {
        services.openclaw.autoOnboard = {
          authChoice = lib.mkDefault "ollama";
          customBaseUrl = lib.mkDefault "http://127.0.0.1:${toString cfg.port}";
          modelId = lib.mkDefault selectedModel;
        };

        services.openclaw.defaultModel = lib.mkDefault openclawDefaultModel;
        services.openclaw.primaryAgent.contextTokens = lib.mkDefault (lib.max 16000 cfg.contextLength);
        services.openclaw.ollamaAuth.enable = lib.mkDefault true;
        services.openclaw.ollamaAuth.apiKey = lib.mkDefault "local-ollama";
      })

      (lib.mkIf (cfg.enable && config.services.openclaw.enable) {
        virtualisation.oci-containers.containers.openclaw.dependsOn = [cfg.containerName];
      })

      (lib.mkIf cfg.autoRecommend.enable (let
        computed = let
          inherit (cfg.autoRecommend) pref;
        in
          if pref == "small"
          then "qwen2.5:3b"
          else if pref == "balanced"
          then "qwen2.5:7b"
          else "qwen2.5:14b";
      in {
        services.adsb.ollama.recommendedModel = lib.mkDefault computed;
      }))
    ];
}
