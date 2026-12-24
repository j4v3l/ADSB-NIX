#!/usr/bin/env python3
"""Export dump978/SkyAware JSON health and traffic metrics for Prometheus."""

from __future__ import annotations

import json
import os
import time
from typing import Any
from urllib import error, request


def _number(value: Any, default: float = 0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def summarize_uat_payload(payload: dict[str, Any]) -> dict[str, float]:
    aircraft = payload.get("aircraft")
    if not isinstance(aircraft, list):
        aircraft = []

    current = [
        entry
        for entry in aircraft
        if isinstance(entry, dict) and _number(entry.get("seen"), 9999.0) <= 60.0
    ]
    positioned = [
        entry
        for entry in current
        if entry.get("lat") is not None
        and entry.get("lon") is not None
        and _number(entry.get("seen_pos"), 9999.0) <= 60.0
    ]
    return {
        "aircraft": float(len(current)),
        "aircraft_with_position": float(len(positioned)),
        "messages_seen": max(0.0, _number(payload.get("messages"))),
        "payload_timestamp": max(0.0, _number(payload.get("now"))),
    }


def _fetch_json(url: str, timeout: float) -> dict[str, Any]:
    req = request.Request(url, headers={"User-Agent": "adsb-uat-exporter/1.0"})
    with request.urlopen(req, timeout=timeout) as response:
        decoded = json.loads(response.read().decode("utf-8", errors="replace"))
    if not isinstance(decoded, dict):
        raise ValueError("dump978 aircraft endpoint did not return a JSON object")
    return decoded


def run() -> None:
    from prometheus_client import Counter, Gauge, start_http_server

    listen_port = int(os.environ.get("ADSB_UAT_LISTEN_PORT", "9979"))
    source_url = os.environ.get(
        "ADSB_UAT_AIRCRAFT_URL",
        "http://127.0.0.1:30980/skyaware978/data/aircraft.json",
    )
    poll_interval = max(1.0, _number(os.environ.get("ADSB_UAT_POLL_INTERVAL_SECONDS"), 5.0))
    timeout = max(0.5, _number(os.environ.get("ADSB_UAT_TIMEOUT_SECONDS"), 3.0))

    exporter_up = Gauge("uat_exporter_up", "Whether the dump978 JSON endpoint is reachable")
    aircraft_total = Gauge("uat_aircraft_total", "Current UAT aircraft seen in the last minute")
    aircraft_with_position = Gauge(
        "uat_aircraft_with_position",
        "Current UAT aircraft with a position seen in the last minute",
    )
    messages_seen = Gauge(
        "uat_messages_seen",
        "dump978 messages value reported by SkyAware978",
    )
    payload_timestamp = Gauge(
        "uat_payload_timestamp_seconds",
        "Timestamp from the latest dump978 aircraft payload",
    )
    last_success = Gauge(
        "uat_last_success_timestamp_seconds",
        "Unix timestamp of the latest successful dump978 scrape",
    )
    fetch_errors = Counter("uat_fetch_errors_total", "Failed dump978 JSON fetches")

    start_http_server(listen_port, addr="127.0.0.1")
    while True:
        started = time.monotonic()
        try:
            summary = summarize_uat_payload(_fetch_json(source_url, timeout))
            aircraft_total.set(summary["aircraft"])
            aircraft_with_position.set(summary["aircraft_with_position"])
            messages_seen.set(summary["messages_seen"])
            payload_timestamp.set(summary["payload_timestamp"])
            last_success.set(time.time())
            exporter_up.set(1)
        except (error.URLError, TimeoutError, OSError, ValueError, json.JSONDecodeError):
            exporter_up.set(0)
            aircraft_total.set(0)
            aircraft_with_position.set(0)
            fetch_errors.inc()

        elapsed = time.monotonic() - started
        time.sleep(max(0.05, poll_interval - elapsed))


if __name__ == "__main__":
    run()
