import json
import os
import shutil
import subprocess
import sys
from typing import Any
from urllib import error, parse, request


JSON_RPC_VERSION = "2.0"
SERVER_NAME = "adsb-ai-mcp"
SERVER_VERSION = "0.2.0"
USER_AGENT = "adsb-ai-mcp/0.2"

DEFAULT_STATUS_UNITS = [
    "docker-ultrafeeder.service",
    "podman-ultrafeeder.service",
    "adsbdb-routeapi.service",
    "adsb-ml-exporter.service",
    "adsb-ai-exporter.service",
    "adsb-watchdog.service",
    "adsb-backup.service",
    "adsb-autogain.service",
    "prometheus.service",
    "grafana.service",
    "caddy.service",
    "crowdsec.service",
    "gpsd.service",
    "docker-skystats.service",
    "podman-skystats.service",
    "docker-skystats-db.service",
    "podman-skystats-db.service",
    "docker-ntfy.service",
    "docker-dozzle.service",
]

DEFAULT_ACTION_UNITS = [
    "adsb-watchdog.service",
    "adsb-backup.service",
    "adsbdb-routeapi.service",
    "adsb-ml-exporter.service",
    "adsb-ai-exporter.service",
    "docker-ultrafeeder.service",
    "podman-ultrafeeder.service",
    "docker-skystats.service",
    "podman-skystats.service",
]

DEFAULT_ACTIONS = ["start", "restart"]


def _write_message(payload: dict[str, Any]) -> None:
    body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    sys.stdout.buffer.write(f"Content-Length: {len(body)}\r\n\r\n".encode("ascii"))
    sys.stdout.buffer.write(body)
    sys.stdout.buffer.flush()


def _read_message() -> dict[str, Any] | None:
    headers: dict[str, str] = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        text = line.decode("ascii", errors="replace").strip()
        if ":" not in text:
            continue
        key, value = text.split(":", 1)
        headers[key.strip().lower()] = value.strip()

    content_length = int(headers.get("content-length", "0"))
    if content_length <= 0:
        return None
    body = sys.stdin.buffer.read(content_length)
    if not body:
        return None
    return json.loads(body.decode("utf-8"))


def _rpc_result(message_id: Any, result: dict[str, Any]) -> dict[str, Any]:
    return {"jsonrpc": JSON_RPC_VERSION, "id": message_id, "result": result}


def _rpc_error(message_id: Any, code: int, message: str) -> dict[str, Any]:
    return {
        "jsonrpc": JSON_RPC_VERSION,
        "id": message_id,
        "error": {
            "code": code,
            "message": message,
        },
    }


def _bounded_int(value: Any, default: int, minimum: int, maximum: int) -> int:
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        parsed = default
    return max(minimum, min(maximum, parsed))


def _env_int(name: str, default: int, minimum: int, maximum: int) -> int:
    return _bounded_int(os.environ.get(name), default, minimum, maximum)


def _env_bool(name: str, default: bool = False) -> bool:
    raw = os.environ.get(name)
    if raw is None:
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


def _env_list(name: str, default: list[str]) -> list[str]:
    raw = os.environ.get(name)
    if raw is None or raw.strip() == "":
        return list(default)

    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError:
        parsed = None

    if isinstance(parsed, list):
        return [str(item).strip() for item in parsed if str(item).strip()]

    return [item.strip() for item in raw.split(",") if item.strip()]


def _base_url(name: str, default: str) -> str:
    return os.environ.get(name, default).strip().rstrip("/")


def _timeout_seconds() -> int:
    return _env_int("ADSB_MCP_HTTP_TIMEOUT_SECONDS", 8, 1, 120)


def _http_json_status(url: str, timeout: int | None = None) -> tuple[int, Any]:
    req = request.Request(
        url,
        headers={
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        },
    )
    try:
        with request.urlopen(req, timeout=timeout or _timeout_seconds()) as resp:
            body = resp.read()
            status = int(getattr(resp, "status", 200))
    except error.HTTPError as exc:
        body = exc.read()
        status = int(exc.code)

    if not body:
        return status, {}

    try:
        return status, json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return status, {"text": body.decode("utf-8", errors="replace")}


