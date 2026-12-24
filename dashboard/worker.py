"""Local editor or one validated command per systemd socket connection."""

import fcntl
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import time
from contextlib import suppress
from pathlib import Path

import telemetry
from station_profile import (
    CATALOG,
    COMMUNITY,
    DB_KEY,
    LOCATION,
    PROFILE,
    SECRETS,
    Invalid,
    alternative_inputs,
    atomic,
    check_key,
    decrypt,
    encrypted_keys,
    export,
    fingerprint,
    import_bundle,
    key_ready,
    normalize,
    project_base,
    read,
    require,
    station_position,
    update,
)

PROJECT = Path(__file__).resolve().parents[1]
SOURCE = Path("/etc/adsb-dashboard/source")
DATA = Path("/var/lib/adsb-deploy")
JOB = DATA / "job.json"
CURRENT = Path("/run/current-system")
ALLOWED = Path("/run/adsb-dashboard-allowed")
ARCH = os.environ.get("STATION_ARCH", "x86_64-linux")
BUSY = {"building", "ready", "activating", "testing", "confirming", "reverting"}
ACTIONS = {
    "backup": ("start", "adsb-backup"),
    "check": ("start", "adsb-watchdog"),
    "ml": ("restart", "adsb-ml-exporter"),
    "ai": ("restart", "adsb-ai-exporter"),
    "adsbdb": ("restart", "adsbdb-routeapi"),
}


class BuildFailure(Invalid):
    """A build diagnosis that is safe to display without the command output."""


def command(*args, timeout=45, data=None):
    proc = subprocess.run(
        args,
        input=data if data is not None else b"",
        check=False,
        capture_output=True,
        timeout=timeout,
    )
    if proc.returncode and args[:2] == ("nix", "build"):
        diagnostic = proc.stderr.lower()
        if b"no space left on device" in diagnostic:
            raise BuildFailure(
                "Build failed. Free disk space on the station and try again."
            )
        if (
            b"could not resolve host" in diagnostic
            or b"unable to download" in diagnostic
        ):
            raise BuildFailure(
                "Nix could not download a build dependency. Check the station's network and cache access."
            )
    require(
        proc.returncode == 0,
        "Station command failed. Inspect the affected systemd units.",
    )
    return (
        proc.stdout + proc.stderr if "dry-activate" in args else proc.stdout
    ).decode(errors="replace")


def lock(directory):
    fd = (directory / "lock").open("a")
    fcntl.flock(fd, fcntl.LOCK_EX)
    return fd


def job():
    return read(JOB) if JOB.exists() else {"stage": "idle", "message": ""}


def stage(j, phase, message, **extra):
    j.update(stage=phase, message=message, updated=int(time.time()), **extra)
    if phase == "failed" and "outcome" not in extra:
        j["outcome"] = "failed"
    if phase in ("idle", "failed"):
        j["completedAt"] = time.time_ns() // 1_000_000
    if phase not in ("activating", "testing"):
        j.pop("deadline", None)
    atomic(JOB, j)
    # Only signal a transition. The authenticated state request still filters
    # the job for each role, and a missed event cannot block a deployment.
    if marker := os.environ.get("ADSB_JOB_EVENT"):
        with suppress(OSError):
            Path(marker).touch()


def ancestry(root):
    revision = fingerprint(root)
    if (
        (DATA / "confirmed").exists()
        and (DATA / "confirmed").read_text().strip() == revision
        and (DATA / "ancestry").exists()
    ):
        return read(DATA / "ancestry")
    return [revision]


def state(root, live):
    doc = read(root / PROFILE)
    cat = read(root / CATALOG)
    settings = normalize(doc, cat)
    work = job() if live else {"stage": "idle", "message": ""}
    public = {
        k: work[k]
        for k in ("stage", "message", "deadline", "id", "modified", "units", "outcome")
        if k in work
    }
    if work["stage"] in BUSY and "diff" in work:
        public["diff"] = work["diff"]
    if "outcome" in work:
        public["completedAt"] = work.get("completedAt", work["updated"] * 1000)
    public["undo"] = (
        live
        and (DATA / "previous" / PROFILE).exists()
        and (DATA / "confirmed").is_file()
        and (DATA / "confirmed").read_text().strip() == fingerprint(root)
    )
    keys = encrypted_keys(root) & cat["secrets"].keys()
    return {
        "settings": settings,
        "keys": sorted(keys),
        "locationReady": LOCATION.keys() <= keys
        and (not live or station_position(Path("/run/secrets")) is not None),
        "keyReady": key_ready(root),
        "revision": fingerprint(root),
        "job": public,
        "hardware": (root / PROFILE.parent / "hardware-configuration.nix").is_file(),
        "community": (root / COMMUNITY).exists(),
        "arch": read(root / COMMUNITY)["platform"]
        if (root / COMMUNITY).exists()
        else ARCH,
        "telemetry": receiver_data(live, settings, cat),
    }


