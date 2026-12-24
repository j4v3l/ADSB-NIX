#!/usr/bin/env python3
"""Stateful, GPS-aware gain calibration for a local readsb receiver."""

from __future__ import annotations

import argparse
import json
import math
import os
import statistics
import subprocess
import sys
import tempfile
import time
from dataclasses import asdict, dataclass, replace
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterable, Optional


LEGACY_GAIN_STEPS = [
    0.0,
    0.9,
    1.4,
    2.7,
    3.7,
    7.7,
    8.7,
    12.5,
    14.4,
    15.7,
    16.6,
    19.7,
    20.7,
    22.9,
    25.4,
    28.0,
    29.7,
    32.8,
    33.8,
    36.4,
    40.2,
    42.1,
    43.4,
    43.9,
    44.5,
    48.0,
    49.6,
]

NM_IN_METERS = 1852.0


@dataclass(frozen=True)
class ControllerConfig:
    objective: str
    initial_gain: float
    candidate_gains: tuple[float, ...]
    settle_samples: int
    measure_samples: int
    calibration_passes: int
    maintenance_interval_hours: float
    switch_margin_percent: float
    min_messages: int
    strong_low_percent: float
    strong_high_percent: float
    overload_strong_percent: float
    max_noise_dbfs: float
    gps_enabled: bool
    gps_max_horizontal_error_meters: float
    gps_max_age_seconds: float
    far_threshold_nm: float
    apply_timeout_seconds: float


@dataclass(frozen=True)
class ReceiverPosition:
    lat: float
    lon: float
    source: str
    horizontal_error_meters: Optional[float]


@dataclass(frozen=True)
class Sample:
    timestamp: float
    gain: float
    messages_valid: int
    positions: int
    positioned_aircraft: int
    strong_percent: float
    signal_dbfs: float
    noise_dbfs: float
    samples_dropped: int
    samples_lost: int
    distance_p90_nm: float
    far_aircraft: int
    gps_source: str
    receiver_lat: float
    receiver_lon: float
    gps_horizontal_error_meters: Optional[float]


class ControllerError(RuntimeError):
    pass


def _number(value: Any, default: float = 0.0) -> float:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return default
    return number if math.isfinite(number) else default


def _integer(value: Any, default: int = 0) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _median(values: Iterable[float]) -> float:
    materialized = list(values)
    return float(statistics.median(materialized)) if materialized else 0.0


def percentile(values: Iterable[float], percentile_value: float) -> float:
    materialized = sorted(values)
    if not materialized:
        return 0.0
    index = round((len(materialized) - 1) * percentile_value)
    return float(materialized[max(0, min(len(materialized) - 1, index))])


