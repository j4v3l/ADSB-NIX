"""Compatibility, hardware ownership and bounded application readiness checks."""

import copy
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

import station_profile as profile
import telemetry
import worker

ROOT = Path(__file__).resolve().parents[1]
CAT = profile.read(ROOT / profile.CATALOG)
V1 = profile.read(ROOT / "tests/fixtures/station" / profile.PROFILE)
SAMPLE = V1["settings"]
SETTINGS = profile.normalize(V1, CAT)


class AviationProfiles(unittest.TestCase):
    def test_legacy_profile_is_never_rewritten_or_opted_in(self):
        self.assertEqual(len(CAT["direct"]), 17)
        group = {key for key, spec in CAT["direct"].items() if spec.get("legacy")}
        self.assertEqual(
            group, {"airplanes", "adsblol", "adsbfi", "planespotters", "airtraffic"}
        )
        for enabled in (False, True):
            legacy = {
                "version": 1,
                "settings": SAMPLE | {"defaults": enabled, "adsbx": False},
            }
            copy_before = copy.deepcopy(legacy)
            expanded = profile.normalize(legacy, CAT)
            self.assertEqual(legacy, copy_before)
            self.assertEqual(
                {k for k in CAT["direct"] if expanded[k]}, group if enabled else set()
            )
            self.assertFalse(any(expanded[k] for k in CAT["apps"]))
            self.assertFalse(expanded["sdreSkyStats"])
            self.assertFalse(expanded["network1090"])
            self.assertNotIn("defaults", expanded)
            self.assertEqual(
                profile.normalize({"version": 2, "settings": expanded}, CAT), expanded
            )

    def test_strict_schema_and_airnav_upgrade(self):
        for doc in (
            {"version": 2, "settings": SAMPLE},
            {"version": True, "settings": SAMPLE},
            {"version": 1, "settings": SAMPLE | {"xng": True}},
            {"version": 2, "settings": SETTINGS | {"defaults": True}},
            {"version": 3, "settings": SETTINGS},
        ):
            with self.assertRaises(profile.Invalid):
                profile.normalize(doc, CAT)
        legacy = profile.normalize(
            {"version": 1, "settings": SAMPLE | {"radarbox": True}}, CAT
        )
        self.assertTrue(legacy["radarbox"])
        self.assertIn("adsb_radarbox_sharing_key", profile.required(legacy, CAT))
        with (
            patch.object(profile, "read", side_effect=[CAT, V1]),
            self.assertRaisesRegex(profile.Invalid, "AirNav"),
        ):
            profile.update(ROOT, ROOT, legacy, {})

    def test_inputs_and_dependencies(self):
        chain = {
            "acarsdec": True,
            "acarsdecSerial": "R3",
            "acarsrouter": True,
            "acarshub": True,
        }
        profile.validate(SETTINGS | chain, CAT)
        for bad in (
            {"acarsrouter": False},
            {"acarshub": False},
            {"acarsChannels": "130.1 199.9"},
            {"acarsChannels": "131.550; id"},
            {"acarsdecSerial": SETTINGS["sdr"]},
            {"sdr": "0"},
            {"acarsdecSerial": "unassigned"},
            {"airband": True, "airbandSerial": "R3"},
            {"network1090": True},
            {
                "airspy": True,
                "airspySerial": "FFF",
                "network1090": True,
                "beastHost": "remote",
            },
            {"airspy": True, "airspySerial": "usb-bus"},
            {"sdrplay": True, "sdrplaySerial": "port-2-3"},
            {"jaero": True, "jaeroHost": "sdrreceiver"},
            {"api2sbs": True, "tar1090": False},
            {"screenshot": True, "planefence": False},
            {"aussieadsb": True, "aussiePort": 0},
        ):
            with self.subTest(bad=bad), self.assertRaises(profile.Invalid):
                profile.validate(SETTINGS | chain | bad, CAT)
        xng = SETTINGS | {"xng": True, "xngSerial": "R4", "xngChannels": "136.975"}
        profile.validate(
            xng | {"xngMode": "vdl2", "acarsrouter": True, "acarshub": True}, CAT
        )
        with self.assertRaises(profile.Invalid):
            profile.validate(xng | {"xngMode": "acars"}, CAT)
        remote = (
            SETTINGS
            | chain
            | {
                "network1090": True,
                "beastHost": "remote.local",
                "acarsdecSerial": SETTINGS["sdr"],
            }
        )
        profile.validate(remote, CAT)
        self.assertEqual(profile.alternative_inputs(remote, CAT), ["network1090"])

    def test_only_selected_apps_require_their_credentials(self):
        baseline = profile.required(SETTINGS, CAT)
        for name, spec in CAT["apps"].items():
            with self.subTest(app=name):
                self.assertEqual(
                    profile.required(SETTINGS | {name: True}, CAT) - baseline,
                    set(spec["secrets"]),
                )
        self.assertIn(
            "adsb_skydex_uuid", profile.required(SETTINGS | {"skydex": True}, CAT)
        )
        self.assertIn(
            "adsb_radar1090_hmac",
            profile.required(
                SETTINGS | {"radar1090": True, "radar1090Secure": True}, CAT
            ),
        )
        for name, value in (
            ("adsb_skydex_uuid", "invalid"),
            ("adsb_rv_email", "invalid"),
            ("adsb_rv_email", "pilot+label@example.test"),
            ("adsb_jaero_password", "too-long-value"),
            ("adsb_vrs_password", "short"),
            ("adsb_radar1090_key", "0xdeadbeef"),
            ("adsb_sdrmap_user", "a\nb"),
        ):
            with self.subTest(field=name), self.assertRaises(profile.Invalid):
                profile.check_key(name, value, CAT)


