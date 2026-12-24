"""Run with python3 -B -m unittest discover -s dashboard."""

import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import community
import station_profile as profile
import worker

ROOT = Path(__file__).resolve().parents[1]
CAT = profile.read(ROOT / profile.CATALOG)
SETTINGS = profile.normalize(profile.read(ROOT / profile.PROFILE), CAT)


class SafetyTests(unittest.TestCase):
    def test_reject_unexpected_input(self):
        for change in [
            {"extra": "x"},
            {"ppm": True},
            {"sdr": "serial; id"},
            {"dump978": True, "uatSerial": SETTINGS["sdr"]},
            {"image_skystatsDb": "18"},
            {"image_fr24": "x/y"},
            {"assistant": True, "ollama": False},
        ]:
            with self.subTest(fields=list(change)), self.assertRaises(profile.Invalid):
                profile.validate(SETTINGS | change, CAT)

    def test_scope_only_returns_relative_positions(self):
        aircraft = [
            {
                "lat": 1,
                "lon": 0,
                "hex": "abcdef",
                "flight": " TST123 ",
                "alt_baro": 7000,
                "gs": 101.5,
                "track": 45,
            },
            {"lat": 0, "lon": 1, "hex": "001203", "alt_baro": "ground"},
            {"lat": 2, "lon": 2, "hex": "123456", "seen_pos": 99},
            {"hex": "123455", "lat": 0, "lon": None},
            {"hex": "123455", "lat": float("nan"), "lon": 10},
        ]
        self.assertEqual(worker.telemetry.contacts(aircraft, {}), [])
        contacts = worker.telemetry.contacts(aircraft, {"lat": 0, "lon": 0})
        self.assertEqual(len(contacts), 2)
        self.assertEqual(
            contacts[0],
            {
                "id": "ABCDEF",
                "call": "TST123",
                "alt": 7000,
                "track": 45,
                "speed": 102,
                "nm": 60.0,
                "bearing": 0,
            },
        )
        self.assertEqual(contacts[1]["bearing"], 90)
        self.assertEqual(contacts[1]["alt"], 0)

    def test_scope_limits_aircraft_metadata_and_preserves_unknown_direction(self):
        receiver = {"lat": 0, "lon": 0}
        row = {
            "hex": "abcdef",
            "lat": 0.3,
            "lon": 0,
            "t": "C172",
            "category": "A1",
            "messages": 100,
            "r": "private",
            "desc": "private",
            "mag_heading": 180,
            "nav_heading": 90,
            "type": "adsb_icao",
        }

        def project(**changes):
            return worker.telemetry.contacts([row | changes], receiver)[0]

        self.assertEqual(
            project(),
            {
                "id": "ABCDEF",
                "call": "ABCDEF",
                "nm": 18.0,
                "bearing": 0,
                "typeCode": "C172",
                "category": "A1",
                "track": None,
                "alt": None,
                "speed": None,
            },
        )
        self.assertEqual(
            project(track=0, true_heading=30, calc_track=90), project() | {"track": 0}
        )
        self.assertEqual(
            project(track=-1, true_heading=0, calc_track=90), project() | {"heading": 0}
        )
        self.assertEqual(
            project(true_heading=361, calc_track=42.2),
            project() | {"calculatedTrack": 42},
        )
        for t, category in [
            ("adsb_icao", "A8"),
            ("<b>", "Z9"),
            ("ẞ", "A1x"),
            (None, 1),
            ([], {}),
        ]:
            contact = project(t=t, category=category)
            self.assertNotIn("typeCode", contact)
            self.assertNotIn("category", contact)

    def test_full_scope_with_aircraft_metadata_fits_the_stream(self):
        now = 1780000000
        frame = worker.telemetry.radar_frame(
            {
                "now": now,
                "ac": [
                    {
                        "hex": f"~{i:06x}",
                        "flight": "ABCD123456",
                        "lat": 2,
                        "lon": 3,
                        "category": "A5",
                        "t": "B77W",
                        "alt_baro": 41000,
                        "gs": 488,
                        "calc_track": 324,
                        "messages": 123456,
                    }
                    for i in range(401)
                ],
            },
            {"lat": 1, "lon": 1},
            now,
        )
        self.assertEqual(len(frame["contacts"]), 400)
        self.assertEqual(frame["metrics"]["aircraft"], 401)
        self.assertLess(len(json.dumps(frame)), 131072)

    def test_direct_frame_validates_timestamp_and_does_not_disclose_coordinates(self):
        telemetry = worker.telemetry
        now = 1780000000.123
        receiver = {"lat": 40, "lon": -74, "serial": "private"}
        target = {"hex": "ab00c1", "lat": 41, "lon": -74, "flight": " T123 "}
        rows = [
            target,
            {"hex": "ab00c2"},
            {**target, "hex": "ab00c3", "seen_pos": 30.1},
        ]
        for stamp in (now, round(now * 1000)):
            frame = telemetry.radar_frame({"now": stamp, "ac": rows}, receiver, now)
            self.assertEqual(frame["status"], "live")
            self.assertEqual(frame["time"], round(now * 1000))
            self.assertEqual(frame["metrics"], {"aircraft": 3, "positioned": 1})
            self.assertEqual(len(frame["contacts"]), 1)
            self.assertEqual(frame["contacts"][0]["call"], "T123")
            self.assertEqual(frame["contacts"][0]["bearing"], 0)
            self.assertNotRegex(json.dumps(frame), r'"(lat|lon|serial|private)"')
        duplicate = telemetry.radar_frame(
            {"now": now, "ac": [target] * 2}, receiver, now
        )
        self.assertEqual(len(duplicate["contacts"]), 1)
        missing = telemetry.radar_frame({"now": now, "ac": rows}, {}, now)
        self.assertFalse(missing["located"])
        self.assertEqual(missing["contacts"], [])
        for stamp in (now - 6, now + 3, float("nan")):
            self.assertEqual(
                telemetry.radar_frame({"now": stamp, "ac": rows}, receiver, now),
                {"status": "stale"},
            )
        for rows in (None, {}, [None], "bad"):
            with self.assertRaises(TypeError):
                telemetry.radar_frame({"now": now, "ac": rows}, receiver, now)

    def test_decoder_uses_configured_ports_without_ever_fetching_a_browser_url(self):
        telemetry = worker.telemetry
        with (
            patch.dict(os.environ, ADSB_READSB_PORT="4211", ADSB_RECEIVER_PORT="4212"),
            patch.object(telemetry, "fetch", return_value="{}") as fetch,
        ):
            telemetry.readsb_json("aircraft", fast=True)
            fetch.assert_called_with(4211, "/?all", timeout=0.8)
            telemetry.readsb_json("receiver")
            fetch.assert_called_with(4212, "/data/receiver.json")
            telemetry.readsb_json("stats")
            fetch.assert_called_with(4212, "/data/stats.json")

    def test_live_aircraft_count_distinguishes_quiet_and_missing_data(self):
        telemetry = worker.telemetry
        with (
            patch.object(telemetry.time, "time", return_value=1000),
            patch.object(telemetry.subprocess, "run") as systemctl,
            patch.object(telemetry, "resources", return_value={}),
            patch.object(telemetry, "fetch") as fetch,
        ):
            systemctl.return_value.stdout = ""
            for reply, count in (
                ({"now": 1000, "aircraft": []}, 0),
                ({"now": 1000, "ac": [{}, {}]}, 2),
                ({"now": 1000000, "aircraft": []}, None),
                ({"now": 900, "aircraft": [{}]}, None),
                ({"now": 1000}, None),
                ({"now": 1000, "aircraft": "unknown"}, None),
            ):
                with self.subTest(reply=reply):
                    fetch.side_effect = lambda port, _path, data=reply: (
                        json.dumps(data) if port == 30152 else ""
                    )
                    sample = telemetry.collect(SETTINGS, CAT)
                    self.assertEqual(sample["metrics"].get("aircraft"), count)
                    self.assertEqual(sample["contacts"], [])

    def test_local_readsb_uses_real_frames_and_rejects_stale_samples(self):
        with (
            tempfile.TemporaryDirectory() as directory,
            patch.dict(os.environ, ADSB_READSB_DIR=directory),
            patch.object(worker.telemetry.time, "time", return_value=1000),
        ):
            root = Path(directory)
            self.assertEqual(
                worker.receiver_data(False, {}, {})["localReceiver"], "stale"
            )
            stats = {
                "aircraft_with_pos": 1,
                "aircraft_without_pos": 2,
                "gain_db": 49.6,
                "last1min": {
                    "start": 940,
                    "end": 1000,
                    "messages_valid": 30,
                    "local": {"samples_processed": 144000000, "accepted": [26, 4]},
                },
            }
            aircraft = {
                "now": 1000,
                "aircraft": [
                    {"hex": "abcdef", "lat": 41, "lon": -74, "flight": "TST123"}
                ],
            }
            (root / "aircraft.json").write_text(json.dumps(aircraft))
            (root / "stats.json").write_text(json.dumps(stats))
            sample = worker.receiver_data(False, {}, {})
            self.assertEqual(sample["localReceiver"], "streaming")
            # Aggregated stats lag behind the actual aircraft snapshot.
            self.assertEqual(sample["metrics"]["aircraft"], 1)
            self.assertEqual(sample["metrics"]["rate"], 0.5)
            self.assertEqual(sample["metrics"]["uncorrected"], 26)
            self.assertEqual(sample["contacts"], [])
            (root / "receiver.json").write_text('{"lat":40,"lon":-74}')
            sample = worker.receiver_data(False, {}, {})
            self.assertEqual(sample["contacts"][0]["call"], "TST123")
            self.assertNotIn('"lat"', json.dumps(sample))
            (root / "stats.json").unlink()
            current = worker.receiver_data(False, {}, {})
            self.assertEqual(current["localReceiver"], "streaming")
            self.assertEqual(current["metrics"], {"aircraft": 1, "positioned": 1})
            self.assertEqual(current["contacts"], sample["contacts"])
            aircraft["now"] = 900
            (root / "aircraft.json").write_text(json.dumps(aircraft))
            stale = worker.receiver_data(False, {}, {})
            self.assertEqual(stale["localReceiver"], "stale")
            self.assertEqual(stale["contacts"], [])
            self.assertEqual(stale["metrics"], {})

    def test_receiver_counters_keep_samples_and_network_messages_separate(self):
        stats = {
            "last1min": {
                "start": 940,
                "end": 1000,
                "messages_valid": 128,
                "local": {
                    "samples_processed": 143982592,
                    "accepted": [0, 1],
                    "samples_dropped": 0,
                    "samples_lost": 0,
                },
            }
        }
        result = worker.telemetry.reception(stats, 1001)
        self.assertEqual(worker.telemetry.counters(stats, 1001)["rate"], 2.13)
        self.assertEqual(worker.telemetry.counters(stats, 1100), {})
        self.assertEqual(result["samples"], 143982592)
        self.assertEqual(result["sampleRate"], 2.4)
        self.assertEqual(result["messages"], 1)
        self.assertEqual(result["uncorrected"], 0)
        self.assertEqual(result["dropped"] + result["lost"], 0)
        with self.assertRaises(ValueError):
            worker.telemetry.reception(stats, 1100)

    def test_signal_uses_fresh_local_decodes_and_optional_power(self):
        local = {
            "samples_processed": 144000000,
            "accepted": [85, 12, 3],
            "noise": -34.3,
            "signal": -16.2,
            "peak_signal": -1.2,
            "strong_signals": 7,
            "samples_lost": 1024,
        }
        window = {
            "start": 940,
            "end": 1000,
            "local": local,
            "remote": {"accepted": [9999]},
        }
        stats = {"last1min": window}
        counters = worker.telemetry.counters
        values = counters(stats, 1002)
        self.assertEqual(values["statsTime"], 1000000)
        self.assertEqual(values["messages"], 100)
        self.assertEqual(values["uncorrected"], 85)
        self.assertEqual(values["signal"], -16.2)
        self.assertEqual(values["peakSignal"], -1.2)
        self.assertEqual(values["noise"], -34.3)
        self.assertEqual(values["strong"], 7)
        self.assertEqual(values["lost"], 1024)
        self.assertNotIn("dropped", values)
        self.assertEqual(counters(stats, 1026), {})
        self.assertEqual(counters(stats, 997), {})
        local["accepted"] = [0, 0]
        history = {"start": 100, "end": 1000, "local": {"accepted": [123, 7]}}
        stats["last15min"] = history
        idle = counters(stats, 1002)
        self.assertEqual(idle["messages15m"], 130)
        history["start"] = 900
        self.assertNotIn("messages15m", counters(stats, 1002))
        history.update(start=90, end=990)
        self.assertNotIn("messages15m", counters(stats, 1002))
        self.assertEqual(idle["noise"], -34.3)
        for key in ("signal", "peakSignal", "strong"):
            self.assertNotIn(key, idle)
        local.update(
            accepted=[10],
            noise=float("nan"),
            signal=3,
            peak_signal=None,
            samples_lost=-1,
        )
        partial = counters(stats, 1002)
        self.assertEqual(partial["messages"], 10)
        for key in ("signal", "noise", "peakSignal", "lost"):
            self.assertNotIn(key, partial)
        for accepted in ([], [None], [1, -1], [True], [1.2], "34"):
            local["accepted"] = accepted
            self.assertEqual(counters(stats, 1002), {})

    def test_credential_validation(self):
        for key, value in [
            ("unknown", "value"),
            ("adsb_location_latitude", "91"),
            ("adsb_location_longitude", "NaN"),
            ("adsb_ultrafeeder_uuid", "invalid"),
            ("adsb_fr24_key", "abc\nINJECT=1"),
        ]:
            with self.assertRaises(profile.Invalid):
                profile.check_key(key, value, CAT)

    def test_missing_identity_keeps_secrets_locked(self):
        with patch.dict(os.environ, SOPS_AGE_KEY_FILE="/nonexistent/age"):
            self.assertFalse(profile.key_ready(ROOT))

    def test_invalid_commands_and_stale_edits(self):
        with self.assertRaises(profile.Invalid):
            worker.request({"op": "prepare", "revision": "old"}, False)
        with self.assertRaises(profile.Invalid):
            worker.request({"op": "action", "action": "arbitrary"}, False)

    def test_stale_notification_confirmation_cannot_publish_to_a_new_topic(self):
        with (
            tempfile.TemporaryDirectory() as d,
            patch.object(worker, "DATA", Path(d)),
            patch.object(worker, "JOB", Path(d) / "job"),
            patch.object(worker, "SOURCE", ROOT),
            patch.object(worker, "fingerprint", return_value="current"),
            patch.object(worker, "test_alert") as send,
        ):
            action = {"op": "action", "action": "notify"}
            with self.assertRaisesRegex(profile.Invalid, "saved topic"):
                worker.request(action | {"revision": "old"}, True)
            send.assert_not_called()
            worker.request(action | {"revision": "current"}, True)
            send.assert_called_once_with(SETTINGS["topic"])

    def test_alert_requires_ntfy_confirmation_for_the_saved_topic(self):
        with patch.object(worker.telemetry, "fetch") as publish:
            for value in ("", "<html>", "{}", '{"event":"message","topic":"other"}'):
                publish.return_value = value
                with self.assertRaises(profile.Invalid):
                    worker.test_alert("station")
            publish.return_value = '{"event":"message","topic":"station"}'
            self.assertIn("accepted", worker.test_alert("station")["message"])
            publish.assert_called_with(
                2586, "/station", b"ADSB-NIX dashboard test alert"
            )

    def test_build_diagnosis_does_not_return_raw_logs(self):
        with patch.object(worker.subprocess, "run") as run:
            run.return_value.returncode = 1
            run.return_value.stderr = (
                b"unable to download https://private.invalid/sample"
            )
            with self.assertRaises(worker.BuildFailure) as error:
                worker.command("nix", "build")
            self.assertIn("network", str(error.exception))
            self.assertNotIn("private", str(error.exception))

    def test_recovery_does_not_require_browser(self):
        with (
            tempfile.TemporaryDirectory() as d,
            patch.object(worker, "DATA", Path(d)),
            patch.object(worker, "JOB", Path(d) / "job"),
            patch.object(worker, "revert") as restore,
        ):
            worker.stage({}, "testing", "", deadline=0)
            worker.execute(recover=True)
            restore.assert_called_once()
            restore.reset_mock()
            worker.stage({}, "testing", "", deadline=10**15)
            worker.execute(recover=True)
            restore.assert_not_called()

    def test_requested_rollback_expiry_and_failed_activation_are_distinct(self):
        with (
            tempfile.TemporaryDirectory() as d,
            patch.object(worker, "DATA", Path(d)),
            patch.object(worker, "JOB", Path(d) / "job"),
            patch.object(worker, "ALLOWED", Path(d) / "allowed"),
            patch.object(worker, "CURRENT", Path(d)),
            patch.object(worker, "command"),
        ):
            prior = str(Path(d).resolve())
            worker.stage({"prior": prior}, "reverting", "")
            worker.execute()
            self.assertEqual(worker.job()["stage"], "idle")
            self.assertEqual(worker.job()["outcome"], "rolledBack")
            self.assertGreater(worker.job()["completedAt"], 0)
            worker.stage({"prior": prior}, "testing", "", deadline=0)
            worker.execute(recover=True)
            self.assertEqual(worker.job()["stage"], "failed")
            self.assertEqual(worker.job()["outcome"], "expired")
            self.assertIn("Previous generation restored", worker.job()["message"])
            worker.revert({"prior": prior}, "Activation or health check failed.")
            self.assertEqual(worker.job()["stage"], "failed")
            self.assertEqual(worker.job()["outcome"], "failed")

    def test_secret_never_used_as_process_argument(self):
        with (
            patch.object(
                worker, "decrypt", return_value={profile.DB_KEY: "example-db-password"}
            ),
            patch.object(worker, "command") as cmd,
            patch.object(worker, "SOURCE", ROOT),
        ):
            worker.rotate_database(ROOT)
            for call in cmd.call_args_list:
                self.assertNotIn("example-db-password", str(call.args))
                self.assertIn(b"example-db-password", call.kwargs["data"])

    def test_no_implicit_machine_action(self):
        with (
            patch.object(worker, "SOURCE", ROOT),
            tempfile.TemporaryDirectory() as d,
            patch.object(worker, "DATA", Path(d)),
            patch.object(worker, "JOB", Path(d) / "job"),
            patch.object(worker, "command") as cmd,
        ):
            for op in [
                {"op": "action", "action": "reboot"},
                {"op": "confirm", "id": "invalid"},
            ]:
                with self.assertRaises(profile.Invalid):
                    worker.request(op, True)
            cmd.assert_not_called()


