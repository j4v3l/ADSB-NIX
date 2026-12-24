import csv
import json
import os
import time
from typing import Any, Optional
from urllib import error, request

from exporter_state import ActiveGhostSeries, AnomalyEventGate
from prometheus_client import Counter, Gauge, Histogram, start_http_server
from prometheus_text import derive_readsb_window_metrics, parse_prometheus_metrics
from prototype import GhostTracker, RobustDirectionalDetector


# Core metrics
g_anom = Histogram('adsb_ml_anomaly_score', 'Anomaly score', ['receiver', 'type'], buckets=[0.0,0.01,0.05,0.1,0.2,0.3,0.4,0.5,0.6,0.7,0.8,0.9,1.0])
g_suggest = Gauge('adsb_ml_autogain_suggested_gain', 'Suggested gain', ['receiver'])
c_event = Counter('adsb_ml_anomaly_event_total', 'Anomaly events', ['receiver', 'type'])
h_latency = Histogram('adsb_ml_inference_latency_seconds', 'Inference latency', ['receiver'])

# Hardware-specific limits
MAX_GAIN = 49.6

# Human-readable / helper metrics
# Exposes a 0/1 gauge with a descriptive label so dashboards can show friendly text
g_event_info = Gauge('adsb_ml_anomaly_event_info', 'Anomaly event info (1 when active)', ['receiver', 'type', 'description'])
# Timestamp of last sample to help detect "no data" in dashboards
g_last_sample = Gauge('adsb_ml_last_sample_timestamp', 'Unix timestamp of last ML sample', ['receiver'])
# Binary indicator gauge for high anomaly (0/1) to make range queries simple
g_high = Gauge('adsb_ml_anomaly_high', 'High anomaly indicator (1 when score>threshold)', ['receiver', 'type'])
# Provide a simple gauge with the last anomaly score so Grafana timeseries panels can render it directly
g_anom_value = Gauge('adsb_ml_anomaly_score_value', 'Latest anomaly score value', ['receiver', 'type'])
# Ghost-detection metrics
g_ghost_active = Gauge('adsb_ml_ghost_active', 'Ghost plane active indicator (1 when detected)', ['hex', 'receiver', 'description'])
g_ghost_active_count = Gauge('adsb_ml_ghost_active_count', 'Active ghost plane series count', ['receiver'])
c_ghost = Counter('adsb_ml_ghost_event_total', 'Ghost plane events', ['receiver'])
g_pipeline_up = Gauge('adsb_ml_pipeline_up', 'ML pipeline input health (1=up)', ['receiver'])
g_rf_score = Gauge('adsb_ml_rf_score', 'RF anomaly sub-score', ['receiver'])
g_traffic_score = Gauge('adsb_ml_traffic_score', 'Traffic anomaly sub-score', ['receiver'])


def _float_env(name: str, default: float) -> float:
    raw = os.environ.get(name)
    if raw is None:
        return default
    try:
        return float(raw)
    except ValueError:
        return default


def _fetch_text(url: str, timeout: float = 4.0) -> str:
    req = request.Request(url, headers={'User-Agent': 'adsb-ml-exporter/1.0'})
    with request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode('utf-8', errors='replace')


def _fetch_json(url: str, timeout: float = 4.0) -> dict[str, Any]:
    payload = _fetch_text(url, timeout=timeout)
    data = json.loads(payload)
    if isinstance(data, dict):
        return data
    return {}


def _safe_float(value: Optional[float], default: float = 0.0) -> float:
    if value is None:
        return default
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _safe_optional_float(value: object) -> Optional[float]:
    if value is None:
        return None
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def _clamp(value: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, value))


def _safe_remove_ghost_metric(hex_id: str, receiver: str, description: str) -> None:
    try:
        g_ghost_active.remove(hex_id, receiver, description)
    except KeyError:
        pass