class ApplicationHealth(unittest.TestCase):
    def test_connection_states_are_matched_by_host_and_port(self):
        raw = """
readsb_net_connector_status{port="30004",host="feed.adsb.fi"} 43210
readsb_net_connector_status{host="in.adsb.lol",port="30004"} 0.0
readsb_net_connector_status{host="feed.airplanes.live",port="32066"} 1
readsb_net_connector_status{host="feed.planedata.io",port="30004"} 1
readsb_net_connector_status{host="beast.test",port="30005"} 276.0
"""
        metrics = telemetry.connector_states(raw)
        settings = SETTINGS | {
            "adsbfi": True,
            "adsblol": True,
            "network1090": True,
            "beastHost": "beast.test",
        }
        self.assertEqual(
            telemetry.connectors(metrics, settings, CAT),
            {"adsbfi": "connected", "adsblol": "disconnected"},
        )
        self.assertEqual(telemetry.input_status(metrics, settings, CAT), "connected")
        self.assertIsNone(telemetry.input_status(metrics, SETTINGS, CAT))
        self.assertEqual(telemetry.connectors({}, settings, CAT), {})

    def test_uat_link_is_distinct_from_the_running_service_and_primary_input(self):
        settings = SETTINGS | {"dump978": True}
        prefix = 'readsb_net_connector_status{host="dump978",port="30978"} '
        for raw, expected in (
            (prefix + "0", "disconnected"),
            (prefix + "1485", "connected"),
            (prefix.replace("30978", "30005") + "42", None),
            ("", None),
        ):
            links = telemetry.link_statuses(raw, settings, CAT)
            self.assertEqual(links["uatStatus"], expected)
            self.assertIsNone(links["inputStatus"])
        off = telemetry.link_statuses(prefix + "8", settings | {"dump978": False}, CAT)
        self.assertIsNone(off["uatStatus"])

    @patch.object(telemetry.shutil, "which", return_value="/bin/docker")
    def test_docker_reports_health_without_exposing_container_settings(self, _docker):
        result = subprocess.CompletedProcess(
            [],
            0,
            "/vrs running healthy\n/airspy running unhealthy\n/other running healthy\n/telegraf running none\n",
        )
        with patch.object(telemetry.subprocess, "run", return_value=result) as inspect:
            self.assertEqual(
                telemetry.container_states({"airspy", "vrs", "telegraf"}),
                {"airspy": "unhealthy", "vrs": "healthy", "telegraf": "running"},
            )
            self.assertNotIn("Env", str(inspect.call_args))
        with patch.object(telemetry.subprocess, "run", side_effect=FileNotFoundError):
            self.assertEqual(telemetry.container_states({"airspy"}), {})

    def test_prepare_waits_for_local_http_and_rejects_failed_inputs(self):
        with (
            patch.object(
                telemetry, "container_states", return_value={"acarshub": "starting"}
            ),
            patch.object(worker, "web_ready", side_effect=[False, True, True]) as probe,
            patch.object(worker.time, "sleep"),
        ):
            worker.application_health(SETTINGS | {"acarshub": True}, CAT)
            self.assertEqual(probe.call_count, 3)
            probe.assert_called_with(CAT["apps"]["acarshub"]["web"]["listen"], "/")
        with (
            patch.object(
                telemetry, "container_states", return_value={"airband": "unhealthy"}
            ),
            patch.object(worker, "web_ready", return_value=True),
            self.assertRaisesRegex(worker.ActivationFailure, "Airband"),
        ):
            worker.application_health(SETTINGS | {"airband": True}, CAT, timeout=0)
        with (
            patch.object(telemetry, "fetch", return_value=""),
            patch.dict(worker.os.environ, {"ADSB_METRICS_PORT": "9274"}),
            self.assertRaisesRegex(worker.ActivationFailure, "Beast"),
        ):
            worker.application_health(
                SETTINGS | {"network1090": True, "beastHost": "receiver.test"},
                CAT,
                timeout=0,
            )
