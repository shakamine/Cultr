# Cell culture management Shiny app

English implementation reference for the December 11, 2026 handoff, version 0.1. The sections follow the original handoff. **Decided** requirements take precedence over earlier conversations. **Recommended** designs can change with a recorded ADR. **Verify** items require evidence from the actual environment. Read the [roadmap and acceptance matrix](roadmap.md) for milestone boundaries and the [data dictionary](../data_dictionary.md) for current storage details.

## 0. Purpose and decisions

**Repository language.** Write all repository deliverables in English, including documentation, code and comments, UI text, logs, tests, fixtures and test output. Accept UTF-8 labels and notes entered by users.

**Performed date and time.** Offer Now, Date only and Date and time on operation forms. Accept typed local minutes and 15-minute presets. Preserve date precision in previews, records, corrections, linked plans, inventory and both Lineage views. Keep the exact audit timestamp independent of the performed date. A date-only start uses calendar days for elapsed time.

**Passage recording clarification, December 11, 2026.** Record each distribution, including an entered live-cell target when the count is unknown. Missing measurements produce a warning for an unverified target and leave unsupported quantities unknown. Tube volume is optional. The operator-facing forms omit liquid balances. A fully harvested parent can pass its display label to one successor with a separate ID and episode. The current storage and calculation rules are documented in the [data dictionary](../data_dictionary.md).

Begin at the current-cultures list. Select a culture and record daily work with few inputs. History and provenance follow from those operations. The first release runs in a single lab, for one operator, on a trusted intranet. Shiny Server is the main deployment, with local launch supported. Unify routine startup, shutdown and upgrades. One-time setup and auxiliary processes are acceptable.

Prioritize the active list, observation, feed, passage, groups, counter input and external MCP reads and writes. A group normally stores only a label and a vessel count. Actual physical identification may begin at registration or later. Standard seeding quantities use live cells. Confluence is a separate metric. Preserve the scope and independence of observations throughout a group's history.

## 1. Release scope

M0–M4 together form the initial release. Maintain minimal masters for lines/clones, vessels, media, treatments and locations. Allow accession of an ongoing culture. Daily records ultimately include observation, feed, passage, group split, treatment, cell or supernatant collection, termination and disposal. Freeze/thaw records connect source cultures to vials or vial groups, counts, storage locations and destinations. A detailed freezer map is optional. Support transaction safety, duplicate protection, correction history, backups and restoration. The UI must reflect external writes.

Defer lineage graphs, historical curve comparison, culture plans, protocol output and AI review. Keep future multi-user support possible. Initial scope excludes login, OAuth, user administration, roles, multiple labs, cloud synchronization, offline merge, image analysis, custom model editors, chat and arbitrary SQL/R execution. Add tables and screens as their workflows become usable.

## 2. Operator workflow

Show one row or grid card per active group. Default to the list and remember the layout in the browser. Highlight the search field while a filter is active. Switching layouts preserves search, sort order, pagination and selected group. Expand identified units or history on demand. Display the label, searchable cell line/clone, nullable passage and its provenance, vessel type and occupied quantity, medium, treatment, location, elapsed time since seeding/thawing, status and the latest observation with unit, scope and date. Frozen inventory is a separate view. Internal IDs remain stable as display labels change. Long notes belong in details.

For passage, choose all parents, a count or identified units. Show the available quantity beside each parent's harvested quantity field. State whether several parents are collected separately or physically pooled. Enter recovery and optional counting, then enter one destination row per condition with vessel, quantity and seeding instruction. Reuse applicable values. Preview the source consumption, remaining parents, destination quantities and conditions, required live cells, suspension volume and warnings. After save, return to current groups and the recorded history.

Order cultures by last observation (newest first by default) or elapsed time in either direction. Use the latest eligible pre-split or pre-identification observation for both display and sorting. Start history with the oldest record, keep events on the selected branch and allow a one-step return when browsing ancestors. Warn at preview when important optional context is missing. Preserve validation of identity, inventory, chronology and operation-specific constraints.

Allow accession with unknown ancestry, passage or start. With an unknown parent passage, allow the operator to supply the destination number during passage. Keep registration time separate from seeding time. Preserve day-only precision for historical dates. Corrections must retain the original value, replacement, any supplied reason and recording time. Protect descendants from destructive edits. If a correction's downstream impact cannot be handled, restrict that operation explicitly.

