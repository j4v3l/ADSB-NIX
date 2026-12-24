"""Authenticated loopback assistant with a bounded inference queue."""
from __future__ import annotations

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import threading
import time

from assistant_core import fallback, intent, messages, public_response, refusal, station_contract, validate_response
from assistant_sources import Sources, fetch


class Busy(Exception):
    pass


class Assistant:
    def __init__(self, sources=None, model=None, ollama=None):
        self.sources = sources or Sources()
        self.model = model or os.environ.get("ADSB_ASSISTANT_MODEL", "qwen3:0.6b")
        self.ollama = ollama or os.environ.get("ADSB_ASSISTANT_OLLAMA_URL", "http://127.0.0.1:11434/api/chat")
        self.model_digest = os.environ.get("ADSB_ASSISTANT_MODEL_DIGEST", "")
        self.executor = ThreadPoolExecutor(max_workers=1)
        self.slots = threading.BoundedSemaphore(4)
        self.metrics = Counter()
        self.lock = threading.Lock()

    def increment(self, name):
        with self.lock:
            self.metrics[name] += 1

    def _answer(self, question, scope, deadline):
        if time.monotonic() >= deadline:
            raise TimeoutError("request expired in queue")
        kind = intent(question, scope)
        if kind in {"restricted", "unsupported"}:
            context = refusal(kind, time.time())
        elif kind == "station":
            context = station_contract(self.sources.window())
        else:
            context = self.sources.flights(question, deadline)
        result = fallback(context)
        if kind not in {"restricted", "unsupported"} and context["classification"] != "unavailable":
            try:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("request expired")
                if self.model_digest:
                    tags = json.loads(fetch(self.ollama.rsplit("/api/", 1)[0] + "/api/tags", min(2, remaining)))
                    if not any(m.get("name") == self.model and m.get("digest") == self.model_digest for m in tags.get("models", [])):
                        self.increment("digest_mismatch")
                        raise ValueError("model digest mismatch")
                payload = {"model": self.model, "messages": messages(question, context), "stream": False,
                           "think": False, "format": "json", "options": {"temperature": 0, "num_ctx": 2048, "num_predict": 512}}
                body = json.loads(fetch(self.ollama, min(60, remaining), payload))
                candidate = json.loads(body["message"]["content"])
                if not validate_response(candidate, context):
                    self.increment("invalid_output")
                    raise ValueError("ungrounded output")
                result = candidate
                self.increment("model_answers")
            except (OSError, ValueError, KeyError, TypeError):
                self.increment("fallbacks")
        self.increment("answers")
        return public_response(result, context)

    def ask(self, question, scope, timeout=90):
        if scope not in {"flights", "station"} or not isinstance(question, str) or not 1 <= len(question.strip()) <= 1000:
            raise ValueError("question must be 1-1000 characters; scope must be flights or station")
        if not self.slots.acquire(blocking=False):
            self.increment("busy")
            raise Busy()
        deadline = time.monotonic() + timeout
        future = self.executor.submit(self._answer, question.strip(), scope, deadline)
        future.add_done_callback(lambda _: self.slots.release())
        try:
            return future.result(timeout=timeout)
        except FutureTimeout:
            future.cancel()
            self.increment("timeouts")
            raise TimeoutError("assistant deadline exceeded") from None


def handler(assistant, token):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass  # Do not persist Discord questions, credentials, or payloads.

        def send(self, code, body):
            data = json.dumps(body, allow_nan=False).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def do_GET(self):
            if self.path == "/healthz":
                self.send(200, {"ok": True})
            elif self.path == "/metrics":
                with assistant.lock:
                    counts = dict(assistant.metrics)
                body = "".join(f"# TYPE adsb_assistant_{key}_total counter\nadsb_assistant_{key}_total {value}\n" for key, value in sorted(counts.items())).encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/plain; version=0.0.4")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            else:
                self.send(404, {"error": "not found"})

        def do_POST(self):
            self.connection.settimeout(5)
            if self.path != "/v1/ask":
                self.send(404, {"error": "not found"})
                return
            authorization = self.headers.get("Authorization", "")
            if not hmac.compare_digest(authorization.encode(), ("Bearer " + token).encode()):
                self.send(401, {"error": "unauthorized"})
                return
            try:
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= 8192:
                    raise ValueError("body must be 1-8192 bytes")
                data = json.loads(self.rfile.read(size))
                if not isinstance(data, dict) or set(data) != {"question", "scope"}:
                    raise ValueError("expected question and scope")
                result = assistant.ask(data["question"], data["scope"])
                self.send(200, result)
            except (ValueError, TypeError, UnicodeError):
                self.send(400, {"error": "invalid request"})
            except Busy:
                self.send(429, {"error": "assistant busy; try again shortly"})
            except (TimeoutError, OSError):
                self.send(504, {"error": "assistant request timed out"})
    return Handler


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=11435)
    parser.add_argument("--token-file", default=os.environ.get("ADSB_ASSISTANT_TOKEN_FILE"))
    args = parser.parse_args()
    if not args.token_file:
        parser.error("--token-file is required")
    token = Path(args.token_file).read_text().strip()
    if len(token) < 32 or len(token) > 256 or not token.isascii() or any(c.isspace() for c in token):
        parser.error("token must contain 32-256 non-whitespace ASCII characters")
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler(Assistant(), token))
    server.daemon_threads = True
    server.serve_forever()


if __name__ == "__main__":
    main()
