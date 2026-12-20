# Developer checks

Run from the project root after R setup. The R suites use temporary databases. The Compare and chat history unit tests use Node.js.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); options(warnPartialMatchDollar=TRUE); for (f in list.files("tests", "^test_.*[.]R$", full.names=TRUE)) source(f, local=new.env(parent=globalenv()))'
node tests/compare_match.mjs
node tests/compare_chart.mjs
node tests/ai_history.mjs
```

To repeat the cross-release conversion check, run `Rscript --vanilla tests/test_upgrade.R` from a full checkout. This test uses unmodified Cultr 4.4.0 from Git history to create disposable data and verify rollback. The [Cultr 5 converter](upgrade.md) itself needs only the configured release and a standalone backup. The conversion and copy checks need a temporary directory on a filesystem that permits hard links. Set `PYTHON` to your Python 3 executable if needed.

## Browser checks

Install Python 3, Node.js 20+, pnpm and Google Chrome. Make sure `Rscript` and `node` are on the command path. Set `CULTR_CHROME` to the executable path for a custom Chrome installation.

```sh
pnpm --dir tests install --frozen-lockfile
python3 tests/m12_acceptance.py
```

This runner starts a local Shiny worker and a fresh temporary database for each scenario. It covers routine entry, editing and voiding, History, branching, schedules and follow-ups, Compare, export and Help. No running app or Codex CLI is required. Use `python3 tests/m12_acceptance.py --help` to list individual scenarios. To repeat just the schedule draft from History, run `python3 tests/m12_acceptance.py history-plan`.

For suspension cultures, run the individual scenarios `suspension-groups`, `suspension-entry` and `suspension-compare`. They exercise desktop and phone layouts.

Run `grid` and `inventory-lineage` to check both layouts, stored preferences, origin searches, pooled groups and the order used for quick entry.

Run `lineage` and `ended` to check ancestor highlighting, sibling branches, Thaw boundaries and monthly navigation from Ended cultures.

Set `CULTR_TRACES` to a local directory to capture a failed scenario or `CULTR_SCREENSHOTS` for supported layout checks. Diagnostic files can contain page contents and requests. Use disposable data. To inspect a saved trace, run `pnpm --dir tests exec playwright show-trace ../.local/traces/history-plan.zip` with the path to your trace.

### README screenshots

When a featured view changes, refresh its desktop and phone images together in [docs/demo](../demo). Use a fresh [demo database](setup.md#demo-database), Light theme and the demo operator `shakamine`. Check that the captions, example replies and visible values agree with the demo. Use a sample chat for Ask Cultr so no provider connection is needed.

## Ask Cultr

Run `python3 tests/ai_acceptance.py` with the browser dependencies above. It starts a temporary Shiny app with AI disabled, then uses a loopback API fixture to test model setup, external confirmation, fallback and a delayed response alongside Shiny and MCP requests. The checks follow H11 and H13 across views, ask from the panel, try another model, reopen History and verify chat deletion and storage settings. The logbook must remain unchanged. No provider account or live model is needed.

The browser check also opens **Regroup** from an answer and verifies that server logs in a temporary directory include search arguments and omit raw results. [Log tests](../../tests/test_ai_log.R) cover disabled logging, retention by UTC date and multiline text.

## MCP checks

Use `python3 tests/probe.py` for the isolated connection probe. `python3 tests/branch_acceptance.py` uses the Codex CLI to exercise a browser write, receipt replay and a worker restart.

## Optional server checks

Use a server you control. Replace `my-server` with the SSH alias for the deployment account and the example URLs with the corresponding browser-facing addresses.

```sh
bash scripts/deploy.sh my-server acceptance
python3 tests/server_acceptance.py my-server
python3 tests/server_acceptance.py --live-read-only https://shiny.example.org/users/example/cultr/
```

The first two commands use the separate acceptance worker and disposable records. The last command checks an existing app in read-only mode. Keep live URLs and output with identifying information out of Git.

## M4 operational drills

Run the drills locally or with a disposable sibling of an existing server installation. The shared command takes the parent URL of the Shiny user directory. It creates a temporary app, switches its data directory during recovery and removes the test route afterward.

```sh
python3 tests/operational_acceptance.py
python3 tests/operational_acceptance.py --shared-server my-server https://shiny.example.org/users/example/
```

| Check | Expected result |
| --- | --- |
| Concurrent tabs | Two tabs preview the same revision. After one saves, the other must review a fresh preview. |
| MCP retry | Two clients submitting the same draft and request ID receive one receipt and create one stock. Reusing the key with different input returns `CONFLICT`. |
| Point-in-time recovery | After restoring the copy, verify inventory, provenance, history and the original receipt. A marker written after the backup must be absent. |

See the [recovery procedure](recovery.md) and [verification record](../verification.md). These drills do not test disk loss or recovery from off-host storage.
