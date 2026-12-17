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

`python3 tests/server_acceptance.py <ssh-alias>` passed at the real `/acceptance/` subpath through SSH. The first client was Codex. It created the masters, group and observation, replayed the commit and recovered the receipt. A live browser saw a subsequent external feed, completed its own registration and observation flow, and exposed the same fields to Codex. With no browser open, the initial worker disappeared from the acceptance unit's cgroup after its 12-second idle timeout. Codex then read the records through a new R worker before a fresh browser rendered the result. The direct SQLite check found two groups, two episodes, two observations, six events and ten committed operations. Integrity check returned ok and foreign-key check returned no rows.

Two deployment findings were incorporated. The server's R startup settings overrode the intended package search path, so the worker wrapper now starts R with `--vanilla` and validates its library before activation. Shiny Server creates its own WebSocket to R, so the browser now obtains a one-use ticket with its original Host and Origin before its session can access any records. HTTP checks passed for invalid Host and Origin, tickets without a matching Origin, media type, request size and method. Socket inspection confirmed a loopback-only listener.

## Original loopback deployment

The loopback service was checked with a browser and the MCP client.

The numeric, service and browser-boundary tests also passed in the deployed Linux worker library using disposable databases. Redeploying the populated acceptance instance created an online backup. All ten tables, including schema hashes, observation history and receipts, matched the updated database when the backup was opened separately. Its integrity and foreign-key checks passed. The existing system Shiny Server stayed active. During an intentional stop, the Shiny Server launcher closed its listener and returned 143. The user units accept that SIGTERM exit status as a clean shutdown.

## Original rollout verification boundaries

Recovery after a host reboot and unattended startup were not verified.

## Shared Shiny Server cutover • December 11, 2026

The application was also tested in a per-user Shiny Server directory.

## M2 local acceptance and deployment checks

The schema-2 service test upgrades a populated schema-1 fixture and replays its original accession receipt. G01 starts with five unidentified dishes. Harvesting one leaves four, and three occupied child wells get the next passage. Splitting the four into G02/G03 preserves the original episode and passage. Their treatments diverge. Identifying one vessel creates a singleton from that time onward. The original representative observation remains with G01.

The same suite tests a five-parent pool across two groups, a stale secondary-parent revision, an injected allocation failure and complete rollback, two seeding methods, fixed-reference follow-up allocation, overdraw rejection, stale suspension previews and uncounted passage with an identified source. Separate pure-function tests cover live, total, zero/missing viability, dilution, density and available volume.

On macOS, the M1 service and browser/MCP acceptance suites passed alongside the M2 tests. In the M2 browser scenario, Chrome performed passage, split, treatment and identification; the installed Codex client retrieved the records and committed a subsequent live-cell allocation. A fresh R worker recovered the same episodes and quantities. Both integration suites used disposable databases. See the [developer checks](reference/checks.md) for the current test commands.

Live deployment rehearses the migration on a separate copy of its online backup before switching the published release. The live read-only check requires the five new operation kinds to be discoverable over MCP.

## M2 on the shared Shiny Server

The installer backed up the database and verified the upgrade separately.

The numeric and M2 service suites also passed on Linux using the deployed R library and temporary databases. The service suite covered the five-dish scenario, receipt replay, rollback and reopen. A separate read-only comparison against the pre-update backup found the original rows and columns preserved across all ten schema-1 tables, including prior migration records. The live DB contained migrations 1 and 2, passed the SQLite integrity check and had no foreign-key violations. All synthetic writes ran against disposable databases.

The temporary test listener was retired after the shared route was checked.

## M3 local acceptance

The lifecycle test first ran against schema 2 and failed on the missing freeze operation. The completed suite migrated a populated schema-2 database, including a prior passage, allocation, relation, observation and receipts. All original table contents matched after migration. A freeze of one source dish produced four vials. A one-vial thaw left three, kept the source ancestry and started a separate two-vessel episode. A replay returned the same receipt. A concurrent preview became stale, overdraw was rejected and an injected mid-thaw error rolled back the child, balance and change counter.

Supernatant collection kept both vessels active. Two one-vessel cell harvests left one active vessel and then closed the group. Another group recorded disposal and a later note correction. Two amendments to the original parent's representative observation after a split preserved one measurement, its original 60% value, both replacements and the reason. The suite exercised unsupported correction fields/targets and stale correction previews.

On macOS, Chrome and the installed Codex client worked against the same disposable DB. Codex thawed one of four vials while the frozen inventory was open. Chrome displayed the new balance, thawed a second vial, recorded both sample types, ended the last vessel and corrected an end note and an observation. The online backup was taken with the worker running. A fresh worker opened a separate restored file and Codex recovered the two remaining vials, original and effective values, source relation, histories and receipt. The service suite also compared every table and read view with the restored DB, checked SQLite integrity and foreign keys and confirmed that later writes to the source left the restored balance intact. A second restore to an existing path was rejected.

The numeric, M1 service, browser boundary and M2 branching suites passed, as did the M1 and M2 Chrome/Codex scenarios. The production URL uses read-only acceptance checks.

## M3 on the shared Shiny Server

The installer backed up the database and verified the upgrade separately.

Read-only checks covered tool discovery, inventory and reference data.

## M4 operational drills • December 11, 2026

The same test driver exercised the Mac loopback worker and a temporary app on the existing Linux port 3838 user-directory route. The temporary app used deployed application revision `30e9a89`, the pinned server library and a unique synthetic DB. Two Chrome tabs submitted competing previews. Two independent Codex app-server clients submitted the same freeze. After a live backup and a later marker, both environments reopened the original URL against a restored DB. The read-back included the surviving source quantity, remaining vials, thaw ancestry, full fixture histories and the original request receipt. All rehearsal clients exited and the temporary server route and files were removed.

