"""Issue a short-lived first-admin code on the trusted console only."""

import os
import secrets
import sqlite3
import sys
from pathlib import Path


def pair(directory: Path):
    os.umask(0o077)
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    database = directory / "accounts.sqlite"
    if database.exists():
        with sqlite3.connect(f"file:{database}?mode=ro", uri=True) as db:
            if db.execute("SELECT 1 FROM users LIMIT 1").fetchone():
                return
    code = secrets.token_urlsafe(20)
    path = directory / "pair"
    path.unlink(missing_ok=True)
    with path.open("x") as f:
        f.write(code)
    print("One-time administrator code (valid for 15 minutes):", code, flush=True)


if __name__ == "__main__":
    pair(Path(sys.argv[1]))