def _http_text_status(url: str, timeout: int | None = None) -> tuple[int, str]:
    req = request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with request.urlopen(req, timeout=timeout or _timeout_seconds()) as resp:
            return int(getattr(resp, "status", 200)), resp.read().decode("utf-8", errors="replace")
    except error.HTTPError as exc:
        return int(exc.code), exc.read().decode("utf-8", errors="replace")


def _readsb_snapshot(limit: int) -> dict[str, Any]:
    url = os.environ.get("ADSB_MCP_READSB_URL", "http://127.0.0.1:30152/?all_with_pos")
    status, payload = _http_json_status(url, timeout=_timeout_seconds())
    if status >= 400:
        raise RuntimeError(f"readsb returned HTTP {status}")
    if not isinstance(payload, dict):
        raise RuntimeError("Unexpected readsb response format")

    aircraft = payload.get("aircraft", [])
    if not isinstance(aircraft, list):
        aircraft = []
    trimmed = aircraft[: max(1, min(limit, 200))]

    return {
        "now": payload.get("now"),
        "resultCount": payload.get("resultCount", len(aircraft)),
        "aircraft": trimmed,
    }


def _detect_runtime() -> str:
    forced = os.environ.get("ADSB_MCP_RUNTIME")
    if forced:
        return forced
    if shutil.which("docker"):
        return "docker"
    if shutil.which("podman"):
        return "podman"
    raise RuntimeError("No docker/podman runtime found")


def _validate_select_query(query: str) -> str:
    q = query.strip()
    if not q:
        raise ValueError("Query must not be empty")

    lowered = q.lower()
    if not (lowered.startswith("select") or lowered.startswith("with")):
        raise ValueError("Only read-only SELECT/WITH queries are allowed")

    blocked = [
        " insert ",
        " update ",
        " delete ",
        " drop ",
        " alter ",
        " create ",
        " truncate ",
        " grant ",
        " revoke ",
    ]
    test = f" {lowered} "
    if any(token in test for token in blocked):
        raise ValueError("Mutating SQL keywords are not allowed")

    return q


def _run_skystats_query(query: str, row_limit: int) -> dict[str, Any]:
    runtime = _detect_runtime()
    container = os.environ.get("ADSB_MCP_SKYSTATS_CONTAINER", "skystats-db")
    db_user = os.environ.get("ADSB_MCP_SKYSTATS_USER", "skystats")
    db_name = os.environ.get("ADSB_MCP_SKYSTATS_DB", "skystats")
    timeout_seconds = int(os.environ.get("ADSB_MCP_SQL_TIMEOUT_SECONDS", "20"))

    safe_query = _validate_select_query(query)
    cmd = [
        runtime,
        "exec",
        "-i",
        container,
        "psql",
        "-U",
        db_user,
        "-d",
        db_name,
        "-At",
        "-F",
        "\t",
        "-c",
        safe_query,
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_seconds, check=False)
    if proc.returncode != 0:
        stderr = (proc.stderr or "").strip()
        raise RuntimeError(f"SkyStats query failed: {stderr}")

    lines = [line for line in proc.stdout.splitlines() if line.strip()]
    limited = lines[: max(1, min(row_limit, 1000))]

    return {
        "rowCount": len(limited),
        "rows": [row.split("\t") for row in limited],
        "truncated": len(lines) > len(limited),
    }


