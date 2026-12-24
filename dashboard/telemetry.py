"""Bounded, read-only probes for the station profile, with no browser-supplied URLs."""

import json
import math
import os
import re
import shutil
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPConnection, HTTPException
from pathlib import Path
from urllib.parse import urlencode

READ_ERRORS = (
    OSError,
    TypeError,
    KeyError,
    ValueError,
    IndexError,
    OverflowError,
    RecursionError,
    AttributeError,
)


def fetch(port, path, body=None, *, timeout=2):
    if not port:
        return ""
    client = HTTPConnection("127.0.0.1", port, timeout=timeout)
    try:
        client.request("POST" if body else "GET", path, body)
        response = client.getresponse()
        if response.status == 200:
            return response.read(2097152).decode()
    except (OSError, ValueError, HTTPException):
        pass
    finally:
        client.close()
    return ""


def resources():
    data = {}
    try:

        def cpu():
            return list(
                map(int, Path("/proc/stat").read_text().splitlines()[0].split()[1:9])
            )

        start = cpu()
        stats = dict(
            re.findall(
                r"^(MemAvailable|MemTotal):\s+(\d+)",
                Path("/proc/meminfo").read_text(),
                re.MULTILINE,
            )
        )
        data["Memory"] = round(
            100 - 100 * int(stats["MemAvailable"]) / int(stats["MemTotal"])
        )
        disk = shutil.disk_usage("/var")
        data["Disk"] = round(100 * disk.used / disk.total)
        time.sleep(0.15)
        end = cpu()
        data["CPU"] = round(
            100 - 100 * (end[3] - start[3]) / max(1, sum(end) - sum(start))
        )
        temps = [
            int(f.read_text())
            for f in Path("/sys/class/thermal").glob("thermal_zone*/temp")
        ]
        if temps:
            data["Temperature"] = round(max(temps) / 1000)
    except (KeyError, OSError, ValueError):
        pass
    return data


def empty():
    return {
        "time": int(time.time() * 1000),
        "unit": {},
        "contacts": [],
        "series": [],
        "metrics": {},
        "resources": {},
        "models": [],
        "alerts": [],
        "updates": [],
        "backups": [],
        "training": "Offline",
    }


def number(value, low, high):
    if type(value) in (int, float) and low <= value <= high:
        return round(value)
    return None


def has_position(row):
    return (
        isinstance(row, dict)
        and number(row.get("lat"), -90, 90) is not None
        and number(row.get("lon"), -180, 180) is not None
        and number(row.get("seen_pos", 0), 0, 30) is not None
    )


def contacts(aircraft, receiver, *, include_messages=False):
    """Project fresh readsb positions about the receiver. Never send coordinates."""
    if not has_position(receiver):
        return []
    lat = math.radians(receiver["lat"])
    lon = math.radians(receiver["lon"])
    result = {}
    for row in aircraft:
        try:
            if not has_position(row):
                continue
            target = math.radians(row["lat"])
            delta = math.radians(row["lon"]) - lon
            east = math.cos(target) * math.sin(delta)
            north = math.cos(lat) * math.sin(target) - math.sin(lat) * math.cos(
                target
            ) * math.cos(delta)
            dot = math.sin(lat) * math.sin(target) + math.cos(lat) * math.cos(
                target
            ) * math.cos(delta)
            nm = 3440.065 * math.atan2(math.hypot(north, east), dot)
            hex_id = str(row["hex"]).upper()
            if not re.fullmatch(r"~?[A-F0-9]{6}", hex_id):
                continue
            call = str(row.get("flight") or "").strip().upper()
            alt = row.get("alt_baro", row.get("alt_geom"))
            contact = {
                "id": hex_id,
                "call": call if re.fullmatch(r"[A-Z0-9 -]{1,10}", call) else hex_id,
                "nm": round(nm, 1),
                "bearing": round(math.degrees(math.atan2(east, north)), 2) % 360,
                "track": number(row.get("track"), 0, 360),
                "alt": 0 if alt == "ground" else number(alt, -1500, 100000),
                "speed": number(row.get("gs"), 0, 2500),
            }
            # The source field "type" describes the radio link. Only "t" is
            # an aircraft designator. Never forward descriptions or registration.
            for source, field, pattern in (
                ("category", "category", r"[A-D][0-7]"),
                ("t", "typeCode", r"[A-Z0-9]{2,4}"),
            ):
                value = row.get(source)
                if isinstance(value, str) and value.isascii():
                    code = value.strip().upper()
                    if re.fullmatch(pattern, code):
                        contact[field] = code
            if contact["track"] is None:
                # Do not confuse a selected autopilot heading, a magnetic
                # heading or the bearing from the station with true course.
                for source, field in (
                    ("true_heading", "heading"),
                    ("calc_track", "calculatedTrack"),
                ):
                    direction = number(row.get(source), 0, 360)
                    if direction is not None:
                        contact[field] = direction
                        break
            messages = row.get("messages")
            if include_messages and type(messages) is int and 0 <= messages < 2**53:
                contact["messages"] = messages
            result[hex_id] = contact
        except (AttributeError, KeyError, TypeError, ValueError):
            continue
    return sorted(result.values(), key=lambda item: item["nm"])[:400]


