# M46 · Plans selection and printing

## M46-5 · Agreed scope

Target 6.17.0-dev on `develop`. Keep the current Plans snapshot, item IDs, validation and confirmation flows. These changes need no schema migration, MCP changes or new saved preferences.

In Current cultures, Grid and Compact grid share a header that spans the cards in each lineage. Grid starts each lineage on a new row. Compact grid can place several lineages side by side. List and ungrouped views keep their existing layout.

### M46-1 · Select items

Use the existing selection of item IDs. Derive each checkbox from the items in its scope. A click on an empty or partially checked box selects the whole scope. A click on a checked box clears only that scope. Disable or omit empty scopes. Show these controls only while selecting.

| Control | Scope |
| --- | --- |
| Calendar · Select 2 weeks / Select 4 weeks | Filtered, dated items in the displayed period. Exclude the separate Date open and outside-period sections. |
| Calendar · day | Replace the day’s schedule shortcut with a checkbox for that day. Restore the shortcut on exit. |
| Calendar · Date open | All filtered undated items, independently of the week selection. |
| List · Select all | All filtered list rows, including Date open and visible overdue work. Exclude collapsed past items. |
| List · section | Only the rows under that Date, Plan or Culture heading. If Past and Overdue show the same date, each checkbox controls its own section. |
| Date range | Expand on demand. Add matching items between the chosen dates, including both endpoints, even beyond the calendar period. Keep the existing date validation. |

- Changing weeks preserves earlier picks. Show the total and, when applicable, the number of selected **dated** items outside the calendar period, for example `12 selected · 2 outside dates`. Date open has its own visible section.
- Apply the existing Plan, group, attention and status filters before selecting. Keep the existing removal of picks that no longer pass those filters or disappear from the snapshot. In List, collapsing Past items removes those picks. Clear and Done selecting still clear all picks.
- Selecting a heading never runs a plan action. Keep the existing eligibility rules for editing, copying, changing dates, moving, canceling, restoring and printing. A selected subset of a plan stays a subset. Keep Today independent.

### M46-2 · Entry points

Keep **Grid entry** and **Add items** side by side with equal primary emphasis. Use a grid with a plus sign for Grid entry. Keep the existing names, order and direct paths to the two editors. Preserve keyboard access and readable labels on narrow screens.

### M46-3 · Print order

Apply the existing print scope and filters before arranging items. Today, Date range and One plan still use dated items. Only Selected items can include Date open, which prints last. Exclude canceled items. Include completed items only when requested in the preview.

| Preview control | Default | Choices |
| --- | --- | --- |
| Group within day | None | None, Operation, Culture, Plan |
| Sort by | Time | Time, Operation, Culture, Plan, excluding the current grouping key |

Keep dates ascending and use the same ordering in Checklist and Worksheet. Sort sections by display name. Sort tasks within each section by the chosen key, then by time, keeping untimed tasks last for a time comparison. Preserve the original order for ties. If grouping makes the current sort unavailable, fall back to Time. Keep valid choices when the format or paper size changes.

Use operation kind, Plan ID or the existing List culture identity for membership. Keep actual groups, planned groups and Unassigned distinct. Reuse the existing naming rules for unnamed and duplicate labels. A Passage belongs to its source and keeps all destinations in their original order. A sort changes only the preview and its printed copy.

### M46-4 · Headings and page breaks

Use design B. Keep the date and its total in the day bar. When grouping is enabled, add a small heading with a thin rule and the section count. Keep the ungrouped layout as the default. Use the same automatic breaks for both formats with no extra setting.

1. Measure headings and tasks at the actual paper width, including wrapping and spacing. Keep each heading with at least one task.
2. At the start of a group with several tasks, if only one fits in the remaining space, move the heading and first two tasks together when they fit on a fresh page. If two or more fit here, use the available space. A one-task group can use the last available slot.
3. If even a fresh page cannot hold the pair, keep the first task with its heading and proceed. Avoid blank pages. Repeat the date after a break. Repeat the group heading with `(continued)` only when a group actually spans pages.
4. Keep individual work blocks together when possible. Preserve the existing handling of oversized Passage branches, including the source and intact destinations. Count each item once, regardless of the number of printed parts.

**Example.** Baseline has two items and Pilot has three on the same day. If only the first Pilot item would fit, start Pilot on the next sheet. If two fit, print them and put the third under the repeated date and Pilot (continued). Both layouts have five tasks.

## M46-6 · Implementation sequence

Use the [local browser runner](checks.md#browser-checks) with disposable databases. Extend the existing scenarios alongside each change and verify each stage before continuing.

| Stage | Work | Local acceptance checks |
| --- | --- | --- |
| M46-6a | In [Plans views](../../src/plans_views.js), share selection updates and checkbox states. Add the calendar period, individual days, Date open, the outside count and the collapsible range. | Run `plan-views` and `plans`. Update existing range checks to open the controls. Cover two and four weeks, partial picks, changing weeks, filters, empty days, inclusive ranges and returning to Schedule. |
| M46-6b | Reuse the same controls for List and its existing Date, Plan and Culture sections. Keep heading menus separate and restore focus after redraws. | Run `plan-views`, `plan-batch`, `plan-restore` and `plan-today`. Check Past and Overdue on the same day, duplicate names, mixed statuses, filtered plans and selection across views. Verify affected IDs before and after a batch action. |
| M46-6c | Update [toolbar styling](../../src/plans_views.css) and the Grid entry icon. Check the combined controls at phone and desktop widths. | Run `plan-grid` and `plan-entry`. Confirm both buttons open the right editor in one action, including while selecting. Check focus, wrapping and touch targets at 320, 390 and 1440 px in both themes. |
| M46-6d | Arrange the [print preview](../../src/plans_print.js) after scope filtering. Share Plan and Culture identities with List where needed. Keep [task rendering](../../src/plans_paper.js) independent of the sort order. | Run `plan-print`, `plan-views` and `plan-amounts`. Check default order, every allowed pair of settings, a conflicting sort, duplicate names, open dates and mixed statuses. Verify identical eligible IDs across formats. |
| M46-6e | Add [subheadings](../../src/plans_print.css) and the two-task rule to the existing paginator. Keep one source for preview and printed pages. | Extend [plan-print](../../tests/plan_print.mjs) with the Baseline and Pilot boundaries, long names, a tall first pair and a large Passage. Check both formats on Letter and A4. Compare preview and PDF page counts, heading placement, overflow, task counts and destination order. |
| M46-6f | Update [Help](../../src/help_content.R), tooltips, the [print specification](specification-v0.1.md), the [changelog](../../CHANGELOG.md) and relevant developer checks. Verify selection through printing and return to Plans. | Run `help`, `recovery` and the affected scenarios together, including `grid`, `inventory-lineage` and `saved-notice`. Check that printing preserves records, task statuses and selection. Review bugs and unnecessary complexity independently across M46. |

## README examples

The [desktop and phone demos](../../README.md#highlights) use fictional records. In the gallery, the first planned observation (Day +0) is one day after passage. Compare and Ask Cultr count from passage, so the final two readings are on days 3 and 4. Grid entry shows the next eight tasks across the same two groups. Check the [gallery and full images](checks.md#readme-screenshots) together.
