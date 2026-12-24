# Local ADS-B model and Discord assistant

This optional workflow fine-tunes `Qwen/Qwen3-0.6B` with QLoRA. The example targets an x86_64 machine with a 4 GB NVIDIA GPU. Ollama runs on CPU while a separate container trains on the GPU. Retraining and model promotion are manual.

## Station configuration

New stations have training disabled. Review the NVIDIA requirements and enable these options only in your private project. Configure SkyFeed separately if you want Discord integration.

```nix
services.adsb.assistant = {
  enable = true;
  collect = true;
  model = "qwen3:0.6b";
};
services.adsb.skyfeedAssistant.enable = true;
services.adsb.training.enable = true; # x86_64 Linux with the NVIDIA GPU only
```

The NVIDIA configuration replaces nouveau with NVIDIA's open kernel module and
enables container-toolkit CDI. Reboot after deployment, then verify `nvidia-smi`.
Keep the prior NixOS generation available for rollback. Review the display driver configuration on machines with multiple GPUs.

The assistant listens only on `127.0.0.1:11435`. A root-owned random credential is
created under `/var/lib/adsb-assistant/token` and supplied to the assistant and
SkyFeed with systemd `LoadCredential`. The credential is not embedded in Nix,
training data, or Discord messages. Root can query it with:

```sh
sudo adsb-assistant-query 'Which flights are visible?'
sudo adsb-assistant-query --scope station 'Check station health'
```

`POST /v1/ask` accepts exactly `question` (1–1000 characters) and `scope`
(`flights` or `station`), with a bearer credential. This is a trusted local-client
interface: SkyFeed, not model text, authorizes station scope. The response has
`answer`, `classification`, `evidence`, `confidence`, `data_window`, and
`missing_data`. Evidence includes source names and collection timestamps.
An adsbdb timestamp describes the lookup, not the age or accuracy of upstream
records; the bridge can serve cached database context.

The 0.6B model selects and orders canonical evidence sentences. The validator
rejects invented prose, altered numbers, unknown evidence, extra fields, or
changed classifications. On rejection or model failure, the API renders the
same evidence deterministically. This deliberately limits linguistic freedom;
it is not a general aviation chatbot. The confidence value is a fixed evidence
completeness ceiling, not a calibrated probability of correctness.

The original `adsb-ai-query` remains compatible. The new CLI is
`adsb-assistant-query`; from the repository, `just ai-query` uses the same API
and supports `--token-file` or `ADSB_ASSISTANT_TOKEN_FILE`.

## Discord

The Nix package override applies `pkgs/skyfeed-assistant.patch` to pinned SkyFeed
v0.1.3, including its tests. The integration supports these commands.

- `/ask question`: public flight answers for members.
- `/diagnose question`: ephemeral station answers for operator/admin bindings
  or Discord administrators. The backend is never called before authorization.
- `@SkyFeed question`: public flight answers in the configured guild. Station
  questions redirect to `/diagnose`. Bot, webhook, DM, replayed, and unrelated
  messages do not trigger inference.

Guild-message events are enabled only when the assistant is configured. Direct
mentions use Discord's mention exception and need no broad message-content
intent. Slash replies defer immediately. One inference runs at a time, with
three waiting requests, a 90-second deadline and a 30-second per-user cooldown.
Replies disable mentions and use SkyFeed's existing bounded, sanitized renderer.
No conversation history is retained or used for training.

## Collect and prepare data

The minute timer stores allowlisted feature windows in
`/var/lib/adsb-training/windows`, retaining 90 days. Calibration/error state and
missing fields remain explicit. Readsb message rate uses its rolling 60-second
window, never counter deltas. UAT aircraft counts are collected, but its
unverified message-rate field is excluded. Exact receiver coordinates, raw
configuration, tokens, Discord messages and upstream adsbdb responses are not
collected.

Generate a 600-example synthetic pilot for review:

```sh
just ai-seed
python3 training/dataset.py review --input training/work/seed-review.jsonl \
  --output training/work/reviewed.jsonl --reviewer 'your-name'
just ai-prepare training/work/reviewed.jsonl
```

Run `review` only after inspecting the examples and labels; it records the
reviewer's attestation and validates all targets. Synthetic route identifiers
are fictional. This dataset teaches structured use of evidence, not a database
of real flights or validated operational anomaly detection.

Convert collected windows into reviewable examples with:

```sh
python3 training/dataset.py telemetry --directory /var/lib/adsb-training/windows \
  --output training/work/telemetry-review.jsonl
```

Concatenate reviewed telemetry and reviewed synthetic JSONL before preparation.
At least ten independent telemetry days are needed for chronological 80/10/10
splits. Synthetic variants sharing a scenario remain in one split. The test set
is reserved for final comparison; validation loss chooses checkpoints.

## Train manually on the station

Run from an ADSB-NIX checkout on the station:

```sh
just ai-image
just ai-check
just ai-smoke
just ai-train
```