def radar_frame(obj, receiver, now, *, include_messages=False):
    """Use one readsb snapshot for the total, position count and plotted tracks."""
    stamp = float(obj["now"])
    if stamp > 1e11:
        stamp /= 1000
    if not -2 <= now - stamp <= 5:
        return {"status": "stale"}
    rows = obj.get("aircraft", obj.get("ac"))
    if not isinstance(rows, list) or not all(isinstance(row, dict) for row in rows):
        raise TypeError("Invalid aircraft list")
    return {
        "status": "live",
        "time": round(stamp * 1000),
        "located": has_position(receiver),
        "metrics": {"aircraft": len(rows), "positioned": sum(map(has_position, rows))},
        "contacts": contacts(rows, receiver, include_messages=include_messages),
    }


def readsb_json(name, directory=None, *, fast=False):
    """Read only the station's configured local readsb endpoints."""
    if directory:
        with (Path(directory) / (name + ".json")).open("rb") as stream:
            return json.loads(stream.read(2097152))
    if name == "aircraft":
        port, path = int(os.getenv("ADSB_READSB_PORT", "30152")), "/?all"
    else:
        port = int(os.getenv("ADSB_RECEIVER_PORT", "8080"))
        path = "/data/" + name + ".json"
    data = fetch(port, path, timeout=0.8) if fast else fetch(port, path)
    return json.loads(data)


def reception(stats, now):
    """Read local demodulator counters only, excluding network and UAT inputs."""
    window = stats["last1min"]
    local = window["local"]
    elapsed = window["end"] - window["start"]
    if not 0.1 <= elapsed <= 90 or not -2 <= now - window["end"] <= 25:
        raise ValueError

    def count(value):
        return type(value) is int and 0 <= value < 2**53

    def valid_messages(values):
        return (
            isinstance(values, list)
            and values
            and all(map(count, values))
            and count(sum(values))
        )

    samples = local["samples_processed"]
    accepted = local["accepted"]
    if not count(samples) or not valid_messages(accepted):
        raise ValueError
    metrics = {
        "statsTime": round(window["end"] * 1000),
        "window": round(elapsed, 1),
        "samples": samples,
        "messages": sum(accepted),
        "uncorrected": accepted[0],
        "sampleRate": round(samples / elapsed / 1e6, 2),
    }
    for source, key in (("samples_dropped", "dropped"), ("samples_lost", "lost")):
        value = local.get(source)
        if count(value):
            metrics[key] = value
    # Power measurements are optional. An idle demodulator can report a noise
    # floor with no decoded signal. Never turn missing power into 0 dBFS.
    for source, key in (
        ("noise", "noise"),
        ("signal", "signal"),
        ("peak_signal", "peakSignal"),
    ):
        value = local.get(source)
        if source != "noise" and not metrics["messages"]:
            continue
        if type(value) in (int, float) and -160 <= value <= 0:
            metrics[key] = value
    strong = local.get("strong_signals")
    if count(strong) and strong <= metrics["messages"]:
        metrics["strong"] = strong
    # Show context for a quiet minute only when a complete, matching local
    # quarter-hour is available. A startup interval is not 15 minutes of silence.
    try:
        history = stats["last15min"]
        recent = history["local"]["accepted"]
        if (
            history["end"] == window["end"]
            and 899 <= history["end"] - history["start"] <= 901
            and valid_messages(recent)
            and sum(recent) >= metrics["messages"]
        ):
            metrics["messages15m"] = sum(recent)
    except READ_ERRORS:
        pass
    return metrics


def counters(stats, now):
    try:
        values = reception(stats, now)
        gain = stats.get("gain_db")
        window = stats["last1min"]
        messages = window.get("messages_valid", values["messages"])
        if type(gain) in (int, float) and math.isfinite(gain):
            values["gain"] = gain
        if type(messages) is int and messages >= 0:
            values["rate"] = round(messages / max(values["window"], 0.1), 2)
        return values
    except READ_ERRORS:
        return {}


