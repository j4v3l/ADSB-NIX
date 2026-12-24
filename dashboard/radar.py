"""One read-only stream of relative tracks, shared by the dashboard while visible."""

import json
import os
import signal
import time
from concurrent.futures import ThreadPoolExecutor

from telemetry import READ_ERRORS, counters, radar_frame, readsb_json, resources


def read(name):
    try:
        return readsb_json(name, os.getenv("ADSB_READSB_DIR"), fast=True)
    except READ_ERRORS:
        return {}


def diagnostics():
    # A slow web/metrics endpoint must never hold up the readsb API.
    return read("receiver"), read("stats")


def stream():
    period = max(0.1, min(1, float(os.getenv("ADSB_FRAME_SECONDS", "1"))))
    previous = None
    monitor_host = bool(os.getenv("ADSB_RECEIVER_UNIT"))
    receiver, stats = {}, {}
    # Host counters are sampled in parallel on NixOS only. The local project
    # editor never reports the editing workstation as the target host.
    system = {}
    with ThreadPoolExecutor(max_workers=2) as pool:
        pending = pool.submit(diagnostics)
        sampling = pool.submit(resources) if monitor_host else None
        next_check = time.monotonic() + 2
        while True:
            aircraft = read("aircraft")
            if pending:
                try:
                    receiver, stats = pending.result(
                        timeout=0.08 if previous is None else 0
                    )
                    pending = None
                except TimeoutError:
                    pass
            if sampling and sampling.done():
                system = sampling.result()
                sampling = None
            if not pending and time.monotonic() >= next_check:
                if not sampling and monitor_host:
                    sampling = pool.submit(resources)
                pending = pool.submit(diagnostics)
                next_check = time.monotonic() + 2
            now = time.time()
            try:
                frame = radar_frame(aircraft, receiver, now)
            except READ_ERRORS:
                frame = {"status": "unavailable"}
            delay = 1
            if frame["status"] == "live":
                stamp = frame["time"]
                # Aim just after each readsb tick. A busy decoder can still be
                # publishing then. Retry once promptly and back off if frozen.
                until_tick = stamp / 1000 + period - now
                if stamp == previous:
                    time.sleep(0.02 if until_tick > -0.025 else 0.15)
                    continue
                delay = max(0.01, min(period, until_tick + 0.01))
                previous = stamp
                frame["metrics"].update(counters(stats, now))
            else:
                previous = None
            if system:
                frame["resources"] = system
            print(json.dumps(frame, separators=(",", ":"), allow_nan=False), flush=True)
            time.sleep(delay)


if __name__ == "__main__":
    # The last tab has closed when the socket goes away.
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    stream()
