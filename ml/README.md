# ADSB ML exporter

This folder contains the ADS-B ML sidecar exporter used by the NixOS module.

It now ingests **real readsb telemetry** (Prometheus + API) and computes:

- robust RF anomaly score (strong-signal/noise drift)
- traffic health anomaly score (position/message-rate drop)
- ghost aircraft detection from impossible movement
- autogain suggestion from observed strong-signal ratio
- bounded active ghost metric labels for Prometheus/Grafana performance

Files:

- `exporter.py` — main exporter exposing metrics on port 9101.
- `adsb_mcp_server.py` — stdio MCP server for live station context, ADSBDB enrichment, health checks, and safe allowlisted actions.
- `prototype.py` — reusable robust detectors and ghost tracker.
- `requirements.txt` — Python deps.
- `Dockerfile` — container for the exporter.

Quick run (Python):

```bash
python -m pip install -r ml/requirements.txt
python ml/exporter.py
```

Quick run (Docker):

```bash
cd ml
docker build -t adsb-ml-exporter .
docker run --rm -p 9101:9101 adsb-ml-exporter
```

Runtime environment knobs:

- `ADSB_ML_METRICS_URL` (default: `http://127.0.0.1:9274/metrics`)
- `ADSB_ML_READSB_API_URL` (default: `http://127.0.0.1:30152/?all_with_pos`)
- `ADSB_ML_POLL_INTERVAL_SECONDS` (default: `5`)
- `ADSB_ML_HIGH_THRESHOLD` (default: `0.7`)
- `ADSB_ML_EVENT_THRESHOLD` (default: `0.8`)
- `ADSB_ML_EVENT_COOLDOWN_SECONDS` (default: `300`)
- `ADSB_ML_GHOST_MAX_SPEED_KMH` (default: `1500`)
- `ADSB_ML_GHOST_ACTIVE_TTL_SECONDS` (default: `300`)
- `ADSB_ML_GHOST_MAX_ACTIVE_SERIES` (default: `50`)
- `ADSB_ML_TARGET_STRONG_RATIO` (default: `0.12`)
- `ADSB_ML_GAIN_STEP` (default: `2`)

To enable scraping in your Prometheus setup, merge `monitoring/prometheus/scrape-adsb-ml.yml` into your `scrape_configs` (or include it via your vmagent/prometheus config). On NixOS, add the fragment to `services.prometheus.scrapeConfigs` or use your monitoring module's configuration.

Operational note:

- The exporter keeps existing metric names used by the Grafana dashboard (`adsb_ml_anomaly_score_value`, `adsb_ml_autogain_suggested_gain`, `adsb_ml_anomaly_event_total`, `adsb_ml_ghost_event_total`, etc.) while adding internal health metrics such as `adsb_ml_pipeline_up` and `adsb_ml_ghost_active_count`.
- `adsb_ml_anomaly_event_total` counts anomaly starts and repeated still-active anomalies only after the cooldown window, not every high-score polling loop.
- `adsb-ai-mcp` remains stdlib-only so it can run from `/etc/ml` without extra Python dependencies.