def receiver_data(live, settings, catalog):
    if live:
        return telemetry.collect(settings, catalog)
    directory = os.environ.get("ADSB_READSB_DIR")
    return telemetry.local_readsb(Path(directory)) if directory else telemetry.empty()


def test_alert(topic):
    # An HTTP 200 from a web page is not a publish acknowledgement.
    reply = telemetry.fetch(2586, "/" + topic, b"ADSB-NIX dashboard test alert")
    try:
        event = json.loads(reply)
    except (TypeError, ValueError):
        event = None
    require(
        isinstance(event, dict)
        and event.get("event") == "message"
        and event.get("topic") == topic,
        "ntfy did not acknowledge the test alert. Check the ntfy service and saved topic.",
    )
    return {"message": "ntfy accepted the test alert."}


def request(r, live):
    root = SOURCE.resolve(strict=True) if live else PROJECT
    op = r["op"]
    if op == "state":
        return state(root, live)
    if op == "export":
        require(not live or job()["stage"] not in BUSY)
        history = ancestry(root) if live else [project_base(root)]
        return export(root, history[0], history)
    if not live:
        if op == "new":
            from community import create

            return create(PROJECT, r["slug"], r["platform"], r["public"])
        require(op == "prepare", "Live station required.")
        with project_lock(root):
            require(
                fingerprint(root) == r["revision"],
                "Project changed. Reload your draft.",
            )
            update(root, root, r["settings"], r.get("keys", {}))
        return {}
    with lock(DATA):
        j = job()
        if op == "action":
            require(j["stage"] not in BUSY, "Wait for the current deployment.")
            action = r["action"]
            if action == "notify":
                root = SOURCE.resolve(strict=True)
                require(
                    r.get("revision") == fingerprint(root),
                    "Settings changed. Review the saved topic and try again.",
                )
                topic = read(root / PROFILE)["settings"]["topic"]
                return test_alert(topic)
            require(action in ACTIONS)
            verb, unit = ACTIONS[action]
            command("systemctl", "--no-block", verb, unit + ".service")
            return {
                "message": "Action requested. Check the service status for results."
            }
        if op in ("prepare", "undo"):
            require(j["stage"] not in BUSY, "Another deployment is in progress.")
            require(
                fingerprint(root) == r["revision"],
                "Settings changed. Reload your draft.",
            )
            require(
                CURRENT.resolve() == Path("/nix/var/nix/profiles/system").resolve(),
                "Finish the existing system trial before deploying.",
            )
            candidate = DATA / "candidate"
            if candidate.exists():
                shutil.rmtree(candidate)
            shutil.copytree(root, candidate)
            if op == "undo":
                old = DATA / "previous"
                require((old / PROFILE).exists(), "No previous profile.")
                require(
                    (DATA / "confirmed").read_text().strip() == fingerprint(root),
                    "Previous profile is from a different deployment.",
                )
                shutil.copyfile(old / SECRETS, candidate / SECRETS)
                r["settings"] = normalize(read(old / PROFILE), read(root / CATALOG))
                r["keys"] = {}
            before = normalize(read(root / PROFILE), read(root / CATALOG))
            keys = r.get("keys", {})
            rotate = DB_KEY in keys and DB_KEY in encrypted_keys(root)
            if rotate:
                require(
                    len(keys) == 1 and r["settings"] == before,
                    "Rotate the database password in a separate deployment.",
                )
            if op == "undo":
                rotate = decrypt(candidate).get(DB_KEY) != decrypt(root).get(DB_KEY)
            if rotate:
                require(
                    before["skystats"] and r["settings"]["skystats"],
                    "Enable SkyStats first. Restoring a database to an unconfigured password requires manual recovery.",
                )
            update(
                candidate,
                root,
                r["settings"],
                keys,
                live=True,
                rotate=rotate,
                undo=op == "undo",
            )
            changes = [k for k, v in r["settings"].items() if v != before[k]]
            # Only the validated non-secret profile can contribute values to a review.
            diff = {k: [before[k], r["settings"][k]] for k in changes}
            changes += list(r.get("keys", {}))
            if op == "undo":
                changes.append("Previous encrypted credentials")
            j = {
                "id": secrets.token_hex(12),
                "modified": changes,
                "diff": diff,
                "prior": str(CURRENT.resolve()),
                "ancestry": ancestry(root),
                "rotate": rotate,
                "revision": r["revision"],
                "candidate": fingerprint(candidate),
            }
            stage(j, "building", "Validating and building with the locked flake…")
        else:
            require(j.get("id") and j["id"] == r.get("id"), "This review has expired.")
            if op == "cancel" and j["stage"] == "ready":
                ALLOWED.unlink(missing_ok=True)
                stage(j, "idle", "Build discarded.", outcome="discarded")
                return {"id": j["id"]}
            if op == "test" and j["stage"] == "ready":
                require(
                    fingerprint(root) == j["revision"]
                    and str(CURRENT.resolve()) == j["prior"],
                    "The running system changed. Discard this review.",
                )
                stage(
                    j,
                    "activating",
                    "Starting a temporary generation…",
                    deadline=int(time.time() * 1000) + 300000,
                )
            elif (
                op == "confirm"
                and j["stage"] == "testing"
                and j["deadline"] > time.time() * 1000
            ):
                stage(j, "confirming", "Saving the tested generation…")
            elif op == "cancel" and j["stage"] == "testing":
                stage(j, "reverting", "Restoring the previous system…")
            else:
                raise Invalid("Unexpected deployment action.")
        command("systemctl", "--no-block", "start", "adsb-dashboard-apply.service")
        return {"id": j["id"]}


