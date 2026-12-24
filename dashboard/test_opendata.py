"""Exercise ADSB.fi using local credentials and a mocked HTTPS server."""

import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

import opendata
import station_profile as profile


class OpenDataTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.secrets = self.root / "source" / profile.SECRETS
        self.secrets.parent.mkdir(parents=True)
        self.secrets.write_text(
            "".join(key + ": ENC[AES256_GCM,fixture]\n" for key in profile.LOCATION)
        )
        (self.root / "revision").write_text("test\n")
        self.lat = self.root / "adsb_location_latitude"
        self.lon = self.root / "adsb_location_longitude"
        self.lat.write_text("60.3179")
        self.lon.write_text("24.9496")
        self.body = {"op": "adsbfi", "revision": "test", "version": "v3"}
        self.enterContext(patch.object(opendata, "STATION", self.root))
        self.enterContext(patch.dict(os.environ, CREDENTIALS_DIRECTORY=str(self.root)))
        self.connect = self.enterContext(patch.object(opendata, "HTTPSConnection"))
        self.client = self.connect.return_value
        self.response = self.client.getresponse.return_value
        self.response.status = 200

    def test_requires_both_saved_and_valid_coordinates_before_connecting(self):
        for key, invalid in (
            (self.lat, ["", "91", "-90.1", "nan", " 1", "1/anything", "1\n2"]),
            (self.lon, ["", "180.1", "-181", "inf", "x" * 200]),
        ):
            for bad in invalid:
                key.write_text(bad)
                self.assertEqual(opendata.request(self.body), {"status": "missing"})
            key.unlink()
            self.assertEqual(opendata.request(self.body), {"status": "missing"})
            key.write_text("0\n")
        self.assertEqual(profile.station_position(self.root), {"lat": 0, "lon": 0})
        self.secrets.write_text("adsb_location_latitude: ENC[AES256_GCM,fixture]\n")
        self.assertEqual(opendata.request(self.body), {"status": "missing"})
        self.connect.assert_not_called()

    def test_rejects_old_revision_and_untrusted_routes(self):
        for change, status in (
            ({"revision": "old"}, "changed"),
            ({"version": "v2/anything"}, "denied"),
            ({"op": "other"}, "denied"),
        ):
            self.assertEqual(opendata.request(self.body | change), {"status": status})
        self.connect.assert_not_called()

    def test_projects_v2_and_v3_without_returning_provider_or_station_fields(self):
        for version, key, scale in (("v2", "aircraft", 1), ("v3", "ac", 1000)):
            row = {
                "lat": 60.4179,
                "lon": 24.9496,
                "hex": "ABCDEF",
                "flight": " FLY123 ",
                "alt_baro": 1234,
                "rssi": 30,
                "messages": 12345,
                "category": " a3 ",
                "t": " b738 ",
                "type": "adsb_icao",
                "true_heading": 244.7,
                "calc_track": 90,
                "r": "untrusted",
                "desc": "untrusted",
                "extra": "untrusted",
            }
            self.response.read.return_value = json.dumps(
                {
                    "now": time.time() * scale,
                    key: [
                        row,
                        row | {"hex": "invalid"},
                        row | {"hex": "0A0B0C", "seen_pos": 61},
                        row | {"hex": "0A0B0D", "lat": 15},
                    ],
                    "message": "untrusted",
                }
            ).encode()
            result = opendata.request(self.body | {"version": version})
            self.connect.assert_called_with("opendata.adsb.fi", timeout=5)
            self.assertEqual(
                self.client.request.call_args.args,
                ("GET", f"/api/{version}/lat/60.32/lon/24.95/dist/220"),
            )
            self.assertEqual(set(result), {"time", "status", "contacts"})
            self.assertEqual(result["status"], "live")
            self.assertEqual(len(result["contacts"]), 1)
            contact = result["contacts"][0]
            self.assertEqual(contact["messages"], 12345)
            self.assertEqual(contact["category"], "A3")
            self.assertEqual(contact["typeCode"], "B738")
            self.assertEqual(contact["heading"], 245)
            self.assertIsNone(contact["track"])
            self.assertEqual(
                set(contact),
                {
                    "id",
                    "call",
                    "nm",
                    "bearing",
                    "alt",
                    "track",
                    "speed",
                    "category",
                    "typeCode",
                    "heading",
                    "messages",
                },
            )
            self.assertEqual(contact["call"], "FLY123")
            self.assertEqual(contact["nm"], 6.0)
            self.assertEqual(contact["bearing"], 0)
            self.assertNotIn("untrusted", json.dumps(result))

    def test_only_exact_nonnegative_message_counters_cross_the_socket(self):
        counters = [None, "1", -1, False, 0.1, 2**53, 0, 2**53 - 1]
        rows = [
            {"hex": f"{i:06x}", "lat": 60.4, "lon": 25, "messages": counter}
            for i, counter in enumerate(counters)
        ]
        self.response.read.return_value = json.dumps({"now": time.time(), "ac": rows})
        contacts = opendata.request(self.body)["contacts"]
        self.assertEqual(
            [c.get("messages") for c in contacts], [None] * 6 + [0, 2**53 - 1]
        )

    def test_empty_stale_and_refused_queries_are_distinct(self):
        self.response.read.return_value = json.dumps({"now": time.time(), "ac": []})
        self.assertEqual(opendata.request(self.body)["contacts"], [])
        self.response.read.return_value = '{"now":100,"ac":[]}'
        self.assertEqual(opendata.request(self.body), {"status": "stale"})
        self.response.read.return_value = b" " * (opendata.MAX_BYTES + 1)
        self.assertEqual(opendata.request(self.body), {"status": "unavailable"})
        for status, expected in (
            (302, "unavailable"),
            (403, "denied"),
            (503, "unavailable"),
        ):
            self.response.status = status
            self.assertEqual(opendata.request(self.body), {"status": expected})
        self.response.status = 429
        self.response.getheader.return_value = "120"
        self.assertEqual(
            opendata.request(self.body), {"status": "limited", "retryAfter": 120}
        )
        self.client.close.assert_called()
