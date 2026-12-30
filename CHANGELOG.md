# Cultr versions

Cultr uses **major.minor.patch**. A major version marks a fundamental workflow or data model redesign. A minor version adds a feature. Bug fixes and code simplifications that preserve behavior use patch releases, such as 5.0.1. Reset the lower numbers when the major or minor number changes.

**Options** and the MCP server report the same application version. Database, export and MCP protocol versions are separate.

## 6.17.0-dev · Plans and culture grids

- Select a day, the visible weeks or Date open in Calendar. In List, select a whole section or all filtered items. See how many selected items fall outside the visible weeks.
- Grid entry now sits beside Add items with a new grid and plus icon and the same emphasis.
- Group and sort each day's checklist or worksheet by operation, culture or plan. Section headings stay with their tasks and repeat across pages.
- Grid and Compact grid use the same lineage headers. Grid still starts each lineage on a new row.

## 6.16.0 · Everyday workflows

- Group menus separate scheduling from recording. Choose Schedule for quick entry, Add items for the full editor or Grid entry for several groups.
- In List grouped by Plan, open the plan menu to duplicate or print. Add item and Edit stay beside the plan name.
- Open Reference data from Options on both desktop and phone.
- Reuse in Plans brings the source, selected records and projected dates together. Filtering a draft keeps your History filters intact, including when you start from Compare.
- Tap the Confluence slider thumb to use its value, even when the reading is blank or entered by hand. Tapping the label leaves the reading unchanged.

## 6.15.0-dev · Frozen stock and planned Thaw

- Frozen stock groups lots by cell line and clone. Compare contents per vial and remaining counts, then expand a label to see details.
- Search across fields, filter by cell line or clone and sort lots within each group. Exhausted lots are hidden by default.
- A planned Thaw lets you choose a listed lot or external vials. Check the projected balance before saving.

## 6.14.0-dev · Ask Cultr and record search

- Ask Cultr uses the lab calendar for weekly questions and keeps the subjects of earlier answers available for follow-ups.
- Ask Cultr and MCP can look up observation days, observations saved with Feed or Treat, and Passage source and destination details. Searches match source vessel names and suggest registered names for incomplete cell line names.
- Ask Cultr returns smaller pages when a result exceeds the text limit. It recognizes follow-up pages even when the model requests extra fields, uses the event label alias or changes capitalization in a case-insensitive filter.
- Optional server logs include the app version, search rounds and result sizes.

## 6.13.0-dev · Plans and recorded work

- Observe / Feed suggests a matching item for each entry. In batch review, **Use date** also updates untouched groups and keeps dates already entered for other groups.
- Today keeps all pending work visible in one list. Expand **Earlier** for previous days. Observation batches follow the listed order across lineages.
- **Link on save** controls completion independently of **Copy values**. Changing the record date updates automatic matches. Back to edit keeps explicit choices and follow-up assignments when their targets are unchanged.
- A pooled Passage keeps the selected plan when another source joins. **Use date** works for links chosen in Preview, even without a plan on the original group.
- Turning off Freeze in **Freeze & Passage** suspends the Freeze link, keeps the source of a copied count visible and leaves Passage choices available.
- When an observation selected with Treat changes during editing, review the link again before completing that item.
- **Copy values** keeps explicitly chosen volumes when a plan changes only the vessel. It asks before replacing typed, suggested or AI-assisted entries or dropping a pending rename.
- Plans flag a change in the source culture type that would discard a destination's volume.
- In Ask Cultr, **Open without linking** also covers observations recorded with a treatment.
- Save receipts show completed plan items. Add a missing link from the receipt, Last batch or a record in History.

## 6.12.0-dev · History and plan reuse

- History shows the culture day, origin and seeding conditions. Expand the source to check the previous generation without leaving the current group.
- Open a group's History from its clock in the Compare legend. The comparison stays in place.
- **Reuse in Plans** shows original and proposed dates together. Adjust **Plan start** by date or one day at a time. The first selected day is **Day +0**. Preview the schedule before saving.

## 6.11.0-dev · Record entry

