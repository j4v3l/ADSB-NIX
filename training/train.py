#!/usr/bin/env python3
"""Manually started QLoRA; heavy imports are isolated from station services."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import resource
import subprocess
import sys
import time

from dataset import example, read_jsonl, seed, verify_example
from assistant_core import contract, fact

BASE = "Qwen/Qwen3-0.6B"
REVISION = "c1899de289a04d12100db370d81485cdf75e47ca"


def encode_example(tokenizer, row, max_length):
    prefix = tokenizer.apply_chat_template(row["messages"][:2], tokenize=False, add_generation_prompt=True, enable_thinking=False)
    completion = row["messages"][2]["content"] + tokenizer.eos_token
    prefix_ids = tokenizer.encode(prefix, add_special_tokens=False)
    answer_ids = tokenizer.encode(completion, add_special_tokens=False)
    ids = prefix_ids + answer_ids
    if len(ids) > max_length:
        return None  # Never truncate the supervised answer or its grounding facts.
    return {"input_ids": ids, "attention_mask": [1] * len(ids), "labels": [-100] * len(prefix_ids) + answer_ids}


def nvidia():
    result = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.total,memory.used,temperature.gpu", "--format=csv,noheader,nounits"],
                            capture_output=True, text=True, timeout=10, check=True)
    return result.stdout.strip()


def preflight():
    import torch
    import bitsandbytes as bnb
    if not torch.cuda.is_available():
        raise RuntimeError("CUDA is unavailable; install the NVIDIA driver and reboot before training")
    free, total = torch.cuda.mem_get_info()
    if free < 2.8 * 1024**3:
        raise RuntimeError("At least 2.8 GiB free VRAM is required; release other GPU workloads")
    layer = bnb.nn.Linear4bit(64, 64, quant_type="nf4", compute_dtype=torch.float16).cuda()
    layer(torch.randn(1, 64, device="cuda", dtype=torch.float16))
    del layer
    torch.cuda.empty_cache()
    return {"gpu": nvidia(), "cuda": torch.version.cuda, "torch": torch.__version__, "free_bytes": free, "total_bytes": total}


def require_smoke(report, length, rank, hardware):
    expected = {"passed": True, "smoke": True, "base": BASE, "revision": REVISION, "length": length, "rank": rank}
    previous = report.get("hardware") or {}
    if (any(report.get(key) != value for key, value in expected.items())
            or any(previous.get(key) != hardware[key] for key in ("torch", "cuda"))):
        raise ValueError("run just ai-smoke for this model, profile, PyTorch and CUDA version before training")


def run(args):
    import torch
    from transformers import AutoModelForCausalLM, AutoTokenizer, DataCollatorForSeq2Seq, Trainer, TrainingArguments, TrainerCallback, EarlyStoppingCallback
    from peft import LoraConfig, get_peft_model, prepare_model_for_kbit_training
    from transformers import BitsAndBytesConfig
    from datasets import Dataset

    output = Path(args.output)
    output.mkdir(parents=True, exist_ok=True)
    if not args.check:
        (output / "report.json").unlink(missing_ok=True)
    hardware = preflight()
    if args.check:
        print(json.dumps(hardware, indent=2))
        return
    if not args.smoke:
        require_smoke(json.loads(Path(args.smoke_report).read_text()), args.length, args.rank, hardware)
    if args.smoke:
        records = list(seed(120))
        # Very short fixtures also exercise the 256-token emergency memory profile.
        records += [example(f"smoke-{i}", f"smoke-{i}", "Flight count?",
                    contract([fact("n", "synthetic", 0, f"Visible aircraft: {i}.")], "flights", [], 0)) for i in range(12)]
        validation = records[-12:]
    else:
        records = list(read_jsonl(Path(args.data) / "train.jsonl"))
        validation = list(read_jsonl(Path(args.data) / "validation.jsonl"))
        for row in records + validation:
            verify_example(row)
            if not row.get("reviewed_by"):
                raise ValueError("unreviewed example in dataset")
    tokenizer = AutoTokenizer.from_pretrained(BASE, revision=REVISION)
    tokenizer.pad_token = tokenizer.eos_token
    encoded = [e for row in records if (e := encode_example(tokenizer, row, args.length)) is not None]
    encoded_validation = [e for row in validation if (e := encode_example(tokenizer, row, args.length)) is not None]
    if len(encoded) < (4 if args.smoke else 100) or not encoded_validation:
        raise ValueError(f"Only {len(encoded)}/{len(records)} examples fit {args.length} tokens; shorten examples without truncating targets")
    if not args.smoke:
        required = {row["context"]["classification"] for row in records}
        retained = {row["context"]["classification"] for row in records if encode_example(tokenizer, row, args.length) is not None}
        if required != retained:
            raise ValueError("sequence limit removes entire training categories; prepare shorter examples before training")
    dtype = torch.bfloat16 if torch.cuda.is_bf16_supported() else torch.float16
    model = AutoModelForCausalLM.from_pretrained(BASE, revision=REVISION,
        quantization_config=BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_use_double_quant=True, bnb_4bit_compute_dtype=dtype),
        device_map={"": 0}, dtype=dtype, attn_implementation="sdpa")
    model.config.use_cache = False
    model = prepare_model_for_kbit_training(model, use_gradient_checkpointing=True, gradient_checkpointing_kwargs={"use_reentrant": False})
    model = get_peft_model(model, LoraConfig(r=args.rank, lora_alpha=args.rank * 2, lora_dropout=0.05,
        target_modules=["q_proj", "k_proj", "v_proj", "o_proj"], bias="none", task_type="CAUSAL_LM"))
    torch.cuda.reset_peak_memory_stats()

    class Monitor(TrainerCallback):
        def __init__(self):
            self.samples = []

        def on_step_end(self, args, state, control, **kwargs):
            from assistant_sources import fetch
            from prometheus_text import parse_prometheus_metrics
            values = parse_prometheus_metrics(fetch(os.environ.get("ADSB_TRAIN_HEALTH_URL", "http://127.0.0.1:9101/metrics"), 2))
            healthy = values.get("adsb_ml_pipeline_up") == 1 and time.time() - values.get("adsb_ml_last_sample_timestamp", 0) <= 120
            self.samples.append({"step": state.global_step, "gpu": nvidia(), "receiver_healthy": healthy})
            if not healthy:
                raise RuntimeError("receiver health failed during training; stopped to protect feeding")

    monitor = Monitor()
    callbacks = [monitor] + ([] if args.smoke else [EarlyStoppingCallback(early_stopping_patience=1)])
    trainer = Trainer(model=model, args=TrainingArguments(
        output_dir=str(output), per_device_train_batch_size=1, per_device_eval_batch_size=1,
        gradient_accumulation_steps=16, learning_rate=1e-4, num_train_epochs=args.epochs, max_steps=20 if args.smoke else -1,
        bf16=dtype == torch.bfloat16, fp16=dtype == torch.float16, activation_checkpointing=True,
        activation_checkpointing_kwargs={"use_reentrant": False}, optim="paged_adamw_8bit", warmup_steps=0.05,
        eval_strategy="no" if args.smoke else "epoch", save_strategy="steps" if args.smoke else "epoch", save_steps=10,
        load_best_model_at_end=not args.smoke, metric_for_best_model="eval_loss", greater_is_better=False,
        save_total_limit=2, prediction_loss_only=True, label_names=["labels"], logging_steps=1, report_to=[], seed=42, dataloader_num_workers=0),
        train_dataset=Dataset.from_list(encoded), eval_dataset=Dataset.from_list(encoded_validation),
        data_collator=DataCollatorForSeq2Seq(tokenizer, padding="max_length", max_length=args.length, label_pad_token_id=-100), callbacks=callbacks)
    started = time.time()
    trainer.train(resume_from_checkpoint=args.resume or None)
    peak = torch.cuda.max_memory_reserved()
    report = {"passed": True, "base": BASE, "revision": REVISION, "length": args.length, "rank": args.rank,
              "epochs_requested": args.epochs, "steps_completed": trainer.state.global_step,
              "hardware": hardware, "peak_cuda_reserved_bytes": peak, "peak_host_rss_kib": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
              "seconds": time.time() - started, "examples_used": len(encoded), "examples_skipped": len(records) - len(encoded),
              "max_encoded_length": max(len(row["input_ids"]) for row in encoded),
              "samples": monitor.samples, "smoke": args.smoke}
    if not args.smoke:
        trainer.save_model(str(output / "adapter"))
        tokenizer.save_pretrained(str(output / "adapter"))
        report["train_sha256"] = hashlib.sha256((Path(args.data) / "train.jsonl").read_bytes()).hexdigest()
    (output / "report.json").write_text(json.dumps(report, indent=2))
    (output / "failure.json").unlink(missing_ok=True)
    print(json.dumps(report, indent=2))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--smoke", action="store_true")
    parser.add_argument("--length", type=int, choices=[256, 512], default=512)
    parser.add_argument("--rank", type=int, choices=[4, 8], default=8)
    parser.add_argument("--epochs", type=int, choices=[1, 2, 3], default=3)
    parser.add_argument("--output", default="/work/run")
    parser.add_argument("--data", default="/work/dataset")
    parser.add_argument("--smoke-report", default="/work/smoke/report.json")
    parser.add_argument("--resume")
    args = parser.parse_args()
    try:
        run(args)
    except Exception as exc:
        Path(args.output).mkdir(parents=True, exist_ok=True)
        Path(args.output, "failure.json").write_text(json.dumps({"passed": False, "error_type": type(exc).__name__, "error": str(exc)}, indent=2))
        print(f"Training stopped: {exc}", file=sys.stderr)
        # Only OOM gets the smaller-profile retry; never retry driver/health/data errors.
        sys.exit(42 if "out of memory" in str(exc).lower() else 1)


if __name__ == "__main__":
    main()
