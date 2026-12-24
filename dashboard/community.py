"""Bootstrap a separate station from a trusted, clean project template."""

import json
import os
import re
import shutil
import subprocess
import uuid
from pathlib import Path

from station_profile import (
    CATALOG,
    COMMUNITY,
    PROFILE,
    SECRETS,
    atomic,
    read,
    require,
    sops,
    validate,
)


def station_defaults(root, slug):
    """A fresh receiver never opts into feeds or apps from the demo."""
    catalog = read(root / CATALOG)
    settings = {
        k: field["default"]
        for k, field in catalog["fields"].items()
        if "default" in field
    }
    settings.update(read(root / "dashboard/station-defaults.json"))
    settings["name"] = slug
    for key in (*catalog["feeds"], *catalog["apps"]):
        settings[key] = False
    validate(settings, catalog)
    return {"version": 2, "settings": settings}


def install_template(dest):
    """Replace private deployment entry points with neutral defaults."""
    (dest / PROFILE.parent / "default.nix").write_text(
        "# This entry point is for independent stations.\nimport ./station.nix\n"
    )
    recipes = dest / "Justfile"
    hive = dest / "colmena/default.nix"
    text = recipes.read_text()
    config = hive.read_text()
    for name, fallback in (("HOST", "adsb.local"), ("USER", "adsb")):
        text, count = re.subn(
            rf'env\("ADSB_STATION_{name}", "[^"]+"\)',
            f'env("ADSB_STATION_{name}", "{fallback}")',
            text,
        )
        require(count == 1, f"Review the Justfile ADSB_STATION_{name} default.")
        # Accept both the operator's conditional and the exported fallback.
        # A changed expression must be reviewed before copying a station.
        config, count = re.subn(
            rf'(builtins\.getEnv "ADSB_STATION_{name}"\);\s*in\s*'
            r'if envValue != ""\s*then envValue\s*else )'
            r'(?:if community\s*then "[^"]+"\s*else )?"[^"]+";',
            rf'\g<1>"{fallback}";',
            config,
        )
        require(count == 1, f"Review the Colmena ADSB_STATION_{name} default.")
    recipes.write_text(text)
    hive.write_text(config)


def create(root, slug, platform, public):
    require(
        re.fullmatch(r"[a-z][a-z0-9-]{1,31}", slug),
        "Use a short lowercase project name.",
    )
    require(platform in ["x86_64-linux", "aarch64-linux"])
    require(
        re.fullmatch(r"ssh-ed25519 [A-Za-z0-9+/=]{68}( [^\n\r]+)?", public),
        "Paste your Ed25519 SSH public key.",
    )
    require(
        shutil.which("sops") and shutil.which("age-keygen"),
        "Install SOPS and age first, or launch from nix develop.",
    )
    dest = Path.home() / ".local/share/adsb-nix/stations" / slug
    identity = Path.home() / ".config/adsb-nix" / slug / "keys.txt"
    require(
        not dest.exists() and not identity.exists(),
        "This station already exists. Choose another name.",
    )
    # Whitelist code only. Never clone .git, old disks, SOPS files, user state or build caches.
    files = [
        "flake.nix",
        "flake.lock",
        "default.nix",
        "Justfile",
        "README.md",
        "CONTRIBUTING.md",
        "SECURITY.md",
        "SUPPORT.md",
        "CODE_OF_CONDUCT.md",
        "LICENSE",
        ".gitignore",
        ".pre-commit-config.yaml",
        ".gitleaks.toml",
        ".dockerignore",
        "hosts/adsb-station/station.nix",
        "hosts/adsb-station/dashboard-profile.nix",
        "hosts/adsb-station/profile.nix",
        "hosts/adsb-station/secrets.nix",
    ]
    for directory in (
        "autogain",
        "colmena",
        "dashboard",
        "homes",
        "ml",
        "modules",
        "training",
        "web",
        "monitoring",
        "pkgs",
        "tests",
        "grafana",
        "scripts",
        "docs",
    ):
        for folder, dirs, names in os.walk(root / directory):
            dirs[:] = [
                d
                for d in dirs
                if d
                not in (
                    "node_modules",
                    "__pycache__",
                    "work",
                    "dist",
                    "build",
                    "test-results",
                    "playwright-report",
                )
                and not d.startswith(".")
            ]
            for name in names:
                path = Path(folder) / name
                if (
                    not name.startswith(".")
                    and not path.is_symlink()
                    and (
                        path.suffix
                        in (
                            ".nix",
                            ".py",
                            ".js",
                            ".mjs",
                            ".ts",
                            ".svelte",
                            ".css",
                            ".svg",
                            ".png",
                            ".html",
                            ".sh",
                            ".md",
                            ".patch",
                            ".yml",
                            ".json",
                        )
                        or name
                        in ("Dockerfile", "Dockerfile.export", "requirements.txt")
                        or path.relative_to(root).as_posix()
                        in (
                            "tests/fixtures/station/secrets/adsb-station.yaml",
                            "docs/screenshots/station-traffic.mp4",
                            "web/station-dashboard/static/marks/LICENSE.txt",
                            "web/station-dashboard/static/marks/NOTICE.txt",
                            "docs/screenshots/station-preferences.mp4",
                        )
                    )
                ):
                    files.append(path.relative_to(root))
    for file in files:
        require(
            (root / file).is_file(),
            "Missing template file. Use a complete ADSB-NIX checkout.",
        )
    identity.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    subprocess.run(["age-keygen", "-o", identity], check=True, capture_output=True)
    recipient = subprocess.check_output(
        ["age-keygen", "-y", identity], text=True
    ).strip()
    dest.mkdir(parents=True, mode=0o700)
    for file in files:
        (dest / file).parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(root / file, dest / file)
        # Keep scripts executable without copying read-only Nix store modes
        # onto the editable project files.
        if (root / file).stat().st_mode & 0o100:
            (dest / file).chmod(0o755)
    install_template(dest)
    recipes = dest / "Justfile"
    recipes.write_text(
        recipes.read_text().replace(
            "$HOME/.config/sops/age/keys.txt", f"$HOME/.config/adsb-nix/{slug}/keys.txt"
        )
    )
    atomic(dest / PROFILE, station_defaults(dest, slug))
    atomic(
        dest / COMMUNITY,
        {"platform": platform, "publicKey": " ".join(public.split()[:2]), "id": slug},
    )
    (dest / ".sops.yaml").write_text(
        "creation_rules:\n  - path_regex: secrets/.*\\.ya?ml$\n    age: "
        + recipient
        + "\n"
    )
    (dest / SECRETS.parent).mkdir()
    initial = {"adsb_ultrafeeder_uuid": str(uuid.uuid4()), "adsb_influxdb_token": ""}
    atomic(
        dest / SECRETS,
        sops(
            dest,
            "encrypt",
            "--filename-override",
            str(SECRETS),
            "--input-type",
            "json",
            "--output-type",
            "yaml",
            data=json.dumps(initial).encode(),
        ),
    )
    return {
        "message": f"Created {dest}. Stop this editor and run just dashboard-project there. Back up {identity} privately."
    }