- Observe / Feed shows the scheduled item under Date. A short ID distinguishes otherwise identical items. **Use date** changes only the day. Matching dates share one shortcut.
- Batch entry groups tabs under slim lineage bars. Hover over a shortened lineage name to see it in full.
- Passage keeps Date and optional Time above both steps. Check the planned source and destinations together before choosing **As planned**.
- On desktop, opening Observe puts the cursor in the reading field. Press Enter in Confluence, Live cells/mL or Viability to move to the next group without saving.
- Edit headings separate the operation from the group name and distinguish a passage record from its passage number.

## 6.10.0-dev · Confluence area guide

- In **Observe / Feed** for adherent groups, open **Area guide** beside **Confluence**. The **Dispersed** and **Clustered** examples show the same percentage of area covered as you move the slider or type.
- The guide starts closed. Your choice to open or close it carries over as you switch groups in the same form. Select **Always show area guide** under **Options** to start with it open in this browser.
- Changes to the area guide and schedule time defaults apply to new forms in other tabs. Open forms keep their current settings.
- **Back to edit** keeps schedule choices when the destinations and related items are unchanged, even after opening the **Void** confirmation or updating an unrelated plan.
- Open a source card in Preview to review measurements and entered values.
- The schedule editor and MCP both check that removing a planned start leaves no new follow-up without a start.
- MCP correction and void previews include affected pending or canceled items. Cultr rechecks these effects on save and applies the 100-item limit to the proposal.

## 6.9.0-dev · Record previews

- Follow each source to its destinations in Passage, Freeze, Thaw and Regroup previews. Check the remaining stock, vessel counts, treatment changes and any frozen vials before saving.
- Open a source or destination to check measurements, calculated values and conditions. Warnings and schedule choices remain visible.

## 6.8.0-dev · Manage Plans through MCP

- Preview schedule changes across plans and save them together with one confirmation in the MCP client. A preview shows affected items, warnings and changes suggested by the client. A changed proposal needs a fresh preview.
- Link a saved record or include schedule links, destination assignments and follow-up choices in a new record preview. Drafts last 30 minutes. The database format is unchanged.
- Server operators can disable MCP or restrict it to read tools with `CULTR_MCP_ACCESS`. Full access remains the default.

## 6.7.0 · Feedback and navigation

- Record forms show progress for slower saves and place validation messages beside the affected field. A lost connection prompts you to check the result before retrying.
- Saved groups briefly show a check. Use the bottom bar to edit a record, review a batch or open a new group.
- Current cultures adds a compact grid for adjacent lineages. Switching layouts keeps the visible selection in place.
- Short transitions follow navigation and form changes. Preview keeps your place in the editor. Reduced motion preserves the visual cues without movement.
- Plans highlights confirmed changes and offers View for results outside the current view. Postponement shows the number of items and days.

## 6.6.2-dev · Plans, Thaw corrections, Shiny Server addresses and README

