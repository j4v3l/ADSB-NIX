#!/usr/bin/env bash
# Build a source-only archive. Invoke from a clean public Git checkout.
set -euo pipefail

if [[ $# != 1 || ! "$1" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "Expected a version tag such as v1.2.3" >&2
  exit 2
fi
cd "$(git rev-parse --show-toplevel)"
git diff --quiet HEAD -- || { echo "Commit tracked changes before packaging." >&2; exit 1; }
python3 -B scripts/public_source.py --check
name="ADSB-NIX-$1"
mkdir -p dist/release
git archive --format=tar --prefix="$name/" HEAD | gzip -n >"dist/release/$name.tar.gz"
cd dist/release
sha256sum "$name.tar.gz" > SHA256SUMS
sha256sum --check SHA256SUMS
