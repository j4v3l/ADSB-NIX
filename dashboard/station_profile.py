"""Validate data-only profiles. Never evaluate user input as Nix or shell code."""

import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

PROFILE = Path("hosts/adsb-station/station.json")
SECRETS = Path("secrets/adsb-station.yaml")
CATALOG = "web/station-dashboard/src/lib/catalog.json"
COMMUNITY = Path("hosts/adsb-station/community.json")
SYNC = PROFILE.parent / ".dashboard-base"
DB_KEY = "adsb_skystats_db_password"
LOCATION = {"adsb_location_latitude": (-90, 90), "adsb_location_longitude": (-180, 180)}


def valid_coordinate(value, bounds):
    return (
        isinstance(value, str)
        and re.fullmatch(r"-?[0-9]{1,5}(\.[0-9]{1,10})?", value) is not None
        and bounds[0] <= float(value) <= bounds[1]
    )


def station_position(directory):
    """Only use explicit, valid SOPS coordinates. Zero is a valid latitude or longitude."""
    position = {}
    for key, bounds in LOCATION.items():
        try:
            with (directory / key).open(encoding="ascii") as stream:
                value = stream.read(32).removesuffix("\n")
        except (OSError, UnicodeError):
            return None
        if not valid_coordinate(value, bounds):
            return None
        position[key] = float(value)
    return {
        "lat": position["adsb_location_latitude"],
        "lon": position["adsb_location_longitude"],
    }


class Invalid(Exception):
    pass


def require(condition, message="Invalid station request."):
    if not condition:
        raise Invalid(message)


def read(path):
    return json.loads(path.read_bytes())


def atomic(path, data):
    if not isinstance(data, bytes):
        data = (json.dumps(data, indent=2) + "\n").encode()
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temp.write(data)
        temp.flush()
        os.fsync(temp.fileno())
    os.replace(temp.name, path)


def fingerprint(root):
    hashes = [
        hashlib.sha256((root / path).read_bytes()).hexdigest()
        for path in (PROFILE, SECRETS)
    ]
    return hashlib.sha256("".join(hashes).encode()).hexdigest()


def normalize(doc, catalog):
    """View legacy profiles without changing their encrypted export fingerprint."""
    settings = doc["settings"]
    require(
        type(doc["version"]) is int
        and doc["version"] in (1, 2)
        and type(settings) is dict
    )
    if doc["version"] == 1:
        defaults = {
            key: field["default"]
            for key, field in catalog["fields"].items()
            if "default" in field
        }
        require(
            settings.keys()
            == (catalog["fields"].keys() - defaults.keys()) | {"defaults"}
        )
        settings = defaults | settings
        enabled = settings.pop("defaults")
        for key, spec in catalog["direct"].items():
            if spec.get("legacy"):
                settings[key] = enabled
    validate(settings, catalog)
    return settings


def alternative_inputs(settings, catalog):
    return [
        k for k, app in catalog["apps"].items() if app.get("source1090") and settings[k]
    ] + (["network1090"] if settings["network1090"] else [])


def validate_aviation(settings, catalog):
    sources = alternative_inputs(settings, catalog)
    require(len(sources) <= 1, "Choose one 1090 MHz source.")
    require(
        not settings["aussieadsb"] or settings["aussiePort"] > 0,
        "Enter your assigned AussieADSB port.",
    )
    require(
        not settings["sdrplay"] or settings["sdrplayLicense"],
        "Read and accept the SDRplay licence before enabling it.",
    )
    for feature, host in (
        ("network1090", "beastHost"),
        ("acarsbridge", "bridgeHost"),
        ("hfdlobserver", "observerHost"),
        ("jaero", "jaeroHost"),
    ):
        require(
            not settings[feature] or settings[host] != "unassigned",
            "Enter the " + catalog["fields"][host]["label"] + ".",
        )
    receivers = [] if sources else [settings["sdr"]]
    if settings["dump978"]:
        receivers.append(settings["uatSerial"])
    has_index = any(re.fullmatch(r"0|[1-9][0-9]?", value) for value in receivers)
    for key, app in catalog["apps"].items():
        if not settings[key]:
            continue
        if app.get("radio") == "rtl":
            require(
                not has_index,
                "Choose RTL-SDR serials before adding another USB decoder.",
            )
        deps = app["requires"]
        if (rule := app.get("when")) and settings[rule["field"]] == rule["value"]:
            deps = [*deps, rule["requires"]]
        for dep in deps:
            require(
                settings[dep],
                app["label"] + " requires " + catalog["fields"][dep]["label"] + ".",
            )
        if app.get("radio"):
            serial = settings[key + "Serial"]
            require(
                serial != "unassigned", "Choose a receiver for " + app["label"] + "."
            )
            receivers.append(serial)
    require(
        len(receivers) == len(set(receivers)),
        "Assign a different receiver to each decoder.",
    )


