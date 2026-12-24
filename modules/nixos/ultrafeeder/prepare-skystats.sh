#!/usr/bin/env bash
# First SDR-E start only. Work in the existing PostgreSQL 17 cluster so role
# and password rotations are shared while migrations and statistics stay separate.
set -euo pipefail
umask 077
container=$1
user=$2
primary=$3
alternate=$4
directory=$5
db() { docker exec -i "$container" "$@"; }

# The image starts a temporary, socket-only server during initialization.
# Wait until the permanent listener is up before probing or copying databases.
for attempt in {1..60}; do
  if db pg_isready -q -h 127.0.0.1 -U "$user" -d "$primary"; then
    break
  fi
  if [ "$attempt" = 60 ]; then
    echo "SkyStats PostgreSQL did not become ready" >&2
    exit 1
  fi
  sleep 1
done

exists=$(db psql -XqAt -v ON_ERROR_STOP=1 -U "$user" -d postgres -v "target=$alternate" <<'SQL'
SELECT count(*) FROM pg_database WHERE datname = :'target';
SQL
)
if [ "$exists" = 1 ]; then
  exit 0
fi

# Fail before allowing the alternate image to start on an empty/partial copy.
# createdb uses a server-side template, leaving the source database untouched.
backup=$(mktemp "$directory/.before-sdre.XXXXXXXX")
trap 'rm -f "$backup"' EXIT
db pg_dump -Fc -U "$user" -d "$primary" > "$backup"
db pg_restore --list < "$backup" > /dev/null
mv -f "$backup" "$directory/before-sdre.dump"
db createdb -U "$user" -T "$primary" -- "$alternate"