def run():
    listen_port = int(_float_env('ADSB_ML_LISTEN_PORT', 9101))
    receiver = os.environ.get('ADSB_ML_RECEIVER', 'adsb-station')
    poll_interval = _float_env('ADSB_ML_POLL_INTERVAL_SECONDS', 5.0)
    poll_interval = max(1.0, poll_interval)
    metrics_url = os.environ.get('ADSB_ML_METRICS_URL', 'http://127.0.0.1:9274/metrics')
    api_url = os.environ.get('ADSB_ML_READSB_API_URL', 'http://127.0.0.1:30152/?all_with_pos')
    high_threshold = _float_env('ADSB_ML_HIGH_THRESHOLD', 0.7)
    event_threshold = _float_env('ADSB_ML_EVENT_THRESHOLD', 0.8)
    max_ghost_speed = _float_env('ADSB_ML_GHOST_MAX_SPEED_KMH', 1500.0)
    ghost_active_ttl = _float_env('ADSB_ML_GHOST_ACTIVE_TTL_SECONDS', 300.0)
    ghost_max_active_series = int(_float_env('ADSB_ML_GHOST_MAX_ACTIVE_SERIES', 50.0))
    strong_ratio_target = _float_env('ADSB_ML_TARGET_STRONG_RATIO', 0.12)
    gain_step = _float_env('ADSB_ML_GAIN_STEP', 2.0)
    event_cooldown = _float_env('ADSB_ML_EVENT_COOLDOWN_SECONDS', 300.0)

    start_http_server(listen_port)

    rf_strong_detector = RobustDirectionalDetector(direction='high', warn_z=2.0, crit_z=5.0)
    rf_noise_detector = RobustDirectionalDetector(direction='high', warn_z=2.0, crit_z=5.0)
    traffic_drop_detector = RobustDirectionalDetector(direction='low', warn_z=2.0, crit_z=5.0)
    msg_rate_drop_detector = RobustDirectionalDetector(direction='low', warn_z=2.0, crit_z=5.0)

    ghost_tracker = GhostTracker(max_speed_kmh=max_ghost_speed)
    anomaly_events = AnomalyEventGate(cooldown_seconds=event_cooldown)
    active_ghosts = ActiveGhostSeries(ttl_seconds=ghost_active_ttl, max_series=ghost_max_active_series)

    # prepare a simple append-only CSV for human-readable ML event export
    # write CSVs to a writable state directory; allow override via env var
    out_dir = os.environ.get('ADSB_ML_DATA_DIR', '/var/lib/adsb-ml')
    try:
        os.makedirs(out_dir, exist_ok=True)
    except Exception:
        out_dir = os.path.dirname(__file__)
    out_path = os.path.join(out_dir, 'events.csv')
    write_header = not os.path.exists(out_path) or os.path.getsize(out_path) == 0
    csv_file = open(out_path, 'a', newline='')
    csv_writer = csv.writer(csv_file)
    if write_header:
        csv_writer.writerow(["timestamp", "receiver", "type", "score", "rssi", "median_rssi", "suggested_gain", "is_high", "description"])
    # prepare ghost CSV and state
    ghost_path = os.path.join(out_dir, 'ghosts.csv')
    write_ghost_header = not os.path.exists(ghost_path) or os.path.getsize(ghost_path) == 0
    ghost_file = open(ghost_path, 'a', newline='')
    ghost_writer = csv.writer(ghost_file)
    if write_ghost_header:
        ghost_writer.writerow(["timestamp", "receiver", "hex", "description", "lat", "lon", "prev_lat", "prev_lon", "speed_kmh"])
    while True:
        loop_start = time.time()
        pipeline_ok = 1

        try:
            metrics_text = _fetch_text(metrics_url)
            metrics = parse_prometheus_metrics(metrics_text)
        except (error.URLError, TimeoutError, ValueError, OSError):
            metrics = {}
            pipeline_ok = 0

        now_ts = time.time()
        valid_total = _safe_float(metrics.get('readsb_messages_valid'))
        strong_total = _safe_float(metrics.get('readsb_signal_strong'))
        noise_level = _safe_float(metrics.get('readsb_signal_noise'))
        signal_avg = _safe_float(metrics.get('readsb_signal_avg'))
        aircraft_with_pos = _safe_float(metrics.get('readsb_aircraft_with_position'))
        current_gain = _safe_float(metrics.get('readsb_sdr_gain'), default=20.0)

        msg_rate, strong_ratio = derive_readsb_window_metrics(valid_total, strong_total)

        score_rf = max(
            rf_strong_detector.score(strong_ratio),
            rf_noise_detector.score(noise_level),
        )
        score_traffic = max(
            traffic_drop_detector.score(aircraft_with_pos),
            msg_rate_drop_detector.score(msg_rate),
        )
        score = _clamp(max(score_rf, score_traffic), 0.0, 1.0)

        g_rf_score.labels(receiver).set(score_rf)
        g_traffic_score.labels(receiver).set(score_traffic)
        g_anom.labels(receiver, 'rf_interference').observe(score)

        gain_adjust = (strong_ratio_target - strong_ratio) * 16.0
        gain_adjust = _clamp(gain_adjust, -gain_step, gain_step)
        suggested = _clamp(current_gain + gain_adjust, 0.0, MAX_GAIN)
        if signal_avg < -30.0:
            suggested = max(0.0, suggested - gain_step)

        g_suggest.labels(receiver).set(suggested)

        is_high = 1 if score > high_threshold else 0
        g_high.labels(receiver, 'rf_interference').set(is_high)
        g_anom_value.labels(receiver, 'rf_interference').set(float(score))

        description = 'RF/traffic anomaly detected'
        anomaly_active = score > event_threshold
        if anomaly_active:
            g_event_info.labels(receiver, 'rf_interference', description).set(1)
            if anomaly_events.should_emit(receiver, 'rf_interference', True, now_ts):
                c_event.labels(receiver, 'rf_interference').inc()
                csv_writer.writerow([
                    int(now_ts),
                    receiver,
                    'rf_interference',
                    float(score),
                    float(signal_avg),
                    float(noise_level),
                    float(suggested),
                    int(is_high),
                    description,
                ])
                csv_file.flush()
        else:
            anomaly_events.should_emit(receiver, 'rf_interference', False, now_ts)
            g_event_info.labels(receiver, 'rf_interference', description).set(0)

        try:
            api_data = _fetch_json(api_url)
            aircraft = api_data.get('aircraft', []) if isinstance(api_data.get('aircraft', []), list) else []
        except (error.URLError, TimeoutError, ValueError, OSError, json.JSONDecodeError):
            aircraft = []
            pipeline_ok = 0

        ghost_tracker.cleanup(now_ts)
        for hex_id, reason in active_ghosts.expire(now_ts):
            _safe_remove_ghost_metric(hex_id, receiver, reason)

        for entry in aircraft:
            if not isinstance(entry, dict):
                continue
            if _safe_float(entry.get('seen_pos'), default=0.0) > 15.0:
                continue
            hex_id = str(entry.get('hex', '')).strip().upper()
            lat = _safe_optional_float(entry.get('lat'))
            lon = _safe_optional_float(entry.get('lon'))
            event = ghost_tracker.update(hex_id, lat, lon, now_ts)
            if event is None:
                continue

            is_new_ghost, removed = active_ghosts.record(event.hex_id, event.reason, now_ts)
            for removed_hex, removed_reason in removed:
                _safe_remove_ghost_metric(removed_hex, receiver, removed_reason)

            if is_new_ghost:
                c_ghost.labels(receiver).inc()
            g_ghost_active.labels(event.hex_id, receiver, event.reason).set(1)
            ghost_writer.writerow([
                int(now_ts),
                receiver,
                event.hex_id,
                event.reason,
                event.lat,
                event.lon,
                event.prev_lat,
                event.prev_lon,
                float(event.speed_kmh),
            ])
            ghost_file.flush()

        g_ghost_active_count.labels(receiver).set(active_ghosts.count)
        g_pipeline_up.labels(receiver).set(pipeline_ok)
        g_last_sample.labels(receiver).set(now_ts)
        h_latency.labels(receiver).observe(max(0.0001, time.time() - loop_start))

        sleep_time = max(0.05, poll_interval - (time.time() - loop_start))
        time.sleep(sleep_time)

    try:
        ghost_file.close()
    except Exception:
        pass

    # Close CSV file cleanly on shutdown (unreachable in current loop but kept for clarity)
    try:
        csv_file.close()
    except Exception:
        pass


if __name__ == '__main__':
    run()