def validate(settings, catalog):
    fields = catalog["fields"]
    require(
        type(settings) is dict and settings.keys() == fields.keys(),
        "Settings do not match the installed dashboard.",
    )
    for name, field in fields.items():
        v = settings[name]
        if field["kind"] == "toggle":
            valid = type(v) is bool
        elif field["kind"] == "number":
            valid = type(v) is int and field["min"] <= v <= field["max"]
        else:
            valid = type(v) is str and (
                v in field["choices"]
                if "choices" in field
                else re.fullmatch(field["pattern"], v)
            )
        require(valid, "Check " + field["label"] + ".")
        if "frequency" in field:
            low, high = field["frequency"]
            require(
                all(low <= float(item) <= high for item in v.split()),
                "Check the frequency range for " + field["label"] + ".",
            )
    validate_aviation(settings, catalog)
    require(
        settings["ollama"] or not (settings["assistant"] or settings["ai"]),
        "The assistant and AI exporter require Ollama.",
    )
    require(
        not settings["collect"] or settings["assistant"],
        "Collection requires the assistant.",
    )
    require(
        settings["image_skystatsDb"] == "17"
        or settings["image_skystatsDb"].startswith("sha256:"),
        "Use PostgreSQL 17 or its pinned digest. Major upgrades need a database migration.",
    )


def required(settings, catalog):
    names = {
        "adsb_location_latitude",
        "adsb_location_longitude",
        "adsb_location_altitude_meters",
        "adsb_ultrafeeder_uuid",
    }
    for name, feed in catalog["feeds"].items():
        if settings[name]:
            names.update(feed[5:])
    for key, app in catalog["apps"].items():
        if settings[key]:
            names.update(app["secrets"])
    if settings["radar1090"] and settings["radar1090Secure"]:
        names.add("adsb_radar1090_hmac")
    if settings["skyfeed"]:
        names.add("discord_token")
    if settings["skystats"]:
        names.add(DB_KEY)
    return names


def check_key(name, value, catalog):
    require(
        name in catalog["secrets"]
        and isinstance(value, str)
        and 0 < len(value) <= 2048
        and value == value.strip()
        and value.isprintable(),
        "Invalid credential. Use a single non-empty line.",
    )
    limits = {**LOCATION, "adsb_location_altitude_meters": (-500, 9000)}
    if name in limits:
        low, high = limits[name]
        require(
            valid_coordinate(value, (low, high)),
            f"Enter {catalog['secrets'][name]} between {low} and {high}.",
        )
    patterns = {
        "adsb_rv_name": r"[A-Za-z0-9@_. -]{1,96}",
        "adsb_rv_email": r"[A-Za-z0-9_.-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}",
        "adsb_radar1090_key": r"0x[0-9A-Fa-f]{16}",
        "adsb_radar1090_hmac": r"[A-Za-z0-9_.+/=-]{1,256}",
        "adsb_vrs_password": r"[A-Za-z0-9_.!@+-]{12,96}",
        "adsb_icecast_password": r"[A-Za-z0-9_.!@+-]{12,96}",
        "adsb_sdrx_password": r"[A-Za-z0-9]{8}",
        "adsb_jaero_password": r"[A-Za-z0-9]{8}",
    }
    if name in patterns:
        require(
            re.fullmatch(patterns[name], value),
            "Check " + catalog["secrets"][name] + ".",
        )
    if name in ("adsb_ultrafeeder_uuid", "adsb_piaware_feeder_id", "adsb_skydex_uuid"):
        require(
            re.fullmatch("[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}", value),
            "Expected a UUID for " + catalog["secrets"][name] + ".",
        )


