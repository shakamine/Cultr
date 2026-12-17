"""Exercise AI settings and search on a temporary demo with a loopback model."""
from contextlib import closing
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile

from codex_client import reap
from probe import free_port, shiny_worker


def exercise(env, *args):
    port = free_port()
    with shiny_worker("scripts/run.R", env, port), closing(sqlite3.connect(env["CULTR_DB"])) as db:
        # Any commit from the Shiny worker, including a draft, changes this value.
        version = db.execute("PRAGMA data_version").fetchone()
        subprocess.run(["node", "tests/ai_settings.mjs", f"http://127.0.0.1:{port}/", *args], check=True)
        assert db.execute("PRAGMA data_version").fetchone() == version, "AI changed the logbook."


def main():
    Path(".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cultr-ai-", dir=Path(".local").resolve()) as tmp:
        env = {"CULTR_DB": str(Path(tmp) / "test.sqlite"), "CULTR_TZ": "America/New_York",
               "CULTR_AI_CONFIG": "", "no_proxy": "127.0.0.1"}
        subprocess.run(["Rscript", "--vanilla", "scripts/demo.R", env["CULTR_DB"]], check=True)
        exercise(env)

        port = free_port()
        fixture = f"http://127.0.0.1:{port}"
        config = Path(tmp) / "connections.json"
        config.write_text(json.dumps({"connections": [
            dict(id=name, label=label, external=external, base_url=fixture + "/v1", key_env="CULTR_FIXTURE_KEY")
            for name, label, external in [("local", "Local fixture", False), ("cloud", "External fixture", True)]
        ]}), encoding="utf-8")
        env.update(CULTR_AI_CONFIG=str(config), CULTR_FIXTURE_KEY="synthetic-model-key")
        with subprocess.Popen([sys.executable, "tests/fixtures/ai_server.py", str(port)]) as server:
            try:
                exercise(env, fixture, env["CULTR_FIXTURE_KEY"])
            finally:
                reap(server)


if __name__ == "__main__":
    main()
