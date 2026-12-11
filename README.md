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

Use **Reference data** to register a cell line and vessel. Choose **Register group**, enter its label and quantity, and preview and save. Select the label in **Current cultures** to observe, feed or inspect history. For a representative reading of one dish in a five-dish group, leave the sampled quantity at one. **Performed at** defaults to the time of preview. The **Choose date and time…** option opens a calendar and 15-minute time choices in the configured lab time zone. Repeated times on a daylight-saving transition show their zone abbreviation.

| Setting | Default and purpose |
| --- | --- |
| `CULTR_DB` | `file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite")`. Use a private directory on a local persistent disk. |
| `CULTR_LIBRARY` | Isolated library below `.local/library` in the checkout. Set an absolute alternate path for both setup and launch when needed. |
| `CULTR_PORT` | Local loopback port 4317. |
| `CULTR_ORIGINS` | Exact comma-separated browser origins. Defaults to http://127.0.0.1 and http://localhost with the configured port. These origins also define the Host allowlist. |
| `CULTR_TZ` | America/New_York. An IANA time zone controls display. Storage uses UTC or a separate date-only field. |

SQLite, its journal files, backups and local configuration stay outside version control. Keep the database off shared or synchronized drives.

Use **×** in **Find a culture** to clear the filter. Select confluence on the 0–100% slider in 5% steps. **Back to edit** returns from a preview to the same form, including its destination tabs and optional fields. Review the revised preview before saving.

## Passage, split and identify

1. Select the five-dish source and choose **Passage**. Enter the actual number harvested. Select **Uncounted**, **Live** or **Total** according to the counter reading. Under **Counting details**, optionally record the total volume after resuspension in mL and the volume taken for counting in µL. Use **Pool additional groups** only for a physical pool.
2. Enter one destination group. Select its vessel and enter the number of dishes, wells or flasks. **1:r split ratio** starts at 1:10. **Live cells per dish/well/flask** starts with an editable 500,000, taken from the roadmap example. Each method keeps its own entry while editing that destination. Only the selected method is saved. Use **+ Add destination** for another group and switch tabs to review it. On a phone, **Next: seeding** opens the destination fields and **Collection & count** returns to the source inputs.
3. Select the four remaining dishes and choose **More actions → Split**. Enter the two new groups with two dishes each. Both retain the original episode, seeding time and passage. **Treat** records each condition.
4. When you label one dish, well or flask, choose **More actions → Identify** and enter the ID written on it. Labeling one dish in a group of five gives you one individually tracked dish and four dishes still in the original group. The labeled dish keeps its original passage and seeding time. Record future individual observations against its label. **Source history** shows earlier representative observations for the group. You can also enter a physical label for a single vessel during registration or seeding.

**Live cells per dish/well/flask** records the target you enter. With no usable live concentration, the preview shows a warning and you can save the target. A live concentration, or a total concentration with viability, supports a calculation of mL per destination even when the tube volume is unknown. Whole-tube counts require a tube volume. The preview and history round density for display and label target densities. Stored values retain full precision.

When all vessels from a parent group are harvested in one passage, one destination can keep that group's label. **Use source label** fills the first destination with the primary parent's name. The new group and its episode receive new IDs. **Source history** opens the previous generation. A partially harvested parent keeps its label for the active vessels.

**Record additional seeding** adds destinations to an earlier passage using its original measurement, if supplied. **Thaw** records seeding directly from frozen vials.

## Frozen stock, collection and corrections

