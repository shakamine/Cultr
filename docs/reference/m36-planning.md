# M36 · Planning everyday work

M36-1 through M36-6 describe the selected [Plans redesign](roadmap.md#pending-work). [M36-7](#m36-7--implementation-plan) sets the implementation order and acceptance checks. The design notes below describe the 6.4.0-dev baseline. The 6.5.0-dev implementation shares the item editor between single entry, Grid and the reuse preview. The full editor remains available for multi-date entry and bulk edits.

The implementation uses the [single-item shortcuts](../../src/plans_quick.js), [grid](../../src/plans_grid.js) and [reuse preview](../../src/plans_reuse.js) with the same [editor](../../src/plans_editor.js). Both [single entry](../../tests/plan_entry.mjs) and the [grid](../../tests/plan_grid.mjs) have local browser checks. See [database upgrades](../data_dictionary.md#database-upgrades) for the schema 3 compatibility check. The remaining device check covers the on-screen keyboard and safe area.

## Starting point

The first priority is to add the next item for one group as its condition changes. The second is to look across groups and schedule work on a given day. When planning a Passage, the operator usually knows the number and names of the destinations. Show those names wherever follow-ups are assigned.

Use direct actions from Current cultures and Calendar for routine additions. A group-by-date grid should help with a busier day or week. Both paths should edit the same schedule. Keep the existing list for scanning or filtering saved work. A person who starts from a culture or date should be able to add an item without first choosing an editor.

The [current editor](../../src/plans_editor.js) asks the operator to choose among adding dates, duplicating an item and adding another item. After a Passage, adding another item selects the sole destination but leaves the group unassigned when there are several. The proposed editor uses the position of the next action to express which group and date the operator means.

## M36-1 · Everyday decisions

| Intent | Operator decides | Cultr supplies |
| --- | --- | --- |
| Add a single item | Choose the action and any missing context. Leave the group or date open if undecided. | Carry over the group from Current cultures or the day from Calendar. Allow an unnamed plan. |
| Schedule several groups for a day | Choose the action once and mark the groups in the day's column. | Show the selected names and count. Create independently editable items for just those groups. |
| Build a week | Choose the groups to work with. Choose an action where a group and day meet. | Keep the group names and weekdays visible. Show existing work for context without including it in the draft. |
| Repeat an action | Select additional dates for that action. | Show the resulting count before saving. Create independent items with no recurrence rule. |
| Plan a handoff | Place Passage on the source. Enter the destination names directly. | Check names and show a row for each destination. Allow a date-only plan with names to be decided later. |
| Reuse a previous run | Choose a selection from History, Compare or an earlier plan, then choose the new start date. | Preserve spacing and show the copies together for editing. Leave the original entries intact. |
| Adjust dates | Move one item or explicitly choose the existing **Postpone from here** action. | Keep a single move local. Preview affected dates for a shift. Leave completed, canceled and undated items alone. |
| Record the work | Review the planned entries, change actual values if needed and save the record. | Keep the plan separate from actual records. Resolve any ambiguous group assignments before linking them. |

## Scenarios for the first mockup, in priority order

1. **One next item.** After looking at H21, choose **New plan**. Show H21 once, select **Observe** and choose Friday. Save and return to the same culture with its next item visible. Try the reverse path from Friday in Calendar. Pick H21 and the action without re-entering the date. Aim for three choices from an open form, including Save. Neither path needs a plan name, a separate preview or a visit to the grid.
2. **One busy day.** On Friday, select H21 and C03 for Feed. Leave another visible group unselected. Apply Feed once and show the two pending additions. If H21 already has Observe that day, keep it visible and intact. Save together, then move only C03's item. Make this possible without dragging or holding a modifier key.
3. **Named destinations.** On H21, place Passage on Wednesday. Type H22 and H23 directly in the destination fields. Place Feed on H22 and Observe on H23 for Friday. The operator should never have to create a planned group again to target a follow-up.

| Group | Wed | Thu | Fri |
| --- | --- | --- | --- |
| H21 | Passage | | |
| ↳ H22 | | | Feed |
| ↳ H23 | | | Observe |

The operator should see three scheduled items. The two indented rows identify future groups. They do not create extra tasks or cultures. Renaming a destination in the draft should update its row without reassigning Friday's work. For a still-unnamed destination, retain its number and source so existing plans stay usable.

## What deserves screen space

- **At a glance** show the group, day and short action name. Show a time only when supplied. Keep two actions on the same day individually accessible.
- **For a date** try a single row of the next seven days starting today, with the weekday and date together. Keep the full date picker and an undated choice available. If the operator came from Calendar, show the selected day immediately.
- **On selection** offer frequent actions immediately and keep the rest within one menu. For Observe and Feed, a known group and date are enough to place the action in the draft. For a free-text task, ask for its title.
- **When relevant** offer destination names directly on Passage, the treatment name on Treat and the appropriate optional quantities on Passage or Freeze. Keep notes, time and plan naming out of the way until requested. Keep entered details available when returning to an item.
- **At save** show what will change. Allow a simple addition without a second preview. Retain review for bulk changes, duplication and assignments that affect other items. Canceling a draft must leave saved work intact.

## Assistance and limits

Use the selected row and date as explicit input. Collapse repeated selections of the same day in a draft. If a matching item already exists, show it in context and allow a deliberate second entry. Check label conflicts, validate entries and preserve drafts on errors.

If the same name could refer to two groups, keep their identities distinct. Never infer an actual group from a matching name. If a destination with follow-ups is removed, show those items and let the operator resolve them. Do not silently move or discard them.

Keep optional quantities unknown until entered. A suggested label remains editable. Do not predict values from the last run, mark operations complete from a plan or alter inventory while planning. Preserve existing assignment, correction and print behavior. Check the [planning acceptance scenarios](roadmap.md#m6-planning-acceptance) before changing those contracts.

## M36-2 · Interaction design

**Single item.** Use layout A. Keep the action and date visible together. Show saved operations as icons beneath each day. Once both an action and a day are selected, add a distinct draft icon to that day. Changing either selection updates just the draft icon. Clear it for an undated item. Keep saved icons visible even on a matching action and give the complete action names on selection. Starting from Calendar supplies the day.

| When shown | Fields |
| --- | --- |
| Always | Current group or date, common actions, remaining actions under More, date or group selection and Save. |
| On choosing Passage | Put the optional source count (e.g. **Dishes to harvest**) directly above **Passage to**, at the same level. Show destination label, vessel, quantity and seeding method together. Offer the appropriate [density unit](m36-seeding.md) per destination. Keep initial treatment optional on that destination. |
| On choosing Register group | Start with a new group. Offer an optional initial count per vessel or [density by culture mode](m36-seeding.md#register-group). Keep registration free of split ratios. |
| Details | Time when dated and notes. |
| Only on request inside Details | Plan name. Allow an unnamed item to be saved without opening Details. |

**Batch entry.** Use layout A. Start with today in the leftmost date column, followed by the next six days. Use the app's calendar day and keep the group column visible on horizontal scroll. Previous and next move by a week. Today restores the initial range. Pick an action once and mark the relevant cells. Switching actions or weeks preserves the draft.

Add Feed to H21 and C03 on Friday, leaving H21's saved observation intact. Distinguish existing work from additions. Skip exact matches unless the operator explicitly requests another occurrence. Only new items count toward Save. Keep them independently editable.

## M36-3 · Branches and follow-ups

The prototype tests the following behavior in a new draft.

1. Choose Passage and a source cell. Reuse the single-item fields. Start with one destination and offer **Add destination**. **Done** returns to the grid without saving. Cancel leaves the draft as it was.
2. Place one indented row per destination immediately below its source. Show its name, source and Passage date. Leave the source available for partial Passage. Enable follow-ups on the Passage day and later. Allow another Passage on a child row.
3. Accept an empty label. Use a numbered display name with its source and date for context. Keep the temporary name out of the stored label and name reservations. Check explicit labels against cultures, reserved plans and sibling destinations.
4. Open the Passage by selecting a child label or the source-to-destinations summary. Preserve every follow-up and its quantities when a draft label changes. Keep each destination's settings with it if a sibling is removed.
5. **Removal rule (A, selected).** Block removal of a destination or its Passage while any follow-up depends on it. Show the affected date, action and group. Ask the operator to remove the dependent items first. Never delete or reassign those items automatically. Undo restores the previous draft. Review counts one Passage and each follow-up once.

**Implementation boundary.** Reuse the [editor's draft keys](../../src/plans_editor.js) and [planned group IDs](../../src/plans.R). A blank destination can be referenced before it has a label. The current server allows naming an unnamed saved destination on its defining Passage. Renaming an already named, saved group is a separate decision. Preserve the current checks when editing saved work. Keep [planned amounts](../../src/plan_amounts.R) aligned with destination IDs as the UI changes order, then serialize in destination order, including empty slots. No new lineage table is needed for the draft.

**Checks.** Place one Passage from H21 to H22 and H23, then Feed on H22 and Observe on H23. Expect three additions even with an existing observation on H21. Rename H22, leave H23 unnamed and name it again, then try to remove the branch. Verify the original follow-ups, duplicate warnings, sibling quantities, date bounds, review count and Undo. Repeat with a second Passage on a child, a week change and a narrow viewport.

## M36-4 · Fields by action

Use one set of action fields for quick entry and editing a grid item. Keep the action, date and relevant group visible. In the single-item form, offer Observe, Feed and Passage directly, with the other actions under More. Selecting a different action preserves unfinished entries for the current draft. Validate, summarize and save only the active action's fields.

**Shared controls.** Use the day or group from the entry point, with explicit Date open and Unassigned choices. Details contains time for a dated item and notes. Keep the optional plan name one level deeper. Show a short summary when collapsing filled fields. Open a section containing an invalid value or tell the operator how to reach it. In a batch, the name belongs to the plan once.

| Action | Show on selection | Reveal on request or by choice |
| --- | --- | --- |
| Observe | No additional fields | Record the actual reading when performing the work. |
| Feed | No additional fields | Record medium, wash and any observation when performing the work. |
| Passage | Source count above Passage to. Per destination, show label, culture mode, vessel, number and seeding method. | Show the value for the chosen method. Expand Initial treatment on that destination. Offer Add destination. |
| Freeze | Show the source count and **Contents per vial** immediately. Offer cell count or well equivalents with confluence. | Expand **Vials to freeze** only when needed. Show the entered count when collapsed and reopen it when editing a filled item. |
| Thaw | Vials, optional new group label, vessel and number of vessels. | Keep stock selection, vial measurements and actual seeding conditions with the record. |
| Register group | Optional new group label, culture mode, vessel, number and initial seeding method. | Show count per vessel or the [applicable density](m36-seeding.md#register-group). No ratio. |
| Treat | Treatment name and Keep active, off by default. | Enable Keep active only with a name. Clearing the name clears the flag. |
| Split | Vessel count for the first new group. | Keep the current Split planning scope. A rename alone does not fulfill a split. |
| Harvest cells | Vessel count, volume and unit. | Allow either quantity to be omitted. |
| Collect supernatant | Volume and unit. | Expand the optional vessel count. |
| End | Number of vessels to end. | Leave the reason for the actual record. |
| Task | Required title. | A task can be unassigned. Complete it in Plans. |

**Handling incomplete plans.** Keep optional quantities empty until entered. A blank count never means all remaining vessels. Use the actual source unit if known and fall back to vessels. Preserve the existing [field checks](../../src/plan_amounts.R). For Freeze, accept both well fields blank or require both together, including 0% as valid confluence. Save only one vial method. For collection, default to mL, offer μL and save the unit only with a volume. Keep different seeding units separate, including explicit zero for registration. Preserve the original unit through [Copy values](../../src/plan_record_ui.R), [reuse](../../src/history_plan.R) and [print](../../src/plans_paper.js). Keep omitted quantities blank on the worksheet.

**Batch entry (selected).** Keep Observe, Feed, Passage, Treat, Freeze, Task and More in a single row. Only Observe and Feed toggle directly in a cell. Every other action opens its form before adding an item. Done applies the item to the draft. Cancel leaves it unchanged. Treat accepts an optional treatment and Keep active. Task requires a title and may use the Unassigned row.

- Under **More**, group Split, Harvest cells, Collect supernatant and End under **Group actions**. Selecting one sets the action for the next cell. Place Thaw and Register group under **New group**. Either opens its own date and group form directly. Close the menu on selection, outside click or Escape.
- Keep empty cells quiet. Reveal the selected action on hover or keyboard focus and keep a single tap available on touchscreens. Show the branch under its parent in the grid. Keep Review beside Save and show details on demand.

**New groups and follow-ups.** Give Thaw and Register group one planned output each. On choosing a day and confirming the item, show the new group as a row with the starting operation on that day. Apply the same rules to a start created in single-item entry when its plan is opened for further scheduling.

- Permit a blank label and show a temporary name with the operation and date. Check entered names against existing cultures and other planned labels. Use the output ID to retain follow-ups across a label change.
- Allow follow-ups on the start day or later, including a Passage with its own destinations. Block moving the start past a dependent item and explain which date and action conflict. Apply the [removal rule](#m36-3--branches-and-follow-ups) to these starts as well.
- Count the starting operation once. The row itself adds no work and planning creates no actual culture or inventory change.

**Record now.** The [current checks](../../src/plans_ui.R) require an unassigned Thaw or Register group item. Assigning the future group as its source would disable that action in [Plans](../../src/plans.js). Keep the source empty, including when starting from a culture. The [plan writer](../../src/plans.R) currently allows destinations only on Passage. Extend the output handling to support a single planned output on each of these two starts. Keep the existing entry points for registration and thaw quantities. On recording, explicitly confirm the actual group for subsequent work. Never match by label alone. Preserve [existing link rules](../../tests/test_plan_links.R) for saved items without a planned output.

**Ending a source and pending work (selected).** Warn when a planned End or Passage explicitly uses all known vessels and the same source has later work. Name the source, action and date in the warning. Check pending items and the proposed changes together, including when adding or moving the later item. Check by group ID. Exclude successor groups, partial or unknown quantities and same-day items whose order is unknown. Allow Save without canceling or redirecting anything. Keep the separate M36-3 guard on removing a referenced output.

When recording an actual End that closes the group, or a Passage, keep the [Save and Preview](../../src/ui.R) [routing choices](../../src/plan_links.R) for pending items on the affected source. Operators can defer a decision (Needs review), keep or cancel an item, or move it to a successor when available. Multiple successors also allow copying. The default preserves pending work. No advance cancellation is required.

**Checks.** Exercise all twelve actions. Try blank and partial quantities, both vial methods, changing the operation mid-draft, a mixed Passage, zero at registration, a volume without a vessel count and an undated item after entering a time. Check the saved summary for hidden values. Test Thaw followed by Feed and Register group followed by Observe and Passage. Rename a future group, change its date and try removing it with pending items. During implementation, verify Record now, explicit assignment, reopen, reuse, print and transfer separately from the mockup.

## M36-5 · Reuse and date changes

**Shared preview.** Keep Duplicate in Plans and Reuse in Plans in History and Compare. The prototype starts after the operator selects the source items. Its four example tabs are separate entry points in the app. Show the checked items, Day offsets, old group labels, new assignments and new dates together. Let the operator save from this preview or choose **Edit in grid** for further changes. A single independent item can use the single-item form. Cancel preserves the original selection. Only Save creates pending work.

**Day 0.** Default to today or the day chosen on the calendar. Anchor the earliest checked, dated item to that day, regardless of selection order. When the first selection changes, keep the chosen start date and recalculate the other offsets. Use calendar days in the lab time zone. Keep undated items unscheduled. Hide the date picker when the entire selection is undated.

| Entry point | Defaults |
| --- | --- |
| Duplicate | Keep planned quantities, treatments, times and notes. Retain grouping by original plan ID, with Combine into one plan available for mixed selections. |
| History | Retain the [current eligibility and copy rules](../../src/history_plan.R). Include quantities and treatments. Offer times, attached notes and sibling destinations under Options. A standalone Note becomes a Task. |
| Compare | Start from the chosen run with the active reference as the initial target. Apply the same History rules. Show the target once and allow a change. |

**New outputs (A, selected).** The [current writer](../../src/plans.R) creates independent copies of anonymous destinations. A named planned ID can still refer to the original group. Give every copied Thaw, Register group or Passage output its own draft key and a blank editable label, even if the source had a name. Show the old names for reference. Resolve selected follow-ups against the new keys before applying labels. Never change reservations on the original plan.

When copying a recorded start with its follow-ups, keep the explicit assignment made at recording unless the follow-up has since moved. If more than one selected start matches, require review in Edit details before saving.

If only a follow-up is selected, keep a valid existing assignment by ID or offer a target once for that source. If the source is unavailable, show Unassigned. Do not substitute a sibling or the parent. In the selection preview, unchecking a producer excludes it from the copy. This leaves the original intact. Once editing the new draft, apply the [removal guard](#m36-3--branches-and-follow-ups).

**Change date.** Default to **This item only** and start with the current date. Show the old and new dates beside the action and group. Offer **Postpone from here** explicitly. Show the affected count and collapse unchanged items. A move past a planned child's first use should identify the conflict and offer to preview a postponement. Moving a follow-up ahead of its planned start should identify the earliest possible date. Preserve the separate warning for later work on a potentially exhausted source.

Preserve the [postponement rules](../../src/plan_shift.R). Only pending dated items in the same plan can move. A timed start includes that time and later times on the same day. A date-only start includes that whole day. Both include all later pending dates. Add positive whole calendar days, preserving local times. Keep Preview, Back and Confirm shift. Recheck membership, revisions and local time validity at confirmation. Rebuild a stale preview before writing any changes.

**Checks for implementation.** Duplicate a start, a two-way Passage and both follow-ups. Rename one branch, omit the other and try copying only a follow-up. Repeat with Register group and with a selection spanning similarly named plans. Verify [copy and grouping behavior](roadmap.md#m6-planning-acceptance), time and notes defaults, corrected records, undated tasks and the original plan after cancellation. Test both time cutoffs, a date crossing a daylight saving change, conflicts on both sides of a handoff and changes between preview and confirmation.

## M36-6 · Small screens

**Shared layout.** Keep the same actions, fields, defaults and validation at every width. On a phone, let the operator add or move one item without opening the grid. Keep the group or day visible at the top and Cancel, a short summary and Save at the bottom. Scroll the middle of the form when necessary. Keep a warning or blocking error visible beside Save even when its field has scrolled away.

- **From a group**, show Observe, Feed, Passage and More across the screen. Keep the next seven days visible with their saved and draft icons. Tap a day directly, tap the full date for the calendar or select Date open. Selecting another action under More replaces the fourth button's label and retains access to the menu.
- **From Calendar**, show the selected day once. Choose the action and group in either order. Include saved action icons beside the relevant group. Keep Unassigned available. Omit source selection for Thaw and Register group.
- **Passage**, show the source quantity and a single Passage to section. Avoid a second Destination 1 heading until another output exists. Place Add destination and Details on one line. Keep the method and its value together when space permits.
- **Change date**, use the same seven day choices and calendar for a single move. Keep the before and after dates together. Keep Postpone from here an explicit choice with a preview. No gesture is required.
- **Batch**, keep the group column pinned when scrolling dates horizontally. Keep the action row and Review accessible. Preserve the selected cells and horizontal position while editing. Use the same group and date terms as the single-item form.

**Multiple destinations (A, selected).** On a phone, expand only the newly added or selected destination. Show each other destination as a tappable summary with its name, quantity and any seeding or treatment details. Flag an invalid collapsed destination. Selecting it reveals its inputs. Preserve entries and branch links when changing destinations or rotating the screen. Keep the comparison switch out of the app.

**Prototype checks.** In desktop Chrome with a 390 × 664 CSS pixel content area, all twelve initial action forms opened from H21 fit without vertical scrolling. For the same two-destination Passage, A needed 61 additional vertical pixels and B needed 244. Check smaller heights, the date-first path, a long name, an existing item, a warning and several destinations. Test the actual on-screen keyboard and safe area on a phone when the Shiny forms are available. A shortened browser viewport only simulates the available space.

## M36-7 · Implementation plan

Work on `develop`. Use disposable databases throughout. Start from the existing [entry points](../../src/plans.js), [editor](../../src/plans_editor.js) and [transactional writer](../../src/plans.R). Deliver each step with its focused tests and update the relevant Help text as controls change. Keep unfinished operations reachable through the existing editor until their replacements pass. Remove superseded paths when the transition is complete.

### 7a · Quick entry for Observe and Feed

Extract the smallest shared draft needed for a single item, then use it for the group and calendar entry points. Keep an item key separate from its date, group and action. Render saved work from the plan snapshot separately from unsaved additions. Use the lab date from [Shiny](../../src/plans_ui.R). Reuse the existing save request, revision checks and refresh behavior.

**First usable result.** From H21 choose Feed, a day and Save. From a calendar day choose Observe, a group and Save. Each adds one pending item, returns to the original context and leaves actual records untouched. Check duplicate detection, another date, Date open, Unassigned, Details, cancellation and retry after a validation error on desktop and phone.

### 7b · Seeding values in records

Resolve [storage and unit handling](m36-seeding.md) before offering new targets in Plans. Keep the entered method and value in the record, with a shared conversion to per-vessel counts where possible. Cover registration, Passage and Freeze & Passage, including correction, replay and changes to reference area. Update the record forms, Compare, History, exports and MCP together.

**Storage check.** Try existing schema 3 first. Reopen a populated earlier database and restore a backup into a disposable instance. Check how earlier readers handle the new values. If a format change is necessary, decide on versioning and conversion before writing incompatible data. Never replace an existing database to enable the feature.

### 7c · All twelve actions and planned quantities

Extend [plan validation](../../src/plan_amounts.R), [quantity controls](../../src/plans_amounts.js) and [Copy values](../../src/plan_record_ui.R) together. Share one set of action fields between single entry, item editing and the grid. Implement the [phone layout](#m36-6--small-screens) here. Keep draft values when switching actions and submit only the active fields.

**Check.** Reopen and edit each action. Try a mixed Passage with two destinations, a missing conversion factor and a blank dose. Change the order of the actual tabs before applying the plan. Check both print formats, registration with zero and manual values left unspecified in the plan.

### 7d · Planned groups and follow-ups

Extend the current planned group and destination references to Thaw and Register group. Keep the source empty for those starts. Handle their single output separately from Passage tabs in Copy values and in [record linking](../../src/plan_links.R). Enforce output dependencies on the server across saved items and proposed changes. Keep source warnings separate from invalid references and impossible start dates.

**Check.** Start with Thaw or Register group, add a two-way Passage and one follow-up per destination. Save and reopen. Confirm the actual assignment when recording and verify that only the intended pending items move. Repeat without assigning, with an old start that has no output and with a source that still has pending work. Exercise correction and void.

### 7e · Batch grid

Build the selected grid over the same draft. Use stable output keys to place nested rows and carry their quantities. Use cells to locate items, allowing several distinct items in one cell. Keep selection, Undo and Review across week changes. Submit the reviewed additions together through one save.

**Check.** Run the [branch scenario](#m36-3--branches-and-follow-ups) on desktop and phone. Include an existing match, an intentional duplicate, a renamed output, a nested Passage, an undated item and an invalid row. A failed save must leave the whole draft editable and the database unchanged.

### 7f · Reuse and date changes

Route Duplicate, [History](../../src/history_plan.R) and Compare through the [shared preview](#m36-5--reuse-and-date-changes). Map copied outputs before assigning follow-ups, even when selected in reverse order. Preserve source IDs and revisions for the duplication request. Keep single moves local and reuse [Postpone from here](../../src/plan_shift.R) for explicit multi-item changes.

**Check.** Test named and unnamed outputs, follow-ups alone, two plans with the same name, Day 0 changes and canceled previews. Verify time cutoffs, a stale preview and a move that crosses a planned start. Check that neither duplication nor editing the copy changes the original group reservations.

### 7g · Integration and cleanup

Run the [existing planning scenarios](roadmap.md#m6-planning-acceptance) and the new flows against fresh and previously populated databases. Check Calendar, List, filters, Record now, link after recording, Checklist and Worksheet. Verify [Ask Cultr form capture](../../src/ai_form.js) after changing the editor markup, including collapsed fields, inactive actions and the opt-in for notes. Remove redundant controls, styles and tests. Update Help, tooltips, screenshots where affected and the changelog.

Run the R suites with `Rscript --vanilla tests/run.R`. Use [the browser runner](../../tests/m12_acceptance.py) for targeted checks during development and the full local run before release. Repeat the phone checks with the real keyboard when available. Finish with separate bug and simplification reviews. Keep release and publication separate from this work.

## Managing saved plans

### M36-8 · Cancel and restore

Use the Plan menu for all pending items, including undated and filtered-out entries. Show the hidden count. In selection mode cancel only selected pending items. Completed records and earlier cancellations are preserved. Review dependent items separately and require explicit inclusion before making the change. Follow dependencies across plans until no further changes are required.

Show the original group labels in the preview. Schedule history captures each item before the batch and after all changes, even if a different start now supplies an unnamed group's label.

Undo restores only the items canceled by that action. Warn before cancellation and omit Undo if a name conflict or a missing or late start would prevent it. Later, select canceled items to restore them together. Offer a canceled start only when it can cover all affected follow-ups. Check dates even when another start remains. Ask for an explicit choice when multiple starts qualify.

Keep standalone placeholders valid. When all starts for a group are canceled, require a new or restored start or a different group for new follow-ups and copies. Preview and save use the same [batch logic](../../src/plan_batch.R), with exact membership and revision checks. No permanent undo stack or plan status column is needed.

### M36-9 · Names and membership

Create a fixed name from the earliest day and first target group if no name was entered. Count additional distinct groups once each. Use `Date open` for an undated schedule and `Plan` when no group has a label. Append `-2`, `-3` and so on for collisions. Manually named plans can still share a name. IDs always determine membership.

Offer plans with pending work in quick entry, Schedule, Grid Review and Move to plan. A finished or canceled plan remains accessible through its own Add item action. Moving pending items preserves dates, group IDs and assignments. Postponement, printing and duplication use the new membership.

### M36-10a · Finding and changing dates

Match any selected pending condition (Overdue, Needs review or Date open) within the selected plans and groups. Keep Today independent. Change dates opens the existing date control. Postpone from here previews conflicts before confirmation without moving another plan. The operator can adjust the selection across plans or [ask an MCP client to compare options](mcp.md#review-a-schedule-conflict).

Check [batch transactions](../../tests/test_plan_batch.R) and run the [plan-batch](../../tests/plan_batch.mjs) and [plan-restore](../../tests/plan_restore.mjs) browser scenarios. Bulk group reassignment and unlinking a performed record remain deferred.
