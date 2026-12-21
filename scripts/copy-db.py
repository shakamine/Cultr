"""Create a consistent Cultr SQLite backup or restore one to a new database."""
import argparse
import os
from pathlib import Path
import sqlite3
import tempfile
from contextlib import closing


def checked_copy(source, destination):
    source = source.resolve(strict=True)
    destination = destination.absolute()
    if any(os.path.lexists(str(destination) + ext) for ext in ("", "-wal", "-shm", "-journal")):
        raise ValueError("Choose a new destination without an existing database or journal.")
    # Stage privately on the destination filesystem. A hard link publishes the
    # verified image atomically and fails if another caller already created it.
    with tempfile.TemporaryDirectory(dir=destination.parent) as stage:
        image = Path(stage) / "snapshot.sqlite"
        image.touch(mode=0o600)
        with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as src:
            with closing(sqlite3.connect(image)) as dst:
                src.backup(dst)
                if dst.execute("PRAGMA journal_mode=DELETE").fetchone()[0] != "delete":
                    raise ValueError("Could not finalize a standalone snapshot.")
                app = dst.execute("PRAGMA application_id").fetchone()[0]
                version = dst.execute("PRAGMA user_version").fetchone()[0]
                if app == 0x43554C54 and version == 2:
                    raise ValueError("Run scripts/upgrade-db.R in Cultr 6 on a standalone Cultr 5 backup first.")
                if app != 0x43554C54 or version != 3:
                    raise ValueError("Unsupported Cultr database format.")
                if not dst.execute("SELECT version FROM change_state WHERE singleton=1").fetchone():
                    raise ValueError("Missing Cultr change counter.")
                if dst.execute("PRAGMA integrity_check").fetchall() != [("ok",)] or dst.execute("PRAGMA foreign_key_check").fetchone():
                    raise ValueError("Snapshot failed its SQLite integrity checks.")
        os.link(image, destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["backup", "restore"])
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    try:
        checked_copy(args.source, args.destination)
    except (OSError, ValueError, sqlite3.Error) as exc:
        parser.exit(1, f"{args.mode.capitalize()} failed: {exc}\n")
    print(f"{args.mode.capitalize()} verified at {args.destination}")