## 3. Episodes, groups, provenance and scope

An episode spans a biological start (seeding or thawing) through passage or termination. A group is a set of like-condition vessels within that episode.

| Operation | Episode and quantity semantics |
| --- | --- |
| Passage/reseed | Create new destination episodes. Link the actual source groups and quantities used. Unused parents continue. |
| Thaw | Start a new episode linked to the source vial or vial group. |
| Administrative split | Redistribute quantity within the same episode. Preserve passage and start time. Keep any unassigned vessels in the original group. End the group when all vessels move to successors. Include individual identification in the Split form. |
| Identification | Track real labels from their identification time. Split identified members into a new group when appropriate. |
| Feed, observe, treat | Record each action as a separate event within the episode. Each Treat shows the entered name, with its time and any note. Keep repeated entries and allow individual corrections. Split and Identify share the earlier history. A new episode accepts its own initial treatment. |
| Cell collection | End only consumed units. The unused remainder can continue. |
| Supernatant collection | Record sample provenance and volume. The cultured vessels continue. |

Represent biological and administrative relations with distinct types. Use a relation table allowing multiple parents. For five unidentified dishes, store one group with quantity five. After consuming one unidentified dish, record the group-level source and quantity one, leaving four. Splitting those four into two groups of two preserves their combined quantity. Do not generate dish IDs 1–5. Earlier group history can be referenced by a later identified unit but remains group history. Count each plate as one vessel. Preserve historical well counts in their original units. Well equivalents per frozen vial remain a separate measure.

Distinguish individual, representative, group estimate and pooled observations, with a sampled quantity where known. An estimate over five dishes is one observation. One representative dish at 60% is one reading. Only separately measured units can generate separate individual measurements. Freeze the original target and scope across subsequent splits.

Batch handling does not imply physical pooling. A pooled suspension has its own identity, actual source groups, counts used and identification status. Several destination conditions can share the same single counter reading. Exclude mixed cell lines or incompatible passages from routine pooling. Do not silently average unlike vessels.

## 4. Counter inputs and calculation rules

Accept scientific notation. The primary inputs are live or total concentration in cells/mL, full represented suspension volume in mL and optional viability in percent. Secondary modes may accept live plus dead concentrations or total/live/dead cell numbers explicitly representing the entire suspension. Counts from a counter's sampled field require a known sampled volume before extrapolation. Keep secondary modes out of the main form until needed.

Let V be full suspension volume, v be viability divided by 100 and C be concentration after outstanding dilution correction. For live input, Nlive = Clive × V, Ctotal = Clive / v when v > 0, Cdead = Ctotal − Clive. Multiply the concentrations by V for total and dead numbers. For total input, Clive = Ctotal × v and Cdead = Ctotal × (1 − v). Multiply each concentration by V for its cell number. With unknown viability, live input still gives Nlive and total input gives Ntotal. At zero viability do not invert a live reading. Reject positive live concentration paired with zero viability. Example: 1.2E6 live cells/mL in 5 mL at 80% gives 6E6 live, 7.5E6 total and 1.5E6 dead cells.

Store original reading, unit, mode, measurement time, optional method/instrument and formula version. Apply only outstanding dilution. A corrected instrument display uses factor one. The full volume represents the suspension, independent of slide volume. Track optional sampling consumption separately from volume available for seeding. Zero and missing have different meanings.

Require nonnegative concentrations and numbers, positive volume and 0–100% viability. If multiple readings are supplied, retain the chosen calculation basis and original displays. Distinguish rounding discrepancies from material inconsistencies using explicit tested tolerance settings.

## 5. Seeding by live cells and split ratio

Use live cells per dish, plate or flask. Where area is known, also express live cells/cm². Use the vessel master's documented area. A vessel name or nominal diameter cannot establish growth area. Multiply each dose by the number of destinations and sum across output rows. Calculate required mL when concentration supports it. Leave unknown values missing.

**Decided:** 1:r assigns 1/r of the recovered cells from one parent-dish equivalent to one destination. Let P be the number actually harvested, Vref the fixed homogeneous reference volume and Nlive,ref its total live count.

```text
parent equivalents per destination = 1/r
fraction of reference pool per destination = 1/(P*r)
mL per destination = Vref/(P*r)
live cells per destination = Nlive,ref/(P*r)
```