def encrypted_keys(root):
    return set(
        re.findall(
            r"^([a-zA-Z_0-9]+): ENC\[AES256_GCM,",
            (root / SECRETS).read_text(),
            re.MULTILINE,
        )
    )


def sops(root, *args, data=None):
    require(shutil.which("sops"), "Install SOPS before editing keys.")
    process = subprocess.run(
        ["sops", *args],
        input=data,
        cwd=root,
        check=False,
        capture_output=True,
        timeout=20,
        env={
            "PATH": os.environ["PATH"],
            "SOPS_AGE_KEY_FILE": os.environ.get(
                "SOPS_AGE_KEY_FILE", str(Path.home() / ".config/sops/age/keys.txt")
            ),
            "HOME": str(Path.home()),
        },
    )
    require(
        process.returncode == 0,
        "SOPS could not verify this file. Restore the matching age key.",
    )
    return process.stdout


def decrypt(root, path=SECRETS):
    return json.loads(sops(root, "decrypt", "--output-type", "json", str(path)))


def key_ready(root):
    identity = Path(
        os.environ.get("SOPS_AGE_KEY_FILE", Path.home() / ".config/sops/age/keys.txt")
    )
    if not identity.is_file() or not shutil.which("sops"):
        return False
    try:
        decrypt(root)
        return True
    except (Invalid, ValueError):
        return False


def project_base(root):
    if (root / SYNC).is_file():
        base = (root / SYNC).read_text().strip()
        require(re.fullmatch("[a-f0-9]{64}", base))
        return base
    return read(root / PROFILE).get("parent", fingerprint(root))


def install(root, doc, ciphertext=None):
    # Roll both files back on a failed write, while holding the project lock.
    if ciphertext is None:
        atomic(root / PROFILE, doc)
        return
    old = (root / SECRETS).read_bytes()
    atomic(root / SECRETS, ciphertext)
    try:
        atomic(root / PROFILE, doc)
    except BaseException:
        atomic(root / SECRETS, old)
        raise


def update(root, original, settings, keys, *, live=False, rotate=False, undo=False):
    catalog = read(original / CATALOG)
    validate(settings, catalog)
    if settings["radarbox"] and not undo:
        require(
            normalize(read(original / PROFILE), catalog)["radarbox"],
            "RadarBox is a legacy integration. Use AirNav Radar for a new feed.",
        )
    require(type(keys) is dict)
    for k, v in keys.items():
        check_key(k, v, catalog)
    if DB_KEY in keys and DB_KEY in encrypted_keys(original):
        require(rotate, "Use the SkyStats rotation action for an existing database.")
    adsbfi = settings["api2sbs"] and settings["apiProvider"] == "ADSB.fi"
    if adsbfi:
        require(
            LOCATION.keys() <= encrypted_keys(root),
            "Save the station latitude and longitude before using ADSB.fi Open Data.",
        )
    parent = fingerprint(original) if live else project_base(original)
    ciphertext = None
    # Stage only ciphertext. New values enter SOPS through stdin.
    if keys:
        with tempfile.TemporaryDirectory(dir=root / "secrets") as tmp:
            candidate = Path(tmp) / SECRETS.name
            shutil.copyfile(root / SECRETS, candidate)
            for k, v in keys.items():
                sops(
                    root,
                    "set",
                    "--value-stdin",
                    str(candidate),
                    '["' + k + '"]',
                    data=json.dumps(v).encode(),
                )
            contents = decrypt(root, candidate)
            require(
                all(contents.get(k) == v for k, v in keys.items()),
                "Secret verification failed.",
            )
            if live:
                require(
                    all(contents.get(k) for k in required(settings, catalog)),
                    "Required credentials are missing.",
                )
            ciphertext = candidate.read_bytes()
    elif live:
        contents = decrypt(root)
        require(
            all(contents.get(k) for k in required(settings, catalog)),
            "Required credentials are missing.",
        )
    if adsbfi and (keys or live):
        for key in LOCATION:
            check_key(key, contents.get(key), catalog)
    install(root, {"version": 2, "parent": parent, "settings": settings}, ciphertext)


