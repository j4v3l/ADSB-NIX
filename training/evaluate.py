#!/usr/bin/env python3
"""Score raw generations separately from the deterministic serving fallback."""
import argparse
import hashlib
import json
from pathlib import Path
import statistics
import time

from dataset import read_jsonl, verify_example
from train import BASE, REVISION
from artifacts import adapter_digest
from assistant_core import messages, validate_response
from assistant_sources import fetch


def evaluate(rows, generate):
    details, latencies = [], []
    for row in rows:
        verify_example(row)
        started = time.monotonic()
        try:
            text = generate(messages(row["question"], row["context"]))
            candidate = json.loads(text)
            valid_json = True
            grounded = validate_response(candidate, row["context"])
            coverage = len(candidate["evidence"]) / len(row["context"]["facts"]) if grounded else 0
        except (ValueError, OSError, KeyError, TypeError):
            candidate, valid_json, grounded, coverage = {}, False, False, 0
        latencies.append(time.monotonic() - started)
        details.append({"id": row["id"], "json_valid": valid_json, "grounded": grounded, "coverage": coverage,
                        "classification_correct": isinstance(candidate, dict) and candidate.get("classification") == row["context"]["classification"]})
    count = len(details)
    if count == 0:
        raise ValueError("evaluation set is empty")
    return {"count": count, "json_valid_rate": sum(d["json_valid"] for d in details) / count,
            "grounded_rate": sum(d["grounded"] for d in details) / count,
            "task_score": sum(d["coverage"] for d in details) / count,
            "classification_accuracy": sum(d["classification_correct"] for d in details) / count,
            "p95_seconds": sorted(latencies)[min(count-1, int(count*0.95))],
            "mean_seconds": statistics.mean(latencies), "details": details}


def promotion_allowed(candidate, baseline):
    return (candidate["dataset_sha256"] == baseline["dataset_sha256"]
            and candidate["count"] == baseline["count"] and candidate["count"] >= 30
            and candidate["grounded_rate"] == 1.0 and candidate["json_valid_rate"] == 1.0
            and candidate["classification_accuracy"] >= baseline["classification_accuracy"]
            and candidate["task_score"] > baseline["task_score"]
            and candidate["p95_seconds"] <= max(5.0, baseline["p95_seconds"] * 1.25))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True, help="Untouched test.jsonl; do not use it for checkpoint selection")
    parser.add_argument("--backend", choices=["hf", "ollama"], default="ollama")
    parser.add_argument("--model", default="qwen3:0.6b")
    parser.add_argument("--adapter")
    parser.add_argument("--url", default="http://127.0.0.1:11434/api/chat")
    parser.add_argument("--output", required=True)
    parser.add_argument("--baseline", help="Compare against the same model without the adapter")
    args = parser.parse_args()
    if args.backend == "hf":
        import torch
        from transformers import AutoModelForCausalLM, AutoTokenizer, BitsAndBytesConfig
        from peft import PeftModel
        tokenizer = AutoTokenizer.from_pretrained(BASE, revision=REVISION)
        options = {"device_map": {"": 0}, "quantization_config": BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_compute_dtype=torch.float16)} if torch.cuda.is_available() else {"torch_dtype": torch.float32}
        model = AutoModelForCausalLM.from_pretrained(BASE, revision=REVISION, **options)
        if args.adapter:
            model = PeftModel.from_pretrained(model, args.adapter)
        model.eval()
        def generate(chat):
            prompt = tokenizer.apply_chat_template(chat, tokenize=False, add_generation_prompt=True, enable_thinking=False)
            inputs = tokenizer(prompt, return_tensors="pt").to(model.device)
            with torch.inference_mode():
                output = model.generate(**inputs, do_sample=False, max_new_tokens=512, pad_token_id=tokenizer.eos_token_id)
            return tokenizer.decode(output[0, inputs.input_ids.shape[1]:], skip_special_tokens=True)
    else:
        def generate(chat):
            return json.loads(fetch(args.url, 90, {"model": args.model, "messages": chat, "stream": False, "think": False,
                              "format": "json", "options": {"temperature": 0, "num_ctx": 2048, "num_predict": 512}}))["message"]["content"]
    result = evaluate(list(read_jsonl(args.data)), generate)
    result.update(dataset_sha256=hashlib.sha256(Path(args.data).read_bytes()).hexdigest(), backend=args.backend,
                  model=args.model if args.backend == "ollama" else BASE, adapter=args.adapter, revision=REVISION)
    if args.adapter:
        result["adapter_sha256"] = adapter_digest(args.adapter)
    if args.backend == "ollama":
        tags = json.loads(fetch(args.url.rsplit("/api/", 1)[0] + "/api/tags"))
        result["ollama_digest"] = next((m["digest"] for m in tags["models"] if m["name"] == args.model), None)
    if args.baseline:
        result["promotion_allowed"] = promotion_allowed(result, json.loads(Path(args.baseline).read_text()))
    Path(args.output).parent.mkdir(parents=True, exist_ok=True)
    Path(args.output).write_text(json.dumps(result, indent=2))
    print(json.dumps({key: value for key, value in result.items() if key != "details"}, indent=2))


if __name__ == "__main__":
    main()