Harvesting one of five uses P=1. Pooling all five uses P=5. Separate recoveries use their own references. Five pooled dishes, 10 mL, 5E6 live cells and 1:10 give 0.2 mL and 1E5 live cells per destination. Six destinations use 1.2 mL and 6E5 live cells. The next identical aliquot remains 0.2 mL even after the first draw leaves 9.8 mL.

Keep reference and available volume separate. Fix the reference after final resuspension and counting. A subsequent dilution or mixture requires a new explicit state or an unsupported-operation restriction. A pooled parent equivalent is an average, without individual dish measurements. Do not assume a vessel-area correction when mixing unlike parents. The default is compatible source vessels and lines. For unlike sizes, prefer live-cell specification. A dish-to-plate ratio keeps its parent-equivalent meaning. Never derive cell count or child confluence from coverage alone. Reject over-allocation. Validate what can be checked without counting and disclose unavailable estimates.

## 6. Storage, time and integrity

Use SQLite on persistent local disk, with DBI/RSQLite and shared R functions. Place DB files outside release directories and live network/sync folders. Separate stable IDs from labels. Use SQL NULL for missing data. Store exact instants in UTC and configure display time zone, initially America/New_York. Maintain current state and immutable historical snapshots without requiring complete event sourcing.

| Concept | Data to retain |
| --- | --- |
| Line/clone and vessel | Stable master IDs, name, clone, source and notes; vessel unit and culture area with source. |
| Episode and group | Line, biological start and precision, passage, start event; group ID, episode, label, vessel, active quantity, conditions, status and revision. |
| Identified unit | Real ID, identification start, group membership history. |
| Event and target | Operation, performed/recorded time, channel, target quantity, identification and target revision at the event. |
| Observation | Original value, unit, method, scope, target, time and measured/derived/estimated basis. |
| Suspension and measurement | Sources and actual counts harvested, reference volume, original counter values, calculated results and available balance. |
| Allocation and relationships | Parent, child, suspension, event, amount, relation type and provenance precision. |
| Frozen stock | Count, identification status, storage, source and thaw use. |
| Draft and audit | Proposed changes, request ID, payload hash, target revisions, committed state, correction trail. |
| Schema and change versions | Numbered migrations, applied versions and transactional change counter. |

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

- **Navigation.** Each active or ended culture row and each History heading, including source history, opens a dedicated Lineage page for that exact group ID. Select a different group in either view to make it the target of History. Preserve the selection, view settings and navigation trail on a round trip. When a group falls outside the current inventory page, open its history in a dialog and keep the inventory filters intact.
- **Corrections.** Both views offer the History editor beside each visible record in the selected group's details. Linked edits target the original event. The passage number editor targets the selected group. Preserve the selection, view, scope, event filters and Back history after saving.
- **Ancestors** is the initial scope. Include the selected group and every recorded path to its sources, including all contributors to a pool. Follow stable IDs even when a child reuses its parent's label. Omit transfers to other branches and later events on a source that continued after the relevant transfer.
- **Family** expands either view to include related branches and descendants. Changing scope keeps the selected group and its event filters.
- **Lineage events** are the only events visible by default. Show recorded origins, passage and additional seeding, pooling, freeze through frozen stock to thaw, and group endings. Distinguish Split and Identify from biological transfers. Both preserve the original episode. Respect unknown or date-only starts.
- **Observation** (`observe`) and **Medium change** (`feed`, shown as Feed in History) are independent switches, both off initially. Allow either, both or neither. Show enabled events at their effective performed times on the original group, within the displayed branch and time interval. Keep corrected values and original observation scope. A reading before a split appears once on its source. Turning a switch off hides only that event type. These filters apply to Lineage only.

### M6 planning

**Decided, December 12, 2026.** The existing dashboard remains the default **Cultures** tab. A secondary **Plans** tab holds the full schedule. Keep the current list and grid free of schedule details. Show only the next scheduled item for the selected group in its details, separate from History.

**Plans views.** On the first visit to Plans, open **Calendar** with two weeks visible. Remember the last Plans view and the most recent Calendar span in this browser for this site. Restoring these preferences leaves Cultures as the initial workspace. All three views share the same scheduled items.