def _ollama_summarize(prompt: str, context: str | None = None) -> dict[str, Any]:
    model = os.environ.get("ADSB_MCP_OLLAMA_MODEL", "qwen2.5:0.5b")
    endpoint = os.environ.get("ADSB_MCP_OLLAMA_URL", "http://127.0.0.1:11434/api/generate")
    timeout_seconds = int(os.environ.get("ADSB_MCP_OLLAMA_TIMEOUT_SECONDS", "120"))

    base_prompt = (
        "You are an ADS-B analytics assistant. Provide concise, actionable output. "
        "If context is structured data, summarize key signals and practical next steps."
    )
    full_prompt = f"{base_prompt}\n\nUser request:\n{prompt.strip()}"
    if context is not None and context.strip() != "":
        full_prompt += f"\n\nContext:\n{context.strip()}"

    payload = {
        "model": model,
        "prompt": full_prompt,
        "stream": False,
        "options": {
            "temperature": 0.2,
        },
    }

    req = request.Request(
        endpoint,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        },
        method="POST",
    )

    with request.urlopen(req, timeout=timeout_seconds) as resp:
        body = json.loads(resp.read().decode("utf-8"))

    if not isinstance(body, dict):
        raise RuntimeError("Unexpected Ollama response format")

    response_text = body.get("response")
    if not isinstance(response_text, str):
        raise RuntimeError("Ollama response missing text")

    return {
        "model": model,
        "summary": response_text.strip(),
        "done": bool(body.get("done", True)),
    }


def _adsbdb_endpoint(kind: str, value: str | None = None, callsign: str | None = None) -> str:
    normalized = kind.strip().lower().replace("-", "_")
    base = _base_url("ADSB_MCP_ADSBDB_URL", "http://127.0.0.1:30888")

    if normalized == "stats":
        return f"{base}/stats"

    path_map = {
        "aircraft": "aircraft",
        "callsign": "callsign",
        "airline": "airline",
        "mode_s": "mode-s",
        "n_number": "n-number",
    }
    if normalized not in path_map:
        raise ValueError(f"Unsupported ADSBDB lookup kind: {kind}")

    lookup_value = (value or "").strip()
    if lookup_value == "":
        raise ValueError(f"ADSBDB lookup kind '{normalized}' requires a value")

    endpoint = f"{base}/api/v0/{path_map[normalized]}/{parse.quote(lookup_value, safe='')}"
    if normalized == "aircraft" and callsign is not None and callsign.strip() != "":
        endpoint = f"{endpoint}?{parse.urlencode({'callsign': callsign.strip()})}"
    return endpoint


def _adsbdb_lookup(kind: str, value: str | None = None, callsign: str | None = None) -> dict[str, Any]:
    endpoint = _adsbdb_endpoint(kind, value=value, callsign=callsign)
    try:
        status, payload = _http_json_status(endpoint)
    except Exception as exc:
        return {
            "ok": False,
            "found": False,
            "status": None,
            "kind": kind.strip().lower().replace("-", "_"),
            "value": value,
            "endpoint": endpoint,
            "error": str(exc),
        }

    normalized = kind.strip().lower().replace("-", "_")
    response = payload.get("response") if isinstance(payload, dict) else None
    key = {"callsign": "flightroute", "aircraft": "aircraft", "airline": "airline", "mode_s": "mode_s", "n_number": "n_number"}.get(normalized)
    matched = bool(payload) if normalized == "stats" else isinstance(response, dict) and bool(response.get(key))
    return {
        "ok": 200 <= status < 300,
        "found": 200 <= status < 300 and matched,
        "status": status,
        "kind": kind.strip().lower().replace("-", "_"),
        "value": value,
        "endpoint": endpoint,
        "payload": payload,
    }


def _compact_airport(node: Any) -> dict[str, Any] | None:
    if not isinstance(node, dict):
        return None

    compact = {
        "icao": node.get("icao_code") or node.get("icao"),
        "iata": node.get("iata_code") or node.get("iata"),
        "name": node.get("name"),
        "municipality": node.get("municipality"),
        "country": node.get("country_name") or node.get("country"),
    }
    return {key: value for key, value in compact.items() if value not in (None, "")} or None


def _compact_airline(node: Any) -> dict[str, Any] | None:
    if not isinstance(node, dict):
        return None

    compact = {
        "name": node.get("name"),
        "icao": node.get("icao") or node.get("icao_code"),
        "iata": node.get("iata") or node.get("iata_code"),
        "country": node.get("country") or node.get("country_name"),
    }
    return {key: value for key, value in compact.items() if value not in (None, "")} or None


