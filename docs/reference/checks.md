# Developer checks

Run from the project root after R setup. The R suites use temporary databases. The Compare and chat history unit tests use Node.js.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); options(warnPartialMatchDollar=TRUE); for (f in list.files("tests", "^test_.*[.]R$", full.names=TRUE)) source(f, local=new.env(parent=globalenv()))'
node tests/compare_match.mjs
node tests/compare_chart.mjs
node tests/ai_history.mjs
```

To repeat the cross-release conversion check, run `Rscript --vanilla tests/test_upgrade.R` from a full checkout. This test uses unmodified Cultr 4.4.0 from Git history to create disposable data and verify rollback. The [Cultr 5 converter](upgrade.md) itself needs only the configured release and a standalone backup. The conversion and copy checks need a temporary directory on a filesystem that permits hard links. Set `PYTHON` to your Python 3 executable if needed.

## Container image

From the project root with Docker Engine and Buildx on Linux AMD64, build the [image](../../Dockerfile) and run its [offline check](../../tests/image.sh). The build downloads dependencies. The check creates disposable containers and two new Docker volumes. It uses no external network, published ports, host data or model service.

```sh
docker build --platform linux/amd64 -t cultr:local .
bash tests/image.sh cultr:local
```

The [probe](../../tests/image.R) checks non-root startup, locked packages, Shiny, MCP, SQLite, disabled Ask Cultr and clean shutdown. It compares demo records, backup files, the catalog and synthetic AI preferences after container replacement and restart. A second instance uses a different port, time zone and allowed origin. It receives only a standalone snapshot, restores it and rolls back from its own safety backup.

To rehearse a same-format update between two locally built images, pass the earlier image as the second argument, for example `bash tests/image.sh cultr:local cultr:previous`. The earlier image creates the data. The first argument selects the image that reopens and restores it. Both images must use the same database format and image layout.

### Image release candidate

Run this local rehearsal from a clean Git checkout on Linux AMD64. It creates a local tag and writes an inventory to the ignored `.local` directory. It does not publish an image or create a Git tag.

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

The [inventory check](../../tests/image_inventory.py) uses Python 3 and temporary space for one Docker image archive. It checks application files against the checkout, rejects data files under `/data` and lists R package descriptions and dpkg records across layers. The list includes superseded versions and residual configurations. Review system licenses in `/usr/share/doc/<package>/copyright` and follow the [distribution checklist](installation-options.md#before-distribution). Package metadata alone cannot establish the terms for embedded code or fonts.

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
