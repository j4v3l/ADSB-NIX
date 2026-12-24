#!/usr/bin/env python3
"""Import an evaluated GGUF as a new candidate; never switch the serving model."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ml"))
from assistant_sources import fetch


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--export-dir", required=True)
    parser.add_argument("--name", required=True)
    parser.add_argument("--container", default="ollama")
    parser.add_argument("--url", default="http://127.0.0.1:11434")
    args = parser.parse_args()
    if not re.fullmatch(r"adsb-qwen3-0\.6b:[a-zA-Z0-9_.-]+", args.name):
        parser.error("use a versioned name such as adsb-qwen3-0.6b:v1")
    directory = Path(args.export_dir).resolve()
    manifest = json.loads((directory / "manifest.json").read_text())
    with (directory / "model-q4_k_m.gguf").open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if digest != manifest["gguf_sha256"] or not manifest["evaluation"].get("promotion_allowed"):
        parser.error("GGUF checksum or adapter evaluation failed")
    if any(m["name"] == args.name for m in json.loads(fetch(args.url + "/api/tags"))["models"]):
        parser.error("model name already exists; choose a new version to preserve rollback")
    destination = "/tmp/adsb-import-" + digest[:16]
    subprocess.run(["docker", "exec", args.container, "mkdir", "-p", destination], check=True)
    for name in ["model-q4_k_m.gguf", "Modelfile"]:
        subprocess.run(["docker", "cp", str(directory / name), args.container + ":" + destination + "/" + name], check=True)
    subprocess.run(["docker", "exec", "--workdir", destination, args.container, "ollama", "create", args.name, "-f", "Modelfile"], check=True)
    model = next(m for m in json.loads(fetch(args.url + "/api/tags"))["models"] if m["name"] == args.name)
    manifest["ollama_candidate"] = {"name": args.name, "digest": model["digest"]}
    (directory / "manifest.json").write_text(json.dumps(manifest, indent=2))
    print(json.dumps(manifest["ollama_candidate"]))
    print("Candidate imported. Evaluate the quantized model before changing the assistant model and modelDigest options.")


if __name__ == "__main__":
    main()