The v2 images use PyTorch 2.16 and Transformers 5. Rebuild the trainer with
`just ai-image` and rerun `just ai-check` and `just ai-smoke` after upgrading.
Verify the driver works with the CUDA runtime in the new image. Rebuild the
exporter with `just ai-export-image` before converting an adapter. Start a new
run when switching library versions and keep any older checkpoints separate.

The container pins Python, PyTorch, Transformers, PEFT, bitsandbytes and the base
model revision. The default is NF4 with double quantization, BF16 (FP16 fallback),
rank 8/alpha 16/dropout .05 on q/k/v/o projections, 512 tokens, batch 1,
accumulation 16, gradient checkpointing, disabled KV cache, learning rate 1e-4,
and at most three epochs with validation-loss early stopping. Only assistant
response tokens contribute to the loss. Overlong examples are counted and
excluded, never silently truncated.

The 20-step smoke test records GPU/host memory, GPU temperature, duration and
receiver health. Only an out-of-memory error triggers a fresh rank-4/256-token
retry. Full training requires a passing smoke report for the model revision,
memory profile, PyTorch version and CUDA runtime in use.
Containers are capped at two CPUs and 6 GB host RAM; feeding health is checked
after every optimizer step. A failed health check stops training. Logs/reports
and model caches live under `training/work` (override with
`ADSB_TRAIN_WORK_DIR`). Checkpoints support `just ai-train --resume
/work/run/checkpoint-N`.

For a first synthetic pilot, `just ai-train --epochs 1` runs one epoch; the
default and maximum are three. Do not choose additional training based on test
set failures: revise against training/validation data and reserve a fresh
acceptance set for a later experiment.

### Station measurement with the v1 image, 2026-09-19

The RTX 3050 Ti was verified after the NVIDIA 595.84 driver reboot. CUDA 12.6,
PyTorch 2.7.1 and a bitsandbytes NF4 kernel passed the readiness check. A 20-step
smoke test at rank 8 and 512 padded tokens passed in 313.4 seconds, with 2.29 GiB
peak CUDA reserved memory and 2.66 GiB peak host RSS. All 20 receiver-health
checks passed. No 256-token fallback was needed. These are measured results on
this station, not a guarantee for another GPU or dataset.

The initial 600 synthetic examples have a recorded Codex template/numeric
review, explicitly distinguished from human-reviewed station telemetry. Their
grouped split contains 480 training, 60 validation and 60 held-out examples.
Real telemetry still requires operator review and chronological separation.

## Evaluate, export and roll back

Evaluate raw model generations; deterministic fallback success does not count
as model quality:

```sh
just ai-evaluate --backend hf --data /work/dataset/test.jsonl --output /work/base.json
just ai-evaluate --backend hf --adapter /work/run/adapter \
  --data /work/dataset/test.jsonl --baseline /work/base.json --output /work/adapter.json
just ai-evaluate --backend ollama --model qwen2.5:3b \
  --data /work/dataset/test.jsonl --output /work/reference-3b.json
```

Promotion requires at least 30 held-out cases, all outputs grounded and valid,
improved evidence coverage, no classification regression, and p95 latency within
25% of baseline (with a five-second floor). Reports identify the dataset and
adapter by SHA-256. Synthetic acceptance tests are not proof of accuracy on real
station incidents; continue collecting and reviewing telemetry.

Build the CPU export container, which pins its llama.cpp converter revision:

```sh
just ai-export-image
just ai-export --adapter /work/run/adapter --report /work/adapter.json --output /work/export-v1
just ai-import --export-dir training/work/export-v1 --name adsb-qwen3-0.6b:v1
just ai-evaluate --backend ollama --model qwen3:0.6b \
  --data /work/dataset/test.jsonl --output /work/ollama-base.json
just ai-evaluate --backend ollama --model adsb-qwen3-0.6b:v1 \
  --data /work/dataset/test.jsonl --baseline /work/ollama-base.json --output /work/quantized.json
```

Export verifies the evaluated adapter checksum, merges it into the unquantized
base on CPU, converts to GGUF Q4_K_M, and records the converter commit and GGUF
checksum. Import verifies that checksum and refuses to overwrite an existing
version. Importing creates a candidate; it does not change the serving model.

Import the resulting Modelfile into Ollama under a new versioned name, e.g.
`adsb-qwen3-0.6b:v1`, and repeat the held-out Ollama evaluation against the base
Qwen3 model. Only after that passes should `services.adsb.assistant.model` be
changed to the new name, with `services.adsb.assistant.modelDigest` set to the
evaluated `ollama_digest`. A digest mismatch uses deterministic evidence fallback.
Retain the export manifest, report, Ollama digest and
base models. Roll back by setting the service model to `qwen3:0.6b` or
`qwen2.5:3b`, updating or clearing `modelDigest`, and rebuilding; an unavailable
model always uses evidence fallback.

Inspect `/healthz`, `/metrics`, the `adsb-assistant` Prometheus job and systemd
logs for serving failures. The model has no service-control or receiver-control
tools. Existing deterministic autogain remains authoritative.
