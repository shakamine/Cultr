# Verification

## M0 • December 11, 2026

- Started with an empty checkout.
- Local macOS arm64, R 4.6.1, Shiny 1.14.0, httpuv 1.6.17, DBI 1.3.0, RSQLite 3.53.3 (SQLite engine 3.53.3), SQLite CLI 3.51.0 and Codex CLI 0.176.0-alpha.10.
- `python3 tests/probe.py` exercises the installed Codex client's discovery, list, preview, replayed commit and recovery after a worker restart. Both R processes and Codex threads use one disposable SQLite file; the probe starts without a browser.
- The numeric test was run before its implementation and failed at the missing module, as expected.
- Checked the R and Shiny Server prerequisites on a Linux host.
