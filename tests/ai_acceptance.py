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
        endpoint = dict(base_url=fixture + "/v1", key_env="CULTR_FIXTURE_KEY")
        config.write_text(json.dumps({"connections": [
            dict(id="local", label="Local fixture", external=False, **endpoint, allowed_models=["slow", "busy", "fast"]),
            dict(id="cloud", label="External fixture", external=True, **endpoint)
        ]}), encoding="utf-8")
        logs = Path(tmp) / "server-logs"
        logs.mkdir()
        env.update(CULTR_AI_CONFIG=str(config), CULTR_FIXTURE_KEY="synthetic-model-key",
                   CULTR_AI_LOG_DIR=str(logs), CULTR_AI_LOG_DAYS="30")
        with subprocess.Popen([sys.executable, "tests/fixtures/ai_server.py", str(port)]) as server:
            try:
                exercise(env, fixture, env["CULTR_FIXTURE_KEY"])
                lines = [line for path in logs.glob("cultr-ask-*.jsonl")
                         for line in path.read_text(encoding="utf-8").split("\n") if line]
                assert all(env["CULTR_FIXTURE_KEY"] not in line and fixture not in line
                           and "Synthetic provider error" not in line and "DEMO-1" not in line
                           and "Reply with OK." not in line and "unsent-form-value" not in line
                           and "private-form-note" not in line and "private-operator" not in line for line in lines)
                entries = [json.loads(line) for line in lines]
                assert any(e["question"] == "Private question" and e["answer"] == "Private reply"
                           and e["chat_id"] for e in entries)
                latest = next(e for e in entries if e["question"] == "When was H11 last observed?")
                assert latest["model"] == "good" and "65%" in latest["answer"]
                assert latest["fallback"] and "switches" not in latest
                assert latest["elapsed_ms"] >= 0 and len(latest["requests"]) == 2
                for request in latest["requests"]:
                    assert request["effort"] == "high" and request["elapsed_ms"] >= 0
                    assert request["usage"] == {"prompt_tokens": 21, "completion_tokens": 11,
                                                "total_tokens": 32, "reasoning_tokens": 4}
                switch, = next(e["switches"] for e in entries if e.get("switches"))
                assert switch["from"] == "busy" and switch["to"] == "good" and "rate limit" in switch["reason"]
                search, = latest["searches"]
                assert search["model"] == "good" and search["tool"] == "list_cultures" and search["count"] == 1
                assert latest["cultr_version"] and search["round"] == 1
                assert search["chars"] > 0 and search["remaining_chars"] == 24000 - search["chars"]
                assert "fields" in search["arguments"] and "content" not in search
                help_entry = next(e for e in entries if e["question"] == "How do I rename a group?")
                lookup, = help_entry["searches"]
                assert lookup["tool"] == "get_cultr_help" and lookup["arguments"] == {"topic": "Regroup"}
                assert "Earlier names stay reserved" not in json.dumps(help_entry)
                assert not any(e["question"] == "Reply with OK." for e in entries)
                print("PASS: server-only conversation logs and search arguments, independent of browser history.")
            finally:
                reap(server)


if __name__ == "__main__":
    main()