- **Calendar** shows two or four weeks with weekday headings. A previous one-week preference falls back to two weeks. Drag an item to another day to reschedule it, or edit its date with the date picker. A day change preserves the local time if supplied and leaves date-only items without a time. Record the change in the item's schedule history.
- **Agenda** lists items in date order for day-to-day review.
- **By plan** groups items by plan for progress review, editing and duplication.

**Visibility and dismissal.** Show pending items in every view. Start each page load with Completed checked and Canceled unchecked. Share the checkbox settings across views. Remove hidden items from selections and exclude them from range selection and duplication. Calculate progress from all active and completed items. An outside click closes an item detail, its schedule history or the More actions menu. Keep drafts and confirmation steps open on an outside click.

**Item choices.** The short list contains Task, Observation, Medium change, Passage and Freeze. Show all offers the full set of operation kinds. Preserve the selected kind in the short list when editing or copying an item.

**Planned quantities.** Show the current quantity beside the vessel name in the selected culture heading. Keep schedule quantities optional and use the corresponding record units. Allow entries per destination for Passage, one destination for Additional seeding and the first new group for Split. Preserve entered quantities in copies, templates, schedule history and printouts. Leave unknown quantities empty.

**As planned.** Offer the scheduled item from Record now or a choice of matching pending items in Cultures. Copy supplied fields into the editable draft on request. Preserve unrelated entries. Recheck the item revision and retain the normal Preview and save steps. A different actual quantity requires no explanation. Keep the plan and actual record separately and use only committed records for inventory.

A plan can span multiple groups and dates. Its name is optional. **Schedule** in group details starts with that group selected. Allow a single item to be saved directly without first creating or naming a plan. **Add another** adds items to the same plan. A one-item plan can grow later.

**Postpone from here.** A pending dated item can start a shift by a positive whole number of calendar days. Include that item and pending items with later dates in the same plan ID across groups. Include the whole starting day for a date-only item. For a timed item, include only timed items at or after its time on that day. Preserve local times and reject a shift to a nonexistent local time. Preview the old and new weekdays, dates and times before confirmation. Recheck all affected IDs and revisions inside a single transaction. A conflict requires a fresh preview. Keep the optional reason in each item's schedule history.

**Reusable templates.** Save visible items in one plan or an explicit selection as one named template. Keep group relationships as roles shared across rows, including proposed destinations. Retain item kinds, task text, notes, times and calendar-day offsets from the earliest date. Leave undated items unscheduled. Exclude record links and completion states. On reuse choose a start date and assign each role once. Destination roles accept planned groups. Other roles also accept active groups. Open an editable draft before creating a new independent schedule. Archiving hides the template and frees its name without changing any schedules.

**Draft items and multiple dates.** In New schedule, Duplicate item inserts a copy below the current row. Preserve the group references, proposed destinations, text, dates and time. Allow independent changes before saving. A single row can select several distinct dates across months. Show the resulting item count and create one independently editable item per date, with the same optional time and plan ID. A row with no date produces one unscheduled item.

Store plans separately from actual operations. A plan must not mutate quantities or provenance. Confirm execution, then compare actual and planned values.

**Print scope (M6-5b).** Open a checklist preview from **Print** in the Plans header, **Print** in **By plan** or **Select items → Print selected**. The header defaults to today in the lab time zone. Support an inclusive date range across plans, one plan by ID or an explicit selection across views. Only the selection can include undated items. Put them last under **Unscheduled**. Start with Notes on, Plan name and Completed off. Always exclude canceled items.

**Checklist layout.** Use a compact monochrome list with weekday and date headings. Skip empty days and let consecutive days share a page. Sort each day by time, then list items without a time. Show a checkbox, the scheduled time if supplied, group, proposed passage destinations and operation or task title. Keep each item together on one page. Include the print timestamp and page number in the footer. Preview Letter by default, support A4 and use portrait orientation for both. Use the browser's print dialog for paper or PDF. Previewing and printing create no events or database writes. Custom lab forms and DOCX output remain outside this release.

**Scheduled operations and free-text tasks.** A scheduled operation is completed through a confirmed link to an actual record. A free-text task can be created with or without a group. Checking its completion box in Plans records the completion time in Plans only. Even when linked to a group, a task creates no History entry and is excluded from record matching.

