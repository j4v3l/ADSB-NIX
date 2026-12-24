import math
import re


_SAMPLE_RE = re.compile(
    r"^(?P<sample>[a-zA-Z_:][a-zA-Z0-9_:]*(?:\{.*\})?)\s+"
    r"(?P<value>[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?|NaN|[+-]?Inf)"
    r"(?:\s+\d+)?$"
)


def parse_prometheus_metrics(metrics_text: str) -> dict[str, float]:
    """Return the first finite sample value for each metric name."""
    parsed: dict[str, float] = {}
    for raw_line in metrics_text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue

        match = _SAMPLE_RE.match(line)
        if match is None:
            continue

        sample = match.group("sample")
        metric_name = sample.split("{", 1)[0]
        if metric_name in parsed:
            continue

        try:
            value = float(match.group("value"))
        except ValueError:
            continue
        if not math.isfinite(value):
            continue

        parsed[metric_name] = value

    return parsed


def derive_readsb_window_metrics(
    messages_valid: float,
    strong_messages: float,
    window_seconds: float = 60.0,
) -> tuple[float, float]:
    """Derive rate and strong ratio from readsb's rolling-window gauges."""
    valid = max(0.0, float(messages_valid))
    strong = max(0.0, float(strong_messages))
    rate = valid / max(1.0, float(window_seconds))
    ratio = min(1.0, strong / valid) if valid > 0.0 else 0.0
    return rate, ratio
