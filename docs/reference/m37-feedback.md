# M37 · Feedback and navigation

**6.7.0-dev** · Design decisions and regression checks for feedback, navigation and the compact inventory layout.

Keep the next action available throughout every visual transition. Wait for the server to confirm a write before showing success. A user should be able to tell what changed, find the affected item and continue entering records without dismissing a message.

## M37-7 · Implementation order

| Step | Design | First result to check locally |
| --- | --- | --- |
| 7a | M37-1c · B | One Save request, clear waiting and error states, no false success |
| 7b | M37-1a and 1b · B | A short confirmation on the saved cards and a compact receipt |
| 7c | M37-6 · placement 1, icon set B | List, the existing grid and an optional compact grid |
| 7d | M37-5 · B | Keep the selected group in view across layouts |
| 7e | M37-2 · B | Follow the selected group between inventory, detail and tabs |
| 7f | M37-3 · B | Reveal fields and destinations while preserving the draft |
| 7g | M37-4 · A | Identify changed plans and their destinations |
| 7h | Combined checks | Repeat everyday workflows on desktop and phone widths |

Use the existing [local browser runner](checks.md) with a disposable database. The scenario names below are arguments to `python tests/m12_acceptance.py`. Extend the relevant scenarios alongside the change. Keep production data, LAN access and release operations out of these checks.

### 7a · Save and error states

Start with [quick entry](../../src/quick_entry.js) and the [standard record flow](../../src/ui.R). Preserve Shiny's input submission, form tokens, validation, confirmation and commit checks. Use the existing form and request context to ignore stale replies. Keep the button's size and the form's own disabled rules intact.

- Lock duplicate submissions when a valid request is sent. Show **Saving…** in the same button after 250 ms and **Still saving…** after 3 s. Fast saves should finish with no waiting label.
- A Save can lead to Preview, a warning or a plan-link decision. End the waiting state there. Only a successful commit triggers 7b. Keep explicit approval for assisted drafts.
- Use the existing [error field information](../../src/form_ui.R) to reveal the right group, step or destination and place the message below the field. Keep one readable form-level message for a general failure or an unknown field. Preserve values for correction.
- If the connection drops before confirmation, preserve the open draft and say the result is unknown. Use the existing [recovery path](../../src/recovery.js) to direct the user to History or Plans before retrying. Never automatically resend.

**Check** `quick-entry`, `input-validation`, `validation-messages` and `recovery`. Include rapid repeat clicks, a response over 3 s, a warning followed by Back, a failed save and a lost reply. A new form must never inherit another form's busy label.

### 7b · Saved cards and receipts

Reuse the [saved entries](../../src/saved_notice.R) and [receipt actions](../../src/saved_notice.js). Match the committed event and group IDs to the updated view. A record entered for an earlier day can leave the latest value unchanged. Show the date in the receipt and avoid marking an unchanged reading as new. An ended or filtered group can still have a usable receipt.

- Mark each visible affected card or row once. Draw the check over 250 ms, hold the accent through about 800 ms from the start, then fade it over 650 ms. Clear the effect at 1.5 s. Avoid moving focus or changing the sort order.
- Use a single-line bottom bar that leaves the next action reachable, including above the phone safe area. Offer **Edit** for one record and **Review** for multiple records or destinations. Keep the existing links to the exact records and child groups.
- Allow 6 s for a routine single save and 10 s for a backdated entry, Observe plus Feed, a batch or multiple destinations. Pause while hovered, focused or expanded. Allow dismissal and clear the previous receipt on the next entry or workspace change. Preserve **Last batch**. Keep errors and important warnings independent of success timers.

**Check** `saved-notice`, `quick-entry`, `inventory-lineage`, `plan-links`, `history` and `edits`. Verify backdated observations, all remaining sources of a pooled Passage, multiple children, an ended group and two rapid saves. Open a child from a receipt in Plans. A previous timer must never dismiss the newer receipt.

### 7c · Current cultures layouts

Keep **Group by lineage** enabled and the existing **Grid** layout selected for a fresh browser. Preserve existing preferences. In [the layout selector](../../src/culture_grid.R), use the three mutually exclusive buttons from placement 1 and icon set B, in this order.

| Button | Icon | Behavior |
| --- | --- | --- |
| List | Three horizontal lines | Existing list |
| Grid | Two stacked rows, each divided into cells | Existing grid with a fresh row for each lineage when grouped |
| Compact grid | One frame divided into staggered tiles | Fit adjacent lineages side by side under their own shared headings |

Show the third button only for active cultures with grouping enabled, including while in List. Use accessible names, tooltips, keyboard access and one pressed state. Keep the other controls stable on a narrow screen.

Extend the [browser preferences](../../src/forms.js). Turning grouping off while compact temporarily displays the ordinary grid. Turning it back on restores compact unless the user chose a different view. An explicit choice of Grid while grouped restores the original layout. Use the standard grid if a stored preference is unavailable or invalid.

Reuse the [existing lineage order](../../src/service.R) and section markup. Use CSS grid spans for consecutive sections. Start a new row when the next complete lineage will not fit. Let oversized lineages wrap within their own section. Leave gaps when necessary to preserve reading, keyboard and quick-entry order. Keep pooled origins individually selectable, full labels readable and the existing list, ungrouped view, Ended cultures and Frozen stock intact.

