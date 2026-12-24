"""Bounded, read-only GPSD watch for the station's private GPS stream."""

import json
import math
import operator
import os
import re
import select
import socket
import time
from datetime import datetime
from functools import reduce
from pathlib import Path

FIX_SECONDS = 10
SKY_SECONDS = 15
SYSTEMS = ("GPS", "SBAS", "Galileo", "BeiDou", "IMES", "QZSS", "GLONASS", "NavIC")
WATCH = b'?WATCH={"enable":true,"json":true,"nmea":true};\n'


def number(value, low=0, high=100000):
    if type(value) in (int, float) and low <= value <= high and math.isfinite(value):
        return value
    return None


def descriptor(path):
    try:
        return path.read_text(encoding="ascii").strip()[:80]
    except (OSError, UnicodeError):
        return ""


def usb_receiver(root=Path("/sys/bus/usb/devices")):
    """Match the u-blox udev rule without opening a serial port or reading serials."""
    for dev in sorted(root.glob("[0-9]*-*")):
        if ":" in dev.name or descriptor(dev / "idVendor") != "1546":
            continue
        product = descriptor(dev / "idProduct")
        if not re.fullmatch("[0-9a-f]{4}", product):
            continue
        tty = next(dev.glob("*/tty/tty*"), None)
        return {
            "name": descriptor(dev / "product") or "u-blox USB GPS",
            "usbId": "1546:" + product,
            "port": dev.name,
            "path": "/dev/" + tty.name if tty else None,
        }
    return None


def sky_view(report):
    # Several signals can describe one satellite. Use the strongest signal
    # and count a satellite once if any of its signals contributed to the fix.
    sats = {}
    signals = report.get("satellites")
    for row in signals[:256] if isinstance(signals, list) else []:
        if not isinstance(row, dict):
            continue
        system = row.get("gnssid")
        known = type(system) is int and 0 <= system < len(SYSTEMS)
        ident = row.get("svid") if known and row.get("svid") else row.get("PRN")
        if type(ident) is not int or not 1 <= ident <= 999:
            continue
        name = SYSTEMS[system] if known else "PRN"
        signal = number(row.get("ss"), 0, 100)
        key = (name, ident)
        sat = sats.setdefault(key, {"system": name, "id": ident, "used": False})
        sat["used"] |= row.get("used") is True
        if "signal" not in sat or (signal or 0) > (sat["signal"] or 0):
            sat.update(
                az=number(row.get("az"), 0, 360),
                el=number(row.get("el"), 0, 90),
                signal=signal,
            )
    visible = len(sats) if sats else number(report.get("nSat"), 0, 256)
    used = (
        sum(s["used"] for s in sats.values())
        if sats
        else number(report.get("uSat"), 0, 256)
    )
    return {
        "visible": visible,
        "used": used,
        "satellites": sorted(
            sats.values(), key=lambda s: (not s["used"], -(s["signal"] or 0))
        ),
        **{k: number(report.get(k), 0.01, 999) for k in ("hdop", "pdop", "vdop")},
    }


def fix_time(value):
    if isinstance(value, str) and len(value) <= 40:
        try:
            stamp = datetime.fromisoformat(value)
            if stamp.tzinfo is not None:
                return stamp.timestamp()
        except (ValueError, OverflowError, OSError):
            pass
    return None


# While acquiring ephemerides a u-blox 7 can see signals before it knows
# their azimuth/elevation. GPSD omits SKY in that case. Read only GSV from
# the mixed watch, and only use it before a fix. TPV is the sole fix source.
TALKERS = {
    b"GP": 0,
    b"GL": 6,
    b"GA": 2,
    b"GB": 3,
    b"BD": 3,
    b"GQ": 5,
    b"GI": 7,
    b"GN": None,
}


