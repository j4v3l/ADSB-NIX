import os
import unittest
from unittest.mock import patch

from adsb_mcp_server import (
    _adsbdb_endpoint,
    _adsbdb_enrich_snapshot,
    _adsbdb_lookup,
    _prometheus_query,
    _systemd_action_command,
    _systemd_unit_action,
    _tools,
)
from exporter_state import ActiveGhostSeries, AnomalyEventGate
from json_tools import extract_json_object
from prometheus_text import derive_readsb_window_metrics, parse_prometheus_metrics
from prototype import GhostTracker, RobustDirectionalDetector, warmup_detector
from uat_exporter import summarize_uat_payload


class PrometheusParserTests(unittest.TestCase):
    def test_parses_labeled_samples_and_ignores_non_finite_values(self) -> None:
        metrics = parse_prometheus_metrics(
            """
            # HELP readsb_signal_avg average signal
            readsb_signal_avg{receiver="ADS B Station"} -22.5 123456
            readsb_messages_valid 1.23e3
            readsb_signal_avg{receiver="duplicate"} -99
            bad_line_without_value
            readsb_signal_noise NaN
            """
        )

        self.assertEqual(metrics["readsb_signal_avg"], -22.5)
        self.assertEqual(metrics["readsb_messages_valid"], 1230.0)
        self.assertNotIn("readsb_signal_noise", metrics)

    def test_derives_rate_and_ratio_from_rolling_window_gauges(self) -> None:
        rate, ratio = derive_readsb_window_metrics(6000.0, 300.0)

        self.assertEqual(rate, 100.0)
        self.assertEqual(ratio, 0.05)


class UatExporterTests(unittest.TestCase):
    def test_summarizes_recent_positioned_aircraft(self) -> None:
        summary = summarize_uat_payload(
            {
                "now": 1000,
                "messages": 1234,
                "aircraft": [
                    {"hex": "A", "seen": 2, "seen_pos": 3, "lat": 26.0, "lon": -80.0},
                    {"hex": "B", "seen": 5, "seen_pos": 90, "lat": 27.0, "lon": -81.0},
                    {"hex": "C", "seen": 90, "seen_pos": 2, "lat": 28.0, "lon": -82.0},
                    {"hex": "D", "seen": 1},
                ],
            }
        )

        self.assertEqual(summary["aircraft"], 3)
        self.assertEqual(summary["aircraft_with_position"], 1)
        self.assertEqual(summary["messages_seen"], 1234)
        self.assertEqual(summary["payload_timestamp"], 1000)


class DetectorTests(unittest.TestCase):
    def test_directional_detector_scores_high_outlier(self) -> None:
        detector = RobustDirectionalDetector(window_size=20, min_points=5, warn_z=1.0, crit_z=3.0, direction="high")
        warmup_detector(detector, [10, 11, 10, 11, 10, 11])

        self.assertGreater(detector.score(30), 0.0)
        self.assertEqual(detector.score(9), 0.0)


class GhostTrackerTests(unittest.TestCase):
    def test_detects_impossible_movement(self) -> None:
        tracker = GhostTracker(max_speed_kmh=1500)

        self.assertIsNone(tracker.update("ABC123", 40.0, -73.0, 100.0))
        event = tracker.update("ABC123", 41.0, -73.0, 160.0)

        self.assertIsNotNone(event)
        assert event is not None
        self.assertEqual(event.hex_id, "ABC123")
        self.assertGreater(event.speed_kmh, 1500)

    def test_repeated_snapshots_do_not_shorten_position_interval(self) -> None:
        tracker = GhostTracker(max_speed_kmh=1500)

        self.assertIsNone(tracker.update("ABC123", 40.0, -73.0, 100.0))
        self.assertIsNone(tracker.update("ABC123", 40.0, -73.0, 105.0))
        self.assertIsNone(tracker.update("ABC123", 40.22, -73.0, 160.0))


class EventGateTests(unittest.TestCase):
    def test_counts_transitions_and_cooldown_windows(self) -> None:
        gate = AnomalyEventGate(cooldown_seconds=300)

        self.assertTrue(gate.should_emit("adsb", "rf_interference", True, 10.0))
        self.assertFalse(gate.should_emit("adsb", "rf_interference", True, 20.0))
        self.assertTrue(gate.should_emit("adsb", "rf_interference", True, 311.0))
        self.assertFalse(gate.should_emit("adsb", "rf_interference", False, 312.0))
        self.assertTrue(gate.should_emit("adsb", "rf_interference", True, 320.0))


class ActiveGhostSeriesTests(unittest.TestCase):
    def test_caps_and_expires_active_series(self) -> None:
        series = ActiveGhostSeries(ttl_seconds=10, max_series=2)

        first_is_new, removed = series.record("A", "Impossible movement", 0.0)
        self.assertTrue(first_is_new)
        self.assertEqual(removed, [])

        second_is_new, _ = series.record("A", "Impossible movement", 1.0)
        self.assertFalse(second_is_new)

        series.record("B", "Impossible movement", 2.0)
        third_is_new, removed = series.record("C", "Impossible movement", 3.0)

        self.assertTrue(third_is_new)
        self.assertEqual(removed, [("A", "Impossible movement")])
        self.assertEqual(series.count, 2)
        self.assertEqual(series.expire(20.0), [("B", "Impossible movement"), ("C", "Impossible movement")])
        self.assertEqual(series.count, 0)


