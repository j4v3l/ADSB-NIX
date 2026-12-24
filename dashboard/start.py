"""Launch the local editor or the strictly simulated demo on loopback."""

import hashlib
import os
import subprocess
import sys
from pathlib import Path

from pair import pair
from station_profile import COMMUNITY, read

root = Path(__file__).resolve().parents[1]
mode = sys.argv[1]
key = hashlib.sha256(str(root).encode()).hexdigest()[:16]
directory = Path.home() / ".local/state/adsb-dashboard" / key
if mode == "pair":
    pair(directory)
    sys.exit(0)
port = int(sys.argv[2])
if mode not in ("project", "demo", "dev") or not 1024 <= port <= 65535:
    sys.exit("Choose project, demo or dev and a nonprivileged port.")
web = root / "web/station-dashboard"
os.chdir(web)
if not (web / "node_modules/.bin/vite").exists():
    subprocess.run(["npm", "ci", "--ignore-scripts"], check=True)
if mode != "dev":
    subprocess.run(["npm", "run", "build"], check=True)
if mode == "project":
    if os.environ.get("ADSB_READSB_DIR"):
        source = (root / os.environ["ADSB_READSB_DIR"]).resolve()
        if not source.is_dir():
            sys.exit("ADSB_READSB_DIR must point to the local readsb JSON directory.")
        os.environ["ADSB_READSB_DIR"] = str(source)
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.environ["DASHBOARD_STATE"] = str(directory)
    if (root / COMMUNITY).is_file():
        slug = read(root / COMMUNITY)["id"]
        os.environ.setdefault(
            "SOPS_AGE_KEY_FILE",
            str(Path.home() / ".config/adsb-nix" / slug / "keys.txt"),
        )
    pair(directory)
origin = f"http://127.0.0.1:{port}"
os.environ.update(
    HOST="127.0.0.1",
    PORT=str(port),
    ORIGIN=origin,
    DASHBOARD_DEMO_USB="1"
    if mode == "demo" and os.environ.get("DASHBOARD_DEMO_USB") == "1"
    else "0",
    DASHBOARD_MODE="project" if mode == "project" else "demo",
)
for var in ("SOCKET_PATH", "LISTEN_PID", "LISTEN_FDS"):
    os.environ.pop(var, None)
page = "#Setup" if "new" in sys.argv else ""
print(f"{mode.title()} · {origin}/dashboard/{page}", flush=True)
if mode == "dev":
    os.execlp("npm", "npm", "run", "dev", "--", "--port", str(port), "--strictPort")
os.execlp("node", "node", "build")
