#!/usr/bin/env python3
"""Merge an evaluated adapter on CPU; produce a reproducible Ollama import bundle."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from train import BASE, REVISION
from artifacts import adapter_digest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--adapter", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--llama-cpp", required=True, help="Pinned llama.cpp checkout with converter and built llama-quantize")
    args = parser.parse_args()
    report = json.loads(Path(args.report).read_text())
    if not report.get("promotion_allowed") or report.get("revision") != REVISION or report.get("adapter_sha256") != adapter_digest(args.adapter):
        parser.error("a passing evaluation report for this exact adapter is required")
    import torch
    from transformers import AutoModelForCausalLM, AutoTokenizer
    from peft import PeftModel
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    llama = Path(args.llama_cpp).resolve()
    revision = subprocess.check_output(["git", "-C", str(llama), "rev-parse", "HEAD"], text=True).strip()
    model = AutoModelForCausalLM.from_pretrained(BASE, revision=REVISION, torch_dtype=torch.float32, device_map={"": "cpu"})
    model = PeftModel.from_pretrained(model, args.adapter).merge_and_unload()
    model.to(torch.float16).save_pretrained(output / "merged", safe_serialization=True)
    AutoTokenizer.from_pretrained(BASE, revision=REVISION).save_pretrained(output / "merged")
    # Release merged weights before starting the converter under the 6 GB RAM cap.
    del model
    import gc
    gc.collect()
    import sys
    subprocess.run([sys.executable, str(llama / "convert_hf_to_gguf.py"), str(output / "merged"), "--outfile", str(output / "model-f16.gguf"), "--outtype", "f16"], check=True)
    subprocess.run([str(llama / "build/bin/llama-quantize"), str(output / "model-f16.gguf"), str(output / "model-q4_k_m.gguf"), "Q4_K_M"], check=True)
    (output / "Modelfile").write_text("FROM ./model-q4_k_m.gguf\nPARAMETER num_ctx 2048\nPARAMETER temperature 0\n")
    with (output / "model-q4_k_m.gguf").open("rb") as stream:
        gguf_digest = hashlib.file_digest(stream, "sha256").hexdigest()
    manifest = {"base": BASE, "base_revision": REVISION, "llama_cpp_revision": revision,
                "gguf_sha256": gguf_digest,
                "evaluation": report, "requires_quantized_evaluation": True}
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2))
    print("Exported candidate. Import under a new name, evaluate the GGUF, and only then change the serving model.")


if __name__ == "__main__":
    main()
