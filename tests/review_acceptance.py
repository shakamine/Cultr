"""Read a paged review and commit changes through the same local Codex MCP client."""
from contextlib import closing, contextmanager
from pathlib import Path
import sqlite3
import tempfile

from acceptance import FIX, commit, preview, seed
from codex_client import codex_client
from probe import free_port, shiny_worker


@contextmanager
def unchanged(db):
    # A separate connection detects any worker commit, including a new draft.
    before = db.execute("PRAGMA data_version").fetchone()
    yield
    assert db.execute("PRAGMA data_version").fetchone() == before


def exercise(c, db, group):
    tool = "get_review_snapshot"
    request = dict(group_ids=[group], fields=dict(notes=False, operator=True, storage=True))
    with unchanged(db):
        match, = c.call("list_cultures", fields=["label"])["cultures"]
        assert match == {"label": FIX["group"]["label"]}
        search = dict(domain="events", search="visual", group_id=group,
                      day_from="2026-12-03", day_to="2026-12-03", fields=["kind", "confluence_pct"])
        hits = c.call("search_records", **search)
        assert hits["total_records"] == 1 and hits["records"] == [{"kind": "observe", "confluence_pct": 60}]
        result = c.call(tool, **request, summary_only=True)
        summary = result["summary"]
        assert "records" not in result and "records" not in summary
        assert summary["group_count"] == 1 and summary["groups"][0]["id"] == group
        assert summary["count"] == 2 and len(summary["dates"]) == 2
        assert {r["kind"]: r["count"] for r in summary["breakdown"]} == {"register_group": 1, "observe": 1}
        page = dict(**request, snapshot_id=result["snapshot_id"], limit=1)
        first = c.call(tool, **page)
        assert first["snapshot_id"] == page["snapshot_id"] and first["has_more"] and first["next_offset"] == 1
        assert first["selection"]["scope"] == "current" and first["time_zone"] == "America/New_York"

    # An unrelated group crosses midnight in UTC and ends between page requests.
    source, = first["groups"]
    fields = dict(label="G02", quantity=1, passage=4, started_at="2026-12-03T01:00:00Z",
                  cell_line_id=source["cell_line_id"], vessel_id=source["vessel_id"])
    other = commit(c, preview(c, "register_group", fields), "review-other")["entity_id"]
    end = dict(group_id=other, quantity=1, occurred_at=FIX["feed"]["occurred_at"])
    commit(c, preview(c, "end", end), "review-end")
    with unchanged(db):
        match, = c.call("list_cultures", status="all", search="G0", cell_line=FIX["cell_line"]["name"],
                        clone=FIX["cell_line"]["clone"], passage_min=4, passage_max=4,
                        started_from="2026-12-02", started_to="2026-12-02", limit=1)["cultures"]
        assert match["id"] == other and match["status"] == "ended"
        last = c.call(tool, **page, offset=first["next_offset"])
        assert last["snapshot_id"] == page["snapshot_id"] and not last["has_more"] and last["next_offset"] is None
        records = first["records"] + last["records"]
        assert records == c.call(tool, **request)["records"]
        assert all("note" not in row and row["quantity_unit"] == "dish" for row in records)
        registration, = [row for row in records if row["kind"] == "register_group"]
        assert registration["performed_by"] == "Fixture" and registration["location"] == FIX["group"]["location"]
        observation, = [row for row in records if row["kind"] == "observe"]
        assert observation["confluence_pct"] == 60

    # Correct an included value without changing the number of visible records.
    edit = dict(group_id=group, event_id=observation["id"], field="confluence_pct", replacement_pct=65)
    commit(c, preview(c, "correct", edit), "review-correct")
    with unchanged(db):
        try:
            c.call(tool, **page, offset=first["next_offset"])
        except ValueError as exc:
            assert exc.args[0]["code"] == "CONFLICT"
        else:
            raise AssertionError("Accepted a page from a stale review.")
        fresh = c.call(tool, **request)
        assert fresh["snapshot_id"] != page["snapshot_id"] and len(fresh["records"]) == 2
        updated, = [row for row in fresh["records"] if row["id"] == observation["id"]]
        assert updated["confluence_pct"] == 65
        assert c.call("search_records", **search)["records"] == [{"kind": "observe", "confluence_pct": 65}]


def run():
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "review.sqlite"
        port = free_port()
        base = f"http://127.0.0.1:{port}/"
        env = {"CULTR_DB": str(path), "CULTR_TZ": "America/New_York"}
        with shiny_worker("scripts/run.R", env, port):
            group = seed(base, dict(passage=3, note="Private note", performed_by="Fixture"))
            with codex_client(base + "mcp") as c, closing(sqlite3.connect(path)) as db:
                exercise(c, db, group)
    print("PASS: Codex discovery, filtered search, read-only review pages and conflicts after correction.")


if __name__ == "__main__":
    run()