**Group selection in Plans.** An item can refer to an existing group, remain unassigned or reference a **Planned group** for a future group. Multiple items can share the same planned group by ID. Mark these groups clearly in Plans. They exist only in Plans and have no effect on inventory, culture History or Lineage.

Check new labels against actual groups, saved planned groups and new labels in this draft, ignoring case and outer whitespace. Give feedback from three characters onwards and validate short labels on leaving the field and on save. Reuse an existing choice explicitly to share a label. Recheck uniqueness inside the save transaction.

**Planned passage destinations.** A passage may specify one or more future groups independently of its source. Each is selectable for subsequent items. When there is a single destination, Add another uses it by default. Record now proposes the destination labels in order. Allow changes in the record form. In Preview, offer an explicit choice for each intended destination with pending items. Keep the placeholder by default or assign the previewed items to a chosen actual destination. Preserve the intended labels in schedule history. Validate the full set of IDs and revisions before applying the assignment in the same transaction as the linked record.

Once the actual group is registered, the user can link an unassigned item individually or link the pending items for a planned group together. Preview the affected items and the target group before saving. Use the selected IDs for the link, even when labels match. Keep the previous and new associations in schedule history. Assigning a group leaves the items pending until their usual completion criteria are met.

**Linking scheduled operations to actual records.** Support three entry points.

- From a scheduled item, open the usual record form and show the proposed link in Preview.
- From Cultures, offer matching scheduled items in Preview. The user can select a candidate or save the record without a link.
- For an existing record, allow the user to confirm a link later, including when the performed date differs from the planned date. Reuse the saved record and preserve both dates.

A suggested match alone never completes an item. Apply the link and mark the item complete only after the user confirms the link and the save succeeds. Canceling Preview or saving without a link leaves the scheduled item unchanged.

**Pending items when groups change.** When a group branches or ends, show its pending operations and linked tasks in Preview. Exclude any operation the user has chosen to complete with the current record. Identify groups by stable ID, including when a successor reuses a label.

For each affected item, offer **Keep on source**, **Move** to one successor, **Copy** to several selected successors, **Cancel item** or **Decide later**. Offer destination choices only when the corresponding successors exist in the proposed change. The user can save the record without choosing a destination. Items left undecided keep their original association and appear in Plans with **Needs review** until resolved. A review flag leaves the item pending.

Apply the choices only when the record saves successfully. Record changes in schedule history. Dismissing Preview or a failed save leaves schedules unchanged. Prior completed and canceled items retain their original associations.

**Dates and times.** Both operations and tasks default to today in the configured lab time zone. The date can be cleared and time is optional. Preserve a date without a time as a calendar date. Group pending items without a date under **Unscheduled** in Plans. Exclude them from today's count and the next item in Cultures. Recalculate both when a date is assigned, changed or cleared. Keep the previous and new schedule in the item's change history, including postponements and moves to or from Unscheduled.

**Editing and cancellation.** Save a Calendar drag immediately and offer **Undo** to restore the previous schedule. Disable dragging completed items. Save individual content edits from the edit form. For bulk edits, show the proposed changes in Preview and save only after confirmation. Canceling an item preserves it for restoration. Automatically record changes in the item's schedule history, including undo, cancellation and restoration. A reason is optional. Restoring an item or undoing a move keeps the original change visible in that history.

**Overdue.** Keep an overdue item pending and show **Overdue** when its scheduled time has passed. A date-only item remains due throughout that day in the lab time zone and becomes overdue the next day. Undated, completed and canceled items never show this label. Reevaluate the label after rescheduling or restoring an item.

**Weekdays.** Show weekday headings in the date picker and display the weekday alongside each chosen date while composing or rescheduling a plan. Update it immediately when the date changes, including for each row of a multi-day plan. Include the weekday in Plans, the next item in Cultures and schedule change history. Derive it from the scheduled calendar date in the lab time zone, even when the browser uses another zone. Keep weekends selectable.

**Manual planning.** The first release excludes recurring schedules. Users typically plan one or two weeks at a time, creating items from scratch or copying previous items and adjusting them individually. A plan can still be a single item or span other dates. Advancing to another week never creates items automatically.

**Duplicate.** Support copying a single item, an entire plan or selected items from a user-defined date range across multiple plans. Include standalone items from unnamed plans in the range results. Use a date picker for the destination date. Omit fixed one-week and two-week shortcuts.

