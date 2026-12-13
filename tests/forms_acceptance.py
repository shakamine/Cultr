"""Check responsive Shiny forms and their committed records through the Codex client."""
import argparse
from math import isclose
import os
from pathlib import Path
import subprocess
import tempfile

from acceptance import commit, preview, seed
from codex_client import codex_client
from operational_acceptance import shared_site
from probe import free_port, shiny_worker


def exercise(base):
    source = seed(base)
    with codex_client(base + "mcp") as client:
        for unit in ("plate", "flask"):
            fixture = preview(client, "register_vessel", dict(name="Example " + unit, unit=unit))
            commit(client, fixture, "form-" + unit)
    subprocess.run(["node", "tests/browser.mjs", base, "forms"], check=True)
    with codex_client(base + "mcp") as client:
        groups = {row["label"]: row for row in client.call("list_cultures")["cultures"]}
        assert groups["G01"]["quantity"] == 4
        events = client.call("get_culture_history", group_id=source)["events"]
        passage, = [e for e in events if e["kind"] == "passage"]
        assert passage["occurred_at"] == "2026-12-10T15:15:00Z"
        changes = passage["details"]["changes"]
        assert passage["details"]["operation"]["consumed_ml"] == 0.0125
        assert changes["measurement"]["input"]["consumed_ml"] == 0.0125
        assert isclose(changes["allocated_ml"], 0.7)
        assert isclose(changes["available_ml"], 4.2875)
        allocations = changes["allocations"]
        assert [(a["mode"], a["unit"], a["quantity"], a["dose"]) for a in allocations] == [
            ("live_cells", "plate", 2, 120000), ("ratio", "dish", 1, 10)]
        ended = [r for r in client.call("list_cultures",status="ended")["cultures"] if r["label"]=="Second dish"]
        assert len(ended) == 2 and len({r["id"] for r in ended}) == 2
        recorded = groups["From concentration"]
        assert recorded["last_confluence_pct"] == 55
        history = client.call("get_culture_history", group_id=recorded["id"])
        measured, = [e for e in history["events"] if e["kind"]=="passage"]
        assert measured["details"]["changes"]["allocations"][0]["ml_per_unit"] == 0.5
        assert measured["details"]["changes"]["measurement"]["counts"]["live_cells"] is None
        parent = client.call("get_culture_history",group_id=history["parents"][0]["id"])
        uncounted, = [e for e in parent["events"] if e["kind"]=="passage" and e["group_id"]==parent["parents"][0]["id"]]
        target, = uncounted["details"]["changes"]["allocations"]
        assert target["live_basis"] == "target" and target["ml_per_unit"] is None
        assert isclose(target["live_per_cm2"],500000 / 55)
        later, = [e for e in events if e["kind"] == "seed_more"]
        assert later["details"]["suspension_id"] == passage["details"]["suspension_id"]
        assert later["details"]["children"][0]["group_id"] == groups["Later dish"]["id"]
        thawed = groups["External thaw"]
        assert thawed["quantity"] == 3 and thawed["passage"] is None
        history = client.call("get_culture_history", group_id=thawed["id"])
        event, = history["events"]
        assert not history["parents"] and event["channel"] == "shiny"
        origin = event["details"]["changes"]
        assert (origin["source_type"], origin["source"], origin["vials_used"]) == ("external", "Incoming lot A", 2)

        ref = client.call("get_reference_data")
        draft = preview(client, "thaw", dict(
            cell_line_id=ref["cell_lines"][0]["id"], vessel_id=ref["vessels"][0]["id"],
            external_source="Incoming lot B", label="External MCP thaw", occurred_at="2026-12-10T16:15:00Z",
            vials=1, quantity=2, passage=4))
        saved = commit(client, draft, "external-via-codex")
        assert commit(client, draft, "external-via-codex") == saved
        record, = client.call("get_culture_history", group_id=saved["entity_id"])["events"]
        assert record["channel"] == "mcp" and record["details"]["changes"]["passage"] == 4
        assert not client.call("get_reference_data")["frozen_stocks"]
    print("PASS: Codex verified revised destinations, target-only and concentration-only seeding, same-label ancestry, confluence and external thaws.", flush=True)


def local():
    with tempfile.TemporaryDirectory() as tmp:
        port = free_port()
        base = f"http://127.0.0.1:{port}/"
        env = {"CULTR_DB": str(Path(tmp) / "forms.sqlite"), "CULTR_TZ": "America/New_York"}
        with shiny_worker("scripts/run.R", env, port):
            exercise(base)
        for mode in ("edits", "inventory", "collections", "split-sort", "lineage", "grid", "compare", "export", "help",
                     "plans", "plan-links", "plan-shift", "plan-templates", "plan-print", "plan-amounts"):
            env["CULTR_DB"] = str(Path(tmp) / f"{mode}.sqlite")
            with shiny_worker("scripts/run.R", env, port):
                seed(base)
                subprocess.run(["node", "tests/browser.mjs", base, mode], check=True, env={**os.environ, **env})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--shared-server", metavar="SSH_ALIAS", help="Use a temporary copy of the deployed app.")
    args = parser.parse_args()
    if args.shared_server:
        with shared_site(args.shared_server) as (url, _):
            exercise(url)
    else:
        local()
