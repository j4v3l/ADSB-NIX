"""Stream one station identity over verified SSH, refusing to replace a target key."""

import argparse
import os
import shlex
import stat
import subprocess
from pathlib import Path

# No key material in argv, the system temporary directory or shell expansion.
# A hard link publishes the complete file without a check-then-write race.
INSTALL = """
set -eu
umask 077
dest=$1
dir=$(dirname -- "$dest")
mkdir -p -- "$dir"
if [ -L "$dir" ] || [ "$(stat -c %u:%a -- "$dir")" != "$(id -u):700" ]; then
    echo 'The target directory must be private, owned by the installer and mode 0700.' >&2
    exit 1
fi
tmp=$(mktemp "$dir/.age.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
cat > "$tmp"
test "$(wc -c < "$tmp")" = "$2" || { echo 'Incomplete transfer.' >&2; exit 1; }
ln -T -- "$tmp" "$dest" || { echo 'Cannot install key. Existing keys are never overwritten.' >&2; exit 1; }
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", help="Verified SSH host with root or sudo access")
    parser.add_argument("identity", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    if (
        not args.target
        or args.target.startswith("-")
        or any(c.isspace() for c in args.target)
    ):
        parser.error("Specify an SSH destination, for example operator@receiver.")
    dest = args.destination
    if not dest.is_absolute() or ".." in dest.parts or dest.parent == Path("/"):
        parser.error("Use an absolute path in a private directory on the receiver.")
    if not args.identity.is_file():
        parser.error("Specify the local age identity for this station.")
    with args.identity.open("rb") as key:
        mode = os.fstat(key.fileno()).st_mode
        if not stat.S_ISREG(mode) or mode & 0o077:
            parser.error("Restrict the local identity to its owner (chmod 600).")
        data = key.read()
    lines = [line for line in data.splitlines() if line and not line.startswith(b"#")]
    if (
        len(lines) != 1
        or subprocess.run(
            ["age-keygen", "-y"], input=data, capture_output=True, check=False
        ).returncode
    ):
        parser.error("Select a file containing exactly one age identity.")
    command = ["sh", "-c", INSTALL, "install-host-key", str(dest), str(len(data))]
    if not args.target.startswith("root@"):
        command = ["sudo", "-n", *command]
    result = subprocess.run(
        [
            "ssh",
            "-T",
            "-o",
            "StrictHostKeyChecking=yes",
            "--",
            args.target,
            shlex.join(command),
        ],
        input=data,
        check=False,
    )
    raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