**Grouping copied items.** When the selection spans multiple plans, offer two choices in Preview. Default to **Keep original grouping**. Create a separate new plan for each source plan using only its selected items. Group by source plan ID so that identical or missing names never merge distinct plans. Unnamed standalone items remain separate. **Combine into one plan** puts all selected items into one new plan with an optional name. Both choices leave the original plans unchanged.

**Copy dates.** Use the chosen date for the earliest dated item in the selection. Shift the other dated items by the same number of calendar days, preserving their relative spacing and any local times. Keep undated items unscheduled. Show original and proposed dates with weekdays in an editable preview. Allow individual changes to dates, groups and content, and let users omit items. Saved copies start pending with new IDs and no completion times or links to actual records. Edits to a copy leave its source unchanged.

### M7 historical comparisons

Compare displays recorded observations and opens their original records for review or correction. It reads existing history without adding a separate copy of the data.

**Navigation and layout.** Open Compare from History or either culture layout. Keep the reference group and comparison selections when moving between History, Lineage and Compare. Show the chart above a collapsible table of candidates. Keep it visible while scrolling the table. Retain the axis and event controls in the expanded chart.

**Candidates.** Start with active and ended groups of the same cell line and clone. Show group, status, start, passage, vessel, medium, treatment, initial quantity and observation count. Highlight differences. Support search, filters and sorting, with closest matches first. Select overlays manually. Changing the results must preserve selections.

**Match priority.** For passage, vessel, medium, treatment, initial quantity, start type and observation method, offer Ignore (0), Normal (1, default) and High (2). Start with inclusive tolerances of ±5 passages and ±50% of the reference initial quantity. Allow both to be changed. Skip missing reference values. Distinguish missing candidate values (Unknown) from incompatible units or bases (Not comparable). Two missing values never constitute a match. A low match score must not prevent selection.

**Scoring.** Divide the sum of matching weights by the sum of weights for known reference fields. An unknown or incompatible candidate field earns zero points. Show a dash when no reference field has weight. Compare the latest medium, the ordered treatment history including the initial entry, and the set of recorded observation methods. Compare initial quantities per unit only when the units and recording bases agree. The three bases are recorded values, targets and values derived from counts.

**Chart.** Plot recorded confluence against time since start by default, with a calendar axis available. Preserve date-only precision. Groups without a known start can use the calendar axis. Start a new curve at passage. Split and Identify retain the original start and earlier observations. Show shared observations once, branch at separation and include that shared segment when a child is viewed alone. Deduplicate by record ID. A graphical junction at a split has no observation value or editable record of its own.

Use color for groups and a thicker stroke for the reference. Connect observations with straight lines. Use filled circles for measured values and open circles for estimates. Hover for details including time, value, method and scope. Open the source record for review or editing on click. Display Treat and Feed icons below the plot, with independent controls enabled by default.

**Selection and preferences.** Update the chart immediately without a group limit. Hover over a legend entry to emphasize its curve and dim the others. Click to pin or release emphasis. Provide individual removal and **Clear all**, always retaining the reference group. Store priorities, tolerances, axis, event visibility and sort order in browser local storage with **Reset to defaults**. Keep selected groups and temporary filters within the session.

### M8 In-app growth prediction

**Decided December 13, 2026.** Skip M8. Occasional analysis can be performed externally using M9 data. Cultr will continue to record and compare observations without maintaining an in-app prediction model.

### M9 On-demand AI review

**Decided December 13, 2026.** Use one shared data extraction path for file export and MCP review. Preserve the selected scope, source record IDs, conditions, units and the distinction between measured, estimated and derived values. Keep AI interpretations and limitations separate from the source records.

1. **File export first (B).** Let the user inspect the scope and download a bounded snapshot for manual use with an AI tool of their choice. Exporting the file does not contact an AI provider or require model credentials.
2. **MCP review second.** Add a read-only snapshot tool to the existing read/write MCP endpoint. Verify that retrieving a snapshot leaves the database unchanged and that the existing operation tools remain available.

**Export selection.** Offer **Export** in both History and Compare. History starts with the group whose history is open. Compare starts with the reference group and all selected comparison groups, including selections hidden by a search or filter. Both actions open the same export settings dialog so the user can review and adjust the group selection before downloading.

