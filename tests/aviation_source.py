"""Synthetic inputs for the isolated aviation integration test."""

import json
import socketserver
import threading
import time

# A standard Mode S CPR example pair near 52°N, 4°E.
FRAMES = (
    bytes.fromhex("8D40621D58C382D690C8AC2863A7"),
    bytes.fromhex("8D40621D58C386435CC412692AD6"),
)


def beast(count):
    timestamp = (count * 12_000_000).to_bytes(6, "big")
    body = timestamp + b"\x80" + FRAMES[count % 2]
    return b"\x1a3" + body.replace(b"\x1a", b"\x1a\x1a")


def acars(count):
    message = {
        "timestamp": time.time(),
        "station_id": "test",
        "channel": 0,
        "freq": 131.55,
        "level": -28,
        "error": 0,
        "mode": "2",
        "label": "H1",
        "tail": ".A12345",
        "flight": "AB1234",
        "block_id": "9",
        "ack": "!",
        "msgno": "M01A",
        "text": f"STATION LOCAL CHECK {count}",
    }
    return (json.dumps(message) + "\n").encode()


class Source(socketserver.BaseRequestHandler):
    def handle(self):
        packet = beast if self.server.server_address[1] == 30005 else acars
        count = 0
        while True:
            try:
                self.request.sendall(packet(count))
            except ConnectionError:
                return
            count += 1
            time.sleep(1)


if __name__ == "__main__":
    with (
        socketserver.ThreadingTCPServer(("", 30005), Source) as adsb,
        socketserver.ThreadingTCPServer(("", 15550), Source) as messages,
    ):
        threading.Thread(target=adsb.serve_forever, daemon=True).start()
        messages.serve_forever()
