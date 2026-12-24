"""Read-only, bounded station adapters. No model-generated URLs or commands."""
from __future__ import annotations

import json
import os
import re
import subprocess
import time
from pathlib import Path
from urllib import request, parse, error

from assistant_core import IDENTIFIER, contract, fact, finite, safe_text
from prometheus_text import derive_readsb_window_metrics, parse_prometheus_metrics

MAX_BODY = 2 * 1024 * 1024
HEALTH_UNITS = ("docker-ultrafeeder.service", "adsb-ml-exporter.service", "gpsd.service")


def service_health():
    """Fixed read-only query; neither unit names nor commands come from a prompt."""
    result = subprocess.run(["systemctl", "show", "--property=Id,ActiveState", *HEALTH_UNITS],
                            capture_output=True, text=True, timeout=2, check=True)
    states = {}
    for block in result.stdout.strip().split("\n\n"):
        fields = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        if fields.get("Id") in HEALTH_UNITS and fields.get("ActiveState") in {"active", "inactive", "failed", "activating", "deactivating"}:
            states[fields["Id"]] = fields["ActiveState"]
    if len(states) != len(HEALTH_UNITS):
        raise ValueError("incomplete service health")
    return states


def enrichment_facts(payload, hex_id, callsign, now, index=0, source="adsbdb"):
    response = payload.get("response")
    if not isinstance(response, dict) or not response:
        raise ValueError("missing ADSBDB response")
    metadata = response.get("aircraft") or {}
    registration, kind = safe_text(metadata.get("registration"), 16), safe_text(metadata.get("type"), 48)
    facts, missing = [], []
    if registration or kind:
        facts.append(fact(f"metadata.{index}", source, now, f"ADSBDB lists {hex_id}: registration {registration or 'unknown'}, type {kind or 'unknown'}."))
    else:
        missing.append(f"metadata.{hex_id}")
    route = response.get("flightroute") or {}
    origin = safe_text((route.get("origin") or {}).get("icao_code"), 4)
    destination = safe_text((route.get("destination") or {}).get("icao_code"), 4)
    if origin and destination and callsign:
        facts.append(fact(f"route.{index}", source, now, f"ADSBDB lists the route for {callsign} as {origin} to {destination}; this is database context, not a confirmed live flight plan."))
    else:
        missing.append(f"route.{hex_id}")
    return facts, missing


def fetch(url: str, timeout: float = 3, payload: dict | None = None, headers: dict | None = None):
    req = request.Request(url, data=None if payload is None else json.dumps(payload).encode(),
                          headers={"Content-Type": "application/json", "User-Agent": "adsb-assistant/1", **(headers or {})})
    with request.urlopen(req, timeout=max(0.05, timeout)) as response:
        body = response.read(MAX_BODY + 1)
    if len(body) > MAX_BODY:
        raise ValueError("upstream response exceeds limit")
    return body.decode("utf-8")