**History scope.** Default to **Current episode**, matching History. Offer **Previous N passages** with a positive whole-number input and **All ancestors**, matching Lineage. Previous N passages includes the current episode and follows up to N recorded passage events back along each source path. Count events even when the passage number is unknown. Split and Identify preserve earlier history without counting toward N.

Exclude unrelated branches and source events after the relevant transfer. Include each shared record once by ID and retain its links to every applicable group. When following ancestors, use the original collection as the cutoff for additional seeding and the freeze as the cutoff for a managed thaw. Crossing a thaw does not count as a passage. Retain the entry quantity for an inherited source and omit its current balance and status unless it is selected directly.

**Export preview.** Before download, show the group count, distinct record count, date range, list of included groups and record counts by event type. Use the same snapshot for the preview and download. Count shared records only once in the event breakdown. Keep the full file contents out of the preview.

**Export fields.** Always include group and cell line identifiers and labels, clone, passage number, vessel type and quantity, event type, performed date and recorded time when available, observation values, methods and scope, recorded quantities and units, conditions, lineage links and source record IDs. Preserve the distinction between measured, estimated and derived values. Export the latest corrected values even when correction history is off.

Offer a separate checkbox for each optional field in the shared export dialog. Remember these choices in browser local storage for subsequent exports from either view.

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

**Single endpoint.** Keep the existing `/mcp` endpoint available for both reads and writes whenever the app is running. Clients can still use `preview_operation` and `commit_operation` during a review. Preserve the existing preview and commit workflow without adding a write toggle or timer.

**Group selection.** Clients can search for groups with `list_cultures` and call `get_review_snapshot` with one or more group IDs without opening a browser. Reuse the M9-1 history scopes, record IDs, units and field projection. The snapshot tool only reads data and never creates an operation draft.

**Search filters.** Keep active groups as the default. Accept `active`, `ended` and `all` so a single search can cover both statuses. Retain the existing free-text search and add independent filters for cell line, clone, passage number range and culture start date range. Combine supplied filters before sorting and pagination. Preserve distinct group IDs when labels repeat.

Use inclusive lower and upper bounds and allow either bound on its own. A group with an unknown passage number or start date remains eligible unless the corresponding range is supplied. Use the current corrected passage number. Compare culture start timestamps by their calendar date in the lab time zone and use date-only starts as recorded.

**Optional fields.** Clients can request any combination of the six M9-1 optional fields, including performed by and storage location. Use the file export defaults for omitted choices, with notes and treatment details on and the other four fields off. Apply the same exclusions to corrections and linked plans. Browser export preferences are independent of MCP requests. No additional confirmation or per-field access settings are required.

**Summary and pages.** Let the client request a summary alone or retrieve records in bounded pages through `get_review_snapshot`. The summary uses the M9-1 preview and includes the group count and list, distinct record count, lab-local date range and counts by event type. Compute totals over the entire selection after applying field exclusions. Omit record bodies from the summary. Clients may request the first page directly.

**Page consistency.** Return a `snapshot_id` for the filtered selection in both the summary and the first page. The client may use the summary ID on the first page and must supply the ID on every continuation. Include each shared record once in stable order. On each call, compare the selected data and options with the supplied ID, excluding the export timestamp. On a mismatch, return `CONFLICT` without a page. The client discards previous pages and starts again. Updates outside the selection and changes confined to excluded fields allow the client to continue. This requires no server-side snapshot cache.

#### Future integration

**Future consideration (C).** Revisit direct AI invocation and display of results in Cultr separately. Possible integrations include the Codex CLI and local OpenAI-compatible endpoints. Before adopting one, assess credentials, where data is sent, background execution and result storage. No direct integration is scheduled.

### M10 Backup and restore

**Available locally.** Provide backup management through the Shiny UI only. Keep backup settings, backup lists, backup files, creation and restoration outside MCP. MCP requests cannot trigger a backup or reset the backup interval. Data committed through MCP is eligible for backup on a subsequent user visit.

**Backup & restore page.** Open a dedicated page from **Options → Backup & restore**. Keep Cultures and Plans as the main navigation tabs.

