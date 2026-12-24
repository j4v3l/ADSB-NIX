import json
import os
import time
from typing import Any, Optional
from urllib import error, request

from json_tools import extract_json_object
from prometheus_client import Counter, Gauge, Histogram, start_http_server
from prometheus_text import derive_readsb_window_metrics, parse_prometheus_metrics


g_pipeline_up = Gauge("adsb_ai_pipeline_up", "AI pipeline health (1=up)", ["receiver"])
g_last_sample = Gauge("adsb_ai_last_sample_timestamp", "Unix timestamp of last AI sample", ["receiver"])
g_congestion = Gauge("adsb_ai_congestion_risk", "AI-estimated congestion risk [0..1]", ["receiver"])
g_anomaly = Gauge("adsb_ai_anomaly_risk", "AI-estimated anomaly risk [0..1]", ["receiver"])
g_confidence = Gauge("adsb_ai_confidence", "AI confidence [0..1]", ["receiver"])
g_recommendation = Gauge(
    "adsb_ai_recommendation_active",
    "Active AI recommendation (1 for selected recommendation)",
    ["receiver", "recommendation"],
)
g_aircraft_count = Gauge("adsb_ai_observed_aircraft_count", "Aircraft observed in snapshot", ["receiver"])
g_msg_rate = Gauge("adsb_ai_observed_msg_rate", "Observed message rate (messages/s)", ["receiver"])
h_latency = Histogram("adsb_ai_inference_latency_seconds", "AI inference latency")
c_calls = Counter("adsb_ai_calls_total", "AI calls", ["receiver", "status"])


def _float_env(name: str, default: float) -> float:
    raw = os.environ.get(name)
    if raw is None:
        return default
    try:
        return float(raw)
    except ValueError:
        return default


def _safe_float(value: Any, default: float = 0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _clamp(value: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, value))


def _fetch_text(url: str, timeout: float = 5.0) -> str:
    req = request.Request(url, headers={"User-Agent": "adsb-ai-exporter/1.0"})
    with request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", errors="replace")


def _fetch_json(url: str, timeout: float = 5.0) -> dict[str, Any]:
    payload = _fetch_text(url, timeout=timeout)
    parsed = json.loads(payload)
    return parsed if isinstance(parsed, dict) else {}


