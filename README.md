# Cultr

Cultr is a single-operator cell culture log for a trusted lab network. This repository implements the first two milestones of the December 11, 2026 handoff. The original handoff is in Japanese. The app, documentation and test fixtures are in English.

The M0 connection probe runs with `python3 tests/probe.py` from this directory. It requires R, Shiny, DBI, RSQLite, jsonlite and the Codex CLI. It only uses disposable synthetic data.

[Deployment decision](docs/adr/0001-shiny-mcp.md) · [Verification](docs/verification.md)
