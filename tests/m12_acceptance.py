"""Run the current browser scenarios locally, each with a disposable database."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

from probe import free_port, shiny_worker


# Scripts sharing browser.mjs take a mode argument. All other entries have
# standalone browser scenarios with a URL as their sole argument.
SCENARIOS = {
    "routine": ("m12.mjs", None),
    "quick-entry": ("quick_entry.mjs", "fixtures/browser.R"),
    "suspension-entry": ("suspension_entry.mjs", "fixtures/browser.R"),
    "suspension-groups": ("suspension_groups.mjs", "test_suspension_groups.R"),
    "saved-notice": ("saved_notice.mjs", "fixtures/browser.R"),
    "reference": ("reference.mjs", "fixtures/browser.R"),
    "recovery": ("recovery.mjs", "fixtures/browser.R"),
    "history": ("history_browser.mjs", "test_m12_history.R"),
    "archive": ("archive.mjs", "test_archive.R"),
    "schedule": ("m12_plans.mjs", None),
    "plan-views": ("m12_plan_views.mjs", None),
    "plan-today": ("plan_today.mjs", "fixtures/browser.R"),
    "history-plan": ("history_plan_browser.mjs", "test_history_plan.R"),
    "forms": ("browser.mjs", "fixtures/browser.R"),
    "thaw-counts": ("thaw_counts.mjs", "fixtures/browser.R"),
    "freeze-passage": ("freeze_passage.mjs", "fixtures/browser.R"),
    "frozen-stock": ("frozen_stock.mjs", "fixtures/browser.R"),
    "ended": ("ended.mjs", "fixtures/browser.R"),
    "input-validation": ("browser.mjs", "fixtures/browser.R"),
    "validation-messages": ("validation_messages.mjs", "fixtures/browser.R"),
    "backup": ("browser.mjs", "fixtures/browser.R"),
    "lineage": ("browser.mjs", "fixtures/browser.R"),
    "grid": ("browser.mjs", "fixtures/browser.R"),
    "inventory-lineage": ("inventory_lineage.mjs", "fixtures/browser.R"),
    "theme": ("theme.mjs", "fixtures/browser.R"),
    "two-tabs": ("browser.mjs", "fixtures/browser.R"),
    "edits": ("browser.mjs", "fixtures/browser.R"),
    "inventory": ("browser.mjs", "fixtures/browser.R"),
    "collections": ("browser.mjs", "fixtures/browser.R"),
    "split-sort": ("browser.mjs", "fixtures/browser.R"),
    "branch": ("browser.mjs", "fixtures/browser.R"),
    "passage-shortfall": ("passage_shortfall.mjs", "fixtures/browser.R"),
    "passage-counts": ("passage_counts.mjs", "fixtures/browser.R"),
    "plans": ("browser.mjs", "fixtures/browser.R"),
    "plan-links": ("browser.mjs", "fixtures/browser.R"),
    "plan-shift": ("browser.mjs", "fixtures/browser.R"),
    "plan-print": ("browser.mjs", "fixtures/browser.R"),
    "plan-amounts": ("browser.mjs", "fixtures/browser.R"),
    "compare": ("browser.mjs", "fixtures/browser.R"),
    "density": ("browser.mjs", "fixtures/density.R"),
    "suspension-compare": ("suspension_compare.mjs", "fixtures/suspension_compare.R"),
    "match-fields": ("m12_compare.mjs", "fixtures/browser.R"),
    "export": ("browser.mjs", "fixtures/browser.R"),
    "help": ("browser.mjs", "fixtures/browser.R"),
}


def run(scenario):
    print("Testing", scenario, flush=True)
    script, fixture = SCENARIOS[scenario]
    Path(".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cultr-browser-", dir=Path(".local").resolve()) as tmp:
        path = str(Path(tmp) / "test.sqlite")
        port = free_port()
        env = {"CULTR_DB": path, "CULTR_TZ": "America/New_York"}
        if fixture:
            prepare = {
                "CULTR_HISTORY_FIXTURE": path,
                "CULTR_HISTORY_PLAN_FIXTURE": path,
                "CULTR_BROWSER_SCENARIO": scenario,
            }
            subprocess.run(["Rscript", "--vanilla", "-e",
                            'source("scripts/library.R"); use_cultr_library(); source("tests/' + fixture + '")'],
                           env={**os.environ, **env, **prepare}, check=True)
            if not Path(path).is_file():
                raise RuntimeError("Missing fixture database for " + scenario)
        with shiny_worker("scripts/run.R", env, port):
            args = [scenario] if script == "browser.mjs" else []
            base = f"http://127.0.0.1:{port}/"
            browser_env = {**os.environ, "CULTR_BACKUP_FIXTURE": base} if scenario == "backup" else None
            subprocess.run(["node", "tests/" + script, base, *args], check=True, env=browser_env)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scenario", nargs="?", choices=SCENARIOS, help="Defaults to all scenarios")
    selected = parser.parse_args().scenario
    for name in [selected] if selected else SCENARIOS:
        run(name)