def export(root, base, ancestors=()):
    return {
        "version": 1,
        "base": base,
        "ancestors": list(ancestors),
        "revision": fingerprint(root),
        "profile": read(root / PROFILE),
        "encrypted": (root / SECRETS).read_text(),
    }


def import_bundle(root, bundle):
    current_revision = fingerprint(root)
    if bundle["version"] == 1 and bundle["revision"] == current_revision:
        require(
            bundle["profile"] == read(root / PROFILE)
            and bundle["encrypted"] == (root / SECRETS).read_text(),
            "Bundle checksum mismatch.",
        )
        atomic(root / SYNC, current_revision.encode())
        return
    ancestors = bundle.get("ancestors", [])
    require(
        type(ancestors) is list
        and all(re.fullmatch("[a-f0-9]{64}", x) for x in ancestors)
    )
    require(
        bundle["version"] == 1 and current_revision in [bundle["base"], *ancestors],
        "This export conflicts with your project. Reconcile changes before importing.",
    )
    doc = bundle["profile"]
    require(
        doc["version"] in (1, 2)
        and doc.keys() == {"version", "parent", "settings"}
        and re.fullmatch("[a-f0-9]{64}", doc["parent"])
    )
    cat = read(root / CATALOG)
    settings = normalize(doc, cat)
    # Keep the exact ciphertext so Nix and the station see the same revision.
    # Only accept our flat SOPS format and the existing age key envelopes.
    with tempfile.TemporaryDirectory() as tmp:
        temp = Path(tmp)
        for rel in (PROFILE, SECRETS):
            (temp / rel).parent.mkdir(parents=True, exist_ok=True)
        atomic(temp / PROFILE, doc)
        atomic(temp / SECRETS, bundle["encrypted"].encode())
        require(fingerprint(temp) == bundle["revision"], "Bundle checksum mismatch.")
        data = (temp / SECRETS).read_text()
        fields, sep, metadata = data.partition("\nsops:\n")
        require(sep and len(data) < 256000)
        for line in fields.splitlines():
            require(
                re.fullmatch(
                    r'[a-zA-Z_0-9]+: (?:ENC\[AES256_GCM,[^ \n]+\]|""|' + "''" + ")",
                    line,
                ),
                "Unexpected SOPS data.",
            )
        old = (root / SECRETS).read_text().partition("\nsops:\n")[2]

        def envelopes(text):
            return re.sub(
                r"^    (lastmodified|mac|version): [^\n]+$",
                r"    \1:",
                text,
                flags=re.MULTILINE,
            )

        require(
            envelopes(metadata) == envelopes(old),
            "Unexpected SOPS recipients or metadata.",
        )
        current = decrypt(root)
        contents = decrypt(root, temp / SECRETS)
        require(all(k in contents for k in current))
        for k, v in contents.items():
            if v != current.get(k):
                check_key(k, v, cat)
        require(
            all(k in encrypted_keys(temp) for k, v in contents.items() if v),
            "Found unencrypted entries.",
        )
        require(
            all(contents.get(k) for k in required(settings, cat)),
            "Missing credentials.",
        )
        install(root, doc, (temp / SECRETS).read_bytes())
        atomic(root / SYNC, bundle["revision"].encode())