def _summarize_adsbdb_payload(payload: Any) -> dict[str, Any]:
    if not isinstance(payload, dict):
        return {}

    response = payload.get("response")
    if not isinstance(response, dict):
        return {}

    aircraft = response.get("aircraft")
    aircraft_summary: dict[str, Any] = {}
    if isinstance(aircraft, dict):
        aircraft_summary = {
            "registration": aircraft.get("registration") or aircraft.get("reg"),
            "modeS": aircraft.get("mode_s") or aircraft.get("modeS") or aircraft.get("icao24"),
            "type": aircraft.get("type") or aircraft.get("icao_type") or aircraft.get("aircraft_type"),
            "manufacturer": aircraft.get("manufacturer"),
            "owner": aircraft.get("registered_owner") or aircraft.get("owner") or aircraft.get("operator"),
            "built": aircraft.get("built") or aircraft.get("year"),
        }
        aircraft_summary = {key: value for key, value in aircraft_summary.items() if value not in (None, "")}

    route = response.get("flightroute")
    route_summary: dict[str, Any] = {}
    if isinstance(route, dict):
        airline = _compact_airline(route.get("airline"))
        airports = [
            airport
            for airport in (
                _compact_airport(route.get("origin")),
                _compact_airport(route.get("midpoint")),
                _compact_airport(route.get("destination")),
            )
            if airport is not None
        ]
        route_summary = {
            "callsign": route.get("callsign"),
            "callsignIcao": route.get("callsign_icao") or route.get("callsignIcao"),
            "callsignNumber": route.get("callsign_number") or route.get("callsignNumber"),
            "airline": airline,
            "airports": airports,
        }
        route_summary = {key: value for key, value in route_summary.items() if value not in (None, "", [])}

    return {
        key: value
        for key, value in {
            "aircraft": aircraft_summary,
            "route": route_summary,
        }.items()
        if value
    }


def _adsbdb_enrich_snapshot(limit: int, lookup_limit: int | None = None) -> dict[str, Any]:
    snapshot = _readsb_snapshot(limit)
    max_lookups = _env_int("ADSB_MCP_MAX_ADSBDB_LOOKUPS", 10, 1, 100)
    bounded_lookup_limit = max(1, min(lookup_limit or max_lookups, max_lookups, 100))
    aircraft = snapshot.get("aircraft", [])
    if not isinstance(aircraft, list):
        aircraft = []

    enriched = []
    lookup_count = 0
    for item in aircraft:
        if not isinstance(item, dict):
            continue
        hex_id = str(item.get("hex") or item.get("hex_id") or "").strip()
        if hex_id == "":
            continue

        flight = str(item.get("flight") or "").strip()
        live = {
            "hex": hex_id,
            "flight": flight or None,
            "lat": item.get("lat"),
            "lon": item.get("lon"),
            "alt_baro": item.get("alt_baro"),
            "gs": item.get("gs"),
            "track": item.get("track"),
            "seen": item.get("seen"),
            "seen_pos": item.get("seen_pos"),
            "rssi": item.get("rssi"),
        }
        entry = {
            "live": {key: value for key, value in live.items() if value not in (None, "")},
            "adsbdb": {},
        }

        if lookup_count < bounded_lookup_limit:
            lookup_count += 1
            lookup = _adsbdb_lookup("aircraft", hex_id, callsign=flight or None)
            entry["adsbdb"] = {
                "ok": lookup["ok"],
                "found": lookup["found"],
                "status": lookup["status"],
                **_summarize_adsbdb_payload(lookup.get("payload")),
            }
        else:
            entry["adsbdb"] = {"skipped": "lookup_limit_reached"}

        enriched.append(entry)

    return {
        "now": snapshot.get("now"),
        "resultCount": snapshot.get("resultCount", len(aircraft)),
        "returned": len(enriched),
        "lookupCount": lookup_count,
        "lookupLimit": bounded_lookup_limit,
        "aircraft": enriched,
    }


