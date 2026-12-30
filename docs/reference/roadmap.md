# Cultr roadmap and acceptance matrix

Read the [English v0.1 specification](specification-v0.1.md) for definitions and the [verification record](../verification.md) for tested behavior. A requirement in this roadmap describes the target. Check the current schema, tests and the verification record for its implementation status. A new checkout needs only this repository to restore dependencies and run the synthetic scenarios. Follow the [README](../../README.md) from the project root.

## Path to the first public release

**v6.0.1** is the first public tag and uses [database schema 3](#observation-simplification). **Docker**, **Ask Cultr** and **suspension cultures** remain in beta. Docker users [build locally](container.md) from source. See [pending work](#pending-work) for the proposed next steps.

| Stage | Focus | Completion criteria |
| --- | --- | --- |
| M25 | [Review everyday workflows](m25-workflows.md) | Implemented M25-1 and M25-4 for initial setup and contextual controls, then M25-2, M25-5 and M25-7 for Observe / Feed. M25-3 and M25-9 add filtered selection and a direct path to a schedule draft. M25-6 is deferred. M25-8 adds an optional synthetic search test in AI settings. |
| M26 | Verify the selected workflow improvements | [Local comparison completed](../verification.md#m26-workflow-checks) at desktop and phone widths. Checked cancellation, corrections, plan links and existing 5.x data. Reusing three filtered observations took two actions, down from five. |
| M27 | Align Help, README and screenshots | [Local checks completed](../verification.md#m27-help-and-readme). The [six highlights](../../README.md#highlights) cover routine entry, desktop and mobile, lineage and growth, planning, AI and deployment. The README marks Docker, Ask Cultr and suspension cultures as beta. |
| M28 | Review tests and installation | [Local checks completed](../verification.md#m28-installation-and-test-checks). Verified a fresh R installation, Linux AMD64 builds and independent restore and rollback. Kept all test scenarios, shared routine fixture setup and added targeted runs to the [test commands](checks.md). |
| M29 | Check publication readiness and run independent reviews | [Pre-release review completed](../verification.md#m29-publication-review) on the 5.x tree. Resolved the review findings and documented the local build policy. |
| M30 | Prepare the release candidate | [Local checks and independent reviews completed](../verification.md#m30-release-candidate). Coverage includes setup, the [v6.0.0 converter](#observation-simplification), rollback, application workflows and Docker. |
| v6.0.1 | First public tag | An anonymous clone of `main` matched `v6.0.1` (`e4490c9`). On Windows with R 4.6.2, setup restored all 40 pinned packages with an empty project library and cache. Shiny, MCP, a new database, browser entry after restart and integrity checks passed. |

## Earlier milestones

| Stage | Work | Exit evidence |
| --- | --- | --- |
| M0 | Inspect repo, R, Shiny, SQLite, Codex and host. Establish storage and probe colocated HTTP MCP or document the same-host fallback. | Real Codex discovery, read, preview and commit without a browser; SQLite recovery, Shiny display, app subpath and idle reconnect. Verify the allowlist and replay. Record unavailable environments separately. |
| M1 | Line/vessel masters, accession, current list, observation, feed, history and initial database. | Register five dishes as a group, observe once, restart and recover the same reading and group size. |
| M2 | Partial passage, counts, seeding by live cells or split ratio, group split and treatment. | Complete the branching scenario below with conserved quantities and provenance. Exercise UI and MCP using the same service. |
| M3 | Freeze/thaw, cell and supernatant harvest, end, corrections, backup/restore and external change notification. | Preserve origins and quantities, recover after errors and restoration, and explain restricted operations. |
| M4 | Operational acceptance on local and Shiny Server, multiple tabs, MCP replay, HTTP request checks and upgrade procedures. | Initial acceptance suite and repeatable deployment/runbook with explicit verification boundaries. |
| M5 | [Lineage](specification-v0.1.md#m5-lineage-presentation) with a horizontal timeline and a selectable family tree. | Verify A27–A32 locally, including selection, event filters and navigation in both views. |
| M6 | [Planning](specification-v0.1.md#m6-planning) in a secondary Plans tab. Local implementation covers M6-1 through M6-5b. | Verify the [planning scenarios](#m6-planning-acceptance) for scheduling, confirmed links to actual records, postponement, duplication and printable checklists. |
| M7 | [Compare](specification-v0.1.md#m7-historical-comparisons) for confluence and live cell density is available locally. | Verify candidate matching, shared history, source edits and chart controls. Check density endpoints and preserve selections when switching metrics. |
| M8 | [In-app growth prediction](specification-v0.1.md#m8-in-app-growth-prediction) was dropped on December 13, 2026. | No implementation planned. Occasional analysis belongs outside Cultr. |
| M9-1 | [On-demand AI review](specification-v0.1.md#m9-on-demand-ai-review) starts with local JSON and Markdown export from History and Compare. | Verify scope, exclusions, source IDs, preview totals, snapshot consistency and read-only access. |
| M9-2 | [MCP review](specification-v0.1.md#m9-2-mcp-review) is available locally with group filters, summary-only requests and paginated snapshots on the existing read/write endpoint. | Check combined filters, range boundaries and all six optional fields. Compare the summary and combined pages with the equivalent file export. Require a restart after changes to the selected data and verify that snapshot reads leave the database unchanged. |
| M10 | [Backup and restore](specification-v0.1.md#m10-backup-and-restore) is available locally under **Options → Backup & restore** in Shiny. Automatic backups start on the first visit with saved data. Defaults are 7 days and 10 automatic generations. Keep manual and **Before restore** backups until explicitly deleted. | Check scheduling, retention, persistent failure warnings and retry. On a disposable installation, restore a downloaded backup and undo the restore using **Before restore**. Reject invalid uploads, stale comparisons and failed backup checks without replacing live data. Verify reloads and pending previews across tabs and MCP. Only a Shiny visit can trigger an automatic backup, including after MCP writes. |
| M11 | The English [Help](specification-v0.1.md#m11-help) page is available locally. The **?** buttons beside **Options** and in dialogs open the relevant section. A table of contents links to each chapter and the glossary. Brief tooltips explain specialized terms, fields, icons and less obvious actions. | Check the desktop and mobile contents and the glossary links for **Scope / quantity** and **Entry**. Return to the same group, filters and scroll position. Verify that unfinished **Passage** and **New schedule** forms retain all input without saving. Check delayed hints on **Auto** and no hints on **Save** and **Cancel**. |
| M12 | [Simplification and refinement](specification-v0.1.md#m12-simplification-and-refinement) is available locally through M12-6. See the [Windows checks](../verification.md#m12-local-verification). | Check that routine work takes fewer steps, past records are easy to find and actual records can inform upcoming schedules. |
| M12-1 | [Routine entry](specification-v0.1.md#m12-1-routine-entry) covers save and preview behavior, essential fields and notes. | Check routine saves, situations that need review and the ability to record a note. |
| M12-1a | [Operator name and header](specification-v0.1.md#m12-1a-operator-name-and-header). Remember the optional name in the browser and show the time zone in **Options**. | Verify that **Unknown** represents a blank value, a one-record override leaves the default intact and an edit preserves the original performer. Check the time zone abbreviation across daylight saving changes and the logo shortcut to Current cultures. |
| M12-1b | [Save and preview](specification-v0.1.md#m12-1b-save-and-preview). Allow direct saves for routine entries. Where preview is optional, place **Preview** at the far right as the primary action, with **Save** beside it. | Check button order and emphasis, equivalent validation on both paths, and a single commit per save. Confirm that corrections affecting later records require preview and unresolved choices are shown before saving. Verify that important omissions stand out above ordinary warnings and require one explicit confirmation on either path. |
| M12-1c | [Record fields](specification-v0.1.md#m12-1c-record-fields). Keep Observe simple. Always show an optional Confluence slider in Feed and Treat. Method details belong in the note. | Test both forms with the slider untouched, set to 0% and cleared. Only an explicit value adds an independently editable observation. Verify that the note stays solely on Feed or Treat, Clear preserves other inputs and Compare plots one filled point per observation. |
| M12-1c Groups and Split | Manage one or more vessels per group. Use one editable list for all Split destinations and show the remainder as counts change. | Split five vessels into two new groups of one and a remainder of three. Check a full split and a remainder of one. Confirm that the original observation still covers five, new one-vessel observations have a target of one and shared readings appear once. Verify count corrections, links and exports. |
| M12-1c Passage | Start seeding amounts blank and allow omissions with confirmation. Keep vessel counts required. Show concentration and viability only for **Live** and **Total**. | Check mixed amounts after **Copy values**. Verify that warnings identify missing fields and affected destinations. Check volume retention across all modes. |
| M12-1c Passage destinations | Put destination conditions under **More options**. Inherit the current medium and location from the selected source. | Verify the defaults after a medium change and with pooled sources. Check that overrides affect only the edited destination and that initial treatments start blank. |
| M12-1c Passage labels | Offer **Keep label** and **New label** with the actual candidate names beside each label field. Preserve editable planned names and manual entry. | Check full and partial source use, a single successor keeping the source name, and numbering across active, ended, planned and draft names. Verify short names, zero padding, changes before save and explicit follow-up assignment. |
| M12-1c Freeze | Manage all frozen stocks by optional label and vial count. Remove the separate tracking mode. | Verify single and multiple vials, unlabeled stocks and Lineage links. Test count corrections against recorded thaws. |
| M12-1c Freeze warnings | Require confirmation for unknown vial contents. Warn about missing stock labels only in Preview. | Test each omission alone and both together on both save paths. Verify one confirmation for unknown contents, no warnings for blank location or note, and no stock changes on return to editing. |
| M12-1c Thaw | Offer **New** using the source group label for managed stock. Keep conditions under **More options** for managed and external thaws. | Check that **Keep** is absent, suggestions skip occupied names and never overwrite input automatically, and managed thaws retain known or unknown passage numbers. Verify that only managed thaws deduct stock. |
| M12-1c Harvest cells and Collect supernatant | Allow repeated sample labels on entry and correction. Show the available vessel count. Keep label and volume optional without warnings. | Check repeated labels across both operations and edit one record without affecting another. Test blank fields, mL and μL, and the vessel limit. Verify that only Harvest cells reduces the active count. |
| M12-1c End | Use one **End** action. Default to all active vessels and allow a partial count. Use the optional note for explanations. | Check partial and full endings, the displayed limit and saving without a note or warning. Verify plan links and optional notes in History and exports. |
| M12-1c Register group | Start the required vessel count blank. Keep passage, culture start and note visible. Combine secondary fields under **More options** and use the note for passage source details. | Verify fresh forms never reuse a count. Reject blank, fractional and nonpositive counts. Check vessel unit labels, **New** suggestions, unknown and date-only starts, optional time entry and notes. |
| M12-1c Passage destinations and inventory | Record all destinations in one Passage. | Verify multiple destinations in one save, quantity corrections, linked plans, ancestry and exports. |
| M12-1d | [Standalone group notes](specification-v0.1.md#m12-1d-standalone-group-notes) use only **Performed** and **Note**. | Save a date-only note and a timed note, check their order in group History and reject blank text. Verify that adding or editing a note leaves Last observation, sort order, inventory, Compare and Lineage unchanged. |
| M12-2 | [History and corrections](specification-v0.1.md#m12-2-history-and-corrections) covers browsing, edits, omitted destinations and cancellation. | Check a correction after later records exist. Preserve original timing, source consumption, existing IDs and downstream links. Verify change history, impact preview, cancellation and safe handling of conflicts. |
| M12-2a | [Editing records](specification-v0.1.md#m12-2a-editing-records) reuses the original form with the latest saved values. Highlight edits and save several fields together. | Reopen a corrected record with blank values and a date-only entry. Check highlighting and reversion, direct saves for minor changes and required preview when any change affects later records. Verify one correction, an optional reason and no partial writes on failure. |
| M12-2b | [Passage and Split destinations](specification-v0.1.md#m12-2b-passage-and-split-destinations) can be added, removed and corrected for quantity in one edit. Require preview for removals. | Test an unused branch, inherited history, later records and assigned plans. Recheck dependencies at save. Verify cancellation, plan restoration, corrected inventory and Lineage, retained group IDs and the removal history. |
| M12-2c | [Record cancellation](specification-v0.1.md#m12-2c-record-cancellation) requires preview and confirmation. Retain voided entries and hide them by default. | Check duplicate entries, recalculated observations, balances, Lineage and linked plans. Verify that a conflict after preview blocks the entire change and that no dependent records are canceled. |
| M12-2d | [Reopening a linked plan item](specification-v0.1.md#m12-2d-reopening-a-linked-plan-item) returns the exact linked operation to Pending when the record cancellation is confirmed. | Verify Preview, preserved schedule details and history, and no changes to similar or unrelated items. Check an unlinked record, a removed group, a changed link after preview and relinking to another valid record. |
| M12-2e | [Change history](specification-v0.1.md#m12-2e-change-history) shows the latest values once per record. Expand **Edited** inline and enable **Show voided** to review cancellations. | Check repeated and multi-field edits, inherited records and both sort directions. Verify that edits stay with the original record and voided entries are hidden by default and read-only when visible. |
| M12-2f | [Browsing group history](specification-v0.1.md#m12-2f-browsing-group-history) uses a continuous list with date headings, jump controls and collapsible filters. | Use more than 20 entries. Check both sort directions, date-only records, source history, operation and note searches, voided visibility and no matches. Verify that both jumps respect active filters. |
| M12-3a | [Schedule entry](specification-v0.1.md#m12-3a-schedule-entry) keeps planned quantities outside **More options**. Hide empty time fields by default. Allow a temporary choice for one draft and a persistent **Always show schedule time fields** preference under **Options**. | Check initial quantities by operation and multiple or unnamed Passage destinations. Verify that the draft toggle resets on the next schedule, the browser preference survives a reload and both cover newly added items. Check timed and date-only items, additional dates, copies and drafts from History. Toggling visibility must preserve entered times. |
| M12-3b | [Collapsible schedule items](specification-v0.1.md#m12-3b-collapsible-schedule-items) show one-line summaries of previous entries while the next item is entered. | Check adding, expanding, duplicating and removing rows. Preserve dates, times, notes, destinations and quantities. Check undated and multi-date summaries, one saved item per date and automatic expansion of every invalid row. |
| M12-3c | [Calendar and List](specification-v0.1.md#m12-3c-calendar-and-list) offer Date, Plan and Culture grouping in List. | Check restored preferences, shared filters and selections, per-plan actions, unassigned items and distinct groups with reused names. Verify one Passage row under the source and correct grouping of planned follow-ups before and after linking. |
| M12-3d | [Past items in List](specification-v0.1.md#m12-3d-past-items-in-list) start collapsed. Keep overdue pending items visible alongside current, future and undated items. | Check the lab date boundary, earlier times today, reopened items, status filters and counts across all groupings. Verify that past items can be duplicated after expansion, collapsed entries leave selections and plan progress stays accurate. |
| M12-3e | [Schedule item actions](specification-v0.1.md#m12-3e-schedule-item-actions) keep Edit, Duplicate and the next applicable action visible for pending items. Group secondary actions under **More actions**. | Check both views, assigned and unassigned operations, planned groups, tasks, undated items and completed or canceled entries. Verify that each eligible action appears once and opening the menu makes no changes. |
| M12-4a | [Reuse in Plans](specification-v0.1.md#m12-4a-record-selection-and-dates) opens selected records in New schedule. Choose a start date and keep the original calendar-day spacing. | Check a single record, nonconsecutive dates, same-day records and reverse order. Verify corrected values, excluded voids, editable groups, weekdays and cancellation. Saving creates only pending items and leaves source records unchanged. |
| M12-4b | [Fields copied from History](specification-v0.1.md#m12-4b-fields-copied-from-history) include quantities by default. Times and notes are opt-in. | Check the three options independently, including blank quantities, multiple Passage destinations, Freeze entries and date-only records. Verify that displaying time fields never fills them and that results, operator names and correction details stay out of the draft. |
| M12-4c | [Group assignment](specification-v0.1.md#m12-4c-group-assignment) maps each original group once and allows per-item overrides in New schedule. | Check active and ended sources, reused labels, planned and unassigned targets, and a target that becomes unavailable. Verify that overriding one item preserves all other assignments and the original records. |
| M12-4d | [Passage destinations](specification-v0.1.md#m12-4d-passage-destinations) default to the branch shown in History. Offer **Include all destinations** and leave new labels blank. | Test source and destination views, inherited records and reused labels. Check both quantity settings and verify that multiple unnamed destinations retain their order and separate values through save, reload and recording. |
| M12-4e | [Follow-up assignments](specification-v0.1.md#m12-4e-follow-up-assignments) link later items to unnamed planned destinations. Confirm the actual group in Passage Preview. | Check distinct destinations across passages, manual overrides, renaming, reordering and reload. Test changed branches, deferred assignment, canceled and stale previews, and a confirmed transfer that leaves follow-ups pending. |
| M12-4f | [Eligible records](specification-v0.1.md#m12-4f-eligible-records) include current operations and standalone notes as editable tasks. | Select Feed or Treat and its observation separately and together. Check short, long and multiline notes with Include notes on and off. Verify that corrected entries appear once and voided records and correction entries cannot be selected. |
| M12-5a | [Retire schedule templates](specification-v0.1.md#m12-5a-retire-schedule-templates). Keep Duplicate and Plan from history. | Check single and multiple item duplication, links and planning from corrected records. |
| M12-5b | [Compare match fields](specification-v0.1.md#m12-5b-compare-match-fields) replace priorities with six equally weighted checkboxes. | Check inclusive tolerance boundaries, missing and incompatible values, and all fields unchecked. Verify ranking, filters, selections, saved preferences and reset. |
| M12-5c | [Export optional fields](specification-v0.1.md#m12-5c-export-optional-fields) start collapsed with a summary of selected names. | Check defaults, none and all six fields on a narrow screen. Verify that selections survive Preview and reopening Export from either History or Compare, and that the summary agrees with the preview and download. |
| M12-6 | Updated Help, tooltips and the local browser checks for the revised workflows. | Run the [isolated scenarios](checks.md#browser-checks) against synthetic data. Verify new database creation, backup, recovery and links between records and schedules. |

**Local M12 status, December 13, 2026.** A single [schema](../../src/schema.sql) defines the fresh database format. Opening a database or restoring a backup requires the current format. Use the [demo database](setup.md#demo-database) for fictional examples. Use [M12](specification-v0.1.md#m12-simplification-and-refinement) for current entry and planning behavior. Earlier milestones below record the evolution of the app. The shared installation was outside this verification run.

The [verification record](../verification.md) summarizes local checks. Validate each hosted setup separately with a disposable database.

**M9 scope.** M9 covers file export and MCP review. [Ask Cultr](ask-cultr.md) covers direct AI requests in M14.

## M13 · Faster routine entry

[Cultr 3.0 and 3.1](../../CHANGELOG.md) cover the M13 workflow changes. Later stages supersede earlier controls.

| Stage | Current behavior | Local checks |
| --- | --- | --- |
| M13-1 | Open Observe from the confluence area, even when empty. Feed opens the same form with Feed checked. Passage opens its full form. Use relative times, compact counts and phone filters for cultures and stock. | [Grid and list](../../tests/grid.mjs), [stock](../../tests/frozen_stock.mjs), [relative times](../../tests/test_culture_search.R) |
| M13-2 | Opening **Notes & details** preserves the current entry. Save Washed with Feed. M13-9 replaces the original Continue control. | [Quick entry and corrections](../../tests/quick_entry.mjs) |
| M13-3 | Use inline P2 or P? editing, linked parent names, jump arrows only for long histories and Reuse in Plans. Keep shared calendar, Lineage and Compare icons. | [Group and parent history](../../tests/history_browser.mjs), [schedule reuse](../../tests/history_plan_browser.mjs) |
| M13-4 | Open Compare with up to three matches. Prefer the closest match, then the most recent start. Skip curves that add no distinct observations. Preserve manual choices within the tab. | [Matching and manual selection](../../tests/m12_compare.mjs) |
| M13-5 | Give Reference data its own page. Search each tab before paging in sets of 20. Retain the search and page after editing and return to the original inventory selection. | [Reference data](../../tests/reference.mjs) |
| M13-6 | Open Reuse in Plans on a Compare candidate. Default to the active reference, keeping follow-ups tied to draft destinations. In either entry point, count from the earliest selected lab date as Day 0, including filtered selections. | [Compare to schedule](../../tests/history_plan_browser.mjs), [assignments](../../tests/test_history_plan.R) |
| M13-7 | Show the calendar beside the editor on wide screens. Select a draft item to return to its fields. Keep the full Preview available at every width. | [Schedule editor](../../tests/m12_plans.mjs) |
| M13-8 | Use the same Observe / Feed form from cards, rows and History. Select the date directly, reuse the previous date and link matching schedules inline. | [Links](../../tests/plan_links.mjs), [dates](../../tests/input_validation.mjs) |
| M13-9 | Keep drafts for the visible page in the browser. Prev, Next and the draft strip navigate without saving. Reset clears one group. Save entered groups and their links in one transaction. | [Navigation](../../tests/quick_entry.mjs), [rollback](../../tests/test_quick_entry.R) |
| M13-10 | Keep the displayed order while recording. Reapply sorting on return or filter changes. Edit from the save notification and open new groups without leaving the source inventory automatically. | [Saved entries](../../tests/saved_notice.mjs) |
| M13-11 | Duplicate a new Passage destination with a blank label. Reveal invalid fields. Suppress repeat omission prompts on note or performer edits alone. | [Destinations](../../tests/form_layout.mjs), [errors](../../tests/validation_messages.mjs), [edits](../../tests/m12.mjs) |
| M13-12 | Open today's pending list from the Plans count. Record one item or the first eligible observation for each group. Show planned and performed dates and offer a date-only shortcut. | [Today](../../tests/plan_today.mjs) |
| M13-13 | Keep draft tabs and direct numeric entry above the schedule controls. Link a scheduled observation to the reading without copying quantities. Show mixed dates and advance with Enter. | [Quick entry](../../tests/quick_entry.mjs), [input validation](../../tests/input_validation.mjs) |
| M13-14 | Mark today's actions in grid and list, show inherited observation sources and sort labels naturally. Move Reference data to Options on phones. | [Actions](../../tests/plan_links.mjs), [inventory](../../tests/test_culture_search.R), [reference data](../../tests/reference.mjs) |
| M13-15 | Keep total volume visible in Passage. Remove counting details and presets from forms. Simplify destination labels, conditions and preview actions. | [Forms](../../tests/form_layout.mjs), [corrections](../../tests/test_branch_edit.R) |
| M13-16 | Reopen the latest batch in this session, refresh corrected records and omit voids. Summarize the saved record before Void and explain blocked actions on touch screens. | [Last batch](../../tests/saved_notice.mjs), [Void](../../tests/history_browser.mjs) |
| M13-17 | Shift reused schedules as a group, inspect completed operations in Plans and batch observations on overdue dates. | [Reuse](../../tests/history_plan_browser.mjs), [linked records and batches](../../tests/plan_today.mjs) |

**Session recovery trial.** When an established Shiny session disconnects, wait for a visible tab, no ongoing Shiny reconnect and a successful same-origin request. Offer one automatic reload with a one-minute loop guard. Protect open dialogs, record selections and backup settings. Never resubmit a save. The [local browser test](../../tests/recovery.mjs) closes an established WebSocket.

**Last feed.** Count every Feed, including one without a medium name. Start at the Passage date for a new destination. Inherit prior records through Split. Show a dash when neither date exists. Passage does not create an extra Feed event.

**Treatment history.** Treat is a one-time record by default. Select **Keep active** to leave an entry visible in the inventory. Show the latest and a count of others, with the full list in group details. End treatment references selected starts by ID and preserves both records. After Split, the end applies to the selected branch. See [record checks](../../tests/test_ongoing.R).

## M14 · Ask Cultr

**Completed in Cultr 4.0.0.** M14-1 through M14-5 deliver optional, read-only [Ask Cultr](ask-cultr.md). See the [local regression checks](../verification.md#m14-search-and-conversation-regression-checks-on-windows) and [future plans for recording and scheduling](ask-cultr.md#future-work).

[Configure a model endpoint](openai-compatible-api.md) to enable the conversation panel. Existing MCP clients keep their current workflows. A client with a tool allowlist can add [`search_records`](mcp.md#search-records) to use the new search.

| Stage | Work | Local acceptance check |
| --- | --- | --- |
| M14-1 | Share compact, read-only search and record retrieval between MCP and Ask Cultr. | [Performed dates and fields](../../tests/test_search_records.R), [edits and archived labels](../../tests/test_search_events.R), [unlinked plans and inventory](../../tests/test_search_inventory.R), [MCP parity](../../tests/review_acceptance.py). |
| M14-2 | [Configure OpenAI-compatible connections](setup.md#optional-ai-connections), shared models, profiles and one optional fallback. | [Nonblocking Shiny and MCP](../../tests/ai_acceptance.py), [HTTP responses](../../tests/test_ai_http.R), [consent, fallback and recovery](../../tests/test_ai_settings.R). |
| M14-3 | Run a bounded search loop with the system prompt, recent conversation and current page context. | [Follow two groups across pages](../../tests/ai_ask.mjs), [refresh corrections, handle clarification and reject writes](../../tests/test_ai_loop.R). |
| M14-4 | Deliver the desktop panel, phone view, browser history and record links. Update Help and setup instructions. | [Chat, screen sizes and retry](../../tests/ai_chat.mjs), [History after label reuse](../../tests/test_ai_navigation.R), [browser storage and deletion](../../tests/ai_history.mjs). |
| M14-5 | [Guide users through OpenAI-compatible API setup](openai-compatible-api.md) for hosted and local models. | Validate example files, server configuration, model discovery, a fixed prompt and a read-only lookup in a fresh demo. |

## M15 · Everyday recording and navigation

**Cultr 4.1.0.** The six changes below use existing records. The database format and MCP operations are unchanged.

| Step | Behavior | Checks |
| --- | --- | --- |
| M15-1 | Start each Thaw link at the corresponding Freeze marker in Timeline and Tree. Keep the blue stock path separate from purple Pool links. | [Lineage data](../../tests/test_lineage.R) and [browser views](../../tests/lineage.mjs) |
| M15-2 | When Shiny stops retrying, check whether a visible tab can reload once. Protect drafts, settings, selections and pending questions. Never replay a save. | [Dropped WebSocket and retry notice](../../tests/recovery.mjs). |
| M15-3 | From the fifth character, rank past media by longest case-insensitive prefix, then cell line and recency. Below five characters restore the usual three suggestions. Keep freezing media separate. | [Medium history](../../tests/test_medium_order.R) and [input and draft changes](../../tests/quick_entry.mjs) |
| M15-4 | Use **Keep active** for new and edited treatments. Leave it unchecked for a one-time entry. | [Desktop and phone alignment](../../tests/quick_entry.mjs) |
| M15-5 | Show vessel and vial icons beside exact quantities in Preview. Group large counts with a multiplier and show the remainder. Respect the inline icon preference. | [One, two, ten and twelve vials](../../tests/freeze_passage.mjs) |
| M15-6 | Show the final operation, local end date, successor groups, stock, sample or disposal reason in Ended cultures. Open related records by ID. | [Exit events and archived labels](../../tests/test_ended.R) and [desktop and phone links](../../tests/ended.mjs) |

## M16 · Group labels

**M16-1 · Regroup** is available under **More actions**. Rename an active group, split it, or do both in one save. Preserve the source ID and plan links on rename, keep earlier names searchable, and release reservations at Archive. See the [workflow](specification-v0.1.md#regroup), [write and correction checks](../../tests/test_regroup.R), [name reservations](../../tests/test_regroup_labels.R), [read paths](../../tests/test_regroup_reads.R) and [browser coverage](../../tests/form_layout.mjs).

**M16-2 · Partial Passage** lets the operator rename unharvested vessels and pass the source name to one destination. Preserve the source ID and record a single Passage, including any simultaneous Freeze. See [name transfer, plan assignment, corrections and Void](../../tests/test_passage_remaining.R).

**Passage conditions.** Suggest the selected sources' initial treatments without preselecting one. Each destination can keep its own entry active until End treatment. See [branch and correction checks](../../tests/test_passage_treatment.R).

### Workspace navigation

Cultr 4.4.0 starts with the inventory and opens group details on demand. Keep quick entry on the overview and display active treatments with elapsed calendar days. History, Lineage and Compare share the group header and actions. The desktop list changes groups within a tab. A named return link restores the inventory or Plans. A separate **Previous** link retraces related groups.

Check [desktop and phone navigation](../../tests/grid.mjs), [group details and treatment dates](../../tests/test_group_header.R), [parent navigation](../../tests/lineage.mjs), [planned work](../../tests/plan_today.mjs) and [filter isolation](../../tests/test_view_scope.R).

## M17 · Suspension cultures

Implemented and [verified locally](../verification.md#m17-suspension-cultures) with disposable databases in Cultr 5. The [current upgrade guide](upgrade.md) covers migration from Cultr 5 to Cultr 6.

**Decided · Observation and comparison.** Keep the existing **Observe** action. For suspension cultures, record **Live cells/mL** and an optional **Volume per vessel (mL)**. In **Compare**, let the user switch between **Live cells/mL** and **Total live cells**. A missing volume leaves the concentration available and the total unknown. A measured zero with a recorded volume gives a total of zero.

**Decided · Multiple vessels.** Calculate **Total live cells** as live cells/mL × volume per vessel in mL × the group's recorded vessel count for that observation (`events.target_quantity`). Later inventory changes leave earlier totals intact. A correction to the concentration, volume or applicable historical vessel count updates the affected totals. Keep pre-split totals associated with the group observed at the time.

**Decided · Reusing medium volume.** Keep a default culture medium volume per vessel for each suspension group. This is separate from the total suspension volume used for counting and the volume per frozen vial.

| Action | Volume per vessel (mL) |
| --- | --- |
| Register, Thaw or switch to suspension | Start blank and allow an optional starting value. A managed Thaw can inherit the stock's culture mode, but always resets the volume. External Thaw also starts blank. |
| Observe | Prefill the previous suspension observation's volume for this group. Use the group default for the first observation after starting or switching to suspension. Allow the operator to change or clear the value. Store the value with that observation, leaving the group default and earlier readings intact. Prefilling alone must never create a record. |
| Passage from suspension to suspension | For each destination, compare the selected vessel type with the source by vessel ID. For the same type, prefill the source group's default. For a different type, start blank and offer the source default with one click if available. An Observe override never replaces the source default. Each destination's saved value becomes its own default. |
| Regroup | Copy the source group's mode and default volume to each new group at the split. Preserve access to the previous observation on each branch. Renaming a group keeps its settings. |

**Check · Vessel changes.** Test a Passage with one unchanged vessel type and one different type, including two distinct reference entries that both use the unit `flask`. Switching vessel type must not leave an automatically filled volume in the changed destination. Applying a suggestion affects only that destination. With no source default, leave the field blank and omit the suggestion.

**Decided · Pooled sources.** Use the group from which Passage was opened as the primary source, as for Medium and Location. Default each destination to its culture mode. For suspension destinations, apply the vessel rules above using only the primary source's default volume. If that value is missing, leave the field blank even if another source has a value. Keep each destination editable.

If the sources include both adherent and suspension cultures, show one nonblocking warning in Preview, “Mixed culture modes. Check destinations.” A difference in volume alone does not trigger this warning. Existing checks for cell line, vessel type and passage number still apply.

**Decided · Mode corrections.** Allow a culture mode correction even when observations already exist. Use the corrected mode for new observations. Keep each saved observation's value, metric and unit in History. Editing an earlier reading uses its original input type. Never convert percentages to cell counts or vice versa. In Compare, plot only readings that support the selected metric. A missing matching reading is not zero.

**Decided · Where to edit.** Use **History → Edit** on Register group, Thaw or a Passage destination to correct the culture mode or default volume. Changing only the default leaves previous observation volumes intact. Observe still prefers the previous reading's volume. A future Passage uses the corrected default.

**Decided · Passage with multiple destinations.** When opening Edit from a destination's History, select its tab by group ID, even after a rename or label reuse. Keep every destination tab editable. When there is no matching destination, keep the usual first tab. Preview lists the old and new settings for each changed group. Saving leaves untouched destinations alone.

**Decided · Regroup and Rename.** These operations change membership or labels only. Omit mode and volume controls from both entry and Edit. A split copies the settings at that time and has no separate culture settings correction. Renaming a group or the remaining vessels after a partial Passage preserves the group ID and its settings. Only explicitly edited group IDs change. Parents, siblings, existing descendants (including split groups) and frozen stock snapshots retain their settings. Future splits, passages and freezes use the corrected settings.

**Check · Independent branches.** Passage H01 into H02 and H03. Split off H04 from H02 and retain some vessels in H02. Open the original Passage from H02 and verify that its tab is selected. Correct only H02 to suspension. H01, H03, H04 and any existing stock keep their settings. A later same-vessel Passage from H02 should prefill the corrected mode and default volume. A later Freeze should capture the new mode, and Thaw should still start with a blank volume.

### Implementation and checks

**Release sequence.** Follow the [database upgrade policy](../data_dictionary.md#database-upgrades). Rehearse conversion and rollback on disposable databases before switching a live installation.

1. **M17-1 · Storage and conversion.** Define SQLite format 2. Keep the mode and default volume on each group and the mode at Freeze on each stock. Store exactly one reading per observation, either a percentage or live cells/mL. Allow an optional per-vessel volume only for the latter. Use the recorded metric for corrections and calculate totals from effective readings and historical quantities. Keep the existing Passage seeding method and counter fields independent.
   - **Cultr 5 converter.** Cultr 5 shipped a standalone script that verifies a format 1 backup from Cultr 4.1.1 through 4.4.0 and writes a new format 2 file. Leave the source untouched. Set existing groups and stocks to adherent, leave volumes empty and preserve percentages. Preserve IDs, event row order, correction history, balances, plans and committed receipts. Resolve any missing M16 handoff IDs from the original receipt or stop without guessing. Discard uncommitted previews in the copy.
   - **Cultr 5 application.** Use the same format 2 schema for fresh and converted databases. Require format 2 for opening and restoring. Direct users with format 1 files to the separate converter. Remove the M16 receipt fallback from the app. Align the [database checker](../../scripts/check-db.R), [copy utility](../../scripts/copy-db.py) and installer checks.
   - **Exit check.** On synthetic populated data, compare schema definitions, integrity, foreign keys and the preserved records. Test an interrupted conversion, an unsupported input, replay of a committed request, startup after conversion and a backup/restore round trip. Verify that the original still opens in 4.x.
2. **M17-2 · Group setup and correction.** Add **Suspension culture** to the existing optional fields for Register group, external and managed Thaw, and each Passage destination. Reuse the destination tabs in Edit. Apply the same defaults, validation and correction scope in Shiny and MCP.
   - **Exit check.** Exercise the independent branches and vessel changes above. Open Edit from the second destination after a rename and label reuse. Check one changed destination, two changed destinations and a note-only edit. Test partial Passage, both choices of primary source in a mixed pool, and Freeze & Passage followed by Thaw. Verify that Regroup and Rename offer no mode or volume controls.
3. **M17-3 · Recording.** Share observation validation and calculations across quick entry, full forms, Plans, Feed, Treat, corrections and MCP. Reuse count entry and formatting preferences. Show readings with units in Grid, List, group details, History and Lineage. Reserve the ring for percentages.
   - **Exit check.** In a mixed batch, check Prev, Next, Reset, blank, zero, corrections, Void and inherited observations. Prevent values or units leaking between panels. A prefilled volume alone must neither save an observation nor complete a scheduled observation. Check independent edits to paired events and preservation of the original input type after mode changes.
4. **M17-4 · Compare and data access.** Add the two suspension metrics. Use the same effective readings in Compare, search, exports, MCP and read-only Ask Cultr. Keep observation values separate from transfer measurements and vial labels. Exclude area-based density for suspension cultures.
   - **Exit check.** Compare mixed modes for one cell line, automatic matches, chart links and groups without matching readings. Check that adding, changing or clearing a volume updates the total. Verify that later withdrawals leave earlier totals intact and historical quantity corrections update them. Compare UI values with exported and API values.
5. **M17-5 · Local acceptance and release documentation.** Update the synthetic demo, Help, README, data dictionary, MCP reference, change log and [recovery instructions](recovery.md). Run the local Shiny workflows on desktop and phone layouts. Check how clearly the first observation prompt indicates the metric before adding a badge. Repeat the [conversion and rollback rehearsal](checks.md#developer-checks) with unmodified 4.4.0 and the Cultr 5 release.
   - **Cutover.** Pause writers before the final backup. Verify the converted copy before switching. Retain the old application and database together, preserve the backup catalog and AI settings, and verify inventory, history, plans and receipts before resuming writes. Keep live conversion separate from development and testing.

**5.0.2 · Lineage source labels.** Lineage and exported links count source groups to identify a pooled Passage, including links from a frozen stock to a later Thaw. Several vessels from one group remain a single source. Calculations still use the vessel count. See the [service checks](../../tests/test_lineage.R) and [browser scenario](../../tests/lineage.mjs).

## M18 · Current cultures overview

**Cultr 5.1.0** introduced **Group by lineage** for Active cultures. Grouping is now on by default. The browser remembers it independently of Grid and List. Show origins only in section headings. Keep the search and sort controls when switching views.

- Follow Passage and Regroup links to the most recent Thaw or registration on each branch. Use stable group IDs, including after a rename or label reuse. A managed Thaw starts a new lineage.
- Show groups from several origins once under the combined set of origins. Selecting a heading origin includes all matching pools. In grouped mode, search also matches the original labels.
- Apply the selected sort before forming sections. Order sections by their first match, then page the result. The group list beside History and the quick entry controls follow the same page order.
- Check [origin lookup and paging](../../tests/test_inventory_origins.R) and [desktop and phone layouts](../../tests/inventory_lineage.mjs).

## M20 · Lineage readability

- **Family tree.** Automatically highlight the selected group's ancestor paths, including each contributing parent. Keep siblings and unrelated paths neutral. Label the connectors between panels with the operation, such as Passage, so the direction is clear. Use operation icons for Freeze and other markers in place of generic squares.
- **Timeline.** For several destinations from one Passage, draw one shared vertical branch with a separate horizontal arm into each destination. Do not imply that one sibling is the parent of the next. Gently highlight the selected group's direct ancestry and connecting lines.
- **Since last Thaw.** Stop at each path's own Thaw or registration. Keep the selected group and event visibility when switching views. Show the stock name for a managed Thaw, even with the earlier source hidden.
- Check [Thaw boundaries](../../tests/test_lineage_range.R), [pool and branch highlighting](../../tests/test_lineage.R) and [both layouts](../../tests/lineage.mjs).

## M21 · Finding past work

Keep List as the default for Ended cultures. Lineage shows groups by their local end dates in a selected calendar month or that month and the preceding month. Keep connected groups together, preserve search and archive filters, and offer direct links to History and the full Lineage. Check [date windows and transfers](../../tests/test_ended_lineage.R) and [desktop and phone navigation](../../tests/ended.mjs).

## Cultr 5.3.0 · Cell counts

- **Suspension observations.** Record optional **Viability (%)** alongside live cells/mL. Preserve the distinction between an unrecorded reading and 0%.
- **Suspension History.** Show total live cells alongside live cells/mL in the Observation summary without opening the details. Use the total for that observation, including corrections. Omit the total when it is unknown and show a measured zero.
- **Passage summaries.** Use “Total source · 2.12E7 live cells” for the measured total in the harvested suspension before allocation. Keep this distinct from each destination's cells per vessel or target. Check both source and destination History, including pooled and combined Freeze & Passage records, and any corresponding summaries used by AI. Preserve the selected count format and existing calculations.

## M22-1 · Compact edit previews

**Cultr 5.4.0.** Show the previous and proposed values of each changed field. Match destinations and pooled sources by group ID, even after a rename or a change in row order. Omit unchanged siblings and settings. Show the contents of added and removed destinations. On narrow screens, put the field name above the two values. Keep warnings, affected records and plan choices visible. Preserve existing confirmation rules and stored history.

Check [compound edits](../../tests/test_edit_preview.R), [mobile layout](../../tests/history_browser.mjs) and [Thaw date corrections](../../tests/thaw_counts.mjs).

## Cultr 5.5.0 · Markdown in Ask Cultr

Display basic Markdown and tables in new replies and reopened chats. Keep original text in browser storage and preserve verified History buttons. Check [desktop and phone layouts](../../tests/ai_chat.mjs), including horizontal scrolling within wide tables.

## Cultr 5.6.0 · Current cultures, Passage and Lineage

- Open **…** beside Feed and Passage from each [card or row](../../tests/grid.mjs). As of 5.6.1, show [Seeding density](../../tests/test_inventory_seeding.R) in the Observe area only for suspension cultures until the first observation.
- Support [suspension density](../../tests/suspension_groups.mjs) in live cells/mL alongside per-vessel counts and ratios. Keep **Cell suspension (mL, total)** as a separate manual entry for all sources.
- Continue [active treatments](../../tests/test_passage_treatment.R) across new Passages, keeping the original start and independent ends. Sort [Frozen stock](../../tests/frozen_stock.mjs) by freeze date, newest first.
- Offer both end-date sort directions for the [Ended cultures list](../../tests/ended.mjs). Start with the newest end dates and keep the Active cultures sort independent.
- Separate the Freeze icon from the Passage marker with a short branch. Show dotted blue Freeze and Thaw links, solid Split links and Medium change by default.

## Cultr 5.6.2 · Lineage timeline and suspension comparisons

- [Timeline](../../tests/lineage.mjs) drops the dotted line below Freeze, runs it parallel to the culture bar and turns down above Thaw. A fading trail distinguishes active groups from ended and truncated tracks.
- [Compare](../../tests/suspension_compare.mjs) shows the [starting density](../../tests/test_compare_density.R) for suspension cultures when known. The Day 0 point opens its source record and does not count as an observation.

## M23 · Ask Cultr improvements (5.7.0)

Ask Cultr remains read-only.

### M23-1 · Server-side conversation logging

[Server logging](openai-compatible-api.md#optional-server-logging) is **off by default**. When enabled, Ask Cultr shows a dismissible banner and a persistent red dot with a tooltip. The server records questions, replies, models, search arguments and outcomes independently of browser history. The retention period defaults to 30 days. Only server operators can configure logging or read logs.

### M23-2 · Ask Cultr usage questions

Ask Cultr reads individual topics from the same source as Help. The chat links to the topics it consulted. Looking up instructions alone requires no logbook query.

## M24 · Cultr container image

Provide a [local Linux image build](installation-options.md) with a documented port, data directory and environment variables. The same application can also run [directly in R or on Shiny Server](setup.md).

1. **M24-1** [Verified locally](../verification.md#container-image) on Linux AMD64 with the locked R library, non-root startup and offline restart.
2. **M24-2** [Verified locally](../verification.md#container-image) across container replacement, a same-format update, separate volumes, standalone recovery and rollback.
3. **M24-3** [Documented the image](container.md) and [verified locally](../verification.md#container-image) with Chrome, MCP, alternate settings and a simulated API.
4. **M24-4** [Rehearsed the Linux AMD64 build](../verification.md#container-image) with notices, version checks and a layer inventory. See the [local build policy](installation-options.md#m24-4--check-local-builds).

## Cultr 6 release work

### Observation simplification

M25 consolidated Observe / Feed and [retired three supplemental observation fields](m25-workflows.md#observation-details). Cultr 6 removes `scope`, `sampled_quantity` and `value_basis` from `observations` and stops writing placeholders. The [offline converter](upgrade.md) creates a new schema 3 database from a standalone schema 2 backup. Historical change entries remain intact.

Check fresh and converted schemas, readings, dates, notes, `target_quantity`, links, corrections, edits and voids. Verify that older plans no longer supply observation counts. Test restore in Cultr 6 and rollback with the untouched Cultr 5 backup.

Keep [README Setup](../../README.md#setup), [R setup](setup.md), [Docker instructions](container.md), the [changelog](../../CHANGELOG.md) and restore Help aligned with the tested procedure. Document the [companion stores](recovery.md#preserve-backup-history-and-ai-settings) excluded from a standalone backup.

### Release checks

The [M29 review](../verification.md#m29-publication-review), [M30 checks](../verification.md#m30-release-candidate) and public checkout check above covered the first release. Reuse the relevant checks for later releases. Follow the [database upgrade policy](../data_dictionary.md#database-upgrades) and keep the [security reporting instructions](../../SECURITY.md) current.

- Review the release tree, all published Git history, author metadata, screenshots, demo records, example configuration and hosted attachments. Exclude credentials, local paths, site-specific deployment records, live databases and private check results.
- Review licenses and notices for the source tree and build recipe. Verify that release assets exclude prebuilt images.
- Verify the default local binding, document the trust boundary and provide a private route for reporting vulnerabilities. Check MCP permissions, external model consent including fallback, request costs, server logs and credential handling with synthetic keys.
- Confirm that exports are usable outside Cultr. Test a fresh install, an existing 5.x backup, restore into a separate instance and rollback. Verify the release notes describe any conversion and the limits of standalone backups.

## After the first public release

| Stage | Version | Implemented behavior |
| --- | --- | --- |
| M31 | 6.0.2 | Current cultures starts grouped by lineage and respects saved choices. Small grids fit without nested scrolling. The logo keeps its color on hover. The [README](../../README.md#highlights) includes desktop and phone examples. |
| M32 | 6.1.0 | [Ask Cultr](ask-cultr.md#m14-4--conversation-and-navigation) stays available in record and schedule forms. Switching views preserves drafts on desktop and phone. |
| M33 | 6.2.0 | [Form attachments](ask-cultr.md#form-attachments) let Ask Cultr guide data entry. New questions include unsaved fields by default. Users can inspect or omit the attachment and add notes, reasons and operator names for one question. |
| AI settings | 6.3.0 | [Model settings](openai-compatible-api.md#3-add-and-test-a-model) include reasoning effort and a shared question timeout. Chat shows response times. Optional logs capture timings and available token counts. |
| AI connections | 6.3.1 | Server operators can [restrict each connection to specific model IDs](openai-compatible-api.md#1-choose-a-connection), including fallback models. |
| Current cultures | 6.3.2 | Saving preserves the operator's filters. **Last feed** marks dates supplied by Passage with **(passage)**. **New plan** opens the schedule editor for the selected group from the grid, list or group page. |
| Phone entry | 6.3.2 | Observe and Feed keep their scrollable group tabs with a more compact date row and footer. Enter advances through counter readings in Passage, Freeze and Thaw. The browser handles scrolling. |
| Treatments | 6.4.0-dev | Hover over or tap **+N** for additional names and ages. [Passage](../../tests/test_passage_treatment.R) keeps original starts across pools and lets each destination end selected entries independently. Treat and Passage plans can include names and **Keep active**. |
| M35 · Plan printing | 6.4.0-dev | [Checklist and Worksheet](../../tests/plan_print.mjs) share selection, filters and paper sizes. The default checklist aligns each branch with its destination. Worksheets leave room to write undecided values for Passage and Freeze. |

## Pending work

### Product design principles

- **Everyday work.** Show only what helps the operator decide or act now. Reuse context, give immediate feedback and keep occasional details within reach. Start with useful defaults so frequent actions stay quick without personal setup.
- **Validation and assistance.** Let the application handle routine checks and unambiguous corrections. Preserve entered values and flag the specific choice that needs attention. Ask before changing the meaning of a record, its target or the scope of a batch.
- **Occasional setup.** Favor practical flexibility in settings such as AI connections. Provide a working starting point, explain what the operator must supply and make failures actionable. Keep examples and diagnostics clear enough for a first-time user to complete setup with a general-purpose AI assistant if desired.

### AI assistance goals

Use these goals to guide improvements to the Ask Cultr system prompt and MCP tools.

- **Minimum.** A model in the GPT-6 Luna class should answer routine questions reliably, recover from tool errors and say when it cannot verify a result. A failed search must never become a claim that no records exist.
- **Ideal.** Use the current screen, selected group, available draft fields and relevant records to find the requested information or guide the operator through an entry or action. Ask only for missing details that affect the outcome, group related questions together and leave final approval to the operator.
- **Occasional complex cases.** Consider a [read-only MCP consultation](mcp.md#review-a-schedule-conflict) before building a specialized workflow for an uncommon situation. The model can compare alternatives and flag missing context. Cultr determines affected items, calculates dates, validates dependencies and shows changes for human review. Require fresh validation at save. A model response never authorizes a change.

### Proposed order

Prioritize reproducible problems with saving, reopening or restoring records over new features.

For the next minor update, review these Plans changes after M45 lands on `develop`.

- In Select mode, add controls to select all items or all items on a specific date. Decide how filters and items with an open date should affect selection.
- Make Grid entry easier to spot. Compare several icon options before choosing the button design.
- Explore sorting and grouping for printed tasks in Checklist and Worksheet. Keep date and time as the default. Compare presets (for example, group by operation within each day), separate grouping and sorting controls, and a short list of sort keys in priority order. Check how headings and page breaks affect readability.

### Recent work

| Stage | Focus | Implemented behavior |
| --- | --- | --- |
| M36 | [Redesign Plans](m36-planning.md) | 6.5.0-dev includes single entry, a weekly grid, planned outputs, [seeding units](m36-seeding.md), Day 0 reuse and [schedule changes](m36-planning.md#managing-saved-plans). Check phone keyboard and safe-area behavior on a device before release. |
| M34 | Open forms and prepare drafts | 6.6.0-dev includes [M34-1](m34-forms.md) for opening one verified form and [M34-2](m34-drafts.md) for suggested values with review and explicit user approval. |
| README follow-up | Show everyday recording | 6.6.2-dev adds animated [Highlights](../../README.md#highlights), desktop and phone recording demos and a single expandable gallery for Lineage, Compare, Plans and Ask Cultr. |
| Deployment follow-up | Reach one logbook through multiple addresses | 6.6.2-dev accepts multiple live URLs for [managed deployments](setup.md#optional-deployment-from-git). Add `--allow-local PORT` for localhost and IPv4 and IPv6 loopback access. |
| M37 | [Feedback and navigation](m37-feedback.md) | 6.7.0 adds save receipts, navigation cues, an optional compact grid and feedback on changed plans. Check phone keyboard and safe-area behavior on a device. |
| M40 | [Manage Plans through MCP](m40-mcp-plans.md) | 6.8.0-dev adds client-reviewed schedule changes, record links and server access modes. Check [receipt replay](../../tests/mcp_plans.py) and [live refresh](../../tests/plan_mcp.mjs) before release. |
| Record previews | [Simplify the review before saving](#record-previews) | 6.9.0-dev shows a branching view for Passage, Freeze, Thaw and Regroup. |
| M38 | Confluence area guide | 6.10.0-dev adds an optional visual reference for adherent groups in Observe / Feed. Dispersed and Clustered illustrate the same entered percentage. Check blank and zero readings, typed decimals, slider changes, group switches and the browser preference. Other donut charts, Treat, edits and suspension entries stay unchanged. |
| M41 | Record entry | 6.11.0-dev brings [scheduled dates](../../tests/plan_today.mjs) next to Date, shares one date across [Passage steps](../../tests/form_layout.mjs), groups [batch tabs by lineage](../../tests/inventory_lineage.mjs), supports [keyboard entry](../../tests/suspension_entry.mjs) and shortens edit headings. |
| M42 | [Find and reuse past records](#m42--find-and-reuse-past-records) | 6.12.0-dev adds culture days, previous-generation summaries, History from the Compare legend and a date preview for Reuse in Plans. |
| M43 | [Connect Plans with actual records](#m43--connect-plans-with-actual-records) | 6.13.0-dev adds date-based suggestions, batch link review, earlier work in Today and links from saved records. |
| M23-3 | [Improve Ask Cultr and MCP searches](#m23-3--improve-prompts-and-mcp-tools-from-observed-failures) | 6.14.0-dev adds compact historical lookups, lab calendar ranges and follow-up context. |
| M44 | [Simplify Frozen stock](#m44--simplify-frozen-stock) | 6.15.0-dev groups lots by cell line and clone, shows vial balances and shares the lot picker with planned Thaw. |
| M45 | [Simplify everyday workflows](m45-workflows.md) | 6.16.0-dev focuses Reuse in Plans on record selection, separates Schedule from recording, shortens plan headings and puts Reference data under Options on all screens. |

Track beta feedback as it arrives. Check Next and Done on a physical iPhone, including whether the keyboard keeps the next field in view.

### M44 · Simplify Frozen stock

**M44-1 · Starting point and use cases.** Before M44 the inventory included exhausted stocks and lacked separate clone, passage and freeze date searches.

| Starting point | What the operator needs |
| --- | --- |
| A vial in hand | Match the full label or location, including long labels and generated names for unlabeled stocks. |
| A cell line or clone | Compare available lots by passage at freezing, date, remaining vials and location. |
| A source group | Inspect [each contributor](../../tests/frozen_stock.mjs) to a pooled stock, then return to the same search and scroll position. Keep exhausted stocks discoverable for past work. |
| A planned or completed Thaw | Distinguish a [listed stock](../../tests/thaw_counts.mjs) from external vials before entry. Only a managed Thaw deducts inventory. |

**M44-2 · Agreed layout.** Group lots by cell line and clone, with a lot count and a total of remaining vials in each collapsible heading. Show the remaining and original counts on every lot. Draw individual vials for small lots and use a single vial with a multiplier for larger ones. Selecting the stock label reveals the full label and details inline. Keep source History and Thaw directly accessible.

**M44-3 · Agreed row and details.** Show cells or well equivalents per vial in the list. Use a dash for missing contents. Draw up to six vials based on the original count and fade used vials. For larger lots, show one vial with a multiplier. Always keep the numeric remaining and original counts visible. Preserve the start and end of long labels where space allows. Start with all details closed and expand one lot at a time. Show the full label and any recorded confluence, freezing medium, volume per vial and notes inline.

**M44-4 · Agreed search and sorting.** Keep search visible. Match all space-separated terms across the stock label, cell line, clone, source groups, location, passage and freeze date. Search all pages before grouping and counting. Put the cell line and clone picker, lot order and Show exhausted under Filters. Keep active choices visible and removable when Filters is closed. Hide exhausted lots by default and offer to show them if they are the only matches. Order groups by their newest available freeze. Within each group, offer newest first (default), oldest first, lowest passage or most vials.

**M44-5 · Agreed Thaw workflow.** From Plans, Record now opens the available stock list with the planned item in view. Select a lot or choose Use external vials. Retain the plan link by default. From Frozen stock, open Thaw directly and choose any plan link explicitly. Keep Copy values separate from Link on save.

- Show the selected lot and the remaining count before and after the entered quantity. Warn if the planned count exceeds availability. Allow a valid actual count and reject quantities above the current balance. Never silently reduce a quantity or switch sources.
- Reserve no vials when scheduling. Only a successful save against a listed lot deducts stock. External vials leave inventory unchanged. Complete a pending item only when linked.
- Return to the starting view after saving. Refresh its data and offer View in the receipt to open the new group's History. Keep the stock list position and filters when returning from a source History, including each contributor to a pool.

**M44-6 · Scope and implementation order.** Target `6.15.0-dev` on `develop`. Share the stock list and existing Thaw form between both entry points. Keep the database schema, backup format, MCP and export contracts unchanged. No reservations, multi-lot draws or automatic lot selection.

| Step | Work | First local check |
| --- | --- | --- |
| M44-7a | Build one [stock list](../../src/stock_ui.R) using current [labels and source IDs](../../src/lifecycle_ui.R), clone, corrected event notes and the local freeze date. Filter, group by cell line ID, count and sort before slicing into pages of 20 lots. | Extend [inventory checks](../../tests/test_culture_search.R) with clones sharing a name, generated and duplicate labels, a pooled source, corrected data and a group spanning pages. Compare counts with the full filtered set. |
| M44-7b | Render the grouped rows, vial icons and one inline detail in both layouts. Keep full labels and actions accessible by keyboard and touch. | Check [Frozen stock](../../tests/frozen_stock.mjs) with 0, 1, 6 and 7 vials, a large lot, long labels, missing contents and both content units. Check independent source links and disabled actions on exhausted rows. |
| M44-7c | Connect search, Filters, sorting, pagination and return navigation. Keep the first result in view after a page change. | Check multi-field searches, active filter removal, exhausted-only matches, changing sort and returning from each pooled History. Recheck the 390 × 844 case where Next scrolled past the first result. |
| M44-7d | Add the lot summary, projected balance and planned-count warning to the existing [Thaw form](../../src/ui.R). Keep [server validation and stock updates](../../src/lifecycle.R) authoritative. | Extend [Thaw checks](../../tests/thaw_counts.mjs). For two planned and one available, allow one actual vial and reject two. Verify zero, invalid inputs, Preview, Back, Cancel and a changed balance. |
| M44-7e | Route [Record now](../../src/plans_ui.R) through the shared picker. Resolve the lot by ID independently of the Cultures page. Recheck the pending item and revision before opening the form. | Check [planned entry](../../tests/plan_entry.mjs) with a listed lot, external vials, no available lots, a canceled item, a reserved label and follow-ups. Confirm that copying values and opting out of a link remain independent. |
| M44-7f | Refresh the originating view and reuse the [saved receipt](../../src/saved_notice.R) to open the new group's History by ID. | Check [both origins](../../tests/stock_plans.mjs), link on and off, a failed save, consumption of the last visible lot, a repeated save request and a void. Verify inventory, group and completion counts together. |
| M44-7g | Update [Help](../../src/help_content.R), tooltips and [local checks](checks.md#browser-checks). Check README examples for affected instructions. | Run the combined workflow on a disposable local Shiny database in both themes at desktop and phone widths. Check Ask Cultr's existing source choices, record links and MCP stock reads. Finish with separate reviews for bugs and unnecessary complexity. |

**Implementation defaults to verify.** Repeat a split group's heading with totals for the full matching group. Keep unrecorded passages last when sorting by passage and exhausted lots after available lots. Return to page one on search, filter or sort changes. If saving removes the last lot on a page, move to the nearest nonempty page. Keep the Plans picker independent of the regular inventory's filters. When no stock is available, keep the external option explicit.

### M43 · Connect Plans with actual records

**M43-1 · Goal.** Record work once, see which scheduled items it completed and find what remains. A single group can have separate Observation and Feed records. Count groups, records and completed items separately. Keep ordinary entry uncluttered when there is no relevant plan.

**M43-2 · Observe / Feed.** Show a compact link control beside the reading and another beside Feed. Open a batch review from the linked count at the lower left. Both views edit the same choices. Count only links that would be saved. A blank reading, a standalone note or a skipped group cannot complete an observation. Zero is a reading. A Feed alone can complete only a Feed.

Use the following rules across record forms.

- Prefer the item opened through **Record now**. Keep a scheduled observation tied to its reading if entered. Keep the Feed link adjustable. Respect **Open without linking** in Ask Cultr and any operation the user left unchecked there.
- Otherwise preselect a single eligible pending item with the same group ID, operation and performed date in the lab time zone. Never match by label alone. Exclude **Needs review**, unresolved groups and unassigned items from automatic selection.
- For multiple matches, show the time, plan name and a short ID as needed. Offer **No link**. Keep other dates, **Date open** and unassigned items available for explicit selection where allowed.
- Recalculate automatic choices when the performed date changes. Preserve explicit selections and opt-outs across group switches, date changes and **Back to edit**. Show a date difference and offer **Use date**. Recheck stale choices before saving. Never silently substitute another item.

**M43-3 · Today.** Show all of today's pending items in one chronological list, independent of Plans filters. Keep tasks, unassigned items and items needing review visible with the appropriate action. Use **Feed** for medium changes. Mark past times with a clock and keep those items in Today. Keep notes to one line and move the plan name into details on phones.

Show earlier pending dates under **Earlier (n)**. Collapse this section on entry unless today is empty. In that case, show the earlier count in the header and expand it on entry. Hide the count if both are empty. Leave undated items in Plans. For each day with at least two eligible groups, show **Record observations (n)** with the groups and times. Take the first eligible observation per group in list order. Leave the remaining items pending.

**M43-4 · After saving.** Show the group count and the number of plan items actually completed. Derive completions from committed event IDs. Keep the usual receipt when no plan applies. Add one **Link to plan** row only for unresolved same-day matches. Suppress this prompt after an explicit opt-out. Keep the normal six-second receipt and use ten seconds for batches, backdated records or link suggestions.

Allow the operator to add a missing link from **Review**, **Last batch** or an expanded History record. Keep the saved event fixed, choose one compatible pending item and require **Confirm link**. Reuse the existing Plans action. Recheck eligibility and revision, update the schedule once and refresh counts. Do not create another record, change quantities or move follow-ups by label. Keep the full **Link existing record** path in Plans.

**M43-5 · Planned values.** On Passage and other applicable forms, show the selected item with **Link on save**. Offer **Copy values** only when the item supplies entries. Changing the selection or date never copies values. Copy only specified fields, confirm before replacing manually edited quantities and leave the performed date, measurements and notes intact. Keep the source item visible after copying, even if the date changes. Respect a manual opt-out. In Preview or Confirm, show which item will be completed and allow a change. Identify the copy source if it differs.

Keep existing destination mapping and explicit follow-up decisions. Recheck assignments if destinations or schedules change. Register group and Thaw have no source group, so require an explicit choice to link either operation. Check reserved labels against the final link. Freeze & Passage can complete only one item for the combined event. A rename alone cannot complete a split.

**M43-6 · Scope and implementation order.** Target `6.13.0-dev` on `develop`. Keep the database format, MCP and export contracts unchanged. Keep selection intent in the form. Leave unlinking, replacing an existing link and bulk reassignment deferred.

| Step | Work | First local check |
| --- | --- | --- |
| M43-7a | Share matching and selection rules across [record forms](../../src/plan_links.R) and [quick entry](../../src/quick_entry.R). Reuse existing server validation. | Check exact IDs, reused labels, mixed dates, ambiguous items, manual opt-outs and a changed plan. A failed batch must roll back every record and completion. |
| M43-7b | Connect [inline choices and batch review](../../src/quick_entry.js) to each group draft. | Exercise blank, zero, suspension readings, Feed alone, both operations, Reset, Enter and changing tabs. Check that suggestions alone do not trigger a discard prompt. |
| M43-7c | Update [Today](../../src/plans_views.js) and its [header count](../../src/plans.js). Reuse the daily queue. | Check earlier-only days, midnight, repeated observations, filters, tasks and a Passage needing review. Verify the actual queued IDs and remaining counts. |
| M43-7d | Connect [planned values](../../src/plan_record_ui.R) to [Preview and Confirm](../../src/ui.R). Keep transfer eligibility separate from completion eligibility. | Test a backdated entry, a plan without quantities, copying after manual input, multiple destinations, a pool, a reserved Thaw label and Freeze & Passage. |
| M43-7e | Show confirmed results in the [receipt](../../src/saved_notice.R) and its details. | Save two groups with three records. Compare two and three linked items. Check results from Cultures and Plans, with and without active filters. |
| M43-7f | Share one missing-link action across receipts and [expanded History](../../src/history_ui.R). | Confirm one of two matches. Check Cancel, prior opt-out, a voided event, an inherited row, an already claimed event and a stale item. Verify unchanged record counts. |
| M43-7g | Update [Help](../../src/help_content.R), check affected README examples and run the integrated workflow. | Repeat at desktop and phone widths in both themes on a disposable local Shiny database. Check Ask Cultr's explicit choices with the mock API and refresh after a plan change through MCP. |

Extend the [local checks](checks.md#browser-checks) at each step. Finish with separate reviews for bugs and unnecessary complexity.

### M42 · Find and reuse past records

**M42-1 · Priorities.** Make familiar tasks easier. Check the current group first, look back one generation on demand, then reuse selected records in Plans. Keep the current group in focus.

**M42-2 · History layout.** Show elapsed days, origin and the recorded seeding method and value together in the group heading. For a split ratio, also show the calculated live count per vessel when available. Distinguish the calculated value from a recorded target and the source total. Keep each operation on its own row and put secondary information in the expandable details.

Use the episode start as `Day 0`. Pair each day's elapsed time with the recorded lab date and weekday. Split and Rename keep the same start. Omit elapsed days if the start is unknown and stop counting when a group ends. A late registration never resets the culture clock.

**M42-3 · Previous generation.** Keep `From H21` collapsed by default. Expand it in place to see a short, read-only timeline by day for the preceding episode. Use corrected records through the transfer to the current group. Exclude sibling destinations and later work on the source. Split and Rename stay within the same generation. Link to the full source History for details, edits and reuse.

For a pool, let the operator choose one source at a time. Identify sources by ID even when labels repeat. For a thaw from recorded stock, show `Frozen from H21` through the freeze. Omit the link for external vials.

**M42-4 · History from Compare.** Place a History clock beside each group name in the chart legend. Put a vertical divider only between the clock and the remove button. Keep the name for highlighting and chart points for individual records. Open the group's History over Compare in browsing mode. Closing it preserves the reference, selected groups, highlight, filters, chart settings and scroll position.

When the operator chooses Reuse in Plans, default to the active Compare reference. Leave the target unassigned if the reference has ended. Keep follow-ups linked to their copied destinations and retain the candidate calendar shortcut for direct selection.

**M42-5 · Reuse in Plans.** Label the date picker **Plan start**. Default to today in the lab and allow date entry and one-day steps during selection. Keep the date editable in the draft. Label the earliest selected effective lab date `Day +0`, even if a filter hides it. Preserve the gaps to subsequent dates. Changing the selection keeps the chosen plan start. Update dates, weekdays and offsets together.

On wide screens, align **H17 history**, **H22 plan** and **Record** in separate columns. Keep operation names close to their values. Show the proposed date and offset only for selected records. Use a single date heading for records on the same day unless their effective dates differ. On phones, put the recorded and proposed dates together above the rows. Keep weekdays visible, shorten same-year dates and include the year where needed. Show full dates in Preview.

In selection mode, clicking a selectable row or its checkbox toggles the record once. Use a separate chevron for details. Keep ordinary History row behavior unchanged. Collapse **Copy options** by default. Include quantities and treatments initially, with time and attached notes off. A standalone Note still becomes a Task. Keep filters, Select matches and Show selected.

Use **Preview** to open the existing draft directly for straightforward assignments. Retain the assignment step for branches, multiple groups, missing targets or an explicit change. Register group and Thaw create new planned groups. Preserve linked destinations, Edit details and Edit in grid. Cancel keeps the History selection. Only Save creates items.

**M42-6 · Scope and implementation order.** Target `6.12.0-dev` on `develop`. Reuse existing History, lineage, Compare and schedule data. Keep the database format, MCP and export contracts, chart calculations, ordinary schedule duplication and plan completion rules unchanged. M43 covers links between planned and completed work.

| Step | Work | First local check |
| --- | --- | --- |
| M42-7a | Resolve the corrected episode start, end, origin and selected destination from [History](../../src/service.R) and [ended outcomes](../../src/ended.R). Share the result between the page and dialog. | Test date-only and timed starts, unknown starts, late registration, corrections, same-label transfers, Split and Rename. Verify destination values for both culture modes. |
| M42-7b | Render the [group heading and daily rows](../../src/history_ui.R). Keep the recorded target, calculated quantity and source total distinct. | Check active and ended groups, missing counts, filters, history order, edit and void actions at desktop and phone widths. |
| M42-7c | Load the previous episode on expansion. Use [lineage edges](../../src/lineage.R) to identify the contributing source and transfer by ID. Preserve access to immediate split parents. | Check partial transfers, pools, stock from Freeze & Passage, external vials and Full history → Back. Exclude voided events, unrelated branches and later source work. Keep the disclosure open during a header refresh. |
| M42-7d | Connect [legend clocks](../../src/compare.js) to the existing History dialog. Separate the initial selection mode from the reference ID used for reuse. | Compare the clock and calendar paths. Reopen after a prior selection, check active and ended references and confirm that closing restores the comparison. |
| M42-7e | Share the [lab calendar](../../src/plans_dates.js) and [reuse rules](../../src/history_plan.R) across selection, assignment and Preview. Keep Plan start available even when the target needs review. | Check reverse selection, hidden records, corrected starts, shared dates, year boundaries and removing the earliest item. Match the displayed dates to the saved dates. |
| M42-7f | Apply the compact date columns, row selection, copy options and Preview action to [History reuse](../../src/history_plan.js). Limit changes in the [shared draft](../../src/plans_reuse.js) to the History flow. | Check touch, mouse and keyboard selection, independent details, Cancel, editing, destination links and Save. Repeat ordinary History and Duplicate as regression checks. |
| M42-7g | Update Help and check affected README examples. Run the complete flow on a disposable local Shiny database in both themes and at desktop and phone widths. | Open H17 History from H22 Compare. Select Dec 9 and 11, 2026 and start on Dec 21. Expect Mon Dec 21 (`Day +0`) and Wed Dec 23 (`Day +2`). Move the start one day and verify Tuesday and Thursday without changing either culture. |

Extend the [existing local checks](checks.md#browser-checks) with each step. Prioritize `history`, `freeze-passage`, `compare`, `suspension-compare`, `history-plan`, `schedule`, `plan-grid` and `help`. Finish with separate reviews for bugs and unnecessary complexity.

### Record previews

The [branching preview](../../src/preview_ui.R) keeps the source balance and total together. Each destination shows the group, passage, vessels, requested amount and calculated volume per vessel when available. Selecting a card reveals measurements or conditions. Warnings, treatment changes and schedule choices stay visible.

Check [multiple destinations and retained labels](../../tests/form_layout.mjs), [pooled sources](../../tests/saved_notice.mjs), [Freeze & Passage](../../tests/freeze_passage.mjs) and [remaining vials after Thaw](../../tests/thaw_counts.mjs). Preserve the draft when returning to edit. Keep correction differences and affected records visible.

### M23-3 · Improve prompts and MCP tools from observed failures

6.14.0-dev covers recurring lookup mistakes with [synthetic history search tests](../../tests/test_ai_history_search.R). Ask Cultr and MCP share the same fields for dates, observed values, Passage quantities and related records. Ask Cultr supplies calendar ranges, distinguishes History links from the groups discussed and fits whole rows into the existing result limits. Optional server logs record search rounds, sizes and errors.

When checking future changes, compare the answers and search attempts on the same fictional records. Include missing values, reused labels, corrections, split groups and differences between plans and actual work. Keep private logs out of the repository.

### M34 · Future AI-assisted recording

**M34-1 · [Open one form](m34-forms.md).** Ask Cultr can open one verified record form, including Edit. See the linked specification for selection, schedule links, draft protection and acceptance checks.

**Complex work via MCP.** External clients can [inspect schedules and compare alternatives](mcp.md#review-a-schedule-conflict). [M40](m40-mcp-plans.md) covers schedule changes and operator approval in the client. Ask Cultr keeps its existing form workflow.

**M34-2 · [Prepare a draft](m34-drafts.md) (6.6.0-dev).** Fill new Observe, Feed, Note and single-source Passage records. Support corrections to saved Observe, Feed and Note records. Keep Passage corrections manual. Review conflicting fields together and let the operator select which replacements to apply. Require **Preview** before saving an assisted draft.

Use past entries to suggest relevant follow-up questions. For example, if the operator usually records a count, ask whether they have one for this entry. Keep optional details skippable. Never treat a past value as a fact about the new record.

**Optional images.** When the chosen model accepts images, let the operator select a screenshot or photo for advice, a new entry or a correction. Show the image and destination before sending it. Keep advice separate from changes. For a draft, flag uncertain readings and ask for clarification rather than guessing. If the model lacks image support, keep text entry available. Before implementation, decide how to handle image retention, logging and fallback to another model.

**Confirmation in Ask Cultr.** For AI-assisted entries and corrections, use the normal validation and preview to show the proposed values, affected groups and warnings. Show before and after values for corrections. Let the operator adjust or cancel the draft. Only the operator can approve the displayed version and select **Save**. Changes require a fresh preview and approval.

### Deferred ideas

- **Plan corrections.** Defer bulk group reassignment (M36-10b) and unlinking a performed record (M36-11) until real cases justify them. Keep actual records intact when correcting a schedule. Voiding a valid record can affect downstream entries and inventory.

- **Optional group label templates (long term, undecided).** Consider user-defined suggestions such as `{PREFIX} P{PASSAGE_NUMBER} {PASSAGE_CELL_NUMBER_SCIENTIFIC} {PASSAGE_DATE}`. Keep the [current numeric suggestion](../../src/branching.R) as the default. Before adopting templates, clarify the count and date for each destination, missing values, conflicts with reserved labels and how to preserve manual edits. Keep setup separate from routine entry.
- **Images for Ask Cultr.** Revisit the [image proposal](#m34--future-ai-assisted-recording) after text drafts and approval work reliably.
- **Repeat a previous target (M25-6).** Keep **Copy values** as the only shortcut. [Do not predict or prefill a previous target](m25-workflows.md#decisions-and-remaining-options).
- **AI scheduling assistance (formerly M14-6).** Revisit after reviewing actual [Ask Cultr](ask-cultr.md) use. Revisit automatic conversation summaries only if the current history limits prove restrictive.
- **Multilingual interface.** Revisit additional languages after the interface settles. No implementation is scheduled.

### Browser Back and Forward (last priority)

Revisit browser navigation last, once the other workflows have settled. Decide which page and group changes should create history entries. Restore the selection, filters and scroll position. Protect unsaved drafts and keep record submission out of browser history.

## Thaw date correction

A Thaw creates a culture episode. Its performed date and the episode start share a single control in Edit. The [date correction tests](../../tests/test_thaw_dates.R) and [browser scenario](../../tests/thaw_counts.mjs) cover the following behavior.

1. Offer a date with an optional time for both managed and external Thaws. Show the old and new start, plus the groups that share the episode through Split, in Preview.
2. For a managed stock, preserve the order of its Freeze or Freeze & Passage and all recorded Thaws. Check the preceding and following draws. For either source, check later records across the episode, including a pooled Passage owned by another group. Exclude the Thaw being edited and its original start from these limits.
3. In the existing edit transaction, update the event, its stored operation and the episode start and precision together. Rebuild ordering for both dates and check downstream date-only transfers. Preserve all other entered dates, stock quantities and links. Show the blocking operation and local date when a change is invalid.
4. Run the same checks in the rolled-back preview and again at save. Record one correction. Verify History, elapsed time, Lineage and Compare after reopening, including date-only changes, multiple draws, Split and a rejected edit that leaves all values intact.

## Branching scenario

Register G01 as five like-condition 10 cm dishes seeded with 5E5 live cells each. Two days later passage one dish into three plates. Leave four G01 dishes active. Give the child plates a new episode. Administratively divide the remaining four into G02 and G03 with two each. Preserve their original episode, seeding time and passage. Record the distinct treatments Plasmid A and Plasmid B as condition labels. Earlier observations retain their original target. After restart check quantities, conditions, biological provenance and administrative links.

| ID | Acceptance criterion |
| --- | --- |
| A01 | One of five passaged leaves four and an unspecified parent dish. |
| A02 | Splitting four into two plus two or moving two while keeping two in the source preserves quantity, passage and seeding time. |
| A03 | Under M12, a one-vessel group can be created by Split. Earlier readings remain group-scoped. |
| A04 | Selecting a plate vessel shows **Number of plates**. Three plates count as three culture units. |
| A05 | One reading for a group of five dishes stays one independent observation. |
| A06 | Live 1.2E6/mL, 5 mL, 80% gives 6E6 live, 7.5E6 total, 1.5E6 dead. |
| A07 | Total 1.5E6/mL at the same volume and viability gives identical results. |
| A08 | Missing or zero viability yields only supported values. Reject contradictions. |
| A09 | Apply only outstanding dilution. Keep an instrument-corrected display unchanged. |
| A10 | Five pooled parents, 10 mL, 5E6 live and 1:10 give 0.2 mL and 1E5 live per destination. |
| A11 | Six such destinations use 1.2 mL and 6E5 live cells. |
| A12 | A subsequent identical aliquot still uses 0.2 mL. |
| A13 | Reject excess source vessels. Warn on calculated Passage shortfalls and allow confirmation without changing the entered targets. |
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
| A29 | Switch to Family and back. Keep both filter settings and the selection. Verify that a corrected pre-split observation appears once on the original group with the original group size when enabled. |
| A30 | Follow a reused label, Split, pooled passage with multiple sources, and freeze/stock/thaw. Check the actual source links, episode boundaries and date precision. |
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
| A38 | For both an operation and a task, verify the lab-local default date, save a date without a time and reopen it without an invented time. Clear the date and verify that the pending item appears in Date open and contributes neither to today's count nor to the next item in Cultures. |
| A39 | Assign a date to an unscheduled item, postpone it and clear the date again. Verify the count and next item after each save. Reopen the item and check the previous and new schedule for every change. |
| A40 | With the browser and lab in different time zones, select Saturday, December 12, 2026 and Monday, December 14, 2026 in separate rows. Verify weekday headings, immediate updates during edits and consistent weekdays after saving in Plans, Cultures and change history. |
| A41 | Set up a one-week or two-week schedule manually. Copy existing items and adjust a single date independently. Verify that the source stays unchanged and that moving to a later week creates no additional items. |
| A42 | Duplicate a single item, a whole plan and a selection from a date range spanning several plans, including an unnamed single item. Choose an arbitrary destination date using the calendar. Check that there are no fixed week shortcuts and that only the selected items are copied. |
| A43 | Select items from two plans with the same name and two unnamed standalone items. Verify that Preview defaults to keeping the original grouping and saving creates four independent copies. Repeat with Combine into one plan and leave the name blank. Verify one new plan containing all selected items. Both runs leave the sources unchanged. |
| A44 | With fresh browser preferences, open Cultures and visit Plans. Verify that Calendar shows two weeks. Select four weeks, switch to List and reload. The app opens on Cultures. Plans remembers List with Date grouping and Calendar retains its four-week span. Repeat with Plan and Culture grouping. |
| A45 | Drag a timed item to another day and move a date-only item using the date picker. Verify the new weekdays, unchanged local time or absence of time, and the previous and new dates in schedule history. In List, Date reflects the move, Plan preserves grouping and progress, and Culture shows each item under its assigned group. Culture History stays unchanged. |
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
| A61 | Historical M6 template creation and reuse check, superseded by M12-5a. |
| A62 | Historical M6 template naming and archiving check, superseded by M12-5a. |
| A63 | Postpone a plan from a date-only or timed item. Check the preview, Back, Close, confirmation and history. Verify other plans, completed, canceled and unscheduled items remain unchanged. Reject stale sets and invalid local times without partial writes. |
| A64 | Open Print with the browser and lab in different time zones. Check the lab's current date, both ends of a date range and a single plan among plans with identical names. Select individual items across views. Only an explicit selection includes undated items, listed last. |
| A65 | Check that Notes starts on and Plan name and Completed start off. Toggle each and confirm that canceled items stay excluded. Check group labels, proposed passage destinations, titles and checkboxes. Verify that previewing, closing and printing leave schedule and actual records unchanged. |
| A66 | Preview several days on Letter and A4 and save as PDF. Verify portrait pages, continuous weekday and date headings, no empty days, timed items first, intact rows, print timestamps and page numbers. |
| A67 | Check the selected culture's quantity before scheduling and after saving a different actual quantity. Leave the reason empty. Confirm that the header and inventory reflect the saved record and schedule history retains the planned quantities. |
| A68 | Copy optional quantities from Plans and Cultures. Check reordered and missing destination tabs, blank fields, both vial content formats, cell display options and volume units. Verify copies, printing and stale revisions. |