class AiJsonExtractionTests(unittest.TestCase):
    def test_extracts_json_object_from_model_text(self) -> None:
        self.assertEqual(extract_json_object('{"confidence":0.5}'), {"confidence": 0.5})
        self.assertEqual(extract_json_object('prefix {"recommended_action":"monitor"} suffix'), {"recommended_action": "monitor"})
        self.assertIsNone(extract_json_object("no json here"))


class McpToolTests(unittest.TestCase):
    def test_lists_existing_and_copilot_tools(self) -> None:
        names = {tool["name"] for tool in _tools()}

        self.assertIn("readsb_snapshot", names)
        self.assertIn("skystats_query", names)
        self.assertIn("station_health", names)
        self.assertIn("adsbdb_lookup", names)
        self.assertIn("adsbdb_enrich_snapshot", names)
        self.assertIn("systemd_unit_action", names)

    def test_builds_adsbdb_endpoint_with_combined_aircraft_callsign(self) -> None:
        with patch.dict(os.environ, {"ADSB_MCP_ADSBDB_URL": "http://bridge:30888/"}):
            endpoint = _adsbdb_endpoint("aircraft", "AD 13E4", callsign="AAL 100")

        self.assertEqual(endpoint, "http://bridge:30888/api/v0/aircraft/AD%2013E4?callsign=AAL+100")

    def test_adsbdb_lookup_returns_not_found_without_raising(self) -> None:
        with patch("adsb_mcp_server._http_json_status", return_value=(404, {"response": "not found"})):
            lookup = _adsbdb_lookup("callsign", "NOPE123")

        self.assertFalse(lookup["ok"])
        self.assertFalse(lookup["found"])
        self.assertEqual(lookup["status"], 404)

    def test_enrich_snapshot_caps_adsbdb_lookups(self) -> None:
        snapshot = {
            "now": 123.0,
            "resultCount": 2,
            "aircraft": [
                {"hex": "ABC123", "flight": "AAL100", "lat": 1.0, "lon": 2.0},
                {"hex": "DEF456", "flight": "DAL200", "lat": 3.0, "lon": 4.0},
            ],
        }
        payload = {
            "response": {
                "aircraft": {
                    "registration": "N123AA",
                    "type": "B738",
                    "registered_owner": "Example Air",
                },
                "flightroute": {
                    "callsign": "AAL100",
                    "airline": {"name": "Example Air", "icao": "AAL"},
                    "origin": {"icao_code": "KJFK", "name": "John F Kennedy Intl"},
                    "destination": {"icao_code": "KLAX", "name": "Los Angeles Intl"},
                },
            }
        }

        with (
            patch("adsb_mcp_server._readsb_snapshot", return_value=snapshot),
            patch("adsb_mcp_server._adsbdb_lookup", return_value={"ok": True, "found": True, "status": 200, "payload": payload}) as lookup,
            patch.dict(os.environ, {"ADSB_MCP_MAX_ADSBDB_LOOKUPS": "1"}),
        ):
            result = _adsbdb_enrich_snapshot(limit=2, lookup_limit=2)

        self.assertEqual(result["lookupCount"], 1)
        self.assertEqual(lookup.call_count, 1)
        self.assertEqual(result["aircraft"][0]["adsbdb"]["aircraft"]["registration"], "N123AA")
        self.assertEqual(result["aircraft"][1]["adsbdb"]["skipped"], "lookup_limit_reached")

    def test_prometheus_query_caps_results(self) -> None:
        payload = {
            "status": "success",
            "data": {
                "resultType": "vector",
                "result": [{"metric": {"a": "1"}}, {"metric": {"a": "2"}}, {"metric": {"a": "3"}}],
            },
        }

        with patch("adsb_mcp_server._http_json_status", return_value=(200, payload)):
            result = _prometheus_query("up", limit=2)

        data = result["payload"]["data"]
        self.assertTrue(result["ok"])
        self.assertTrue(data["truncated"])
        self.assertEqual(len(data["result"]), 2)

    def test_systemd_action_disabled_by_default(self) -> None:
        with patch.dict(os.environ, {"ADSB_MCP_ACTIONS_ENABLE": "false"}):
            with self.assertRaises(PermissionError):
                _systemd_unit_action("restart", "adsbdb-routeapi")

    def test_systemd_action_rejects_unallowlisted_unit(self) -> None:
        with patch.dict(os.environ, {"ADSB_MCP_ACTION_ALLOWED_UNITS": '["adsbdb-routeapi.service"]'}):
            with self.assertRaises(ValueError):
                _systemd_action_command("restart", "ssh.service")

    def test_systemd_action_command_uses_sudo_for_operator_user(self) -> None:
        env = {
            "ADSB_MCP_ACTION_ALLOWED_UNITS": '["adsbdb-routeapi.service"]',
            "ADSB_MCP_ACTION_ALLOWED_ACTIONS": '["start","restart"]',
            "ADSB_MCP_SYSTEMCTL": "/nix/store/systemd/bin/systemctl",
            "ADSB_MCP_SUDO": "/run/wrappers/bin/sudo",
        }
        with (
            patch.dict(os.environ, env),
            patch("adsb_mcp_server.os.geteuid", return_value=1000),
        ):
            command = _systemd_action_command("restart", "adsbdb-routeapi")

        self.assertEqual(
            command,
            ["/run/wrappers/bin/sudo", "-n", "/nix/store/systemd/bin/systemctl", "restart", "adsbdb-routeapi.service"],
        )


if __name__ == "__main__":
    unittest.main()