def _prometheus_query(query: str, limit: int = 20, timestamp: str | None = None) -> dict[str, Any]:
    safe_query = query.strip()
    if safe_query == "":
        raise ValueError("prometheus_query requires non-empty 'query'")
    if len(safe_query) > 4096:
        raise ValueError("prometheus_query query is too long")

    base = _base_url("ADSB_MCP_PROMETHEUS_URL", "http://127.0.0.1:9090")
    params = {"query": safe_query}
    if timestamp is not None and timestamp.strip() != "":
        params["time"] = timestamp.strip()
    endpoint = f"{base}/api/v1/query?{parse.urlencode(params)}"
    try:
        status, payload = _http_json_status(endpoint)
    except Exception as exc:
        return {"ok": False, "status": None, "error": str(exc)}
    if status >= 400:
        return {"ok": False, "status": status, "payload": payload}
    if not isinstance(payload, dict):
        return {"ok": False, "status": status, "payload": payload}

    data = payload.get("data")
    if isinstance(data, dict) and isinstance(data.get("result"), list):
        bounded = max(1, min(int(limit), 100))
        result = data["result"]
        data = {**data, "result": result[:bounded], "truncated": len(result) > bounded}
        payload = {**payload, "data": data}

    return {"ok": payload.get("status") == "success", "status": status, "payload": payload}


def _probe_json(url: str) -> dict[str, Any]:
    try:
        status, payload = _http_json_status(url)
        return {
            "ok": 200 <= status < 300,
            "status": status,
            "payload": payload,
        }
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _probe_text(url: str) -> dict[str, Any]:
    try:
        status, text = _http_text_status(url)
        return {
            "ok": 200 <= status < 300,
            "status": status,
            "text": text[:200],
        }
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _normalize_unit(unit: str) -> str:
    normalized = unit.strip()
    if normalized == "":
        raise ValueError("Unit must not be empty")
    if "." not in normalized:
        normalized = f"{normalized}.service"
    if "/" in normalized or normalized.startswith("-"):
        raise ValueError("Invalid systemd unit name")
    if any((not char.isalnum()) and char not in "_.@:-" for char in normalized):
        raise ValueError("Invalid systemd unit name")
    return normalized


def _allowed_units(env_name: str, default: list[str]) -> set[str]:
    return {_normalize_unit(unit) for unit in _env_list(env_name, default)}


def _assert_allowed_unit(unit: str, env_name: str, default: list[str]) -> str:
    normalized = _normalize_unit(unit)
    allowed = _allowed_units(env_name, default)
    if normalized not in allowed:
        raise ValueError(f"Unit '{normalized}' is not allowed")
    return normalized


def _systemd_show(unit: str) -> dict[str, Any]:
    normalized = _assert_allowed_unit(unit, "ADSB_MCP_STATUS_ALLOWED_UNITS", DEFAULT_STATUS_UNITS)
    systemctl = os.environ.get("ADSB_MCP_SYSTEMCTL", "systemctl")
    timeout_seconds = _env_int("ADSB_MCP_COMMAND_TIMEOUT_SECONDS", 10, 1, 120)
    cmd = [
        systemctl,
        "show",
        normalized,
        "--no-pager",
        "--property=Id",
        "--property=Description",
        "--property=LoadState",
        "--property=ActiveState",
        "--property=SubState",
        "--property=Result",
        "--property=MainPID",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_seconds, check=False)
    props: dict[str, str] = {}
    for line in proc.stdout.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        props[key] = value
    return {
        "unit": normalized,
        "ok": proc.returncode == 0 and props.get("LoadState") not in {"not-found", "bad-setting"},
        "returnCode": proc.returncode,
        "properties": props,
        "stderr": proc.stderr.strip()[:1000],
    }


