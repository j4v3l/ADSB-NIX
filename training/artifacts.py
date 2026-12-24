"""Stable artifact identities used to bind evaluations to exported weights."""
import hashlib
from pathlib import Path


def adapter_digest(directory):
    digest = hashlib.sha256()
    paths = sorted(Path(directory).glob("adapter*"))
    if not any(p.suffix == ".safetensors" for p in paths):
        raise ValueError("adapter weights are missing")
    for path in paths:
        if path.is_file():
            digest.update(path.name.encode())
            with path.open("rb") as stream:
                while chunk := stream.read(1024 * 1024):
                    digest.update(chunk)
    return digest.hexdigest()
