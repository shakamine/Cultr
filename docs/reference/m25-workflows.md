# M25 · Fewer steps from a record to the next plan

This review guides [implementation](roadmap.md#path-to-the-first-public-release). It assumes one person recording completed work, sometimes for several groups after the fact. Keep the same interaction model on desktop and phone. Preserve existing records, corrections and the ability to work without AI.

## Decisions and order

1. **M25-1 and M25-4** are implemented together. They include the conditional **Show voided** control from M25-3. These changes leave the database format intact.
2. **M25-2, M25-5 and M25-7** are implemented together. Use one editor on desktop and phone, with explicit standalone notes and fewer observation fields.
3. **M25-3 and M25-9** are implemented together. Select eligible matches and open a draft directly for a single active target.
4. **M25-6** is deferred. Keep **As planned** as the one quantity transfer action.
5. **M25-8** adds an optional **Test search** action alongside **Test connection**.

### Local checks for M25-1 and M25-4

Local Shiny and Chrome checks used disposable databases. At widths of 1440, 390 and 320 CSS pixels we checked first use, an inventory with only frozen stock and archived groups, and a generated demo. Clearing a search worked with the phone filters collapsed. The archived-only case offered **Show archived** in the empty ended view.

The [routine scenario](../../tests/m12.mjs) covers cancelling and completing setup and the appearance of **Show voided** after a void. The [archive](../../tests/archive.mjs), [lineage](../../tests/inventory_lineage.mjs) and [stock](../../tests/frozen_stock.mjs) scenarios cover navigation and filters. The [planned quantities scenario](../../tests/plan_amounts.mjs) checks the single summary, explicit transfer and multi-item picker.

### Local checks for M25-2, M25-5 and M25-7

With a fresh demo on H11 at 390 × 844 CSS pixels, the form body measured 441 px collapsed, 605 px with **Notes & details** open and 655 px with **Keep as note** visible. The previous expanded form was 751 px. At 320 × 700 the expanded form scrolls vertically. None of these cases required horizontal scrolling at widths of 320, 390 or 1440 px.

The [browser scenario](../../tests/quick_entry.mjs) saves an explicit Note and another group's observation together. The [suspension scenario](../../tests/suspension_entry.mjs) checks incomplete measurements, zero, a prefilled volume and a scheduled observation that remains pending. The [transaction test](../../tests/test_quick_entry.R) covers failure and rollback. The [restore check](../../tests/test_m3.R) corrects a reading with historical metadata, checks the note and actual group size and verifies all tables after restoration. The [plan amounts test](../../tests/test_plan_amounts.R) checks old observation plans in the editor, MCP and Ask Cultr.

### Local checks for M25-3 and M25-9

On H11, starting with **Reuse in Plans** and the Observation filter already open, selecting three readings and opening an editable draft took two actions instead of five. **Select matches (3)** replaced three checkboxes. **Open new schedule** replaced the two-step handoff. Day 0, Day 2 and Day 4 stayed two calendar days apart. With Day 0 set to January 12, 2027, the draft showed January 12, 14 and 16 for the same group. Canceling kept the three checks and the chosen start date. Saving cleared them.

The [History browser test](../../tests/history_browser.mjs) includes 51 matches in a scrollable list. The [schedule test](../../tests/history_plan_browser.mjs) covers selections hidden by filters, reversed order, corrected values, branches and assignment from Compare. Clearing Day 0 before adding a branch keeps the selected copy options. The [record checks](../../tests/test_history_plan.R) cover unavailable IDs and reject direct reuse across branches.

### Local checks for M25-8

The [browser scenario](../../tests/ai_settings.mjs) used a temporary database and a loopback model service. The text-only model passed **Test connection** and failed **Test search**. The tool-capable model completed the lookup in two requests. We checked separate consent, cancellation, fallback and retry at desktop and phone widths. The [acceptance check](../../tests/ai_acceptance.py) verified that tests left the logbook unchanged and stayed out of conversation logs.

When comparing models, **Retry primary** repeats the last test for the selected profile. The [client test](../../tests/test_ai_settings.R) covers malformed requests, incorrect or incomplete replies, cancellation during the second request and a fresh start on the fallback. No live provider was contacted.

## Baseline before M25

The baseline was Cultr 5.7.0 at `034d66e`. Local Chrome sessions used a new database and a separate generated demo at 1440 × 900 and 390 × 844 CSS pixels. These are layout and interaction checks. They do not measure real users' preferences or time saved.

- On an empty database **Register group** returned a notice about missing reference data. On the phone the toolbar showed only that button. **Reference data** was under **Options**.
- On H11, the compact Observe form already fit at both sizes. At phone width the form body grew from 441 to 751 px when opening **More details**, with 700 px visible. Temporarily replacing the three observation fields with a 36 px disclosure reduced the content to 650 px. These numbers exclude the header and footer.
- Entering only a note changed **Save** to **Check H11**. Opening **Feed** on H11 and moving to H13 left H11 ready to save. Checking Feed on H13 changed the count from one to two. Merely visiting H13 did not select it.
- H11 had seven reusable events. Filtering by Observation gave three. Selecting them individually produced Day 0, Day 2 and Day 4 on both screens. **Show voided** was visible with zero voided rows.

## Recommended first changes

### M25-1 · Give an empty inventory a working next action

Use the [inventory and registration checks](../../src/ui.R) to distinguish four states. Reuse the [reference page](../../src/reference_ui.R) and existing forms.

| Situation | Next action |
| --- | --- |
| A cell line or vessel is missing | Offer **Add cell line** or **Add vessel** for the first missing prerequisite, including on phones. After a save, show the next missing step or **Register group**. |
| Both prerequisites exist | Keep **Register group**. Remove the instruction to add more reference data. |
| No active groups, but stock or earlier groups exist | Show a link to the available inventory alongside registration. Never claim the database is empty. |
| A search or lineage filter matched nothing | Surface the existing clear action in the empty result, especially when phone filters are collapsed. Preserve filters until the user clears them. |

Keep unfinished setup out of a new wizard. Recheck after a save or cancellation. Never create reference rows from guesses, start a demo automatically or put a reset action on the inventory page.

### M25-2, M25-5 and M25-7 · Simplify Observe and Feed

Edit one group at a time. Keep the draft strip, direct numeric entry, Prev/Next, date, optional time and a single transactional save. **Notes & details** puts the note and performer first. With only a comment, **Keep as note** opts the group into the batch. Without that choice, **Check** returns to the unfinished draft. A reading or Feed clears the choice. A standalone note never completes an observation or feed, even when started from Plans.

#### Observation details

Retire **Observation scope**, **Vessels observed** and **Value basis** together. The earlier folding experiment was only a baseline. Keep observation dates, readings, notes and links to planned work.

[Plan links](../../src/quick_entry.js) identify the scheduled item without supplying a count. The [comparison point](../../src/compare_ui.R), [correction form](../../src/edit_ui.R), History, MCP inputs and standard export readings omit these fields. Observations use filled circles. The 5.x schema stays in place until the [v6.0.0 upgrade](roadmap.md#observation-simplification). Reads, searches and copies ignore old observation plan counts. Editing a plan or voiding a record can discard the retired values. Existing change history can still contain them. Preserve the actual group size at the time of the observation (`target_quantity`), readings, dates, notes and plan links.

### M25-3 · Make History easier to scan and reuse

- Hide **Show voided** when there are no voided events in the loaded history. Decide this before applying user filters. Keep the existing action when a void exists.
- In [Reuse in Plans](../../src/history_plan.js), offer **Select matches (N)** when a filter leaves at least two eligible results. Count eligible rows across the filtered history, including rows below the fold. Exclude voids and rename-only events. Preserve checked items hidden by a filter and keep **Show selected**.
- Selection changes only the draft. Retain Day 0, quantity, time, notes, branch and group assignment choices. Re-read IDs when opening the schedule. Test the H11 example above, reversed order, hidden selections and a withdrawn event. The three checkbox actions become one. Filtering and review still take place.

### M25-4 · Remove irrelevant controls

Remove **Register group** from **Ended cultures**. Registration always creates an active group. Keep it on **Current cultures** and retain **Archive** in the ended view. Check that switching views preserves searches.

In the [planned quantity control](../../src/plan_record_ui.R), replace a single-option picker with the plan, date and quantity summary. Keep the explicit **As planned** action. Multiple matches still require a choice. Use the existing label disambiguation for similar items.

The [Passage layout](../../src/style.css) already hides tabs for a single destination. Leave that behavior, the total volume field, shortage warnings and the two-step phone layout intact. Keep the plan ID and revision checks even when the picker is hidden. A lone item on another date still needs an explicit choice before linking.

## Decisions and remaining options

| Candidate | Benefit | Cost or failure to avoid | Recommendation |
| --- | --- | --- | --- |
| M25-5 · Note in the batch | Preserve a comment without leaving the other drafts. | A forgotten reading could become a note. An observation plan could be completed incorrectly. | Offer an explicit **Keep as note** only for a note without a reading, Feed or partial measurement. Keep the plan pending. Never convert automatically. Retain direct **Note** entry. |
| M25-6 · Repeat a previous Passage target | Avoid looking up and typing the same target again. | Even an exact match requires deciding whether the previous target applies today. Another button next to **As planned** makes the source easier to confuse. | Deferred. Keep **As planned** as the only shortcut. Do not predict or prefill a previous target. |
| M25-7 · Multiple groups on one sheet | Compare neighboring drafts without moving between panels. | Links, mixed dates, errors and suspension fields can make rows crowded and easier to confuse. | Retain one group at a time on both devices. Do not add a second editor or a global preference. |
| M25-8 · Test search capability | Detect a model that can chat but cannot use tools before sending records. | Another external request can cost money. Some providers handle tools differently. | Offer a separate search test using a synthetic lookup and a fresh code. Send no logbook or chat data. Report text and tool results separately. |

### M25-9 · Go straight from a simple selection to a schedule draft

For one group with an active target, show the target, Day 0 and three **Copy** options (**Quantities**, **Time**, **Notes**) alongside the selection. Only quantities start checked. **Open new schedule** goes straight to the editable calendar. **Change** opens the [assignment dialog](../../src/history_plan_ui.R) to choose another active group, a planned group or Unassigned. A Compare candidate defaults to the active reference.

**Create schedule** retains the assignment step for multiple source groups, a missing active target, splits, pooled or multi-destination passages and combined Freeze & Passage. Both paths re-read the selected IDs and use the same [draft builder](../../src/history_plan.R). Canceling preserves the History selection. Saving the draft creates pending items and clears the selection.

## Deliberate exclusions

- Do not mark Feed, Washed or pending plans complete just because the user moved between groups. Keep the initial Feed shortcut explicit. Make ready drafts easy to identify before Save.
- Do not add a second daily dashboard, saved schedule templates, repeated events or a second search builder. Try the existing Today list, filters, Compare and Day 0 reuse first.
- Keep corrections, void reasons, backup recovery and independent plan assignment available. Do not hide consequential warnings to shorten a flow. Avoid automatic writes, persistent browser drafts and new telemetry for this review.
- Defer AI-assisted writes, browser Back/Forward and other [pending work](roadmap.md#pending-work) unless selected separately. Keep Docker, Ask Cultr and suspension features usable without making them prerequisites.

## M26 acceptance criteria

The [M26 verification record](../verification.md#m26-workflow-checks) compares both builds using fictional records at phone and desktop widths. Check deliberate selections, screen changes, repeated typing and avoidable scrolling. Include a correction after Save. Use existing tests where possible.

1. Start empty, then repeat with one prerequisite missing, a populated but inactive logbook and a search with no matches.
2. Record different observations for two groups, Feed for only one and nothing for a third. Repeat with a suspension entry, an explicitly selected note, a scheduled observation, a changed date, a failed save and cancellation. Check exactly which events and links were saved.
3. Review a previous group and reuse only the filtered events. Confirm the same target IDs and day offsets from History and Compare. Keep notes and times opt-in.
4. Compare a planned operation with one and several candidates. Add and remove a second destination after typing in the first. Confirm actual values and link choices survive.

Prefer a change that removes a repeated decision or a blocked path without introducing a new setting. If it only moves a control or makes an unintended save easier, keep the existing workflow.
