# Developer checks

Run from the project root after [R setup](setup.md#r-environment). The R suites use temporary databases. The Compare and chat history unit tests use Node.js.

```sh
Rscript --vanilla tests/run.R
node tests/compare_match.mjs
node tests/compare_chart.mjs
node tests/ai_history.mjs
```

The R runner prints each filename, restores `CULTR_TZ` after each file and stops at the first failure. Pass one or more files to run a subset, for example `Rscript --vanilla tests/run.R tests/test_quick_entry.R tests/test_history_plan.R`.

The full suite includes `tests/test_upgrade.R`. It uses Cultr 5.7.0 at `8853bfe` from Git history to generate records with the retired observation fields and verify rollback. Run it from a full checkout. The [Cultr 6 converter](upgrade.md) itself needs only the configured release and a standalone Cultr 5 backup. The conversion and copy checks need a temporary directory on a filesystem that permits hard links. Set `PYTHON` to your Python 3 executable if needed.

## Container image

From the project root with Docker Engine and Buildx on Linux AMD64, build the [image](../../Dockerfile) and run its [offline check](../../tests/image.sh). The build downloads dependencies. The check creates disposable containers and two new Docker volumes. It uses no external network, published ports, host data or model service.

```sh
docker build --platform linux/amd64 -t cultr:6 .
bash tests/image.sh cultr:6
```

The [probe](../../tests/image.R) checks non-root startup, locked packages, Shiny, MCP, SQLite, disabled Ask Cultr and clean shutdown. It compares demo records, backup files, the catalog and synthetic AI preferences after container replacement and restart. A second instance uses a different port, time zone and allowed origin. It receives only a standalone snapshot, restores it and rolls back from its own safety backup.

To rehearse a same-format update between two locally built images, pass the earlier image as the second argument, for example `bash tests/image.sh cultr:6 cultr:previous`. The earlier image creates the data. The first argument selects the image that reopens and restores it. Both images must use the same database format and image layout.

### Local image inventory

Run this check from a clean Git checkout on Linux AMD64. It creates a local image tag and writes an inventory to the ignored `.local` directory.

```sh
(
  set -eu
  test -z "$(git status --porcelain)"
  version=$(awk -F'"' '/^cultr_version <- / {print $2}' src/transport.R)
  test -n "$version"
  docker build --check --platform linux/amd64 .
  docker build --platform linux/amd64 -t cultr:candidate \
    --build-arg "CULTR_VERSION=$version" \
    --build-arg "CULTR_REVISION=$(git rev-parse HEAD)" \
    --build-arg "CULTR_CREATED=$(date -u +%Y-%m-%dT%H:%M:%SZ)" .
  bash tests/image.sh cultr:candidate
  mkdir -p .local
  python3 tests/image_inventory.py cultr:candidate > .local/image-inventory.tsv
  docker image inspect cultr:candidate
  docker history --no-trunc cultr:candidate
)
```

The [inventory check](../../tests/image_inventory.py) uses Python 3 and temporary space for one Docker image archive. It checks application files against the checkout, rejects data files under `/data` and lists R package descriptions and dpkg records across layers. The list includes superseded versions and residual configurations. Review system licenses in `/usr/share/doc/<package>/copyright` and the [image notices](../../docker/NOTICE.md). Package metadata alone cannot establish the terms for embedded code or fonts.

## Browser checks

Install Python 3, Node.js 20+, pnpm and Google Chrome. Make sure `Rscript` and `node` are on the command path. Set `CULTR_CHROME` to the executable path for a custom Chrome installation.

```sh
pnpm --dir tests install --frozen-lockfile
python3 tests/m12_acceptance.py
```

The runner starts a local Shiny worker and a fresh temporary database for each scenario. It covers routine entry, editing and voiding, History, branching, schedules and follow-ups, Compare, export and Help. No running app or Codex CLI is required. Use `python3 tests/m12_acceptance.py --help` to list scenarios. Pass one or more names to run a subset in order, for example `python3 tests/m12_acceptance.py routine quick-entry history-plan`.

For [navigation and save feedback](m37-feedback.md), start with `recovery saved-notice inventory-lineage forms plans plan-today`. Check slow saves and lost replies, changing layouts with a scrolled selection, Preview and Back, and Undo or View after a schedule change. The saved-notice scenario also exercises reduced motion and the compact grid. On a phone, check keyboard focus and access to the bottom controls above the safe area.

For suspension cultures, run the individual scenarios `suspension-groups`, `suspension-entry` and `suspension-compare`. They exercise desktop and phone layouts. Check that **Copy values** asks before replacing a volume or treatment accepted from a suggestion.

For [links between plans and records](roadmap.md#m43--connect-plans-with-actual-records), start with `node tests/plan_match.mjs`. Run `python3 tests/m12_acceptance.py quick-entry suspension-entry inventory-lineage plan-today plan-views plan-amounts plan-choices plan-entry plan-links saved-links saved-notice history plan-mcp`. Check tab order across interleaved lineages, changing the date before and after switching from Freeze, pooled source changes, explicit No link, copying over edited values, and a late link from History. Compare the saved group, record and completion counts.

Run `grid` and `inventory-lineage` to check both layouts, stored preferences, origin searches, pooled groups and the order used for quick entry.

For [Plans selection and printing](m46-plans.md), run `plan-views plans plan-batch plan-restore plan-today plan-grid plan-entry plan-print plan-amounts help recovery saved-notice`. Compare the selected IDs across views and on return from preview. Check the order, section breaks and page count in both paper formats on Letter and A4.

For [everyday workflows](m45-workflows.md), run `grid plan-entry plan-grid reference plan-batch plan-print history history-plan recovery input-validation`. Check a plan with hidden items and one with no pending items. In Reuse in Plans, compare the source and target IDs when labels match, then check the selection, filters and focus after canceling and reopening.

For Frozen stock, run `python3 tests/m12_acceptance.py frozen-stock freeze-passage thaw-counts stock-plans plan-entry`. Check full group totals across pages, pooled History links, exhausted lots and both Thaw entry points. Compare a listed lot with external vials. Check the remaining count, the linked item and the new group after saving.

Run `lineage` and `ended` to check ancestor highlighting, sibling branches, Thaw boundaries and monthly navigation from Ended cultures.

Set `CULTR_TRACES` to a local directory to capture a failed scenario or `CULTR_SCREENSHOTS` for supported layout checks. Diagnostic files can contain page contents and requests. Use disposable data. To inspect a saved trace, run `pnpm --dir tests exec playwright show-trace ../.local/traces/history-plan.zip` with the path to your trace.

### README screenshots

When a featured view changes, refresh its [README images](../demo) with fictional records and the Light theme. Check both recording animations on desktop and phone layouts. Expand the gallery and open each full screenshot. Check that the labels, captions and sample Ask Cultr reply agree with the displayed records. The [MCP example](mcp.md#compare-growth-across-past-logs) uses a separate [demo database](setup.md#demo-database).

## Ask Cultr

Run `python3 tests/ai_acceptance.py` with the browser dependencies above. It starts a temporary Shiny app with AI disabled, then uses a loopback API fixture to test model setup, external confirmation, fallback and a delayed response alongside Shiny and MCP requests. The checks follow H11 and H13 across views, ask from the panel, try another model, reopen History and verify chat deletion and storage settings. The logbook must remain unchanged. No provider account or live model is needed.

Run `python3 tests/ai_records.py` for [record form shortcuts](m34-forms.md) with a disposable demo and the same fixture. First verify that opening, switching and dismissing forms leaves the database unchanged. Then save a Feed explicitly and check that the separate Observation stays pending. For Treat, verify that **Open without linking** leaves both items pending and that a manual selection survives a return to edit.

The same runner exercises [assisted drafts](m34-drafts.md), replacement choices, batch review, destinations, phones and corrections. Append one or more of `note quick passage edit` to repeat individual draft scenarios.

The browser check opens **Regroup** help from an answer and switches between chat and forms on desktop and phone. It covers Escape after sending or selecting a reply beside an unfinished schedule, full-screen chat, plan actions, **Record now**, **Max**, keyboard slider changes and switching forms during external confirmation. With the external fixture already approved, changing conditional fields must preserve an opt-out.

The mock API checks the group selected from a card or in Observe / Feed, destination numbering, notes and copied titles, one-question extras and opting out through **Switch to Freeze & Passage**. Schedule checks cover a shared source, mixed or unassigned items, planned groups and **Contents per vial** after removing an item. The fixture rejects duplicate field labels in the tested drafts. The separate `history` scenario checks the owner ID during Edit and Void. Keep raw attachments out of earlier turns, browser history and temporary server logs. [Log tests](../../tests/test_ai_log.R) cover disabled logging, retention by UTC date and multiline text.

## MCP checks

Use `python3 tests/probe.py` for the isolated connection probe. `python3 tests/branch_acceptance.py` uses the Codex CLI to exercise a browser write, receipt replay and a worker restart.

Run `python3 tests/mcp_plans.py` for MCP access modes, schedule changes without a browser, restart, retry and conflict details. Run `python3 tests/m12_acceptance.py plan-mcp` to check that an open Plans calendar follows MCP commits.

## Optional server checks

Run `bash tests/live-origins.sh` locally to check URL and loopback argument handling without SSH.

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
