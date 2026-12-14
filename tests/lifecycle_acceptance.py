"""Run the M3 workflow in Chrome and Codex, then use a separate restored database."""
from pathlib import Path
import subprocess
import sys
import tempfile

from acceptance import seed, preview, commit
from codex_client import codex_client, reap
from probe import free_port, shiny_worker


def run():
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "working.sqlite"
        backup = Path(tmp) / "backup.sqlite"
        restored = Path(tmp) / "restored.sqlite"
        port = free_port()
        base = f"http://127.0.0.1:{port}/"
        with shiny_worker("scripts/run.R", {"CULTR_DB": str(path)}, port):
            source = seed(base, {"passage": 3})
            with subprocess.Popen(["node", "tests/browser.mjs", base, "lifecycle"], stdout=subprocess.PIPE, text=True) as browser:
                try:
                    assert browser.stdout.readline().strip() == "STOCK READY"
                    with codex_client(base + "mcp") as client:
                        masters = client.call("get_reference_data")
                        stock, = masters["frozen_stocks"]
                        fields = dict(stock_id=stock["id"], occurred_at=stock["frozen_at"], vials=1,
                                      label="MCP thaw", vessel_id=masters["vessels"][0]["id"], quantity=1)
                        draft = preview(client, "thaw", fields)
                        thaw = commit(client, draft, "partial-thaw")
                        assert thaw == commit(client, draft, "partial-thaw")
                    print(browser.stdout.read().strip())
                    assert browser.wait(timeout=10) == 0
                finally:
                    reap(browser)
            subprocess.run([sys.executable,"scripts/copy-db.py","backup",path,backup],check=True)
        subprocess.run([sys.executable,"scripts/copy-db.py","restore",backup,restored],check=True)
        with shiny_worker("scripts/run.R", {"CULTR_DB": str(restored)}, port):
            with codex_client(base + "mcp") as c:
                stock, = c.call("get_reference_data")["frozen_stocks"]
                assert stock["remaining_vials"] == 2 and stock["source_group_id"] == source
                ended, = c.call("list_cultures",status="ended")["cultures"]
                assert ended["label"] == "Browser thaw" and ended["quantity"] == 0
                history = c.call("get_culture_history",group_id=ended["id"])
                assert history["parents"][0]["id"] == source
                assert history["parents"][0]["relation"] == "thaw"
                by_kind = {e["kind"]: e for e in history["events"]}
                assert by_kind["harvest_cells"]["details"]["changes"]["quantity_after"] == 1
                assert by_kind["harvest_supernatant"]["details"]["changes"]["quantity_after"] == 2
                assert by_kind["end"]["note"] == "Reviewed end note" and by_kind["end"]["original_note"] == "Fixture complete"
                observed, = [e for e in c.call("get_culture_history",group_id=source)["events"] if e["kind"] == "observe"]
                assert (observed["confluence_pct"], observed["original_confluence_pct"]) == (65, 60)
                assert c.call("get_operation_result",request_id="partial-thaw")["result"]["event_id"] == thaw["event_id"]
        print("PASS: Chrome and Codex shared lifecycle records, notification, replay and restored DB.")


if __name__ == "__main__":
    run()
