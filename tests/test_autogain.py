import json
import tempfile
import unittest
from dataclasses import replace
from pathlib import Path

from controller import (
    Controller,
    ControllerConfig,
    ControllerError,
    ReceiverPosition,
    Sample,
    aggregate_candidates,
    choose_receiver_position,
    haversine_nm,
    initial_sequence,
    load_state,
    sample_from_payloads,
    select_initial_gain,
    select_maintenance_gain,
)


def config(**overrides):
    values = {
        "objective": "balanced",
        "initial_gain": 22.9,
        "candidate_gains": (20.7, 22.9, 25.4),
        "settle_samples": 2,
        "measure_samples": 5,
        "calibration_passes": 2,
        "maintenance_interval_hours": 24.0,
        "switch_margin_percent": 5.0,
        "min_messages": 500,
        "strong_low_percent": 2.5,
        "strong_high_percent": 6.0,
        "overload_strong_percent": 10.0,
        "max_noise_dbfs": -15.0,
        "gps_enabled": True,
        "gps_max_horizontal_error_meters": 50.0,
        "gps_max_age_seconds": 10.0,
        "far_threshold_nm": 100.0,
        "apply_timeout_seconds": 1.0,
    }
    values.update(overrides)
    return ControllerConfig(**values)


def sample(gain=22.9, **overrides):
    values = {
        "timestamp": 1000.0,
        "gain": gain,
        "messages_valid": 1000,
        "positions": 200,
        "positioned_aircraft": 20,
        "strong_percent": 5.0,
        "signal_dbfs": -10.0,
        "noise_dbfs": -25.0,
        "samples_dropped": 0,
        "samples_lost": 0,
        "distance_p90_nm": 90.0,
        "far_aircraft": 3,
        "gps_source": "gpsd",
        "receiver_lat": 26.66,
        "receiver_lon": -80.13,
        "gps_horizontal_error_meters": 5.0,
    }
    values.update(overrides)
    return Sample(**values)


class GpsTests(unittest.TestCase):
    def test_accepts_fresh_accurate_fix(self):
        gps = {
            "mode": 3,
            "status": 2,
            "time": "1970-01-01T00:16:40Z",
            "lat": 26.66,
            "lon": -80.13,
            "eph": 8.0,
        }
        position = choose_receiver_position(
            gps,
            {"lat": 1.0, "lon": 2.0},
            now=1000.0,
            gps_enabled=True,
            max_horizontal_error_meters=50.0,
            max_age_seconds=10.0,
        )
        self.assertEqual(position.source, "gpsd")
        self.assertEqual(position.horizontal_error_meters, 8.0)

    def test_falls_back_for_stale_or_inaccurate_fix(self):
        gps = {
            "mode": 3,
            "status": 2,
            "time": "1970-01-01T00:15:00Z",
            "lat": 26.66,
            "lon": -80.13,
            "eph": 80.0,
        }
        position = choose_receiver_position(
            gps,
            {"lat": 26.67, "lon": -80.14},
            now=1000.0,
            gps_enabled=True,
            max_horizontal_error_meters=50.0,
            max_age_seconds=10.0,
        )
        self.assertEqual(position, ReceiverPosition(26.67, -80.14, "receiver", None))

    def test_requires_some_receiver_position(self):
        with self.assertRaises(ControllerError):
            choose_receiver_position(
                {},
                {},
                now=1000.0,
                gps_enabled=True,
                max_horizontal_error_meters=50.0,
                max_age_seconds=10.0,
            )

    def test_haversine_uses_nautical_miles(self):
        self.assertAlmostEqual(haversine_nm(0.0, 0.0, 1.0, 0.0), 60.04, places=1)


class StatisticsTests(unittest.TestCase):
    def test_builds_local_window_sample_and_gps_distances(self):
        stats = {
            "now": 1000.0,
            "gain_db": 22.9,
            "last1min": {
                "local": {
                    "accepted": [900, 100],
                    "strong_signals": 50,
                    "signal": -10.0,
                    "noise": -25.0,
                    "samples_dropped": 0,
                    "samples_lost": 0,
                },
                "messages_valid": 9999,
                "position_count_total": 220,
            },
        }
        aircraft = {
            "aircraft": [
                {"type": "adsb_icao", "seen_pos": 1, "lat": 27.66, "lon": -80.13},
                {"type": "mlat", "seen_pos": 1, "lat": 28.66, "lon": -80.13},
                {"type": "adsb_icao", "seen_pos": 20, "lat": 29.66, "lon": -80.13},
            ]
        }
        gps = {
            "mode": 3,
            "status": 2,
            "time": "1970-01-01T00:16:40Z",
            "lat": 26.66,
            "lon": -80.13,
            "eph": 5,
        }
        result = sample_from_payloads(stats, aircraft, gps, {"lat": 1, "lon": 2}, config())
        self.assertEqual(result.messages_valid, 1000)
        self.assertEqual(result.positions, 220)
        self.assertEqual(result.positioned_aircraft, 1)
        self.assertAlmostEqual(result.strong_percent, 5.0)
        self.assertEqual(result.gps_source, "gpsd")
        self.assertGreater(result.distance_p90_nm, 59)


