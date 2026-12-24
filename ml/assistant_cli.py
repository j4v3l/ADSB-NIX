"""Explicit assistant CLI; the legacy adsb-ai-query contract is unchanged."""
import argparse
import json
import os
from pathlib import Path
from assistant_sources import fetch


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("question", nargs="+")
    parser.add_argument("--scope", choices=["flights", "station"], default="flights")
    parser.add_argument("--url", default="http://127.0.0.1:11435")
    parser.add_argument("--token-file", default=os.environ.get("ADSB_ASSISTANT_TOKEN_FILE", "/var/lib/adsb-assistant/token"))
    args = parser.parse_args()
    try:
        token = Path(args.token_file).read_text().strip()
        response = fetch(args.url + "/v1/ask", 92, {"question": " ".join(args.question), "scope": args.scope}, {"Authorization": "Bearer " + token})
        print(json.dumps(json.loads(response), indent=2))
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Assistant query failed: {type(exc).__name__}. Check the service and credential access.\n")


if __name__ == "__main__":
    main()
