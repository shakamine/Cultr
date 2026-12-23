# Verification

See [Developer checks](reference/checks.md) for reproducible commands. The results below describe specific builds using disposable data. Validate a hosted installation separately before relying on it. Keep site addresses, account details, operational counts and server logs in a private deployment record.

## 6.3.0 · Model settings and response times

The [loopback checks](../tests/ai_acceptance.py) covered effort selection, omitted defaults, rejected search settings, saved response times and optional server logs. In a separate slow-response check, the 10-second question limit stopped the second request. Retry restarted the counter and Cancel prevented a late answer from appearing. Response times remained visible with server logging disabled.

With a temporary demo database, GPT-6 Luna through an OpenAI-compatible gateway passed **Test search** at Low and High. Each question about H11 returned 65% and a History link in one lookup. The displayed times matched the server logs after rounding. The gateway reported zero reasoning tokens for both answers, so the effect of effort on internal reasoning remains unverified.

## M31–M33 · Current cultures and Ask Cultr

Local Shiny checks used disposable data and Chrome at desktop and phone widths. The [inventory scenario](../tests/inventory_lineage.mjs) covered grouping defaults and saved choices. The [chat scenario](../tests/ai_chat.mjs) switched between chat, Regroup, Help and a schedule without losing edits. A [loopback model](../tests/fixtures/ai_server.py) checked the submitted form, opt-out, one-question extras and Help lookup. Live model quality and physical phones remain untested in these checks.

The 6.2.0 follow-up checked **Plans → Record now → Ask Cultr** at both widths. The model received the original Regroup draft after the operator switched to End during confirmation. **Max** updated the reviewed and submitted quantity together. A schedule draft omitted both copies of a note-derived title until the operator enabled extras. The context test passed under both C and UTF-8 locales on Windows.

In a second pass, Escape preserved an unfinished schedule after a click on the full-screen chat title. Four plan actions kept the chat button. Moving from H11 to H13 in Observe / Feed returned H13's 59% reading, including with **Include form** off. **Keep as note** followed the notes setting. Checks also covered destination numbering after removal and across schedule items. In a separate Edit check, the confluence value matched the review after Enter and Space, and the submitted value matched the review.

After the modal and focus fixes, the preapproved external fixture received no attachment after a change of input method or a Freeze toggle with **Include form** off. In side-by-side chat, Escape preserved both the schedule name and the task after sending or selecting a reply. A separate delayed reply left focus in the schedule field being edited.

Switching from Freeze to Freeze & Passage kept the draft, unsent question and attachment opt-out on desktop and phone widths. New records started with attachments enabled. In separate Edit and Void checks, opening an earlier H11 observation from H13 returned H11's latest reading (65%). Opening H13 through a chat link over H11 returned H13's 59%. Closing the editor restored the underlying group's context.

In **Reuse in Plans**, an H11 item opened from H13 used H11's 65% reading through Preview. Mixed, unassigned and newly planned targets had no single group ID. Removing the first item left **Item 1 · Contents per vial** in both the review and the attachment. Separate checks covered History opened from Frozen stock and a filtered Plans view. Clearing **Include form** preserved the underlying page context and omitted the draft's selection.

Keep the read-only chat test separate from manual record previews. In a separate run, **Preview** created one temporary draft and **Cancel** left the saved record count unchanged. Opening **Edit** and **Void** then canceling advanced SQLite's `data_version` while the schema and every row in the SQL dump remained identical.

## M30 release candidate

Cultr 6.0.0 uses SQLite schema 3. The MCP response schema and export formats keep their own versions. The checks below used disposable data and did not switch a live installation.