class ScoringTests(unittest.TestCase):
    def test_rejects_overloaded_candidate_and_prefers_safe_lower_tie(self):
        candidates = {
            "20.7": [sample(20.7).__dict__],
            "22.9": [sample(22.9, messages_valid=1020, positions=204).__dict__],
            "25.4": [sample(25.4, messages_valid=1500, strong_percent=12.0).__dict__],
        }
        results = aggregate_candidates(candidates, config())
        self.assertTrue(results[25.4]["rejected"])
        selected, _ = select_initial_gain(results, 5.0)
        self.assertEqual(selected, 20.7)

    def test_rejects_candidate_with_an_insufficient_or_lost_window(self):
        candidates = {
            "20.7": [sample(20.7).__dict__, sample(20.7, messages_valid=499).__dict__],
            "22.9": [sample(22.9).__dict__, sample(22.9, samples_lost=1).__dict__],
        }
        results = aggregate_candidates(candidates, config())
        self.assertTrue(results[20.7]["rejected"])
        self.assertTrue(results[22.9]["rejected"])

    def test_maintenance_requires_margin(self):
        aggregates = {
            20.7: {"score": 0.94},
            22.9: {"score": 1.0},
            25.4: {"score": 1.04},
        }
        selected, _ = select_maintenance_gain(aggregates, 22.9, 5.0)
        self.assertEqual(selected, 22.9)
        aggregates[25.4]["score"] = 1.06
        selected, _ = select_maintenance_gain(aggregates, 22.9, 5.0)
        self.assertEqual(selected, 25.4)

    def test_initial_passes_reverse_to_reduce_time_bias(self):
        self.assertEqual(
            initial_sequence((20.7, 22.9, 25.4), 2),
            [20.7, 22.9, 25.4, 25.4, 22.9, 20.7],
        )


class StateTests(unittest.TestCase):
    def test_migrates_legacy_gain_index(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "gain_index"
            path.write_text("14\n", encoding="utf-8")
            state = load_state(path, 22.9, 1000.0)
        self.assertEqual(state["phase"], "uninitialized")
        self.assertEqual(state["legacy_gain"], 25.4)
        self.assertEqual(state["current_gain"], 22.9)

    def test_controller_recovers_external_runtime_gain_change(self):
        class Backend:
            def __init__(self):
                self.current = sample(25.4)
                self.applied = []

            def sample(self):
                return self.current

            def set_gain(self, gain):
                self.applied.append(gain)
                self.current = replace(self.current, gain=gain)
                return self.current

        backend = Backend()
        with tempfile.TemporaryDirectory() as directory:
            state_path = Path(directory) / "state"
            state_path.write_text(
                json.dumps(
                    {
                        "version": 1,
                        "phase": "stable",
                        "selected_gain": 22.9,
                        "current_gain": 22.9,
                        "last_calibration": 900.0,
                    }
                ),
                encoding="utf-8",
            )
            result = Controller(config(), state_path, backend, clock=lambda: 1000.0).run_once()
            persisted = json.loads(state_path.read_text(encoding="utf-8"))
        self.assertEqual(result["action"], "restored_selected_gain")
        self.assertEqual(backend.applied, [22.9])
        self.assertEqual(persisted["current_gain"], 22.9)

    def test_rejects_candidate_after_three_verified_apply_failures(self):
        class Backend:
            def sample(self):
                return sample(22.9)

            def set_gain(self, gain):
                raise ControllerError(f"could not verify {gain}")

        with tempfile.TemporaryDirectory() as directory:
            state_path = Path(directory) / "state"
            controller = Controller(
                config(candidate_gains=(20.7, 22.9), calibration_passes=1),
                state_path,
                Backend(),
                clock=lambda: 1000.0,
            )
            with self.assertRaises(ControllerError):
                controller.run_once()
            with self.assertRaises(ControllerError):
                controller.run_once()
            result = controller.run_once()
            persisted = json.loads(state_path.read_text(encoding="utf-8"))

        self.assertEqual(result["action"], "candidate_rejected")
        self.assertEqual(result["gain"], 20.7)
        self.assertEqual(persisted["sequence_index"], 1)
        self.assertIn("20.7", persisted["rejected_candidates"])


if __name__ == "__main__":
    unittest.main()
