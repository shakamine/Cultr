# M45 · Everyday workflows

## M45-1 · Baseline

Baseline at `1c0e1e6` (6.15.0-dev). Local Shiny and Chrome used disposable [demo databases](../../src/demo.R) with four active groups in three lineages. Desktop used a 1440 × 900 viewport and a mouse. Phone used a 390 × 844 viewport and emulated touch. These measurements exclude the software keyboard, browser chrome and physical device behavior.

## Paths from Current cultures

Count each button, slider adjustment, field entry or dropdown choice as one action. Opening a native picker, typing individual characters and scrolling are not counted separately. Use the default date, visible targets and unchanged defaults unless specified. These are repeatable paths, not timings or a study of new users.

| Goal | Desktop | Phone | Path and result |
| --- | ---: | ---: | --- |
| Record Feed | 2 | 2 | Feed → Save feed |
| Record an observation and Feed | 3 | 3 | Feed → slider → Save observation & feed |
| Record an observation due today | 3 | 3 | H13 reading → slider → Save observation. The single matching item completed. |
| Record the same item from Today | 4 | 4 | Today badge → Record → slider → Save. The queue showed zero pending. |
| Record two observations together | 5 | 5 | H11 reading → slider → H13 tab → slider → Save |
| Record a suspension observation | 3 | 3 | C02 reading → one value → Save. The existing volume stayed in place. |
| Preview and save a simple Passage | 5 | 6 | Passage → Next on phone → suggested label → one amount → Preview → Save |
| Preview and save a listed Thaw | 5 | 5 | Inventory → Thaw → suggested label → Preview → Save |
| Open Lineage or Compare | 2 | 2 | Group label → view tab |
| Correct the latest observation | 4 | 5 | H11 → Latest on phone → Edit → change one value → Save. Desktop already showed the row. |
| Schedule Feed for tomorrow | 5 | 5 | Card menu → New plan → Feed → tomorrow → Save |
| Schedule the same item from Calendar | 5 | 5 | Plans → tomorrow's date button → Feed → H11 → Save |
| Reuse three observations | 7 | 7 | H11 → Reuse in Plans → Filter → Observation → Select matches → Preview → Save 3 |

## What changes with the layout

With Group by lineage on, count groups whose Feed action is reachable without scrolling. The same groups have Passage beside Feed.

| View | Desktop | Phone |
| --- | ---: | ---: |
| Grid (default) | 3 of 4 | 3 of 4 |
| Compact grid | 4 of 4 | 4 of 4 |
| List | 4 of 4 | 2 of 4 |

In [Grid](../../src/culture_grid.R), each lineage starts a row. Compact grid placed the two single-group lineages side by side. This observation depends on the group distribution. **M45-2 decision** — keep all three views and the current default. On phone, the reading opens Observe but only the eye icon hints at that action. Desktop also shows the word Observe.

In [History](../../src/history_ui.R), selecting all three matching observations left the first record at y = 898 on phone, below the 844 px viewport. On desktop all three were visible, starting at y = 563. On phone the next preview showed all three dates and Save 3 together. Consider freeing space above the list during selection. Preserve the ability to verify dates before saving.

## Confluence input (included in 6.16.0-dev)

Open a new observation with an unset Confluence value. Tap the slider thumb at its initial midpoint without dragging. Three Chrome touch trials left the value unset and Save disabled. Three mouse trials selected 50%. Touching another position worked. Direct numeric entry remains available.

The emulated center tap sent pointer and touch events without input, change or click. The label forwarded a click that selected 50% by mistake. The [slider binding](../../src/forms.js) now sends an input event for a direct tap on an unset thumb. A native value change, movement beyond tap tolerance or a canceled gesture clears the pending tap.

The [browser check](../../tests/input_validation.mjs) covers the label, midpoint and Clear. In the local demo, three touch and three mouse trials selected 50% after the fix. History showed 50% after saving. A vertical swipe and canceled gesture left the field blank. Physical phone behavior remains to be checked.

## M45-2 · Group details and History proposals

The layout study used H11 with seven records. For reuse, the Observation filter stayed open with all three matches selected. Each cell shows the top of the first record in CSS pixels and the number of fully visible records. Counts exclude partial rows. The alternatives are mockups.

| Layout | Phone history | Phone reuse | Desktop history | Desktop reuse |
| --- | ---: | ---: | ---: | ---: |
| Current | 683 / 2 | 898 / 0 | 439 / 7 | 563 / 3 |
| A · Collapse the group card only during reuse | 683 / 2 | 599 / 2 | 439 / 7 | 424 / 3 |
| B · Shorter summary and compact selection controls | 560 / 3 | 546 / 3 | 388 / 7 | 418 / 3 |
| C · Dedicated selection screen | 683 / 2 | 439 / 3 | 439 / 7 | 338 / 3 |

**M45-2 decision — C, dedicated selection screen.** Keep ordinary group browsing unchanged. When Reuse in Plans starts, focus on selecting records and checking dates. Retain the source identity, target, start date, filters, selection count and access to Preview and Cancel. Hide unrelated record actions, group switching, Lineage and Compare during selection. Use the existing preview for confirmation. Return to the originating context, including its filters and scroll position. Check entry from a related group's history as well as the current group's history.

