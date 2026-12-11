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

## Shiny Server acceptance • December 11, 2026

The acceptance instance used the committed application and a disposable SQLite database.

`python3 tests/server_acceptance.py my-server` passed at the real `/acceptance/` subpath through SSH. The first client was Codex. It created the masters, group and observation, replayed the commit and recovered the receipt. A live browser saw a subsequent external feed, completed its own registration and observation flow, and exposed the same fields to Codex. With no browser open, the initial worker disappeared from the acceptance unit's cgroup after its 12-second idle timeout. Codex then read the records through a new R worker before a fresh browser rendered the result. The direct SQLite check found two groups, two episodes, two observations, six events and ten committed operations. Integrity check returned ok and foreign-key check returned no rows.

Two deployment findings were incorporated. The server's R startup settings overrode the intended package search path, so the worker wrapper now starts R with `--vanilla` and validates its library before activation. Shiny Server creates its own WebSocket to R, so the browser now obtains a one-use ticket with its original Host and Origin before its session can access any records. HTTP checks passed for invalid Host and Origin, tickets without a matching Origin, media type, request size and method. Socket inspection confirmed a loopback-only listener.

## Original loopback deployment

The deployment checks passed on a separate server instance.

The numeric, service and browser-boundary tests also passed in the deployed Linux worker library using disposable databases. Redeploying the populated acceptance instance created an online backup. All ten tables, including schema hashes, observation history and receipts, matched the updated database when the backup was opened separately. Its integrity and foreign-key checks passed. The existing system Shiny Server stayed active. During an intentional stop, the Shiny Server launcher closed its listener and returned 143. The user units accept that SIGTERM exit status as a clean shutdown.

## Original rollout verification boundaries

Recovery after a host reboot and unattended startup were not verified.

## Shared Shiny Server cutover • December 11, 2026

The application was also tested in a per-user Shiny Server directory.

## M2 local acceptance and deployment checks

The schema-2 service test upgrades a populated schema-1 fixture and replays its original accession receipt. G01 starts with five unidentified dishes. Harvesting one leaves four, and three occupied child wells get the next passage. Splitting the four into G02/G03 preserves the original episode and passage. Their treatments diverge. Identifying one vessel creates a singleton from that time onward. The original representative observation remains with G01.

The same suite tests a five-parent pool across two groups, a stale secondary-parent revision, an injected allocation failure and complete rollback, two seeding methods, fixed-reference follow-up allocation, overdraw rejection, stale suspension previews and uncounted passage with an identified source. Separate pure-function tests cover live, total, zero/missing viability, dilution, density and available volume.

On macOS, the M1 service and browser/MCP acceptance suites passed alongside the M2 tests. In the M2 browser scenario, Chrome performed passage, split, treatment and identification; the installed Codex client retrieved the records and committed a subsequent live-cell allocation. A fresh R worker recovered the same episodes and quantities. Both integration suites used disposable databases. Repeat with the commands in the README.

Live deployment rehearses the migration on a separate copy of its online backup before switching the published release. The live read-only check requires the five new operation kinds to be discoverable over MCP.

## M2 on the shared Shiny Server

The deployment checks passed on a separate server instance.

The numeric and M2 service suites also passed on Linux using the deployed R library and temporary databases. The service suite covered the five-dish scenario, receipt replay, rollback and reopen. A separate read-only comparison against the pre-update backup found the original rows and columns preserved across all ten schema-1 tables, including prior migration records. The live DB contained migrations 1 and 2, passed the SQLite integrity check and had no foreign-key violations. All synthetic writes ran against disposable databases.

The temporary test listener was retired after the shared route was checked.