**Check** `grid`, `inventory-lineage` and `quick-entry`. Cover existing saved settings, reload, grouping off and on, List to Compact in one click, single groups, branches, pooled origins, long labels, pagination and a lineage wider than the available columns. Compare group IDs in all layouts under the same filters.

### 7d · Keep the selection in view

Extend the existing inventory scroll handling in [forms.js](../../src/forms.js). Capture the visible selected group's ID and vertical offset before a layout or grouping change. Restore its position within the scrollable list after rendering, allowing for sticky headings and scroll limits. Apply the same rule when clearing an origin filter. Briefly accent the resulting row or card for about 1.3 s.

An explicit sort starts at the top. Typing a search keeps input focus and does not replay the accent. Avoid pulling an off-screen selection back into view, picking a replacement or changing filters when the target is absent. Preserve existing page navigation and the stable order after recording.

**Check** `grid` and `inventory-lineage` with a scrolled list, a visible and an off-screen selection, an absent match and rapid layout changes. A passive refresh should not move the user.

### 7e · Navigation

Use the [existing focus and scroll restoration](../../src/lineage.js) and [workspace switches](../../src/plans.js). Set the destination and focus first. Apply motion only to the content that changes.

- Enter a group from the right and return from the left over 340 ms with 20 px of travel. Highlight the returning selection for 1.1–1.3 s using the same accent as 7d.
- Keep the desktop rail still. Change the detail pane over 280 ms and identify the destination when moving to a parent.
- For History, Lineage and Compare, and for Cultures and Plans, move the active underline over 300 ms and transition the content over 260 ms. Keep the header in place.
- Use a short entrance for record dialogs and close immediately. Preserve existing keyboard focus, Escape behavior and access to Ask Cultr.

**Check** `history`, `lineage`, `compare`, `grid` and `plan-views`. Exercise direct group links, fast tab changes and returns to a scrolled inventory or filtered plan. Keep browser Back and Forward as a separate [deferred task](roadmap.md#browser-back-and-forward-last-priority).

### 7f · Input forms

Use [quick entry](../../src/quick_entry.js) and [form controls](../../src/forms.js) to respond to explicit changes. Expand Time, Feed, Notes and additional options in 280 ms and collapse in 200 ms. Scroll only enough to reveal a clipped field. Preserve the input, expanded sections and scroll position across Preview and Back.

Switch groups immediately during batch entry and restore each draft's expanded state. Accent the selected tab or changed Passage step for about 250 ms. On adding or duplicating a destination, mark the new tab and label field for about 1 s. Keep keyboard Next and Done immediate. Tighten spacing on short screens without reducing touch targets.

**Check** `forms`, `quick-entry`, `suspension-entry`, `passage-counts`, `freeze-passage` and `thaw-counts`. Include a 375 × 667 viewport, a hidden invalid field and a return to a previously filled group.

### 7g · Plans

Keep the [request handlers](../../src/plans.js) and [view rendering](../../src/plans_views.js) responsible for their own data. Reconcile the confirmed change with the matching rendered items, since the reply and refreshed snapshot can arrive in either order. Reuse returned IDs or the validated preview's IDs for a count-only shift. Highlight visible results once for 1.5 s. Avoid moving cards across unrelated items.

- Cover creation, date edits, drag and drop, postponement, completion and Undo. Identify the restored destination after Undo. For a batch, show the affected count and the number of days when applicable.
- Keep the current date range, filters and scroll position. Offer **View** when a destination is outside the current view. Reserve navigation and any necessary filter adjustment for that explicit action. Keep **View plans** when creating an item from Cultures.
- Confirm cancellations with the count. Offer **Undo** only when the existing operation supports it. Keep its revision checks. Allow 6 s for simple success, 10 s for multiple items or View, and 12 s for Undo. Keep errors separate.
- Distinguish selection mode and edited Grid cells from committed items. Preserve existing draft and selection behavior.

**Check** `plan-entry`, `plan-grid`, `plan-views`, `plan-shift`, `plan-batch`, `plan-restore` and `plan-today`. Include filtered and out-of-range results, Date open, a rejected move and Undo after another edit. Verify that View preserves Undo after a move and that a transfer marks only items that changed plans. Complete a task immediately after saving a record in Today and check that the new notice is clickable.

### 7h · Integrated checks

Use a few shared CSS timings and small browser helpers for transient marks and receipt lifetimes. Keep data validation and display decisions in their existing owners. No new UI framework, database migration or MCP change is planned.

- Run the local [checks](checks.md) on desktop and phone widths, in light and dark themes and with reduced motion enabled and disabled. Under reduced motion, show a static mark with the same meaning and skip movement. Keep focus and essential visibility adjustments. Avoid effects on initial load and background refresh.
- Follow one group through compact view, batch save, Review, Edit and return. Record a planned item, return to Plans and verify the link, filters and completion. Verify that a save mark takes precedence over a navigation accent on the same target.
- Repeat the [assisted form checks](../../tests/ai_records.py) with the local fixture. Confirm that applying a draft still requires human review. Verify that notifications stay clear of Ask Cultr and a rejected move can still be dismissed after closing chat. Check phone keyboard and safe-area behavior separately on a device.
- Update Help, the check guide and the development changelog with the implemented behavior. Review correctness and unnecessary complexity separately before release consideration.