## M45-2 · Repeated actions

The inventory and group header share the same [record forms](../../src/ui.R). A card targets the group on that card, even if History last showed another group. The header targets the group being viewed. Today supplies the scheduled item or queue. Keeping these entry points lets an operator work from a list, check a history before recording or work through a schedule.

The [card menu](../../src/culture_grid.R) offers eight actions, or nine during ongoing treatment. In the [group header](../../src/history_ui.R), Note and New plan are directly accessible and End treatment sits beside ongoing entries. The six remaining menu actions already have the same relative order. In the H13 demo, all nine card choices fit at both tested viewport sizes. A smaller viewport or longer labels may still require scrolling.

| Candidate | Card menu | Opening Freeze from the card |
| --- | --- | --- |
| A | Keep the current list. | 2 actions |
| B | Put New plan beside the group label. Keep all recording actions in order, with separators before Freeze and End in both menus. | 2 actions |
| C | Keep New plan, Note, Treat and conditional End treatment. More actions opens the group with its menu expanded. | 3 actions |

**M45-2 decision — B, separate planning from recording.** Put the calendar action beside the group label at the top of the card menu. Keep recording actions in their current order and add separators before Freeze and End in both menus. Keep Note and the calendar action directly accessible in the group header. Show End treatment only when relevant and only once per view. Opening Freeze from a card still takes two actions.

## M45-2 · Planning labels

The [group shortcut](../../src/plans_ui.R) and a [calendar day or dated list](../../src/plans_views.js) open the same [quick form](../../src/plans_quick.js). One supplies the group and the other supplies the date. Both say New plan, although an item can join an existing plan. Full editor keeps the draft but changes the title to New schedule. Schedule in the Plans toolbar opens the [full editor](../../src/plans_editor.js) directly. Grid opens a [data entry form](../../src/plans_grid.js), while Calendar and List switch views.

The naming study compared three sets of labels without adding a menu or changing the entry paths.

| Entry | A · Schedule throughout | B · Distinguish quick and full entry | C · Add throughout |
| --- | --- | --- | --- |
| Group shortcut | Schedule | Schedule | Add to Plans |
| Date shortcut in List | Schedule | Schedule | Add item |
| Quick form for H11 | Schedule · H11 | Schedule · H11 | Add item · H11 |
| Plans toolbar and full form | Schedule | Add items | Add items |
| Grid button | Grid | Grid entry | Add in grid |

**M45-2 decision — B, distinguish quick and full entry.** Use Schedule on the group and date shortcuts. Include the selected group or date in the quick form title. Use Add items for the full entry button and new entry form, and Grid entry for the grid button and form. Keep Full editor, the calendar day plus sign and the direct Add item action inside an existing plan. Keep New plan as the destination choice that creates a plan. Preserve the distinction between Reuse in Plans for recorded work and Duplicate or Duplicate visible for scheduled items. Check the toolbar at phone widths and ensure that expanding a quick form keeps its group, date, operation and destination.

## M45-2 · Occasional controls

The study used local demo screens. It measured layouts without collecting usage statistics. The controls changed temporarily in the browser and unrelated labels kept their baseline values.

### Plans grouped by plan

Each [plan heading](../../src/plans_views.js) repeats Add item, Edit when applicable, Print and Duplicate. The overflow menu currently appears for Cancel plan. Compare keeping the actions visible with moving some into that menu. Heights below are CSS pixels for one heading in Chrome. B and C put progress beneath the plan name on phones.

| Layout | 390 px, HEK999 review | 375 px, HEK999 · Weekly review | 1440 px, HEK999 review |
| --- | ---: | ---: | ---: |
| A · Current | 64 | 64 | 34 |
| B · Move Duplicate and Print plan into the menu | 38 | 38 | 32 |
| C · Move only Duplicate into the menu | 38 | 49 | 34 |

**M45-2 decision — B, prioritize adding and editing.** Keep Add item and eligible Edit actions visible. Put Duplicate and Print plan in the existing overflow menu. Each takes one more action. Preserve Duplicate visible when some rows are hidden, and separate Cancel plan at the bottom. Keep eligible actions reachable even when cancellation is unavailable, including completed plans and selection mode. Leave the page and selection print controls in place.

### Other screens

- **Reference data — B.** Use [Options](../../src/plans.js) on both desktop and phone. Remove the desktop inventory shortcut. A single location costs one extra action there and saves no vertical space. Preserve the direct [first-use prompts](../../src/culture_grid.R) for Add cell line and Add vessel, and return to the originating screen.
- **Compare — A.** Moving Opacity, Treat and Feed to Display reduced the phone toolbar from 109 to 83 px. The desktop toolbar stayed on one line. Keep the current controls visible so the [saved event visibility settings](../../src/compare.js) are apparent while reading the chart.
- **Keep contextual controls.** History starts an export with one group. Compare includes the selected comparisons. Keep both entry points, the Lineage visibility controls, active filter indicators and warnings. No feature removal is proposed.

