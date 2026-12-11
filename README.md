# Cultr

Cultr is a single-operator cell culture log. Register cell lines and vessel types, bring existing groups into the inventory, and record observations and feeds. Shiny and Codex use the same R service, SQLite transactions and durable request receipts.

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

## Codex MCP

Add the matching `[mcp_servers.cultr]` entry to the client configuration, or run the command below for local use. Select a single URL per registration. [Local configuration](config/codex.local.example.toml) · [Server configuration](config/codex.server.example.toml)

```sh
codex mcp add cultr --url http://127.0.0.1:4317/mcp
```

Use `get_reference_data`, `list_cultures` and `get_culture_history` to read. `preview_operation` accepts one `operation`. The operation kind is `register_cell_line`, `register_vessel`, `register_group`, `observe` or `feed`. Check the returned changes. Call `commit_operation` with the returned draft ID and a new request ID. After a lost response, call `get_operation_result` or resend the same draft and request ID. The built-in tool schemas describe all arguments. One example preview follows.

```json
{"operation":{"kind":"register_vessel","name":"Example dish","unit":"dish"}}
```

Preview and commit provide confirmation of intent. A trusted client can perform both. Every device or local process that can reach the trusted endpoint can read and write. Run this single-user deployment behind the specified loopback/SSH boundary. The app validates Host and supplied Origin, limits request sizes and result pages, and publishes only the six documented tools.

## Shiny Server deployment

The deployment script sends the checked-in release to the SSH host, restores its pinned library and restarts one user service. It requires a Linux host with Shiny Server, R, SQLite CLI, Bash, flock, tar and user systemd. App releases, per-instance DBs, backups and logs are stored separately under `~/.local/share/cultr`. [Placement decision](docs/adr/0001-shiny-mcp.md)

```sh
bash scripts/deploy.sh my-server live
ssh -o ExitOnForwardFailure=yes -L 127.0.0.1:43838:127.0.0.1:43838 my-server
```

Open [the lab deployment through the tunnel](http://127.0.0.1:43838/cultr/). MCP uses `http://127.0.0.1:43838/cultr/mcp`. The shipped service binds only to server loopback. SSH requires access to the lab host. No application login is involved.

For a read-only post-deployment check with Codex and Chrome, close any manual tunnel on port 43838 and run `python3 tests/server_acceptance.py my-server --live-read-only`.

Use `ssh my-server systemctl --user status cultr` to inspect, or replace `status` with `start`, `stop` or `restart`. To update, run the same deploy command at the desired commit. Updates take an SQLite online backup before restarting an existing instance. The production unit is enabled for the user's systemd manager. When lingering is disabled, availability after the last login ends depends on the host's user-manager policy. The command above opens a login session and its tunnel together. Keep that shell open while using Cultr and exit it when finished.

## Reproduce the checks

Run from the project directory. Unit/service tests require R packages from setup. Codex tests need the real CLI with app-server tool calls. Browser acceptance also needs Python 3, Node 20+ and Chrome. Set `CULTR_CHROME` to the executable on other installations.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); source("tests/test_calculations.R"); source("tests/test_service.R"); source("tests/test_boundary.R")'
python3 tests/probe.py
python3 tests/acceptance.py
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
