# Cell culture management Shiny app

English implementation reference for the December 11, 2026 handoff, version 0.1. The sections follow the original handoff. **Decided** requirements take precedence over earlier conversations. **Recommended** designs can change with a recorded ADR. **Verify** items require evidence from the actual environment. Read the [roadmap and acceptance matrix](roadmap.md) for milestone boundaries and the [data dictionary](../data_dictionary.md) for current storage details.

## 0. Purpose and decisions

Use [M12](#m12-simplification-and-refinement) for the current workflows where earlier milestone descriptions differ. Cultr starts with the [current schema](../../src/schema.sql). This release accepts only databases and snapshots created in this format. It does not convert earlier files or browser preferences.

**Repository language.** Write all repository deliverables in English, including documentation, code and comments, UI text, logs, tests, fixtures and test output. Accept UTF-8 labels and notes entered by users.

**Performed date and time.** Use **Date** and **+ Time** wherever a performed date can be entered. Default to the current lab date. Expand the time when editing a timed record. **Remove time** keeps the selected date. Accept typed local minutes and 15-minute presets. Preserve date precision in previews, records, corrections, linked plans, inventory and both Lineage views. Keep the exact audit timestamp independent of the performed date. A date-only start uses calendar days for elapsed time.

**Passage recording clarification, December 11, 2026.** Record each distribution, including an entered live-cell target when the count is unknown. Missing measurements produce a warning for an unverified target and leave unsupported quantities unknown. Tube volume is optional. The operator-facing forms omit liquid balances. A fully harvested parent can pass its display label to one successor with a separate ID and episode. The current storage and calculation rules are documented in the [data dictionary](../data_dictionary.md).

Begin at the current-cultures list. Select a culture and record daily work with few inputs. History and provenance follow from those operations. The first release runs in a single lab, for one operator, on a trusted intranet. Shiny Server is the main deployment, with local launch supported. Unify routine startup, shutdown and upgrades. One-time setup and auxiliary processes are acceptable.

Prioritize the active list, observation, feed, passage, groups, counter input and external MCP reads and writes. Under [M12-1c](#m12-1c-record-fields), a culture group represents one or more vessels managed together. The operator can mark a vessel with its group label. Standard seeding quantities use live cells. Confluence is a separate metric. Keep each observation linked to the group and vessel count it described.

## 1. Release scope

M0–M4 together form the initial release. Maintain minimal masters for lines/clones, vessels, media, treatments and locations. Allow accession of an ongoing culture. Daily records ultimately include observation, feed, passage, group split, treatment, cell or supernatant collection and ending a group. Freeze/thaw records connect source cultures to frozen stocks, vial counts, storage locations and destinations. A detailed freezer map is optional. Support transaction safety, duplicate protection, correction history, backups and restoration. The UI must reflect external writes.

Defer lineage graphs, historical curve comparison, culture plans, protocol output and AI review. Keep future multi-user support possible. Initial scope excludes login, OAuth, user administration, roles, multiple labs, cloud synchronization, offline merge, image analysis, custom model editors, chat and arbitrary SQL/R execution. Add tables and screens as their workflows become usable.

## 2. Operator workflow

Show one row or grid card per active group. Default to the grid and remember the layout in the browser. Highlight the search field while a filter is active. Switching layouts preserves search, sort order, pagination and selected group. Expand history on demand. Display the label, searchable cell line/clone, nullable passage and its provenance, vessel type and occupied quantity, medium, treatment, location, elapsed time since seeding/thawing, status and the latest observation with its unit and date. Frozen inventory is a separate view. Internal IDs remain stable as display labels change. Long notes belong in details.

For passage, choose the source groups and the vessel count from each. Show the available quantity beside each parent's harvested quantity field. State whether several parents are collected separately or physically pooled. Enter recovery and optional counting, then enter one destination row per condition with vessel, quantity and seeding instruction. Reuse applicable values. Preview the source consumption, remaining parents, destination quantities and conditions, required live cells, suspension volume and warnings. After save, return to current groups and the recorded history.

Sort active cultures by last observation (newest first by default), time since start or group label. Use the latest eligible pre-split observation for both display and sorting. In Grid and List, show **…** after Feed and Passage to open other actions for that group. Ended cultures have an independent sort selection with both end-date directions, newest first by default. Order frozen stock by freeze date, newest first.

Start history with the oldest record, keep events on the selected branch and allow a one-step return when browsing ancestors. Warn at preview when important optional context is missing. Preserve validation of identity, inventory, chronology and operation-specific constraints.

Allow accession with unknown ancestry, passage or start. With an unknown parent passage, allow the operator to supply the destination number during passage. Keep registration time separate from seeding time. Preserve day-only precision for historical dates. Corrections must retain the original value, replacement, any supplied reason and recording time. Protect descendants from destructive edits. If a correction's downstream impact cannot be handled, restrict that operation explicitly.

## 3. Episodes, groups, provenance and scope

An episode spans a biological start (seeding or thawing) through passage or termination. A group is a set of like-condition vessels within that episode.

| Operation | Episode and quantity semantics |
| --- | --- |
| Passage/reseed | Create new destination episodes. Link the actual source groups and quantities used. Unused parents continue. |
| Thaw | Start a new episode linked to the source vial or vial group. |
| Regroup | Rename an active group, split it or do both in the same episode. Preserve passage and start time. End the original group only when all vessels move to multiple successors. A single vessel can form a group. |
| Feed, observe, treat | Record each action as a separate event within the episode. Each Treat shows the entered name, with its time and any note. Keep repeated entries and allow individual corrections. Split groups share earlier history. A new episode accepts its own initial treatment. |
| Cell collection | End only consumed units. The unused remainder can continue. |
| Supernatant collection | Record sample provenance and volume. The cultured vessels continue. |

Represent biological and administrative relations with distinct types. Use a relation table allowing multiple parents. For five dishes, store one group with quantity five. After consuming one dish, record the group-level source and quantity one, leaving four. Splitting those four into two groups of two preserves their combined quantity. Do not generate dish IDs 1–5. Successors can reference earlier events with their original group and vessel count. Count each plate as one vessel. Well equivalents per frozen vial remain a separate measure.

Record one observation per entry. Preserve the group and vessel count at the time of the reading across later splits and changes in membership. Use the note for any sampling or method details. Older records can contain observation scope, sampled vessel count and value basis. Edits and voids may discard these retired fields.

Batch handling does not imply physical pooling. A pooled suspension has its own identity, actual source groups and counts used. Several destination conditions can share the same single counter reading. Exclude mixed cell lines or incompatible passages from routine pooling. Do not silently average unlike vessels.

## 4. Counter inputs and calculation rules

Accept scientific notation. The primary inputs are live or total concentration in cells/mL, full represented suspension volume in mL and optional viability in percent. Secondary modes may accept live plus dead concentrations or total/live/dead cell numbers explicitly representing the entire suspension. Counts from a counter's sampled field require a known sampled volume before extrapolation. Keep secondary modes out of the main form until needed.

Let V be full suspension volume, v be viability divided by 100 and C be concentration after outstanding dilution correction. For live input, Nlive = Clive × V, Ctotal = Clive / v when v > 0, Cdead = Ctotal − Clive. Multiply the concentrations by V for total and dead numbers. For total input, Clive = Ctotal × v and Cdead = Ctotal × (1 − v). Multiply each concentration by V for its cell number. With unknown viability, live input still gives Nlive and total input gives Ntotal. At zero viability do not invert a live reading. Reject positive live concentration paired with zero viability. Example: 1.2E6 live cells/mL in 5 mL at 80% gives 6E6 live, 7.5E6 total and 1.5E6 dead cells.

Store the original reading, unit, mode, optional instrument and formula version. Use the operation's date and optional time for the measurement. Apply only outstanding dilution. A corrected instrument display uses factor one. The full volume represents the suspension, independent of slide volume. Track optional sampling consumption separately from volume available for seeding. Zero and missing have different meanings.

Show cell counts and densities with up to two fractional digits in the selected notation, including the mantissa of an exponent such as 1.17E6. Keep input values, stored numbers and calculations at full precision.

Require nonnegative concentrations and numbers, positive volume and 0–100% viability. If multiple readings are supplied, retain the chosen calculation basis and original displays. Distinguish rounding discrepancies from material inconsistencies using explicit tested tolerance settings.

## 5. Seeding by live cells and split ratio

Use live cells per dish, plate or flask. Show live cells/cm² for adherent groups using the vessel's documented area. A vessel name or nominal diameter cannot establish growth area. For suspension groups, show live cells/mL using the destination volume per vessel. Allow a target in live cells/mL and retain it even when the per-vessel count is unknown. Keep total collected volume separate and optional.

Multiply each per-vessel dose by the number of vessels and sum across output rows. Calculate required mL when concentration supports it. Leave unknown values missing. Before the first observation, Current cultures shows **No observation** for adherent cultures. Only suspension cultures show the Passage **Seeding density** when available. Never create an observation from a target.

**Decided:** 1:r assigns 1/r of the recovered cells from one parent-dish equivalent to one destination. Let P be the number actually harvested, Vref the fixed homogeneous reference volume and Nlive,ref its total live count.

```text
parent equivalents per destination = 1/r
fraction of reference pool per destination = 1/(P*r)
mL per destination = Vref/(P*r)
live cells per destination = Nlive,ref/(P*r)
```

Harvesting one of five uses P=1. Pooling all five uses P=5. Separate recoveries use their own references. Five pooled dishes, 10 mL, 5E6 live cells and 1:10 give 0.2 mL and 1E5 live cells per destination. Six destinations use 1.2 mL and 6E5 live cells. The next identical aliquot remains 0.2 mL even after the first draw leaves 9.8 mL.

Keep reference and available volume separate. Fix the reference after final resuspension and counting. A subsequent dilution or mixture requires a new explicit state or an unsupported-operation restriction. A pooled parent equivalent is an average, without individual dish measurements. Do not assume a vessel-area correction when mixing unlike parents. The default is compatible source vessels and lines. For unlike sizes, prefer live-cell specification. A dish-to-plate ratio keeps its parent-equivalent meaning. Never derive cell count or child confluence from coverage alone. Warn on calculated shortfalls. Validate what can be checked without counting and disclose unavailable estimates.

## 6. Storage, time and integrity

Use SQLite on persistent local disk, with DBI/RSQLite and shared R functions. Place DB files outside release directories and live network/sync folders. Separate stable IDs from labels. Use SQL NULL for missing data. Store exact instants in UTC and configure display time zone, initially America/New_York. Maintain current state and immutable historical snapshots without requiring complete event sourcing.

| Concept | Data to retain |
| --- | --- |
| Line/clone and vessel | Stable master IDs, name, clone, source and notes; vessel unit and culture area with source. |
| Episode and group | Line, biological start and precision, passage, start event; group ID, episode, label, vessel, active quantity, conditions, status and revision. |
| Event and target | Operation, performed/recorded time, channel, target group ID, quantity and target revision at the event. |
| Observation | Reading, target group, performed date and optional time. |
| Suspension and measurement | Sources and actual counts harvested, reference volume, original counter values and calculated results for the passage. |
| Allocation and relationships | Parent, child, suspension, event, amount, relation type and provenance precision. |
| Frozen stock | Optional label, initial and remaining vial counts, storage, source and thaw use. |
| Draft and audit | Proposed changes, request ID, payload hash, target revisions, committed state, correction trail. |
| Schema and change versions | SQLite application ID, schema version and transactional change counter. |

Commit one complete operation atomically. Avoid external calls while holding a DB transaction. Replay of the same request ID and payload returns the original result. A different payload with the same ID fails. Reject stale previews, including conflicts between two tabs. Preserve history on correction. Use consistent SQLite backups (e.g. online backup), with first-use, pre-update and routine backup instructions plus a restore test on a separate DB.

## 7. Architecture and external tools

Use Shiny for normal operation. Keep service, domain, storage, UI and integration responsibilities distinct. First verify MCP on the Shiny app's own HTTP listener. A development package such as shinymcp requires compatibility testing. If colocation fails, use a small same-host MCP process sharing the same R service and common lifecycle. A blocking MCP server does not belong in a Shiny reactive handler. Stdio is useful for same-host clients. Verify the actual remote client route separately. An independent REST API needs a demonstrated requirement. Pin tested dependencies and record the transport decision in an ADR.

Offer bounded current list/search, group history, reference data, operation preview, explicit commit and request-result lookup. Return structured, versioned fields and units. Use stable error codes such as VALIDATION_ERROR, CONFLICT and INSUFFICIENT_QUANTITY. Preview returns a draft ID, changes, calculations and warnings. Commit checks the stored revisions and request ID. The MCP client must invoke ordinary tools and recover confirmed writes without a browser. UI embedding is optional. Reflect external commits through a DB change counter, for example with reactivePoll.

Preview and commit help prevent mistakes. They do not authenticate a person or prove human approval. Document client confirmation settings for consequential writes. Later, a stronger deployment may require approval in Shiny.

## 8. Trust boundary

Network operations owns network isolation and verification of reachability across LAN, VPN and external boundaries. Application acceptance covers the listener configuration and request validation below.

Local default is 127.0.0.1. Limit server access to the trusted intranet or management devices. Every device/process that can reach the endpoint may read and write. Validate Host and Origin, bound body sizes and page sizes, disable unnecessary CORS and validate inputs on both channels. MCP recommends authentication; this initial deployment deliberately relies on restricted reachability. Expanding access requires authentication first. Record fixed actor local_operator, input channel, reporting client and optional named experimenter separately. Future authenticated identities should enter via call context. Avoid names in primary keys or derived file paths. Publish only allowlisted operations. Exclude arbitrary SQL, R, shell and file access.

## 9. Future extensions

### M5 lineage presentation

**Decided, December 12, 2026.** Start with a horizontal Timeline, oldest to newest from left to right. The View control switches between Timeline and Family tree. Preserve the selected group ID, scope, event filters and Back history in both directions. In the tree, show each group once with its parents above it. Connect each contributing parent to a pooled destination. Display a short record ID for repeated names. Keep the selected node visible when switching to a large tree.

Generate both views from typed relations. A graph database is unnecessary for the current list.

In Timeline, drop the dotted blue stock link a short distance below Freeze, run it parallel to the culture bar, then turn down directly above Thaw. If the link would overlap a simultaneous Passage icon, follow the Freeze column until just above Thaw. Keep the horizontal segment clear of medium change markers. Place a short fading trail beyond the current end of active bars. Keep the times and lengths of ended and truncated tracks unchanged.

- **Navigation.** Open a group from the inventory to see its records. History, Lineage and Compare share the selected group ID. On wide screens, the list beside the details changes the group within the current tab. On phones, return to the inventory to select another group. Following a parent or branch can take the reader outside the current filter. Preserve the inventory, view settings and navigation trail. **Previous** retraces related groups. The named return link leads to the inventory or Plans.
- **Corrections.** Both views offer the History editor beside each visible record in the selected group's details. Linked edits target the original event. The passage number editor targets the selected group. Preserve the selection, view, scope, event filters and Back history after saving.
- **Ancestors** is the initial scope. Include the selected group and every recorded path to its sources, including all contributors to a pool. Follow stable IDs even when a child reuses its parent's label. Omit transfers to other branches and later events on a source that continued after the relevant transfer.
- **Family** expands either view to include related branches and descendants. Changing scope keeps the selected group and its event filters.
- **M20.** Emphasize only the selected group's ancestors and their links. Label the transfer above each child in Family tree. Draw sibling destinations as separate arms from a common stem in Timeline. **Since last Thaw** excludes transfers through frozen stocks in both directions. Each path starts at its own Thaw or registration. Retain the stock name at a managed Thaw.
- **M21.** Ended cultures opens in List. Lineage uses the same effective local end dates, search and archive rules. Offer ending months with matches, starting at the latest. Show one calendar month by default or include the preceding month. Keep only links between visible groups with transfers inside the window. Mark earlier starts and preserve the range when returning from a group.
- **Lineage events** show recorded origins, passage, pooling, freeze through frozen stock to thaw, and group endings. Use dotted blue links for Freeze and Thaw and solid lines for Split. Separate a combined Freeze from the Passage marker with a short branch. Respect unknown or date-only starts.
- **Observation** (`observe`) and **Medium change** (`feed`, shown as Feed in History) are independent switches. Medium change starts on and Observation starts off. Show enabled events on the original group within the displayed branch and time interval. Keep corrected values and the original observation target. A reading before a split appears once on its source. These filters apply to Lineage only.

### M6 planning

See [Managing saved plans](m36-planning.md#managing-saved-plans) for the current naming, cancellation, restore, membership and date-change rules.

**Decided, December 12, 2026.** The existing dashboard remains the default **Cultures** tab. A secondary **Plans** tab holds the full schedule. Keep the current list and grid free of schedule details. Show only the next scheduled item for the selected group in its details, separate from History.

**Plans views.** On the first visit to Plans, open **Calendar** with two weeks visible. Remember the last Plans view, Calendar span and List grouping in this browser for this site. Restoring these preferences leaves Cultures as the initial workspace. Both views share the same scheduled items.

- **Calendar** shows two or four weeks with weekday headings. A previous one-week preference falls back to two weeks. Drag an item to another day to reschedule it, or edit its date with the date picker. A day change preserves the local time if supplied and leaves date-only items without a time. Record the change in the item's schedule history.
- **List** offers [grouping by Date, Plan or Culture](#m12-3c-calendar-and-list). Date is the initial grouping. Use the full workspace width. On wide screens, size the time, group, operation and plan columns to their contents and align them across sections. Show notes in the remaining space as one muted line with an ellipsis for overflow. On narrow screens, move the line below the item. Keep the full notes available on hover and in item details.

**Visibility and dismissal.** Show pending items in every view. Start each page load with Completed checked and Canceled unchecked. Share the checkbox settings across views. Remove hidden items from selections and exclude them from range selection and duplication. Calculate progress from all active and completed items. An outside click closes an item detail, its schedule history or the More actions menu. Keep drafts and confirmation steps open on an outside click.

**Item choices.** The short list contains Task, Observation, Medium change, Passage and Freeze. Show all offers the full set of operation kinds. Preserve the selected kind in the short list when editing or copying an item.

**Planned quantities.** Show the current quantity beside the vessel name in the selected culture heading. Keep schedule quantities optional and use the corresponding record units. Allow entries per destination for Passage and the first new group for Split. Preserve entered quantities in copies, schedule history and printouts. Leave unknown quantities empty.

**Link on save.** Prefer the item opened from Record now. Otherwise suggest one eligible match for the same group ID, operation and performed day. Retain an explicit Preview choice while the item and revision remain eligible, even if the pool changes. This also applies to an observation recorded with Treat. If its revision changes, leave it unlinked until the operator selects it again. Show the main choice and offer **Use date** on return to the form even when the original group had no plan.

**Freeze & Passage.** After switching from Freeze, automatic matching checks Freeze first on each date, then Passage if no Freeze matches or the operator removes Freeze. From either entry point, turning off Freeze suspends a manual Freeze choice and leaves Passage available. Restore the choice on rechecking Freeze unless the operator chose another item or opted out. See [M43](roadmap.md#m43--connect-plans-with-actual-records) for batch review, completion counts and linking an existing record.

**Copy values.** Copy supplied fields into the editable draft on request. Confirm before replacing edited values. Preserve the date, link and unrelated entries. When several items share a label, keep the picker's short ID in the copy source on the form and in Preview. Recheck the item revision and retain the normal Preview and save steps. A different actual quantity requires no explanation. Keep the plan and actual record separately and use only committed records for inventory.

For Passage, reserve matching destination labels first. Assign unmatched names to blank tabs or add tabs as needed. Apply unnamed destinations to the remaining tabs in order. If the result would exceed 50 tabs, leave the draft unchanged.

A plan can span multiple groups and dates. Its name is optional. **New plan** in the Current cultures **…** menu or on the group page opens **New schedule** with that active group selected. Allow a single item to be saved directly without first creating or naming a plan. **Add another** adds items to the same plan. A one-item plan can grow later.

**Postpone from here.** A pending dated item can start a shift by a positive whole number of calendar days. Include that item and pending items with later dates in the same plan ID across groups. Include the whole starting day for a date-only item. For a timed item, include only timed items at or after its time on that day. Preserve local times and reject a shift to a nonexistent local time. Preview the old and new weekdays, dates and times before confirmation. Recheck all affected IDs and revisions inside a single transaction. A conflict requires a fresh preview. Keep the optional reason in each item's schedule history.

**Schedule reuse.** Use **Duplicate** for scheduled items and [Plan from history](#m12-4-planning-from-history) for actual records. See [M12-5a](#m12-5a-retire-schedule-templates) for the retirement of named schedule templates.

**Draft items and multiple dates.** In New schedule, Duplicate item inserts a copy below the current row. Preserve the group references, proposed destinations, text, dates and time. Allow independent changes before saving. A single row can select several distinct dates across months. Show the resulting item count and create one independently editable item per date, with the same optional time and plan ID. A row with no date produces one unscheduled item.

Store plans separately from actual operations. A plan must not mutate quantities or provenance. Confirm execution, then compare actual and planned values.

**Print scope (M6-5b).** Open a checklist preview from **Print** in the Plans header, **List → Plan → ⋯ → Print plan** or **Select items → Print selected**. The header defaults to today in the lab time zone. Support an inclusive date range across plans, one plan by ID or an explicit selection across views. Only the selection can include undated items. Put them last under **Date open**. Start with Notes on, Plan name and Completed off. Always exclude canceled items.

**Print order.** Checklist and Worksheet share the [M46 ordering and page breaks](m46-plans.md). Print dates in ascending order. Default to no grouping and time order, with untimed tasks last. Optionally group each day by Operation, Culture or Plan. Sort within the day or section by Time or a remaining key. Use Time if the new grouping conflicts with the sort. Keep distinct IDs separate and preserve the destination order of each Passage.

**Layout.** The compact Checklist shows a checkbox, optional time, group, proposed passage destinations and operation or task title. Worksheet leaves writing space for missing values. Skip empty days and let consecutive days share a page. Keep each section heading with its first task and, when both fit on a fresh page, its second. Repeat the date and any continuing section on the next page. Split oversized Passage blocks only between destinations. Count the task once.

Include the print timestamp and page number in the footer. Preview Letter by default, support A4 and use portrait orientation for both. Use the browser's print dialog for paper or PDF. Previewing and printing create no events or database writes. Custom lab forms and DOCX output remain outside this release.

**Scheduled operations and free-text tasks.** A scheduled operation is completed through a confirmed link to an actual record. A free-text task can be created with or without a group. Checking its completion box in Plans records the completion time in Plans only. Even when linked to a group, a task creates no History entry and is excluded from record matching.

**Group selection in Plans.** An item can refer to an existing group, remain unassigned or reference a **Planned group** for a future group. Multiple items can share the same planned group by ID. Mark these groups clearly in Plans. They exist only in Plans and have no effect on inventory, culture History or Lineage.

Check new labels against actual groups, pending planned groups and new labels in this draft, ignoring case and outer whitespace. Give feedback from three characters onwards and validate short labels on leaving the field and on save. Reuse an existing choice explicitly to share a label. Recheck uniqueness inside the save transaction. Completed or canceled items alone do not reserve a planned name. Recheck released names before returning an item to Pending.

**Planned passage destinations.** A passage may specify one or more future groups independently of its source. Each is selectable for subsequent items, including [unnamed destinations](#m12-4e-follow-up-assignments). When there is a single destination, Add another uses it by default. Record now proposes any supplied destination labels in order and leaves unnamed labels blank. Allow changes in the record form. In Preview, offer an explicit choice for each intended destination with pending items. Keep the placeholder by default or assign the previewed items to a chosen actual destination. Preserve the intended labels in schedule history. Validate the full set of IDs and revisions before applying the assignment in the same transaction as the linked record.

Once the actual group is registered, the user can link an unassigned item individually or link the pending items for a planned group together. Preview the affected items and the target group before saving. Use the selected IDs for the link, even when labels match. Keep the previous and new associations in schedule history. Assigning a group leaves the items pending until their usual completion criteria are met.

<a id="linking-scheduled-operations-to-actual-records"></a>

**Linking scheduled operations to actual records.** Support three entry points.

- From Plans, **Record now** on an observation and **Record observations** for a batch identify the exact scheduled item for each group. Saving a reading, including 0% confluence or a reading alongside Feed, completes that observation without another confirmation. A feed or note alone leaves it pending. For other operations, show the proposed link for confirmation.
- From Cultures, offer matching scheduled items. Show the number due **Today** in the lab time zone and list those matches first. The user can select a candidate or save the record without a link.
- For an existing record, allow the user to confirm a link later, including when the performed date differs from the planned date. Reuse the saved record and preserve both dates.

Recheck the item ID, revision, status and group before linking. Apply the link and mark the item complete in the same transaction as the record. Canceling Preview or saving without a link leaves the scheduled item unchanged.

**Pending items when groups change.** When a group branches or ends, show its pending operations and linked tasks in Preview. Exclude any operation the user has chosen to complete with the current record. Identify groups by stable ID, including when a successor reuses a label.

For each affected item, offer **Keep on source**, **Move** to one successor, **Copy** to several selected successors, **Cancel item** or **Decide later**. Offer destination choices only when the corresponding successors exist in the proposed change. The user can save the record without choosing a destination. Items left undecided keep their original association and appear in Plans with **Needs review** until resolved. A review flag leaves the item pending.

Apply the choices only when the record saves successfully. Record changes in schedule history. Dismissing Preview or a failed save leaves schedules unchanged. Prior completed and canceled items retain their original associations.

**Dates and times.** Both operations and tasks default to today in the configured lab time zone. The date can be cleared and time is optional. Preserve a date without a time as a calendar date. Group pending items without a date under **Date open** in Plans. Exclude them from today's count and the next item in Cultures. Recalculate both when a date is assigned, changed or cleared. Keep the previous and new schedule in the item's change history, including postponements and moves to or from Date open.

**Editing and cancellation.** Save a Calendar drag immediately and offer **Undo** to restore the previous schedule. Disable dragging completed items. Save individual content edits from the edit form. For bulk edits, show the proposed changes in Preview and save only after confirmation. Canceling an item preserves it for restoration. Automatically record changes in the item's schedule history, including undo, cancellation and restoration. A reason is optional. Restoring an item or undoing a move keeps the original change visible in that history.

**Overdue.** Keep an overdue item pending and show **Overdue** when its scheduled time has passed. A date-only item remains due throughout that day in the lab time zone and becomes overdue the next day. Undated, completed and canceled items never show this label. Reevaluate the label after rescheduling or restoring an item.

**Weekdays.** Start calendar weeks on Sunday. Show the weekday after the date, for example `2026-12-18 Fri`, with the optional time last. Use the day number and weekday in compact calendar cells. Include the weekday in History date headings, Plans, the next item in Cultures and schedule change history. Update it immediately as dates change. Use the lab calendar date regardless of the browser time zone and keep weekends selectable.

**Manual planning.** The first release excludes recurring schedules. Users typically plan one or two weeks at a time, creating items from scratch or copying previous items and adjusting them individually. A plan can still be a single item or span other dates. Advancing to another week never creates items automatically.

**Duplicate.** Support copying a single item, an entire plan or selected items from a user-defined date range across multiple plans. Include standalone items from unnamed plans in the range results. Use a date picker for the destination date. Omit fixed one-week and two-week shortcuts.

**Grouping copied items.** When the selection spans multiple plans, offer two choices in Preview. Default to **Keep original grouping**. Create a separate new plan for each source plan using only its selected items. Group by source plan ID so that identical or missing names never merge distinct plans. Unnamed standalone items remain separate. **Combine into one plan** puts all selected items into one new plan with an optional name. Both choices leave the original plans unchanged.

**Copy dates.** Use the chosen date for the earliest dated item in the selection. Shift the other dated items by the same number of calendar days, preserving their relative spacing and any local times. Keep undated items unscheduled. Show original and proposed dates with weekdays in an editable preview. Allow individual changes to dates, groups and content, and let users omit items. Saved copies start pending with new IDs and no completion times or links to actual records. Edits to a copy leave its source unchanged.

### M7 historical comparisons

Compare displays confluence and live cell density and opens the original records for review or correction. It reads existing history without adding a separate copy of the data.

**Navigation and layout.** Open the Compare tab in group details or use the shortcut in Ended cultures. Keep the reference group and comparison selections when moving between History, Lineage and Compare. Show the chart above a collapsible table of candidates. Keep it visible while scrolling the table. Retain the axis and event controls in the expanded chart.

**Candidates.** Start with active and ended groups of the same cell line and clone. Show group, status, start, passage, vessel, medium, treatment, initial quantity and observation count. Highlight differences. Support search, filters and sorting, with closest matches first. Select overlays manually. Changing the results must preserve selections.

**Matching.** See [M12-5b](#m12-5b-compare-match-fields) for field selection, tolerances and scoring. Distinguish missing candidate values (Unknown) from incompatible units or bases (Not comparable). A low or unavailable match score must never prevent selection.

**Field comparisons.** Compare the latest medium and the ordered treatment history. Include treatments active at the incoming Passage, then any distinct initial condition and the episode's treatment records. Count a shared start once across pooled sources. Compare initial quantities per unit only when the units and recording bases agree. The three bases are recorded values, targets and values derived from counts.

**Chart.** Plot recorded confluence against time since start by default, with a calendar axis available. Preserve date-only precision. Groups without a known start can use the calendar axis. Start a new curve at passage. Split groups retain the original start and earlier observations. Show shared observations once, branch at separation and include that shared segment when a child is viewed alone. Deduplicate by record ID. A graphical junction at a split has no observation value or editable record of its own.

Use color for groups and a thicker stroke for the reference. One **Opacity** control applies to all curves, points and legend swatches and defaults to 100%. Connect observations with straight lines. Use filled circles for observations. Hover for the time and reading. Open the source record for review or editing on click. Display Treat and Feed icons below the plot, with independent controls enabled by default.

**Selection and preferences.** Update the chart immediately without a group limit. Hover over a legend entry to emphasize its curve and dim the others. Click to pin or release emphasis. Provide individual removal and **Clear all**, always retaining the reference group. Store match field selections, tolerances, axis, event visibility and sort order in browser local storage with **Reset to defaults**. Keep selected groups and temporary filters within the session.

**Cell density.** Default to **Confluence**. Switching metrics preserves selected groups, time axis, event visibility, emphasis and opacity. Replace the candidate observation count with density availability. Show live cells per cm² using each vessel's area. An open circle at the original start uses the initial live cells per vessel and identifies targets. Splits inherit that point. A filled circle at each passage uses its live count divided by the area of the harvested source vessels. Omit pooled source counts and points with missing inputs. Keep explicit zero values.

Thaw uses the measured live count for the full suspension when known, including zero. Otherwise estimate from the recorded cells per vial times the number thawed. Distinguish estimates from live counts on the chart and in the initial quantity. Divide by the original destination count for the per-vessel value.

Connect each passage directly to its own seeding point with a dashed line. Leave unpaired points unconnected. A passage and each of its destinations have separate points with the same underlying record ID. Open the original record for edits. Recompute points from current records and reference data.

**Suspension seeding density.** On **Live cells/mL**, show the starting density as an open circle at Day 0 or at the start date on Calendar. Use a recorded Passage target even without a volume. Otherwise use the initial live count per vessel and the starting culture volume per vessel. A vial label alone cannot establish a live density. Omit an unknown density and retain an explicit zero. Splits share their original point when the culture mode still matches. Keep observations on the same day separate. The point opens the source record and does not affect observation counts or **Total live cells**.

### M8 In-app growth prediction

**Decided December 13, 2026.** Skip M8. Occasional analysis can be performed externally using M9 data. Cultr will continue to record and compare observations without maintaining an in-app prediction model.

### M9 On-demand AI review

**Decided December 13, 2026.** Use one shared data extraction path for file export and MCP review. Preserve the selected scope, source record IDs, conditions, units and the distinction between measured, estimated and derived values. Keep AI interpretations and limitations separate from the source records.

1. **File export first (B).** Let the user inspect the scope and download a bounded snapshot for manual use with an AI tool of their choice. Exporting the file does not contact an AI provider or require model credentials.
2. **MCP review second.** Add a read-only snapshot tool to the existing read/write MCP endpoint. Verify that retrieving a snapshot leaves the database unchanged and that the existing operation tools remain available.

**Export selection.** Offer **Export** in both History and Compare. History starts with the group whose history is open. Compare starts with the reference group and all selected comparison groups, including selections hidden by a search or filter. Both actions open the same export settings dialog so the user can review and adjust the group selection before downloading.

**History scope.** Default to **Current episode**, matching History. Offer **Previous N passages** with a positive whole-number input and **All ancestors**, matching Lineage. Previous N passages includes the current episode and follows up to N recorded passage events back along each source path. Count events even when the passage number is unknown. Split groups preserve earlier history without counting toward N.

Exclude unrelated branches and source events after the relevant transfer. Include each shared record once by ID and retain its links to every applicable group. When following ancestors, use the freeze as the cutoff for a managed thaw. Crossing a thaw does not count as a passage. Retain the entry quantity for an inherited source and omit its current balance and status unless it is selected directly.

**Export preview.** Before download, show the group count, distinct record count, date range, list of included groups and record counts by event type. Use the same snapshot for the preview and download. Count shared records only once in the event breakdown. Keep the full file contents out of the preview.

**Export fields.** Always include group and cell line identifiers and labels, clone, passage number, vessel type and quantity, event type, performed date and recorded time when available, observation values, recorded quantities and units, conditions, lineage links and source record IDs. Preserve the distinction between measured, estimated and derived values. Export the latest corrected values even when correction history is off.

With **Treatment details** enabled, include the original start ID, name and performed date or time of each treatment inherited by a Passage destination. Include these details even if the original start falls outside the selected history.

Offer a separate checkbox for each optional field in the shared export dialog. Remember these choices in browser local storage for subsequent exports from either view. See [M12-5c](#m12-5c-export-optional-fields) for the collapsed summary.

| Optional field | Default |
| --- | --- |
| Notes | On |
| Treatment details | On |
| Correction history | Off |
| Performed by | Off |
| Storage location | Off |
| Linked plans | Off |

**Linked plans.** When enabled, include only completed plan items whose `event_id` directly references an exported record. Exclude pending and canceled items, tasks without a linked record and unrelated items in the same plan. Keep planned quantities separate from recorded quantities.

**Field exclusions.** Apply each field selection throughout the snapshot, including linked plans and correction history. When a field is off, omit every correction to that field in full, even if **Correction history** is on. For example, turning off **Notes** excludes note edits, including their timestamps, reasons and old and new values. Keep corrections to other enabled fields when requested. Calculate the preview counts and date range after applying these exclusions.

**Export format.** Default to JSON and offer Markdown as a human-readable alternative. Generate both formats from the same snapshot so the selected records, values and relationships agree.

Each file must be understandable on its own. Include the format version, export date and time, time zone, a description of the data structure, field definitions and units. Explain how to follow group relationships and how the file represents measured, estimated, derived and missing values.

#### M9-2 MCP review

**Single endpoint.** The default `/mcp` endpoint supports reads and previewed writes. [M40](m40-mcp-plans.md) adds schedule drafts and server access modes. The server can restrict the endpoint to reads or disable it without affecting Shiny.

**Group selection.** Clients can search for groups with `list_cultures` and call `get_review_snapshot` with one or more group IDs without opening a browser. Reuse the M9-1 history scopes, record IDs, units and field projection. The snapshot tool only reads data and never creates an operation draft.

**Search filters.** Keep active groups as the default. Accept `active`, `ended` and `all` so a single search can cover both statuses. Retain the existing free-text search and add independent filters for cell line, clone, passage number range and culture start date range. Combine supplied filters before sorting and pagination. Preserve distinct group IDs when labels repeat.

Use inclusive lower and upper bounds and allow either bound on its own. A group with an unknown passage number or start date remains eligible unless the corresponding range is supplied. Use the current corrected passage number. Compare culture start timestamps by their calendar date in the lab time zone and use date-only starts as recorded.

**Optional fields.** Clients can request any combination of the six M9-1 optional fields, including performed by and storage location. Use the file export defaults for omitted choices, with notes and treatment details on and the other four fields off. Apply the same exclusions to corrections and linked plans. Browser export preferences are independent of MCP requests. No additional confirmation or per-field access settings are required.

**Summary and pages.** Let the client request a summary alone or retrieve records in bounded pages through `get_review_snapshot`. The summary uses the M9-1 preview and includes the group count and list, distinct record count, lab-local date range and counts by event type. Compute totals over the entire selection after applying field exclusions. Omit record bodies from the summary. Clients may request the first page directly.

**Page consistency.** Return a `snapshot_id` for the filtered selection in both the summary and the first page. The client may use the summary ID on the first page and must supply the ID on every continuation. Include each shared record once in stable order. On each call, compare the selected data and options with the supplied ID, excluding the export timestamp. On a mismatch, return `CONFLICT` without a page. The client discards previous pages and starts again. Updates outside the selection and changes confined to excluded fields allow the client to continue. This requires no server-side snapshot cache.

#### Direct integration after M9

The [M14 plan](ask-cultr.md) covers direct requests from Cultr, including credentials, data destinations, background execution and conversation storage. M9 covers export and MCP access.

### M10 Backup and restore

**Available locally.** Provide backup management through the Shiny UI only. Keep backup settings, backup lists, backup files, creation and restoration outside MCP. MCP requests cannot trigger a backup or reset the backup interval. Data committed through MCP is eligible for backup on a subsequent user visit.

**Backup & restore page.** Open a dedicated page from **Options → Backup & restore**. Keep Cultures and Plans as the main navigation tabs.

- **Backup status** shows the last successful backup time, the next date an automatic backup is eligible on a user visit and the total storage used by backups.
- **Automatic backup** lets the user enable or disable automatic backups, choose the interval and set the maximum number of automatic generations.
- **Backup history** lists the newest backups first. Show the timestamp, type, optional note and file size. Distinguish **Automatic**, **Manual**, **Before restore** and **Before reset**. Offer download, restore and delete actions for each backup.
- **Reset current data** offers **Load demo data** and **Start empty** in Shiny only. Generate fictional records and plans relative to the lab date at preview time or prepare an empty database. Compare the result with the current database. Keep the same target through both confirmations, even across midnight. Cancel if either side changes or if a verified **Before reset** backup cannot be saved. Apply the same transaction, session and draft safeguards as a restore. Keep existing backups and settings.
- **Back up now** creates a manual backup with an optional note.
- **Restore from file** opens the upload and restore preview workflow.

**Automatic backups.** Enable automatic backups by default. Make the first backup when the user opens Shiny with saved data. Default to an interval of 7 days and retain the latest 10 automatic backups. Let the user set the interval in days or weeks and the maximum number of automatic backups. On later visits, check the time since the last successful backup of any type. Once the interval has elapsed, create a backup only if saved application data has changed since that backup. Include changes to records, reference data and plans.

Create at most one backup on a visit, even if multiple intervals have elapsed. Opening the app, skipping an unchanged database or encountering a backup failure leaves the last successful backup time unchanged. If a backup was skipped because the data was unchanged, the next visit after a change is eligible immediately. No background scheduler is required.

**Backup failures.** Keep normal data entry available. Flag **Options** until a backup succeeds and show the problem with **Retry now** on the backup page. Retry a failed automatic backup on the next eligible visit.

**Retention.** After a new automatic backup passes verification, remove the oldest automatic backups for that database until the configured limit is met. A failed or skipped backup leaves every existing generation intact. Manual, pre-restore, pre-reset and deployment backups are outside the automatic retention limit.

**Manual backups.** Let the user create a backup on demand with an optional note. Keep each manual backup until the user explicitly deletes it through the Shiny UI.

**Storage and transfer.** Store backups in `<database path>.backups/` on the machine running Cultr. Keep the catalog, history and policy outside the database being restored. Each backup is a standalone SQLite file (`.sqlite`) containing the committed application data. Let the user download a selected backup from the Shiny UI and upload a Cultr backup up to 128 MiB for restoration, including one from another installation. Keep these transfers outside MCP.

**Restore preview.** Verify a separate copy of the selected backup. Check SQLite integrity, foreign keys, JSON syntax, application ID, schema version and exact schema. Reject WAL-mode files because recent changes may be in a separate file. Direct users to **Download** in **Backup history** for a standalone copy. Uploading, validating or previewing a file must leave the active database untouched.

Show **Current** and **Restore target** side by side. Compare active cultures, total groups, records, frozen vials and the latest record timestamp. Require explicit confirmation. If the current data or the selected target changes after preview, require a fresh comparison and confirmation.

**Before restore.** After confirmation, create and verify a backup of the current database immediately before replacement. Label it **Before restore**. Retain it alongside manual backups until the user explicitly deletes it, regardless of the automatic generation limit. It must remain available after rollback. If creation or verification fails, cancel the restore. A failed restore must leave the current database usable.

**Open sessions during restore.** Allow restoration with other tabs open. Warn before confirmation that unsaved input in all tabs may be lost. After confirmation, pause writes from Shiny and MCP while rechecking the comparison, creating the **Before restore** backup and replacing the database. If restoration fails, resume normal operation on the original database.

After a successful restore, invalidate all uncommitted previews, including drafts present in the restored backup. Require every open Shiny tab to reload before it can save again. Show a reload prompt in other tabs and reject stale submissions on the server. Resume MCP against the restored database and require a new preview for any pending operation.

### M11 Help

**Available locally.** Provide an English in-app guide and glossary on a dedicated Help page. Use the labels people see in Cultr. Keep detailed explanations on this page.

**Table of contents.** Link to every chapter and the glossary. On wide screens, show the contents on the left and the article on the right. On narrow screens, make the contents collapsible above the article. Omit a dedicated Help search field.

**Opening Help.** Place a standalone **?** button labeled **Help** beside **Options** in the upper-right corner. Open the chapter for the current screen. For example, open **History & corrections** from History and **Plans** from the schedule.

**Help from input dialogs.** Place a **?** button in the upper-right corner of each input dialog. Open the section for the current task in the same browser tab, even when required fields are incomplete. For example, **Passage** opens the passage instructions and **New schedule** opens the instructions for creating a schedule.

**Returning to work.** Return to the screen that opened Help, even after reading other chapters. Preserve the selected group, active filters and scroll position.

When Help was opened from a dialog, return to that dialog with its unsaved values, selections and scroll position intact. Preserve all destinations and quantities in **Passage** and all items, dates and group assignments in **New schedule**. Opening and closing Help must never submit or reset the form.

**Tooltip coverage.** Explain specialized terms, input fields, icons and buttons whose effects may be unclear. Describe what a field accepts or what an action changes. Skip self-explanatory controls such as **Save** and **Cancel**.

**Tooltip behavior.** Show a short hint after the pointer pauses for 800 ms over a supported label or control. Cancel the pending hint when the pointer leaves. Support keyboard focus and Escape to dismiss a hint without closing the form. Preserve existing native hints and the immediate display of record details on Compare chart markers.

**Feature guide.** Cover Getting started, Cultures & operations, History & corrections, Lineage, Plans, Compare, Export & MCP, and Backup & restore. Explain how to use each feature, what Cultr saves and how a change affects later records or views.

**Glossary.** Explain how to read expanded History entries. **Scope / quantity** depends on the operation. It can show the number of destinations, the affected vessels, a related group or the corrected field. **Entry** shows the input channel, the performer when supplied and the time the record was saved. Distinguish this from **Performed**, which can be a date without a time.

### M12 Simplification and refinement

**Direction.** Reconsider the feature set, database schema and implementation before routine use. Optimize for a small lab running Cultr locally or on a private LAN. Prioritize recording work with minimal effort, reviewing past records together and using actual work to plan the next schedule. High concurrency and large log volumes are outside the design target.

Keep structure where it supports retrieval, comparison, scheduling, group identity, lineage or inventory balances. Allow free text and lab notebook references for other context. Full experiment management, per-well treatment layouts and formal audit workflows are outside scope. Evaluate existing features against these goals as each workflow is reviewed.

#### M12-1 Routine entry

##### M12-1a Operator name and header

**Operator name.** Provide an editable name button in the upper-right corner of the Shiny app. Show **Unknown** when the name is blank. Leave the underlying name absent (SQL NULL on records) and never write the display fallback as a name. Remember a supplied name for future visits to this installation in the same browser profile. Clearing the name restores the blank default. Changing this preference leaves earlier entries unchanged. The name is optional and self-reported. It grants no permissions and requires no login or user account.

**Record defaults.** Prefill **Performed by** for new records and **Edited by** for corrections. Allow a one-record override or a blank without changing the browser preference. Preserve the original performer when editing other fields. Keep the browser preference separate from the application actor and input channel. MCP requests do not inherit a browser name.

**Header.** The Cultr logo returns to Current cultures, preserving the search, sort and layout. Show the lab time zone only in **Options**, with the current abbreviation and the full zone name on hover. Use a UTC offset when the zone has only a numeric abbreviation. For local times that occur twice during a clock change, keep the distinguishing abbreviations in time choices, previews and corrections.

**Theme.** Offer **Light**, **Dark** and **Auto** in **Options**. Default to Light. Auto follows the device's current color scheme, including changes while the page is open. Remember the choice for this installation in the same browser profile and apply it across tabs. Keep printed schedules on a white background.

##### M12-1b Save and preview

**Shiny record forms.** The available actions depend on the operation. The table lists the buttons in display order from left to right. Bold indicates the primary action.

| Flow | Operations | Form actions |
| --- | --- | --- |
| Direct save | Observe, Feed, Treat, Note, Collect supernatant, Register group, new reference entries and minor corrections | Cancel, **Save** |
| Optional preview | Passage, Regroup, Freeze, Thaw, Harvest cells and End | Cancel, Save, **Preview** |
| Required preview | Corrections that affect later records, removal of a saved destination and record cancellation | Cancel, **Preview** |

Whenever Preview is available, place it at the far right and give it the primary highlight. For optional preview, keep Save visible as a secondary action. Preview shows the proposed result without saving. From the preview, allow the user to return to the form with all entries intact or explicitly save the record.

**Preview layout.** Show the performed date and optional time above the result. Group sources, measurements, destinations and frozen stock into cards that stack on small screens. Keep quantities, remaining balances and requested amounts visible. Show **/ cm²** beside known density values in Preview, History and Compare details. Expand the source card for original inputs and calculated counts, and destination cards for conditions. For changes, show the old and new values together and identify affected records. Preserve the calendar for schedule previews and the page layout for print previews.

**Quantity limits.** For vessel counts and managed vial withdrawals with an inventory limit, show **Max** and the available quantity beside the field. Selecting it fills the field. In History edits, explain in the tooltip that later records may impose a lower limit. Regroup shows a shared remainder instead of individual Max buttons. Keep user-entered values intact when the limit changes and validate the complete record on preview or save.

**Validation and decisions.** Run the same validation, conflict checks and duplicate protection on both save paths. If a choice is still needed, such as which scheduled item to complete, ask for that choice before committing. Avoid unnecessary warnings about omitted optional details. MCP writes continue to require preview and explicit commit.

**Important omissions.** Require explicit confirmation before saving a record with an important omission. On direct **Save**, show a confirmation dialog before writing anything. In **Preview**, put the same warning above ordinary warnings and use the confirmation action in place of the usual save button. Do not ask twice for the same draft. Use a warning icon, a prominent heading and a distinct background. Keep messages brief. For omissions, name only the missing field and the affected entries. Make **Back to edit** the default action and preserve the draft. Ordinary warnings require no extra confirmation. Validation errors still block saving.

##### M12-1c Record fields

**Culture groups.** Use groups for all records, including groups of one. The operator can write the group label on the vessel to maintain the physical association. Create no IDs or identification timestamps for individual physical vessels. Apply the normal inventory correction and downstream consistency checks to every group without a special one-vessel restriction.

###### Regroup

Offer **More actions → Regroup** for every active group. The first row starts with the original label and a calculated count. **+ Add group** appears for groups with at least two vessels. Start each new row at one vessel. Allow removing added rows. Validate positive whole counts, the total, label conflicts between rows and reservations held by existing groups or pending plans.

- **Rename** records the performed date, optional time and old and new names. Retain the group ID, episode, quantity, observations, treatment state and plan links. Add no Lineage or Compare branch. Moving every vessel to a single new label has this same effect.
- **Split** creates a group per added row. With a positive remainder, preserve the original group. With zero remaining and multiple destinations, end it. Reject renaming a row with no vessels left. Reject saving an unchanged form.
- **Regroup** in History identifies a split and rename saved together. Apply them atomically and show both effects in Preview. Only a real split can complete a planned Split, prompt for new assignments or appear as a Split in Reuse in Plans.

Keep former names searchable. Reserve them for the same group through further renames and ending. Archive releases that group's current and earlier names together, subject to other reservations. After a rename lock the label in the creation record. A later correction to quantities or other fields must preserve the current name. Void restores the preceding label and reverses any split in the same record, subject to the usual dependency checks. Require reverse order for multiple renames and prevent voiding a rename predating Archive.

When a continuing source later splits, include its earlier name changes in the child's History and export. Show only the name change from a transfer to a sibling. Omit the sibling's details, notes and scheduling actions. If the selection includes the full transfer, export that event once.

**History.** Each group created by Split keeps the source episode, passage, start date and relevant earlier history. Preserve the target group size of earlier observations. A change in group size never reclassifies earlier readings. Keep plan links attached to their original group IDs.

**Observe / Feed.** Show Date, **+ Time**, the reading and Feed together. Place an item opened from Plans under Date and keep manual [schedule links](#linking-scheduled-operations-to-actual-records) below the controls. Show a different scheduled date with **Use date**, retaining any entered time. Keep the planned time visible on a matching date. Offer the previous date separately only when it differs from both. Switching drafts retains manual input. Keep notes under **Notes & details**.

**Batch tabs.** From Cultures, group the selected page by lineage in order of first appearance, even when the inventory is flat. Preserve the order within each lineage and start on the selected group. From Plans, keep the displayed queue order and repeat the lineage bar when a lineage returns after another. Each bar spans adjacent groups with the same origins. Join pooled origins with a plus sign and truncate long captions with an ellipsis.

**Keyboard entry.** Focus the initial reading when opening Observe on desktop from Cultures or Plans. Leave focus alone on touch devices, in Feed, when opening through Ask Cultr and when browsing group tabs. Enter in Confluence, Live cells/mL or Viability advances one group without saving. Tab from Live cells/mL reaches Viability first.

**Confluence input.** Pair a slider in 5% steps with a directly editable percentage from 0 to 100. Preserve decimals until a new value is chosen. Enter in the number field advances to the next group without saving. Use the same numeric and slider controls for edits and optional observations.

**Notes & details** contains the note, editable performer and optional links. Default to the browser's operator name. Show **Keep as note** only for a comment without a reading, partial measurement or Feed. The operator must choose it explicitly to include that note in the batch. Skip blank groups. Save all ready groups together, or none if validation fails.

Retire **Method** as a separate field for new observations. Use **Note** for any method details. Do not insert a default method or warn about a missing method. Save one observation regardless of the number of vessels sampled.

**Optional observation from Feed or Treat.** Keep **Observe** as a standalone action. For adherent cultures, show the optional **Confluence** slider on both **Feed** and **Treat** forms. Start each new form with the value unset and display an em dash (—). Selecting a value displays the percentage, including 0%. Simply opening the form or focusing the slider leaves it unset.

**Clear** returns the slider to the unset state without changing other inputs. If the value is unset at save time, save only the primary action. Leave **Last observation** unchanged and add no point to Compare.

**Suspension observations.** Use **Live cells/mL** with optional **Viability (%)** and **Volume per vessel (mL)**. Accept decimal viability from 0 through 100 only with a live reading. Start viability blank for each new observation. Show the recorded percentage and any known total live cells in the History summary. Calculate the total from live concentration, volume and the vessel count at observation, without applying viability again.

**Combined save.** When a reading is entered, reuse the group, performed date, optional time and performer. Save the primary action and the observation together as two independently editable History entries. If either entry fails validation, save neither. Count the observation once in Compare. Apply the [scheduled linking rules](#linking-scheduled-operations-to-actual-records) to each entry.

**Note ownership.** Keep a single **Note** field on the Feed or Treat form. Save its text only on the Feed or Treat entry, even when it includes comments about the observation. Leave the accompanying observation's note blank. Standalone Observe keeps its own optional note.

**Passage seeding amount.** Start **Split ratio**, **Live cells per vessel** and **Live cells/mL** blank for each new destination. **Copy values** can copy a supplied amount on request. Keep vessel counts required. Allow a blank amount for the selected method and store it as unknown. A supplied amount must still be positive and valid. Preserve known values and skip only calculations that depend on missing amounts, including totals that would otherwise be incomplete.

For a supplied **Split ratio**, use live concentration and total suspension volume even when viability is blank. A positive **Total** reading also requires viability to derive the live count. If live cells per destination are unknown, identify the missing inputs in Preview.

**Passage shortfalls.** Warn if the calculated source volume or live count cannot cover the recorded destinations. Show the warning on Save, Preview and edits. Allow confirmation with the original values, including targets that cannot be converted to a volume. Continue to reject excess source vessel or stock use.

**Volume to seed.** In Preview, use μL below 1 mL and mL otherwise. Show at most one decimal place and use `<0.1 μL` for positive volumes below 0.1 μL. Keep calculations at full precision.

**Chronology and selection.** Explain date conflicts using the action, the affected group or stock, the conflicting record and its local date and time when available. Preserve the operator's inventory search and lineage filter when saving, correcting or voiding a record. Open saved groups by ID without inserting a group label into the search field.

**Validation messages.** Name the affected field and group or destination. Give the allowed range or conflicting record when known. Keep MCP error codes and field keys separate from the message. Show the latest error above the record form buttons and keep the draft intact.

Treat a blank seeding amount as an important omission. List all affected destinations together under **Missing seeding amount** and offer **Back to edit** or **Save without seeding amount**. Check the current draft on either save path, including after applying a plan. If all amounts are present, skip this warning.

**One Passage record.** Enter all destinations together in the original **Passage** form. Place Date and optional Time above both steps. Show the planned source and destinations with **Copy values**. Keep copying the scheduled day separate from transferring quantities. Keep **Add destination** available before saving. Validate the combined entries using the known quantities for that passage. After saving, retain the measurements and destination details with the record. Do not track leftover suspension as available inventory or require a disposal entry.

**Total source.** Use this label in Preview and in both source and destination History for the full harvest before allocation. A pooled Passage has a single source total across contributing groups. Freeze & Passage uses the same total for both operations. Show destination quantities separately.

Handle a missed destination through [History and corrections](#m12-2-history-and-corrections).

**Passage counter reading.** Default to **Uncounted** and keep **Cell suspension (mL, total)** visible and optional across modes. **Live** and **Total** add concentration and viability. Shiny accepts the final concentration directly. Omit instrument, multiplier, sampling volume and preset controls. For earlier and MCP records, display the effective concentration when editing. Keep the original reading and multiplier on unrelated edits. A replacement reading is already corrected.

**Passage destination conditions.** Group **Medium**, **Location** and **Initial treatment** under **Conditions** for each destination. Default **Medium** and **Location** to the source group's current values. For pooled sources, keep using the group from which Passage was opened. Show the inherited values when expanded and allow independent overrides per destination. Leave missing source values blank.

Start **Initial treatment** blank and optional. Offer distinct initial treatment names from the selected sources. Choosing a name fills only the text. **Keep active** starts unchecked and requires a name. Duplicate copies both fields. New Passage destinations automatically carry active treatments from all sources, preserving the original start and elapsed time. A matching initial treatment keeps that start. A distinct checked entry starts at Passage. After a split or Passage, ending an entry affects only the selected branch.

Show elapsed calendar days for each active treatment in the group header. Grid and List show the latest active treatment, its age and the number of others. The start date is day zero in the app's time zone. A date-only entry stays on its recorded date. Show a future start date in place of a negative duration.

**Passage group labels.** Show the suggested names beside each **Group label** field as buttons, for example **H01 · Keep label** and **H04 · New label**. A label covers the whole destination group regardless of vessel count. Let the operator choose which branch continues a name or type any valid label. Start with the planned destination name when supplied. Otherwise leave the field blank. Only an explicit selection or edit changes the field. Refreshing suggestions must preserve planned and typed names.

- **Keep label** offers the source name when that source ends or the operator gives its remaining vessels a new name. Only one destination may inherit it. The successor receives its own group ID. Recompute eligibility when counts or labels change.
- **New label** follows the existing **Auto** numbering rule. Increment the trailing number, preserving zero padding, or append `-1` if there is no trailing number. Use the original name when starting from an archived label. Skip names used by active or ended groups, pending planned groups and other destinations in the draft. Compare without regard to case or surrounding whitespace. A planned destination can still use its own proposed name.

Check a selected suggestion immediately, even for short names. Recheck availability before saving. If a name becomes unavailable, preserve the draft for editing. Keep the existing explicit assignment of planned follow-ups by ID.

**Partial Passage.** Show **Rename remaining** below the primary harvested count when a positive count is below the available quantity. Opening it reveals an optional label. Ignore the field when closed or fully harvested. Check the new name against current and reserved labels and every destination. Additional pooled sources keep their usual rules.

Record one Passage, including any simultaneous Freeze. The remaining vessels keep their ID, episode, treatment state and History. Show both names and counts in Preview. Use the new source name for **Keep on** and destination names for **Move to**. Unresolved items stay on the same ID with **Needs review**. Allow the inheriting group to pass its name on again. Preserve the recorded transfer on edits and require a positive remainder at this event. Void restores the source label and balance after removing unused destinations and stock, subject to the normal dependency and Archive checks.

**Freeze inventory.** Use one stock record for one or more vials. Record separately labeled vials as separate stocks with one vial each. Keep the number of source vessels separate from the number of vials frozen. Keep the stock label and storage location optional. Preserve the existing dated **Unlabeled** display and short IDs for duplicate display names.

Keep each stock linked to its source and thaw history by ID. In **Frozen stock**, reserve **Stock label** for matching the vial. Show the cell line, source group link, passage at freezing (`P?` if unknown) and local freeze date with weekday under **Source culture**. For a pooled Freeze & Passage, link every source and show the pool's passage separately as **Pooled · P4**. Correcting one branch can change the pool's passage while other sources retain their numbers. Recalculate remaining counts after corrections and reject changes that cannot cover recorded thaws.

**Freeze warnings.** Offer **Cell count** (default) and **Well equivalents** as radio buttons under **Contents per vial**. Blank fields mean unknown contents. Require well equivalents and confluence together if either is entered. Show **Unknown contents per vial** and offer **Back to edit** or **Save with unknown contents**. Require one confirmation on direct **Save** or in **Preview**. A blank **Frozen stock label** gets an ordinary **Missing stock label** warning in Preview only. If both are missing, show the contents warning first and require no additional confirmation for the label. Leave **Storage location** and **Note** optional without warnings.

**Thaw.** For a managed stock, use the group name recorded at freezing as the starting point for the **New** suggestion. Show the next available label beside **New culture label** using the Passage numbering and availability rules. Offer only **New**, since a thaw starts a new group. Apply the suggestion only when selected and preserve manual entry. Inherit the passage number recorded at freezing, leaving it unknown if absent.

**Freeze and Thaw counts.** Keep the optional label count per vial separate from an optional reading of the entire suspension. Use the same final concentration and viability fields as Passage. Show the optional suspension volume with a measured reading. For a managed Thaw, prefill the editable label count from the stock. Changes to that value affect only the Thaw record. Keep the measurements for Freeze and Thaw independent.

**Medium suggestions.** Keep separate histories for culture and freezing media. Offer up to three distinct names, ignoring case and blanks. Show recent entries for the selected cell line first, then fill remaining slots from the logbook in entry order, newest first. Corrections replace saved values without changing entry order. Switching lines updates suggestions and preserves typed text.

**Freezing details.** Both Freeze forms allow an optional freezing medium and a positive optional volume per vial in mL. Keep these fields independent of culture medium and suspension volume.

**Culture start corrections.** Editing the start of a registered culture or the date of a managed or external Thaw updates the shared episode. Preview identifies affected Split groups, including changes to or from an unknown start. Update the Thaw event together with its episode. Keep stock draws in entry order, preserve downstream dates, and reject conflicts with later records from any participant. See the [acceptance criteria](roadmap.md#thaw-date-correction).

**Freeze & Passage.** Start from either form, carrying Freeze entries into Passage. Record one Passage with one optional stock of one or more vials. Deduct each source once and include known vial cell counts in the shared balance check. Keep the source passage number for the stock. Use a single History edit and at most one linked Freeze or Passage task. Protect recorded Thaws when editing or voiding the combined record.

Keep **Thaw external vials** available for sources outside the inventory. These entries leave managed stock balances unchanged. On both forms, group **Medium**, **Initial treatment** and **Culture location** under **More options**. Add no important omission warnings for Thaw.

**Harvest cells and Collect supernatant.** Require the number of affected vessels and show the available count beside the field. **Harvest cells** subtracts that number from the active count. **Collect supernatant** leaves the active count unchanged. Allow a collection to be logged before an existing routine entry if the same vessels were active at the time. Tracking sample inventory after collection is outside scope.

Keep **Sample label** and **Collected volume** optional. Allow repeated sample labels within and across both operations, including when editing earlier records. Use stable IDs to distinguish records. Retain a separate volume unit selector with **mL** as the default and **μL** as the other choice. Omitting or clearing either optional field produces no warning.

**End.** Use **End** as the single action for ending some or all of a group's active vessels. Show **Performed** with optional time, the vessel count and an optional **Note**. Default the count to the full active quantity and show the available count beside the field. Allow a smaller positive count. Keep the group active while vessels remain and move it to **Ended cultures** when the count reaches zero.

Use **Note** for any explanation and issue no warning when it is blank. Link the `end` operation to the scheduled item when confirmed.

**Archive ended cultures.** In **Ended cultures**, open **Archive** with no rows selected. List all eligible groups across inventory pages. Filter by part of the group or cell line name. Select individual rows or apply an inclusive local end date to the filtered rows. Use the exit event shown in Lineage. Retain selections outside the filter and show how many are hidden.

Preview each label as `H01 [a3f2b801]` using the first eight characters of the group ID. On collision try `H01 [a3f2b801-2]` and higher numbers. Shorten only the displayed base with an ellipsis when needed to stay within 120 characters. Preserve the original in change history and search. Count distinct names released after considering all groups and pending plans.

Save the previewed renames together after rechecking them. Preserve group IDs, dates, quantities, stock labels and plan links. Use the existing group label correction history. Hide archived rows by default in **Ended cultures** and offer **Show archived**. Keep them accessible in History, Lineage and Compare. A reopened group keeps its new label. Only the Shiny interface offers this action.

**Register group.** Show **Group label** with a **New** suggestion, **Cell line**, **Vessel type** and the vessel count as required fields. Start the count blank for each new registration. Require a positive whole number and update the unit label to match the selected vessel type. Keep **Passage**, culture start and **Note** optional. Check **Start date unknown** by default. Clearing it shows the shared date and optional time controls. Keep the start separate from the registration timestamp.

Group **Initial live cells per vessel**, **Medium**, **Initial treatment**, **Location** and **Performed by** under **More options**. Use **Note** for any passage source details at registration.

##### M12-1d Standalone group notes

**Note.** Let the operator add a dated note to the selected culture group without recording another operation. Show only **Performed** (date with optional time) and **Note**. Require nonblank text and allow direct **Save**. Keep notes attached to other operations available as before. Every standalone note belongs to a group.

Show the note as its own History entry in performed order. Saving or editing a note leaves **Last observation**, culture sorting and inventory unchanged. A note adds no observation, Compare point or Lineage event.

#### M12-2 History and corrections

##### M12-2a Editing records

**Edit form.** Open the operation's usual entry form in edit mode from **Edit**. Show the operation and group together, wrapping long names. Distinguish **Edit passage number** with the short group ID from **Edit passage**. Load the latest saved values, including earlier corrections, blank fields, the original performer and the recorded date precision. Keep new-entry defaults from filling historical blanks. Allow several fields to be edited together. Highlight changed fields and added rows. Clear the highlight when a value returns to its saved state.

**Saving a correction.** Allow direct **Save** for minor edits. If any change affects later records, require **Preview** for the entire edit. Show the old and new values and the effects on later records. Keep the reason optional and record the editor separately from the performer. Validate the complete draft and save all changes together as one correction to the original record. Preserve the prior values and correction time. On conflict, identify the affected entry and keep the draft available for revision.

**Preview edit (M22-1).** Show one row per changed input, with **Before** and **After** side by side. Keep units and entered precision visible. Group changes by destination or source, matching by group ID. For newly added or removed destinations, show the action and the full set of recorded inputs. Keep warnings and **Affected records** separate from direct edits. On phones, put the field name above the two values.

**Omitted Passage destinations.** Show **Add destination** alongside existing destinations when editing a Passage. Adding a missed destination uses the original performed date, time precision, source links and passage number. Keep existing destination IDs and their later records intact. Apply the original source consumption only once.

##### M12-2b Passage and Split destinations

**Editing destinations.** Allow additions, removals and count changes in the same correction. Match saved destinations by group ID. Validate the final set against the original operation's rules and subsequent inventory changes. Recalculate the Split remainder and preserve the IDs and history of retained groups.

**Removing a saved destination.** Require **Preview** and show the affected group and the resulting quantities. Block removal if the group has later records of its own, descendants or pending or completed plan items assigned to it. Earlier history inherited from the source does not block removal. Show the blocking records or items. Recheck these conditions when saving. Never remove dependent records or change schedules as part of this edit.

**Plans and history.** Resolve pending items separately in **Plans** by reassigning or canceling them. Preserve canceled items and their original associations as history. If a canceled item is restored after its destination was removed, leave it unassigned for review. Retain the removed destination and its previous values in correction history. Exclude it from the corrected inventory and Lineage.

##### M12-2c Record cancellation

**Location.** Show **Void** at the lower left of the record editor. Disable it when cancellation would break a dependency or a balance. Explain why on hover or keyboard focus. The preview uses the saved record. Returning to the editor keeps unsaved changes.

**Void a record.** Allow an operator to void an erroneous or duplicate operation when all remaining records can stay consistent. Always require **Preview** and explicit confirmation. Show the selected record and the effects on inventory, later records and linked plans. Recheck dependencies before committing. If another record would become invalid, identify it and leave everything unchanged. Never cascade cancellation to dependent records.

**Effects.** Recalculate the affected state using the remaining valid records. Voiding an observation updates **Last observation**, sorting and Compare. Voiding Feed, Treat or Note removes that entry and its effects. For Passage and Split, apply the destination removal rules, withdraw the created groups from inventory and Lineage and restore the affected source counts. For Freeze and Thaw, reconcile both culture and stock balances. Restore counts for Harvest cells and End. Collect supernatant leaves the active count unchanged.

**History.** Commit the cancellation and its effects together. Retain the original record, prior edits and cancellation in correction history. Exclude voided records from ordinary History and active calculations. Do not offer a restore action for voided records.

##### M12-2d Reopening a linked plan item

**Preview.** If the selected record completed a scheduled operation, show the linked item and its **Completed → Pending** transition in the cancellation preview. Match the exact record ID. Leave unrelated items unchanged, including items with the same group, date and operation.

**Confirmation.** Automatically return the linked item to **Pending** when the operator confirms the cancellation. Clear its completion timestamp and record link. Keep its scheduled date, time, quantities and notes. If the cancellation removes its assigned group, leave the item unassigned for review. Preserve the previous link and status in schedule history. The operator can cancel the item or link another valid record later in **Plans**.

Recheck the link and item revision before saving. Commit the record cancellation and the schedule change together. Dismissing Preview or encountering a conflict leaves both unchanged. Exclude voided records from future plan matches.

##### M12-2e Change history

**History rows.** Show each operation once with its latest saved values. Order rows by the effective performed date and time, oldest first by default. An edit timestamp never moves a row. Attach corrections to the original record by ID, including earlier records inherited through a split. Preserve the existing branch scope and ordering controls.

**Edited.** Show a compact **Edited** button on each corrected record. Expand **Change history** inline without leaving the current position. Show when each correction was saved, who made it, the changed fields with their previous and replacement values, and any reason supplied. Keep fields changed in one save together. Collapsing the panel restores the compact row.

**Show voided.** Add an unchecked **Show voided** checkbox to the History header. When selected, show canceled records in their original chronological positions, clearly marked **Voided**, with their previous edits and cancellation details available for review. Keep these entries read-only and retain the vessel unit recorded at cancellation.

##### M12-2f Browsing group history

**Continuous history.** Show the selected group's full History in a single scrollable list without page controls or a load-more button. Retain the existing branch scope, including eligible earlier records from before a split. Separate records by performed date in the configured lab time zone and preserve date-only entries. Default to oldest first and keep the option to reverse the order. Apply this layout to source group History as well. Inventory and MCP pagination remain unchanged.

**Find records.** Keep filter controls collapsed behind a filter icon. Allow filtering by operation type and searching record text, including attached notes and standalone Note entries. Combine both filters across the full history and respect **Show voided**. Indicate active filters even when collapsed and allow clearing them. Hide empty date sections and show an empty state when nothing matches.

**Jump controls.** Provide **Oldest** and **Latest** actions. Jump to the earliest or latest visible matching record regardless of sort direction. Preserve the selected group, sort order and filters. Disable the actions when there are no matching records.

#### M12-3 Plans

##### M12-3a Schedule entry

**Optional calendar preview.** Show each Sunday-to-Saturday week containing a draft item. Expand multi-date rows into individual occurrences, distinguish draft items from pending saved items and list undated drafts separately. Return to the draft without losing edits. Allow direct saving without a preview.

**One editor.** Start with one item. Keep the item type, group, date, weekday and **Add dates** visible. Show a task title when needed. Allow the draft to grow with **Add another** and **Duplicate item**. A plan name stays optional.

**Planned quantities.** Keep this section outside **More options**. All quantities remain optional. Show existing values when editing, duplicating or planning from History, including for operations that normally start collapsed. Preserve an empty Passage destination list when editing or duplicating a saved item.

| Operation | Initial display |
| --- | --- |
| Passage, Freeze, Thaw, Split, Harvest cells | Expanded |
| Collect supernatant, End | Collapsed unless values are present |
| Observation, Medium change (Feed), Treat, Task | No quantity section |

For **Passage**, show each planned group and its quantities together. Allow the operator to enter quantities before naming a destination. Keep **Add destination** beside the destination list. Preserve the association between each destination and its values when rows change.

**Schedule time preference.** Add **Always show schedule time fields** to the header's **Options** menu. Default it to off and remember this preference in the same browser profile. When enabled, always show the optional **Time** field beside **Date** for all schedule items, including newly added items. This setting applies only to schedule forms.

**Time fields in a draft.** With the preference off, offer **+ Time** and **Remove time** per dated item. Show a saved or copied time automatically. Start each new schedule with **More options → Show time fields** unchecked. Checking it shows the fields for every item in the current draft, including items added later. Do not carry that choice into the next schedule or change the saved preference. Hiding empty fields keeps entered times visible. Clear a time explicitly on the affected item.

Accept typed local times and 15-minute presets. A blank time leaves the item date-only. Multiple dates for one item share its time. An undated item has no time. Changing visibility alone never changes a scheduled time.

##### M12-3b Collapsible schedule items

**Draft layout.** Start with the first item expanded. When the operator adds an item, collapse the rows already filled in and open the new row for editing. Each collapsed row shows the weekday and date, time if set, group, and operation or task title on one line. Show named destinations for Passage. For multiple dates, show the earliest date and the number of additional dates. Show **Date open** for an undated item. Keep a multi-date item together in the draft and create one scheduled item per date on save.

**Row actions.** Select a summary to expand it in place with all draft values intact. Keep **Duplicate item** and **Remove** accessible on collapsed rows wherever those actions are available. Open a duplicate immediately below its source with the copied values ready to edit. Removing a draft row affects only that row. Preserve the distinction between removing a draft and omitting a saved item from a bulk edit.

**Validation.** Validate every item, including collapsed rows. Expand all rows with errors, reveal the affected fields and focus the first error. Preserve the rest of the draft.

##### M12-3c Calendar and List

**Filters.** Offer searchable multi-select lists for plans and active groups. Match any selected ID within each list and require both lists to match when both have selections. Share filters across Calendar, List, bulk selection and print. Clearing these choices leaves the status filters unchanged.

**Navigation.** Offer **Calendar** and **List** in the Plans header. Show **Group by** only in List. Keep **Completed** and **Canceled** filters and eligible selections when switching views or grouping. Keep the two-week and four-week Calendar options.

**Select items.** Apply filters before selecting. Calendar offers the visible weeks, individual days and a separate **Date open** checkbox. Preserve selections when changing weeks and count selected dated items outside the visible period. List offers **Select all** and a checkbox for each visible section. An empty or partial checkbox selects its scope. A checked box clears only that scope. **Date range** adds all matching dated items between the two endpoints, inclusive.

| Group by | List behavior |
| --- | --- |
| Date | Group by scheduled day, show the weekday and allow adding an item for that day. Put undated items under **Date open**. |
| Plan | Group by plan ID, including unnamed plans. Preserve progress, adding items, editing, printing and duplication. |
| Culture | Group by the assigned culture or planned group ID across plans. Mark planned groups as **Planned** and put items without a group under **Unassigned**. Keep distinct groups separate when labels match. |

In **Culture**, list items in date order within each section, with undated items last. Show a Passage once under its source with its planned destinations on the same row. Show follow-up items under their assigned groups. When a planned group is linked to an actual group, reflect the saved assignments in the list. Changing the grouping leaves all assignments and schedules unchanged.

##### M12-3d Past items in List

**Default range.** Include today, all future dates, overdue pending items and undated items in List, regardless of the Calendar range. Use the scheduled date in the lab time zone. A timed item due earlier today remains under today and can carry an **Overdue** label. Keep undated items under **Date open**. Apply the existing **Completed** and **Canceled** filters throughout.

**Past items.** Start with completed and canceled items scheduled before today collapsed under **Past items (N)**. Count only entries allowed by the status filters and hide the control when the count is zero. In **Date**, place this control above **Overdue**, followed by today's and future dates. In **Plan** and **Culture**, expanding past items reveals them within their original groupings. Show each item once. Expanding or collapsing past items leaves plan progress unchanged.

**Selection and duplication.** Expand **Past items** to review, select and duplicate previous entries. Exclude collapsed rows from List selections, range selection and duplication. Remove newly hidden items from the selection when collapsing the section or changing the status filters. Reevaluate visibility after a date or status change, including when a voided record returns its linked item to **Pending**.

##### M12-3e Schedule item actions

**Pending items.** In both Calendar and List, place **Edit**, **Duplicate**, **More actions** (⋯) and the primary action in that order in the item detail footer. Keep the primary action on the right. Choose it according to the item and its assignment.

| Item | Primary action |
| --- | --- |
| Operation ready to record, including an unassigned Register group or Thaw | Record now |
| Operation requiring an active group | Assign group if unassigned, Change group if the assigned group has ended |
| Operation awaiting a planned group | Link planned group |
| Task | Complete task |

**More actions.** Show applicable secondary actions only. Include **Link existing record**, group assignment or reassignment, **Postpone from here** for a dated pending item, and **Schedule history**. Put **Cancel item** last and visually separate it from the other actions. Omit any action already visible in the footer. Preserve existing eligibility rules and the **Needs review** prompt.

**Completed and canceled items.** Keep **Duplicate** visible and **Schedule history** in the menu. Retain **Reopen task** for a completed task and **Restore** for a canceled item. Opening or dismissing the menu leaves the item and its status unchanged.

#### M12-4 Planning from History

##### M12-4a Record selection and dates

**Select records.** Choose **Reuse in Plans** in group History to show a checkbox beside each eligible record. Allow one or more records, including nonconsecutive entries. Show the selection count, including the number hidden by filters. With an operation or text filter and at least two eligible matches, **Select matches (N)** adds all matching records to the selection, including those below the fold. Preserve earlier selections. **Show selected** reviews the whole selection. Use the latest corrected version of each selected record once. Exclude voided records, rename-only records and change history entries.

**Set the start date.** Show **Plan start** during selection. Default to the current lab date and allow one-day steps. Display the recorded and proposed dates together with weekdays. The earliest selected day is **Day +0**, even if filters hide it. Use the corrected culture start for a registration, falling back to the recording date when unknown. Preserve calendar-day gaps across skipped records and changes of order. Open the existing **New schedule** editor with one draft item per selected record.

**Review and save.** Let the operator change the target group, adjust dates, edit individual items and remove unwanted rows before saving. Canceling the draft keeps the History selection without creating a schedule. Saving clears the selection and creates new pending items without completion links. Leave source records, existing plans, inventory and Lineage unchanged.

##### M12-4b Fields copied from History

Keep the calendar-day spacing and use the [item type for each selected record](#m12-4f-eligible-records). Show three independent options once for the whole selection when creating the draft. Start each new selection with the following defaults.

| Option | Default | Effect when selected |
| --- | --- | --- |
| Quantities | On | Prefill supported **Planned quantities** from the corrected record. Include vessel types and counts where supported, Passage quantities for each included destination and Freeze quantities. Keep missing values blank. |
| Time | Off | Copy the local performed time to the new date. Keep date-only entries without a time. |
| Notes | Off | Copy the note attached to each selected operation into its editable schedule item. |

Leave excluded fields blank and editable. The **Always show schedule time fields** preference controls visibility only. Never substitute the record creation or correction time for a missing performed time. Keep observation results, counter readings, calculated results, operator names and correction details out of the copied fields. Preserve the association between each Passage destination and its quantities throughout editing.

##### M12-4c Group assignment

**Single active group.** For one source with an active target and no branching decisions, show the target alongside **Plan start** and the collapsed **Copy options**. **Preview** opens the draft. **Change** opens the assignment dialog. The clock in the Compare legend opens History for browsing. The calendar in the candidate table starts selection immediately. Both paths default to the active reference, or **Unassigned** for an ended reference. Check the selected records and target ID again before opening the draft.

**Assign once per group.** For branching operations, multiple source groups or missing active targets, **Preview** opens the assignment dialog first. Show one **Group assignment** row per distinct original group represented by the selected operations. Match groups by stable ID. When two groups share a label, show a short ID beside each label to distinguish them. Offer active cultures, planned groups and **Unassigned** as targets. Outside Compare, preselect the original group if it is still active. Otherwise start with **Unassigned**, even if another active group now uses the same label.

**Review individual items.** Apply each assignment to all matching items when opening **New schedule**. Allow a different target on any single item without changing the other items. Recheck target availability on save. Keep the draft editable if a target has become unavailable.

##### M12-4d Passage destinations

**Default selection.** Match the branch shown in History. When viewing a destination group, include only the destination leading to that group. For an inherited Passage, follow the branch through any later Split events. Match by group ID even when the same label appears in different generations. When viewing the original source group with no single destination in focus, start with all destinations.

**Include all destinations.** For a Passage with sibling destinations outside the selected branch, offer this checkbox on that Passage only. Leave it unchecked initially. Checking it includes every destination from the corrected Passage in its original order. Keep them together in one schedule item. With **Quantities** checked under **Copy**, copy each included destination's vessel type, count and recorded seeding amount with its method. Never merge quantities from different branches.

**Destination names.** Leave new group labels blank. Allow one or more unnamed destinations to retain their separate quantities through saving and reopening the schedule. The operator can name each group in **New schedule** or when recording the Passage. Never assign a new destination to an existing group just because its label matches a historical one.

##### M12-4e Follow-up assignments

**Unnamed destinations.** Give each planned Passage destination a stable ID even when it has no label. Display **Destination 1**, **Destination 2** and so on within that Passage. Show the source group and date where needed to distinguish destinations from different passages. These display names never reserve a group label or populate an actual culture's name. Naming a destination later preserves its ID and pending items.

**Plan from history.** Automatically assign selected follow-up operations to the planned destination corresponding to their original group ID. This takes precedence over the active-group default when the selection includes the Passage that created the group. Keep explicit operator overrides. If the originating Passage is absent, use the ordinary group assignment rules. Preserve the links when editing, reordering or reopening the schedule. Never infer a link from a shared name or row position.

**Record now.** In Preview, show each planned destination with its pending follow-ups and the available actual groups from this Passage. Let the operator confirm the actual destination or **Keep planned group** for each set. If the actual branches differ from the plan, preserve unresolved assignments for later review. Move only confirmed pending items when the Passage saves. They remain pending. Keep the original and new assignments in schedule history.

##### M12-4f Eligible records

**Operations.** Offer selection for Register group, Observe, Feed, Treat, Passage, Split, Freeze, Thaw, Harvest cells, Collect supernatant and End. Create the corresponding schedule item for each selected record. When Feed or Treat was saved together with an observation, let the operator select either entry or both independently. Selecting both creates two pending items.

**Standalone notes.** Convert each explicitly selected **Note** into an editable **Task**. The **Notes** option under **Copy** controls only notes attached to operations. A selected standalone note always supplies the task text. Use the note as the title if it fits the single-line, 120-character limit. Otherwise use a short title from the first nonblank line and preserve the complete text, including line breaks, in the task's editable **Notes** field.

**Exclusions.** Exclude corrections and voided entries from selection. A corrected operation is eligible once with its latest values.

#### M12-5 Feature review

##### M12-5a Retire schedule templates

**Reuse options.** Keep **Duplicate** for copying one item, a selection or an entire plan. Keep **Plan from history** for creating a schedule from actual records.

##### M12-5b Compare match fields

**Match fields.** Replace **Match priority** with six equally weighted checkboxes, all checked by default. Include **Passage**, **Vessel**, **Medium**, **Treatment**, **Initial quantity** and **Start type**. Keep the adjustable, inclusive tolerances of ±5 passages and ±50% of the reference initial quantity. Keep observation notes outside the score.

**Score.** Show the percentage of checked fields with known reference values that match the candidate. Skip initial quantity if the reference lacks a unit or recording basis. Missing or incompatible candidate values count as nonmatches. Show a dash if no fields qualify. In the score tooltip, show the number of matches out of the eligible fields. Changing a checkbox recalculates scores and updates the closest-match order while preserving filters, difference highlights, the chosen sort and selected groups.

**Saved preferences.** Save the selected fields and tolerances in this browser. Resetting match settings restores all six checks and both default tolerances.

##### M12-5c Export optional fields

**Export settings.** Each time the operator opens **Export** from History or Compare, start with **Optional fields** collapsed. Keep **Groups**, **History scope** and **File format** visible. Show all selected optional field names in checkbox order in the collapsed summary. Let long lists wrap so every name remains visible. Show **None** when all six fields are unchecked.

**Selection.** Expand the section to edit the six checkboxes. Update the summary immediately and preserve selections when collapsing the section or returning from Preview. Use the existing shared browser preferences and defaults from M9-1. Keep preview, download and MCP behavior unchanged.

## 10–12. Implementation sequence and acceptance

The [roadmap](roadmap.md) includes the original milestones, first-session remit, scenario, A01–A26 acceptance criteria and planned M5 checks. Start with environment/repository inspection and M0 before building features. Test numerical and service behavior first. Keep production data, backups and secrets out of Git. Supply README, ADR, data dictionary, pinned dependencies, a single schema, synthetic fixtures, MCP configuration, local/server instructions and executed results. Each milestone report should identify delivered scope, executed checks, unverified environments, departures and next work. Record reversible assumptions and preserve the decided biological meanings.

## 13. Technical references from the handoff

These are implementation candidates, not guarantees of compatibility. Recheck the deployed release before relying on a candidate.

- S1–S2: [shinymcp endpoint](https://jameshwade.github.io/shinymcp/reference/mcp_endpoint.html) and [changelog](https://jameshwade.github.io/shinymcp/news/index.html).
- S3: [mcptools server](https://posit-dev.github.io/mcptools/reference/server.html).
- S4–S5: [SQLite appropriate uses](https://www.sqlite.org/whentouse.html), [network storage](https://sqlite.org/useovernet.html), [backup API](https://www.sqlite.org/backup.html).
- S6–S7: [Shiny reactivePoll](https://shiny.posit.co/r/reference/shiny/latest/reactivepoll.html), [MCP HTTP transport](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http).
- S8–S10: [Codex noninteractive mode](https://learn.chatgpt.com/docs/non-interactive-mode), [Codex MCP](https://learn.chatgpt.com/docs/extend/mcp?surface=cli), [Shiny ExtendedTask](https://shiny.posit.co/r/reference/shiny/latest/extendedtask.html).
