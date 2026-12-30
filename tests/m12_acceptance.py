"""Run the current browser scenarios locally, each with a disposable database."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

from probe import free_port, shiny_worker


# Scripts sharing browser.mjs take a mode argument. All other entries have
# standalone browser scenarios with a URL as their sole argument.
STANDARD = ("browser.mjs", "fixtures/browser.R")
SCENARIOS = {
    "routine": ("m12.mjs", None),
    "quick-entry": ("quick_entry.mjs", "fixtures/browser.R"),
    "suspension-entry": ("suspension_entry.mjs", "fixtures/browser.R"),
    "suspension-groups": ("suspension_groups.mjs", "test_suspension_groups.R"),
    "saved-notice": ("saved_notice.mjs", "fixtures/browser.R"),
    "saved-links": ("saved_links.mjs", "fixtures/browser.R"),
    "reference": ("reference.mjs", "fixtures/browser.R"),
    "recovery": ("recovery.mjs", "fixtures/browser.R"),
    "history": ("history_browser.mjs", "test_m12_history.R"),
    "archive": ("archive.mjs", "test_archive.R"),
    "schedule": ("m12_plans.mjs", None),
    "plan-grid": ("plan_grid.mjs", "fixtures/browser.R"),
    "plan-batch": ("plan_batch.mjs", "fixtures/browser.R"),
    "plan-restore": ("plan_restore.mjs", "fixtures/browser.R"),
    "plan-entry": ("plan_entry.mjs", "fixtures/browser.R"),
    "plan-choices": ("plan_choices.mjs", "fixtures/plan_choices.R"),
    "plan-views": ("m12_plan_views.mjs", None),
    "plan-today": ("plan_today.mjs", "fixtures/browser.R"),
    "plan-mcp": ("plan_mcp.mjs", None),
    "history-plan": ("history_plan_browser.mjs", "test_history_plan.R"),
    "forms": STANDARD,
    "thaw-counts": ("thaw_counts.mjs", "fixtures/browser.R"),
    "freeze-passage": ("freeze_passage.mjs", "fixtures/browser.R"),
    "frozen-stock": ("frozen_stock.mjs", "fixtures/browser.R"),
    "stock-plans": ("stock_plans.mjs", "fixtures/browser.R"),
    "ended": ("ended.mjs", "fixtures/browser.R"),
    "input-validation": STANDARD,
    "validation-messages": ("validation_messages.mjs", "fixtures/browser.R"),
    "backup": STANDARD,
    "lineage": STANDARD,
    "grid": STANDARD,
    "inventory-lineage": ("inventory_lineage.mjs", "fixtures/browser.R"),
    "theme": ("theme.mjs", "fixtures/browser.R"),
    "two-tabs": STANDARD,
    "edits": STANDARD,
    "inventory": STANDARD,
    "collections": STANDARD,
    "split-sort": STANDARD,
    "branch": STANDARD,
    "passage-shortfall": ("passage_shortfall.mjs", "fixtures/browser.R"),
    "passage-counts": ("passage_counts.mjs", "fixtures/browser.R"),
    "plans": STANDARD,
    "plan-links": STANDARD,
    "plan-shift": STANDARD,
    "plan-print": STANDARD,
    "plan-amounts": STANDARD,
    "compare": STANDARD,
    "density": ("browser.mjs", "fixtures/density.R"),
    "suspension-compare": ("suspension_compare.mjs", "fixtures/suspension_compare.R"),
    "match-fields": ("m12_compare.mjs", "fixtures/browser.R"),
    "export": STANDARD,
    "help": STANDARD,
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
            prepare = {"CULTR_BROWSER_FIXTURE": path, "CULTR_BROWSER_SCENARIO": scenario}
            subprocess.run(["Rscript", "--vanilla", "tests/run.R", "tests/" + fixture],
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
    parser.add_argument("scenarios", nargs="*", metavar="SCENARIO",
                        help="Defaults to all scenarios: " + ", ".join(SCENARIOS))
    selected = parser.parse_args().scenarios
    for name in selected:
        if name not in SCENARIOS:
            parser.error(f"unknown scenario {name!r}. Use --help to list scenarios.")
    for name in selected or SCENARIOS:
        run(name)