def haversine_nm(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    first = math.radians(lat1)
    second = math.radians(lat2)
    delta_lat = math.radians(lat2 - lat1)
    delta_lon = math.radians(lon2 - lon1)
    value = (
        math.sin(delta_lat / 2.0) ** 2
        + math.cos(first) * math.cos(second) * math.sin(delta_lon / 2.0) ** 2
    )
    meters = 6371000.0 * 2.0 * math.atan2(math.sqrt(value), math.sqrt(max(0.0, 1.0 - value)))
    return meters / NM_IN_METERS


def _gps_timestamp(value: Any) -> Optional[float]:
    if not isinstance(value, str) or not value:
        return None
    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed.timestamp()


def choose_receiver_position(
    gps: dict[str, Any],
    receiver: dict[str, Any],
    *,
    now: float,
    gps_enabled: bool,
    max_horizontal_error_meters: float,
    max_age_seconds: float,
) -> ReceiverPosition:
    gps_lat = gps.get("lat")
    gps_lon = gps.get("lon")
    horizontal_error = gps.get("eph")
    if horizontal_error is None:
        epx = _number(gps.get("epx"), -1.0)
        epy = _number(gps.get("epy"), -1.0)
        if epx >= 0 and epy >= 0:
            horizontal_error = math.hypot(epx, epy)
    horizontal_error_number = _number(horizontal_error, math.inf)
    gps_time = _gps_timestamp(gps.get("time"))
    gps_fresh = gps_time is not None and abs(now - gps_time) <= max_age_seconds

    if (
        gps_enabled
        and _integer(gps.get("mode")) >= 2
        and _integer(gps.get("status"), 1) >= 1
        and gps_lat is not None
        and gps_lon is not None
        and gps_fresh
        and horizontal_error_number <= max_horizontal_error_meters
    ):
        return ReceiverPosition(
            lat=float(gps_lat),
            lon=float(gps_lon),
            source="gpsd",
            horizontal_error_meters=horizontal_error_number,
        )

    receiver_lat = receiver.get("lat")
    receiver_lon = receiver.get("lon")
    if receiver_lat is None or receiver_lon is None:
        raise ControllerError("neither a valid GPS fix nor receiver fallback coordinates are available")
    return ReceiverPosition(
        lat=float(receiver_lat),
        lon=float(receiver_lon),
        source="receiver",
        horizontal_error_meters=None,
    )


def sample_from_payloads(
    stats: dict[str, Any],
    aircraft_payload: dict[str, Any],
    gps: dict[str, Any],
    receiver: dict[str, Any],
    config: ControllerConfig,
) -> Sample:
    now = _number(stats.get("now"), time.time())
    position = choose_receiver_position(
        gps,
        receiver,
        now=now,
        gps_enabled=config.gps_enabled,
        max_horizontal_error_meters=config.gps_max_horizontal_error_meters,
        max_age_seconds=config.gps_max_age_seconds,
    )

    last_minute = stats.get("last1min") if isinstance(stats.get("last1min"), dict) else {}
    local = last_minute.get("local") if isinstance(last_minute.get("local"), dict) else {}
    accepted = local.get("accepted") if isinstance(local.get("accepted"), list) else []
    messages_valid = sum(_integer(value) for value in accepted)
    if messages_valid <= 0:
        messages_valid = _integer(last_minute.get("messages_valid"))
    strong = _integer(local.get("strong_signals"))
    strong_percent = 100.0 * strong / max(1, messages_valid)

    distances: list[float] = []
    aircraft = aircraft_payload.get("aircraft")
    if not isinstance(aircraft, list):
        aircraft = []
    for entry in aircraft:
        if not isinstance(entry, dict):
            continue
        if _number(entry.get("seen_pos"), 9999.0) > 15.0:
            continue
        aircraft_type = str(entry.get("type", ""))
        if aircraft_type and not aircraft_type.startswith("adsb_"):
            continue
        lat = entry.get("lat")
        lon = entry.get("lon")
        if lat is None or lon is None:
            continue
        distances.append(haversine_nm(position.lat, position.lon, float(lat), float(lon)))

    return Sample(
        timestamp=now,
        gain=_number(stats.get("gain_db"), config.initial_gain),
        messages_valid=messages_valid,
        positions=_integer(last_minute.get("position_count_total")),
        positioned_aircraft=len(distances),
        strong_percent=strong_percent,
        signal_dbfs=_number(local.get("signal"), -99.0),
        noise_dbfs=_number(local.get("noise"), -99.0),
        samples_dropped=_integer(local.get("samples_dropped")),
        samples_lost=_integer(local.get("samples_lost")),
        distance_p90_nm=percentile(distances, 0.9),
        far_aircraft=sum(distance >= config.far_threshold_nm for distance in distances),
        gps_source=position.source,
        receiver_lat=position.lat,
        receiver_lon=position.lon,
        gps_horizontal_error_meters=position.horizontal_error_meters,
    )


def aggregate_candidates(
    candidate_samples: dict[str, list[dict[str, Any]]], config: ControllerConfig
) -> dict[float, dict[str, Any]]:
    aggregates: dict[float, dict[str, Any]] = {}
    for gain_text, raw_samples in candidate_samples.items():
        if not raw_samples:
            continue
        gain = float(gain_text)
        fields = {
            "messages_valid": _median(_number(sample.get("messages_valid")) for sample in raw_samples),
            "positions": _median(_number(sample.get("positions")) for sample in raw_samples),
            "positioned_aircraft": _median(
                _number(sample.get("positioned_aircraft")) for sample in raw_samples
            ),
            "strong_percent": _median(_number(sample.get("strong_percent")) for sample in raw_samples),
            "noise_dbfs": _median(_number(sample.get("noise_dbfs"), -99.0) for sample in raw_samples),
            "distance_p90_nm": _median(_number(sample.get("distance_p90_nm")) for sample in raw_samples),
            "far_aircraft": _median(_number(sample.get("far_aircraft")) for sample in raw_samples),
            "sample_count": len(raw_samples),
        }
        fields["rejected"] = bool(
            any(_integer(sample.get("messages_valid")) < config.min_messages for sample in raw_samples)
            or fields["strong_percent"] > config.overload_strong_percent
            or fields["noise_dbfs"] > config.max_noise_dbfs
            or any(
                _integer(sample.get("samples_dropped")) > 0 or _integer(sample.get("samples_lost")) > 0
                for sample in raw_samples
            )
        )
        aggregates[gain] = fields

    valid = [values for values in aggregates.values() if not values["rejected"]]
    maxima = {
        field: max([_number(values[field]) for values in valid] or [1.0])
        for field in ("messages_valid", "positions", "positioned_aircraft", "distance_p90_nm", "far_aircraft")
    }
    weights = {
        "balanced": (0.40, 0.30, 0.10, 0.20),
        "messages": (0.65, 0.25, 0.05, 0.05),
        "range": (0.20, 0.20, 0.10, 0.50),
    }[config.objective]

    for values in aggregates.values():
        if values["rejected"]:
            values["score"] = None
            continue
        message_score = values["messages_valid"] / max(1.0, maxima["messages_valid"])
        position_score = values["positions"] / max(1.0, maxima["positions"])
        aircraft_score = values["positioned_aircraft"] / max(1.0, maxima["positioned_aircraft"])
        range_score = 0.5 * (
            values["distance_p90_nm"] / max(1.0, maxima["distance_p90_nm"])
            + values["far_aircraft"] / max(1.0, maxima["far_aircraft"])
        )
        score = (
            weights[0] * message_score
            + weights[1] * position_score
            + weights[2] * aircraft_score
            + weights[3] * range_score
        )
        if values["strong_percent"] > config.strong_high_percent:
            span = max(0.1, config.overload_strong_percent - config.strong_high_percent)
            penalty = min(0.25, 0.25 * (values["strong_percent"] - config.strong_high_percent) / span)
            score *= 1.0 - penalty
        values["score"] = score
    return aggregates


def select_initial_gain(aggregates: dict[float, dict[str, Any]], margin_percent: float) -> tuple[float, float]:
    scored = [(gain, _number(values.get("score"))) for gain, values in aggregates.items() if values.get("score") is not None]
    if not scored:
        raise ControllerError("calibration produced no safe gain candidates")
    best_score = max(score for _, score in scored)
    eligible = [gain for gain, score in scored if score >= best_score * (1.0 - margin_percent / 100.0)]
    selected = min(eligible)
    return selected, next(score for gain, score in scored if gain == selected)


def select_maintenance_gain(
    aggregates: dict[float, dict[str, Any]], incumbent: float, margin_percent: float
) -> tuple[float, float]:
    incumbent_values = aggregates.get(incumbent)
    if not incumbent_values or incumbent_values.get("score") is None:
        return select_initial_gain(aggregates, margin_percent)
    incumbent_score = _number(incumbent_values.get("score"))
    challengers = [
        (gain, _number(values.get("score")))
        for gain, values in aggregates.items()
        if gain != incumbent and values.get("score") is not None
    ]
    improved = [
        (gain, score)
        for gain, score in challengers
        if score >= incumbent_score * (1.0 + margin_percent / 100.0)
    ]
    if not improved:
        return incumbent, incumbent_score
    best_score = max(score for _, score in improved)
    selected = min(gain for gain, score in improved if math.isclose(score, best_score, rel_tol=1e-9))
    return selected, best_score


def initial_sequence(candidates: tuple[float, ...], passes: int) -> list[float]:
    sequence: list[float] = []
    for pass_index in range(passes):
        sequence.extend(candidates if pass_index % 2 == 0 else reversed(candidates))
    return sequence


def maintenance_sequence(candidates: tuple[float, ...], incumbent: float) -> list[float]:
    index = min(range(len(candidates)), key=lambda candidate_index: abs(candidates[candidate_index] - incumbent))
    sequence = [candidates[index]]
    if index > 0:
        sequence.extend([candidates[index - 1], candidates[index]])
    if index + 1 < len(candidates):
        sequence.extend([candidates[index + 1], candidates[index]])
    return sequence


def load_state(path: Path, live_gain: float, now: float) -> dict[str, Any]:
    if not path.exists():
        return {"version": 1, "phase": "uninitialized", "current_gain": live_gain, "created_at": now}
    raw = path.read_text(encoding="utf-8").strip()
    if not raw:
        return {"version": 1, "phase": "uninitialized", "current_gain": live_gain, "created_at": now}
    try:
        state = json.loads(raw)
    except json.JSONDecodeError:
        try:
            legacy_index = int(raw)
        except ValueError as exc:
            raise ControllerError(f"invalid controller state in {path}") from exc
        legacy_gain = (
            LEGACY_GAIN_STEPS[legacy_index]
            if 0 <= legacy_index < len(LEGACY_GAIN_STEPS)
            else live_gain
        )
        return {
            "version": 1,
            "phase": "uninitialized",
            "current_gain": live_gain,
            "legacy_gain": legacy_gain,
            "migrated_legacy_index": legacy_index,
            "created_at": now,
        }
    if isinstance(state, int):
        legacy_index = state
        legacy_gain = (
            LEGACY_GAIN_STEPS[legacy_index]
            if 0 <= legacy_index < len(LEGACY_GAIN_STEPS)
            else live_gain
        )
        return {
            "version": 1,
            "phase": "uninitialized",
            "current_gain": live_gain,
            "legacy_gain": legacy_gain,
            "migrated_legacy_index": legacy_index,
            "created_at": now,
        }
    if not isinstance(state, dict):
        raise ControllerError(f"controller state in {path} is not an object")
    state.setdefault("version", 1)
    state["current_gain"] = live_gain
    return state


def save_state(path: Path, state: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as output:
            os.fchmod(output.fileno(), 0o644)
            json.dump(state, output, sort_keys=True, separators=(",", ":"))
            output.write("\n")
            output.flush()
            os.fsync(output.fileno())
        os.replace(temporary_name, path)
    finally:
        if os.path.exists(temporary_name):
            os.unlink(temporary_name)


class DockerBackend:
    def __init__(self, runtime: str, container: str, config: ControllerConfig):
        self.runtime = runtime
        self.container = container
        self.config = config

    def _run(self, arguments: list[str], timeout: float = 10.0) -> str:
        process = subprocess.run(
            [self.runtime, "exec", self.container, *arguments],
            check=False,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        if process.returncode != 0:
            message = process.stderr.strip() or process.stdout.strip() or f"exit {process.returncode}"
            raise ControllerError(message)
        return process.stdout

    def read_json(self, path: str, *, optional: bool = False) -> dict[str, Any]:
        try:
            payload = self._run(["cat", path])
            decoded = json.loads(payload)
        except (ControllerError, json.JSONDecodeError):
            if optional:
                return {}
            raise
        if not isinstance(decoded, dict):
            if optional:
                return {}
            raise ControllerError(f"{path} did not contain a JSON object")
        return decoded

    def _gain_log_confirmed(self, gain: float, since: float) -> bool:
        since_text = datetime.fromtimestamp(since, tz=timezone.utc).isoformat()
        process = subprocess.run(
            [self.runtime, "logs", "--since", since_text, self.container],
            check=False,
            capture_output=True,
            text=True,
            timeout=5.0,
        )
        if process.returncode != 0:
            return False
        expected = f"rtlsdr: tuner gain set to {gain:.1f} dB"
        return expected in process.stdout or expected in process.stderr

    def sample(self) -> Sample:
        stats = self.read_json("/run/readsb/stats.json")
        aircraft = self.read_json("/run/readsb/aircraft.json")
        gps = self.read_json("/run/readsb/gpsd.json", optional=True)
        receiver = self.read_json("/run/readsb/receiver.json")
        return sample_from_payloads(stats, aircraft, gps, receiver, self.config)

    def set_gain(self, gain: float) -> Sample:
        gain_text = f"{gain:.1f}"
        started_at = time.time() - 1.0
        self._run(["sh", "-c", 'printf "%s\\n" "$1" > /run/readsb/setGain', "sh", gain_text])
        deadline = time.monotonic() + self.config.apply_timeout_seconds
        last_sample: Optional[Sample] = None
        while time.monotonic() < deadline:
            time.sleep(0.5)
            last_sample = self.sample()
            if math.isclose(last_sample.gain, gain, abs_tol=0.05):
                return last_sample
            if self._gain_log_confirmed(gain, started_at):
                return replace(last_sample, gain=gain)
        observed = "unknown" if last_sample is None else f"{last_sample.gain:.1f}"
        raise ControllerError(f"gain application was not verified: requested={gain_text} observed={observed}")


class Controller:
    def __init__(
        self,
        config: ControllerConfig,
        state_path: Path,
        backend: DockerBackend,
        clock: Callable[[], float] = time.time,
    ):
        self.config = config
        self.state_path = state_path
        self.backend = backend
        self.clock = clock

    def _start_sequence(self, state: dict[str, Any], kind: str, sequence: list[float], now: float) -> None:
        state.update(
            {
                "phase": kind,
                "sequence": sequence,
                "sequence_index": 0,
                "active_target": None,
                "settle_remaining": 0,
                "window_samples": [],
                "candidate_samples": {},
                "rejected_candidates": {},
                "invalid_windows": 0,
                "calibration_started_at": now,
            }
        )

    def _apply_gain(self, state: dict[str, Any], gain: float, now: float) -> Sample:
        try:
            verified = self.backend.set_gain(gain)
        except ControllerError:
            state["apply_failures"] = _integer(state.get("apply_failures")) + 1
            save_state(self.state_path, state)
            raise
        state.update(
            {
                "apply_failures": 0,
                "current_gain": verified.gain,
                "last_verified_change": now,
                "last_gps_source": verified.gps_source,
            }
        )
        return verified

    def _activate_target(self, state: dict[str, Any], sample: Sample, now: float) -> bool:
        sequence = state["sequence"]
        target = float(sequence[_integer(state.get("sequence_index"))])
        already_active = state.get("active_target") is not None and math.isclose(
            _number(state.get("active_target")), target, abs_tol=0.05
        )
        runtime_matches = math.isclose(sample.gain, target, abs_tol=0.05)
        if already_active and runtime_matches:
            return False
        if not runtime_matches:
            sample = self._apply_gain(state, target, now)
        state.update(
            {
                "active_target": target,
                "current_gain": sample.gain,
                "settle_remaining": max(0, self.config.settle_samples - 1),
                "window_samples": [],
                "last_gps_source": sample.gps_source,
            }
        )
        return True

    def _finish_calibration(self, state: dict[str, Any], now: float) -> dict[str, Any]:
        aggregates = aggregate_candidates(state.get("candidate_samples", {}), self.config)
        for gain_text, rejection in state.get("rejected_candidates", {}).items():
            aggregates[float(gain_text)] = {
                "rejected": True,
                "score": None,
                **rejection,
            }
        serialized = {f"{gain:.1f}": values for gain, values in sorted(aggregates.items())}
        if state["phase"] == "maintenance_calibration":
            incumbent = _number(state.get("selected_gain"), self.config.initial_gain)
            selected, score = select_maintenance_gain(
                aggregates, incumbent, self.config.switch_margin_percent
            )
        else:
            selected, score = select_initial_gain(aggregates, self.config.switch_margin_percent)
        current = _number(state.get("current_gain"), selected)
        if not math.isclose(current, selected, abs_tol=0.05):
            verified = self._apply_gain(state, selected, now)
            current = verified.gain
        state.update(
            {
                "phase": "stable",
                "selected_gain": selected,
                "selected_score": score,
                "current_gain": current,
                "candidate_results": serialized,
                "last_calibration": now,
                "calibration_completed_at": now,
                "overload_streak": 0,
            }
        )
        for key in (
            "sequence",
            "sequence_index",
            "active_target",
            "settle_remaining",
            "window_samples",
            "candidate_samples",
            "rejected_candidates",
            "invalid_windows",
        ):
            state.pop(key, None)
        return {
            "action": "calibration_complete",
            "selected_gain": selected,
            "selected_score": score,
            "candidate_results": serialized,
        }

    def _calibration_tick(self, state: dict[str, Any], sample: Sample, now: float) -> dict[str, Any]:
        try:
            activated = self._activate_target(state, sample, now)
        except ControllerError as exc:
            if _integer(state.get("apply_failures")) < 3:
                raise
            failed_gain = float(state["sequence"][_integer(state.get("sequence_index"))])
            state.setdefault("rejected_candidates", {})[f"{failed_gain:.1f}"] = {
                "reason": "gain application failed verification three times",
                "error": str(exc),
            }
            state.update(
                {
                    "apply_failures": 0,
                    "active_target": None,
                    "settle_remaining": 0,
                    "window_samples": [],
                    "sequence_index": _integer(state.get("sequence_index")) + 1,
                }
            )
            if state["sequence_index"] >= len(state["sequence"]):
                result = self._finish_calibration(state, now)
                save_state(self.state_path, state)
                return result
            save_state(self.state_path, state)
            return {
                "action": "candidate_rejected",
                "gain": failed_gain,
                "reason": "gain_application_failure",
                "sequence_index": state["sequence_index"],
                "sequence_total": len(state["sequence"]),
            }

        if activated:
            save_state(self.state_path, state)
            return {
                "action": "set_candidate",
                "phase": state["phase"],
                "gain": state["active_target"],
                "settle_remaining": state["settle_remaining"],
            }

        state["current_gain"] = sample.gain
        state["last_gps_source"] = sample.gps_source
        settle_remaining = _integer(state.get("settle_remaining"))
        if settle_remaining > 0:
            state["settle_remaining"] = settle_remaining - 1
            save_state(self.state_path, state)
            return {
                "action": "settling",
                "phase": state["phase"],
                "gain": sample.gain,
                "settle_remaining": state["settle_remaining"],
                "gps_source": sample.gps_source,
            }

        insufficient_traffic = sample.messages_valid < self.config.min_messages
        if insufficient_traffic:
            state["invalid_windows"] = _integer(state.get("invalid_windows")) + 1

        windows = state.setdefault("window_samples", [])
        windows.append(asdict(sample))
        if len(windows) < self.config.measure_samples:
            save_state(self.state_path, state)
            return {
                "action": "measuring",
                "phase": state["phase"],
                "gain": sample.gain,
                "sample": len(windows),
                "required": self.config.measure_samples,
                "messages_valid": sample.messages_valid,
                "sample_valid": not insufficient_traffic,
                "strong_percent": round(sample.strong_percent, 3),
                "distance_p90_nm": round(sample.distance_p90_nm, 2),
                "gps_source": sample.gps_source,
            }

        key = f"{_number(state['active_target']):.1f}"
        state.setdefault("candidate_samples", {}).setdefault(key, []).extend(windows)
        state["window_samples"] = []
        state["sequence_index"] = _integer(state.get("sequence_index")) + 1
        if state["sequence_index"] >= len(state["sequence"]):
            result = self._finish_calibration(state, now)
            save_state(self.state_path, state)
            return result

        state["active_target"] = None
        next_sample = sample
        self._activate_target(state, next_sample, now)
        save_state(self.state_path, state)
        return {
            "action": "candidate_complete",
            "completed_gain": float(key),
            "next_gain": state["active_target"],
            "sequence_index": state["sequence_index"],
            "sequence_total": len(state["sequence"]),
        }

    def _stable_tick(self, state: dict[str, Any], sample: Sample, now: float) -> dict[str, Any]:
        selected = _number(state.get("selected_gain"), self.config.initial_gain)
        if not math.isclose(sample.gain, selected, abs_tol=0.05):
            verified = self._apply_gain(state, selected, now)
            state["current_gain"] = verified.gain
            save_state(self.state_path, state)
            return {"action": "restored_selected_gain", "gain": verified.gain}

        overloaded = (
            sample.strong_percent > self.config.overload_strong_percent
            or sample.noise_dbfs > self.config.max_noise_dbfs
        )
        state["overload_streak"] = _integer(state.get("overload_streak")) + 1 if overloaded else 0
        state.update(
            {
                "current_gain": sample.gain,
                "last_sample_at": now,
                "last_gps_source": sample.gps_source,
                "last_sample": asdict(sample),
            }
        )
        if state["overload_streak"] >= 3:
            lower = [gain for gain in self.config.candidate_gains if gain < selected]
            if lower:
                reduced = max(lower)
                verified = self._apply_gain(state, reduced, now)
                state.update(
                    {
                        "selected_gain": reduced,
                        "current_gain": verified.gain,
                        "overload_streak": 0,
                        "emergency_reduction_at": now,
                    }
                )
                save_state(self.state_path, state)
                return {"action": "emergency_gain_reduction", "gain": reduced}

        interval = self.config.maintenance_interval_hours * 3600.0
        if now - _number(state.get("last_calibration"), now) >= interval:
            sequence = maintenance_sequence(self.config.candidate_gains, selected)
            self._start_sequence(state, "maintenance_calibration", sequence, now)
            result = self._calibration_tick(state, sample, now)
            return {**result, "maintenance_started": True}

        save_state(self.state_path, state)
        return {
            "action": "holding",
            "gain": selected,
            "messages_valid": sample.messages_valid,
            "strong_percent": round(sample.strong_percent, 3),
            "noise_dbfs": sample.noise_dbfs,
            "distance_p90_nm": round(sample.distance_p90_nm, 2),
            "gps_source": sample.gps_source,
            "overload_streak": state["overload_streak"],
        }

    def run_once(self) -> dict[str, Any]:
        sample = self.backend.sample()
        now = self.clock()
        state = load_state(self.state_path, sample.gain, now)
        if state.get("phase") == "error":
            state.update({"current_gain": sample.gain, "last_sample_at": now, "last_gps_source": sample.gps_source})
            save_state(self.state_path, state)
            return {"action": "error", "error": state.get("error", "controller stopped")}
        if state.get("phase") == "uninitialized":
            self._start_sequence(
                state,
                "initial_calibration",
                initial_sequence(self.config.candidate_gains, self.config.calibration_passes),
                now,
            )
        if state.get("phase") in ("initial_calibration", "maintenance_calibration"):
            return self._calibration_tick(state, sample, now)
        return self._stable_tick(state, sample, now)


def _config_from_args(args: argparse.Namespace) -> ControllerConfig:
    candidate_values = json.loads(args.candidate_gains)
    if not isinstance(candidate_values, list) or not candidate_values:
        raise ControllerError("candidate gains must be a non-empty JSON list")
    candidates = tuple(float(value) for value in candidate_values)
    if candidates != tuple(sorted(set(candidates))):
        raise ControllerError("candidate gains must be sorted and unique")
    return ControllerConfig(
        objective=args.objective,
        initial_gain=args.initial_gain,
        candidate_gains=candidates,
        settle_samples=args.settle_samples,
        measure_samples=args.measure_samples,
        calibration_passes=args.calibration_passes,
        maintenance_interval_hours=args.maintenance_interval_hours,
        switch_margin_percent=args.switch_margin_percent,
        min_messages=args.min_messages,
        strong_low_percent=args.strong_low_percent,
        strong_high_percent=args.strong_high_percent,
        overload_strong_percent=args.overload_strong_percent,
        max_noise_dbfs=args.max_noise_dbfs,
        gps_enabled=args.gps_enabled,
        gps_max_horizontal_error_meters=args.gps_max_horizontal_error_meters,
        gps_max_age_seconds=args.gps_max_age_seconds,
        far_threshold_nm=args.far_threshold_nm,
        apply_timeout_seconds=args.apply_timeout_seconds,
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", required=True)
    parser.add_argument("--container", required=True)
    parser.add_argument("--state-file", required=True)
    parser.add_argument("--objective", choices=("balanced", "messages", "range"), default="balanced")
    parser.add_argument("--initial-gain", type=float, default=22.9)
    parser.add_argument("--candidate-gains", default="[15.7,16.6,19.7,20.7,22.9,25.4,28.0,29.7,32.8]")
    parser.add_argument("--settle-samples", type=int, default=2)
    parser.add_argument("--measure-samples", type=int, default=5)
    parser.add_argument("--calibration-passes", type=int, default=2)
    parser.add_argument("--maintenance-interval-hours", type=float, default=24.0)
    parser.add_argument("--switch-margin-percent", type=float, default=5.0)
    parser.add_argument("--min-messages", type=int, default=500)
    parser.add_argument("--strong-low-percent", type=float, default=2.5)
    parser.add_argument("--strong-high-percent", type=float, default=6.0)
    parser.add_argument("--overload-strong-percent", type=float, default=10.0)
    parser.add_argument("--max-noise-dbfs", type=float, default=-15.0)
    parser.add_argument("--gps-enabled", action=argparse.BooleanOptionalAction, default=True)
    parser.add_argument("--gps-max-horizontal-error-meters", type=float, default=50.0)
    parser.add_argument("--gps-max-age-seconds", type=float, default=10.0)
    parser.add_argument("--far-threshold-nm", type=float, default=100.0)
    parser.add_argument("--apply-timeout-seconds", type=float, default=15.0)
    return parser


def main() -> int:
    try:
        args = build_parser().parse_args()
        config = _config_from_args(args)
        backend = DockerBackend(args.runtime, args.container, config)
        result = Controller(config, Path(args.state_file), backend).run_once()
        print(json.dumps(result, sort_keys=True, separators=(",", ":")))
        return 0 if result.get("action") != "error" else 1
    except (ControllerError, OSError, subprocess.SubprocessError, ValueError) as exc:
        print(json.dumps({"action": "error", "error": str(exc)}, sort_keys=True), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
