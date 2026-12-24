from dataclasses import dataclass


@dataclass
class AnomalyEventState:
    active: bool = False
    last_event_ts: float = float("-inf")


class AnomalyEventGate:
    """Counts only anomaly starts, then repeated active anomalies after cooldown."""

    def __init__(self, cooldown_seconds: float = 300.0):
        self.cooldown_seconds = max(0.0, cooldown_seconds)
        self._state: dict[tuple[str, str], AnomalyEventState] = {}

    def should_emit(self, receiver: str, event_type: str, active: bool, now_ts: float) -> bool:
        key = (receiver, event_type)
        state = self._state.get(key, AnomalyEventState())
        emit = active and (
            not state.active
            or self.cooldown_seconds <= 0
            or (now_ts - state.last_event_ts) >= self.cooldown_seconds
        )
        self._state[key] = AnomalyEventState(
            active=active,
            last_event_ts=now_ts if emit else state.last_event_ts,
        )
        return emit


class ActiveGhostSeries:
    """Tracks only active ghost metric label sets and bounds their cardinality."""

    def __init__(self, ttl_seconds: float = 300.0, max_series: int = 50):
        self.ttl_seconds = max(0.0, ttl_seconds)
        self.max_series = max(0, max_series)
        self._series: dict[str, tuple[str, float]] = {}

    @property
    def count(self) -> int:
        return len(self._series)

    def expire(self, now_ts: float) -> list[tuple[str, str]]:
        expired = [
            (hex_id, reason)
            for hex_id, (reason, last_seen) in self._series.items()
            if (now_ts - last_seen) > self.ttl_seconds
        ]
        for hex_id, _ in expired:
            self._series.pop(hex_id, None)
        return expired

    def record(self, hex_id: str, reason: str, now_ts: float) -> tuple[bool, list[tuple[str, str]]]:
        if self.max_series <= 0:
            return True, []

        removed: list[tuple[str, str]] = []
        previous = self._series.get(hex_id)
        if previous is not None:
            previous_reason, _ = previous
            if previous_reason != reason:
                removed.append((hex_id, previous_reason))
            self._series[hex_id] = (reason, now_ts)
            return False, removed

        while len(self._series) >= self.max_series and self._series:
            oldest_hex = min(self._series, key=lambda key: self._series[key][1])
            oldest_reason, _ = self._series.pop(oldest_hex)
            removed.append((oldest_hex, oldest_reason))

        self._series[hex_id] = (reason, now_ts)
        return True, removed