- **Backup status** shows the last successful backup time, the next date an automatic backup is eligible on a user visit and the total storage used by backups.
- **Automatic backup** lets the user enable or disable automatic backups, choose the interval and set the maximum number of automatic generations.
- **Backup history** lists the newest backups first. Show the timestamp, type, optional note and file size. Distinguish **Automatic**, **Manual** and **Before restore** with colored text labels. Offer download, restore and delete actions for each backup.
- **Back up now** creates a manual backup with an optional note.
- **Restore from file** opens the upload and restore preview workflow.

**Automatic backups.** Enable automatic backups by default. Make the first backup when the user opens Shiny with saved data. Default to an interval of 7 days and retain the latest 10 automatic backups. Let the user set the interval in days or weeks and the maximum number of automatic backups. On later visits, check the time since the last successful backup of any type. Once the interval has elapsed, create a backup only if saved application data has changed since that backup. Include changes to records, reference data, plans, templates and counter presets.

Create at most one backup on a visit, even if multiple intervals have elapsed. Opening the app, skipping an unchanged database or encountering a backup failure leaves the last successful backup time unchanged. If a backup was skipped because the data was unchanged, the next visit after a change is eligible immediately. No background scheduler is required.

**Backup failures.** Keep normal data entry available. Flag **Options** until a backup succeeds and show the problem with **Retry now** on the backup page. Retry a failed automatic backup on the next eligible visit.

**Retention.** After a new automatic backup passes verification, remove the oldest automatic backups for that database until the configured limit is met. A failed or skipped backup leaves every existing generation intact. Manual, pre-restore and deployment backups are outside the automatic retention limit.

**Manual backups.** Let the user create a backup on demand with an optional note. Keep each manual backup until the user explicitly deletes it through the Shiny UI.

**Storage and transfer.** Store backups in `<database path>.backups/` on the machine running Cultr. Keep the catalog, history and policy outside the database being restored. Each backup is a standalone SQLite file (`.sqlite`) containing the committed application data. Let the user download a selected backup from the Shiny UI and upload a Cultr backup up to 128 MiB for restoration, including one from another installation. Keep these transfers outside MCP.

**Restore preview.** Let the user choose a stored backup or an uploaded file. Verify a separate copy before offering restoration. Check that it is a Cultr database, verify SQLite integrity and foreign keys, and check schema compatibility with the running version. Reject corrupt, unrelated or incompatible files. Uploading, validating or previewing a file must leave the active database untouched.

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

**Glossary.** Explain how to read expanded History entries. **Scope / quantity** depends on the operation. It can show the observation scope and sample count, the number of destinations, the affected vessels, a related group or the corrected field. **Entry** shows the input channel, the performer when supplied and the time the record was saved. Distinguish this from **Performed**, which can be a date without a time.

## 10–12. Implementation sequence and acceptance

The [roadmap](roadmap.md) includes the original milestones, first-session remit, scenario, A01–A26 acceptance criteria and planned M5 checks. Start with environment/repository inspection and M0 before building features. Test numerical and service behavior first. Keep production data, backups and secrets out of Git. Supply README, ADR, data dictionary, pinned dependencies, numbered migrations, synthetic fixtures, MCP configuration, local/server instructions and executed results. Each milestone report should identify delivered scope, executed checks, unverified environments, departures and next work. Record reversible assumptions and preserve the decided biological meanings.

## 13. Technical references from the handoff

These are implementation candidates, not guarantees of compatibility. Recheck the deployed release before relying on a candidate.

- S1–S2: [shinymcp endpoint](https://jameshwade.github.io/shinymcp/reference/mcp_endpoint.html) and [changelog](https://jameshwade.github.io/shinymcp/news/index.html).
- S3: [mcptools server](https://posit-dev.github.io/mcptools/reference/server.html).
- S4–S5: [SQLite appropriate uses](https://www.sqlite.org/whentouse.html), [network storage](https://sqlite.org/useovernet.html), [backup API](https://www.sqlite.org/backup.html).
- S6–S7: [Shiny reactivePoll](https://shiny.posit.co/r/reference/shiny/latest/reactivepoll.html), [MCP HTTP transport](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http).
- S8–S10: [Codex noninteractive mode](https://learn.chatgpt.com/docs/non-interactive-mode), [Codex MCP](https://learn.chatgpt.com/docs/extend/mcp?surface=cli), [Shiny ExtendedTask](https://shiny.posit.co/r/reference/shiny/latest/extendedtask.html).
