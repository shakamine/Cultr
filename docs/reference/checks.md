# Developer checks

Run from the project root after R setup. The R suites use temporary databases. The two Compare unit tests use Node.js.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); options(warnPartialMatchDollar=TRUE); for (f in list.files("tests", "^test_.*[.]R$", full.names=TRUE)) source(f, local=new.env(parent=globalenv()))'
node tests/compare_match.mjs
node tests/compare_chart.mjs
node tests/ai_history.mjs
```

## Browser checks

Install Python 3, Node.js 20+, pnpm and Google Chrome. Make sure `Rscript` and `node` are on the command path. Set `CULTR_CHROME` to the executable path for a custom Chrome installation.

```sh
pnpm --dir tests install --frozen-lockfile
python3 tests/m12_acceptance.py
```

This runner starts a local Shiny worker and a fresh temporary database for each scenario. It covers routine entry, editing and voiding, History, branching, schedules and follow-ups, Compare, export and Help. No running app or Codex CLI is required. Use `python3 tests/m12_acceptance.py --help` to list individual scenarios. To repeat just the schedule draft from History, run `python3 tests/m12_acceptance.py history-plan`.

Set `CULTR_TRACES` to a local directory to capture a failed scenario or `CULTR_SCREENSHOTS` for supported layout checks. Diagnostic files can contain page contents and requests. Use disposable data. To inspect a saved trace, run `pnpm --dir tests exec playwright show-trace ../.local/traces/history-plan.zip` with the path to your trace.

## Ask Cultr

Run `python3 tests/ai_acceptance.py` with the browser dependencies above. It starts a temporary Shiny app with AI disabled, then uses a loopback API fixture to test model setup, external confirmation, fallback and a delayed response alongside Shiny and MCP requests. The checks follow H11 and H13 across views, ask from the panel, try another model, reopen History and verify chat deletion and storage settings. The logbook must remain unchanged. No provider account or live model is needed.

## MCP checks

Use `python3 tests/probe.py` for the isolated connection probe. `python3 tests/branch_acceptance.py` uses the Codex CLI to exercise a browser write, receipt replay and a worker restart.

## M4 operational drills

| Check | macOS local worker | Shared Shiny Server |
| --- | --- | --- |
| Concurrent tabs | Two Chrome tabs previewed changes at the same revision. One save succeeded. The other received a stale-preview error, saw the winning edit and saved a fresh preview. | Same result on the port 3838 user-directory route. MCP history contained exactly one winning feed and one subsequent reconciled feed. |
| MCP retry | Two independent Codex clients sent the same freeze draft and request ID. Both obtained the same receipt. One stock was created, and a different payload with the same key returned `CONFLICT`. | Same result. The same request ID and draft still returned the original receipt after restoring and reopening the DB. |
| Point-in-time recovery | A running worker was backed up, a marker was committed afterwards and a fresh worker opened the recovered DB at the same URL. The saved inventory, thaw provenance, history and receipt matched. The later marker was absent. | A temporary sibling of the live app used its deployed release and R library with separate synthetic data. Its route was withdrawn, workers drained, its data directory switched to the restored copy and the same URL republished. Chrome and Codex reopened it. |

**Recovery scope.** Production received read-only client checks. The shared-server recovery switched a synthetic database. Replacing live records, recovery after host reboot or disk loss, and restoring from off-host media remain untested. After an uncertain write, retain its draft and request ID, look up the result, and retry that same pair if necessary. On a stale preview, reload the affected record and review a fresh preview before saving.

See the [recovery procedure](recovery.md) and the [verification log](../verification.md) for the test environments and results by release.