- **Fresh installation.** On Windows with R 4.6.2, we ran setup in a copy containing only tracked files and an empty project library. All 40 package pins matched. Direct startup served HTTP 200 on loopback, MCP reported 6.0.0 and the new empty database passed the [schema and integrity checks](../scripts/check-db.R).
- **Upgrade and rollback.** The [cross-release test](../tests/test_upgrade.R) used Cultr 5.7.0 at `034d66e` to generate a schema 2 backup with all three retired fields, a corrected suspension reading and scheduled observations. The [converter](../scripts/upgrade-db.R) preserved every committed row and row ID apart from the three removed columns. It discarded an uncommitted preview and left the input checksum unchanged. Tests covered invalid inputs, interruption, schema equivalence, receipt replay, restore, editing, voiding, reopening the linked item and rollback with the original application and a copy of the original backup.
- **Application.** All 84 R suites and three Node.js checks passed. Shiny produced its usual mock HTTP request warnings. Eleven local Chrome scenarios covered initial use, backup, quick entry, suspension entry and comparison, planning, editing, export and Help. The separate [Ask Cultr checks](reference/checks.md#ask-cultr) used a loopback provider.
- **Docker.** The Linux AMD64 build passed the layer inventory and [offline checks](reference/checks.md#container-image). In a separate rehearsal, the 6.0.0 image converted a read-only backup from the previous 5.7.0 image into an empty volume. Both versions reported 12 groups, four active groups, 47 records and five remaining vials. The backup checksum stayed unchanged.
- **Source review.** The [M29 review](#m29-publication-review) covered the earlier history. We checked author and committer metadata through `ddca59e` (99 commits), scanned tracked files and reviewed the changes since that audit. Demo assets, example configuration and third-party notices were unchanged. The repository remained private with a single remote branch and no tags. Recheck the exact release revision and hosted assets before publication.
- **Independent reviews.** The upgrade guide now uses a separate Docker tag and volume for Cultr 6. The [managed server procedure](reference/upgrade.md#managed-shiny-server) accounts for the installer's fixed database path, deployment lock and rollback link. We checked the procedure against the scripts without deploying to a server.

## M29 publication review

The review covered the 98 commits through `4da4e96` on the only remote branch, plus the local M28 changes. The repository remained private. Repeat the review on the exact release revision after the v6 changes.

- **History and files.** We checked author and committer metadata, paths, text and configuration examples. We inspected all three historical demo SQLite files and checked 92 distinct PNG files for metadata and text using local OCR. No unexpected credentials, personal contacts or site-specific identifiers were identified. The maintainer identity and demo operator are intentional. Pattern matching and OCR can miss content. GitHub showed no tags, releases, issue or pull request threads, commit comments or Actions artifacts.
- **Access and AI.** The [security policy](../SECURITY.md) documents the trust boundary and private reporting route. We checked default local binding, MCP tool names and the read-only Ask Cultr subset. Local tests covered synthetic bearer keys, external consent including fallback, separate test approvals, request limits and opt-in server logs. These checks used a loopback API. We did not contact the reporting mailbox or test a hosted deployment.
- **Portability.** Chrome downloaded JSON and Markdown and checked field exclusions. An independent JSON reader and a CommonMark renderer opened a second demo export. The four selected groups and all 25 record IDs appeared in both formats. The [installation and recovery checks](#m28-installation-and-test-checks) cover schema 2. The v6 converter and release notes remain [M30 work](reference/roadmap.md#observation-simplification).
- **Source and image.** The source tree includes the [Cultr MIT license](../LICENSE) and the [Marked 17.0.5 notices](../src/assets/marked-17.0.5/LICENSE.md). A Windows checkout produced different line endings from the review tree. Rebuilding from the exact review files passed the byte-for-byte [image inventory](../tests/image_inventory.py) and offline restore checks. The Linux AMD64 inventory contained 72 R package records and 330 system package records across layers. All 40 locked package versions and declared licenses matched. We checked the bundled notices and build history. This local build has no release identity.

**Docker distribution.** The project ships the [build recipe and instructions](reference/container.md) only. The inventory does not establish redistribution rights. For example, fs 2.1.0 declares MIT in DESCRIPTION and refers to GPLv3 in COPYRIGHTS. Both notices remain in local builds.

**Independent review follow-up.** The [History planning test](../tests/test_history_plan.R) now checks all three follow-ups against the selected destination. Redirecting just one to the other destination in memory made the test fail as expected. The [R runner](../tests/run.R) restored the original lab time zone after both success and failure. The treatment and inventory edit suites passed in both orders.

Routine test entries now share a [recording helper](../tests/fixtures/record.R). Browser fixtures use the same R runner as the suites. Single and batch recording from Plans use one queue and the [specification](reference/specification-v0.1.md#linking-scheduled-operations-to-actual-records) now states when a reading completes a scheduled observation.

All 84 R suites and three Node.js checks passed. The mock session warnings described below recurred. We also ran 12 Chrome scenarios across all fixture sources, covering scheduled recording, quick entry, History, archive, suspension cultures, density and plan layouts. The rebuilt Linux AMD64 image passed the layer inventory and offline persistence and recovery checks.

## M28 installation and test checks

We cloned `4da4e96` from GitHub into a separate directory. On Windows with R 4.6.2, the original setup twice returned an empty package index for the cloud mirror and stopped with a subscript error. The main CRAN host returned the index and the pinned renv archive. With the M28 changes applied to the clone, [setup](../scripts/setup.R) used an empty project library and a separate renv cache. All 40 locked package versions matched. A second run installed nothing. The package versions and database schema stayed unchanged.

The [README startup command](../README.md#setup) served the Shiny page on loopback with HTTP 200. The new SQLite file passed [schema and integrity checks](../scripts/check-db.R).

All 84 [R suites](../tests/run.R) passed in the new checkout, including conversion from 4.4.0 and rollback. An initial run stopped when the sandbox denied hard link creation. We repeated the entire suite in a regular Windows temporary directory. Shiny warned that its mock session cannot fully simulate an HTTP request. Browser checks used real local Shiny workers.

The [browser runner](../tests/m12_acceptance.py) kept all 44 scenario names, scripts and fixture assignments. We ran nine scenarios covering every fixture source in the new checkout. These were `routine`, `quick-entry`, `history-plan`, `history`, `archive`, `suspension-groups`, `suspension-compare`, `density` and `backup`. The three Node.js checks and the [Ask Cultr browser checks](../tests/ai_acceptance.py) also passed. AI requests used a loopback fixture.

We built Linux AMD64 images under WSL2 for both the checkout and the revised setup. The [offline image checks](../tests/image.sh) passed with a fresh volume and across an update from an earlier local 5.7.0 image. They verified the eight tool names returned by MCP, active group IDs from `list_cultures`, container replacement, restart and clean shutdown. A second instance restored a populated standalone backup on a separate volume, preserved its own settings and rolled back to its previous data. The source instance still matched its original state.

## M27 Help and README

The [Help checks](../tests/test_help.R) verified chapter and topic targets, including links in the articles. The [Ask Cultr tool checks](../tests/test_ai_tools.R) retrieved all 50 topics and compared the text after JSON serialization. In local Chrome, [Help](../tests/help.mjs) linked the first steps to Observe and Reuse in Plans and preserved open drafts. The [loopback AI fixture](../tests/ai_acceptance.py) exercised separate text and search tests, consent, fallback and links from answers to Help.

We captured [11 desktop and phone pairs](../README.md#screenshots-on-desktop-and-mobile) in Chrome with a fresh demo, Light theme and the demo operator. The examples include two ready groups and two blank groups, H11 observations reused at days 0, 2 and 4, and a mock reply comparing H11 (65%) with H13 (59%). The capture left the demo records unchanged. A local Markdown preview at 1,180 and 390 pixels loaded all images side by side within each pair. These checks used browser viewports and a mock API.

## M26 workflow checks

Local Chrome ran Cultr 5.7.0 at `034d66e` and the M25 changes at `087f50c` against separate copies of the same fictional databases created by the earlier build. The desktop viewport was 1440 × 900 CSS pixels and the phone viewport was 390 × 844. These checks measure actions and layout in Chrome. They do not estimate time saved or cover physical phones.

| Check | Before M25 | After M25 |
| --- | --- | --- |
| Open an editable schedule from three filtered H11 observations | 5 actions, including the assignment dialog | 2 actions with **Select matches** and **Open new schedule** |
| Selected records after canceling that draft | 0 | 3 |
| Expanded H11 observation form body on desktop | 702 px | 565 px |
| Expanded H11 observation form body on phone | 751 px, 700 px visible | 605 px, fully visible |

The action count starts with **Reuse in Plans** open and the Observation filter applied. Saving after cancellation created exactly three pending items on the original H11 ID at Day 0, 2 and 4 in each run. Notes and times stayed blank. The collapsed form body stayed at 413 px on desktop and 441 px on phone.

For batch entry, we discarded an initial edit, recorded two distinct readings, included Feed on only one group and corrected its **Washed** flag. Both builds saved two observations, one Feed and one correction. The untouched third group gained no records. Only the selected 10:00 item completed. We checked the correction timestamp against each run's clock. The other compared fields included group IDs, performed dates, readings, group sizes and plan links. All copies passed SQLite integrity and foreign key checks at schema version 2.

Other local checks passed on the updated build.

- **First use.** Starting empty, the next action advanced from **Add cell line** to **Add vessel** to **Register group**. Canceling each form left the same action available. With only an ended group and frozen stock, the empty active view linked to both lists at both widths. The [inventory test](../tests/inventory_lineage.mjs) also cleared a zero-result search with the phone filters closed.
- **Entry.** The [browser checks](../tests/quick_entry.mjs) and [transaction tests](../tests/test_quick_entry.R) cover an invalid date, recovery, rollback and an explicit standalone note that leaves a planned observation pending. The [suspension scenario](../tests/suspension_entry.mjs) checks mixed drafts, viability and correction.
- **Planning.** The [History and Compare tests](../tests/test_history_plan.R) check day offsets and target IDs. The [planned quantity scenario](../tests/plan_amounts.mjs) checks single and multiple matches, manual overrides and removal of an added destination without losing the first entry or the chosen plan revision.

## Container image

For M24-1, Docker Engine 29.10.2 on Ubuntu 24.04 under WSL 2 built the [Linux AMD64 image](../Dockerfile) with R 4.6.2. The [offline check](../tests/image.sh) passed at startup and after restart as UID 10001. All 40 locked packages loaded, Shiny served the page, MCP listed eight tools and SQLite returned `ok`. A normal stop exited with code 0. The application directory matched the 135 expected files byte for byte.

In a separate loopback test, Chrome on Windows connected to the container, displayed an empty Current cultures page and opened Help. Ask Cultr was disabled by default. MCP returned an empty inventory. Direct R startup on Windows also passed the page, MCP and SQLite checks.

For M24-2, the [volume check](reference/checks.md#container-image) replaced a 5.7.0 container and separately upgraded a 5.6.3 instance to 5.7.0. The earlier test image used the 5.6.3 application with the same container launcher. Both used database format 2. After replacement and restart, the record revision, catalog, backup policy, checksums of three backup generations and synthetic AI preferences matched.

On a fresh volume, a standalone snapshot restored only the records and plans present at backup time. The destination retained its own settings. Its safety backup recovered the pre-restore state. The running worker's MCP inventory matched SQLite after both operations. The source volume was unchanged.

For M24-3, both [local port examples](reference/container.md) served the UI, issued a session ticket and returned the expected MCP inventory. A separate test mapped a custom browser port to container port 4333. The worker rejected unlisted hosts and origins. Chrome showed a 15:00 UTC record at midnight the next day in Tokyo. The [backup checks](../tests/backup.mjs) verified identical SQLite downloads through the normal and fallback paths, upload, two-tab restore and rollback. The Codex MCP client read the restored records, rejected a stale draft and saved a new one.

With no connection file, Ask Cultr was absent and MCP remained available. With synthetic credentials and a [loopback API](../tests/fixtures/ai_server.py), Chrome passed the [AI checks](../tests/ai_settings.mjs) including consent, fallback, Help, history links and responsive Shiny and MCP during a delayed reply. Server logs contained the expected searches without the fixture key or endpoint. The logbook revision stayed unchanged. These tests covered Linux AMD64 with disposable data. They did not exercise a live provider, a format conversion or ARM64.

For M24-4, the local Cultr 5.7.0 candidate used `rocker/r-ver:4.6.2` on Linux AMD64. The base index digest was `sha256:bb60d7b0725fd528a847fc8d5193c8c6c215e7b453cd6d5440627d6ee21984a4` and the AMD64 manifest digest was `sha256:e2efb8350ba94b94cb8da7bf25f296657a6845b4ffcd851982c6aaa4e22987e3`. The uncommitted rehearsal left the revision label empty. The build rejected an incorrect application version. Both the default build and candidate passed the offline check.

The [layer check](../tests/image_inventory.py) found 135 matching application files and no files under `/data` across 18 layers. The final system had 287 installed packages with copyright files. Including superseded versions and residual configurations brought the Ubuntu inventory to 180 distinct source and version pairs. All 564 files matched the [snapshot](https://snapshot.ubuntu.com/) checksums and each source descriptor's file list was checked.

The R inventory covered 14 base packages, translations, 15 recommended packages, two Rocker additions and 40 application pins. Local copies of R, the additional packages and the Rocker build scripts matched the expected versions. All 39 source archives retained by renv and all 37 Rocker scripts also matched the retrieved copies byte for byte. The [local build policy](reference/installation-options.md#m24-4--check-local-builds) applies. No image or source bundle was published.

After the M24 review, a test build used owner-only application and notice files, source directories with mode 0700 and a CRLF version file. UID 10001 could read the application and notices without write access. The build accepted 5.7.0 and rejected 0.0.0. The offline check also passed with the profile order reversed and a different recovery port. Replacing an auto-removed container with the same volume and `CULTR_DB=/data/lab.sqlite` preserved records, backup checksums, catalog settings and AI preferences.

## M23 · Ask Cultr 5.7.0

With a disposable demo, a [loopback model](../tests/ai_acceptance.py) and Chrome, the **Regroup** button opened the requested topic and remained available in a saved chat. The recording indicator fit a 320 px header. With browser history off, the server still logged the synthetic question, reply and search arguments. Raw search results, connection tests and credentials stayed out of the logs. The logbook remained unchanged.

[Server tests](../tests/test_ai_log.R) checked disabled logging, UTC retention and multiline text. A [simulated rate limit](../tests/test_ai_loop.R) between two searches preserved both model IDs and recorded the switch once. [Tool tests](../tests/test_ai_tools.R) confirmed that all 50 Help topics survived JSON encoding byte for byte on Windows with both UTF-8 and C locales. Live model behavior and hosted deployments remain unverified for this release.

## M17 suspension cultures

### 5.0.1

The patch opened a 5.0.0 demo database without conversion. The schema, all 32 tables and all 12 group histories matched. Compare returned the same data apart from the removed observation count. The 4.4.0 conversion and restore checks also passed. After a Shiny restart, both MCP response formats preserved fractional totals in searches of voided observations.

Chrome checks covered [editing one sibling from another's Compare view](../tests/density.mjs) and [changing the cell count format for overlapping Lineage markers](../tests/suspension_entry.mjs) in Timeline and Family tree. The latter checked tooltips and accessible names.

### 5.0.0

All 77 R suites and the three Node.js checks passed. A local HTTP MCP check registered a suspension group, saved a Feed with an observation and corrected its volume. The group summary, event search and saved receipt remained consistent after restarting Shiny.

The Windows development build passed the 4.4.0 to 5.0.0 rehearsal on temporary databases. The test used unmodified Cultr 4.4.0 from Git history to create the backup and verify rollback. The Cultr 5 converter left the format 1 backup unchanged, recovered missing label recipient IDs from the original receipts and preserved committed records and row order. The checks also covered interrupted conversion, committed request replay, schema equivalence with a fresh database and restore.

Local Shiny checks in Chrome covered [group settings and destination edits](../tests/suspension_groups.mjs), [mixed observation entry](../tests/suspension_entry.mjs) and [Compare](../tests/suspension_compare.mjs) at desktop and phone widths. The C01 and C02 demo showed six concentration readings and five totals. The missing volume omitted one total, while [service tests](../tests/test_suspension_readings.R) preserved a measured zero, corrected historical readings and checked exports, MCP and Ask Cultr. The checks used synthetic records and browser viewports. Live migration, physical phones and hosted environments remain separate deployment checks.

## M12 local verification

The Windows development build passed 15 browser scenarios, both Node.js comparison checks and 39 R suites. The scenarios covered routine records, draft previews, edits, voids, schedule links and Help. These checks preceded the change to a fresh database format.

## Database format and upgrades

The 4.1.1 to 4.2.0 upgrade check used a disposable 4.1.1 database containing Split, Passage, correction and Archive records. Opening it in 4.2.0 preserved the schema and contents of all 32 tables. The check covered restoring a 4.1.1 backup, committing and retrying an existing draft, editing older records, renaming a group, inheriting its label during a partial Passage, creating a new backup and reopening the database. SQLite integrity and foreign key checks passed. Keep a pre-upgrade backup for [recovery](reference/recovery.md).

## Browser and service checks

- For entry and navigation, verify grid and list views, Quick entry, treatment history, date-only records, planned quantities and related groups.
- For [Regroup](../tests/test_regroup.R), check a one-vessel rename and a split with a renamed remainder. Confirm that a standalone Rename keeps its pending items, appears once in History and adds no Lineage branch. Check former labels before and after [Archive](../tests/test_regroup_labels.R), including labels shared across passages.
- For [partial Passage](../tests/test_passage_remaining.R), check that a named backup retains its ID and only one destination inherits the original label. Verify a second Keep, pending items, corrected quantities, combined Freeze and Void.
- Exercise Preview and Save with synthetic records. Check both the displayed result and the stored inventory after a correction, a void and a worker restart.
- For backups, check manual and scheduled creation, downloading and reopening a copy, restore and rollback. Use an isolated database for destructive checks.
- For deployment, verify the browser and MCP connections separately. Keep write tests on disposable instances. The [M4 drills](reference/checks.md#m4-operational-drills) cover concurrent saves and recovery.

## M14 search and conversation regression checks on Windows

All 63 R suites and the three Node.js checks passed. The R run reported the Shiny mock session warning about simulated requests. Chrome also passed the Help, reference data, Plans views and backup scenarios.

The [inventory search tests](../tests/test_search_inventory.R) verified confluence for standalone and combined freezes, including voids, without copying it to a Thaw. The [read tool tests](../tests/test_ai_tools.R) retrieved recent treatments only when requested. The local Codex MCP client checked filtered searches before and after a correction.

The [conversation tests](../tests/test_ai_loop.R) distinguished archived names from reused labels and kept failed searches visible after unrelated results. A corrected request could clear its own warning. Longer Compare and Plans selections kept their counts through retries and browser storage.

Chrome showed the output-limit warning again after reopening a saved answer. From Backup, History opened the selected group's Lineage or Compare view with Cultures selected, including when Backup had opened over Plans. The same Cancel button worked during external confirmation and a delayed connection test.

## M15 recording and navigation on Windows

All 64 R suites and the three Node.js checks passed. The R run reported the existing Shiny warning about simulated requests in mock sessions. Chrome used local Shiny workers, synthetic databases and a mock AI service.

- In [Lineage](../tests/lineage.mjs), a pooled Freeze & Passage connected the frozen stock to Thaw in Timeline and Tree. The timeline kept its endpoints on the visible markers when same-day events overlapped and the viewport changed.
- [Recovery](../tests/recovery.mjs) dropped an established WebSocket and held Shiny's retry notice open. Removing the notice triggered one reload without switching tabs. Unsaved work, including private conversations, prevents automatic reload. At 375 pixels, dismissing the notice restored access to unsaved backup settings and notes. This check does not cover macOS sleep or a hosted server.
- [Quick entry](../tests/quick_entry.mjs) checked Medium rankings, draft switches, treatment defaults and checkbox alignment. [Preview](../tests/freeze_passage.mjs) kept the exact vial count with icons on or off at 320 and 1280 pixels.
- [Ended cultures](../tests/ended.mjs) showed local dates, disposal reasons and links to successor histories and stocks. Chrome also passed the forms, Thaw counts, Passage counts, archive, frozen stock, History, grid, Help, backup and [AI settings and chat](../tests/ai_acceptance.py) scenarios.