def project_lock(root):
    # Lock the directory inode, which survives atomic replacement of the JSON file.
    fd = os.open(root / PROFILE.parent, os.O_RDONLY)
    import contextlib

    @contextlib.contextmanager
    def held():
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            yield
        finally:
            os.close(fd)

    return held()


def build(j):
    target = (
        "path:"
        + str(DATA / "candidate")
        + "#nixosConfigurations.adsb-station-"
        + ARCH
        + ".config.system.build.toplevel"
    )
    path = command(
        "nix",
        "build",
        "--no-write-lock-file",
        "--no-update-lock-file",
        "-o",
        str(DATA / "result"),
        "--print-out-paths",
        target,
        timeout=2400,
    ).strip()
    require(re.fullmatch(r"/nix/store/[a-z0-9]+-nixos-system-[^/\s]+", path))
    require(
        (Path(path) / "etc/adsb-dashboard/revision").read_text().strip()
        == j["candidate"],
        "Candidate revision mismatch.",
    )
    atomic(ALLOWED, (j["prior"] + "\n" + path + "\n").encode())
    preview = command(
        "nixos-rebuild", "dry-activate", "--no-reexec", "--store-path", path, timeout=90
    )
    units = sorted(
        set(re.findall(r"[a-zA-Z0-9@._-]+\.(?:service|timer|socket)", preview))
    )
    stage(
        j,
        "ready",
        "Build passed. Review changes before testing.",
        path=path,
        units=units[:80],
    )


def require_active(units):
    # is-active returns success when *any* unit is active. Check each result.
    states = command("systemctl", "is-active", *units, timeout=5).splitlines()
    require(
        states == ["active"] * len(units), "A required station service did not recover."
    )


class ActivationFailure(Invalid):
    """Readiness errors contain only names from the installed catalog."""


def web_ready(port, path):
    # No redirects, response bodies or browser-provided destinations.
    from http.client import HTTPConnection, HTTPException

    client = HTTPConnection("127.0.0.1", port, timeout=1)
    try:
        client.request("GET", path)
        return 200 <= client.getresponse().status < 400
    except (OSError, HTTPException):
        return False
    finally:
        client.close()


