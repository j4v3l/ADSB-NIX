"""Prepare a source-only export without copying a station, its identities or Git history."""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "dashboard"))

from community import install_template, station_defaults
from station_profile import PROFILE, SECRETS

# New root-level files require a deliberate publication decision. Host and
# encryption inputs are generated, never copied, even if tracked in Git.
TOP = {
    ".dockerignore",
    ".editorconfig",
    ".envrc",
    ".gitattributes",
    ".gitignore",
    ".gitleaks.toml",
    ".pre-commit-config.yaml",
    "CODE_OF_CONDUCT.md",
    "CONTRIBUTING.md",
    "Justfile",
    "LICENSE",
    "README.md",
    "SECURITY.md",
    "SUPPORT.md",
    "default.nix",
    "flake.lock",
    "flake.nix",
    "statix.toml",
}
CODE = {
    ".github",
    "autogain",
    "colmena",
    "dashboard",
    "docs",
    "grafana",
    "homes",
    "ml",
    "modules",
    "monitoring",
    "pkgs",
    "scripts",
    "tests",
    "training",
    "web",
}
HOST = {
    PROFILE.parent / name
    for name in ("station.nix", "profile.nix", "dashboard-profile.nix", "secrets.nix")
}
FIXTURES = {Path("tests/fixtures/station") / path for path in (PROFILE, SECRETS)}
SOURCE_TYPES = {
    ".css",
    ".html",
    ".js",
    ".json",
    ".md",
    ".mjs",
    ".nix",
    ".patch",
    ".py",
    ".sh",
    ".svelte",
    ".svg",
    ".ts",
    ".yml",
}
ASSETS = {
    "docs/screenshots/station-traffic.mp4",
    "docs/screenshots/station-preferences.mp4",
    "web/station-dashboard/static/marks/ads-b-exchange.png",
    "web/station-dashboard/static/marks/flightaware.png",
    "web/station-dashboard/static/marks/LICENSE.txt",
    "web/station-dashboard/static/marks/NOTICE.txt",
}
PRIVATE = re.compile(
    r"(^|/)(\.env(?:\..*)?|\.sops\.yaml|\.dashboard-base|id_(?:rsa|ed25519)|"
    r"secrets?|credentials?|private|\.ssh|keys\.txt|community\.json|hardware-configuration[^/]*|station\.json|"
    r"node_modules|__pycache__|\.venv|\.svelte-kit|test-results|playwright-report|build|dist|work)"
    r"(/|$)|\.(?:key|pem|pfx|p12|sqlite3?|db|log|bak|bk|age|local\.\w+|dec\.ya?ml|plaintext\.ya?ml)$",
    re.IGNORECASE,
)
EMPTY = "# Public template only. Run just dashboard-new to create a private station.\n"


def tracked():
    top = subprocess.check_output(
        ["git", "rev-parse", "--show-toplevel"], cwd=ROOT, text=True
    )
    if Path(top.strip()).resolve() != ROOT:
        raise SystemExit("Run from a complete, separate Git checkout.")
    data = subprocess.check_output(["git", "ls-files", "-z", "--cached"], cwd=ROOT)
    return {Path(os.fsdecode(f)) for f in data.split(b"\0") if f}


def allowed(path):
    if path.is_absolute() or ".." in path.parts or not path.parts:
        return False
    if path in HOST or path in FIXTURES or str(path) in TOP or str(path) in ASSETS:
        return True
    if path.parts[0] not in CODE or PRIVATE.search(path.as_posix()):
        return False
    if any(part.startswith(".") for part in path.parts[1:]):
        return False
    return (
        path.suffix in SOURCE_TYPES
        or path.name in {"Dockerfile", "Dockerfile.export", "requirements.txt"}
        or (
            path.parent == Path("docs/screenshots")
            and re.fullmatch(r"station-[a-z0-9-]+\.png", path.name) is not None
        )
    )


def prepare(paths, dest):
    for path in sorted(paths):
        if not allowed(path):
            continue
        src = ROOT / path
        if not src.is_file() or src.resolve() != src:
            raise SystemExit(f"Refusing a missing file or symbolic link: {path}")
        target = dest / path
        target.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(src, target)
        target.chmod(0o755 if src.stat().st_mode & 0o111 else 0o644)

    install_template(dest)
    (dest / PROFILE).write_text(
        json.dumps(station_defaults(dest, "station"), indent=2) + "\n"
    )
    (dest / SECRETS).parent.mkdir()
    (dest / SECRETS).write_text(EMPTY)


def verify(paths, dest):
    files = {p.relative_to(dest) for p in dest.rglob("*") if p.is_file()}
    # Never echo sensitive contents or a diff to a public build log.
    changes = paths ^ files
    for path in paths & files:
        file = ROOT / path
        if file.resolve() != file or file.read_bytes() != (dest / path).read_bytes():
            changes.add(path)
    if changes:
        raise SystemExit(
            "Not a public source tree. Review these paths:\n"
            + "\n".join(str(p) for p in sorted(changes))
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument(
        "--output", type=Path, help="New directory for review, never overwritten"
    )
    group.add_argument(
        "--check", action="store_true", help="Verify a clean public checkout"
    )
    args = parser.parse_args()
    paths = tracked()
    if args.check:
        with tempfile.TemporaryDirectory() as work:
            dest = Path(work)
            prepare(paths, dest)
            verify(paths, dest)
        print("Tracked files match the public template.")
        return
    output = args.output.absolute()
    if os.path.lexists(output):
        parser.error("Choose a new output path. Existing files are never replaced.")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as work:
        dest = Path(work) / "source"
        dest.mkdir()
        prepare(paths, dest)
        dest.rename(output)
    print(f"Review the independent source tree in {output}")
    print(
        "Inspect all new code and images before starting a fresh Git repository there."
    )


if __name__ == "__main__":
    main()