## M45-3 · Scope and implementation plan

The [6.16.0-dev build](../../CHANGELOG.md) on `develop` includes the local Confluence fix. The database schema, backup format, MCP and export contracts, plan membership rules and saved preferences stay unchanged.

### Interaction rules

- Keep the three inventory layouts, the default view and ordinary History. The card menu acts on its card's group ID. The group header acts on the open group. Keep the existing action order and shortcuts for recorded work.
- Reuse in Plans is a focused state of the current History list. Keep the same rows, selection store and server validation. Hide unrelated navigation and record actions while selecting. Keep the source identifiable even when its label matches the target. Retain the target, Plan start, copy options, filters, selected and hidden counts, Show selected, Preview and Cancel.
- Keep the earliest selected date as Day +0 even when filtered out. Cancel in the draft preserves the picks for another attempt. Cancel in selection mode clears that selection. A successful save clears only the corresponding selection. A failed save keeps the draft. Preserve the return path, filters, scroll position and keyboard focus for the relevant history or originating view.
- Use the existing entry forms and plan actions. The new labels apply to entry points and headings. Keep New plan in the destination picker and keep editing, duplication, assignment and print scopes distinct. Decide which menu actions to show from their individual eligibility.

### M45-4 · Implementation sequence

Use a disposable local database for each stage. Extend the [existing checks](checks.md) alongside each change. Verify the affected paths before starting the next stage.

| Stage | Work | Local checks |
| --- | --- | --- |
| M45-4a | Align the [card](../../src/culture_grid.R) and [group](../../src/history_ui.R) menus. Apply the planning labels to the [shortcuts](../../src/plans_ui.R), [quick form](../../src/plans_quick.js), [full editor](../../src/plans_editor.js), [grid](../../src/plans_grid.js) and Plans toolbar. | Check [card actions](../../tests/grid.mjs) with and without ongoing treatment, long labels, keyboard dismissal and a different previously selected group. Verify [group and date entry](../../tests/plan_entry.mjs), Full editor, an existing destination and the one-step grid shortcut. |
| M45-4b | Compact the [plan headings](../../src/plans_views.js). Use the existing menu for duplicate, print and eligible cancellation actions. | Check [filtered and unfiltered copies](../../tests/plans.mjs), [printing](../../tests/plan_print.mjs) by plan, page and selection, and [cancellation](../../tests/plan_batch.mjs). Include pending, completed and canceled plans, selection mode, a long name and the last menu in the list. |
| M45-4c | Use one Options entry for [Reference data](../../src/reference_ui.R) and remove the desktop toolbar relay. Preserve [workspace navigation](../../src/plans.js). | Check first use with an empty database. Test [open, edit and return](../../tests/reference.mjs) from inventory, a group and Plans, including the existing Backup & restore return behavior. |
| M45-4d | Apply the focused layout to [main History](../../src/history.js). Drive it from the existing [selection mode](../../src/history_plan.js). | Repeat the H11 three-observation example at 390 × 844 and 1440 × 900. Aim to see all three rows and reach Preview without scrolling on the phone. Test filtering, hidden picks, ordering, Show selected, Cancel, Preview, save failure and successful save. Check ordinary [History](../../tests/history_browser.mjs) on exit. |
| M45-4e | Apply the same selection rules to related histories and [Compare](../../src/compare_ui.R). Reuse the existing [target and branch review](../../src/history_plan_ui.R). | Run [cross-view reuse checks](../../tests/history_plan_browser.mjs) for the clock and calendar shortcuts, an ended target, identical labels, two references sharing a source, a withdrawn record, a branched Passage and return navigation. Confirm the saved destination IDs and dates. |
| M45-4f | Finish [Help](../../src/help_content.R), tooltips and affected [README](../../README.md) examples. Check the combined workflow before the two independent reviews. | Check both themes and keyboard and touch input. Repeat the short paths below, recheck Confluence and verify that saved records, links and plan counts agree. Review for bugs separately from redundancy and unnecessary complexity. |

### Acceptance checks

Use the baseline counting method. Feed should still take two actions, a due observation three, recording the same item from Today four, and scheduling tomorrow's Feed five from either entry point. Opening Freeze from a card should take two actions. Reusing the three observations should still take seven. Verify Day +0, +2 and +4 in the H11 example. Check phone layouts at 375 and 390 px, and desktop at 1440 px. Treat the mockup heights as comparison points. Keep full labels readable and actions reachable with longer content. Phone emulation does not cover the physical keyboard or browser chrome.

### Local results

The Chrome checks used fresh demo databases. At 390 and 1440 px, Feed and opening Freeze took two actions each, scheduling tomorrow's Feed took five from either entry point, and reusing H11's three observations took seven. On both layouts, recording the due observation at 50% took three actions from the card and four from Today. Each run added two events and five scheduled items. One previously pending item completed.

With the Observation filter open, all three H11 records and the Preview button fit at 375 × 812, 390 × 844 and 1440 × 900. The preview kept Day +0, +2 and +4. The separate [README example](../../README.md) uses the parent culture's own intervals of zero, two and three days.