@unittest.skipUnless(
    shutil.which("sops") and shutil.which("age-keygen"), "requires sops and age"
)
class EncryptionTests(unittest.TestCase):
    def test_project_and_station_sync(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, HOME=tmp):
            slug = "test-station"
            community.create(
                ROOT,
                slug,
                "x86_64-linux",
                "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI" + "A" * 43,
            )
            project = Path(tmp) / ".local/share/adsb-nix/stations" / slug
            dashboard = project / "web/station-dashboard"
            for asset in ("grafana.svg", "prometheus.svg", "LICENSE.txt", "NOTICE.txt"):
                self.assertTrue((dashboard / "static/marks" / asset).is_file())
            self.assertTrue((dashboard / "tests/serve.mjs").is_file())
            helper = project / "modules/nixos/aviation/chromium-paths.sh"
            self.assertTrue(os.access(helper, os.X_OK))
            os.environ["SOPS_AGE_KEY_FILE"] = str(
                Path(tmp) / ".config/adsb-nix" / slug / "keys.txt"
            )
            self.assertTrue(profile.key_ready(project))
            settings = profile.read(project / profile.PROFILE)["settings"]
            self.assertFalse(any(settings[k] for k in CAT["feeds"]))
            self.assertFalse(any(settings[k] for k in CAT["apps"]))
            self.assertEqual(settings["name"], slug)
            self.assertTrue((dashboard / "scripts/screenshots.mjs").is_file())
            self.assertTrue((project / "docs/GALLERY.md").is_file())
            entry = (project / profile.PROFILE.parent / "default.nix").read_text()
            self.assertEqual(entry.splitlines()[-1], "import ./station.nix")
            self.assertNotIn("initialPassword", entry)
            self.assertNotIn("authorizedKeys", entry)
            self.assertFalse((project / ".git").exists())
            self.assertFalse((project / ".github").exists())
            self.assertFalse(
                (
                    project / profile.PROFILE.parent / "hardware-configuration.nix"
                ).exists()
            )
            profile.update(
                project,
                project,
                settings,
                {
                    "adsb_location_latitude": "43.12",
                    "adsb_location_longitude": "-53",
                    "adsb_location_altitude_meters": "11",
                },
            )
            station = Path(tmp) / "live"
            shutil.copytree(project, station)
            base = profile.fingerprint(project)
            for i in range(2):
                previous = profile.fingerprint(station)
                profile.update(
                    station,
                    station,
                    settings | {"range": 250 + i},
                    {"adsb_fr24_key": "sample-credential-" + str(i)},
                    live=True,
                )
                bundle = profile.export(station, base, [previous])
                self.assertNotIn("sample-credential", json.dumps(bundle))
                with self.assertRaises(profile.Invalid):
                    profile.import_bundle(
                        project,
                        bundle | {"encrypted": bundle["encrypted"] + "# changed"},
                    )
                profile.import_bundle(project, bundle)
                profile.import_bundle(project, bundle)  # Re-import is idempotent.
                self.assertEqual(
                    profile.fingerprint(station), profile.fingerprint(project)
                )
            profile.update(project, project, settings, {})
            self.assertEqual(
                profile.read(project / profile.PROFILE)["parent"], bundle["revision"]
            )
            with self.assertRaises(profile.Invalid):
                profile.import_bundle(project, bundle)
            self.assertEqual(
                profile.decrypt(project)["adsb_fr24_key"], "sample-credential-1"
            )