def application_health(settings, catalog, timeout=75):
    enabled = {k: app for k, app in catalog["apps"].items() if settings[k]}
    probes = {
        k: (app["web"]["listen"], app["web"]["path"])
        for k, app in enabled.items()
        if "web" in app
    }
    if "telegraf" in enabled:
        probes["telegraf"] = (19273, "/metrics")
    if settings["skystats"] and settings["sdreSkyStats"]:
        probes["skystats"] = (
            int(os.getenv("ADSB_SKYSTATS_PORT", "5173")),
            "/api/stats/seen/totals",
        )
    metrics = int(os.getenv("ADSB_METRICS_PORT", "9274"))
    source = alternative_inputs(settings, catalog)
    if not (enabled or probes or (source and metrics)):
        return

    # Some upstream health checks have an hour-long warmup. In addition to
    # inspecting the container, probe local endpoints and the real input link.
    deadline = time.monotonic() + timeout
    stable = False
    while True:
        states = telemetry.container_states(set(enabled))
        pending = {
            k
            for k in enabled
            if states.get(k) not in ("running", "healthy", "starting")
        }
        if "vrs" in enabled and states.get("vrs") != "healthy":
            pending.add("vrs")
        pending.update(k for k, probe in probes.items() if not web_ready(*probe))
        if source and metrics:
            links = telemetry.connector_states(
                telemetry.fetch(metrics, "/metrics", timeout=1)
            )
            if telemetry.input_status(links, settings, catalog) != "connected":
                pending.add(source[0])
        if not pending and stable:
            return
        stable = not pending
        if time.monotonic() >= deadline:
            names = ", ".join(
                catalog["fields"][key]["label"] for key in sorted(pending)
            )
            raise ActivationFailure(
                "Readiness check timed out" + (": " + names if names else "") + "."
            )
        time.sleep(2)


def health():
    require_active(
        ["caddy.service", "adsb-dashboard.socket", "adsb-dashboard-worker.socket"]
    )
    import http.client
    import socket

    client = http.client.HTTPConnection("adsb.local", timeout=5)
    with socket.socket(socket.AF_UNIX) as sock:
        sock.settimeout(5)
        sock.connect("/run/adsb-dashboard.sock")
        client.sock = sock
        client.request("GET", "/dashboard/")
        require(client.getresponse().status == 200, "Dashboard did not recover.")
    catalog = read(SOURCE / CATALOG)
    settings = normalize(read(SOURCE / PROFILE), catalog)
    units = [os.getenv("ADSB_RECEIVER_UNIT", "docker-ultrafeeder")]
    units.extend("docker-" + f[1] for k, f in catalog["feeds"].items() if settings[k])
    units.extend("docker-" + key for key in catalog["apps"] if settings[key])
    for feature in ("skystats", "dump978", "planefence"):
        if settings[feature]:
            units.append("docker-" + feature)
    if settings["skystats"]:
        units.append("docker-skystats-db")
    require_active([unit + ".service" for unit in sorted(set(units))])
    application_health(settings, catalog)


def rotate_database(root):
    # psql prompts on stdin without a TTY. Its \password command hashes the
    # password before sending SQL. No credentials appear in argv or logs.
    password = decrypt(root)[DB_KEY]
    check_key(DB_KEY, password, read(SOURCE / CATALOG))
    command(
        "docker",
        "exec",
        "-i",
        "skystats-db",
        "psql",
        "-X",
        "-v",
        "ON_ERROR_STOP=1",
        "-U",
        "skystats",
        "-d",
        "skystats",
        "-c",
        r"\password skystats",
        data=(password + "\n" + password + "\n").encode(),
        timeout=20,
    )
    command(
        "docker",
        "exec",
        "-i",
        "skystats-db",
        "sh",
        "-ec",
        'IFS= read -r PGPASSWORD; export PGPASSWORD; exec psql -Xw -h skystats-db -U skystats -d skystats -c "SELECT 1"',
        data=(password + "\n").encode(),
        timeout=20,
    )