def _systemd_journal_tail(unit: str, lines: int) -> dict[str, Any]:
    normalized = _assert_allowed_unit(unit, "ADSB_MCP_LOG_ALLOWED_UNITS", DEFAULT_STATUS_UNITS)
    journalctl = os.environ.get("ADSB_MCP_JOURNALCTL", "journalctl")
    bounded_lines = _bounded_int(lines, 50, 1, 200)
    timeout_seconds = _env_int("ADSB_MCP_COMMAND_TIMEOUT_SECONDS", 10, 1, 120)
    cmd = [
        journalctl,
        "-u",
        normalized,
        "--no-pager",
        "-n",
        str(bounded_lines),
        "-o",
        "short-iso",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_seconds, check=False)
    return {
        "unit": normalized,
        "ok": proc.returncode == 0,
        "returnCode": proc.returncode,
        "lines": proc.stdout.splitlines()[-bounded_lines:],
        "stderr": proc.stderr.strip()[:1000],
    }


def _systemd_action_command(action: str, unit: str) -> list[str]:
    safe_action = action.strip().lower()
    allowed_actions = {item.strip().lower() for item in _env_list("ADSB_MCP_ACTION_ALLOWED_ACTIONS", DEFAULT_ACTIONS)}
    if safe_action not in allowed_actions:
        raise ValueError(f"Action '{safe_action}' is not allowed")

    normalized = _assert_allowed_unit(unit, "ADSB_MCP_ACTION_ALLOWED_UNITS", DEFAULT_ACTION_UNITS)
    systemctl = os.environ.get("ADSB_MCP_SYSTEMCTL", "systemctl")
    if hasattr(os, "geteuid") and os.geteuid() == 0:
        return [systemctl, safe_action, normalized]

    sudo = os.environ.get("ADSB_MCP_SUDO", "/run/wrappers/bin/sudo")
    return [sudo, "-n", systemctl, safe_action, normalized]


def _systemd_unit_action(action: str, unit: str) -> dict[str, Any]:
    if not _env_bool("ADSB_MCP_ACTIONS_ENABLE", False):
        raise PermissionError("MCP systemd actions are disabled")

    cmd = _systemd_action_command(action, unit)
    timeout_seconds = _env_int("ADSB_MCP_ACTION_TIMEOUT_SECONDS", 30, 1, 300)
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_seconds, check=False)
    return {
        "ok": proc.returncode == 0,
        "returnCode": proc.returncode,
        "command": cmd,
        "stdout": proc.stdout.strip()[:4000],
        "stderr": proc.stderr.strip()[:4000],
    }


def _station_health(include_units: bool = True) -> dict[str, Any]:
    health: dict[str, Any] = {}

    try:
        snapshot = _readsb_snapshot(1)
        health["readsb"] = {
            "ok": True,
            "now": snapshot.get("now"),
            "resultCount": snapshot.get("resultCount", 0),
        }
    except Exception as exc:
        health["readsb"] = {"ok": False, "error": str(exc)}

    adsbdb_base = _base_url("ADSB_MCP_ADSBDB_URL", "http://127.0.0.1:30888")
    prometheus_base = _base_url("ADSB_MCP_PROMETHEUS_URL", "http://127.0.0.1:9090")
    grafana_base = _base_url("ADSB_MCP_GRAFANA_URL", "http://127.0.0.1:3000")
    ml_metrics_url = os.environ.get("ADSB_MCP_ML_METRICS_URL", "http://127.0.0.1:9101/metrics")
    ai_metrics_url = os.environ.get("ADSB_MCP_AI_METRICS_URL", "http://127.0.0.1:9102/metrics")

    health["adsbdb"] = _probe_json(f"{adsbdb_base}/healthz")
    health["prometheus"] = _probe_text(f"{prometheus_base}/-/healthy")
    health["grafana"] = _probe_json(f"{grafana_base}/api/health")
    health["mlExporter"] = _probe_text(ml_metrics_url)
    health["aiExporter"] = _probe_text(ai_metrics_url)

    if include_units:
        units: dict[str, Any] = {}
        for unit in sorted(_allowed_units("ADSB_MCP_STATUS_ALLOWED_UNITS", DEFAULT_STATUS_UNITS)):
            try:
                status = _systemd_show(unit)
                units[unit] = {
                    "ok": status["ok"],
                    "activeState": status["properties"].get("ActiveState"),
                    "subState": status["properties"].get("SubState"),
                    "loadState": status["properties"].get("LoadState"),
                }
            except Exception as exc:
                units[unit] = {"ok": False, "error": str(exc)}
        health["units"] = units

    return health


