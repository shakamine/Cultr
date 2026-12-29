"""Use a disposable logbook for Ask Cultr form navigation and operator saves."""
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile

from codex_client import reap
from probe import free_port, shiny_worker


def exercise():
    Path(".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cultr-forms-", dir=Path(".local").resolve()) as tmp:
        db = str(Path(tmp) / "demo.sqlite")
        port = free_port()
        config = Path(tmp) / "connections.json"
        config.write_text(json.dumps({"connections": [dict(
            id="local", label="Loopback", external=False, base_url=f"http://127.0.0.1:{port}/v1"
        )]}), encoding="utf-8")
        env = dict(CULTR_DB=db, CULTR_AI_CONFIG=str(config), CULTR_TZ="America/New_York",
                   CULTR_AI_LOG_DIR="", no_proxy="127.0.0.1")
        for script, args in [("scripts/demo.R", [db]), ("tests/fixtures/ai_records.R", [])]:
            subprocess.run(["Rscript", "--vanilla", script, *args], check=True, env={**os.environ, **env})
        with subprocess.Popen([sys.executable, "tests/fixtures/ai_server.py", str(port)]) as server:
            try:
                app = free_port()
                with shiny_worker("scripts/run.R", env, app), closing(sqlite3.connect(db)) as check:
                    version = check.execute("PRAGMA data_version").fetchone()
                    url = f"http://127.0.0.1:{app}/"
                    cases = sys.argv[1:]
                    if not cases:
                        subprocess.run(["node", "tests/ai_records.mjs", url], check=True)
                        assert check.execute("PRAGMA data_version").fetchone() == version
                        subprocess.run(["node", "tests/ai_records.mjs", url, "save"], check=True)
                        saved = check.execute("""SELECT i.kind, e.kind FROM plan_items i
                            JOIN events e ON e.id=i.event_id JOIN culture_groups g ON g.id=i.group_id
                            WHERE g.label='H13' AND i.status='completed'""").fetchall()
                        assert saved == [("feed", "feed")], saved
                        status = check.execute("""SELECT i.kind, i.status FROM plan_items i
                            JOIN culture_groups g ON g.id=i.group_id WHERE g.label='T25'
                            ORDER BY i.kind""").fetchall()
                        assert status == [("observe", "pending"), ("treat", "pending")], status
                        print("PASS: only Feed was linked. Treat and its observation remained unlinked.")
                    start, = check.execute("SELECT max(rowid) FROM events").fetchone()
                    subprocess.run(["node", "tests/ai_drafts.mjs", url, *cases], check=True)
                    saved = check.execute("""SELECT g.label,e.kind,e.note FROM events e
                        JOIN culture_groups g ON g.id=e.group_id WHERE e.rowid>?""", (start,)).fetchall()
                    expected = dict(note=[("H11","note","Operator approved")],
                                    quick=[("H11","observe",None), ("H13","observe",None), ("H13","feed",None)],
                                    passage=[("T22","passage",None), ("T24","passage",None)],
                                    edit=[("H11","correct",None)] * 2)
                    assert sorted(saved) == sorted(row for case in cases or expected for row in expected[case]), saved
                    if not cases or "passage" in cases:
                        children = check.execute("""SELECT p.label, c.label, c.quantity FROM plan_items i
                            JOIN group_relations r ON r.event_id=i.event_id
                            JOIN culture_groups p ON p.id=r.parent_id
                            JOIN culture_groups c ON c.id=r.child_id
                            WHERE i.kind='passage' AND i.status='completed' AND p.label IN ('T22','T24')
                            ORDER BY p.label, c.label""").fetchall()
                        assert children == [("T22","X01",2), ("T24","X02",3), ("T24","X03",2)], children
                    print("PASS: exact group and event counts after previews, cancellations and saves.")
            finally:
                reap(server)


if __name__ == "__main__":
    exercise()
