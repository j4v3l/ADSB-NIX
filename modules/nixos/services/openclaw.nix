{
  config,
  lib,
  pkgs,
  ...
}: {
  # OpenClaw gateway container
  #
  # Notes:
  # - OpenClaw listens on port 18789 for gateway connections.
  # - The recommended onboarding flow is to use the `openclaw onboard --install-daemon`
  #   CLI on the host to perform initial device registration; this module does not run
  #   the onboarding CLI automatically.
  options.services.openclaw = {
    enable = lib.mkEnableOption "OpenClaw gateway container";

    image = lib.mkOption {
      type = lib.types.str;
      default = "ghcr.io/openclaw/openclaw:latest";
      description = "OCI image to run for OpenClaw.";
    };

    port = lib.mkOption {
      type = with lib.types; port;
      default = 18789;
      description = "Host port mapping for the OpenClaw gateway (container listens on 18789).";
    };

    hostNetwork = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Run OpenClaw container with host networking so loopback-bound gateway traffic is reachable from local reverse proxies (e.g. Caddy).";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/openclaw";
      description = "Directory on the host to persist OpenClaw state/config (mapped to /home/node/.openclaw).";
    };

    extraOptions = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Extra OCI runtime options for the OpenClaw container.";
    };

    controlUi = {
      allowedOrigins = lib.mkOption {
        type = with lib.types; listOf str;
        default = [];
        description = "Allowed browser origins for Control UI websocket connections (e.g. http://openclaw.adsb.local).";
      };

      autoDetectPrimaryIpOrigin = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "When true, run a oneshot helper that appends the station primary IPv4 origin to gateway.controlUi.allowedOrigins.";
      };

      allowInsecureAuth = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Allow Control UI auth on non-secure contexts (HTTP).";
      };

      dangerouslyDisableDeviceAuth = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Disable Control UI device identity requirements for insecure contexts.";
      };
    };
    trustedProxies = lib.mkOption {
      type = with lib.types; listOf str;
      default = [];
      description = "Trusted proxy addresses forwarded by reverse proxies (e.g. 127.0.0.1, ::1).";
    };

    defaultModel = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Optional default model id to apply at startup (for example, ollama/llama2:7b).";
    };

    primaryAgent = {
      id = lib.mkOption {
        type = with lib.types; str;
        default = "main";
        description = "Primary agent id whose model should be reconciled declaratively at startup.";
      };

      enforceModel = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "When true and defaultModel is set, force the primary agent model to match defaultModel.";
      };

      restrictToDefaultModel = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "When true and defaultModel is set, keep only that model in agents.defaults.models so interactive sessions do not drift to heavier models.";
      };

      timeoutSeconds = lib.mkOption {
        type = with lib.types; int;
        default = 180;
        description = "Default agent timeout (seconds) written to agents.defaults.timeoutSeconds for local CPU inference stability.";
      };

      idleTimeoutSeconds = lib.mkOption {
        type = with lib.types; int;
        default = 0;
        description = "LLM idle timeout in seconds for streamed token output. Set 0 to disable default 60s idle aborts for local inference.";
      };

      skipBootstrap = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "When true, skip large bootstrap prompt injection for lower-latency local inference.";
      };

      contextTokens = lib.mkOption {
        type = with lib.types; int;
        default = 16000;
        description = "Agent context token budget for local inference speed/stability.";
      };

      minimalWorkspacePrompt = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "When true, replace verbose default workspace prompt files with a minimal ADS-B focused prompt to reduce local model latency/timeouts.";
      };
    };

    profiles = {
      ui = {
        mode = lib.mkOption {
          type = with lib.types; enum ["fast" "full"];
          default = "fast";
          description = "UI chat profile mode. fast enables session fastMode for the UI session key; full disables it.";
        };

        sessionKey = lib.mkOption {
          type = with lib.types; str;
          default = "agent:main:main";
          description = "Session key treated as the UI chat session for fast/full mode reconciliation.";
        };
      };

      deepAnalysis = {
        enable = lib.mkOption {
          type = with lib.types; bool;
          default = true;
          description = "Ensure a dedicated deep-analysis agent entry exists alongside the UI chat profile.";
        };

        agentId = lib.mkOption {
          type = with lib.types; str;
          default = "analysis";
          description = "Agent id for deep-analysis profile runs (e.g. openclaw agent --agent analysis ...).";
        };

        model = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "Model for deep-analysis agent. If null, falls back to services.openclaw.defaultModel.";
        };

        fallbackModel = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "Optional fallback model used when deep-analysis model requests timeout/fail (for example ollama/qwen2.5:1.5b).";
        };

        sessionKey = lib.mkOption {
          type = with lib.types; str;
          default = "agent:analysis:analysis";
          description = "Session key used for deep-analysis profile fastMode reconciliation (always forced to full mode).";
        };
      };
    };

    sessionLocks = {
      cleanupStale = lib.mkOption {
        type = with lib.types; bool;
        default = true;
        description = "When true, remove stale *.jsonl.lock files before starting the gateway to avoid dead lock contention after crashes/restarts.";
      };

      cleanupMaxAgeSeconds = lib.mkOption {
        type = with lib.types; int;
        default = 900;
        description = "Maximum lock-file age to consider stale when no valid owner pid can be verified.";
      };
    };

    ollamaAuth = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Ensure an Ollama auth profile exists in auth-profiles.json for local model usage.";
      };

      profileId = lib.mkOption {
        type = with lib.types; str;
        default = "ollama:local";
        description = "Auth profile id written into auth-profiles.json for Ollama.";
      };

      apiKey = lib.mkOption {
        type = with lib.types; str;
        default = "local-ollama";
        description = "API key value written to the Ollama auth profile (for local gateway/provider wiring).";
      };
    };

    autoOnboard = {
      enable = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "Automatically run OpenClaw CLI onboarding helper on the host.";
      };

      authChoice = lib.mkOption {
        type = with lib.types; str;
        default = "ollama";
        description = "Default auth choice for the onboarding CLI (e.g. 'ollama' or 'custom-api-key').";
      };

      gatewayToken = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Optional gateway token literal used by the onboarding helper.";
      };

      gatewayTokenRefEnv = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Optional environment variable name to read gateway token from at runtime.";
      };

      skipHealth = lib.mkOption {
        type = with lib.types; bool;
        default = false;
        description = "When true, skip health checks during automated onboarding.";
      };

      customApiKey = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Custom API key value used when authChoice is custom-api-key.";
      };

      customBaseUrl = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Optional base URL to pass to the onboarding helper.";
      };

      modelId = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Optional model id to pass to the onboarding helper.";
      };
    };
  };

  config = let
    cfg = config.services.openclaw;
  in
    lib.mkMerge [
      (lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = builtins.hasAttr "oci-containers" config.virtualisation;
            message = "services.openclaw requires virtualisation.oci-containers to be available in the configuration.";
          }
        ];

        # ensure data dir exists with correct permissions via systemd tmpfiles
        systemd.tmpfiles.rules = [
          "d ${toString cfg.dataDir} 0755 1000 1000 -"
        ];

        virtualisation.oci-containers.containers.openclaw = {
          inherit (cfg) image;
          # pull policy is set centrally in images.nix
          cmd = [
            "sh"
            "-lc"
            (
              "set -eu\n"
              + lib.optionalString cfg.sessionLocks.cleanupStale (
                "node -e "
                + lib.escapeShellArg ''
                  const fs = require("fs");
                  const path = require("path");

                  const agentsDir = "/home/node/.openclaw/agents";
                  const maxAgeMs = ${toString cfg.sessionLocks.cleanupMaxAgeSeconds} * 1000;
                  const now = Date.now();

                  const tryParsePid = (raw) => {
                    if (!raw) return null;
                    try {
                      const parsed = JSON.parse(raw);
                      if (parsed && typeof parsed.pid === "number") return parsed.pid;
                    } catch {}
                    const match = raw.match(/\bpid\s*[:=]\s*(\d+)\b/i) || raw.match(/^(\d+)\s*$/);
                    return match ? Number(match[1]) : null;
                  };

                  const pidAlive = (pid) => {
                    if (!Number.isInteger(pid) || pid <= 0) return false;
                    try {
                      process.kill(pid, 0);
                      return true;
                    } catch (err) {
                      if (err && (err.code === "EPERM" || err.code === "EACCES")) return true;
                      return false;
                    }
                  };

                  let removed = 0;

                  let agentNames = [];
                  try {
                    agentNames = fs.readdirSync(agentsDir, { withFileTypes: true })
                      .filter((entry) => entry.isDirectory())
                      .map((entry) => entry.name);
                  } catch {
                    agentNames = [];
                  }

                  for (const agentName of agentNames) {
                    const sessionsDir = path.join(agentsDir, agentName, "sessions");
                    let files = [];
                    try {
                      files = fs.readdirSync(sessionsDir);
                    } catch {
                      continue;
                    }

                    for (const fileName of files) {
                      if (!fileName.endsWith(".jsonl.lock")) continue;
                      const lockPath = path.join(sessionsDir, fileName);
                      let stat = null;
                      try {
                        stat = fs.statSync(lockPath);
                      } catch {
                        continue;
                      }

                      let ownerPid = null;
                      try {
                        const raw = fs.readFileSync(lockPath, "utf8");
                        ownerPid = tryParsePid(raw);
                      } catch {}

                      const staleByPid = ownerPid !== null && !pidAlive(ownerPid);
                      const staleByAge = (now - stat.mtimeMs) > maxAgeMs;

                      if (staleByPid || staleByAge) {
                        try {
                          fs.unlinkSync(lockPath);
                          removed += 1;
                        } catch {}
                      }
                    }
                  }

                  if (removed > 0) {
                    console.log(`openclaw: removed ''${removed} stale session lock(s)`);
                  }
                ''
                + "\n"
              )
              + "openclaw config set gateway.controlUi.allowedOrigins "
              + lib.escapeShellArg (builtins.toJSON cfg.controlUi.allowedOrigins)
              + " --strict-json\n"
              + "openclaw config set gateway.controlUi.allowInsecureAuth "
              + (
                if cfg.controlUi.allowInsecureAuth
                then "true"
                else "false"
              )
              + " --strict-json\n"
              + "openclaw config set gateway.controlUi.dangerouslyDisableDeviceAuth "
              + (
                if cfg.controlUi.dangerouslyDisableDeviceAuth
                then "true"
                else "false"
              )
              + " --strict-json\n"
              + "openclaw config set gateway.trustedProxies "
              + lib.escapeShellArg (builtins.toJSON cfg.trustedProxies)
              + " --strict-json\n"
              + "openclaw config set agents.defaults.timeoutSeconds ${toString cfg.primaryAgent.timeoutSeconds} --strict-json\n"
              + "openclaw config set agents.defaults.llm.idleTimeoutSeconds ${toString cfg.primaryAgent.idleTimeoutSeconds} --strict-json\n"
              + "openclaw config set agents.defaults.skipBootstrap "
              + (
                if cfg.primaryAgent.skipBootstrap
                then "true"
                else "false"
              )
              + " --strict-json\n"
              + "openclaw config set agents.defaults.contextTokens ${toString cfg.primaryAgent.contextTokens} --strict-json\n"
              + lib.optionalString (cfg.defaultModel != null) (
                "openclaw models set "
                + lib.escapeShellArg cfg.defaultModel
                + "\n"
              )
              + lib.optionalString (cfg.primaryAgent.enforceModel && cfg.defaultModel != null) (
                "node -e "
                + lib.escapeShellArg ''
                  const fs = require("fs");
                  const file = "/home/node/.openclaw/openclaw.json";
                  const model = ${builtins.toJSON cfg.defaultModel};
                  const shortModel = model.startsWith("ollama/") ? model.slice("ollama/".length) : model;
                  const agentId = ${builtins.toJSON cfg.primaryAgent.id};
                  const uiMode = ${builtins.toJSON cfg.profiles.ui.mode};
                  const uiSessionKey = ${builtins.toJSON cfg.profiles.ui.sessionKey};
                  const deepEnabled = ${
                    if cfg.profiles.deepAnalysis.enable
                    then "true"
                    else "false"
                  };
                  const deepAgentId = ${builtins.toJSON cfg.profiles.deepAnalysis.agentId};
                  const deepModel = ${builtins.toJSON (
                    if cfg.profiles.deepAnalysis.model != null
                    then cfg.profiles.deepAnalysis.model
                    else cfg.defaultModel
                  )};
                  const deepShortModel = deepModel && deepModel.startsWith("ollama/") ? deepModel.slice("ollama/".length) : deepModel;
                  const deepFallbackModel = ${builtins.toJSON cfg.profiles.deepAnalysis.fallbackModel};
                  const deepFallbackShortModel = deepFallbackModel && deepFallbackModel.startsWith("ollama/") ? deepFallbackModel.slice("ollama/".length) : deepFallbackModel;
                  const deepSessionKey = ${builtins.toJSON cfg.profiles.deepAnalysis.sessionKey};

                  let store = {};
                  try {
                    const raw = fs.readFileSync(file, "utf8");
                    const parsed = JSON.parse(raw);
                    if (parsed && typeof parsed === "object") {
                      store = parsed;
                    }
                  } catch {}

                  if (!store.agents || typeof store.agents !== "object") {
                    store.agents = {};
                  }
                  if (!store.agents.defaults || typeof store.agents.defaults !== "object") {
                    store.agents.defaults = {};
                  }
                  if (!store.agents.defaults.model || typeof store.agents.defaults.model !== "object") {
                    store.agents.defaults.model = {};
                  }
                  store.agents.defaults.model.primary = model;
                  if (${
                    if cfg.primaryAgent.restrictToDefaultModel
                    then "true"
                    else "false"
                  }) {
                    store.agents.defaults.models = { [model]: {} };
                  }

                  const agents = Array.isArray(store.agents.list) ? store.agents.list : [];
                  let found = false;
                  const updated = agents.map((entry) => {
                    if (entry && typeof entry === "object" && entry.id === agentId) {
                      found = true;
                      return { ...entry, model };
                    }
                    return entry;
                  });
                  if (!found) {
                    updated.push({ id: agentId, model });
                  }

                  if (deepEnabled && deepModel) {
                    let deepFound = false;
                    for (let i = 0; i < updated.length; i += 1) {
                      const entry = updated[i];
                      if (entry && typeof entry === "object" && entry.id === deepAgentId) {
                        deepFound = true;
                        updated[i] = { ...entry, model: deepModel };
                      }
                    }
                    if (!deepFound) {
                      updated.push({ id: deepAgentId, model: deepModel });
                    }
                  }

                  store.agents.list = updated;

                  if (deepEnabled && deepFallbackModel) {
                    if (!store.agents.defaults.model || typeof store.agents.defaults.model !== "object") {
                      store.agents.defaults.model = { primary: model };
                    }
                    store.agents.defaults.model.fallbacks = [deepFallbackModel];
                    if (!store.agents.defaults.models || typeof store.agents.defaults.models !== "object") {
                      store.agents.defaults.models = {};
                    }
                    if (!store.agents.defaults.models[deepFallbackModel]) {
                      store.agents.defaults.models[deepFallbackModel] = {};
                    }
                  }

                  const sessionsFile = "/home/node/.openclaw/agents/" + agentId + "/sessions/sessions.json";
                  try {
                    const rawSessions = fs.readFileSync(sessionsFile, "utf8");
                    const parsedSessions = JSON.parse(rawSessions);
                    if (parsedSessions && typeof parsedSessions === "object") {
                      for (const key of Object.keys(parsedSessions)) {
                        const entry = parsedSessions[key];
                        if (entry && typeof entry === "object") {
                          entry.model = shortModel;
                          if (entry.systemPromptReport && typeof entry.systemPromptReport === "object") {
                            entry.systemPromptReport.model = shortModel;
                          }
                        }
                      }

                      if (parsedSessions[uiSessionKey] && typeof parsedSessions[uiSessionKey] === "object") {
                        parsedSessions[uiSessionKey].fastMode = (uiMode === "fast");
                      }

                      if (deepEnabled && parsedSessions[deepSessionKey] && typeof parsedSessions[deepSessionKey] === "object") {
                        parsedSessions[deepSessionKey].fastMode = false;
                        parsedSessions[deepSessionKey].model = deepShortModel || parsedSessions[deepSessionKey].model;
                        if (deepFallbackShortModel) {
                          parsedSessions[deepSessionKey].modelFallbacks = [deepFallbackShortModel];
                        }
                        if (parsedSessions[deepSessionKey].systemPromptReport && typeof parsedSessions[deepSessionKey].systemPromptReport === "object" && deepShortModel) {
                          parsedSessions[deepSessionKey].systemPromptReport.model = deepShortModel;
                        }
                      }

                      fs.writeFileSync(sessionsFile, JSON.stringify(parsedSessions, null, 2));
                    }
                  } catch {}

                  fs.writeFileSync(file, JSON.stringify(store, null, 2));
                ''
                + "\n"
              )
              + lib.optionalString cfg.ollamaAuth.enable (
                "node -e "
                + lib.escapeShellArg ''
                  const fs = require("fs");
                  const dir = "/home/node/.openclaw/agents/main/agent";
                  const file = dir + "/auth-profiles.json";
                  fs.mkdirSync(dir, { recursive: true });

                  let store = { version: 1, profiles: {} };
                  try {
                    const raw = fs.readFileSync(file, "utf8");
                    const parsed = JSON.parse(raw);
                    if (parsed && typeof parsed === "object") {
                      store = parsed;
                    }
                  } catch {}

                  if (typeof store.version !== "number") {
                    store.version = 1;
                  }
                  if (!store.profiles || typeof store.profiles !== "object") {
                    store.profiles = {};
                  }

                  store.profiles[${builtins.toJSON cfg.ollamaAuth.profileId}] = {
                    type: "api_key",
                    provider: "ollama",
                    key: ${builtins.toJSON cfg.ollamaAuth.apiKey}
                  };

                  fs.writeFileSync(file, JSON.stringify(store, null, 2));
                ''
                + "\n"
              )
              + lib.optionalString cfg.primaryAgent.minimalWorkspacePrompt (
                "mkdir -p /home/node/.openclaw/workspace\n"
                + "cat > /home/node/.openclaw/workspace/AGENTS.md <<'EOF'\n"
                + "You are an ADS-B station analytics assistant.\n"
                + "Focus on aviation telemetry analysis, anomaly explanation, flight destination summaries, and ghost-plane indicators.\n"
                + "Prefer concise answers and avoid unnecessary tool usage.\n"
                + "EOF\n"
                + "rm -f /home/node/.openclaw/workspace/SOUL.md /home/node/.openclaw/workspace/TOOLS.md /home/node/.openclaw/workspace/IDENTITY.md /home/node/.openclaw/workspace/USER.md /home/node/.openclaw/workspace/HEARTBEAT.md /home/node/.openclaw/workspace/BOOTSTRAP.md\n"
              )
              + "exec node openclaw.mjs gateway --allow-unconfigured --port ${toString cfg.port}\n"
            )
          ];
          ports = lib.optionals (!cfg.hostNetwork) ["${toString cfg.port}:${toString cfg.port}"];
          volumes = ["${toString cfg.dataDir}:/home/node/.openclaw"];
          extraOptions = (lib.optionals cfg.hostNetwork ["--network=host"]) ++ cfg.extraOptions;
        };
      })

      (lib.mkIf cfg.autoOnboard.enable (let
        containerService = "${config.virtualisation.oci-containers.backend}-openclaw.service";
        openclawOnboardScript = pkgs.writeShellScriptBin "openclaw-onboard" ''
          #!/usr/bin/env bash
          set -euo pipefail

          args=(onboard --non-interactive --install-daemon --mode local --auth-choice "${cfg.autoOnboard.authChoice}")

          if [ "${toString cfg.autoOnboard.skipHealth}" = "true" ]; then
            args+=(--skip-health)
          fi

          if [ -n "${toString cfg.autoOnboard.gatewayTokenRefEnv}" ]; then
            args+=(--gateway-auth token --gateway-token-ref-env "${toString cfg.autoOnboard.gatewayTokenRefEnv}")
          elif [ -n "${toString (cfg.autoOnboard.gatewayToken or "")}" ]; then
            args+=(--gateway-auth token --gateway-token "${toString (cfg.autoOnboard.gatewayToken or "")}")
          fi

          if [ -n "${toString cfg.autoOnboard.customApiKey}" ]; then
            # Use environment-backed secret ref mode; CUSTOM_API_KEY will be exported by systemd service Environment
            args+=(--auth-choice custom-api-key --secret-input-mode ref --custom-api-key "''${CUSTOM_API_KEY:-}")
          fi

          if [ -n "${toString cfg.autoOnboard.customBaseUrl}" ]; then
            args+=(--custom-base-url "${toString cfg.autoOnboard.customBaseUrl}")
          fi

          if [ -n "${toString cfg.autoOnboard.modelId}" ]; then
            args+=(--custom-model-id "${toString cfg.autoOnboard.modelId}")
          fi

          # Use an existing CLI if available; otherwise use npm/npx ephemeral execution.
          if command -v openclaw >/dev/null 2>&1; then
            runner=(openclaw)
          elif command -v npx >/dev/null 2>&1; then
            runner=(npx -y openclaw@latest)
          elif command -v npm >/dev/null 2>&1; then
            runner=(npm exec --yes openclaw@latest --)
          else
            echo "openclaw: CLI not available; skipping auto-onboard" >&2
            exit 0
          fi

          # Execute onboarding
          if ! "''${runner[@]}" "''${args[@]}"; then
            echo "openclaw: onboarding failed; continuing without blocking activation" >&2
            exit 0
          fi
        '';
      in {
        environment.systemPackages = [pkgs.nodejs openclawOnboardScript];

        systemd.services.openclaw-onboard = {
          description = "OpenClaw CLI automated onboarding";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target" containerService];
          path = [pkgs.nodejs pkgs.coreutils pkgs.gnugrep pkgs.gawk pkgs.findutils];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${openclawOnboardScript}/bin/openclaw-onboard";
            Environment = lib.concatStringsSep "\n" (
              (lib.optionals (cfg.autoOnboard.gatewayToken != null) [
                ("OPENCLAW_GATEWAY_TOKEN=" + toString cfg.autoOnboard.gatewayToken)
              ])
              ++ (lib.optionals (cfg.autoOnboard.customApiKey != null) [
                ("CUSTOM_API_KEY=" + toString cfg.autoOnboard.customApiKey)
              ])
            );
            SuccessExitStatus = [0];
          };
          wants = ["network-online.target" containerService];
        };
      }))

      (lib.mkIf (cfg.enable && cfg.controlUi.autoDetectPrimaryIpOrigin) (let
        containerService = "${config.virtualisation.oci-containers.backend}-openclaw.service";
        runtimeBin =
          if config.virtualisation.oci-containers.backend == "docker"
          then "${pkgs.docker}/bin/docker"
          else "${pkgs.podman}/bin/podman";
        setOriginsScript = pkgs.writeShellScriptBin "openclaw-set-origins" ''
          #!/usr/bin/env bash
          set -eu

          runtime="${runtimeBin}"
          if [ ! -x "$runtime" ]; then
            runtime="$(command -v docker || command -v podman || true)"
          fi
          if [ -z "$runtime" ]; then
            echo "openclaw-set-origins: no docker/podman runtime found; skipping" >&2
            exit 0
          fi

          container="openclaw"
          found=0

          for i in $(seq 1 60); do
            if $runtime ps --filter name=$container --format '{{.Names}}' | grep -q ^$container$; then
              found=1
              break
            fi
            sleep 1
          done

          if [ "$found" -ne 1 ]; then
            echo "openclaw-set-origins: container $container not running; skipping" >&2
            exit 0
          fi

          ip=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n1 || true)
          if [ -z "$ip" ]; then
            echo "openclaw-set-origins: no primary IP found, skipping" >&2
            exit 0
          fi

          origin="http://$ip"
          json=$(jq -n --arg o1 "http://127.0.0.1" --arg o2 "$origin" '[ $o1, $o2 ]')

          echo "Setting OpenClaw allowed origins: $json"
          $runtime exec "$container" sh -c \
            "openclaw config set gateway.controlUi.allowedOrigins --strict-json '$json' || true"
        '';
      in {
        environment.systemPackages = [pkgs.jq pkgs.docker pkgs.podman setOriginsScript];

        systemd.services.openclaw-set-origins = {
          description = "Detect station IP and register OpenClaw control UI allowed origin";
          wantedBy = ["multi-user.target"];
          after = ["network-online.target" containerService];
          path = [pkgs.docker pkgs.podman pkgs.jq pkgs.iproute2 pkgs.coreutils pkgs.gnugrep pkgs.gawk];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${setOriginsScript}/bin/openclaw-set-origins";
            SuccessExitStatus = [0];
          };
          wants = ["network-online.target" containerService];
        };
      }))
    ];
}
