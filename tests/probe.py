"""M0 cold connection, replay, R worker restart and database recovery."""
from contextlib import closing, contextmanager
import os
from pathlib import Path
import shutil
import socket
import sqlite3
import subprocess
import tempfile
import time
from urllib.request import urlopen

from codex_client import codex_client, reap


@contextmanager
def shiny_worker(script, env, port):
    command = ["Rscript", "--vanilla", script]
    if os.name == "nt":
        # Rscript on Windows can launch a child that outlives the wrapper and
        # retains the SQLite file. Start the worker itself so reap closes it.
        folder = Path(shutil.which("Rscript") or "Rscript").parent
        for binary in (folder / "Rterm.exe", folder / "x64" / "Rterm.exe"):
            if binary.is_file():
                command = [str(binary), "--vanilla", "--no-echo", "--file=" + script]
                break
    with subprocess.Popen(command, env={**os.environ, **env, "CULTR_PORT": str(port)},
                          stdout=subprocess.DEVNULL) as proc:
        try:
            for _ in range(200):
                if proc.poll() is not None:
                    raise RuntimeError("Shiny worker exited before accepting connections.")
                # No HTTP request and no browser session before Codex initializes.
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=.2):
                        break
                except OSError:
                    time.sleep(.05)
            else:
                raise TimeoutError("Shiny worker did not listen.")
            yield
        finally:
            reap(proc)


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def main():
    with tempfile.TemporaryDirectory() as tmp:
        path = str(Path(tmp) / "probe.sqlite")
        port = free_port()
        url = f"http://127.0.0.1:{port}"
        for run in range(2):
            with shiny_worker("tests/probe_app.R", {"CULTR_PROBE_DB": path}, port):
                with codex_client(url + "/mcp") as c:
                    assert c.discover() == {"list_probe", "preview_probe", "commit_probe"}
                    if run == 0:
                        assert c.call("list_probe")["rows"] == []
                        draft = c.call("preview_probe", value="Synthetic record")["draft"]
                        for _ in range(2):
                            c.call("commit_probe", draft=draft, request_id="test-1")
                    rows = c.call("list_probe")["rows"]
                    assert rows == [{"request_id": "test-1", "value": "Synthetic record"}], rows
                assert b"Synthetic record" in urlopen(url, timeout=10).read()
        with closing(sqlite3.connect(path)) as db:
            assert db.execute("SELECT COUNT(*) FROM probe").fetchone() == (1,)
        print("PASS: Codex discovery, cold read, preview, idempotent write, UI route and worker restart.")


if __name__ == "__main__":
    main()