The M0 probe, the M1 through M3 local Chrome/Codex scenarios and the five R test suites also passed. The production route accepted the lab Mac and rejected invalid Host and Origin requests with HTTP 403. These checks cover the revised A24. Network reachability testing belongs to network operations. The [M4 summary](reference/checks.md#m4-operational-drills) records results by environment, recovery scope and repeatable commands.

## Responsive entry and external thaw • December 11, 2026

Chrome exercised the same counted passage at three viewport sizes on the local Shiny worker. The desktop form showed collection and seeding side by side. Each phone stage preserved the other stage's entries. All visible default inputs and the primary action fit inside the viewport.

| Viewport (CSS pixels) | Observed result |
| --- | --- |
| 1366 × 768 | The bottom of Preview changes moved from 1,598 px to 560 px from the top of the viewport. |
| 390 × 844 | The document width fell from 466 px to 390 px. Both passage stages, the two-destination preview, external thaw and registration fit the viewport width. |
| 320 × 568 | The collection and seeding actions ended at 545 px and 535 px. Both sets of default fields fit without scrolling. |

The form scenario switched between ratio and live-cell entry, changed the first destination to wells, added and removed destination tabs, and saved two destinations with different doses. A later seeding used the same suspension. A browser using the Tokyo time zone selected 10:15 EST on the lab calendar and Codex read back 15:15 UTC. The R tests also covered the missing and repeated local times at both daylight-saving transitions.

The browser recorded two externally supplied vials seeded into three flasks with unknown passage. A second thaw through the Codex client supplied a passage and returned one receipt on replay. Both records retained their origin and vial count. The frozen inventory stayed empty. The service test also reopened the external thaw from disk and checked that mixed external and registered stock parameters were rejected. All seven R suites, the M0 probe, the M1–M3 Chrome/Codex scenarios and the local M4 concurrency and recovery drill passed.

The phone checks used Chrome viewport emulation. Physical iOS and Android devices, their on-screen keyboards, and mobile Safari remain untested. Expanded optional fields or a long list of destinations can scroll inside the form while its footer stays visible.

The installer backed up the database and verified the upgrade separately.

The same form scenario then passed on a temporary sibling route using that deployed code and R library. It reproduced the viewport measurements above. The Codex client read back the browser's two seeding destinations, later seeding and external flask group, and replayed its own external thaw successfully. The synthetic route and database were removed after the clients disconnected. Production checks used reads only.

### Individual tracking, freeze quantities and counting volume

On December 11, 2026, Chrome exercised these forms on the Mac and on the shared server using release `95d3e97` with a separate synthetic DB. The identification form explained when individual tracking begins. Its preview left four of five dishes in the original group. A freeze preview showed two dishes harvested, three of five dishes still active, and three vials frozen. The source labels also matched well and flask cultures.

Entering 12.5 µL for counting showed 12.5 µL in both the preview and saved history. Codex read 0.0125 mL from the committed operation and measurement. The 5 mL fixture had 4.2875 mL available after counting and allocating 0.7 mL for seeding. The local branch scenario also verified that a blank counting volume stays omitted. All seven local R suites and the branch and lifecycle browser scenarios passed. The production URL passed read-only Chrome and Codex checks.

## Optional passage measurements and group labels • December 11, 2026

Chrome and the installed Codex client tested application revision `40f7807` on macOS and on a temporary sibling of the live Shiny Server route. Clearing a failed search restored the active list. Returning from the preview preserved both destinations, their doses, the sampling entry and the selected lab time. Editing a destination name produced a fresh preview and a single committed passage with the revised name.

A full passage kept the source label and produced a distinct group ID. Codex followed its parent IDs through two ended records and a new active culture. A target of 500,000 live cells in a 55 cm² dish saved after a warning, with unknown mL and density displayed as 9,091 target cells/cm². With a total concentration of 1,000,000 cells/mL and 80% viability, the preview calculated 0.5 mL for a 400,000-cell target. The whole-tube count stayed unknown. The observation slider saved 55% after one five-point keyboard step. Chrome used 1366 × 768, 390 × 844 and 320 × 568 viewport emulation. Physical phones were outside this run.

All eight local R suites passed, including migration from schema 3, rollback during label reuse, competing full-passage drafts, durable receipt replay and rejection of known impossible doses. Local M0, registration, branching, lifecycle and operational scenarios passed. Before publishing, the server installer rehearsed migration 004 on a backup and compared the original contents of all 21 tables. The live database then reported schema 4, SQLite integrity ok and zero foreign-key violations. Production Chrome and Codex checks were read-only. Form writes used a separate synthetic database that was removed after the test.

The shared-server operational drill also passed on schema 4. The losing tab retained its editable form after a concurrent commit. It submitted a fresh preview and saved the revised entry. Two independent MCP clients received one freeze receipt, and recovery at the original test URL reproduced the expected inventory, ancestry, history and receipt.

## Schema 5 · Windows local verification

R 4.6.2 with the 39 locked packages passed all nine R suites. The upgrade rehearsal and a read-only comparison after opening the development database matched the prior columns in all 21 pre-existing tables, with the new migration entry accounted for. SQLite integrity returned ok and the foreign-key check returned zero rows.

Chrome exercised the forms, branching and edits scenarios on loopback workers with separate synthetic databases seeded by local HTTP MCP requests. The checks included the three-character label threshold, full-parent reuse, conflicts across destination tabs, preset application, optional stock details and history edits. The forms scenario exercised 1366 × 768, 390 × 844 and 320 × 568 viewports. The development worker passed the read-only inventory check. This round covered local Windows operation only.

## Schema 6 · Windows local verification

All ten R suites passed. The inventory tests exercised corrected vessel balances, observations, repeated thaw draws, subsequent allocations, pooled parents, split totals, passage propagation and reference updates. An injected error in the audit insert rolled back the inventory change. Retrying the same request saved a single correction.

Chrome passed five scenarios on disposable loopback workers with synthetic data. The inventory scenario checked edits to reference entries, registration, passage, frozen stock and destination quantities. It also checked two unnamed lots frozen in the same displayed minute, formatted count inputs and retention of the display preference after reload. The other scenarios covered responsive forms, branch operations, record edits and competing tabs.

A migration rehearsal and a read-only comparison verified the upgraded database.

## Schema 7 · Windows local verification

All ten R suites passed. The passage tests covered correction of a split child sharing an episode, unchanged ancestors and siblings, identification, freeze and thaw, new destinations after correction and both primary and additional pooled sources. A cleared passage stayed unknown after reopening the database. Preview and committed audit entries identified the affected branch.

On synthetic databases, Chrome passed the inventory, editing, forms, branching and two-tab scenarios. The inventory scenario edited a new child through the History heading and checked the unchanged parent and sibling. Expanded history tables occupied over 85% of the panel width at 320, 390, 782 and 1366 px without horizontal overflow. The upgrade rehearsal and read-only comparison matched all original rows in 25 tables. SQLite integrity and foreign keys passed. The development worker passed the read-only inventory test.

## Schema 8 · Windows local verification

All ten R suites passed. Six Chrome scenarios on loopback workers with synthetic databases covered destination-specific history summaries, earlier records across splits and identification, automatic naming with saved and pending labels, collection without sample labels, volume units, edits and concurrent updates. The collection scenario verified that changing 250 μL to 0.5 mL retained both values and units in the edit history.

A migration rehearsal and a read-only comparison verified the upgraded database.

## Schema 9 · Windows local verification

All eleven R suites passed. The new tests check ordering before pagination, missing dates, retained group identity, corrections before and after a partial split, inherited history, a reported destination passage across subsequent seeding, and blank details with an intact audit trail.

Eight Chrome scenarios passed using temporary databases on loopback. The new scenario moved two of five units, confirmed the other three stayed in the source, checked all four sort orders, recorded a destination passage without changing the unknown parent, identified a single unit via Split and verified disposal after a missing-reason warning. The lifecycle scenario included a concurrent local MCP update.

A migration rehearsal and a read-only comparison verified the upgraded database.

## History navigation and observation inheritance · Windows

All eleven R suites and eight loopback Chrome scenarios passed. The tests cover observations inherited across multiple membership changes, corrections, same-second events, sibling transfers, chronological paging, inventory sorting, a three-level source history with Back and a label reuse button inside the active destination. The local read-only check distinguished two successive groups sharing the same label. No database migration was needed.

## M5 · Lineage timeline on Windows · December 12, 2026

The local Shiny timeline uses schema 9. The new R suite covers A27–A30 with a temporary in-memory database. It checks original observation scope and corrected values, exact and day-only records, unknown starts, same-second branch cutoffs, multiple contributors to a pool, additional seeding, stock links and external thaw. Rendering checks include source labels and start precision.

Headless Chrome exercised the Lineage page at 1366 and 390 px. A32 used an active destination and an ended parent with the same label. The test followed stable IDs from the list and History, opened the parent outside the search results, returned with the filters and Back trail intact and checked the ended inventory. The test also switched Ancestors and Family and exercised all four combinations of Observation and Medium change. The seven existing split/sort, branch, edits, inventory, collections, two-tab and form scenarios passed on separate synthetic databases.

The local development worker passed a read-only check of the inventory and a round trip through Lineage and History for every active group on the first page. The shared server was not tested.

## M5 · Family tree on Windows · December 12, 2026

For A31 the R tests compare the selected group, event owners and displayed group IDs in both views. Every source link has a matching tree connector, including pooled parents at different depths, shared ancestors and freeze/thaw. Headless Chrome on loopback exercised all four event settings, Ancestors and Family, switching in both directions, selection of a same-label parent, Back and a round trip through History. Layout checks covered 1366, 390 and 320 px. The narrowest screen kept the rightmost selected node in view after a round trip through Timeline. No migration or new dependency was needed.

## Active culture layouts and display options · Windows · December 12, 2026

The local Chrome scenario checked the grid and Options at 1366, 798, 390 and 320 px. It checked the usable width and hit targets of the format selector, Escape and focus return, layout and number format preferences across reloads, inherited observations, group selection by card, switching layouts with a selection below the fold, search, sorting and a round trip through Lineage. The layout controls stayed hidden in the ended and frozen inventories.

All twelve R suites passed, including UTC offsets on both sides of the New York daylight-saving transitions and fractional offsets. The inventory, split/sort, Lineage and form scenarios also passed with disposable local databases.

## M6-1 through M6-4 · Plans on Windows · December 12, 2026

All fourteen R suites passed. The two planning suites cover optional dates and times, overdue status, group assignment, bulk edits, duplication, schedule history and Undo. They also check that stale revisions and failed record saves leave the schedule intact, that replay avoids duplicate changes and that deferred items remain available for review.

Eleven Chrome scenarios passed on loopback with temporary databases. The Plans scenario exercised a single unnamed item from Cultures, shared planned groups, undated tasks, moving and undoing, copying a date range, editing, cancellation, restoration and view preferences across reloads. Layout checks covered 1366, 798, 390 and 320 px. The record-linking scenario covered starting in either workspace, attaching an existing record and routing pending items after a split.

A migration rehearsal and a read-only comparison verified the upgraded database.

## Planning dates and passage destinations · Windows · December 12, 2026

All fourteen R suites and eleven loopback Chrome scenarios passed. Calendar opened with 14 days and retained the 28-day view across a reload. The editor tests duplicated a two-date task, removed one date from the copy and saved three items. Completing one of the original dates left the other pending. The scenarios checked name conflicts with Cultures, saved plans and draft rows, along with explicit reuse of one placeholder. Layout checks included 320, 798 and 1366 px.

A synthetic passage opened with two proposed labels. Preview kept the follow-up on its planned group by default. The test assigned it to the second destination after editing its label. Separate transaction tests verified rollback for stale follow-ups and retained the original destination labels in schedule history. The schema 11 migration rehearsal and read-only check after upgrading the local database matched the prior contents of all 30 tables. SQLite integrity and foreign key checks passed.

## Plans visibility, menus and item choices · Windows · December 12, 2026

Six Chrome scenarios passed with disposable local databases. A58 checked both default states, filtering across Calendar, Agenda and By plan, selection changes, visible-only duplication and progress. A59 checked pointer clicks inside and outside a schedule item, dragging from inside to outside, dismissing schedule history and keeping an editor open. The grid scenario checked More actions and keyboard focus after Escape. A60 checked that all 13 item kinds remain available and that a selection outside the five shortcuts survives duplication and editing. Existing record links, forms, branching and collection scenarios passed. No database change was needed.

## M6-5a · Templates and postponement · Windows · December 12, 2026

All sixteen R suites and thirteen loopback Chrome scenarios passed. A61 and A62 covered shared roles, confirmed group assignments, new and existing groups, relative dates, free text, an undated single task, draft editing, duplicate names, stale selections and archiving. A63 covered both start rules, separate plans with identical names, preview cancellation, revised day counts, schedule history and preserved local times. The transaction tests rejected a changed selection, a newly added item and a nonexistent daylight-saving time. A simulated failure on the second write rolled back the entire shift and its history. Layout checks included 320 px.

A migration rehearsal and a read-only comparison verified the upgraded database.

## M6-5b · Schedule checklists · Windows · December 12, 2026

The `plan-print` scenario used a temporary database and local Chrome. A64 covered a browser date different from the lab date, inclusive ranges, duplicate plan names, selection across views and undated items. A65 checked the default options, completed and canceled items, literal text in titles and notes, destinations, empty results, selection and unchanged schedule state. The preview fit at 320 and 1366 px.

For A66, Chrome printed 17 items with long notes to four portrait pages on each paper size. The preview and PDF page counts agreed. The test checked page dimensions, date headings, row order, footer numbering and the return to the preview. Rendered PDF pages showed intact entries and the print time. No physical printer was used.

All sixteen R suites and the five existing Chrome scenarios for Plans, links, templates, postponement and the culture grid passed. The local development worker passed a read-only inventory and Plans check. SQLite integrity and foreign keys passed with no schema change. Verification stayed on loopback.

## Planned quantities and culture headings · Windows · December 12, 2026

Seventeen R suites and fifteen Chrome scenarios passed locally. A67 checked a planned quantity, an edit and a different actual quantity saved without a reason. The selected group's heading reflected the saved record. The planned values remained in schedule history.

A68 covered entering quantities from either workspace, selecting among pending items, matching reordered labels, adding a missing destination and preserving fields left unspecified. Checks included both vial content formats, a zero percentage, μL, count formatting and printing with notes hidden. The editor fit at 320 and 1366 px. The R tests checked validation, template rows, copies, routing, stale revisions and migration from schema 12.

A migration rehearsal and a read-only comparison verified the upgraded database.

## Culture card timestamps and actions · Windows · December 12, 2026

All seventeen R suites and five local Chrome scenarios passed. The grid test checked known and unknown passage numbers, action labels and icons, separate Feed and Treat timestamps and inheritance across a split. The lineage test checked the identification boundary and corrected records. Chrome checked the action menu and cards at 320, 390, 798 and 1366 px. The branch, planned quantities, split and sorting, and form scenarios also passed. The local app showed the same treatment time on the card as in History, with year and seconds omitted on the card. No database migration was needed.

## Treatment entries and action icons · Windows · December 12, 2026

All eighteen R suites and six local Chrome scenarios passed. The tests covered repeated treatments at the same time, backdated entries, individual edits and their audit records, membership boundaries and linking a single scheduled item. The legacy cases covered empty and populated initial conditions, automatic copies and matching names explicitly entered at a destination. The grid and list showed the latest two dated treatments. History retained the full sequence.

Chrome checked the action icons, the treatment preview and the history heading. All test writes used temporary databases. The local Shiny app showed an existing treatment once in the source history and omitted the automatic copy from the successor card. No migration or rewrite of existing records was needed.

## Performed dates and Lineage edits · Windows · December 12, 2026

All nineteen R suites passed. The date tests covered typed minutes, quarter-hour choices, both daylight-saving transitions, exact midnight, date-only records, same-day ordering and reopening the database. A time correction moved a day-only transfer within the same day. A later exact record in the destination limited further changes. The preview left the original ordering intact.

Eleven Chrome scenarios passed on loopback using temporary databases. Checks included a date-only treatment corrected to a typed time and back, Passage preview in a browser using a different zone, active filter highlighting, source quantity limits, linked schedule items, inventory edits, collections, group transfers and Lineage edits. Timeline and Family tree retained focus and filters while editing. Layout checks included 320, 390 and 1366 px.

A migration rehearsal and a read-only comparison verified the upgraded database.

## Compact cell counts · Windows · December 12, 2026

Four local Chrome scenarios passed. The tests checked the thresholds at 1,000 and 1,000,000, exact conversion of 1,000,001, lowercase input, malformed suffixes, corrections, format persistence after reload and the printed checklist. The schedule editor accepted K and M for cell counts and rejected a count suffix on a split ratio. The local app retained the selected format when the fourth option appeared. No database migration was needed.

## Plate counts · Windows · December 12, 2026

All 19 R test files passed. The schema 15 rehearsal preserved the original rows in all 33 tables of the local backup. A separate migration fixture verified that an older group still reports its original well count and that new groups and destinations cannot use a retired well reference.

The local Shiny session offered Dish, Plate and Flask in Reference data. Register group preserved the entered quantity when switching from Plate to Dish and back. Both the count label and the per-unit label followed the selection. Passage kept the source label independent of the destination, and the schedule editor showed plate units for a planned registration. The only saved change was an audited unit correction for an unused local reference. No test groups or plans were saved.

## M7 historical comparisons · Windows · December 12, 2026

All 20 R test files passed. The comparison tests cover clone boundaries, reused labels, corrected readings, inherited records, missing starts, date precision, navigation and groups with more records than one History page. A Shiny server test checked that selecting a shared point keeps the viewed group separate from the original record owner.

Both Node tests passed. The matching checks cover inclusive tolerances, priorities, missing values and incompatible quantities. The chart checks cover shared observations, successive splits, legend emphasis, event visibility and the chooser for overlapping records.

Local Shiny checks covered list and grid entry, History and Lineage navigation, responsive layout, filtering, expansion, clearing selections and preference persistence. On a disposable database copy, two selected groups had six and five observations with three in common. The chart showed eight distinct points. Editing a shared reading updated the chart and left an audit entry in History. The local development database was unchanged by this edit. No private LAN deployment was exercised.

## M9-1 record export · Windows · December 13, 2026

All 27 R test files and both Node tests passed. The new R checks used in-memory SQLite databases and exercised extraction with writes disabled. They covered shared histories beyond the History page limit, passage depth on multiple paths, transfer cutoffs, unrelated branches, corrected quantities, field exclusions, directly linked completed items, lab-local dates and Markdown escaping. An earlier snapshot produced identical files after subsequent edits.

All 15 local Shiny browser scenarios in `tests/forms_acceptance.py` passed. The export scenario covered History, nested source History and Compare with a filtered selection. It checked the 320 px layout, field preferences after reload, invalid passage limits, preview counts, both downloads and unchanged source history.

On a separate copy of the local demo, selecting all 11 groups, all ancestors and all optional fields produced 50 distinct records and five lineage links. The preview total matched the JSON record count and every record ID appeared in Markdown. The export uses the existing schema. No private LAN deployment, AI provider or new MCP review endpoint was involved.

## M9-2 MCP review · Windows · December 13, 2026

All 29 R test files, both Node tests and all 15 local Shiny browser scenarios passed. The search tests covered active and ended groups, reused labels, corrected passage numbers, missing values, inclusive bounds and a 23-hour lab day. The review tests checked field exclusions and late plan links, including changes that leave the operation counter unchanged.

The local Codex client discovered seven tools on one endpoint. In `tests/review_acceptance.py` a second SQLite connection observed no commits from summary or page requests. A change to an unrelated group allowed paging to continue. A correction that preserved the number of records returned `CONFLICT` on the next request. A fresh read returned the corrected value. The existing `tests/acceptance.py` checks also passed across a worker restart.

On a separate copy of the local demo, all 11 groups, five lineage links and 50 records matched a Shiny JSON download with all fields and ancestors selected. Eight MCP pages with a limit of seven reproduced the same records in the same order. The guide, selection, format version and time zone also matched. No private LAN deployment was exercised.

## M10 backup and restore · Windows · December 13, 2026

All 31 R test files, both Node tests, the 15 local Shiny scenarios in `tests/forms_acceptance.py` and both existing MCP suites (`tests/acceptance.py` and `tests/review_acceptance.py`) passed. The mock Shiny session emitted its existing warning about request simulation.

The storage checks covered committed WAL data, empty and unchanged databases, elapsed intervals, retention after verification and recovery from failures. Restore tests rejected damaged files, unexpected schema objects, stale comparisons and unavailable recovery storage. They verified migration on a copy, stable row ordering, receipt replay and cleanup after a competing writer. In a separate disk-full simulation, the transaction rolled back and a later attempt succeeded.

`tests/backup_acceptance.py` passed on two disposable loopback installations. MCP writes alone created no backup. The first browser visit backed up the data. The browser downloaded a manual backup, rejected a stale comparison after a second tab saved a record, restored an uploaded file and recovered the later record from **Before restore**. The other tab required a reload. MCP could read the restored data and had to preview the pending operation again.

With backup storage blocked, the warning survived a record save and a page reload. **Retry now** cleared the warning after storage became available. On a separate demo copy, reopening the app kept one automatic backup. The backup page returned to Plans and fit a 320 px viewport. No private LAN deployment was exercised.

## M11 Help and tooltips · Windows · December 13, 2026

All 32 R test files, both Node tests and all 16 local Shiny scenarios in `tests/forms_acceptance.py` passed. The mock Shiny session emitted its existing request simulation warning. The local `tests/backup_acceptance.py` and `tests/acceptance.py` checks also passed.

The Help scenario verified contextual navigation, glossary links, History filters, scroll position and return to an incomplete multi-destination Passage and a three-item schedule without saving. A brief hover showed no hint. A pause displayed one hint, Escape dismissed it and Compare markers still displayed record details immediately.

On a separate copy of the demo database, Chrome opened all 43 topics in nine chapters at 1366 px and with touch emulation at 320 px. Each target heading was in view and the articles fit horizontally. An unsaved registration label survived the round trip in both layouts. No private LAN deployment or physical mobile device was tested.

## M11 on macOS and a Shiny Server instance · December 13, 2026

Application commit `74c73c8` ran on Apple Silicon with macOS 26.7.3 and R 4.6.1. All 32 R test files, both Node comparison tests and all 16 Chrome scenarios in `tests/forms_acceptance.py` passed. The Codex MCP probe, acceptance and review suites passed, as did the branch, lifecycle, operational and browser backup suites. These exercised writes and reads across worker restarts, paged review, draft preservation, concurrent edits and restore using disposable databases.

The installer backed up the database and verified the upgrade separately.

Read-only checks covered tool discovery, inventory and reference data.

## M12 local verification

These results describe the development build before the database reset. See the [current format checks](#fresh-database-format) for the current build.

Windows, December 13, 2026. R 4.6.2, SQLite schema 21, local Shiny workers and disposable data. The [current browser runner](reference/checks.md#browser-checks) covers 15 scenarios. All 15 passed, including the Help scenario run separately. Both Node comparison tests and 39 R test files passed. The R checks covered the local application suites except the separate HTTP boundary test. Affected cases were repeated after fixes.

| Stage | Checks and results |
| --- | --- |
| M12-1 | Verified the optional browser operator across reloads, direct saves, preview and return to an unfinished form. Checked standalone notes, an unset observation, 0%, clearing a value and atomic paired records. Tested single and multiple destinations, omitted amounts, stock warnings and group quantities. |
| M12-2 | Checked date grouping, filtering, jumps, inherited records and grouped edits with separate performer and editor. Tested removal of a saved destination, blocked dependencies, stock and culture balances, correction conflicts, voided history and reopening exactly one linked item. An edit to a Feed now updates dependent Split groups while retaining later independent entries. |
| M12-3 | Verified collapsed schedule rows, error expansion, multiple dates, the time preference, assigned quantities, List grouping, past items, actions, duplication, postponement and printing. Anonymous destinations on separate dates or duplicated rows get independent IDs. |
| M12-4 | Created drafts from group and source History, including corrected entries, standalone notes and separate paired operations. Verified calendar gaps, weekday labels, default and overridden assignments, selected and sibling destinations, and follow-up links after reordering. Canceling the draft left inventory and schedules unchanged. |
| M12-5 | Checked retirement of template commands and preservation of existing snapshots through backup and restore. Verified six equally weighted Compare fields, preference migration, inclusive tolerances and missing values. Checked Export summaries and downloads, including omission of treatment details from corrections when disabled. |
| M12-6 | Updated Help and tooltips. Checked desktop and narrow layouts, glossary links and unsaved form state on returning from Help. Rechecked the registration search filter after renaming a group and required Preview after removing a saved destination. |

**Upgrade and recovery.** In a separate local rehearsal, synthetic databases from versions 1, 2, 3, 4, 9, 12, 14, 15 and 16 opened at version 21. Event order, correction and void behavior, reopen and SQLite integrity checks passed. Versions before 16 used the current migration runner with historical SQL and record writers because the older file digest helper failed on this host. Version 16 used its original loader and writer. The backup rehearsal in `tests/test_m3.R` compared 35 tables, restored to a separate file and refused to overwrite that file.

**Scope and limits.** This run used synthetic records on loopback. It did not exercise the shared server, network isolation, the external Codex CLI, physical mobile devices or large workloads. Browser tests for earlier releases remain historical checks. Existing structural records retain their original transfer dates and source links during corrections. Renaming a branch destination or changing its vessel type is blocked when dependent records or active schedule links would be affected.

## Fresh database format

Windows, December 13, 2026. Local Shiny, R 4.6.2 and fictional data. These checks supersede the earlier upgrade rehearsal. This release starts from a single schema and accepts only current-format databases and backups.

- Checked empty initialization, reopening saved data, rejection of unrecognized application IDs and versions without changing file contents, and SQLite integrity. Verified current-format backup, restore and rollback on disposable databases, including rejection of invalid snapshots and preservation of committed receipts.
- Exercised the local browser runner across routine entry, edits, inventory, two tabs, split and passage, History, Lineage, Compare, export, schedules, links, date shifts, printing and Help. Tested the action menu at phone widths. For separate lifecycle and live refresh checks, a second local R process supplied the external writes.
- Created the [display demo](../README.md#demo) from scratch through the service. Confirmed six active groups, two ended groups, two stocks, a linked completed item and seven pending items. In the browser, followed A04 through A02 to A01, checked the frozen inventory and opened the calendar.
- No shared deployment, network boundary verification, external Codex client or physical device was part of this run.

## M12 regression checks

The local Windows run used 27 R test files and six Shiny browser scenarios (`compare`, `lineage`, `history`, `edits`, `inventory` and `plan-links`). Each browser run used a temporary database on loopback.

- Removed the group shown in Compare and continued with a different group. Simulated removal from another session while Lineage was open. Checked that passage edits appear only on the affected branch and shared edits remain visible.
- Changed the start of a secondary source and the count time on a date-only record. Verified that dependent records retained their date precision and that conflicting edits failed in both preview and commit.
- Closed a group through a history edit and checked pending items, routing to active successors and rollback on a stale selection. Verified that Keep accepts a completed proposal's name while pending follow-ups still reserve it.
- Verified that voiding a later record preserves passage edits, withdrawn registrations retain their corrected details and changing the vessel on a thaw updates the unit in History.

## M12 redundancy checks

Ran 26 R test files and seven local Shiny browser scenarios (`inventory`, `edits`, `branch`, `history`, `history-plan`, `plan-links` and `compare`) with synthetic records. The counts below measure calls and returned rows on these fixtures. They do not measure elapsed time.

- A Shiny quantity edit reconciled inventory once during review and once during save, down from twice at each step. Review left the original quantity intact and reported the same effects as save. Invalid batches still rolled back.
- Creating a schedule from five selected records returned five events. Reading one record for withdrawal returned one. Both paths skipped the parent list and enforced branch visibility.
- A manual link read the current plan item once and the saved revision once for history. Move, cancel and restore followed the same pattern. A stale link was rejected.
- Compared with `87fbc43`, preparing a Passage preview used 8 SQL reads instead of 13 for one source and 13 instead of 18 for two. Both cases returned identical plans and source revisions. Checked the dedicated branch editor and the MCP quantity correction paths.

## Input, navigation and library checks

Ran all 40 R test files and the 25 scenarios in `tests/m12_acceptance.py` on Windows with R 4.6.2, local Shiny and synthetic data. The browser checks used Chrome at desktop and phone widths. The two backup checks that needed normal Windows file permissions ran outside the sandbox on disposable databases.

- Verified that an impossible date, a partial date and a blank required date leave the form open for correction. Checked direct entry, calendar selection, switching to Now, and the start date in Plan from history. An unfinished numeric edit reopened its collapsed section. Clearing the field intentionally saved the deletion.
- Cleared inherited destination values in the browser and checked that omitted service fields still inherit. Verified independent changes to multiple destinations.
- Checked Grid as the initial view, a saved List preference, inventory scroll position and phone navigation. Reviewed filtered selections in group and source History. Followed View plans to dated and undated items and checked Today in the mobile calendar.
- Exercised Shiny messages for Plans, History, Compare, export and backup, including restoration across two tabs. Checked vector-bound writes and transaction rollback in edit, withdrawal and scheduling workflows.

## M12 database reset on macOS and a Shiny Server instance · December 14, 2026

The local checks used a fresh database.

The format reset was also checked on a separate server instance.

On temporary routes with separate databases, the deployed Linux worker saved registrations, splits, passages, edits and withdrawals. Codex read the saved records. The recovery drill verified a concurrent edit conflict, replay of a single write and recovery of inventory, history and receipts at the backup point. Narrow layouts used Chrome viewport emulation.

The form checks exposed two interaction issues. The transparent margin of a Shiny notification could intercept a click on Preview. Also, after typing a new group label, the previous suggestion could still be chosen while the browser waited for a server response. The notification margin now passes clicks through, and the New suggestion is disabled while its source label differs from the input.

## Compare cell density · December 14, 2026

Verified on Windows with R 4.6.2, local Shiny and Chrome at desktop and phone widths. All checks used synthetic data or disposable copies of the bundled demo.

- The R comparison tests covered split inheritance, partial passages, pooled counts, missing inputs, zero, date precision, reference edits, corrections and voids. Both Node comparison suites passed.
- The Chrome density scenario opened a destination seed, edited the source passage and checked that the source point moved while the destination target stayed fixed. The Compare, match fields, Help, export and backup scenarios also passed.
- In the updated demo, A02 and A03 have paired readings. A04 shares A02's seeding point. Confirmed both time axes, all four count formats, selection, emphasis and chart expansion across metric changes. No LAN deployment was involved.

## Cell density, schedule previews and resets on macOS and a test server · December 14, 2026

On macOS, all 44 R test files, both Node comparison suites and all 26 Chrome scenarios passed. Chrome opened the default installation on port 4317. The installed Codex client verified receipt replay and reads after a worker restart.

The original shared deployment layout omitted the packaged demo database, which prevented **Load demo data** from opening its review dialog. Release `c64f17c` includes the file in each shared app directory. On isolated routes using the deployed release, Chrome verified the two-step demo reset, a density correction and schedule previews. The reset review matched the ten groups in the bundled demo, and Codex read back its six active groups.

The before and after checks agreed. No record changes were detected.

## Display themes · December 14, 2026

Local Shiny and Chrome checks on Windows covered Light, Dark and Auto, reloads, cross-tab updates, changes to the system preference while editing and the fallback when browser storage is disabled. Checked Options down to 320 CSS pixels, both charts, the calendar, forms, Help, export and backup using disposable data. The schedule preview and printed pages retain a white background.

## Theme, density and undated plans on macOS and a test server · December 14, 2026

Application commit `8e832e1` passed all 44 R test files, both Node comparison suites and all 27 Chrome scenarios on macOS 26.7.3 with R 4.6.1. Chrome opened the default local installation on port 4317. The Codex branch and probe suites verified writes, idempotent replay and reads after a worker restart.

The hosted UI passed the theme selection and cross-tab checks.

The before and after checks agreed. No record changes were detected.

## Refreshed demo and application icon on macOS and a test server

Application commit `523fedb` passed all 44 R test files, both Node comparison suites and all 27 Chrome scenarios on the Mac. A disposable copy of the bundled demo opened on port 4317. Chrome and Codex read the inventory, and the MCP branch and probe suites verified receipt replay and persistence across worker restarts.

Browser and MCP checks agreed on the generated demo inventory.

Chrome loaded the same icon in the tab and both app headers and showed Light on first use with a dark system preference. On the live MCP endpoint, Codex found the four active groups C02, H11, H13 and U01. The documented HEK999 (Demo) filter returned H11 and H13. The ancestor review for H13 returned ten records across H10, H11 and H13.

## Generated demos and record corrections on Windows · December 14, 2026

Local Shiny checks used disposable databases. The browser showed the same demo date in both confirmations, displayed H13 on today's calendar and reloaded a second tab after reset. Canceling left the original data intact. Restoring the **Before reset** backup recovered it after replacement.

With a simulated New York clock, a preview made just before midnight on January 31, 2027 retained that date when confirmed on February 1. Generating a new demo on March 16 kept four active groups and moved the first pending item to March 16. The command-line generator refused to overwrite an existing database.

Regression checks covered bulk date changes, copied destinations, renamed sources and stock, and the time order of notes around a date-only split. Browser checks also covered History, Lineage, Compare and export.

## Generated demos and record corrections on macOS and a test server · December 14, 2026

Application commit `fdc1766` passed all 44 R test files, both Node comparison suites and all 27 Chrome scenarios on macOS. The command-line generator created a temporary demo that Chrome and Codex opened on port 4317. The MCP branch and probe suites also passed across worker restarts.

On a disposable route using the deployed Linux release, Chrome exercised schedule previews, bulk date shifts and copied destinations. Five Linux R regression suites covered branch corrections, event ordering, export fields, branch visibility and form times.

Browser and MCP checks agreed on the generated demo inventory.

## Observation entry, plan lists and Compare on macOS and a test server

Release `fdc1a94` passed all 44 R test files, both Node comparison suites and all 27 Chrome scenarios on the Mac. A newly generated demo opened on port 4317. The local Codex tests covered writes, request replay and reads after restart.

Browser and MCP checks agreed on the generated demo inventory.

Three concurrent browser checks on disposable server routes timed out while waiting for the initial fixture. Each passed when run sequentially after seeding and verifying its fixture through MCP. They exercised observation input validation, scheduled record links and Compare controls.

## M14-1 shared search and separate gateway check on Windows

All 57 R suites passed using temporary databases. The [search tests](../tests/test_search_records.R) compared direct and MCP dispatch under SQLite query-only mode. The [local MCP test](../tests/review_acceptance.py) checked discovery, field selection, corrections and read-only queries against Shiny. Chrome passed the Help scenario at desktop and phone widths on a rerun with the Windows default locale after an initial fixture timeout.

The generated demo returned the same four active labels in 97 bytes of JSON with `fields: ["label"]` and 3,656 bytes with the complete rows. These measurements exclude the MCP envelope.

A separately installed CLIProxyAPI 8.1.29 instance on loopback rejected an unauthenticated model listing and returned the model list with its local client key. A synthetic tool call through Chat Completions reached GPT-6 Luna and returned the expected answer after the client supplied a fictional result. This was an isolated HTTP check.

## M14-2 model connections on Windows

All 59 R suites passed. The [HTTP checks](../tests/test_ai_http.R) covered UTF-8, tool responses, redirection, timeout and cancellation. The [settings checks](../tests/test_ai_settings.R) used a simulated clock for fallback, expiry and manual recovery. Connection test approval is separate from permission to send questions and records.

The [Chrome scenario](../tests/ai_acceptance.py) used temporary databases and a loopback API fixture. During a delayed reply, the same tab, another browser session and an MCP read all continued to work. It also covered disabled AI, shared profiles, browser-specific selection, phone layout, external fallback approval, cancellation and removing the last model. The server URL, credential and key variable name stayed out of the browser.

Using temporary settings, the R client discovered 21 models through the separate loopback gateway and received “OK” from GPT-6 Luna for the fixed test prompt. No logbook records were sent.

## M14-3 context and record search on Windows

All 62 R suites passed on a full rerun. The first process exited unexpectedly during `test_mcp_edits.R` with Windows status `0xC0000005`. Three consecutive runs of the search loop and MCP edit tests also passed. The cause of the initial exit is unknown.

The [scripted browser check](../tests/ai_ask.mjs) distinguished the initial inventory from an explicit History selection. It retained H11 while awaiting permission on H13, then followed the conversation to H13, Lineage, Compare and Plans. An applied plan filter remained in the question context after the menu closed. A draft request was rejected and SQLite reported no changes to the temporary logbook. The Help and Plans view regression scenarios also passed.

The [server tests](../tests/test_ai_loop.R) read a corrected note on a subsequent question, rejected a write after reading an instruction in the note and checked search limits, expiry and cancellation. A separate live check used a new disposable database with two fictional groups and color names. GPT-6 Luna called `search_records` twice and returned the correct group and date for the requested color. No user records were sent.

## M14-4 conversation panel on Windows

All 63 R suites passed. The [navigation test](../tests/test_ai_navigation.R) reopened an archived group after two reuses of its label. A missing ID produced a notice and kept the current view intact. [Browser storage checks](../tests/ai_history.mjs) covered the ten-chat limit, app path separation, storage errors, deletion and saving turned off.

The [visible chat scenario](../tests/ai_chat.mjs) used Chrome, a new demo database and a scripted loopback API. Checks covered Light and Dark, the desktop panel and full screen, phone widths, separate permission to try an external model, retrying after switching groups, following a History link, reopening chats and deleting them. A private exchange stayed out of browser storage through reload and re-enabling history. The culture database was unchanged. The existing Help and Plans view scenarios also passed.

## M14-5 OpenAI-compatible API guide on Windows

Cultr loaded both JSON examples from the [setup guide](reference/openai-compatible-api.md). The hosted example matched the distributed template and required its key. The local example worked without one. PowerShell, Bash and R startup snippets passed syntax checks. The Help, AI settings, HTTP and read tool tests passed.

Chrome followed the Help links and exercised model discovery, the fixed test prompt and a record lookup using a loopback API and a disposable demo. The answer linked to H11 and showed 65% confluence. These checks used no live provider or deployed Shiny Server.

## M14 search and conversation regression checks on Windows

All 63 R suites and the three Node.js checks passed. The R run reported the Shiny mock session warning about simulated requests. Chrome also passed the Help, reference data, Plans views and backup scenarios.

The [inventory search tests](../tests/test_search_inventory.R) verified confluence for standalone and combined freezes, including voids, without copying it to a Thaw. The [read tool tests](../tests/test_ai_tools.R) retrieved recent treatments only when requested. The local Codex MCP client checked filtered searches before and after a correction.

The [conversation tests](../tests/test_ai_loop.R) distinguished archived names from reused labels and kept failed searches visible after unrelated results. A corrected request could clear its own warning. Longer Compare and Plans selections kept their counts through retries and browser storage.

Chrome showed the output-limit warning again after reopening a saved answer. From Backup, History opened the selected group's Lineage or Compare view with Cultures selected, including when Backup had opened over Plans. The same Cancel button worked during external confirmation and a delayed connection test.