def sky_fragment(device, line, now):
    if len(line) > 128 or line[3:7] != b"GSV," or line[1:3] not in TALKERS:
        return
    body, _, checksum = line[1:].strip().partition(b"*")
    if checksum.upper() != b"%02X" % reduce(operator.xor, body, 0):
        return
    fields = body.split(b",")
    if len(fields) < 4 or not all(v.isdigit() for v in fields[1:4]):
        return
    total, part, count = map(int, fields[1:4])
    if not 1 <= part <= total <= 9 or count > total * 4:
        return
    talker = line[1:3]
    pending = device.setdefault("pending", {})
    if part == 1:
        pending[talker] = (now, 1, total, count, [])
    if talker not in pending:
        return
    start, expected, pages, visible, rows = pending.pop(talker)
    if now - start > 2 or (part, total, count) != (expected, pages, visible):
        return
    for i in range(4, len(fields) - 3, 4):
        ident, el, az, ss = [int(v) if v.isdigit() else None for v in fields[i : i + 4]]
        if ident:
            rows.append(
                {"gnssid": TALKERS[talker], "PRN": ident, "el": el, "az": az, "ss": ss}
            )
    if part < total:
        pending[talker] = (start, expected + 1, pages, visible, rows)
    elif len(rows) == count:
        device.setdefault("signals", {})[talker] = (now, rows)