def _tools() -> list[dict[str, Any]]:
    return [
        {
            "name": "readsb_snapshot",
            "description": "Return a trimmed snapshot from readsb/ultrafeeder JSON API",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 200,
                        "default": 30,
                    }
                },
            },
        },
        {
            "name": "readsb_count",
            "description": "Return only aircraft count and timestamp from readsb",
            "inputSchema": {
                "type": "object",
                "properties": {},
            },
        },
        {
            "name": "station_health",
            "description": "Return combined health for readsb, ADSBDB, Prometheus, Grafana, exporters, and allowlisted units",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "includeUnits": {
                        "type": "boolean",
                        "default": True,
                    }
                },
            },
        },
        {
            "name": "prometheus_query",
            "description": "Run a bounded read-only instant query against local Prometheus",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "PromQL instant query",
                    },
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 100,
                        "default": 20,
                    },
                    "time": {
                        "type": "string",
                        "description": "Optional Prometheus evaluation timestamp",
                    },
                },
                "required": ["query"],
            },
        },
        {
            "name": "adsbdb_lookup",
            "description": "Run a cached read-only lookup through the local ADSBDB bridge",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "kind": {
                        "type": "string",
                        "enum": ["aircraft", "callsign", "airline", "mode_s", "n_number", "stats"],
                    },
                    "value": {
                        "type": "string",
                        "description": "Lookup value, except for kind=stats",
                    },
                    "callsign": {
                        "type": "string",
                        "description": "Optional aircraft route callsign for combined ADSBDB aircraft lookups",
                    },
                },
                "required": ["kind"],
            },
        },
        {
            "name": "adsbdb_enrich_snapshot",
            "description": "Enrich current readsb aircraft with cached ADSBDB aircraft and route context",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 100,
                        "default": 30,
                    },
                    "lookupLimit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 100,
                        "default": 10,
                    },
                },
            },
        },
        {
            "name": "systemd_unit_status",
            "description": "Return systemd status properties for an allowlisted unit",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "unit": {
                        "type": "string",
                    },
                },
                "required": ["unit"],
            },
        },
        {
            "name": "systemd_journal_tail",
            "description": "Return recent journal lines for an allowlisted unit",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "unit": {
                        "type": "string",
                    },
                    "lines": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 200,
                        "default": 50,
                    },
                },
                "required": ["unit"],
            },
        },
        {
            "name": "systemd_unit_action",
            "description": "Start or restart an allowlisted systemd unit when MCP actions are enabled",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": {
                        "type": "string",
                        "enum": ["start", "restart"],
                    },
                    "unit": {
                        "type": "string",
                    },
                },
                "required": ["action", "unit"],
            },
        },
        {
            "name": "skystats_query",
            "description": "Run read-only SELECT/WITH query against skystats PostgreSQL container",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "Read-only SQL query (SELECT/WITH only)",
                    },
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 1000,
                        "default": 200,
                    },
                },
                "required": ["query"],
            },
        },
        {
            "name": "skystats_tables",
            "description": "List tables in the skystats public schema",
            "inputSchema": {
                "type": "object",
                "properties": {},
            },
        },
        {
            "name": "ollama_summarize",
            "description": "Summarize ADS-B context using local Ollama model",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "prompt": {
                        "type": "string",
                        "description": "Instruction for the summary",
                    },
                    "context": {
                        "type": "string",
                        "description": "Optional context payload (text/JSON)",
                    },
                },
                "required": ["prompt"],
            },
        },
    ]