def _ollama_insight(
    ollama_url: str,
    model: str,
    timeout: float,
    receiver: str,
    aircraft_count: float,
    msg_rate: float,
    strong_ratio: float,
    signal_avg: float,
    signal_noise: float,
) -> Optional[dict[str, Any]]:
    prompt = (
        "You are an ADS-B anomaly assistant. Respond ONLY valid minified JSON with keys: "
        "congestion_risk (0..1), anomaly_risk (0..1), confidence (0..1), "
        "recommended_action (one of monitor|increase_gain|decrease_gain|investigate), summary. "
        "No markdown and no extra keys. "
        f"Input: receiver={receiver}, aircraft_count={aircraft_count:.2f}, "
        f"msg_rate={msg_rate:.3f}, strong_ratio={strong_ratio:.3f}, "
        f"signal_avg={signal_avg:.3f}, signal_noise={signal_noise:.3f}."
    )

    payload = {
        "model": model,
        "prompt": prompt,
        "stream": False,
        "format": "json",
        "options": {
            "temperature": 0.1,
        },
    }

    req = request.Request(
        ollama_url,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    with request.urlopen(req, timeout=timeout) as resp:
        body = resp.read().decode("utf-8", errors="replace")
    outer = json.loads(body)
    if not isinstance(outer, dict):
        return None
    response = outer.get("response")
    if not isinstance(response, str):
        return None
    return extract_json_object(response)


def _heuristic_fallback(aircraft_count: float, msg_rate: float, strong_ratio: float, signal_noise: float) -> dict[str, Any]:
    congestion_risk = _clamp((aircraft_count / 120.0), 0.0, 1.0)
    traffic_component = _clamp(msg_rate / 80.0, 0.0, 1.0)
    rf_component = _clamp((signal_noise / 20.0), 0.0, 1.0)
    saturation_component = _clamp((strong_ratio - 0.12) * 4.0, 0.0, 1.0)
    anomaly_risk = _clamp(max(rf_component, saturation_component, 1.0 - traffic_component), 0.0, 1.0)

    if saturation_component > 0.6:
        action = "decrease_gain"
    elif traffic_component < 0.2 and aircraft_count < 10:
        action = "investigate"
    else:
        action = "monitor"

    return {
        "congestion_risk": congestion_risk,
        "anomaly_risk": anomaly_risk,
        "confidence": 0.35,
        "recommended_action": action,
        "summary": "heuristic fallback",
    }


def run() -> None:
    listen_port = int(_float_env("ADSB_AI_LISTEN_PORT", 9102))
    receiver = os.environ.get("ADSB_AI_RECEIVER", "adsb-station")
    readsb_api_url = os.environ.get("ADSB_AI_READSB_API_URL", "http://127.0.0.1:30152/?all_with_pos")
    prom_metrics_url = os.environ.get("ADSB_AI_PROM_METRICS_URL", "http://127.0.0.1:9274/metrics")
    ollama_url = os.environ.get("ADSB_AI_OLLAMA_URL", "http://127.0.0.1:11434/api/generate")
    model = os.environ.get("ADSB_AI_MODEL", "qwen2.5:3b")
    poll_interval = max(5.0, _float_env("ADSB_AI_POLL_INTERVAL_SECONDS", 30.0))
    req_timeout = max(3.0, _float_env("ADSB_AI_REQUEST_TIMEOUT_SECONDS", 15.0))

    recommendation_values = ["monitor", "increase_gain", "decrease_gain", "investigate"]

    start_http_server(listen_port)

    while True:
        loop_start = time.time()
        pipeline_ok = 1

        try:
            api_data = _fetch_json(readsb_api_url, timeout=req_timeout)
            aircraft = api_data.get("aircraft", []) if isinstance(api_data.get("aircraft", []), list) else []
            aircraft_count = _safe_float(api_data.get("resultCount"), default=float(len(aircraft)))
        except (error.URLError, TimeoutError, ValueError, OSError, json.JSONDecodeError):
            pipeline_ok = 0
            aircraft_count = 0.0

        try:
            metrics_text = _fetch_text(prom_metrics_url, timeout=req_timeout)
            metrics = parse_prometheus_metrics(metrics_text)
        except (error.URLError, TimeoutError, ValueError, OSError):
            pipeline_ok = 0
            metrics = {}

        now_ts = time.time()
        valid_total = _safe_float(metrics.get("readsb_messages_valid"), 0.0)
        strong_total = _safe_float(metrics.get("readsb_signal_strong"), 0.0)
        signal_avg = _safe_float(metrics.get("readsb_signal_avg"), 0.0)
        signal_noise = _safe_float(metrics.get("readsb_signal_noise"), 0.0)

        msg_rate, strong_ratio = derive_readsb_window_metrics(valid_total, strong_total)

        insight = None
        call_status = "ok"
        try:
            insight = _ollama_insight(
                ollama_url=ollama_url,
                model=model,
                timeout=req_timeout,
                receiver=receiver,
                aircraft_count=aircraft_count,
                msg_rate=msg_rate,
                strong_ratio=strong_ratio,
                signal_avg=signal_avg,
                signal_noise=signal_noise,
            )
            if insight is None:
                call_status = "parse_error"
        except Exception:
            call_status = "ollama_error"

        if insight is None:
            insight = _heuristic_fallback(
                aircraft_count=aircraft_count,
                msg_rate=msg_rate,
                strong_ratio=strong_ratio,
                signal_noise=signal_noise,
            )
            pipeline_ok = 0

        congestion = _clamp(_safe_float(insight.get("congestion_risk"), 0.0), 0.0, 1.0)
        anomaly = _clamp(_safe_float(insight.get("anomaly_risk"), 0.0), 0.0, 1.0)
        confidence = _clamp(_safe_float(insight.get("confidence"), 0.0), 0.0, 1.0)
        recommendation = str(insight.get("recommended_action", "monitor")).strip().lower()
        if recommendation not in recommendation_values:
            recommendation = "monitor"

        c_calls.labels(receiver, call_status).inc()
        g_pipeline_up.labels(receiver).set(pipeline_ok)
        g_last_sample.labels(receiver).set(now_ts)
        g_aircraft_count.labels(receiver).set(aircraft_count)
        g_msg_rate.labels(receiver).set(msg_rate)
        g_congestion.labels(receiver).set(congestion)
        g_anomaly.labels(receiver).set(anomaly)
        g_confidence.labels(receiver).set(confidence)

        for candidate in recommendation_values:
            g_recommendation.labels(receiver, candidate).set(1 if candidate == recommendation else 0)

        h_latency.observe(max(0.0001, time.time() - loop_start))
        time.sleep(max(0.1, poll_interval - (time.time() - loop_start)))


if __name__ == "__main__":
    run()