def revert(j, failure=None, *, expired=False):
    if expired:
        failure = "Trial expired."
    reason = failure or "Trial cancelled."
    stage(j, "reverting", reason)
    # The old system remains the boot target during test. A failed switch can
    # already have changed the system profile, so restore that too.
    verb = (
        "test"
        if str(Path("/nix/var/nix/profiles/system").resolve()) == j["prior"]
        else "switch"
    )
    command(
        "nixos-rebuild", verb, "--no-reexec", "--store-path", j["prior"], timeout=180
    )
    require(str(CURRENT.resolve()) == j["prior"])
    if j.get("rotate"):
        rotate_database(SOURCE)
        command("systemctl", "restart", "docker-skystats.service")
    stage(
        j,
        "failed" if failure else "idle",
        reason + " Previous generation restored.",
        outcome="expired" if expired else "failed" if failure else "rolledBack",
    )
    ALLOWED.unlink(missing_ok=True)


def execute(recover=False):
    with lock(DATA):
        j = job()
        phase = j["stage"]
        if recover:
            age = time.time() - j.get("updated", time.time())
            if (
                phase in ("activating", "testing")
                and time.time() * 1000 >= j["deadline"]
            ):
                revert(j, expired=True)
            elif phase in ("reverting", "confirming") and age > 15:
                revert(j, "Deployment interrupted.")
            elif phase == "building" and age > 30:
                stage(j, "failed", "Build interrupted. Try again.")
            return
        try:
            if phase == "building":
                build(j)
            elif phase == "activating":
                prior = Path(j["prior"]) / "etc/adsb-dashboard/source"
                previous = DATA / "pending"
                for rel in (PROFILE, SECRETS):
                    (previous / rel).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(prior / rel, previous / rel)
                if j.get("rotate"):
                    rotate_database(DATA / "candidate")
                command(
                    "nixos-rebuild",
                    "test",
                    "--no-reexec",
                    "--store-path",
                    j["path"],
                    timeout=160,
                )
                require(str(CURRENT.resolve()) == j["path"])
                health()
                stage(
                    j,
                    "testing",
                    "Health checks passed. Check the station before confirming.",
                )
            elif phase == "confirming":
                require(
                    str(CURRENT.resolve()) == j["path"]
                    and fingerprint(SOURCE) == j["candidate"]
                )
                health()
                command(
                    "nixos-rebuild",
                    "switch",
                    "--no-reexec",
                    "--store-path",
                    j["path"],
                    timeout=180,
                )
                shutil.copytree(DATA / "pending", DATA / "previous", dirs_exist_ok=True)
                atomic(
                    DATA / "ancestry",
                    list(dict.fromkeys([*j["ancestry"], j["revision"]])),
                )
                atomic(DATA / "confirmed", (j["candidate"] + "\n").encode())
                stage(
                    j,
                    "idle",
                    "Changes confirmed. Export the updated configuration.",
                    outcome="confirmed",
                )
                ALLOWED.unlink(missing_ok=True)
            elif phase == "reverting":
                revert(j)
        except Exception as exc:
            if phase == "building":
                ALLOWED.unlink(missing_ok=True)
                stage(
                    j,
                    "failed",
                    str(exc)
                    if isinstance(exc, BuildFailure)
                    else "Build or dry activation failed. Check flake inputs, settings and free disk space.",
                )
            else:
                revert(
                    j,
                    str(exc)
                    if isinstance(exc, ActivationFailure)
                    else "Activation or health check failed.",
                )
            raise


if __name__ == "__main__":
    os.umask(0o077)
    mode = sys.argv[1]
    if mode in ("execute", "recover"):
        execute(mode == "recover")
    else:
        try:
            if mode == "import":
                if (PROJECT / COMMUNITY).is_file():
                    slug = read(PROJECT / COMMUNITY)["id"]
                    os.environ.setdefault(
                        "SOPS_AGE_KEY_FILE",
                        str(Path.home() / ".config/adsb-nix" / slug / "keys.txt"),
                    )
                with project_lock(PROJECT):
                    import_bundle(PROJECT, read(Path(sys.argv[2])))
                print(
                    "Imported station profile and encrypted secrets. Review the changes in Git."
                )
                sys.exit(0)
            require(mode in ("project", "request"))
            raw = sys.stdin.buffer.readline(65537)
            require(len(raw) <= 65536)
            result = request(json.loads(raw), mode == "request")
        except Invalid as error:
            result = {"error": str(error)}
        except Exception:  # noqa: BLE001 - keep subprocess diagnostics out of HTTP responses
            result = {
                "error": "Operation failed. Check station prerequisites and configuration."
            }
        print(json.dumps(result, allow_nan=False))
        if mode == "import":
            sys.exit(1)
