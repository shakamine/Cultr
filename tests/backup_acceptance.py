"""Exercise Shiny backup and restore on two disposable loopback installations."""
import os
from pathlib import Path
import subprocess
import tempfile

from acceptance import commit, preview, seed
from codex_client import codex_client, reap
from probe import free_port, shiny_worker


def round_trip(base, store, browser):
    with codex_client(base + "mcp") as client:
        fields = dict(name="Pending during backup")
        pending = preview(client, "register_cell_line", fields)
        assert not store.exists(), "MCP must not trigger a backup."
        subprocess.run([*browser, "backup"], check=True, env={**os.environ, "CULTR_BACKUP_FIXTURE": base})
        group, = client.call("list_cultures")["cultures"]
        assert group["medium"] == "Saved after backup"
        try:
            commit(client, pending, "stale-after-rollback")
        except ValueError as error:
            assert error.args[0]["code"] == "DRAFT_UNAVAILABLE", error
        else:
            raise AssertionError("An uncommitted draft survived restoration.")
        commit(client, preview(client, "register_cell_line", fields), "fresh-after-rollback")
        assert len(list(store.glob("*.sqlite"))) == 6, "Expected one automatic and five safety copies."
    print("PASS: MCP read the restored data and required a fresh preview.", flush=True)


def retry(base, store, browser):
    # A regular file in place of the directory fails even for privileged test users.
    store.touch(exist_ok=False)
    with subprocess.Popen([*browser, "backup-failure"], env={**os.environ, "CULTR_BACKUP_FIXTURE": base},
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as ui:
        try:
            assert ui.stdout.readline().strip() == "READY", "Could not reach backup recovery."
            store.unlink()
            output, _ = ui.communicate("RETRY\n", timeout=60)
            print(output.strip(), flush=True)
            assert ui.returncode == 0
        finally:
            reap(ui)
    assert len(list(store.glob("*.sqlite"))) == 1


def local():
    with tempfile.TemporaryDirectory() as tmp:
        for exercise in (round_trip, retry):
            db = Path(tmp) / (exercise.__name__ + ".sqlite")
            port = free_port()
            base = f"http://127.0.0.1:{port}/"
            with shiny_worker("scripts/run.R", {"CULTR_DB": str(db), "CULTR_TZ": "America/New_York"}, port):
                seed(base)
                exercise(base, Path(str(db) + ".backups"), ["node", "tests/browser.mjs", base])


if __name__ == "__main__":
    local()