def _tool_call(name: str, arguments: dict[str, Any]) -> dict[str, Any]:
    if name == "readsb_snapshot":
        limit = _bounded_int(arguments.get("limit"), 30, 1, 200)
        payload = _readsb_snapshot(limit)
    elif name == "readsb_count":
        snapshot = _readsb_snapshot(1)
        payload = {
            "now": snapshot.get("now"),
            "resultCount": snapshot.get("resultCount", 0),
        }
    elif name == "station_health":
        include_units = bool(arguments.get("includeUnits", True))
        payload = _station_health(include_units=include_units)
    elif name == "prometheus_query":
        query = str(arguments.get("query", ""))
        limit = _bounded_int(arguments.get("limit"), 20, 1, 100)
        raw_time = arguments.get("time")
        timestamp = None if raw_time is None else str(raw_time)
        payload = _prometheus_query(query, limit=limit, timestamp=timestamp)
    elif name == "adsbdb_lookup":
        kind = str(arguments.get("kind", ""))
        raw_value = arguments.get("value")
        value = None if raw_value is None else str(raw_value)
        raw_callsign = arguments.get("callsign")
        callsign = None if raw_callsign is None else str(raw_callsign)
        payload = _adsbdb_lookup(kind, value=value, callsign=callsign)
    elif name == "adsbdb_enrich_snapshot":
        limit = _bounded_int(arguments.get("limit"), 30, 1, 100)
        lookup_limit = _bounded_int(
            arguments.get("lookupLimit"),
            _env_int("ADSB_MCP_MAX_ADSBDB_LOOKUPS", 10, 1, 100),
            1,
            100,
        )
        payload = _adsbdb_enrich_snapshot(limit=limit, lookup_limit=lookup_limit)
    elif name == "systemd_unit_status":
        payload = _systemd_show(str(arguments.get("unit", "")))
    elif name == "systemd_journal_tail":
        payload = _systemd_journal_tail(str(arguments.get("unit", "")), _bounded_int(arguments.get("lines"), 50, 1, 200))
    elif name == "systemd_unit_action":
        payload = _systemd_unit_action(str(arguments.get("action", "")), str(arguments.get("unit", "")))
    elif name == "skystats_query":
        query = str(arguments.get("query", ""))
        limit = _bounded_int(arguments.get("limit"), 200, 1, 1000)
        payload = _run_skystats_query(query, limit)
    elif name == "skystats_tables":
        payload = _run_skystats_query(
            "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' ORDER BY table_name",
            500,
        )
    elif name == "ollama_summarize":
        prompt = str(arguments.get("prompt", "")).strip()
        if prompt == "":
            raise ValueError("ollama_summarize requires non-empty 'prompt'")
        raw_context = arguments.get("context")
        context = None if raw_context is None else str(raw_context)
        payload = _ollama_summarize(prompt, context)
    else:
        raise ValueError(f"Unknown tool: {name}")

    return {
        "content": [
            {
                "type": "text",
                "text": json.dumps(payload),
            }
        ]
    }


def main() -> int:
    while True:
        message = _read_message()
        if message is None:
            return 0

        method = message.get("method")
        message_id = message.get("id")
        params = message.get("params", {})

        if message_id is None:
            continue

        try:
            if method == "initialize":
                response = _rpc_result(
                    message_id,
                    {
                        "protocolVersion": "2024-11-05",
                        "capabilities": {
                            "tools": {},
                        },
                        "serverInfo": {
                            "name": SERVER_NAME,
                            "version": SERVER_VERSION,
                        },
                    },
                )
            elif method == "tools/list":
                response = _rpc_result(message_id, {"tools": _tools()})
            elif method == "tools/call":
                tool_name = params.get("name")
                tool_args = params.get("arguments", {})
                if not isinstance(tool_name, str):
                    raise ValueError("tools/call requires string field 'name'")
                if not isinstance(tool_args, dict):
                    raise ValueError("tools/call field 'arguments' must be an object")
                response = _rpc_result(message_id, _tool_call(tool_name, tool_args))
            elif method == "ping":
                response = _rpc_result(message_id, {})
            else:
                response = _rpc_error(message_id, -32601, f"Method not found: {method}")
        except Exception as exc:
            response = _rpc_error(message_id, -32000, str(exc))

        _write_message(response)


if __name__ == "__main__":
    raise SystemExit(main())