- Reusing records from Compare keeps the active reference group as the default when you omit a start from the preview.
- Grid and the schedule editor use the earliest eligible start to determine a planned group's seeding units. If starts share the same date and time, the first one entered takes precedence before and after saving.
- Switching between Register group and Thaw immediately updates the volume field and seeding units of follow-up Passages.
- Schedule previews show the selected planned group by name. Follow-ups to unnamed starts show the updated operation and date.
- A linked Thaw can be corrected to its planned name while follow-up items remain on the planned group. Other group names stay reserved.
- [Managed deployments](docs/reference/setup.md#optional-deployment-from-git) accept multiple live URLs. Optional `--allow-local PORT` adds HTTP access through localhost, 127.0.0.1 and [::1] on that port.
- When a request supplies an Origin, its host and port must match the requested address, even if both addresses are allowed.
- The [README](README.md#highlights) shows desktop and phone recording workflows and separates the R, Shiny Server and Docker setup instructions.

## 6.6.1-dev · Ask Cultr dates

- Apply a suggested date to an untouched form even when keeping other entries. Ask before replacing a date entered manually, copied from a plan or saved in a record.

## 6.6.0-dev · Ask Cultr recording shortcuts

- Ask Cultr can open a single record form. A report of completed work offers a shortcut. For edits, check the original record summary before opening it.
- Choose matching scheduled items in chat, including separate Observation and Feed links. Only saving the corresponding work completes an item.
- Keep the current draft when reopening the same form. Switching forms asks before discarding unsaved entries, including fields left out of chat.
- Ask Cultr can fill in Observe, Feed, Note and single-source Passage forms. Select a saved Observation, Feed or Note to suggest a correction. Review replacements together, then preview all changes before saving.

## 6.5.0-dev · Planning

- Cancel pending work in a plan or selection. Review dependent items across plans, undo the cancellation or restore selected items later.
- Show the original group labels in cancellation previews and warn when Undo would require additional items or a conflicting name.
- Name new plans automatically when left blank. Add to an existing plan or move pending items without changing group links. Undated items appear under Date open.
- Filter by Overdue, Needs review or Date open. Change selected dates together and catch cross-plan conflicts before confirming a postponement.
- Request `planned_outputs` in plan searches to match follow-ups by ID. Standard results stay compact.
- Add one item from a culture or calendar day. Saved icons stay visible beside the draft.
- Schedule several groups in a seven-day grid. Review the draft, undo a change or save the additions together.
- Link planned follow-ups to Thaw, Register group and Passage outputs. Check dates and dependencies before saving. Confirm actual assignments when recording.
- Review copies from Plans, History and Compare together with Day 0 offsets. Copies get fresh outputs with blank labels. Change one date or preview a postponement.
- Enter initial live cells per vessel, per cm² for adherent groups or per mL for suspension groups. Keep the entered unit through plans, registration, Passage, corrections, Compare and exports. The database remains at schema 3.
- Keep the density unit when a planned value is undecided. Clear an earlier group assignment in Edit or void a linked start to reopen its plan.
- Refresh nested destination labels when Day 0 changes. Replacing all copied items in Grid creates a separate plan.
- Preserve downstream seeding values when an earlier culture changes. Return to Grid after undoing the last item. Check postponed dates against other plans.
- Use the corrected culture start for Day 0 in History and Compare, including registrations recorded alongside later work.
- Keep copied follow-ups with their source and ask again if the selected plan is removed. Grid Cancel and Undo preserve inherited settings and temporarily hidden volumes.
- Show new group rows for converted and copied starts, even without a label. Flag matching unassigned tasks in quick entry.
- Keep plan merging in Grid Review and identify unnamed follow-up targets by source and date. Infer the culture mode of older planned destinations from their density unit.
- Clear the destination summary when a change of seeding method clears the amount. Exclude a copied item's original outputs from its destination choices.
- Show saved branches in Grid and distinguish matching names with plan details. Use the plan icon for tasks, including in quick entry.
- Allow a Thaw or Register group to be added after its follow-ups in the editor. Keep scheduled and draft items identifiable when inline icons are off.
- Use the earliest non-canceled start for a shared planned group in Grid, date changes and saved schedules.

## 6.4.0-dev · Treatments and plan printing

- Hover over or tap **+N** in Current cultures to see the other active treatments and their ages.
- Review source treatments in Passage. **End treatment** applies only to the selected destination. Edit the Passage to revise the choice.
- Plan a Treat or a destination's initial treatment with **Keep active**. **Reuse in Plans** and **As planned** copy these choices. MCP and Ask Cultr can search plans by treatment name.
- **Checklist** remains the default print format. Passage destinations now have separate rows. Choose **Worksheet** for larger Passage and Freeze blocks with space for handwritten values.

## 6.3.2 · Current cultures shortcuts and mobile entry

- Saving a record keeps your search and lineage filter without narrowing the list to a group name.
- **Last feed** shows **(passage)** when the date comes from Passage. A separate Feed on the same day replaces that label.
- Choose **New plan** from a group's **…** menu or its detail page to open **New schedule** with that group selected.
- Press **Enter** or **Next** in Passage, Freeze and Thaw to move from concentration to viability and total volume. Finishing the last field leaves the form open.
- On phones, **Observe / Feed** keeps the group tabs and uses less space for the date and save controls.
- Editing a model ID on a restricted AI connection keeps its profile assignments and the shared default.
- Registering a group from Cultures opens its details even when **As planned** copies quantities and the current filter hides the new group.
- Culture lists and Passage load fewer records. **Observe / Feed** clears expired drafts once per batch.

## 6.3.1 · Allowed AI models

- Server operators can restrict each AI connection to specific model IDs. Ask Cultr filters model discovery and enforces the same list when saving settings or sending requests.

## 6.3.0 · Reasoning effort and response times

- Choose **Reasoning effort** for each shared model. **Default** keeps existing requests unchanged. Both connection tests use the selected model's setting.
- Set a shared **Question timeout** of 10 to 600 seconds. The default is 90 seconds. Search rounds and fallback share this time.
- Ask Cultr shows elapsed seconds while working and the processing time beside each answer. Waiting for external approval is excluded.
- Optional server logs include the requested effort, timings and available token counts for each model request. Logging stays off by default.

## 6.2.0 · Ask about an unfinished form

- **Ask Cultr** attaches the current record or schedule form to new questions by default. Use **Review fields** to inspect the attachment or clear **Include form** to omit it.
- Notes, reasons and operator names require a separate choice for each question. This includes task titles copied from notes in a **Reuse in Plans** draft.
- Questions follow the current record's group, including in Observe / Feed and when editing a parent's record from a child's History. **Review fields** tracks **Max**, slider changes and the current order of destinations within each item.
- Attached schedules identify the group shared by all items, even when opened from another group's History. Freeze items use **Contents per vial** in the review and the question.
- Chat stays available through plan actions and **Record now**. Pressing Escape in chat keeps the schedule open in both layouts.
- Changing which fields are visible or switching from Freeze to Freeze & Passage keeps your **Include form** choice. External confirmation identifies the attached form even if you open another one.
- The assistant can guide entry and explain missing fields. It cannot fill in the form or save a record.

## 6.1.0 · Ask Cultr during data entry

- Open **Ask Cultr** alongside a record or schedule form. On a phone, **Back** returns to the form. Both the form and an unsent question keep their contents.
- Help stays available. History links become available again when the form closes.

## 6.0.2 · Current cultures

- **Group by lineage** starts on. The browser keeps your choice independently of Grid or List. Grids with up to four groups fit without an inner scrollbar, even across multiple lineages.
- The Cultr logo keeps its background on hover and its outline on keyboard focus.

## 6.0.1 · Ask Cultr logging notice

- When server logging is enabled, Ask Cultr explains what the server records to help improve AI responses. **Dismiss** hides the banner until reload. **Never show again** remembers the choice in this browser for this app. Hover over the red dot or focus it with the keyboard to see the explanation again. Both choices leave logging enabled.

## 6.0.0 · Simpler observations and database schema 3

- **Upgrade required for Cultr 5 data.** [Convert a standalone backup](docs/reference/upgrade.md) before switching. Startup and restore accept schema 3 only. Keep the original database and backup for rollback. A fresh installation creates schema 3 automatically.
- Remove **Observation scope** (`scope`), **Vessels observed** (`sampled_quantity`) and **Value basis** (`value_basis`) from observation storage. Preserve readings, vessel totals, dates, plan links and correction history. Old plan counts no longer populate an observation. Recreate uncommitted previews after conversion.
- A standalone backup contains the logbook. Keep the [backup catalog, automatic backup settings and shared AI settings](docs/reference/recovery.md#preserve-backup-history-and-ai-settings) separately.
- Use a single Observe / Feed editor, select filtered records for reuse and open schedule drafts directly. Test AI record search with fictional data. Docker, Ask Cultr and suspension cultures remain in beta.
- Setup uses the main CRAN repository. Local Docker builds include the offline conversion and verification scripts.

## 5.7.0 · Ask Cultr help and optional server logs

- Ask Cultr can look up the current Help text, explain how to use a feature and link to the relevant topic. It remains read-only.
- Server operators can enable conversation logging with a configurable retention period of 30 days by default. A red recording indicator appears in Ask Cultr while logging is on. Browser history settings are independent.

## 5.6.3 · Inherited treatments and Lineage links

- Compare includes treatments carried into each Passage. Export and MCP review include their original IDs and start times when **Treatment details** is enabled.
- The dotted Freeze-to-Thaw line clears the Passage icon even when both dates coincide.
- Compare skips unused date and area calculations. Tests now check that each expected Day 0 point exists.

## 5.6.2 · Lineage timeline and Day 0 in Compare

- The dotted Freeze-to-Thaw line now runs below the culture bar, keeping both visible when the source stays active. Active bars end in a fading trail.
- On the suspension **Live cells/mL** chart, an open circle marks the seeding density at Day 0. Select it to inspect the original record. Same-day observations remain separate.

## 5.6.1 · Observation display and Ask Cultr defaults

- Restore **No observation** for adherent cultures in Grid and List until confluence is recorded. Suspension cultures still show the Passage seeding density when available.
- Select **Quick** in Ask Cultr when the profile is available and the browser has no saved choice. Keep explicit choices, including **Shared default**.

## 5.6.0 · Current cultures and Passage

- Open **…** beside Feed and Passage in Grid or List for other group actions. Until the first observation, the reading area shows the seeding density from Passage when available.
- Enter a suspension destination's target in **Live cells/mL**. Preview and History show density per mL for suspension and per cm² for adherent cultures. The total collected volume remains a separate field.
- New Passage destinations carry active treatments with their original start dates. End each treatment independently on any branch.
- Frozen stock lists the newest freezes first. Ended cultures sorts by end date, newest first by default.
- Lineage shows Medium change by default. Combined freezes have a separate marker. Dotted blue links mark Freeze and Thaw, and Split uses solid lines.

## 5.5.0 · Markdown in Ask Cultr

- Read headings, emphasis, lists, quotes, code and tables in new replies and saved chats. Wide tables scroll horizontally within the answer.
- The browser keeps the original text. Only verified History buttons open records.

## 5.4.2 · Growth trends by culture mode

- Ask Cultr and MCP can filter groups by `culture_mode` in `list_cultures`. Ask Cultr also receives the current mode in its default group results.
- For growth questions, Ask Cultr now checks for comparable readings over time and reports measured changes. Assessments require an explicit benchmark.

## 5.4.1 · Latest observations in Ask Cultr

- Ask Cultr can look up the open group's latest reading directly, including corrections and observations inherited across splits. The same exact `group_id` filter is available in MCP through `list_cultures`.
- Unsupported event kinds now return a validation error. If every lookup fails, Ask Cultr reports that the records could not be verified.

## 5.4.0 · Compact edit previews

- Compare changed fields side by side in **Preview edit**. Each changed destination has its own heading. Added and removed destinations show their full contents.
- Review effects on other records separately. Warnings, linked plans and the rules for confirming edits stay the same.
- Edit and Preview show the same concentration after applying any recorded dilution multiplier. In History, suspension readings wrap to keep the total and viability visible.

## 5.3.0 · Suspension readings and Passage totals

- Record optional viability on suspension observations, including readings taken with Feed or Treat. Add, correct or clear it later from History or MCP.
- See total live cells directly in the History summary when the observation has a volume. Viability leaves the recorded live count unchanged.
- Identify the harvested count as **Total source** in Passage previews and History, including pooled and combined Freeze & Passage records.

## 5.2.0 · Following lineages and finding ended cultures

- Highlight the selected group's ancestors and their links. Read transfers between Family tree cards and follow separate Timeline arms for sibling groups.
- Use **Since last Thaw** in either view to trace each branch to its own Thaw or registration.
- Browse Ended cultures by local end date over one or two calendar months. Open History or the full Lineage without losing the search or date range. Existing databases need no migration.

## 5.1.0 · Current cultures by lineage

- Group active cultures by their most recent Thaw or registration in Grid or List. The browser remembers grouping separately from layout. The default view keeps lineage details off the cards and rows.
- Find a pooled group under any contributing origin. Each group appears once, including during quick entry. Existing databases need no migration.
- Use overlapping speech bubbles for Chat history and a notebook for group links under Ask Cultr answers.

## 5.0.3 · Ask Cultr

- Keep the conversation and unsent draft open when following a group link. View History alongside the chat on desktop or above it on a phone.
- Let each browser turn off confirmation for questions to external models and fallbacks in **AI settings**. Confirmation is on by default. Connection tests still ask separately.

## 5.0.2 · Lineage source labels

- Show **Pooled passage** only when two or more source groups contributed. Lineage, Thaw origins and exported links now classify multiple vessels from one group as a single source. Existing records need no migration.

## 5.0.1 · Corrections and maintenance

- Open the selected Passage destination when editing a seeding point from Compare.
- Preserve fractional cell counts in searches of voided observations. Use the selected cell count format in Lineage tooltips.
- Simplify group creation, Passage edits, Compare and database restore. Existing Cultr 5 databases need no migration.

## 5.0.0 · Suspension cultures

- Choose a culture mode at registration, Thaw or each Passage destination. Correct it in History while preserving earlier readings and frozen stock.
- Record live cells/mL and optional medium volume per vessel in Observe, Feed or Treat. Compare concentration or total live cells across groups. Review the same values in search, exports, Ask Cultr and MCP.
- Cultr 5 opens and restores only format 2 databases. The offline converter shipped with Cultr 5 creates a new file from a standalone Cultr 4 backup and leaves the original unchanged.

## 4.4.0 · Group views and treatment duration

- Start in Current cultures. Open a group to switch between History, Lineage and Compare. On wider screens, select another group from the list on the left. On phones, return to the same place in the inventory.
- Open a linked group from Plans and return to the schedule. Follow parents and use **Previous** to retrace the groups you visited.
- See elapsed calendar days for active treatments in Grid, List and group details. The start date counts as day zero. The database format is unchanged.

## 4.3.0 · Initial treatments at Passage

- Pick an initial treatment from the source groups or enter a new name under **Conditions**. Choose **Keep active** independently for each destination to show it until **End treatment**.
- Review and correct these starts on the original Passage. Existing databases need no migration.

## 4.2.0 · Regroup and partial Passage

- Use **More actions → Regroup** to rename an active group, split it or do both in one entry. The original group's count updates as you allocate vessels.
- Record a dated Rename in History while keeping the same group, episode and plan links. Search by a former label. Archive releases earlier names along with the current one when no other group or pending plan needs them.
- During a partial Passage, use **Rename remaining** to give the retained vessels a new label. One destination can inherit the original name. Choose where pending items belong in Preview.
- Review label changes in exports and MCP results. MCP clients can supply `retained_label` on `split_group` or `passage` to rename the original group.
- Use the existing 4.1.1 database directly. See [database upgrades](docs/data_dictionary.md#database-upgrades) for compatibility and rollback.
- Show icons on both workspace tabs when inline icons are enabled.

## 4.1.1 · Corrections and plan previews

- Apply location corrections to groups that inherited the location through Split. Preview changes to ongoing treatments and linked End treatment records before saving or voiding.
- Show updated destination names on follow-up items during schedule edits. Keep **Ended** and **Needs review** visible on printed checklists.
- Prioritize verified group IDs cited in Ask Cultr answers when several groups share a label.
- Accept explicit default HTTP and HTTPS ports in server settings. Document how to preserve backup history and AI settings during [file-level recovery](docs/reference/recovery.md).

## 4.1.0 · Recording and navigation

- Trace Thaw to the correct frozen stock in both Lineage views, including after a combined Freeze & Passage.
- Recover after Shiny stops retrying in a visible tab. Keep unsaved work on screen and avoid repeated reloads.
- Rank Medium suggestions by matching prefix from the fifth character. Use **Keep active** to keep a treatment visible until End treatment.
- Check vessel and vial counts in Preview with icons alongside the exact quantities.
- Find ended groups by their final operation and date. Open successor histories and frozen stock details or read the disposal reason in the list.

## 4.0.0 · Ask Cultr

- Ask questions from a side panel or full screen. Follow group links to History, retry a question or compare another model's answer. Ask Cultr has read-only access.
- Keep up to ten conversations per app in the browser, delete saved chats or switch off chat history.

- Search performed work, planned items, stocks, samples, reference data, corrections and void history with the read-only MCP tool [`search_records`](docs/reference/mcp.md#search-records). Select fields, request note excerpts or count matches before loading details.
- Use the optional `fields` list in `list_cultures` to return only the columns needed for a question.
- [Set up an OpenAI-compatible API](docs/reference/openai-compatible-api.md) for local or hosted models. Share editable profiles with an optional fallback and remember each browser's choice.
- Use the current page and recent conversation to [look up records](docs/reference/ask-cultr.md#m14-3--context-and-search-loop). Confirm external access before sending questions or records.

## 3.1.3 · Split history, schedule links and search

- Show which groups lose or regain an inherited observation when previewing a Void. Update those groups on confirmation and show the voided entry once in each history.
- Exclude items marked **Needs review** from routine Observe and Feed suggestions. Operators can still open a specific item from Plans.
- Show the assigned group and item ID when removing a pooled frozen stock reopens a Freeze item.
- Keep manual searches when opening a successor with the same label from **View culture**. Clear automatic searches when the selected group ends.

## 3.1.2 · Routine entry, Passage and schedule follow-up

- Enter confluence directly beside the slider. Select a planned observation and its quantity together. Keep manual corrections while moving between drafts and show dates when they differ.
- Mark today's scheduled actions in both inventory layouts, sort labels in natural order and show the source of inherited readings. On phones, find Reference data under Options.
- Keep total suspension volume visible in Passage. Enter final concentrations directly in Passage, Freeze and Thaw. Remove the counting details and preset controls. Preserve existing measurements on unrelated edits.
- Reopen the most recent multi-group save with **Last batch**. Review the saved record before voiding it and tap a disabled Void button for the reason.
- Shift all dates in a reused schedule, open the linked record from a completed item and record observations together for an overdue day.
- Clear the automatic search when a Passage correction uses the last vessel of the filtered group, including a pooled source. Keep manual searches.
- Preserve large whole-number readings during calculations and edits. Highlight exact confluence changes from both the number field and the slider.
- Open Reference data from Backups on phones and apply inventory changes before offering **View culture** for a reused label.
- Correct registration and Thaw dates, group details, measurements, branch destinations and combined stocks through MCP. Preview and void erroneous records with the same dependency checks as History.
- Prioritize recent media for the selected cell line. Keep separate suggestions for freezing media. Show the cell line under **Source culture** in Frozen stock.
- Close an untouched Feed form with **Cancel** without a discard prompt. Keep the prompt for unsaved entries across groups.

## 3.1.1 · Batch dates, plan links and inventory filters

- Apply the last chosen date to untouched panels, even after a visit. Keep each draft's own date once set.
- Keep schedule links when reselecting the same date. Flag duplicate assignments before saving and distinguish matching item labels with eight-character IDs.
- Clear the automatic search when a Passage uses the last vessel of the filtered group. Keep manual searches.

## 3.1.0 · M13 routine entry refinements

- Move between groups with Prev and Next. Review or reset individual drafts, then save all entered groups together. Blank groups stay untouched.
- Link observations and feeds in the form, reuse the previous entry date and open today's pending items from the Plans count.
- Keep the inventory in place while recording. Edit saved entries directly from the confirmation or follow a link to a new group.
- Duplicate a destination in a new Passage. Locate invalid fields automatically and avoid repeated omission warnings when editing only notes or the performer.

## 3.0.0 · M13

- Record observations, feeds and passages from the inventory. Continue through the visible groups in order, with optional details on any entry.
- See relative observation times, last feed and ongoing treatments. Record a wash and end selected treatments independently.
- Search frozen stock, follow parent links, edit the passage number inline and use **Reuse in Plans** to build a schedule from History.
- Search cell lines and vessels on the dedicated **Reference data** page.
- Start Compare with up to three matches. Reuse a candidate's records for the reference group and shift the schedule from Day 0.
- Review the calendar alongside the draft on wide screens. Open any draft card to edit its item.
- Try a single reload when an idle tab loses its session. Keep open forms and previews on screen.

## Earlier milestones

The earlier numbers below group past changes by Git history. They are estimates and imply no Git tags or published releases. The first version shown in Options is 3.0.0.

| Version | Milestone | Changes |
| --- | --- | --- |
| 2.9.2 | `789e52c` | Fix schedule destinations, History corrections and backup transfers. |
| 2.9.1 | `bd55914` | Fix backup downloads through Shiny. |
| 2.9.0 | `a94c985` | Add maximum quantity shortcuts and simplify vial contents. |
| 2.8.0 | `fc41966` | Unify optional times and introduce responsive preview cards. |
| 2.7.0 | `cc54b7a` | Archive ended groups and reuse their labels. |
| 2.5.0–2.6.0 | `53a702b`–`721a1f5` | Add recent media, expanded count records and combined Freeze and Passage. |
| 2.3.0–2.4.0 | `abef6dc`–`40d69aa` | Generate demos on demand and simplify observations and plans. |
| 2.1.0–2.2.0 | `031a264`–`c2d57b3` | Add density comparisons, schedule previews, resets and themes. |
| 2.0.0 | M12 · `01bd73c` | Redesign group records, History and planning around a fresh database schema. |
| 1.6.0–1.8.0 | M9–M11 | Add exports, MCP review, backup and restore, and contextual Help. |
| 1.3.0–1.5.0 | M5–M7 | Add Lineage, Plans and Compare. |
| 1.0.0–1.2.0 | M1–M4 | Establish the shared logbook, group history, inventory and recovery. |