class Receiver:
    def __init__(self):
        self.devices = {}

    def ingest_line(self, line, now):
        if line.startswith(b"{"):
            try:
                self.ingest(json.loads(line), now)
            except (ValueError, RecursionError):
                pass
        elif line.startswith(b"$") and len(self.devices) == 1:
            # Raw NMEA has no device name. Never assign it across receivers.
            sky_fragment(next(iter(self.devices.values())), line, now)

    def ingest(self, data, now):
        if not isinstance(data, dict):
            return
        kind = data.get("class")
        if kind == "DEVICES" and isinstance(data.get("devices"), list):
            self.devices.clear()
            for device in data["devices"][:16]:
                if isinstance(device, dict):
                    self.ingest({**device, "class": "DEVICE"}, now)
            return
        if kind not in ("DEVICE", "SKY", "TPV"):
            return
        path = data.get("path" if kind == "DEVICE" else "device", "")
        if not isinstance(path, str) or len(path) > 256:
            return
        if path not in self.devices and len(self.devices) >= 16:
            return
        dev = self.devices.setdefault(path, {})
        if kind == "DEVICE":
            if data.get("activated") in (0, "0", ""):
                self.devices.pop(path)
                return
            driver = data.get("driver")
            if isinstance(driver, str) and re.fullmatch(r"[\w +/.-]{1,40}", driver):
                dev["driver"] = driver
            dev["baud"] = number(data.get("bps"), 1, 4000000)
        elif kind == "SKY":
            # GGA, GSA and GSV each generate a SKY, often in that order and
            # again without satellites at the end of the same GNSS epoch.
            # A DOP-only update must neither erase nor prolong the sky plot.
            values = sky_view(data)
            sky = dev.setdefault("sky", {})
            for key, value in values.items():
                if value is None or (value == [] and values["visible"] != 0):
                    continue
                sky[key] = (now, value)
            if values["visible"] == 0:
                sky["used"] = (now, 0)
        else:
            # Some receivers send several partial TPV reports per epoch.
            previous = dev.get("tpv", {})
            if (
                data.get("time")
                and data["time"] == previous.get("time")
                and data.get("mode") == previous.get("mode")
            ):
                data = {**previous, **data}
            dev.update(tpv=data, received=now)

    def snapshot(self, now, utc, connected, usb):
        frame = {
            "time": round(utc * 1000),
            "connected": connected,
            "status": "waiting" if connected else "offline" if usb else "absent",
            "device": usb,
            "position": None,
            "sky": None,
        }
        if not connected or not self.devices:
            return frame
        # Never combine a SKY from one device with a TPV from another.
        path = max(
            self.devices,
            key=lambda p: (p == "/dev/gps0", self.devices[p].get("received", -1)),
        )
        dev = self.devices[path]
        local = re.fullmatch(r"/dev/(?:gps|tty(?:ACM|USB|AMA|S))[0-9]+", path)
        hardware = usb if usb and path in ("/dev/gps0", usb["path"]) else None
        frame["device"] = {
            **(hardware or {"name": "GPSD receiver", "path": path if local else None}),
            "driver": dev.get("driver"),
            "baud": dev.get("baud"),
        }
        fresh = {
            key: value
            for key, (at, value) in dev.get("sky", {}).items()
            if now - at <= SKY_SECONDS
        }
        if fresh:
            frame["sky"] = {**sky_view({}), **fresh}
            if fresh.get("used") == 0:
                frame["sky"]["satellites"] = [
                    {**sat, "used": False} for sat in frame["sky"]["satellites"]
                ]
        if "tpv" not in dev:
            return frame
        tpv = dev["tpv"]
        age = max(0, now - dev["received"])
        frame["age"] = round(age, 1)
        if age > FIX_SECONDS:
            return {**frame, "status": "stale"}
        mode = tpv.get("mode")
        if mode not in (2, 3):
            if len(self.devices) == 1 and "visible" not in fresh:
                groups = [
                    rows
                    for at, rows in dev.get("signals", {}).values()
                    if now - at <= SKY_SECONDS
                ]
                if groups:
                    visible = sky_view(
                        {
                            "satellites": [sat for group in groups for sat in group],
                            "nSat": 0,
                            "uSat": 0,
                        }
                    )
                    frame["sky"] = {**visible, **fresh, "used": 0}
            return {**frame, "status": "searching"}
        lat, lon = number(tpv.get("lat"), -90, 90), number(tpv.get("lon"), -180, 180)
        stamp = fix_time(tpv.get("time"))
        if lat is None or lon is None or tpv.get("status", 1) not in (1, 2, 3, 4, 6, 9):
            return {**frame, "status": "invalid"}
        if stamp is None or not -5 <= utc - stamp <= FIX_SECONDS:
            return {**frame, "status": "clock"}
        frame.update(
            status="3d" if mode == 3 else "2d",
            fixTime=round(stamp * 1000),
            age=round(max(age, utc - stamp), 1),
            horizontal=number(tpv.get("eph")),
            vertical=number(tpv.get("epv")) if mode == 3 else None,
            speed=number(tpv.get("speed"), 0, 2000),
            track=number(tpv.get("track"), 0, 360),
            position={
                "lat": lat,
                "lon": lon,
                # Station altitude is above mean sea level, never ellipsoid height.
                "altitude": number(tpv.get("altMSL"), -500, 9000)
                if mode == 3
                else None,
            },
        )
        return frame


def watch(port):
    """Reconnect on hotplug. Emit a heartbeat even when GPSD has gone quiet."""
    while True:
        receiver = Receiver()
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=1) as sock:
                sock.sendall(WATCH)
                buffer = b""
                tick = time.monotonic() + 0.4
                while True:
                    if select.select([sock], [], [], max(0, tick - time.monotonic()))[
                        0
                    ]:
                        chunk = sock.recv(65536)
                        if not chunk or len(buffer) + len(chunk) > 131072:
                            break
                        *lines, buffer = (buffer + chunk).split(b"\n")
                        for line in lines:
                            receiver.ingest_line(line, time.monotonic())
                    if time.monotonic() >= tick:
                        yield receiver.snapshot(
                            time.monotonic(), time.time(), True, usb_receiver()
                        )
                        tick = time.monotonic() + 1
        except OSError:
            pass
        yield receiver.snapshot(time.monotonic(), time.time(), False, usb_receiver())
        time.sleep(2)


if __name__ == "__main__":
    try:
        for frame in watch(int(os.environ.get("ADSB_GPSD_PORT", "2947"))):
            print(json.dumps(frame, separators=(",", ":"), allow_nan=False), flush=True)
    except (BrokenPipeError, ConnectionResetError):
        os._exit(0)
