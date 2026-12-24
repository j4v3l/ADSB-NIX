from collections import deque
from dataclasses import dataclass
import math
import statistics
from typing import Deque, Dict, Iterable, Optional, Tuple


def _clamp(value: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, value))


def _haversine_km(a_lat: float, a_lon: float, b_lat: float, b_lon: float) -> float:
    r = 6371.0
    phi1 = math.radians(a_lat)
    phi2 = math.radians(b_lat)
    dphi = math.radians(b_lat - a_lat)
    dlambda = math.radians(b_lon - a_lon)
    sa = math.sin(dphi / 2.0)
    sb = math.sin(dlambda / 2.0)
    aa = sa * sa + math.cos(phi1) * math.cos(phi2) * sb * sb
    c = 2.0 * math.atan2(math.sqrt(aa), math.sqrt(1.0 - aa))
    return r * c


class RobustDirectionalDetector:
    """Rolling robust detector with configurable anomaly direction.

    Uses median + MAD for better resistance to outliers and maps anomaly
    distance to a normalized score in [0,1].
    """

    def __init__(
        self,
        window_size: int = 120,
        min_points: int = 30,
        warn_z: float = 2.5,
        crit_z: float = 6.0,
        direction: str = "both",
        eps: float = 1e-6,
    ):
        if direction not in ("high", "low", "both"):
            raise ValueError("direction must be one of: high, low, both")
        self.window: Deque[float] = deque(maxlen=window_size)
        self.min_points = min_points
        self.warn_z = warn_z
        self.crit_z = max(crit_z, warn_z + 1e-6)
        self.direction = direction
        self.eps = eps

    def add(self, value: float) -> None:
        if value is None or not math.isfinite(value):
            return
        self.window.append(float(value))

    def _robust_stats(self) -> Tuple[float, float]:
        values = list(self.window)
        median = statistics.median(values)
        abs_dev = [abs(v - median) for v in values]
        mad = statistics.median(abs_dev)
        sigma = max(1.4826 * mad, self.eps)
        return median, sigma

    def score(self, value: float) -> float:
        if value is None or not math.isfinite(value):
            return 0.0
        if len(self.window) < self.min_points:
            self.add(value)
            return 0.0

        median, sigma = self._robust_stats()
        raw_delta = float(value) - median

        if self.direction == "high":
            oriented = raw_delta
        elif self.direction == "low":
            oriented = -raw_delta
        else:
            oriented = abs(raw_delta)

        z = oriented / sigma
        scaled = (z - self.warn_z) / (self.crit_z - self.warn_z)
        score = _clamp(scaled, 0.0, 1.0)
        self.add(value)
        return score


@dataclass
class GhostEvent:
    hex_id: str
    reason: str
    lat: float
    lon: float
    prev_lat: float
    prev_lon: float
    speed_kmh: float


class GhostTracker:
    """Track aircraft positions and detect impossible kinematics."""

    def __init__(
        self,
        max_track_age_seconds: float = 900.0,
        min_dt_seconds: float = 1.0,
        max_speed_kmh: float = 1500.0,
    ):
        self.max_track_age_seconds = max_track_age_seconds
        self.min_dt_seconds = min_dt_seconds
        self.max_speed_kmh = max_speed_kmh
        self._tracks: Dict[str, Tuple[float, float, float]] = {}

    def cleanup(self, now_ts: float) -> None:
        stale = [
            hex_id
            for hex_id, (_, _, ts) in self._tracks.items()
            if (now_ts - ts) > self.max_track_age_seconds
        ]
        for hex_id in stale:
            self._tracks.pop(hex_id, None)

    def update(
        self,
        hex_id: str,
        lat: Optional[float],
        lon: Optional[float],
        now_ts: float,
    ) -> Optional[GhostEvent]:
        if not hex_id or lat is None or lon is None:
            return None

        prev = self._tracks.get(hex_id)
        if prev is None:
            self._tracks[hex_id] = (lat, lon, now_ts)
            return None

        prev_lat, prev_lon, prev_ts = prev
        # readsb repeats the last decoded position in every API snapshot. Keep
        # the original position timestamp until the coordinates actually move;
        # otherwise a normal multi-second position update is divided by only
        # the exporter poll interval and appears impossibly fast.
        if math.isclose(lat, prev_lat, abs_tol=1e-6) and math.isclose(
            lon, prev_lon, abs_tol=1e-6
        ):
            return None

        self._tracks[hex_id] = (lat, lon, now_ts)
        dt_seconds = now_ts - prev_ts
        if dt_seconds < self.min_dt_seconds:
            return None

        dist_km = _haversine_km(prev_lat, prev_lon, lat, lon)
        speed_kmh = dist_km / (dt_seconds / 3600.0)
        if speed_kmh <= self.max_speed_kmh:
            return None

        return GhostEvent(
            hex_id=hex_id,
            reason="Impossible movement",
            lat=lat,
            lon=lon,
            prev_lat=prev_lat,
            prev_lon=prev_lon,
            speed_kmh=speed_kmh,
        )


def warmup_detector(detector: RobustDirectionalDetector, values: Iterable[float]) -> None:
    for value in values:
        detector.add(value)