def local_readsb(directory):
    """Local production editor, with a read-only feed from a trusted readsb directory."""
    t = empty()
    t["localReceiver"] = "stale"

    try:
        try:
            stats = readsb_json("stats", directory)
        except READ_ERRORS:
            stats = {}
        aircraft = readsb_json("aircraft", directory)
        now = time.time()
        try:
            receiver = readsb_json("receiver", directory)
        except READ_ERRORS:
            receiver = {}
        frame = radar_frame(aircraft, receiver, now)
        if frame["status"] != "live":
            raise ValueError
        metrics = frame["metrics"]
        metrics.update(counters(stats, now))
        t["contacts"] = frame["contacts"]
        t["radarTime"] = frame["time"]
        t["located"] = frame["located"]
        t["metrics"] = metrics
        t["localReceiver"] = "streaming"
        if not metrics.get("samples"):
            t["alerts"].append(
                "No fresh sample counters from the local 1090 MHz radio."
            )
        elif not metrics["uncorrected"]:
            t["alerts"].append(
                "The 1090 MHz radio is sampling. No Mode S frames were decoded without error correction in the last minute."
            )
        if metrics["positioned"] and not t["contacts"]:
            t["alerts"].append(
                "The scope needs a receiver location and fresh aircraft positions."
            )
    except READ_ERRORS:
        t["alerts"].append(
            "No fresh local readsb samples. Check the decoder and USB receiver."
        )
    return t


def connector_states(raw):
    """readsb reports whole seconds of connection uptime, or zero while down."""
    states = {}
    for labels, value in re.findall(
        r"^readsb_net_connector_status\{([^}\n]+)\}\s+([0-9]{1,20})(?:\.0+)?$",
        raw,
        re.MULTILINE,
    ):
        pair = dict(re.findall(r'(host|port)="([^"]+)"', labels))
        if "host" in pair and "port" in pair:
            states[(pair["host"], pair["port"])] = (
                "connected" if int(value) > 0 else "disconnected"
            )
    return states


def connectors(states, settings, catalog):
    """Expose only the status of configured networks, never raw metric labels."""
    return {
        name: states[endpoint]
        for name, spec in catalog["direct"].items()
        if settings.get(name)
        and (endpoint := (spec["host"], str(spec["port"] or settings["aussiePort"])))
        in states
    }


def input_status(states, settings, catalog):
    if settings.get("network1090"):
        return states.get((settings["beastHost"], str(settings["beastPort"])))
    for name, app in catalog["apps"].items():
        if app.get("source1090") and settings.get(name):
            return states.get((name, "30005"))
    return None


def link_statuses(raw, settings, catalog):
    states = connector_states(raw)
    return {
        "feedStatus": connectors(states, settings, catalog),
        "inputStatus": input_status(states, settings, catalog),
        "uatStatus": states.get(("dump978", "30978"))
        if settings.get("dump978")
        else None,
    }


def container_states(names):
    """Inspect only state and health. No container configuration or logs leave Docker."""
    if not names or not shutil.which("docker"):
        return {}
    try:
        result = subprocess.run(
            [
                "docker",
                "inspect",
                "--type=container",
                "--format",
                "{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}",
                *sorted(names),
            ],
            timeout=2,
            capture_output=True,
            text=True,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}
    states = {}
    for line in result.stdout.splitlines():
        row = line.split()
        if len(row) == 3 and (name := row[0].removeprefix("/")) in names:
            states[name] = row[1] if row[1] != "running" or row[2] == "none" else row[2]
    return states


