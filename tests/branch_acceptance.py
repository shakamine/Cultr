"""Exercise group branching through Shiny and Codex on a disposable local DB."""
from pathlib import Path
import subprocess
import tempfile

from acceptance import seed, preview, commit
from codex_client import codex_client
from probe import free_port, shiny_worker


def run():
    with tempfile.TemporaryDirectory() as tmp:
        port = free_port()
        base = f"http://127.0.0.1:{port}/"
        env = {"CULTR_DB": str(Path(tmp) / "m2.sqlite")}
        with shiny_worker("scripts/run.R", env, port):
            g = seed(base, {"passage": 3, "seed_live_per_unit": 500000})
            with codex_client(base+"mcp") as c:
                commit(c, preview(c,"register_vessel",dict(name="Example plate",unit="plate")), "plate-master")
            subprocess.run(["node","tests/browser.mjs",base,"branch"],check=True)
            with codex_client(base+"mcp") as c:
                rows = {r["label"]: r for r in c.call("list_cultures")["cultures"]}
                assert "G01" not in rows
                assert rows["G03"]["quantity"] == 2 and rows["G02"]["quantity"] == 1
                assert rows["Tracked dish"]["quantity"] == 1 and rows["Tracked dish"]["passage"] == 3
                assert rows["Tracked dish"]["last_scope"] == "representative"
                assert rows["Tracked dish"]["last_confluence_pct"] == 65
                child = rows["Child plates"]
                assert child["quantity_unit"] == "plate" and child["quantity"] == 3 and child["passage"] == 4
                history = c.call("get_culture_history",group_id=g)["events"]
                passage, = [e for e in history if e["kind"]=="passage"]
                assert passage["channel"]=="shiny"
                details = passage["details"]
                assert "consumed_ml" not in details["operation"]
                assert details["changes"]["allocations"][0]["ml_per_unit"] == 0.5
                assert details["changes"]["measurement"]["counts"]["live_cells"] == 6000000
                assert [d["label"] for d in details["children"]] == ["Child plates", "Extra plate"]
                assert details["changes"]["allocations"][1]["ml_per_unit"] == 0.5
                src = rows["G03"]
                last = c.call("get_culture_history", group_id=src["id"], order="desc")["events"][0]["occurred_at"]
                d = preview(c,"treat",dict(group_id=src["id"],occurred_at=last,treatment="Plasmid B"))
                result = commit(c,d,"treat-b")
                assert result == commit(c,d,"treat-b")
        with shiny_worker("scripts/run.R", env, port):
            with codex_client(base+"mcp") as c:
                rows = {r["label"]:r for r in c.call("list_cultures")["cultures"]}
                assert rows["Extra plate"]["quantity"]==1 and rows["G03"]["treatment"]=="Plasmid B"
                assert rows["G02"]["episode_id"]==rows["G03"]["episode_id"]!=rows["Child plates"]["episode_id"]
                assert rows["G02"]["last_observation_group_id"] == g
                assert rows["G02"]["last_confluence_pct"] == 60
        print("PASS: Shiny and Codex writes, receipt replay and durable lineage after restart.")


if __name__=="__main__":
    run()
