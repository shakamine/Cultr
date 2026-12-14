"""Manage one synthetic app under a Shiny Server user route."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path.home() / ".local/share/cultr"
APPS = Path.home() / "ShinyApps"


def setup():
    live = (APPS / "cultr").resolve(strict=True)
    state = Path(tempfile.mkdtemp(prefix="cultr-m4-", dir=ROOT))
    site = state / "site"
    link = APPS / state.name
    try:
        site.mkdir()
        (state / "data").mkdir()
        # Keep the deployed library, release and origin. Change only the database.
        wrapper = (live / "app.R").read_text()
        source_db = json.dumps(str(ROOT / "live/data/cultures.sqlite"))
        if wrapper.count(source_db) != 1:
            raise RuntimeError("Cannot identify the deployed DB setting.")
        (site / "app.R").write_text(wrapper.replace(source_db, json.dumps(str(state / "data/cultures.sqlite"))))
        shutil.copyfile(live / ".Rprofile", site / ".Rprofile")
        (site / "src").symlink_to((live / "src").resolve(strict=True))
        demo = Path("docs/demo/demo.sqlite")
        (site / demo.parent).mkdir(parents=True)
        shutil.copyfile(live / demo, site / demo)
        link.symlink_to(site)
    except BaseException:
        shutil.rmtree(state)
        raise
    print(state.name)


def withdraw(state):
    site = state / "site"
    link = APPS / state.name
    if link.is_symlink() and link.readlink() == site:
        link.unlink()
    elif os.path.lexists(link):
        raise RuntimeError("Unexpected app link. Check the rehearsal directory.")
    # Existing sessions can outlive removal of the route. Wait for the Linux
    # workers to exit before moving DB files, including their WAL and SHM.
    deadline = time.monotonic() + 120
    while True:
        busy = False
        for proc in Path("/proc").glob("[0-9]*"):
            try:
                if proc.stat().st_uid != os.getuid() or (proc / "comm").read_text().strip() != "R":
                    continue
                paths = [proc / "cwd", *list((proc / "fd").iterdir())]
                for path in paths:
                    try:
                        busy |= path.readlink().is_relative_to(state)
                    except (FileNotFoundError, ProcessLookupError):
                        continue
            except FileNotFoundError:
                continue
        if not busy:
            return
        if time.monotonic() >= deadline:
            raise RuntimeError("Rehearsal worker still active. Close its clients and retry.")
        time.sleep(1)


def main(action, token):
    if not re.fullmatch(r"cultr-m4-[a-z0-9_]{8}", token):
        raise ValueError("Invalid rehearsal identifier.")
    state = ROOT / token
    if state.is_symlink() or not (state / "site/app.R").is_file():
        raise ValueError("Missing rehearsal directory.")
    db = state / "data/cultures.sqlite"
    snapshot = state / "snapshot.sqlite"
    copy = (state / "site/src").resolve(strict=True).parent / "scripts/copy-db.py"
    if action == "backup":
        subprocess.run(["python3", copy, "backup", db, snapshot], check=True)
    elif action == "recover":
        (state / "recovered").mkdir()
        subprocess.run(["python3", copy, "restore", snapshot, state / "recovered/cultures.sqlite"], check=True)
        withdraw(state)
        db.parent.rename(state / "before-recovery")
        (state / "recovered").rename(db.parent)
        (state / "site/restart.txt").touch()
        (APPS / token).symlink_to(state / "site")
    elif action == "cleanup":
        withdraw(state)
        shutil.rmtree(state)
    else:
        raise ValueError("Unknown rehearsal action.")


if __name__ == "__main__":
    os.umask(0o077)
    if sys.argv[1:] == ["setup"]:
        setup()
    else:
        main(*sys.argv[1:])
