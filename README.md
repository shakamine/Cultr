# Cultr

[Product specification v0.1](docs/reference/specification-v0.1.md) · [Roadmap and acceptance criteria](docs/reference/roadmap.md)

Cultr is a single-operator cell culture log. Register cell lines and vessel types, bring existing groups into the inventory, and record observations, feeds, passages, splits, treatments and individual identification. Manage frozen stock, thaw selected vials, collect samples and retain corrections to completed records. Shiny and Codex use the same R service, SQLite transactions and durable request receipts.

## Local launch

From the checkout, use R 4.6.x with a working CRAN connection for the initial setup. On Linux, source builds may require a C/C++ toolchain and development headers. The lockfile pins all 39 application and setup packages.

```sh
Rscript --vanilla scripts/setup.R
Rscript --vanilla scripts/run.R
```

Open [Cultr locally](http://127.0.0.1:4317/). The first command restores and checks the project library. Run it again after a dependency update. The second starts Shiny and MCP together. Stop the foreground app with Ctrl+C.

Use **Reference data** to register a cell line and vessel. Select **Edit** beside an existing entry to revise its fields, review linked group counts and optionally record the reason. Open the entry again to see **Edit history**. Choose **Register group**, enter its label and quantity, and preview and save. Select the label in **Current cultures** to observe, feed or inspect history. For a representative reading of one dish in a five-dish group, leave the sampled quantity at one.

Choose **Dish**, **Plate** or **Flask** as the vessel's **Culture unit**. For example, use **Plate** for a 96-well plate. **Register group** then asks for **Number of plates**. The quantity counts whole plates. Older groups recorded in individual wells retain their original quantities and units.

**Performed at** defaults to **Date only**, using the lab date when you open the form. Choose **Date and time** to add a local time such as `9:37` or `0937`, or use the arrow to choose a 15-minute interval. **Now** uses the minute when you preview the record. The lab time zone applies even if the browser uses a different zone. During a repeated hour, include the displayed zone abbreviation or select the desired occurrence. The entry timestamp is recorded separately.

| Setting | Default and purpose |
| --- | --- |
| `CULTR_DB` | `file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite")`. Use a private directory on a local persistent disk. |
| `CULTR_LIBRARY` | Isolated library below `.local/library` in the checkout. Set an absolute alternate path for both setup and launch when needed. |
| `CULTR_PORT` | Local loopback port 4317. |
| `CULTR_ORIGINS` | Exact comma-separated browser origins. Defaults to http://127.0.0.1 and http://localhost with the configured port. These origins also define the Host allowlist. |
| `CULTR_TZ` | America/New_York. The IANA time zone controls display and calendar-day boundaries. Calendar dates stay dates. Timed entries use UTC. |

SQLite, its journal files, backups and local configuration stay outside version control. Keep the database off shared or synchronized drives.

Group labels are checked as you type from the third character, including other destination tabs. **Auto** increments a trailing number, preserving leading zeros when possible (`G009` → `G010`), or appends `-1`. With a blank field it uses the previous destination, the source group or the latest registration where available. It skips existing group labels, including ended groups, and names entered in the other destination tabs. **Split → Identify one** also checks physical labels. Preview and commit recheck the selected name.

**Sort by** orders all matching active or ended cultures before pagination. The default shows the newest observation first. After a split or identification, **Last observation** includes the latest earlier reading from the source, marked **From** and the source label. Its original time determines the sort order. A new passage or thaw starts a fresh observation history. Choose oldest first or sort by the longest or shortest time since start. Unknown dates appear last. Ties use the group label and ID.

In **Active cultures**, use the **List view** and **Grid view** icons next to **Sort by**. Switching views keeps your search, sort order, page and selected group. The browser remembers your last layout for this site. The first visit opens the list. Select a card to see its history, or choose **Lineage** on the card. The ring shows the latest confluence reading. **P?** means the passage number is unknown.

Use **More actions → Treat** to add one treatment to History. Each entry has a date, optional time and optional note. Repeating the same name creates a separate entry. To fix a mistake in a previous entry, use **Edit record** on that entry.

The list and grid show the two most recent treatments with local dates and times. A count points to older entries in History. The capsule marks treatment entries and the droplet on the card marks the medium. **Initial treatment** describes the starting conditions and stays separate from dated entries. Split and Identify retain earlier entries. Passage and Additional seeding start a new episode with only the initial treatment explicitly entered for that destination.

**Find a culture** stays highlighted while a filter is active. Use **×** to clear it. In **Passage**, the **Max** beside each harvested quantity shows the available count for that source. Select confluence on the 0–100% slider in 5% steps. **Back to edit** returns from a preview to the same form, including its destination tabs and optional fields. Review the revised preview before saving.

The header shows the current UTC offset of the configured lab time zone, such as `TZ: UTC-5`. Hover over it to see the zone name. Each record uses the offset in effect on its date.

**Options → Cell count format** sets the display in forms, previews, history, schedules and printed checklists. The default is `5.0E5`. Other choices are `500,000`, `5.0 x 10^5` and `500K / 1M`. The compact format uses K for thousands and M for millions. Counts below 1,000 appear as plain numbers. You can type `5K`, `1M` or `1.25M` in any cell count field, regardless of the selected format. Lowercase k and m also work. The browser remembers the preference for this site. Stored numbers and API results keep their numeric values.

**History** opens with the oldest event at the top. Select **Oldest first** to reverse the order. **Source history** opens the parent group. Follow **Earlier source** to go further back. **Back** restores the previous group, page and sort order. **Close** returns directly to the inventory.

**History** shows the performed date, the time when supplied, the operation and its result. Expand a row for full-width tables and entry details. **Scope / quantity** identifies the observation scope and number sampled, or the affected vessels for an operation. **Entry** shows the input channel, named performer when supplied and time of entry.

## Help

Select **?** beside **Options** to open the guide for the current screen. In a form, use its own **?** to jump to the relevant instructions. You can open Help before all required fields are filled in. Select **Back** to return in the same tab with your draft, filters and scroll position intact.

Use the contents on the left to switch chapters. On a narrow screen, tap **Contents** above the article. In **History & corrections**, select **Scope / quantity** or **Entry** to read its definition in the glossary.

Pause over a field, term or action for a short hint. You can also tab to a control with a hint. Press Escape to dismiss the hint. Chart markers in Compare still show record details immediately.

## Plans

Open **Plans** in the header for the full schedule. **Cultures** remains the start page. The selected group's heading shows its passage number, current quantity and vessel name. Its details show the next dated item and a **+ Schedule** shortcut. The number beside Plans counts pending items dated today in the configured lab time zone.

- Select a day in **Calendar** or use **+ Schedule**. Choose an operation or a free-text **Task**. The date defaults to today. Clear it to put the item under **Unscheduled**. Time and plan name are optional. **Add another** keeps multiple items in one plan.
- **Item** starts with Task, Observation, Medium change, Passage and Freeze. Use **Show all 13** for the other operations. A selected operation stays available when you shorten the list again.
- **Calendar** starts with two Monday-to-Sunday weeks. Switch to four weeks, **Agenda** for date order, or **By plan** for progress and plan-level actions. The browser remembers the view and calendar span. Drag a pending item to another day and use **Undo** to reverse the move. The date field also works on touch screens.
- **Completed** starts checked and **Canceled** starts unchecked. Both filters apply to all three views until you reload the page. Hidden items are excluded from selection and duplication. Progress still counts all completed items in the plan.
- Click outside an item or its **Schedule history** to close it. Input and confirmation dialogs stay open when you click outside. In Cultures, click outside **More actions** or press Escape to collapse the menu.
- In **New schedule**, choose **+ Add dates** beside Date. Select any days, including days in other months. Saving creates a separate item per selected day in the same plan. **Duplicate item** copies the current draft row, including its dates, time, group and notes, so you can edit the copy before saving.
- Choose **Select items** for bulk editing and duplication. Select individual items or a date range across plans. For copies, pick the first date and adjust the draft before saving. Copies keep the spacing between dated items, leave undated items unscheduled and start pending. Check **Combine into one plan** to merge the selected copies.
- To move the rest of a plan, open a pending dated item and choose **Postpone from here**. Enter a positive number of calendar days and optionally a reason. **Preview** lists each old and new date. Use **Back** to adjust, **Close** to discard or **Confirm shift** to save. The selected item and later pending dates in that plan move together. A timed item includes other items at that time or later on the same day. A date-only item includes the whole day. Local times stay fixed. Unscheduled, completed and canceled items stay in place.
- Use **Save as template** in **By plan** for the visible items in a plan, or use **Select items** to choose a subset. Give the template a unique name. It keeps tasks, notes, times and intervals. Group references become reusable roles such as Group A and Group B. Check the text of notes and tasks for names you may want to change.
- Open **Templates → Use template**. Set the first date and assign each group once. A proposed destination and its follow-ups share the same assignment. **Review items** opens a draft for individual edits. Saving creates a separate pending schedule with an optional plan name. **Archive** removes a template from the list and leaves existing schedules in place.
- A **planned group** is a placeholder shared by items in Plans. After registering the actual group, choose **Link planned group** on an item to preview and assign the pending items together. An unassigned item can also be linked individually. Matching names alone never assign a group.
- New planned labels are checked against Cultures, saved plans and the current draft. To share a group across items, select it under **New in this plan** or **Planned groups**.
- For **Passage**, use **After passage → + Add destination** to name one or more planned groups. With one destination, **Add another** selects it for the next item. **Record now** fills the proposed labels into the editable record form. In Preview, select the scheduled passage and choose where each planned group's pending items should go. **Keep planned group** defers the decision.
- Expand **Planned quantities** to enter any known amounts. Passage supports separate counts and a ratio or cell count for each destination. Freeze supports a vial count and optional contents per vial. Copies, templates and printed checklists include planned quantities.
- Open **Record now** or start the matching operation in Cultures. Select the schedule item if several match. **As planned** copies the entered quantities into the editable form. Review or change the values before Preview. No reason is required for a difference. Saving the record keeps the original quantities in Plans and uses the actual values for inventory.
- Complete a task with its checkbox. For an operation, choose **Record now** on an eligible item or start in Cultures. Confirm the optional match in Preview when saving. **Link existing record** pairs an item with an unclaimed matching record later. One record completes one scheduled operation.
- When a group branches or ends, Preview lets you keep, move, copy, cancel or defer its remaining scheduled items. **Decide later** leaves them in Plans marked **Needs review**. Open an item to review its group, restore a cancellation or inspect **Schedule history**.

Scheduling is available in Shiny. Schemas 10 through 13 store plans, proposed destinations, templates and planned quantities separately from actual records. Scheduling alone leaves inventory and Lineage unchanged. Back up an existing database before its first launch with this version.

### Print a checklist

Choose **Print** in the Plans header to preview today's pending items in the lab time zone. You can switch to a date range including both endpoints or choose a single plan. In **By plan**, choose **Print** beside a plan to start there. For a custom list, use **Select items → Print selected** across plans and views. Only explicitly selected undated items appear under **Unscheduled** at the end.

**Notes** starts on. Enable **Plan name** or **Completed** as needed. Canceled items never print. Each day starts with its date and weekday. Items with a scheduled time come first, followed by those without a time. The checklist includes groups, proposed passage destinations and a checkbox for each item.

Choose Letter (default) or A4 in portrait orientation, then use the browser's print dialog to print or **Save as PDF**. Printing leaves the schedule, history and actual records unchanged.

## Lineage

Select **Lineage** on an active or ended culture row or in a History heading. The page starts in **Timeline** with the scope set to **Ancestors**. Follow the selected group back through its recorded sources. Ancestor tracks stop at the relevant transfer. **Family** includes other branches and continuing sources.

Use **View** to switch between **Timeline** and **Family tree**. Both keep the selected group, scope, event filters and Back history. The tree reads from parents at the top to their children below. A pooled group connects to each of its sources. Dashed lines mark Split and Identify. Reused names show a short record ID. Scroll within a large tree to see other branches.

Select a timeline row or tree node to focus that group. **Back** returns to the previous selection. **History** opens the selected group's records, using a dialog if the group is outside the current inventory page. Choose **Lineage** there to return to the same group with the same display settings. **Cultures** returns to the inventory and keeps the search and sort order.

In the details below the chart, use **Edit passage** for the selected group's passage number. Choose **Edit record** beside an event to correct it. **Edit linked record** opens the original transfer on the group that recorded it. Preview and save the change to refresh the chart and keep your selection. History shows the audit trail.

Turn on **Observation** or **Medium change** independently to see those events on the groups where they were recorded. Both start off. The timeline groups closely spaced events. A tree node shows the percentage for one observation and a count for multiple events of the same type. Select the group to see individual records with dates in the detail area. The settings affect only Lineage.

## Compare

Choose **Compare** on a culture row, a grid card, in History or in Lineage. The selected group is the reference. Check any active or ended group of the same cell line and clone to add its observations. Search, filter or sort the table without losing selections. Return through **History** or **Lineage** to keep the same reference.

**Closest match** ranks groups using seven recorded fields. Open **Match priority** to change the weights or the default tolerances of ±5 passages and ±50% of the reference initial quantity. The percentage shows the share of available reference points earned. Unknown reference values are skipped. Unknown candidate values and quantities with different units or recording bases earn no points. All candidates remain selectable.

The chart starts in **Elapsed days**. **Calendar** also shows groups with an unknown start. Filled points show measurements and open points show estimates. Split and Identify share earlier observations, while passage starts a new curve. Hover over a point or an event for details. Click to open the original record and use **Edit record** for an audited correction. A correction to a shared observation appears on every affected curve.

Hover over a group in the legend to highlight it. Click to hold or release the highlight. Use **×** to remove one group or **Clear all** to keep just the reference. **Expand chart** keeps the axis and event controls available. The browser saves the axis, Treat and Feed visibility, sorting, weights and tolerances. **Reset to defaults** restores those preferences. Reloading clears selected overlays and temporary filters.

## Export records

Choose **Export** in History or Compare. History starts with the group currently open, including a source group opened from another history. Compare starts with the reference and every selected group, including groups hidden by filters. Use **Add groups** to search active and ended groups. Removing a group in this dialog leaves Compare unchanged.

- **Current episode** includes earlier records inherited through Split and Identify. It stops at registration, thaw or the passage that started the episode.
- **Previous N passages** follows up to the specified number of recorded passages on each source path. Enter a positive whole number. Unknown passage numbers work. Split, Identify and thaw do not use up a passage.
- **All ancestors** follows all source paths, including contributors to a shared suspension and the origin of managed frozen stock.

The export stops each inherited history at the relevant transfer. A later seeding or thaw uses the original collection or freeze as the source cutoff. A source selected directly also contributes its own subsequent history. Shared records appear once, with the applicable selected group IDs in `applies_to`.

Notes and treatment details start on. Correction history, performed by, storage location and linked plans start off. The browser remembers these six choices. Records contain corrected values even when edits are hidden. A disabled field also excludes its corrections. Linked plans include only completed items linked directly to included records, with planned amounts separate from actual amounts.

Choose **JSON** (default) or **Markdown**, then **Preview**. Check the included groups, distinct record count, lab-local dates and event totals. **Download** uses that snapshot. To refresh it, choose **Back** and preview again. Both formats include a field guide, identifiers, units and time zone. Cultr does not send the file to an AI service. Review labels and free text for private information before sharing.

## Passage, split and identify

1. Select the source and choose **Passage**. When the parent passage number is unknown, expand **Passage options** to enter the number for the new groups. The parent stays unchanged. Leaving it empty preserves the unknown value. A known parent number increments automatically. The optional total suspension volume is visible with the counter reading. With **Live** or **Total**, open **Counting details** to save a named preset for the volume taken for counting (µL), dilution multiplier and counter or method. Select a saved preset and press **Apply** to fill the three editable inputs. Use **Pool additional groups** only for a physical pool.
2. Enter one destination group. Select its vessel and enter the number of dishes, plates or flasks. **1:r split ratio** starts at 1:10. **Live cells per dish/plate/flask** starts at `5.0E5`. Each method keeps its own entry while editing that destination. Only the selected method is saved. Use **+ Add destination** for another group and switch tabs to review it. On a phone, **Next: seeding** opens the destination fields and **Collection & count** returns to the source inputs.
3. Choose **More actions → Split → New groups**. Enter the quantity to move. Moving two of four leaves two active under the original group ID and label. Use **+ Add group** to add more destinations. Assigning the full quantity across two or more destinations ends the source. The live balance and preview show the remainder.
4. When you label one dish, plate or flask, choose **More actions → Split → Identify one** and enter the ID written on it. Labeling one dish in a group of five gives you one individually tracked dish and four dishes still in the original group. The labeled dish keeps its original passage and seeding time. Record future individual observations against its label. After **Split** or **Identify**, the new group's History includes earlier records, marked with the source label. It omits transfers to other branches and stops at the last passage or thaw. The original group retains its full history. You can also enter a physical label for a single vessel during registration or seeding.

**Live cells per dish/plate/flask** records the target you enter. With no usable live concentration, the preview shows a warning and you can save the target. A live concentration, or a total concentration with viability, supports a calculation of mL per destination even when the tube volume is unknown. Whole-tube counts require a tube volume. The preview and history round density for display and label target densities. Stored values retain full precision.

When all vessels from a parent group are harvested in one passage, one destination can keep that group's label. **Use source label** below **Group label** fills the current destination with the primary parent's name. The new group and its episode receive new IDs. **Source history** opens the previous generation. A partially harvested parent keeps its label for the active vessels.

A destination's passage summary shows its source, number of vessels and live cells per vessel. The measured suspension total is shown separately when available. Expand the row to see all destinations.

**Record additional seeding** adds destinations to an earlier passage using its original measurement, if supplied. **Thaw** records seeding directly from frozen vials.

## Frozen stock, collection and corrections

- Select an active culture and choose **More actions → Freeze**. Enter source vessels and frozen vials separately. **Contents per vial** accepts an optional cell count or well equivalents together with confluence. The storage location and stock label are optional. Preview warns about an empty label. **Inventory → Frozen stock** shows each unnamed lot as `Unlabeled YYYY-MM-DD` with the local time appended when recorded. Matching display names also include a short unique ID. The inventory shows the contents, original and remaining vial counts and a link to the source culture.
- Use **Thaw** on the stock row. Enter the vials used and the occupied destination units separately. Preview the remaining stock. The new culture starts at the thaw time with the passage recorded at freezing. Enter current destination conditions as needed.
- For vials kept outside Cultr, choose **Inventory → Frozen stock → Thaw external vials**. Enter the cell line and number thawed. Add the vial label, lot or source if known. Enter passage if known, then the destination vessel and quantity. This creates a culture with an external-source thaw event. The managed vial ledger is unchanged.
- **Harvest cells** consumes the selected source vessels. **Collect supernatant** keeps them active. Both accept optional sample labels and volumes in mL (default) or μL. **End or dispose** records the disposition and affected count. The reason is optional. When the last vessel is used, find the group under **Ended cultures**.
- Preview flags missing details such as a reason, observation method, feed medium or collection volume. You can save with those warnings. Conflicting labels, invalid quantities and incompatible lineage still block saving.
- Select **Edit record** in history, including under **Ended cultures**. **Edit linked record** opens the original group's event from a related group. Choose a field, enter the revised value and an optional reason, then preview and save. Each change keeps the previous value, replacement, reason, channel and entry time. Every original event supports notes and performer edits. Other choices depend on the record, including observation method and percentage, feed medium, treatment, counter name, stock contents and location, sample details and end reason. Observation, feed and treatment times can move within the original group membership interval. Observation scope and the links between groups stay fixed.
- Edit the initial or affected vessel quantity, passage inputs and destinations, sampled quantity or frozen and thawed vial counts on the relevant original record. Review the recalculated balances. A correction that leaves a subsequent draw, observation or allocation unsupported is rejected. Correcting a partial split updates the balance left in the original group. A partial split must still leave at least one vessel. When editing a full split, redistribute the entire quantity.
- Use **Edit passage** in the History heading to correct the selected group and its descendants. This works even when the only record shown belongs to a parent. Ancestors, siblings and other sources in a pool keep their numbers. The preview lists affected groups and flags a downstream pool with other sources. A passage adds one generation. A split, individual identification or thaw preserves the generation. A pooled source requires a known number.

## Codex MCP

Add the matching `[mcp_servers.cultr]` entry to the client configuration, or run the command below for local use. Select a single URL per registration. [Local configuration](config/codex.local.example.toml) · [Server configuration](config/codex.server.example.toml)

```sh
codex mcp add cultr --url http://127.0.0.1:4317/mcp
```

Use a calendar date such as `2026-12-10` for `occurred_at` or `replacement_at`. To specify a time, include the UTC offset, for example `2026-12-10T09:37-05:00` or `2026-12-10T14:37Z`. The same time format applies to `started_at` and `counted_at`. New inputs with seconds are truncated to minutes. Existing timestamps are preserved. Events in the same minute use entry order.

Use `get_reference_data`, `list_cultures` and `get_culture_history` to read. `preview_operation` accepts one `operation`. The operation kinds are `register_cell_line`, `register_vessel`, `edit_cell_line`, `edit_vessel`, `register_group`, `observe`, `feed`, `passage`, `seed_more`, `split_group`, `treat`, `identify`, `freeze`, `thaw`, `harvest_cells`, `harvest_supernatant`, `end` and `correct`. Read frozen stock IDs and balances through `get_reference_data`. Pass `status="ended"` to `list_cultures` for the archive. Check the returned changes. Call `commit_operation` with the returned draft ID and a new request ID. After a lost response, call `get_operation_result` or resend the same draft and request ID. For a managed thaw, pass `stock_id`. For an external thaw, pass `external_source` and `cell_line_id`, plus `passage` if known. Both use `vials` for vials consumed and `quantity` for destination vessels. The built-in tool schemas describe all arguments. One example preview follows.

```json
{"operation":{"kind":"register_vessel","name":"Example dish","unit":"dish"}}
```

Preview and commit provide confirmation of intent. A trusted client can perform both. Every device or local process that can reach the trusted endpoint can read and write. Run this single-user deployment on the trusted lab intranet. The app validates Host and supplied Origin, limits request sizes and result pages, and publishes only the seven documented tools.

### Review records through MCP

Use `list_cultures` to find group IDs. The default is `active`. Use `status="all"` to include ended groups. Combine the existing substring search with exact `cell_line` and `clone` filters, `passage_min` and `passage_max`, and `started_from` and `started_to` in the lab time zone. Either bound can stand alone. The bounds are inclusive and use the current corrected passage. A range excludes groups missing that value. For example, these arguments search both active and ended groups.

```json
{"status":"all","cell_line":"Example","passage_min":3,"passage_max":8,"started_from":"2026-01-01"}
```

Pass up to 100 returned IDs to `get_review_snapshot` in `group_ids`. The default scope is `current`. Choose `previous` with a positive whole number of `passages`, or `ancestors` for all source paths. The scopes and data match [file export](#export-records). Substitute actual group IDs in the example below.

```json
{
  "group_ids": ["0123456789abcdef0123456789abcdef"],
  "scope": "previous",
  "passages": 2,
  "fields": {"notes": false, "plans": true},
  "summary_only": true
}
```

The summary lists groups, distinct record count, date range and event counts. Set `summary_only` to false or omit it to fetch records. The client may request any combination of `notes` and `treatment` (on by default), and `corrections`, `operator`, `storage` and `plans` (off by default). Browser preferences apply only to file exports. This tool reads data without creating drafts. The same MCP connection still permits preview and commit.

1. Request a first page directly or pass the summary's `snapshot_id` to check that its selection is still current. The first page includes the field guide, groups and lineage links. The default `limit` is 25 records and the maximum is 100.
2. While `has_more` is true, repeat the selection and `snapshot_id` with `offset` set to the returned `next_offset`. Append each page's `records` in order.
3. On `CONFLICT`, discard earlier pages and restart without `offset` or `snapshot_id`. Each request rereads the selection. An unrelated edit can leave the ID unchanged.

## Shiny Server deployment

Open [Cultr on a private network](http://shiny.example.org:3838/users/example/cultr/). Codex uses `http://shiny.example.org:3838/users/example/cultr/mcp`. The shared Shiny Server serves the app from `~/ShinyApps/cultr/` under its existing user-directory route. Anyone with network access to the endpoint can read and write. Keep port 3838 within the trusted lab network.

For a local update, finish pending edits, take an online backup and stop the foreground worker. Check out the release, run `Rscript --vanilla scripts/setup.R`, then start `scripts/run.R` against the same DB. Check the inventory and a known history entry after startup.

For a shared-server update, finish pending operator edits and retain the current release ID. From the Mac, check out the desired revision and run:

```sh
ssh my-server 'readlink -f ~/ShinyApps/cultr'
git rev-parse HEAD
bash scripts/deploy.sh my-server live
ssh my-server 'basename "$(readlink -f ~/ShinyApps/cultr)"'
python3 tests/server_acceptance.py my-server --live-read-only
```

Compare the published directory basename with the intended Git commit. The installer restores the pinned library, takes an online backup, rehearses migrations against a copy, checks the old rows and publishes an app-specific startup profile and release via an atomic symlink switch. The existing database remains at `~/.local/share/cultr/live/data/cultures.sqlite`. The shared server manages workers on demand. Refresh just Cultr with `ssh my-server touch ShinyApps/cultr/restart.txt`. The isolated acceptance instance retains its own DB and loopback port. [Deployment decision](docs/adr/0001-shiny-mcp.md)

## Back up and restore in Shiny

Open **Options → Backup & restore** to see the last successful backup, the next eligible time, storage use and backup history. Only Shiny users can manage backups. MCP requests never trigger a backup or change the schedule.

- **Automatic backup** starts enabled. Cultr saves the first backup when you open the app with saved data. It then checks on each visit and saves at most one copy if data changed and at least 7 days have elapsed since the last successful backup of any type. Changes saved through MCP count. Choose days or weeks and how many automatic copies to keep, then select **Save settings**. The default is 10. Cultr removes older automatic copies only after verifying a new one.
- **Back up now** saves a manual copy with an optional note. Manual and **Before restore** copies remain until you delete them.
- If a backup fails, you can keep entering records. **Options** shows a warning until a backup succeeds. Open the backup page to see the problem and select **Retry now**, or let Cultr retry an automatic backup on the next eligible visit.

The app stores standalone SQLite files and a separate `catalog.db` beside the database in `<database path>.backups/`. Use **Download** to keep a copy on another device. A backup contains the entire database, including fields you may omit from record exports. Keep the files private. Restoring a backup preserves the local backup settings and history.

To roll back, choose **Restore** in the history or **Restore from file** for a Cultr `.sqlite` file up to 128 MiB. Check the **Current** and **Restore target** counts and latest record times. Finish pending work in every tab before confirming. If the data has changed since the comparison, review a fresh preview.

**Restore database** first saves and verifies a **Before restore** backup. If verification or replacement fails, the current data stays in place. After success, reload any other open tabs and create fresh previews for pending operations, including MCP requests. To undo the restore, select its **Before restore** copy in the history and restore it.

## Back up and restore to a separate database

From the checkout on the host holding the DB, use Python 3 and an existing private backup directory on local disk. Set `CULTR_DB` to the actual source file. The server example below is for the shared deployment. For local use, substitute the file selected by `scripts/run.R`.

```sh
export CULTR_DB="$HOME/.local/share/cultr/live/data/cultures.sqlite"
backup_dir="$HOME/.local/share/cultr/live/backups"
mkdir -p -m 700 "$backup_dir"
snapshot="$backup_dir/manual-$(date -u +%Y%m%dT%H%M%SZ).sqlite"
python3 scripts/copy-db.py backup "$CULTR_DB" "$snapshot"
restore_dir=$(mktemp -d)
python3 scripts/copy-db.py restore "$snapshot" "$restore_dir/restored.sqlite"
```

Take a baseline after first setup and repeat the backup command in routine use. Each deployment also takes a pre-update online backup and rehearses migration against a copy. The copy utility includes committed WAL changes, verifies SQLite integrity and foreign keys, and requires a new destination for either operation. A restore can be exercised by starting a separate local worker with `CULTR_DB` set to the restored file and a free `CULTR_PORT`. The app applies any pending migrations on first open. Retain the original backup for repeat restores.

### Return a recovered DB to service

Choose the snapshot by its backup time and the last expected operation receipt. Writes after that time require reconciliation. For local recovery, stop the worker, restore into a new file, then run `CULTR_DB="$restore_dir/restored.sqlite" Rscript --vanilla scripts/run.R` at the usual port. Verify inventory, history and a known request ID before resuming entry.

For the shared server, the live wrapper expects `~/.local/share/cultr/live/data/cultures.sqlite`. Use a maintenance window. Close Cultr tabs, pause MCP writers and hold the same deployment lock as the installer. In one Bash session on my-server, prepare the recovery beside the live data on the same filesystem. Set `snapshot` to the selected backup's absolute path.

```bash
set -eu
umask 077
root="$HOME/.local/share/cultr"
state="$root/live"
public="$HOME/ShinyApps/cultr"
exec 9>"$root/install.lock"
flock -n 9
site=$(readlink -f "$public")
test -L "$public"
test "$(dirname "$site")" = "$state/sites"
release=$(dirname "$(readlink -f "$site/src")")
work=$(mktemp -d "$state/recovery-XXXXXXXX")
mkdir "$work/recovered"
python3 "$release/scripts/copy-db.py" restore "${snapshot:?Select a backup}" "$work/recovered/cultures.sqlite"
CULTR_LIBRARY=$(Rscript --vanilla -e 'source(path.expand("~/ShinyApps/cultr/.Rprofile")); cat(.libPaths()[1])')
(cd "$release" && CULTR_LIBRARY="$CULTR_LIBRARY" Rscript --vanilla scripts/check-upgrade.R "$work/recovered/cultures.sqlite")
mv -T "$public" "$work/published-link"
```

Allow existing Cultr sessions to drain after withdrawing the route. In the same shell, run the following check. Repeat it if handles are listed. Investigate any inspection errors before proceeding.

```bash
command -v lsof
rc=0
lsof -nP +D "$state/data" >"$work/open-handles" 2>"$work/inspection-errors" || rc=$?
cat "$work/open-handles" "$work/inspection-errors"
```

Proceed when `rc` is 1 (no matches) and both files are empty. Keep the entire old directory together, including SQLite journals. In the same session:

```bash
test "$rc" -eq 1
test ! -s "$work/open-handles"
test ! -s "$work/inspection-errors"
mv -T "$state/data" "$work/before-recovery"
mv -T "$work/recovered" "$state/data"
touch "$site/restart.txt"
mv -T "$work/published-link" "$public"
```

From the Mac, run `python3 tests/server_acceptance.py my-server --live-read-only`. Confirm the expected culture and vial balances, one history chain and a known receipt via `get_operation_result`. Release the lock with `flock -u 9` on the server and resume entry. Retain the backup and the pre-recovery directory until reconciliation is complete. If the switch is interrupted, inspect the three directory locations before continuing. To revert a failed check, withdraw the Cultr link again if published, drain its workers, move the replacement data aside, return the retained directory to `$state/data` and republish the saved link. For a release rollback across a schema change, pair the earlier release with its matching pre-update backup.

## M4 verification and remaining limits

| Check | macOS local worker | Shared Shiny Server on my-server |
| --- | --- | --- |
| Concurrent tabs | Two Chrome tabs previewed changes at the same revision. One save succeeded. The other received a stale-preview error, saw the winning edit and saved a fresh preview. | Same result on the port 3838 user-directory route. MCP history contained exactly one winning feed and one subsequent reconciled feed. |
| MCP retry | Two independent Codex clients sent the same freeze draft and request ID. Both obtained the same receipt. One stock was created, and a different payload with the same key returned `CONFLICT`. | Same result. The same request ID and draft still returned the original receipt after restoring and reopening the DB. |
| Point-in-time recovery | A running worker was backed up, a marker was committed afterwards and a fresh worker opened the recovered DB at the same URL. The saved inventory, thaw provenance, history and receipt matched. The later marker was absent. | A temporary sibling of the live app used its deployed release and R library with separate synthetic data. Its route was withdrawn, workers drained, its data directory switched to the restored copy and the same URL republished. Chrome and Codex reopened it. |
| Access boundary | Loopback accepted Chrome and Codex. The worker port refused a connection addressed to the Mac's own LAN IPv4 address. Invalid Host and Origin requests were rejected. | The lab Mac reached the production URL. The shared IPv4 listener bound to all interfaces on port 3838. Production returned HTTP 403 for both an untrusted Host and an untrusted Origin. |

**Network scope.** A24 covers rejection of invalid Host and Origin headers. Network operations manages and verifies network isolation, including LAN, VPN and external reachability.

**Recovery scope.** Production received read-only client checks. The shared-server recovery switched a synthetic database. Replacing live records, recovery after host reboot or disk loss, and restoring from off-host media remain untested. After an uncertain write, retain its draft and request ID, look up the result, and retry that same pair if necessary. On a stale preview, reload the affected record and review a fresh preview before saving.

Repeat the M4 drills from the checkout. The shared drill creates and withdraws a unique synthetic app below the same user-directory route. Its files are removed after its workers exit.

```sh
python3 tests/operational_acceptance.py
python3 tests/operational_acceptance.py --shared-server my-server
python3 tests/server_acceptance.py my-server --live-read-only
```

## Reproduce the checks

Run from the project directory. Unit and service tests use the R packages from setup. The two Compare unit tests need only Node.js.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); options(warnPartialMatchDollar=TRUE); for (f in list.files("tests", "^test_.*[.]R$", full.names=TRUE)) source(f, local=new.env(parent=globalenv()))'
node tests/compare_match.mjs
node tests/compare_chart.mjs
```

### Browser acceptance

The Python 3 scripts drive the Codex CLI and launch Playwright with Node.js 20+ and an installed Google Chrome. For a custom Chrome installation, set `CULTR_CHROME` to the full executable path. Install the test dependencies with pnpm after checkout and whenever the lockfile changes. Running the app itself requires only the R setup.

```sh
pnpm --dir tests install --frozen-lockfile
python3 tests/probe.py
python3 tests/acceptance.py
python3 tests/branch_acceptance.py
python3 tests/lifecycle_acceptance.py
python3 tests/forms_acceptance.py
python3 tests/review_acceptance.py
python3 tests/backup_acceptance.py
python3 tests/operational_acceptance.py
```

The local `forms_acceptance.py` suite checks immediate previews after label reuse or automatic naming. It also exercises Compare on a narrow screen, including a correction to a shared chart point and a round trip through History.

The Help scenario checks chapter navigation, glossary links, tooltip timing, keyboard dismissal and returning to unfinished Passage and New schedule forms.

To debug a failure, set `CULTR_TRACES` to a local directory such as `.local/traces` before running the Python script. Open a saved trace with `pnpm --dir tests exec playwright show-trace ../.local/traces/forms.zip`, substituting the failing scenario name. The read-only inventory check skips tracing. Set `CULTR_SCREENSHOTS` separately to save layout screenshots and print PDFs. Use these options with disposable data because the files can include page contents and requests.

To repeat the form checks on my-server, run `python3 tests/forms_acceptance.py --shared-server my-server` after deployment. It uses the deployed code with a separate temporary database on the shared Shiny Server. The runner removes the test route after its clients disconnect.

The local acceptance runner allocates a private temporary DB, starts and stops two R workers, drives the real Codex client and opens an isolated headless browser. It checks that a live Shiny page reflects MCP commits and that a reopened browser renders the recovered records. The JSON fixture contains synthetic data only.

For server acceptance, deploy `acceptance` in place of `live`. Run `python3 tests/server_acceptance.py my-server` to open a temporary SSH forward, run both clients, observe the old R worker exit via its systemd cgroup, and reconnect with Codex before opening Chrome. For manual phases, forward port 43839 on both ends. Use a fresh acceptance DB for the seed phase. The acceptance service has a 12-second worker idle timeout. On repeated runs, stop that service and archive its dedicated data directory before redeployment.

```sh
python3 tests/acceptance.py --test-url http://127.0.0.1:43839/acceptance/ --phase seed
# Allow the worker to exit after the last browser disconnects.
python3 tests/acceptance.py --test-url http://127.0.0.1:43839/acceptance/ --phase verify
ssh my-server systemctl --user stop cultr-acceptance
```

[Schema and assumptions](docs/data_dictionary.md) · [Executed tests and verification boundaries](docs/verification.md)
