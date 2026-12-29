"""Exercise the public MCP endpoint with a disposable database and no model."""
from contextlib import contextmanager
import json
import sqlite3
from pathlib import Path
import tempfile
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from probe import free_port, shiny_worker


@contextmanager
def worker(db, access):
    port = free_port()
    env = dict(CULTR_DB=str(db), CULTR_TZ="America/New_York", CULTR_AI_CONFIG="",
               CULTR_MCP_ACCESS=access)
    with shiny_worker("scripts/run.R", env, port):
        yield f"http://127.0.0.1:{port}"


def rpc(url, method, **params):
    body = json.dumps(dict(jsonrpc="2.0", id=1, method=method, params=params)).encode()
    req = Request(url + "/mcp", data=body, headers={"Content-Type": "application/json",
                  "Accept": "application/json, text/event-stream"})
    with urlopen(req, timeout=15) as response:
        return json.load(response)


def call(url, name, **args):
    result = rpc(url, "tools/call", name=name, arguments=args)["result"]
    assert not result["isError"], result
    return result["structuredContent"]


def access_modes(db):
    with worker(db, "off") as url:
        assert urlopen(url, timeout=15).status == 200
        for method in ["tools/list", "tools/call"]:
            try:
                rpc(url, method, name="commit_operation", arguments={})
            except HTTPError as e:
                assert e.code == 404
            else:
                raise AssertionError("MCP endpoint is enabled")
    with worker(db, "read") as url:
        tools = {t["name"] for t in rpc(url, "tools/list")["result"]["tools"]}
        assert tools == {"list_cultures", "get_reference_data", "get_culture_history",
                         "get_review_snapshot", "search_records"}
        assert call(url, "search_records", domain="plans")["total_records"] == 0
        for name in ["preview_operation", "preview_plan_changes", "commit_operation"]:
            assert rpc(url, "tools/call", name=name, arguments={})["error"]["code"] == -32602
    with worker(db, "full") as url:
        assert tools | {"preview_plan_changes", "preview_operation", "commit_operation",
                        "get_operation_result"} == {t["name"] for t in rpc(url, "tools/list")["result"]["tools"]}
    print("PASS: off, read and full access including direct calls to hidden tools.")


def replay(db):
    with worker(db, "full") as url:
        setup = dict(action="create", kind="register_group", day="2027-01-04",
                     destinations=[dict(planned_key="new")])
        visit = dict(action="create", kind="observe", planned_key="new", day="2027-01-05")
        draft = call(url, "preview_plan_changes", changes=[setup, visit])
        assert draft["total"] == 2 and call(url, "search_records", domain="plans")["total_records"] == 0
        args = dict(request_id="test-uncertain", draft_id=draft["draft_id"])
    with worker(db, "full") as url:
        call(url, "commit_operation", **args)  # Discard the response.
    with worker(db, "full") as url:
        lookup = call(url, "get_operation_result", request_id=args["request_id"])
        receipt = call(url, "commit_operation", **args)
        assert lookup["status"] == "committed" and lookup["result"]["created"] == receipt["created"]
        assert call(url, "search_records", domain="plans")["total_records"] == 2
        anchor, follow = receipt["created"]["ids"]
        move = dict(action="edit", item_id=anchor, day="2027-01-06")
        result = rpc(url, "tools/call", name="preview_plan_changes", arguments=dict(changes=[move]))
        conflict = result["result"]["structuredContent"]
        assert conflict["code"] == "CONFLICT" and conflict["details"]["conflicts"][0]["id"] == follow
    con = sqlite3.connect(db)
    try:
        assert con.execute("SELECT count(*) FROM operation_results").fetchone() == (1,)
        assert con.execute("SELECT count(*) FROM plan_history").fetchone() == (2,)
        assert not con.execute("PRAGMA foreign_key_check").fetchall()
    finally:
        con.close()
    print("PASS: browser-free preview, restart, lost response, retry and conflict details.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        db = Path(folder) / "test.sqlite"
        access_modes(db)
        replay(db)