def collect(settings, catalog):
    t = empty()
    enabled = {
        os.getenv("ADSB_RECEIVER_UNIT", "docker-ultrafeeder"),
        "prometheus",
        "caddy",
        "docker-ntfy",
        "adsbdb-routeapi",
    }
    for k, unit in {
        "ml": "adsb-ml-exporter",
        "gps": "gpsd",
        "grafana": "grafana",
        "dump978": "docker-dump978",
        "skyfeed": "skyfeed",
        "ai": "adsb-ai-exporter",
        "assistant": "adsb-assistant",
        "ollama": "docker-ollama",
        "dozzle": "docker-dozzle",
        "wud": "docker-wud",
        "skystats": "docker-skystats",
        "planefence": "docker-planefence",
    }.items():
        if settings[k]:
            enabled.add(unit)
    # Dashboard diagnostics can run independently of automatic positioning.
    if Path("/dev/gps0").exists():
        enabled.add("gpsd")
    enabled.update(
        "docker-" + value[1] for key, value in catalog["feeds"].items() if settings[key]
    )
    enabled.update("docker-" + key for key in catalog["apps"] if settings[key])
    data = subprocess.run(
        [
            "systemctl",
            "show",
            "-p",
            "Id,ActiveState",
            *[n + ".service" for n in sorted(enabled)],
        ],
        timeout=4,
        check=False,
        capture_output=True,
        text=True,
    )
    for block in data.stdout.strip().split("\n\n"):
        props = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        name = props.get("Id", "").removesuffix(".service")
        if name in enabled:
            t["unit"][name] = props.get("ActiveState", "unknown")
    health = container_states(
        {unit[7:] for unit in enabled if unit.startswith("docker-")}
    )
    t["health"] = health
    for service, status in health.items():
        if status in ("unhealthy", "dead", "exited", "restarting"):
            t["unit"]["docker-" + service] = "failed"
    for name in enabled:
        if t["unit"].setdefault(name, "unknown") == "failed":
            t["alerts"].append(name + " failed")
    ts = int(time.time())
    query = urlencode(
        {
            "query": "max(readsb_messages_valid)/60",
            "start": ts - 3600,
            "end": ts,
            "step": 30,
        }
    )
    sources = {
        "series": (9090, "/api/v1/query_range?" + query),
        "alerts": (9090, "/api/v1/alerts"),
    }
    if metrics_port := int(os.getenv("ADSB_METRICS_PORT", "9274")):
        sources["metrics"] = (metrics_port, "/metrics")
    if settings["ollama"]:
        sources["models"] = (11434, "/api/tags")
    if settings["wud"]:
        sources["updates"] = (3001, "/api/containers")
    directory = os.getenv("ADSB_READSB_DIR")
    with ThreadPoolExecutor(max_workers=6) as pool:
        probes = {
            name: pool.submit(readsb_json, name, directory)
            for name in ("aircraft", "receiver", "stats")
        }
        tasks = {k: pool.submit(fetch, *args) for k, args in sources.items()}
        t["resources"] = resources()
        for k, task in tasks.items():
            try:
                raw = task.result()
                if not raw:
                    if k in ["metrics", "alerts", "updates"]:
                        t["alerts"].append(k + " data unavailable")
                    continue
                if k == "metrics":
                    t.update(link_statuses(raw, settings, catalog))
                    # The dump978 container can outlive its decoder process.
                    # Its Docker health check can lag a lost USB input.
                    if (
                        t["uatStatus"] == "disconnected"
                        and t["unit"].get("docker-dump978") == "active"
                    ):
                        t["alerts"].append("978 MHz link to readsb disconnected")
                    for name, value in re.findall(
                        r"^(readsb_messages_valid|readsb_sdr_gain)(?:\{[^}]*\})?\s+([\d.eE+-]+)",
                        raw,
                        re.MULTILINE,
                    ):
                        n = float(value)
                        if math.isfinite(n):
                            metric = {
                                "readsb_messages_valid": "rate",
                                "readsb_sdr_gain": "gain",
                            }[name]
                            t["metrics"][metric] = (
                                round(n / 60, 2) if metric == "rate" else n
                            )
                    continue
                obj = json.loads(raw)
                if k == "models":
                    t[k] = [m["name"][:90] for m in obj["models"][:50]]
                if k == "series":
                    points = {
                        int(stamp): float(value)
                        for stamp, value in obj["data"]["result"][0]["values"]
                    }
                    t[k] = [
                        round(points[i], 2)
                        if math.isfinite(points.get(i, math.nan))
                        else None
                        for i in range(ts - 3600, ts + 1, 30)
                    ]
                if k == "alerts":
                    t[k].extend(
                        a["labels"]["alertname"][:100]
                        for a in obj["data"]["alerts"][:20]
                        if a["state"] == "firing"
                    )
                if k == "updates":

                    def updates(row):
                        if isinstance(row, list):
                            for item in row:
                                yield from updates(item)
                        if isinstance(row, dict):
                            if row.get("updateAvailable") is True and isinstance(
                                row.get("name"), str
                            ):
                                yield row["name"][:80]
                            for item in row.values():
                                yield from updates(item)

                    t[k] = sorted(set(updates(obj)))[:40]
            except (
                ValueError,
                IndexError,
                KeyError,
                TypeError,
                AttributeError,
                OSError,
                RecursionError,
            ):
                if k != "series":
                    t["alerts"].append(k + " returned incomplete data")
    try:
        t["metrics"].update(counters(probes["stats"].result(), time.time()))
    except READ_ERRORS:
        pass
    try:
        receiver = probes["receiver"].result()
    except READ_ERRORS:
        receiver = {}
    try:
        frame = radar_frame(probes["aircraft"].result(), receiver, time.time())
        if frame["status"] == "live":
            t["contacts"] = frame["contacts"]
            t["located"] = frame["located"]
            t["radarTime"] = frame["time"]
            t["metrics"].update(frame["metrics"])
        else:
            t["alerts"].append("Receiver data is stale")
    except READ_ERRORS:
        t["alerts"].append("readsb data unavailable")
    t["backups"] = sorted(
        [
            p.name
            for p in Path("/var/lib/adsb/backups").glob("adsb-backup-*")
            if re.fullmatch(r"adsb-backup-\d{8}-\d{6}", p.name)
        ],
        reverse=True,
    )[:10]
    t["training"] = (
        "Telemetry collection enabled" if settings["collect"] else "Collection off"
    )
    if Path("/dev/nvidia0").exists():
        t["training"] += " · NVIDIA device present"
    return t
