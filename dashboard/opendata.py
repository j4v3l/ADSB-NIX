"""One opt-in, station-centred ADSB.fi query per authenticated socket request."""

import json
import os
import sys
import time
from http.client import HTTPException, HTTPSConnection
from pathlib import Path

from station_profile import LOCATION, encrypted_keys, station_position
from telemetry import READ_ERRORS, radar_frame

STATION = Path("/etc/adsb-dashboard")
HOST = "opendata.adsb.fi"
# The largest scope preset is 400 km. Allow for rounding the query centre.
RADIUS_NM = 220
MAX_BYTES = 8 * 1024 * 1024


def query(position, version):
    # Send a roughly kilometre-resolution centre. Use the precise receiver fix
    # only for local projection. Never follow a redirect containing the query.
    path = (
        f"/api/{version}/lat/{position['lat']:.2f}/lon/{position['lon']:.2f}"
        f"/dist/{RADIUS_NM}"
    )
    client = HTTPSConnection(HOST, timeout=5)
    try:
        client.request(
            "GET",
            path,
            headers={
                "Accept": "application/json",
                "User-Agent": "ADSB-NIX/station-dashboard",
            },
        )
        response = client.getresponse()
        if response.status == 429:
            delay = response.getheader("Retry-After", "")
            return {
                "status": "limited",
                "retryAfter": max(60, int(delay))
                if delay.isdigit() and len(delay) < 7
                else 60,
            }
        if response.status in (400, 401, 403, 404):
            return {"status": "denied"}
        if response.status != 200:
            return {"status": "unavailable"}
        data = response.read(MAX_BYTES + 1)
        if len(data) > MAX_BYTES:
            return {"status": "unavailable"}
        # Only the per-aircraft message counters are useful for comparing
        # snapshots. No upstream coordinates, receiver IDs or RF diagnostics.
        frame = radar_frame(
            json.loads(data), position, time.time(), include_messages=True
        )
        if frame["status"] != "live":
            return {"status": "stale"}
        return {
            "status": "live",
            "time": frame["time"],
            "contacts": [c for c in frame["contacts"] if c["nm"] <= RADIUS_NM],
        }
    finally:
        client.close()


def request(body):
    if body.get("op") != "adsbfi" or body.get("version") not in ("v2", "v3"):
        return {"status": "denied"}
    if body.get("revision") != (STATION / "revision").read_text().strip():
        return {"status": "changed"}
    if not LOCATION.keys() <= encrypted_keys(STATION / "source"):
        return {"status": "missing"}
    position = station_position(Path(os.environ["CREDENTIALS_DIRECTORY"]))
    if position is None:
        return {"status": "missing"}
    return query(position, body["version"])


if __name__ == "__main__":
    try:
        result = request(json.loads(sys.stdin.buffer.readline(512)))
    except (*READ_ERRORS, HTTPException):
        # Network exceptions can contain the station position. Do not log them.
        result = {"status": "unavailable"}
    print(json.dumps(result, allow_nan=False, separators=(",", ":")))
