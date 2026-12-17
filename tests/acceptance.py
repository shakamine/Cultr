"""Exercise the actual Codex client and Shiny browser with a dedicated test DB."""
import argparse
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from codex_client import codex_client, reap
from probe import free_port, shiny_worker

TOOLS = {"list_cultures", "search_records", "get_reference_data", "get_culture_history", "get_review_snapshot",
         "preview_operation", "commit_operation", "get_operation_result"}
FIX = json.loads(Path("tests/fixtures/culture.json").read_text())


def preview(client, kind, fields):
    return client.call("preview_operation", operation=dict(kind=kind, **fields))


def commit(client, draft, key):
    return client.call("commit_operation", draft_id=draft["draft_id"], request_id=key)


def check_boundary(base):
    msg = json.dumps(dict(jsonrpc="2.0", id=1, method="ping")).encode()
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    checks = [
        ("/mcp", {"Origin": "https://untrusted.invalid"}, msg, 403),
        ("/mcp", {"Host": "untrusted.invalid"}, msg, (403, 404)),
        ("/", {"Origin": "null"}, None, 403),
        ("/session-ticket", {}, b"", 403),
        ("/session-ticket", {"Origin": "https://untrusted.invalid"}, b"", 403),
        ("/session-ticket", {}, None, 405),
        ("/mcp", {}, None, 405),
        ("/mcp", {"MCP-Protocol-Version": "invalid"}, msg, 400),
        ("/mcp", {"Content-Type": "text/plain"}, msg, 415),
        ("/mcp", {}, b"a" * 65537, 413),
    ]
    for route, extra, body, expected in checks:
        req = Request(base.rstrip("/") + route, data=body, headers={**headers, **extra})
        try:
            urlopen(req, timeout=15)
        except HTTPError as err:
            assert err.code in (expected if isinstance(expected, tuple) else (expected,)), (route, extra, err.code, expected)
            assert "Access-Control-Allow-Origin" not in err.headers
        else:
            raise AssertionError("Unexpected success: " + str(extra))
    print("PASS: Host, Origin, media type, protocol, request size and method boundaries.")


def seed(base, group_fields=None):
    with codex_client(base + "mcp") as c:
        assert c.discover() == TOOLS
        assert c.call("list_cultures")["cultures"] == [], "Use a fresh acceptance database."
        ids = {}
        for master, field in [("cell_line", "cell_line_id"), ("vessel", "vessel_id")]:
            saved = commit(c, preview(c, "register_" + master, FIX[master]), "fixture-" + master)
            ids[field] = saved["entity_id"]
        group = commit(c, preview(c, "register_group", {**FIX["group"], **(group_fields or {}), **ids}), "fixture-group")
        group_id = group["entity_id"]
        draft = preview(c, "observe", {**FIX["observation"], "group_id": group_id})
        result = commit(c, draft, "fixture-observe")
        assert commit(c, draft, "fixture-observe") == result
        assert c.call("get_operation_result", request_id="fixture-observe")["result"]["event_id"] == result["event_id"]
        group = c.call("list_cultures")["cultures"][0]
        assert group["quantity"] == 5 and group["revision"] == 2
        return group_id


def verify(base, full):
    with codex_client(base + "mcp") as c:
        assert c.discover() == TOOLS
        rows = c.call("list_cultures")["cultures"]
        g = next(row for row in rows if row["label"] == "G01")
        assert g["quantity"] == 5 and g["last_confluence_pct"] == 60
        events = c.call("get_culture_history", group_id=g["id"])["events"]
        obs, = [e for e in events if e["kind"] == "observe"]
        assert obs["scope"] == "representative" and obs["sampled_quantity"] == 1 and obs["channel"] == "mcp"
        assert c.call("get_operation_result", request_id="fixture-observe")["status"] == "committed"
        if full:
            ui, = [r for r in rows if r["label"] == "UI group"]
            assert ui["quantity"] == 5 and ui["medium"] == "Browser feed"
            history = c.call("get_culture_history", group_id=ui["id"])["events"]
            other, = [e for e in history if e["kind"] == "observe"]
            assert {k: other[k] for k in ("scope", "confluence_pct", "sampled_quantity", "target_quantity")} == {
                k: obs[k] for k in ("scope", "confluence_pct", "sampled_quantity", "target_quantity")}
            assert other["channel"] == "shiny" and len(history) == 3
    print("PASS: Codex discovery, five dishes, one representative observation, history and durable receipt.")


def live_browser(base, group_id):
    with subprocess.Popen(["node", "tests/browser.mjs", base, "live"], stdout=subprocess.PIPE, text=True) as ui:
        try:
            assert ui.stdout.readline().strip() == "READY", "Browser did not display the fixture."
            with codex_client(base + "mcp") as c:
                fields = {**FIX["feed"], "group_id": group_id, "medium": "External feed fixture"}
                commit(c, preview(c, "feed", fields), "fixture-feed")
            print(ui.stdout.read().strip())
            assert ui.wait(timeout=10) == 0
        finally:
            reap(ui)


def run():
    p = argparse.ArgumentParser()
    p.add_argument("--test-url", help="Dedicated Shiny Server acceptance app. Path must end in /acceptance/.")
    p.add_argument("--phase", choices=["seed", "verify"], default="seed")
    a = p.parse_args()
    if a.test_url:
        if not a.test_url.endswith("/acceptance/"):
            p.error("Use a dedicated /acceptance/ URL.")
        if a.phase == "seed":
            group = seed(a.test_url)
            check_boundary(a.test_url)
            live_browser(a.test_url, group)
        verify(a.test_url, full=True)
        if a.phase == "verify":
            subprocess.run(["node", "tests/browser.mjs", a.test_url, "verify"], check=True)
        return
    with tempfile.TemporaryDirectory() as tmp:
        path = str(Path(tmp) / "acceptance.sqlite")
        port = free_port()
        base = f"http://127.0.0.1:{port}/"
        env = {"CULTR_DB": path}
        with shiny_worker("scripts/run.R", env, port):
            group = seed(base)
            check_boundary(base)
            live_browser(base, group)
        with shiny_worker("scripts/run.R", env, port):
            verify(base, full=True)
            subprocess.run(["node", "tests/browser.mjs", base, "verify"], check=True)
        with closing(sqlite3.connect(path)) as db:
            assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
            assert db.execute("SELECT COUNT(*) FROM observations").fetchone() == (2,)
            assert db.execute("SELECT COUNT(*) FROM episodes").fetchone() == (2,)
            assert db.execute("SELECT COUNT(*) FROM events").fetchone() == (6,)
        print("PASS: new R process and browser, exact SQLite counts and integrity check.")


if __name__ == "__main__":
    run()
