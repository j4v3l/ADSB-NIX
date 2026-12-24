"""Cover the boundary between a shared template and a private station."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import community
import station_profile as profile

from scripts import install_host_key
from scripts import public_source as public

ROOT = Path(__file__).resolve().parents[1]
CATALOG = profile.read(ROOT / profile.CATALOG)


class PublicSourceTests(unittest.TestCase):
    def test_demo_matches_current_catalog_and_never_seeds_new_stations(self):
        demo = profile.read(ROOT / "web/station-dashboard/src/lib/server/sample.json")
        self.assertEqual(demo["version"], 2)
        settings = profile.normalize(demo, CATALOG)
        self.assertEqual(set(settings), set(CATALOG["fields"]))
        self.assertEqual(
            (settings["sdr"], settings["uatSerial"]), ("DEMO1090", "DEMO978")
        )
        self.assertTrue(settings["opensky"])
        self.assertTrue(settings["planealert"])
        self.assertTrue(settings["telegraf"])
        station = community.station_defaults(ROOT, "new-station")
        fresh = profile.normalize(station, CATALOG)
        self.assertEqual(fresh["name"], "new-station")
        for field in (
            *CATALOG["feeds"],
            *CATALOG["apps"],
            "skyfeed",
            "collect",
            "assistant",
        ):
            self.assertFalse(fresh[field], field)
        self.assertNotIn("DEMO", json.dumps(fresh))

    def test_private_inputs_are_excluded_even_when_tracked(self):
        for path in (
            profile.PROFILE,
            profile.SECRETS,
            profile.COMMUNITY,
            profile.SYNC,
            "hosts/adsb-station/default.nix",
            "hosts/adsb-station/local.nix",
            "hosts/adsb-station/hardware-configuration.nix.bk",
            ".sops.yaml",
            "secrets/adsb-station.dec.yaml",
            "adsb-station.yaml",
            "dashboard/keys.txt",
            "web/station-dashboard/.env.production",
            "web/station-dashboard/build/index.js",
            "dashboard/accounts.sqlite",
            "docs/private/key.json",
            "docs/rescue.pem",
            "docs/screenshots/receiver.png",
            "training/work/session.json",
            "ml/secrets/token.json",
            "scripts/../../mistake.py",
            "/etc/passwd",
        ):
            with self.subTest(path=path):
                self.assertFalse(public.allowed(Path(path)))
        for path in (
            "README.md",
            ".github/workflows/ci.yml",
            "dashboard/station-defaults.json",
            "docs/screenshots/station-light.png",
            *public.FIXTURES,
        ):
            self.assertTrue(public.allowed(Path(path)), path)

    def test_export_regenerates_the_station_and_checks_for_drift(self):
        required = {
            Path("Justfile"),
            Path("colmena/default.nix"),
            Path("dashboard/station-defaults.json"),
            Path(profile.CATALOG),
            profile.PROFILE.parent / "station.nix",
        }
        entry = profile.PROFILE.parent / "default.nix"
        with tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp)
            public.prepare(
                required
                | {profile.SECRETS, profile.PROFILE, entry, Path(".sops.yaml")},
                dest,
            )
            self.assertEqual(
                (dest / entry).read_text().splitlines()[-1], "import ./station.nix"
            )
            self.assertEqual((dest / profile.SECRETS).read_text(), public.EMPTY)
            self.assertFalse((dest / ".sops.yaml").exists())
            self.assertEqual(
                profile.read(dest / profile.PROFILE),
                community.station_defaults(ROOT, "station"),
            )
            for path in ("Justfile", "colmena/default.nix"):
                self.assertIn('"adsb.local"', (dest / path).read_text())
                self.assertIn('"adsb"', (dest / path).read_text())
            paths = required | {profile.SECRETS, profile.PROFILE, entry}
            with (
                patch.object(public, "ROOT", dest),
                tempfile.TemporaryDirectory() as second,
            ):
                public.prepare(paths, Path(second))
                public.verify(paths, Path(second))
                (dest / profile.SECRETS).write_text("a private edit")
                with self.assertRaises(SystemExit) as failure:
                    public.verify(paths, Path(second))
                self.assertNotIn("a private edit", str(failure.exception))

    def test_export_stops_on_unrecognized_deployment_defaults(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest = Path(tmp)
            (dest / profile.PROFILE.parent).mkdir(parents=True)
            (dest / "colmena").mkdir()
            for name in ("Justfile", "colmena/default.nix"):
                (dest / name).write_text((ROOT / name).read_text())
            community.install_template(dest)
            hive = dest / "colmena/default.nix"
            hive.write_text(
                hive.read_text().replace('else "adsb";', "else privateUser;")
            )
            with self.assertRaisesRegex(profile.Invalid, "Colmena"):
                community.install_template(dest)
            (dest / "Justfile").write_text("custom recipes")
            with self.assertRaisesRegex(profile.Invalid, "Justfile"):
                community.install_template(dest)

    def test_export_refuses_symlinks(self):
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.object(public, "ROOT", Path(tmp)),
        ):
            readme = Path(tmp) / "README.md"
            readme.symlink_to(ROOT / "README.md")
            with self.assertRaisesRegex(SystemExit, "symbolic link"):
                public.prepare({Path("README.md")}, Path(tmp) / "result")


class HostKeyTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.remote = self.root / "receiver's age folder" / "keys.txt"

    def test_short_or_unprotected_upload_is_refused(self):
        for key in (b"", b"short"):
            result = subprocess.run(
                ["sh", "-c", install_host_key.INSTALL, "test", self.remote, "10"],
                input=key,
                check=False,
                capture_output=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(list(self.remote.parent.iterdir()), [])
        self.remote.parent.chmod(0o755)
        result = subprocess.run(
            ["sh", "-c", install_host_key.INSTALL, "test", self.remote, "4"],
            input=b"test",
            check=False,
            capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.remote.exists())

    @unittest.skipUnless(shutil.which("age-keygen"), "requires age")
    def test_identity_uses_verified_ssh_and_cannot_replace_a_file(self):
        identity = self.root / "local key"
        subprocess.run(["age-keygen", "-o", identity], check=True, capture_output=True)
        # This executable stands in for the receiver. No network access or sudo.
        ssh = self.root / "ssh"
        ssh.write_text(
            "#!/bin/sh\nset -eu\n"
            '[ "$1 $2 $3 $4 $5" = "-T -o StrictHostKeyChecking=yes -- root@demo.invalid" ]\n'
            'exec sh -c "$6"\n'
        )
        ssh.chmod(0o700)
        env = dict(os.environ, PATH=str(self.root) + os.pathsep + os.environ["PATH"])
        command = [
            "python3",
            "-B",
            install_host_key.__file__,
            "root@demo.invalid",
            identity,
            self.remote,
        ]
        result = subprocess.run(command, env=env, check=True, capture_output=True)
        self.assertFalse(result.stdout)
        self.assertEqual(self.remote.read_bytes(), identity.read_bytes())
        self.assertEqual(self.remote.stat().st_mode & 0o777, 0o600)
        self.remote.write_text("keep this key")
        retry = subprocess.run(command, env=env, capture_output=True, check=False)
        self.assertNotEqual(retry.returncode, 0)
        self.assertEqual(self.remote.read_text(), "keep this key")
        self.assertEqual(list(self.remote.parent.iterdir()), [self.remote])