class Sources:
    def __init__(self, env=None):
        env = os.environ if env is None else env
        self.readsb = env.get("ADSB_ASSISTANT_READSB_URL", "http://127.0.0.1:30152/?all_with_pos")
        self.adsbdb = env.get("ADSB_ASSISTANT_ADSBDB_URL", "http://127.0.0.1:30888")
        self.metrics = env.get("ADSB_ASSISTANT_METRICS_URL", "http://127.0.0.1:9274/metrics")
        self.ml = env.get("ADSB_ASSISTANT_ML_URL", "http://127.0.0.1:9101/metrics")
        self.uat = env.get("ADSB_ASSISTANT_UAT_URL", "http://127.0.0.1:9979/metrics")
        self.state = env.get("ADSB_ASSISTANT_AUTOGAIN_STATE", "/var/lib/adsb/autogain/gain_index")

    def flights(self, question: str, deadline: float) -> dict:
        now = time.time()
        missing = []
        try:
            data = json.loads(fetch(self.readsb, min(3, deadline - time.monotonic())))
            timestamp = finite(data.get("now"))
            if timestamp is None or not -5 <= now - timestamp <= 60 or not isinstance(data.get("aircraft"), list):
                raise ValueError("stale or invalid snapshot")
        except (OSError, ValueError, AttributeError):
            return contract([fact("flights.unavailable", "readsb", now, "Live aircraft data is unavailable or stale.")], "unavailable", ["readsb"], now)
        aircraft = [a for a in data["aircraft"] if isinstance(a, dict) and finite(a.get("seen")) is not None and 0 <= float(a["seen"]) <= 60]
        targets = {x.upper() for x in IDENTIFIER.findall(question)}
        selected = [a for a in aircraft if not targets or str(a.get("hex", "")).upper() in targets or str(a.get("flight", "")).strip().upper() in targets or str(a.get("r", "")).upper() in targets]
        facts = [fact("flights.count", "readsb", timestamp, f"The receiver currently sees {len(aircraft)} aircraft.")]
        if targets and not selected:
            facts.append(fact("flights.no_match", "readsb", timestamp, "No currently visible aircraft matches that identifier."))
            missing.append("matching_aircraft")
        for index, item in enumerate(selected[:2]):
            hex_id = str(item.get("hex", "")).upper()
            if not re.fullmatch(r"[A-F0-9]{6}", hex_id):
                continue
            callsign = safe_text(item.get("flight"), 12).strip()
            detail = f"Aircraft {hex_id}" + (f" has callsign {callsign}" if callsign else " has no reported callsign")
            altitude = finite(item.get("alt_baro"))
            speed = finite(item.get("gs"))
            if altitude is not None:
                detail += f", barometric altitude {altitude:g} ft"
            if speed is not None:
                detail += f", ground speed {speed:g} kt"
            facts.append(fact(f"aircraft.{index}", "readsb", timestamp, detail + "."))
            endpoint = self.adsbdb + "/api/v0/aircraft/" + hex_id
            if callsign:
                endpoint += "?" + parse.urlencode({"callsign": callsign})
            try:
                payload = json.loads(fetch(endpoint, min(2, deadline - time.monotonic())))
                extra, absent = enrichment_facts(payload, hex_id, callsign, now, index)
                facts.extend(extra)
                missing.extend(absent)
            except (OSError, ValueError, AttributeError):
                missing.append(f"adsbdb.{hex_id}")
        return contract(facts, "flights", missing, now)

    def window(self) -> dict:
        now = time.time()
        features, missing, timestamps = {}, [], {}
        for source, url, mapping in [
            ("readsb", self.metrics, {"readsb_sdr_gain": "gain_db", "readsb_aircraft_with_position": "positioned_aircraft", "readsb_signal_noise": "noise_dbfs"}),
            ("ml", self.ml, {"adsb_ml_rf_score": "rf_score", "adsb_ml_traffic_score": "traffic_score"}),
            ("uat", self.uat, {"uat_aircraft_total": "uat_aircraft", "uat_aircraft_with_position": "uat_positioned_aircraft"}),
        ]:
            try:
                metrics = parse_prometheus_metrics(fetch(url))
                observed = now
                if source == "readsb":
                    snapshot = json.loads(fetch(self.readsb))
                    observed = finite(snapshot.get("now"))
                    if observed is None or not -5 <= now - observed <= 60:
                        raise ValueError("stale readsb data")
                if source == "ml" and (metrics.get("adsb_ml_pipeline_up") != 1 or not -5 <= now - metrics.get("adsb_ml_last_sample_timestamp", 0) <= 120):
                    raise ValueError("stale ML metrics")
                if source == "uat" and (metrics.get("uat_exporter_up") != 1 or not -5 <= now - metrics.get("uat_last_success_timestamp_seconds", 0) <= 60):
                    raise ValueError("stale UAT metrics")
                timestamps[source] = metrics.get("adsb_ml_last_sample_timestamp" if source == "ml" else "uat_last_success_timestamp_seconds", observed)
                for source_key, target in mapping.items():
                    if source_key in metrics:
                        features[target] = metrics[source_key]
                    else:
                        missing.append(target)
                if source == "readsb":
                    if "readsb_messages_valid" in metrics and "readsb_signal_strong" in metrics:
                        rate, ratio = derive_readsb_window_metrics(metrics["readsb_messages_valid"], metrics["readsb_signal_strong"])
                        features.update(messages_per_second=rate, strong_ratio=ratio)
                    else:
                        missing.append("1090_message_rate")
            except (OSError, ValueError, AttributeError):
                missing.append(source)
        try:
            with Path(self.state).open() as stream:
                state = json.loads(stream.read(256 * 1024))
            sample_time = finite(state.get("last_sample_at"))
            if sample_time is None or not -5 <= now - sample_time <= 180:
                raise ValueError("stale autogain state")
            timestamps["autogain"] = sample_time
            phase, gps = state.get("phase"), state.get("last_gps_source")
            if phase in {"stable", "initial_calibration", "maintenance_calibration", "uninitialized", "error"}:
                features["calibration_phase"] = phase
            if gps in {"gps", "gpsd", "fallback", "receiver", "unknown", "none"}:
                features["gps_source"] = gps
            sample = state.get("last_sample") or {}
            accuracy = finite(sample.get("gps_horizontal_error_meters"))
            if accuracy is not None:
                features["gps_horizontal_error_meters"] = accuracy
        except (OSError, ValueError, AttributeError):
            missing.append("autogain_gps")
        try:
            features["services"] = service_health()
            timestamps["services"] = now
        except (OSError, ValueError, subprocess.SubprocessError):
            missing.append("service_health")
        return {"schema_version": 1, "timestamp": now, "window_start": timestamps.get("readsb", now) - 60,
                "window_seconds": 60, "source_timestamps": timestamps, "station_id": "local", "band": "1090+978",
                "features": features, "missing_data": sorted(set(missing))}
