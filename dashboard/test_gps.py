"""Test GPSD report handling without a serial port or a station profile."""

import json
import tempfile
import unittest
from pathlib import Path

from gps import Receiver, fix_time, sky_view, usb_receiver

TIME = "2026-12-10T12:34:56.000Z"
UTC = fix_time(TIME)
TPV = {
    "device": "/dev/gps0",
    "mode": 3,
    "time": TIME,
    "lat": 0,
    "lon": -180,
    "altMSL": 0,
    "altHAE": 123,
    "eph": 7,
    "epv": 8,
}


class GPSTests(unittest.TestCase):
    def setUp(self):
        self.receiver = Receiver()

    def position(self, **values):
        self.receiver.ingest({"class": "TPV", **TPV, **values}, 100)
        return self.receiver.snapshot(100, UTC, True, None)

    def test_device_detection_and_no_fix(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.assertIsNone(usb_receiver(root))
            usb = root / "1-3"
            (usb / "1-3:1.0/tty/ttyACM0").mkdir(parents=True)
            (usb / "idVendor").write_text("1546\n")
            (usb / "idProduct").write_text("01a7\n")
            (usb / "serial").write_text("private")
            device = usb_receiver(root)
            self.assertEqual(device["usbId"], "1546:01a7")
            self.assertEqual(device["path"], "/dev/ttyACM0")
            self.assertEqual(
                self.receiver.snapshot(100, UTC, False, None)["status"], "absent"
            )
            self.assertEqual(
                self.receiver.snapshot(100, UTC, False, device)["status"], "offline"
            )
            self.receiver.ingest(
                {
                    "class": "DEVICES",
                    "devices": [
                        {"path": "/dev/gps0", "driver": "NMEA0183", "bps": 9600}
                    ],
                },
                99,
            )
            waiting = self.receiver.snapshot(100, UTC, True, device)
            self.assertEqual(waiting["status"], "waiting")
            self.assertEqual(waiting["device"]["baud"], 9600)
            self.assertNotIn("private", json.dumps(waiting))
            self.assertEqual(self.position(mode=1)["status"], "searching")

    def test_valid_2d_and_3d_including_equator_and_sea_level(self):
        full = self.position()
        self.assertEqual(full["status"], "3d")
        self.assertEqual(full["position"], {"lat": 0, "lon": -180, "altitude": 0})
        self.assertEqual((full["horizontal"], full["vertical"]), (7, 8))
        flat = self.position(mode=2, lon=0)
        self.assertEqual(flat["position"], {"lat": 0, "lon": 0, "altitude": None})
        self.assertIsNone(flat["vertical"])
        for height in (None, -501, 9001, float("nan")):
            self.assertIsNone(self.position(altMSL=height)["position"]["altitude"])
        self.assertEqual(self.position(altMSL=-12.5)["position"]["altitude"], -12.5)

    def test_unusable_or_fictitious_positions_are_not_disclosed(self):
        for values in (
            {"lat": 91},
            {"lat": float("nan")},
            {"lon": -181},
            {"lon": True},
            {"lat": "0"},
            {"mode": 0},
            {"mode": 4},
            {"status": 0},
            {"status": 5},
            {"status": 7},
            {"status": 8},
            {"time": None},
            {"time": "bad"},
            {"time": "2026-12-10T12:34:45Z"},
            {"time": "2026-12-10T12:35:10Z"},
        ):
            with self.subTest(values):
                self.assertIsNone(self.position(**values)["position"])

    def test_disconnect_and_age_remove_location(self):
        self.position()
        for now, utc, connected in (
            (111, UTC, True),
            (105, UTC + 12, True),
            (100, UTC, False),
        ):
            self.assertIsNone(
                self.receiver.snapshot(now, utc, connected, None)["position"]
            )
        self.receiver.ingest(
            {"class": "DEVICE", "path": "/dev/gps0", "activated": 0}, 101
        )
        self.assertIsNone(self.receiver.snapshot(101, UTC, True, None)["position"])

    def test_partial_epochs_and_devices_do_not_mix(self):
        self.position()
        self.receiver.ingest(
            {
                "class": "TPV",
                "device": "/dev/gps0",
                "mode": 3,
                "time": TIME,
                "speed": 1,
            },
            101,
        )
        self.assertEqual(
            self.receiver.snapshot(101, UTC, True, None)["position"]["altitude"], 0
        )
        self.receiver.ingest({"class": "SKY", "device": "/dev/ttyUSB0", "uSat": 4}, 101)
        self.assertIsNone(self.receiver.snapshot(101, UTC, True, None)["sky"])
        self.receiver.ingest(
            {
                "class": "TPV",
                "device": "/dev/gps0",
                "lat": 1,
                "lon": 0,
                "time": "2026-12-10T12:34:57Z",
                "mode": 3,
            },
            101,
        )
        self.assertIsNone(
            self.receiver.snapshot(101, UTC + 1, True, None)["position"]["altitude"]
        )
        self.receiver.ingest({"class": "SKY", "device": "/dev/gps0", "uSat": 3}, 101)
        self.assertEqual(self.receiver.snapshot(101, UTC, True, None)["sky"]["used"], 3)
        self.assertIsNone(self.receiver.snapshot(117, UTC, True, None)["sky"])

    def test_satellite_counts_exclude_duplicate_frequencies(self):
        sky = sky_view(
            {
                "hdop": 0.8,
                "satellites": [
                    {"gnssid": 0, "svid": 7, "ss": 27, "used": True},
                    {
                        "gnssid": 0,
                        "svid": 7,
                        "ss": 35,
                        "az": 10,
                        "el": 42,
                        "used": False,
                    },
                    {"gnssid": 2, "svid": 7, "ss": 0, "el": -1, "used": False},
                    {"PRN": 44, "ss": 14, "az": 999},
                    None,
                    {},
                    {"PRN": "0"},
                ],
            }
        )
        self.assertEqual((sky["visible"], sky["used"]), (3, 1))
        self.assertEqual(
            sky["satellites"][0],
            {"system": "GPS", "id": 7, "signal": 35, "used": True, "az": 10, "el": 42},
        )
        self.assertIsNone(sky["satellites"][1]["az"])
        self.assertIsNone(sky["satellites"][2]["el"])
        self.assertIsNone(sky_view({})["visible"])
        self.assertEqual(sky_view({"nSat": 0})["visible"], 0)

    def test_partial_sky_updates_do_not_erase_or_refresh_older_signals(self):
        self.position()
        header = {"class": "SKY", "device": "/dev/gps0"}
        self.receiver.ingest(
            {
                **header,
                "nSat": 1,
                "uSat": 1,
                "satellites": [{"PRN": 3, "az": 10, "el": 35, "ss": 42, "used": True}],
            },
            100,
        )
        self.receiver.ingest({**header, "uSat": 1, "hdop": 0.9}, 102)
        sky = self.receiver.snapshot(102, UTC, True, None)["sky"]
        self.assertEqual((sky["visible"], sky["used"], sky["hdop"]), (1, 1, 0.9))
        self.assertEqual(sky["satellites"][0]["signal"], 42)
        older = self.receiver.snapshot(116, UTC, True, None)["sky"]
        self.assertEqual(older["satellites"], [])
        self.assertIsNone(older["visible"])
        self.assertEqual(older["hdop"], 0.9)
        self.receiver.ingest({**header, "nSat": 0}, 117)
        empty = self.receiver.snapshot(117, UTC, True, None)["sky"]
        self.assertEqual((empty["visible"], empty["used"]), (0, 0))

    def test_ublox_search_reports_signals_before_azimuth_is_known(self):
        def nmea(body):
            checksum = 0
            for byte in body:
                checksum ^= byte
            return b"$" + body + b"*%02X" % checksum

        self.position(mode=1)
        first = nmea(b"GPGSV,2,1,05,01,,,18,07,,,24,13,,,19,25,,,30")
        last = nmea(b"GPGSV,2,2,05,14,,,22")
        self.receiver.ingest_line(last, 100)
        self.receiver.ingest_line(first, 100)
        self.receiver.ingest_line(last + b"0", 100)
        self.assertIsNone(self.receiver.snapshot(100, UTC, True, None)["sky"])
        self.receiver.ingest_line(last, 100)
        report = self.receiver.snapshot(101, UTC, True, None)
        self.assertEqual(report["status"], "searching")
        self.assertIsNone(report["position"])
        self.assertEqual(report["sky"]["visible"], 5)
        self.assertEqual(report["sky"]["used"], 0)
        best = report["sky"]["satellites"][0]
        self.assertEqual((best["signal"], best["az"], best["el"]), (30, None, None))
        # A valid fix may only use GPSD's parsed SKY measurements.
        self.assertIsNone(self.position()["sky"])
        self.position(mode=1)
        self.receiver.ingest_line(b'{"class":"TPV","device":"other","mode":1}', 101)
        self.assertIsNone(self.receiver.snapshot(101, UTC, True, None)["sky"])

    def test_device_urls_and_untrusted_attributes_never_forwarded(self):
        for data in ([], None, {}, {"class": "DEVICE", "path": {}}):
            self.receiver.ingest(data, 1)
        frame = self.position(
            device="gpsd://name:private@example.com", private="private"
        )
        self.assertNotIn("private", json.dumps(frame))
        self.assertIsNone(frame["device"]["path"])
