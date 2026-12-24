[ADSB-NIX](../README.md) / [Operations](OPERATIONS.md) / Ollama

# Local models on a receiver

Start with the receiver running normally. Record CPU use, available memory, readsb's message rate and sample loss. Use those readings to decide how much capacity to give local inference. Keep the decoder responsive during a model load and a long request.

## Choose a model

New projects leave local inference off. Open **AI & ML** to choose Ollama, resource limits, model and automatic downloads. Check the requested model's license, disk and memory requirements. The station starts with `qwen3:0.6b` selected. The [host configuration](../hosts/adsb-station/station.nix) also lists models for automatic pulls. Review that list before enabling downloads on a small machine.

Use the smallest model that gives acceptable summaries on your own examples. Quantization, context length and concurrent requests affect memory use. Compare output against the original receiver metrics, particularly for counts, units and timestamps. The deterministic exporter can run independently of Ollama.

## Configure a separate host

For a custom NixOS module, the following example selects one model and permits a download. When using the generated station project, edit the profile through the dashboard to avoid conflicting settings.

```nix
services.adsb.ollama = {
  enable = true;
  storageDir = "/var/lib/ollama";
  models = [ "qwen3:0.6b" ];
  autoPull = true;
};
```

The container publishes port 11434 on [loopback](https://docs.docker.com/engine/network/port-publishing/). New projects keep `services.adsb.ollama.exposeViaCaddy` off. Turning it on makes the model API available through a separate host on the LAN. Dashboard authentication does not protect that route. Review the proxy, firewall and who can make requests before granting access.

## Verify the service

On the receiver, check the running container and installed models.

```sh
systemctl status docker-ollama --no-pager
curl -fsS http://127.0.0.1:11434/api/tags | jq '.models[].name'
```

If you manage downloads yourself, use `ollama pull qwen3:0.6b` with the local CLI configured for this server. Recheck CPU, memory, lost samples and dashboard responsiveness after a request. Reduce limits or disable inference if reception suffers.

## Optional tools

Use the [analytics and MCP guide](OLLAMA_AI_INTEGRATION.md) for exporter metrics and command permissions. OpenClaw has its own configuration and authentication. Enable it separately only after reviewing device access, credentials and outbound requests. Keep tokens, exact coordinates and private station logs out of prompts.

[Training a local model](ADSB_MODEL_TRAINING.md) requires additional hardware and an explicit host configuration.
