# Cultr roadmap and acceptance matrix

Read the [English v0.1 specification](specification-v0.1.md) for definitions and the [verification record](../verification.md) for tested behavior. A requirement in this roadmap describes the target. Check migrations, tests and the verification record for its implementation status. A new checkout needs only this repository to restore dependencies and run the synthetic scenarios. Follow the [README](../../README.md) from the project root.

| Stage | Work | Exit evidence |
| --- | --- | --- |
| M0 | Inspect repo, R, Shiny, SQLite, Codex and host. Establish storage and probe colocated HTTP MCP or document the same-host fallback. | Real Codex discovery, read, preview and commit without a browser; SQLite recovery, Shiny display, app subpath and idle reconnect. Verify the allowlist and replay. Record unavailable environments separately. |
| M1 | Line/vessel masters, accession, current list, observation, feed, history and first migration. | Register five unidentified dishes, observe once, restart and recover the same scope and quantity. |
| M2 | Partial passage, counts, seeding by live cells or split ratio, group split, treatment and identification. | Complete the branching scenario below with conserved quantities and provenance. Exercise UI and MCP using the same service. |
| M3 | Freeze/thaw, cell and supernatant harvest, end/dispose, corrections, backup/restore and external change notification. | Preserve origins and quantities, recover after errors and restoration, and explain restricted operations. |
| M4 | Operational acceptance on local and Shiny Server, multiple tabs, MCP replay, HTTP request checks and upgrade procedures. | Initial acceptance suite and repeatable deployment/runbook with explicit verification boundaries. |
| M5 | [Lineage](specification-v0.1.md#m5-lineage-presentation) with a horizontal timeline and a selectable family tree. | Verify A27–A32 locally, including selection, event filters and navigation in both views. |
| M6 | [Planning](specification-v0.1.md#m6-planning) in a secondary Plans tab. Local implementation covers M6-1 through M6-5b. | Verify the [planning scenarios](#m6-planning-acceptance) for scheduling, confirmed links to actual records, postponement, reusable templates and printable checklists. |
| M7 | [Compare](specification-v0.1.md#m7-historical-comparisons) for recorded observations is available locally. | Verify candidate matching, shared history, source edits and chart controls across navigation and reloads. |
| M8 | [In-app growth prediction](specification-v0.1.md#m8-in-app-growth-prediction) was dropped on December 13, 2026. | No implementation planned. Occasional analysis belongs outside Cultr. |
| M9-1 | [On-demand AI review](specification-v0.1.md#m9-on-demand-ai-review) starts with local JSON and Markdown export from History and Compare. | Verify scope, exclusions, source IDs, preview totals, snapshot consistency and read-only access. |
| M9-2 | [MCP review](specification-v0.1.md#m9-2-mcp-review) is available locally with group filters, summary-only requests and paginated snapshots on the existing read/write endpoint. | Check combined filters, range boundaries and all six optional fields. Compare the summary and combined pages with the equivalent file export. Require a restart after changes to the selected data and verify that snapshot reads leave the database unchanged. |
| M10 | [Backup and restore](specification-v0.1.md#m10-backup-and-restore) is available locally under **Options → Backup & restore** in Shiny. Automatic backups start on the first visit with saved data. Defaults are 7 days and 10 automatic generations. Keep manual and **Before restore** backups until explicitly deleted. | Check scheduling, retention, persistent failure warnings and retry. On a disposable installation, restore a downloaded backup and undo the restore using **Before restore**. Reject invalid uploads, stale comparisons and failed backup checks without replacing live data. Verify reloads and pending previews across tabs and MCP. Only a Shiny visit can trigger an automatic backup, including after MCP writes. |
| M11 | The English [Help](specification-v0.1.md#m11-help) page is available locally. The **?** buttons beside **Options** and in dialogs open the relevant section. A table of contents links to each chapter and the glossary. Brief tooltips explain specialized terms, fields, icons and less obvious actions. | Check the desktop and mobile contents and the glossary links for **Scope / quantity** and **Entry**. Return to the same group, filters and scroll position. Verify that unfinished **Passage** and **New schedule** forms retain all input without saving. Check delayed hints on **Auto** and no hints on **Save** and **Cancel**. |

**Shared deployment and local changes through December 11, 2026.** M0 through M3 are deployed on the shared Shiny Server. M4 local and shared-server operational drills passed for competing browser updates, MCP replay and recovery at the original URL. A24 covers the application's Host and Origin checks. Network operations owns reachability controls and their verification. Local schema 9 combined partial splits and individual identification in one form, ordered cultures by observation or elapsed time and accepted a reported destination passage when the parent number is unknown. Preview warns about missing optional details. Passage corrections apply to the selected group and its descendants. History shows earlier events across splits and identification, with a summary for the selected destination and expandable details. Inventory corrections, reference edits, date-based frozen stock names and selectable cell count formats are available locally. See the [M4 results and remaining limits](../../README.md#m4-verification-and-remaining-limits) and the [update and recovery instructions](../../README.md#shiny-server-deployment).

M5 through M7 have [local verification records](../verification.md). Schema 10 adds plans, calendar and list views, schedule changes, duplication and links to actual records. Schema 11 adds planned passage destinations. M6-5a adds reusable templates in schema 12 and previewed postponement within a plan. M6-5b adds a simple checklist with browser printing and PDF output. Schema 13 adds optional planned quantities and an **As planned** action in record forms. Custom lab forms and DOCX output are deferred. M7 reads the existing observations and correction history without a new migration.

**Future consideration for M9.** Revisit invoking AI directly from Cultr (option C) if routine use would justify maintaining the integration. The current plan covers file export and MCP review.

## Branching scenario

Register G01 as five like-condition 10 cm dishes seeded with 5E5 live cells each. Assign no individual IDs. Two days later passage one unidentified dish into three plates. Leave four G01 dishes active. Give the child plates a new episode. Administratively divide the remaining four into G02 and G03 with two each. Preserve their original episode, seeding time and passage. Record the distinct treatments Plasmid A and Plasmid B as condition labels. Earlier observations retain their original target. After restart check quantities, conditions, biological provenance and administrative links.

| ID | Acceptance criterion |
| --- | --- |
| A01 | One of five passaged leaves four and an unspecified parent dish. |
| A02 | Splitting four into two plus two or moving two while keeping two in the source preserves quantity, passage and seeding time. |
| A03 | Mid-episode identification starts individual history at identification. Earlier readings remain group-scoped. |
| A04 | Selecting a plate vessel shows **Number of plates**. Three plates count as three culture units. |
| A05 | One representative reading for five dishes stays one independent observation. |
| A06 | Live 1.2E6/mL, 5 mL, 80% gives 6E6 live, 7.5E6 total, 1.5E6 dead. |
| A07 | Total 1.5E6/mL at the same volume and viability gives identical results. |
| A08 | Missing or zero viability yields only supported values. Reject contradictions. |
| A09 | Apply only outstanding dilution. Keep an instrument-corrected display unchanged. |
| A10 | Five pooled parents, 10 mL, 5E6 live and 1:10 give 0.2 mL and 1E5 live per destination. |
| A11 | Six such destinations use 1.2 mL and 6E5 live cells. |
| A12 | A subsequent identical aliquot still uses 0.2 mL. |
| A13 | Excess parent use or excess allocation is rejected atomically. |
| A14 | The UI and MCP produce the same calculation, validation and stored structure with channel provenance. |
| A15 | Same request and payload commits once. Different payload with the same ID fails. |
| A16 | A concurrent change after preview requires a new preview. |
| A17 | A mid-save failure rolls back parents, children, relations and history. |
| A18 | MCP commits refresh Shiny and the receipt remains retrievable. |
| A19 | Supernatant collection continues the culture; full cell recovery ends only the affected units. |
| A20 | Partial thaw preserves vial balance and links the new culture. |
| A21 | Correcting an observation retains its original and any supplied reason, including after a split. |
| A22 | Protect a passage with descendants against simple deletion. |
| A23 | Restore to a different DB and compare quantities, provenance, history and schema version. |
| A24 | Reject requests with an invalid Host or Origin. |
| A25 | Connect without a browser and reconnect after idle worker shutdown. Report untested environments. |
| A26 | Preserve unknown passage and date-only start without inventing zero or a precise time. |

Prioritize scenario and invariant tests over a coverage percentage. Keep test databases separate from operational records.

## M5 lineage acceptance

Use local Shiny with synthetic data. Include a pre-split observation, a medium change, a continuing parent, a sibling and a destination that reuses a label.

| ID | Acceptance criterion |
| --- | --- |
| A27 | Open Lineage on a descendant. The timeline starts in Ancestors with only lineage events. Exclude sibling transfers and later events on the continuing parent. |
| A28 | Exercise all four combinations of Observation and Medium change. Each toggle affects only its own events. Keep the same lineage links, selected group and History records throughout. |
| A29 | Switch to Family and back. Keep both filter settings and the selection. Verify that a corrected pre-split observation appears once on the original group with its original scope when enabled. |
| A30 | Follow a reused label, Split, Identify, pooled passage with multiple sources, additional seeding and freeze/stock/thaw. Check the actual source links, episode boundaries and date precision. |
| A31 | Switch between Timeline and Family tree in either direction. Preserve the selected group ID, scope, both event settings and Back history. Keep the selected node visible even if the tree requires scrolling. |
| A32 | Open the dedicated Lineage page from active and ended culture rows and History. Switch to the history of a same-label parent outside the filtered list, then return to Lineage. Verify group IDs, filter settings, Back and the original inventory search. |

## M6 planning acceptance

Use disposable records for local verification.

| ID | Acceptance criterion |
| --- | --- |
| A33 | Save a single unnamed item and a plan spanning multiple groups and dates. Only the selected group's details show its next item on the dashboard. Planning leaves actual records unchanged. |
| A34 | Start from a scheduled item and confirm its link in Preview. Only a successful save completes the item. Canceling Preview or a failed save leaves it pending. |
| A35 | Start from Cultures with matching scheduled items. Saving without a link leaves all items pending. Confirming a candidate and saving completes only the selected item. |
| A36 | Manually link an existing record performed on a different date. Keep both dates and the original record ID. Verify that no duplicate History entry appears. |
| A37 | Create free-text tasks with and without a group. Complete each using its checkbox and reopen Plans to verify the completion times. Neither task appears in History or as a matching candidate in Preview. |
| A38 | For both an operation and a task, verify the lab-local default date, save a date without a time and reopen it without an invented time. Clear the date and verify that the pending item appears in Unscheduled and contributes neither to today's count nor to the next item in Cultures. |
| A39 | Assign a date to an unscheduled item, postpone it and clear the date again. Verify the count and next item after each save. Reopen the item and check the previous and new schedule for every change. |
| A40 | With the browser and lab in different time zones, select Saturday, December 12, 2026 and Monday, December 14, 2026 in separate rows. Verify weekday headings, immediate updates during edits and consistent weekdays after saving in Plans, Cultures and change history. |
| A41 | Set up a one-week or two-week schedule manually. Copy existing items and adjust a single date independently. Verify that the source stays unchanged and that moving to a later week creates no additional items. |
| A42 | Duplicate a single item, a whole plan and a selection from a date range spanning several plans, including an unnamed single item. Choose an arbitrary destination date using the calendar. Check that there are no fixed week shortcuts and that only the selected items are copied. |
| A43 | Select items from two plans with the same name and two unnamed standalone items. Verify that Preview defaults to keeping the original grouping and saving creates four independent copies. Repeat with Combine into one plan and leave the name blank. Verify one new plan containing all selected items. Both runs leave the sources unchanged. |
| A44 | With fresh browser preferences, open Cultures and visit Plans. Verify that Calendar shows two weeks. Select four weeks, switch to Agenda and reload. The app opens on Cultures. Plans remembers Agenda and Calendar retains its four-week span. Repeat with By plan. An old one-week preference defaults to two weeks. |
| A45 | Drag a timed item to another day and move a date-only item using the date picker. Verify the new weekdays, unchanged local time or absence of time, and the previous and new dates in schedule history. Agenda shows the same items in date order and By plan preserves their grouping and progress. Culture History stays unchanged. |
| A46 | Drop a pending item on another day and verify the immediate save. Use Undo and reopen Plans. Verify the original schedule and both changes in schedule history. A completed item cannot be dragged. |
| A47 | Save a single edit from the form. Preview edits to several items and dismiss the preview. Verify that none of those edits took effect. Confirm a new preview and verify only the selected items changed. |
| A48 | Cancel an item without a reason and restore it. Verify that the same item retains both changes in schedule history. Repeat with a reason and verify it is preserved. |
| A49 | Check a timed item after its scheduled time and a date-only item before and after lab-local midnight. Overdue items stay pending. Verify the label clears after moving an item to the future, clearing its date, completing it or canceling it. Restoring a past-due pending item shows Overdue again. |
| A50 | Preview a branch with a continuing source and two successors. Keep, move, copy, cancel and defer different pending items in the same preview. Verify the selected group IDs and schedule history after saving. Exclude completed, canceled and unrelated items and the operation being fulfilled by this record. |
| A51 | End a group without successors and save without resolving its pending items. Verify that no destination is offered, the record saves and the items remain linked to the original group under Needs review. Resolve an item in Plans and verify that its flag clears independently. |
| A52 | Dismiss a preview after selecting transfers and repeat with a failed save. Verify that neither attempt moves, copies, cancels or flags any item. A successor with a reused label receives items only by explicit selection. |
| A53 | Save an operation without a group and several items sharing one planned group. Reopen Plans and verify the unassigned item and shared planned group ID. Inventory, culture History and Lineage remain unchanged. |
| A54 | Register an actual group with the same label as the planned group. Verify that matching labels alone cause no reassignment. Dismiss the bulk link preview, then repeat and confirm. Only the intended items move to the selected group ID. Check the old and new associations in schedule history and verify that all items remain pending. Link the unassigned item separately. |
| A55 | Select multiple days on a new item and duplicate the draft. Remove one date from the copy. Verify the total before saving and independent completion after saving. |
| A56 | Enter duplicate planned labels from Cultures, saved plans and the current draft. Check case and whitespace handling. Reuse a single planned group on several rows by selecting it explicitly. |
| A57 | Schedule a passage with two proposed groups and add follow-up items. Check the editable labels in Record now. Confirm a different destination for one planned group in Preview. Keep the other pending and verify rollback on a stale confirmation. |
| A58 | Verify Completed is initially visible and Canceled initially hidden. Toggle each in different views. Confirm hidden items leave the selection and are excluded from range selection and duplication. Verify progress stays accurate. |
| A59 | Click outside an item, its schedule history and the More actions menu to dismiss them. Verify that inside clicks and drags starting inside the item keep it open and that an outside click does not discard a draft. |
| A60 | Expand the five initial item choices, select another operation and collapse the choices. Check that duplicating and editing retain that operation. |
| A61 | Save a named template from visible items or a selection. Map the shared roles once, check the spacing, time, notes and unscheduled items in Review, then edit and save. Verify the original is unchanged. |
| A62 | Reject duplicate active template names and stale selections. Archive a template, confirm an open draft cannot use it, reuse the name and verify existing schedules are intact. |
| A63 | Postpone a plan from a date-only or timed item. Check the preview, Back, Close, confirmation and history. Verify other plans, completed, canceled and unscheduled items remain unchanged. Reject stale sets and invalid local times without partial writes. |
| A64 | Open Print with the browser and lab in different time zones. Check the lab's current date, both ends of a date range and a single plan among plans with identical names. Select individual items across views. Only an explicit selection includes undated items, listed last. |
| A65 | Check that Notes starts on and Plan name and Completed start off. Toggle each and confirm that canceled items stay excluded. Check group labels, proposed passage destinations, titles and checkboxes. Verify that previewing, closing and printing leave schedule and actual records unchanged. |
| A66 | Preview several days on Letter and A4 and save as PDF. Verify portrait pages, continuous weekday and date headings, no empty days, timed items first, intact rows, print timestamps and page numbers. |
| A67 | Check the selected culture's quantity before scheduling and after saving a different actual quantity. Leave the reason empty. Confirm that the header and inventory reflect the saved record and schedule history retains the planned quantities. |
| A68 | Copy optional quantities from Plans and Cultures. Check reordered and missing destination tabs, blank fields, both vial content formats, cell display options and volume units. Verify copies, templates, printing and stale revisions. |
