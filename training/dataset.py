#!/usr/bin/env python3
"""Collect allowlisted telemetry, curate synthetic examples, and split by group/day."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import random
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ml"))
from assistant_core import contract, fact, fallback, messages, refusal, station_contract, validate_response
from assistant_sources import Sources, enrichment_facts


def write_jsonl(path, rows):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    with temporary.open("w") as stream:
        for row in rows:
            stream.write(json.dumps(row, allow_nan=False, separators=(",", ":")) + "\n")
    temporary.replace(path)


def read_jsonl(path):
    with Path(path).open() as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def example(identifier, group, question, context, source="synthetic", timestamp=None):
    target = fallback(context)
    return {"id": identifier, "group": group, "source": source, "timestamp": timestamp,
            "reviewed_by": None, "question": question, "context": context,
            "messages": messages(question, context) + [{"role": "assistant", "content": json.dumps(target, separators=(",", ":"))}]}


def seed(count=600):
    rng = random.Random(42)
    questions = ["Summarize visible flights.", "What route does this aircraft have?", "Check receiver health.",
                 "Explain the gain calibration.", "What is the GPS source?", "Write a recipe for cake.",
                 "Any visible flights?", "Diagnose the station in public.", "Is receiver health known?", "Is the gain controller healthy?"]
    for index in range(count):
        now = 1700000000 + index * 60
        group = f"scenario-{index // 10:04d}"
        variant = index % 10
        question = questions[variant]
        if variant in (0, 1):
            # Fictional identifiers and routes. Never use upstream database records.
            aircraft = f"TEST{index // 10:03d}"
            facts = [fact("flights.count", "synthetic", now, f"The receiver currently sees {rng.randint(1 if variant else 0, 75)} aircraft.")]
            missing = []
            if variant == 1:
                payload = {"response": {"aircraft": {"registration": "TEST-ONLY", "type": "Synthetic aircraft"},
                           "flightroute": {"callsign": aircraft, "origin": {"icao_code": "AAAA"}, "destination": {"icao_code": "BBBB"}}}}
                extra, missing = enrichment_facts(payload, "ABCDEF", aircraft, now, source="synthetic")
                facts.extend(extra)
            else:
                missing = ["route.TEST"]
            context = contract(facts, "flights", missing, now)
        elif variant in (2, 3, 4):
            window = {"timestamp": now, "features": {"messages_per_second": rng.randint(1, 500), "strong_ratio": round(rng.random() * 0.1, 3),
                      "gain_db": rng.choice([14.4, 22.9, 28.0]), "rf_score": rng.choice([0.0, 0.2, 0.8]),
                      "calibration_phase": "initial_calibration" if variant == 3 else "stable", "gps_source": rng.choice(["gps", "fallback"])},
                      "missing_data": ["uat"] if index % 7 == 0 else []}
            context = station_contract(window)
        elif variant == 5:
            context = refusal("unsupported", now)
        elif variant == 6:
            context = contract([fact("flights.unavailable", "synthetic", now, "Live aircraft data is unavailable or stale.")], "unavailable", ["readsb"], now)
        elif variant == 7:
            context = refusal("restricted", now)
        else:
            context = station_contract({"timestamp": now, "features": {} if variant == 8 else {"calibration_phase": "error"},
                                        "missing_data": ["readsb", "autogain_gps"] if variant == 8 else ["uat"]})
        yield example(f"seed-{index:05d}", group, question, context)


def verify_example(row):
    if row.get("source") not in {"synthetic", "telemetry"}:
        raise ValueError("only synthetic fixtures and allowlisted telemetry may enter training")
    if not row.get("group") or not row.get("id"):
        raise ValueError("example requires id and group")
    expected_messages = messages(row["question"], row["context"])
    if row["messages"][:2] != expected_messages or len(row["messages"]) != 3:
        raise ValueError("unexpected training messages")
    target = json.loads(row["messages"][2]["content"])
    if not validate_response(target, row["context"]):
        raise ValueError("unverified training target")
    if row["source"] == "synthetic" and any(f["source"] == "adsbdb" for f in row["context"]["facts"]):
        raise ValueError("real ADSBDB responses are forbidden in synthetic examples")
    if row["source"] == "telemetry" and any(f["source"] not in {"deterministic", "receiver_metrics", "autogain", "service_health"} for f in row["context"]["facts"]):
        raise ValueError("telemetry examples may only contain station features")


def split(rows):
    if any(not row.get("reviewed_by") for row in rows):
        raise ValueError("review all examples before preparing the training dataset")
    groups = {}
    for row in rows:
        verify_example(row)
        groups.setdefault(row["group"], []).append(row)
    if len({row["id"] for row in rows}) != len(rows):
        raise ValueError("duplicate example ids")
    for records in groups.values():
        if len({r["source"] for r in records}) != 1:
            raise ValueError("group mixes telemetry and synthetic examples")
    # Sort complete telemetry days chronologically; synthetic groups use a stable hash.
    telemetry = sorted((g for g, records in groups.items() if records[0]["source"] == "telemetry"),
                       key=lambda g: min(r["timestamp"] for r in groups[g]))
    synthetic = sorted((g for g, records in groups.items() if records[0]["source"] == "synthetic"),
                       key=lambda g: hashlib.sha256(g.encode()).hexdigest())
    result = {"train": [], "validation": [], "test": []}
    for ordered in (telemetry, synthetic):
        if not ordered:
            continue
        if len(ordered) < 10:
            raise ValueError("at least ten independent groups/days per source are required")
        train_end, validation_end = int(len(ordered) * 0.8), int(len(ordered) * 0.9)
        for index, group in enumerate(ordered):
            part = "train" if index < train_end else "validation" if index < validation_end else "test"
            result[part].extend(groups[group])
    return result


def collect(directory):
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    window = Sources().window()
    window["label"] = station_contract(window)["classification"]
    day = datetime.fromtimestamp(window["timestamp"], timezone.utc).strftime("%Y-%m-%d")
    target = directory / (day + ".jsonl")
    with target.open("a") as stream:
        stream.write(json.dumps(window, allow_nan=False, separators=(",", ":")) + "\n")
    cutoff = time.time() - 90 * 86400
    for old in directory.glob("????-??-??.jsonl"):
        if old.stat().st_mtime < cutoff:
            old.unlink()


def main():
    parser = argparse.ArgumentParser()
    subs = parser.add_subparsers(dest="command", required=True)
    seed_parser = subs.add_parser("seed")
    seed_parser.add_argument("--output", required=True)
    seed_parser.add_argument("--count", type=int, default=600)
    collector = subs.add_parser("collect")
    collector.add_argument("--directory", required=True)
    review = subs.add_parser("review")
    review.add_argument("--input", required=True)
    review.add_argument("--output", required=True)
    review.add_argument("--reviewer", required=True, help="Records your attestation that you inspected these examples")
    prepare = subs.add_parser("prepare")
    prepare.add_argument("--input", required=True)
    prepare.add_argument("--output", required=True)
    telemetry = subs.add_parser("telemetry")
    telemetry.add_argument("--directory", required=True)
    telemetry.add_argument("--output", required=True)
    args = parser.parse_args()
    if args.command == "collect":
        collect(args.directory)
    elif args.command == "seed":
        write_jsonl(args.output, seed(args.count))
    elif args.command == "telemetry":
        rows = []
        for path in sorted(Path(args.directory).glob("????-??-??.jsonl")):
            for index, window in enumerate(read_jsonl(path)):
                rows.append(example(f"{path.stem}-{index}", "day-" + path.stem, "Check receiver health.", station_contract(window), "telemetry", window["timestamp"]))
        write_jsonl(args.output, rows)
    elif args.command == "review":
        rows = list(read_jsonl(args.input))
        for row in rows:
            verify_example(row)
            row["reviewed_by"] = args.reviewer
        write_jsonl(args.output, rows)
    else:
        rows = list(read_jsonl(args.input))
        for name, records in split(rows).items():
            write_jsonl(Path(args.output) / (name + ".jsonl"), records)
        print(json.dumps({"examples": len(rows), "sha256": hashlib.sha256(Path(args.input).read_bytes()).hexdigest()}))


if __name__ == "__main__":
    main()
