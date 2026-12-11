# Verification

## M0 • December 11, 2026

- Started with an empty checkout.
- Local macOS arm64, R 4.6.1, Shiny 1.14.0, httpuv 1.6.17, DBI 1.3.0, RSQLite 3.53.3 (SQLite engine 3.53.3), SQLite CLI 3.51.0 and Codex CLI 0.176.0-alpha.10.
- `python3 tests/probe.py` exercises the installed Codex client's discovery, list, preview, replayed commit and recovery after a worker restart. Both R processes and Codex threads use one disposable SQLite file; the probe starts without a browser.
- The numeric test was run before its implementation and failed at the missing module, as expected.
- Checked the R and Shiny Server prerequisites on a Linux host.

## M1 • Local

- Base-R tests passed for live and total input, missing or zero viability, a contradictory zero viability, single application of uncorrected dilution, one versus five harvested parents, six destinations, a fixed reference volume and rejection of excess allocation.
- The service test passed for a five-dish unidentified group, date-only start, unknown passage, a single scoped observation, a feed, scoped history, request replay, stale revision conflict, deliberate mid-commit failure with rollback and database reopen.
- The installed Codex client discovered exactly six tools. It created both masters, a group and a representative observation before the browser opened. Replaying the observation returned the same receipt.
- Headless Chrome displayed the restored five dishes and 60% representative observation. A subsequent external feed appeared in the open page without navigation. The browser also created both masters, a separate five-dish group, a single observation and a feed. Codex read the same quantities and observation fields with the respective channel recorded. A fresh worker and browser recovered both groups. SQLite integrity check returned ok with two episodes, two observations and six events.
- HTTP checks passed for invalid Host/Origin, unsupported protocol, media type, oversized request and unsupported method. No CORS allow-origin header was returned for rejected requests.
- The 39 locked packages were restored into an initially empty application library using the existing Mac package cache and CRAN. A repeat setup validated the versions and reported a synchronized lockfile.