- Select an active culture and choose **More actions → Freeze**. **Dishes harvested for freezing** counts the dishes from which you collected cells. The label follows the source vessel type. **Vials frozen** counts the vials you filled. Harvesting two of five dishes and filling three vials leaves three dishes active and adds three vials to frozen stock. Enter a stock label and freezer location. A labeled single vial can be tracked individually. **Inventory → Frozen stock** shows the original and remaining vial counts and a link to the source culture.
- Use **Thaw** on the stock row. Enter the vials used and the occupied destination units separately. Preview the remaining stock. The new culture starts at the thaw time with the passage recorded at freezing. Enter current destination conditions as needed.
- For vials kept outside Cultr, choose **Inventory → Frozen stock → Thaw external vials**. Enter the vial label, lot or source, cell line and number thawed. Enter passage if known, then the destination vessel and quantity. This creates a culture with an external-source thaw event. The managed vial ledger is unchanged.
- **Harvest cells** consumes the selected source vessels. **Collect supernatant** records a labeled sample and its volume and keeps those vessels active. **End or dispose** records a reason, disposition and affected count. When the last vessel is used, find the group under **Ended cultures**.
- Select **Correct** beside an event in its own group's history. Change an observation percentage or an event note and supply a reason. The displayed reading uses the latest correction. History keeps each previous value, the replacement, reason, channel and entry time. The API also returns the original observation and note. The original measurement scope and sample count stay attached to the original group. Quantity, ancestry, scope and passage changes require downstream reconciliation and are restricted in M3. Deleting recorded operations is unavailable.

## Codex MCP

Add the matching `[mcp_servers.cultr]` entry to the client configuration, or run the command below for local use. Select a single URL per registration. [Local configuration](config/codex.local.example.toml) · [Server configuration](config/codex.server.example.toml)

```sh
codex mcp add cultr --url http://127.0.0.1:4317/mcp
```

Use `get_reference_data`, `list_cultures` and `get_culture_history` to read. `preview_operation` accepts one `operation`. The operation kinds are `register_cell_line`, `register_vessel`, `register_group`, `observe`, `feed`, `passage`, `seed_more`, `split_group`, `treat`, `identify`, `freeze`, `thaw`, `harvest_cells`, `harvest_supernatant`, `end` and `correct`. Read frozen stock IDs and balances through `get_reference_data`. Pass `status="ended"` to `list_cultures` for the archive. Check the returned changes. Call `commit_operation` with the returned draft ID and a new request ID. After a lost response, call `get_operation_result` or resend the same draft and request ID. For a managed thaw, pass `stock_id`. For an external thaw, pass `external_source` and `cell_line_id`, plus `passage` if known. Both use `vials` for vials consumed and `quantity` for destination vessels. The built-in tool schemas describe all arguments. One example preview follows.

```json
{"operation":{"kind":"register_vessel","name":"Example dish","unit":"dish"}}
```

Preview and commit provide confirmation of intent. A trusted client can perform both. Every device or local process that can reach the trusted endpoint can read and write. Run this single-user deployment on the trusted lab intranet. The app validates Host and supplied Origin, limits request sizes and result pages, and publishes only the six documented tools.

## Shiny Server deployment

