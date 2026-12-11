# Cultr

[Product specification v0.1](docs/reference/specification-v0.1.md) · [Roadmap and acceptance criteria](docs/reference/roadmap.md)

Cultr is a single-operator cell culture log. Register cell lines and vessel types, bring existing groups into the inventory, and record observations, feeds, passages, splits, treatments and individual identification. Manage frozen stock, thaw selected vials, collect samples and retain corrections to completed records. Shiny and Codex use the same R service, SQLite transactions and durable request receipts.

## Local launch

From the checkout, use R 4.6.x with a working CRAN connection for the initial setup. On Linux, source builds may require a C/C++ toolchain and development headers. The lockfile pins all 39 application and setup packages.

```sh
Rscript --vanilla scripts/setup.R
Rscript --vanilla scripts/run.R
```

Open [Cultr locally](http://127.0.0.1:4317/). The first command restores and checks the project library. Run it again after a dependency update. The second starts Shiny and MCP together. Stop the foreground app with Ctrl+C.

Use **Reference data** to register a cell line and vessel. Choose **Register group**, enter its label and quantity, and preview and save. Select the label in **Current cultures** to observe, feed or inspect history. For a representative reading of one dish in a five-dish group, leave the sampled quantity at one.

| Setting | Default and purpose |
| --- | --- |
| `CULTR_DB` | `file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite")`. Use a private directory on a local persistent disk. |
| `CULTR_LIBRARY` | Isolated library below `.local/library` in the checkout. Set an absolute alternate path for both setup and launch when needed. |
| `CULTR_PORT` | Local loopback port 4317. |
| `CULTR_ORIGINS` | Exact comma-separated browser origins. Defaults to http://127.0.0.1 and http://localhost with the configured port. These origins also define the Host allowlist. |
| `CULTR_TZ` | America/New_York. An IANA time zone controls display. Storage uses UTC or a separate date-only field. |

SQLite, its journal files, backups and local configuration stay outside version control. Keep the database off shared or synchronized drives.

## Passage, split and identify

1. Select the five-dish source and choose **Passage**. Enter the actual number harvested (one), the full suspension volume and, when measured, the counter mode, displayed concentration and viability. Select additional groups only for an actual physical pool. Use separate passage entries for separate suspensions.
2. Enter a destination label, vessel and occupied quantity. On a plate with three occupied wells, enter three. Choose the ratio denominator or live cells per unit. Add a row for a second condition. Review the parent balance, counter results, volume and live cells per destination before saving.
3. Select the four-dish source again and choose **Split**. Enter two labels with quantities two and two. The original group closes. The successors retain its episode, start and passage. Use **Treat** to record each condition.
4. Select **Identify** when a physical dish receives a label. This creates a tracked single-unit group. **Source history** opens earlier group records with their original scope. A singleton can also receive a physical label at accession or seeding. Use **Seed from suspension** for a later draw against the same reference volume.

## Frozen stock, collection and corrections

- Select an active culture and choose **Freeze**. Enter the number of source vessels used, the vial count, a stock label and its freezer location. A labeled single vial can be tracked individually. **Inventory → Frozen stock** shows the original and remaining vial counts and a link to the source culture.
- Use **Thaw** on the stock row. Enter the vials used and the occupied destination units separately. Preview the remaining stock. The new culture starts at the thaw time with the passage recorded at freezing. Enter current destination conditions as needed.
- **Harvest cells** consumes the selected source vessels. **Collect supernatant** records a labeled sample and its volume and keeps those vessels active. **End or dispose** records a reason, disposition and affected count. When the last vessel is used, find the group under **Ended cultures**.
- Select **Correct** beside an event in its own group's history. Change an observation percentage or an event note and supply a reason. The displayed reading uses the latest correction. History keeps each previous value, the replacement, reason, channel and entry time. The API also returns the original observation and note. The original measurement scope and sample count stay attached to the original group. Quantity, ancestry, scope and passage changes require downstream reconciliation and are restricted in M3. Deleting recorded operations is unavailable.

## Codex MCP

Add the matching `[mcp_servers.cultr]` entry to the client configuration, or run the command below for local use. Select a single URL per registration. [Local configuration](config/codex.local.example.toml) · [Server configuration](config/codex.server.example.toml)

```sh
codex mcp add cultr --url http://127.0.0.1:4317/mcp
```

Use `get_reference_data`, `list_cultures` and `get_culture_history` to read. `preview_operation` accepts one `operation`. The operation kinds are `register_cell_line`, `register_vessel`, `register_group`, `observe`, `feed`, `passage`, `seed_more`, `split_group`, `treat`, `identify`, `freeze`, `thaw`, `harvest_cells`, `harvest_supernatant`, `end` and `correct`. Read frozen stock IDs and balances through `get_reference_data`. Pass `status="ended"` to `list_cultures` for the archive. Check the returned changes. Call `commit_operation` with the returned draft ID and a new request ID. After a lost response, call `get_operation_result` or resend the same draft and request ID. The built-in tool schemas describe all arguments. One example preview follows.

```json
{"operation":{"kind":"register_vessel","name":"Example dish","unit":"dish"}}
```

Preview and commit provide confirmation of intent. A trusted client can perform both. Every device or local process that can reach the trusted endpoint can read and write. Run this single-user deployment on the trusted lab intranet. The app validates Host and supplied Origin, limits request sizes and result pages, and publishes only the six documented tools.

## Shiny Server deployment

Open [Cultr on a private network](http://shiny.example.org:3838/users/example/cultr/). Codex uses `http://shiny.example.org:3838/users/example/cultr/mcp`. The shared Shiny Server serves the app from `~/ShinyApps/cultr/` under its existing user-directory route. Anyone with network access to the endpoint can read and write. Keep port 3838 within the trusted lab network.

Deploy or update from the desired Git commit:

```sh
bash scripts/deploy.sh my-server live
python3 tests/server_acceptance.py my-server --live-read-only
```

The installer restores the pinned library, takes an online backup and publishes an app-specific startup profile and release via an atomic symlink switch. The existing database remains at `~/.local/share/cultr/live/data/cultures.sqlite`. The shared server manages workers on demand. Refresh just Cultr with `ssh my-server touch ShinyApps/cultr/restart.txt`. The isolated acceptance instance retains its own DB and loopback port. [Deployment decision](docs/adr/0001-shiny-mcp.md)

## Back up and restore to a separate database

From the checkout on the host holding the DB, use Python 3 and an existing private backup directory on local disk. Set `CULTR_DB` to the actual source file. The server example below is for the shared deployment. For local use, substitute the file selected by `scripts/run.R`.

```sh
export CULTR_DB="$HOME/.local/share/cultr/live/data/cultures.sqlite"
backup_dir="$HOME/.local/share/cultr/live/backups"
mkdir -p -m 700 "$backup_dir"
snapshot="$backup_dir/manual-$(date -u +%Y%m%dT%H%M%SZ).sqlite"
python3 scripts/copy-db.py backup "$CULTR_DB" "$snapshot"
restore_dir=$(mktemp -d)
python3 scripts/copy-db.py restore "$snapshot" "$restore_dir/restored.sqlite"
```

Take a baseline after first setup and repeat the backup command in routine use. Each deployment also takes a pre-update online backup and rehearses migration against a copy. The copy utility includes committed WAL changes, verifies SQLite integrity and foreign keys, and requires a new destination for either operation. A restore can be exercised by starting a separate local worker with `CULTR_DB` set to the restored file and a free `CULTR_PORT`. The app applies any pending migrations on first open. Retain the original backup for repeat restores.

## Reproduce the checks

Run from the project directory. Unit/service tests require R packages from setup. Codex tests need the real CLI with app-server tool calls. Browser acceptance also needs Python 3, Node 20+ and Chrome. Set `CULTR_CHROME` to the executable on other installations.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); source("tests/test_calculations.R"); source("tests/test_service.R"); source("tests/test_boundary.R"); source("tests/test_m2.R"); source("tests/test_m3.R")'
python3 tests/probe.py
python3 tests/acceptance.py
python3 tests/branch_acceptance.py
python3 tests/lifecycle_acceptance.py
```

The local acceptance runner allocates a private temporary DB, starts and stops two R workers, drives the real Codex client and opens an isolated headless browser. It checks that a live Shiny page reflects MCP commits and that a reopened browser renders the recovered records. The JSON fixture contains synthetic data only.

For server acceptance, deploy `acceptance` in place of `live`. Run `python3 tests/server_acceptance.py my-server` to open a temporary SSH forward, run both clients, observe the old R worker exit via its systemd cgroup, and reconnect with Codex before opening Chrome. For manual phases, forward port 43839 on both ends. Use a fresh acceptance DB for the seed phase. The acceptance service has a 12-second worker idle timeout. On repeated runs, stop that service and archive its dedicated data directory before redeployment.

```sh
python3 tests/acceptance.py --test-url http://127.0.0.1:43839/acceptance/ --phase seed
# Allow the worker to exit after the last browser disconnects.
python3 tests/acceptance.py --test-url http://127.0.0.1:43839/acceptance/ --phase verify
ssh my-server systemctl --user stop cultr-acceptance
```

[Schema and assumptions](docs/data_dictionary.md) · [Executed tests and verification boundaries](docs/verification.md)