Open [Cultr on a private network](http://shiny.example.org:3838/users/example/cultr/). Codex uses `http://shiny.example.org:3838/users/example/cultr/mcp`. The shared Shiny Server serves the app from `~/ShinyApps/cultr/` under its existing user-directory route. Anyone with network access to the endpoint can read and write. Keep port 3838 within the trusted lab network.

For a local update, finish pending edits, take an online backup and stop the foreground worker. Check out the release, run `Rscript --vanilla scripts/setup.R`, then start `scripts/run.R` against the same DB. Check the inventory and a known history entry after startup.

For a shared-server update, finish pending operator edits and retain the current release ID. From the Mac, check out the desired revision and run:

```sh
ssh my-server 'readlink -f ~/ShinyApps/cultr'
git rev-parse HEAD
bash scripts/deploy.sh my-server live
ssh my-server 'basename "$(readlink -f ~/ShinyApps/cultr)"'
python3 tests/server_acceptance.py my-server --live-read-only
```

Compare the published directory basename with the intended Git commit. The installer restores the pinned library, takes an online backup, rehearses migrations against a copy, checks the old rows and publishes an app-specific startup profile and release via an atomic symlink switch. The existing database remains at `~/.local/share/cultr/live/data/cultures.sqlite`. The shared server manages workers on demand. Refresh just Cultr with `ssh my-server touch ShinyApps/cultr/restart.txt`. The isolated acceptance instance retains its own DB and loopback port. [Deployment decision](docs/adr/0001-shiny-mcp.md)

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

### Return a recovered DB to service

Choose the snapshot by its backup time and the last expected operation receipt. Writes after that time require reconciliation. For local recovery, stop the worker, restore into a new file, then run `CULTR_DB="$restore_dir/restored.sqlite" Rscript --vanilla scripts/run.R` at the usual port. Verify inventory, history and a known request ID before resuming entry.

For the shared server, the live wrapper expects `~/.local/share/cultr/live/data/cultures.sqlite`. Use a maintenance window. Close Cultr tabs, pause MCP writers and hold the same deployment lock as the installer. In one Bash session on my-server, prepare the recovery beside the live data on the same filesystem. Set `snapshot` to the selected backup's absolute path.

```bash
set -eu
umask 077
root="$HOME/.local/share/cultr"
state="$root/live"
public="$HOME/ShinyApps/cultr"
exec 9>"$root/install.lock"
flock -n 9
site=$(readlink -f "$public")
test -L "$public"
test "$(dirname "$site")" = "$state/sites"
release=$(dirname "$(readlink -f "$site/src")")
work=$(mktemp -d "$state/recovery-XXXXXXXX")
mkdir "$work/recovered"
python3 "$release/scripts/copy-db.py" restore "${snapshot:?Select a backup}" "$work/recovered/cultures.sqlite"
CULTR_LIBRARY=$(Rscript --vanilla -e 'source(path.expand("~/ShinyApps/cultr/.Rprofile")); cat(.libPaths()[1])')
(cd "$release" && CULTR_LIBRARY="$CULTR_LIBRARY" Rscript --vanilla scripts/check-upgrade.R "$work/recovered/cultures.sqlite")
mv -T "$public" "$work/published-link"
```

Allow existing Cultr sessions to drain after withdrawing the route. In the same shell, run the following check. Repeat it if handles are listed. Investigate any inspection errors before proceeding.

```bash
command -v lsof
rc=0
lsof -nP +D "$state/data" >"$work/open-handles" 2>"$work/inspection-errors" || rc=$?
cat "$work/open-handles" "$work/inspection-errors"
```

Proceed when `rc` is 1 (no matches) and both files are empty. Keep the entire old directory together, including SQLite journals. In the same session:

```bash
test "$rc" -eq 1
test ! -s "$work/open-handles"
test ! -s "$work/inspection-errors"
mv -T "$state/data" "$work/before-recovery"
mv -T "$work/recovered" "$state/data"
touch "$site/restart.txt"
mv -T "$work/published-link" "$public"
```

From the Mac, run `python3 tests/server_acceptance.py my-server --live-read-only`. Confirm the expected culture and vial balances, one history chain and a known receipt via `get_operation_result`. Release the lock with `flock -u 9` on the server and resume entry. Retain the backup and the pre-recovery directory until reconciliation is complete. If the switch is interrupted, inspect the three directory locations before continuing. To revert a failed check, withdraw the Cultr link again if published, drain its workers, move the replacement data aside, return the retained directory to `$state/data` and republish the saved link. For a release rollback across a schema change, pair the earlier release with its matching pre-update backup.

## M4 verification and remaining limits

| Check | macOS local worker | Shared Shiny Server on my-server |
| --- | --- | --- |
| Concurrent tabs | Two Chrome tabs previewed changes at the same revision. One save succeeded. The other received a stale-preview error, saw the winning edit and saved a fresh preview. | Same result on the port 3838 user-directory route. MCP history contained exactly one winning feed and one subsequent reconciled feed. |
| MCP retry | Two independent Codex clients sent the same freeze draft and request ID. Both obtained the same receipt. One stock was created, and a different payload with the same key returned `CONFLICT`. | Same result. The same request ID and draft still returned the original receipt after restoring and reopening the DB. |
| Point-in-time recovery | A running worker was backed up, a marker was committed afterwards and a fresh worker opened the recovered DB at the same URL. The saved inventory, thaw provenance, history and receipt matched. The later marker was absent. | A temporary sibling of the live app used its deployed release and R library with separate synthetic data. Its route was withdrawn, workers drained, its data directory switched to the restored copy and the same URL republished. Chrome and Codex reopened it. |
| Access boundary | Loopback accepted Chrome and Codex. The worker port refused a connection addressed to the Mac's own LAN IPv4 address. Invalid Host and Origin requests were rejected. | The lab Mac reached the production URL. The shared IPv4 listener bound to all interfaces on port 3838. Production returned HTTP 403 for both an untrusted Host and an untrusted Origin. |

**Unverified network boundary.** The drill had no authorized client outside the lab or off VPN. External reachability, segment-to-segment ACLs and IPv6 filtering remain unverified. The host reported an active UFW service, but the session lacked permission to read effective rules. Application header checks establish which requests the app accepts. Enforcing intranet-only reachability also requires network controls. To close acceptance item A24, test the known port from an authorized off-network client, record the network position and DNS/TCP result, and correlate a denied connection with the applicable firewall or routing policy.

**Recovery scope.** Production received read-only client checks. The shared-server recovery switched a synthetic database. Replacing live records, recovery after host reboot or disk loss, and restoring from off-host media remain untested. After an uncertain write, retain its draft and request ID, look up the result, and retry that same pair if necessary. On a stale preview, reload the affected record and review a fresh preview before saving.

Repeat the M4 drills from the checkout. The shared drill creates and withdraws a unique synthetic app below the same user-directory route. Its files are removed after its workers exit. The Mac LAN address is optional and must belong to the test machine.

```sh
python3 tests/operational_acceptance.py --local-lan-address "$(ipconfig getifaddr en0)"
python3 tests/operational_acceptance.py --shared-server my-server
python3 tests/server_acceptance.py my-server --live-read-only
```

## Reproduce the checks

Run from the project directory. Unit/service tests require R packages from setup. Codex tests need the real CLI with app-server tool calls. Browser acceptance also needs Python 3, Node 20+ and Chrome. Set `CULTR_CHROME` to the executable on other installations.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); source("tests/test_calculations.R"); source("tests/test_service.R"); source("tests/test_boundary.R"); source("tests/test_m2.R"); source("tests/test_m3.R"); source("tests/test_external_thaw.R"); source("tests/test_form_time.R"); source("tests/test_passage_records.R")'
python3 tests/probe.py
python3 tests/acceptance.py
python3 tests/branch_acceptance.py
python3 tests/lifecycle_acceptance.py
python3 tests/forms_acceptance.py
```

To repeat the form checks on my-server, run `python3 tests/forms_acceptance.py --shared-server my-server` after deployment. It uses the deployed code with a separate temporary database on the shared Shiny Server. The runner removes the test route after its clients disconnect.

The local acceptance runner allocates a private temporary DB, starts and stops two R workers, drives the real Codex client and opens an isolated headless browser. It checks that a live Shiny page reflects MCP commits and that a reopened browser renders the recovered records. The JSON fixture contains synthetic data only.

For server acceptance, deploy `acceptance` in place of `live`. Run `python3 tests/server_acceptance.py my-server` to open a temporary SSH forward, run both clients, observe the old R worker exit via its systemd cgroup, and reconnect with Codex before opening Chrome. For manual phases, forward port 43839 on both ends. Use a fresh acceptance DB for the seed phase. The acceptance service has a 12-second worker idle timeout. On repeated runs, stop that service and archive its dedicated data directory before redeployment.

```sh
python3 tests/acceptance.py --test-url http://127.0.0.1:43839/acceptance/ --phase seed
# Allow the worker to exit after the last browser disconnects.
python3 tests/acceptance.py --test-url http://127.0.0.1:43839/acceptance/ --phase verify
ssh my-server systemctl --user stop cultr-acceptance
```

[Schema and assumptions](docs/data_dictionary.md) · [Executed tests and verification boundaries](docs/verification.md)
