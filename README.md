# Cultr

Cultr is a cell culture log for a small lab. Track groups and frozen stock, review past records and use them to plan upcoming work. Cultr runs in a browser, with R and Shiny serving the app and SQLite storing the records. Keep it on a private computer or trusted lab network.

[Install and run](#local-launch) · [Try the demo](#local-display-demo) · [First use](#first-use) · [Plans](#plans) · [Backups](#back-up-and-restore-in-shiny) · [Update](#update-a-local-installation)

[Product specification](docs/reference/specification-v0.1.md) · [Roadmap](docs/reference/roadmap.md) · [Codex MCP](#codex-mcp) · [Shiny Server](#shiny-server-deployment)

## Local launch

### What you need

- [Git](https://git-scm.com/downloads) and a GitHub account with access to this private repository.
- [R 4.6.x](https://cran.r-project.org/) and an internet connection to CRAN for the first setup. The R installer includes `Rscript`. You can use Cultr without RStudio, Codex or a separate database server.
- A current desktop browser. Use the following versions or newer.

| Browser | Minimum recommended version |
| --- | --- |
| Mozilla Firefox | 121 |
| Google Chrome | 117 |
| Microsoft Edge | 117 |
| Safari on macOS | 17.4 |

These versions are based on browser support for [grouping schedule items](https://caniuse.com/mdn-javascript_builtins_map_groupby) and [finding invalid fields in forms](https://caniuse.com/css-has). The [automated browser checks](#current-browser-checks) run in Google Chrome. The minimum versions have not been tested individually.

### 1. Download Cultr

Open **PowerShell** on Windows or **Terminal** on macOS or Linux. Start in the folder where you want to keep the project. If prompted, [sign in to GitHub](https://docs.github.com/en/get-started/git-basics/caching-your-github-credentials-in-git) with the account that has access to Cultr.

```sh
git clone https://github.com/shakamine/Cultr.git
cd Cultr
Rscript --version
```

The last command should print an R version starting with `4.6`. Keep this terminal open for the next steps.

<details>
<summary>My terminal cannot find Rscript</summary>

Open the R console and run `R.home("bin")` to find the folder containing `Rscript`. Add that folder to your user `PATH`, reopen the terminal and return to the `Cultr` folder.

On Windows, you can also set the path for just the current PowerShell window. Replace the example folder with the one R printed.

```powershell
$env:Path = "C:\Program Files\R\R-4.6.2\bin;$env:Path"
Rscript --version
```

</details>

### 2. Install the R packages

Run the setup once from the `Cultr` folder, where you can see `app.R` and `renv.lock`.

```sh
Rscript --vanilla scripts/setup.R
```

Wait for **Cultr library is ready**. The [setup script](scripts/setup.R) installs `renv` if needed, restores the packages under `.local/library` and checks each version against [renv.lock](renv.lock). You do not need to install packages individually. On Linux, building packages from source may require a C/C++ compiler and development headers.

The app directly uses `shiny` and `htmltools` for the interface, `DBI` and `RSQLite` for storage, and `jsonlite` and `digest` for data exchange and hashing. The lockfile lists all dependencies and exact versions.

### 3. Start the app

To explore fictional records first, skip to the [demo](#local-display-demo).

**Upgrading from before the database reset?** This release only opens databases and restores backups in the [current format](src/schema.sql). If you have an older database or its `.backups` directory, set `CULTR_DB` to a new file path with no associated backups before starting the app. Keep the old files separately.

For your own records, run the following command from the `Cultr` folder each time you want to start the app.

```sh
Rscript --vanilla scripts/run.R
```

When the terminal shows **Listening on**, open [http://127.0.0.1:4317/](http://127.0.0.1:4317/). Keep the terminal open while you work. Press **Ctrl+C** in that terminal to stop the app. Closing a browser tab leaves the app running.

Cultr creates a database in your [user data folder](#configuration) on first launch and reopens it on subsequent launches. The [Codex MCP](#codex-mcp) endpoint starts with Shiny and shares the same records. Connecting a client is optional.

### Local display demo

After setup, stop any local Cultr app on port 4317. Open a new terminal in the `Cultr` folder and run this command **once**.

```sh
Rscript --vanilla scripts/demo.R
```

This creates `.local/demo.sqlite` with six active groups, shared history, frozen stock and a schedule relative to today. The generator refuses to overwrite existing files. You can supply a different file path as its only argument.

To open the demo now or on a later visit, use the commands for your system.

**Windows PowerShell**

```powershell
$env:CULTR_DB = (Resolve-Path .local/demo.sqlite).Path
Rscript --vanilla scripts/run.R
```

**macOS or Linux**

```sh
CULTR_DB="$PWD/.local/demo.sqlite" Rscript --vanilla scripts/run.R
```

Open [Cultr locally](http://127.0.0.1:4317/). When you are done, press **Ctrl+C** and close the demo terminal. To return to your own records, open a fresh terminal in the `Cultr` folder and run `Rscript --vanilla scripts/run.R`.

### First use

1. Select **Unknown** in the header to set an optional operator name. This browser remembers it for this installation. The name supplies the default **Performed by** or **Edited by** value. You can override it for one entry or clear the preference. The name grants no permissions and MCP requests do not inherit it.
2. In **Reference data**, register a cell line and a vessel. Choose **Dish**, **Plate** or **Flask** for the culture unit. For a 96-well plate, count whole plates. Select **Edit** beside a reference entry to update it or see its history.
3. Choose **Register group**. Enter the group label, cell line, vessel type and a positive whole count. A group can contain one vessel. **Passage**, **Culture start** and **Note** are optional. Leave an unknown start as **Unknown**. Choose **Save**.
4. Select the group in **Active cultures** to see its actions, History and next scheduled item.

**Performed** defaults to today's lab date. Pick a date or type `YYYY-MM-DD`. An incomplete or invalid date stays in the field for correction. Choose **Date and time** to type a local time such as `9:37` or `0937`, or select a 15-minute interval. During a repeated hour, include the zone abbreviation or choose the correct occurrence. **Now** uses the current minute. Cultr stores the entry timestamp separately. **Options** shows the lab's current UTC offset and the zone name on hover.

### Configuration

| Setting | Default and purpose |
| --- | --- |
| `CULTR_DB` | `file.path(tools::R_user_dir("cultr", "data"), "cultr.sqlite")`. Use a private directory on a local persistent disk. |
| `CULTR_LIBRARY` | Isolated library below `.local/library` in the checkout. Set an absolute alternate path for both setup and launch when needed. |
| `CULTR_PORT` | Local loopback port 4317. |
| `CULTR_ORIGINS` | Exact comma-separated browser origins. Defaults to http://127.0.0.1 and http://localhost with the configured port. These origins also define the Host allowlist. |
| `CULTR_TZ` | America/New_York. The IANA time zone controls display and calendar-day boundaries. Calendar dates stay dates. Timed entries use UTC. |

SQLite, its journal files, backups and local configuration stay outside version control. Keep the database off shared or synchronized drives.

### Update a local installation

Finish any edits, [make a backup](#back-up-and-restore-in-shiny) and stop the app with **Ctrl+C**. For a checkout on `main` with no local changes, run these commands from the `Cultr` folder. Wait for each command to finish successfully before continuing.

```sh
git pull --ff-only
Rscript --vanilla scripts/setup.R
Rscript --vanilla scripts/run.R
```

Use the same database path as before. Reopen Cultr and check the inventory and a familiar History entry.

## Record work in Cultures

Use **Find a culture** to search the inventory and **×** to clear the search. **Sort by** applies to all matches before pagination. Active cultures open in **Grid view** by default. Each card shows a ring for the latest confluence reading. **P?** means the passage number is unknown. Switching between Grid and List keeps the search, order, page and selection. The browser remembers the view. On a narrow screen, selecting a group takes you to its actions. Use **↑ Cultures** to return to the same place in the inventory.

- **Observe** records one reading. Select **Confluence** and optionally add a note, including any method details. **More options** contains the scope, number of vessels observed, value basis and performer. The defaults are **Representative** and **Estimate**. The sampled count can stay blank.
- **Feed** and **More actions → Treat** each have an optional confluence slider. An em dash means unset. **Clear** restores it. Selecting a percentage, including 0%, saves a separate observation at the same time. Both entries save together and can be edited independently. The note stays on the feed or treatment.
- **Note** adds a dated entry to History. It leaves inventory, **Last observation**, sorting, Compare and Lineage unchanged.

Routine entries save directly. For Passage, Split, Freeze, Thaw, Harvest cells and End, choose **Preview** to check the result first or **Save** to submit directly. Both paths validate the draft. Cultr asks for confirmation when an important amount is unknown or a schedule needs a decision. **Back to edit** keeps the form entries.

The inventory shows the two most recent treatments and sorts by latest observation by default. A split inherits earlier records, and **From** identifies the source of an inherited reading. Passage and Thaw start fresh observation histories. Initial treatment stays separate from dated entries.

**Options → Cell count format** sets the display in forms, previews, history, schedules and printed checklists. The default is `5.0E5`. Other choices are `500,000`, `5.0 x 10^5` and `500K / 1M`. The compact format uses K for thousands and M for millions. Counts below 1,000 appear as plain numbers. You can type `5K`, `1M` or `1.25M` in any cell count field, regardless of the selected format. Lowercase k and m also work. The browser remembers the preference for this site. Stored numbers and API results keep their numeric values.

## History and corrections

History groups records by performed date in one scrollable list. Choose **Oldest first** to reverse the order. The filter icon opens **Operation type** and **Search records**, including notes. **Oldest** and **Latest** jump to the first or last match in either order. Expand an entry for quantities and entry details. Follow **Source history** or **Earlier source** to inspect a parent, then use **Back** or **Close**.

- **Edit** opens the latest saved values. Change several fields together and optionally enter a reason. The editor is recorded separately from the original performer. Minor changes can save directly. Preview changes that affect later records. If an edit conflicts with other work, review the affected entry before trying again.
- **Edited** shows each saved correction with its time, editor, previous and replacement values, and reason. The entry stays in performed order. **Edit passage** reviews the selected group's number and the effect on descendants.
- **Void** previews cancellation of an erroneous or duplicate record. Confirmation updates affected balances and returns the exact linked schedule item to **Pending**. Cultr blocks cancellation if another record would become invalid. Voiding has no undo.
- **Show voided** includes read-only entries and their change history. If the group itself disappeared, check **Records from voided groups** under **Ended cultures**.

## Help

Select **?** beside **Options** to open the guide for the current screen. In a form, use its own **?** to jump to the relevant instructions. You can open Help before all required fields are filled in. Select **Back** to return in the same tab with your draft, filters and scroll position intact.

Use the contents on the left to switch chapters. On a narrow screen, tap **Contents** above the article. In **History & corrections**, select **Scope / quantity** or **Entry** to read its definition in the glossary.

Pause over a field, term or action for a short hint. You can also tab to a control with a hint. Press Escape to dismiss the hint. Chart markers in Compare still show record details immediately.

## Plans

Open **Plans** for the schedule. The header counts pending items dated today in the lab time zone. **+ Schedule** on a culture starts a draft for that group. Scheduling alone leaves recorded work, inventory and Lineage unchanged.

### Create or reuse a schedule

- Choose an operation or **Task**, group and date. **Add dates** creates one item per selected day. Clear the date for **Unscheduled**. Use **More options → Show time fields** for this draft, or **Options → Always show schedule time fields** for this browser. An existing time stays visible until you clear it.
- **Add another** collapses earlier items into summaries. Select a summary to expand it. **Duplicate item** inserts an editable copy below the source. **Remove** drops an unsaved row. Cultr expands rows with errors before saving.
- **Planned quantities** are optional. In Passage, enter quantities beside each destination. You can leave proposed group labels blank. **Destination 1**, **Destination 2** and similar names identify separate groups within the passage. Those names never fill an actual group label.
- To reuse a schedule, select **Duplicate** for one item, a selection or a plan. Choose the first date and review the draft. Copies preserve calendar spacing and start pending. Undated items stay undated.

### Plan from history

1. In a group's **History**, choose **Plan from history**. Check one or more records. Filters preserve your selection and the count shows how many selected records are hidden. Use **Show selected** to review them, then **Create schedule**. You can select a feed or treatment and its observation separately. A standalone note becomes a task. Long or multiline notes keep their full text in the task's **Notes**.
2. Choose a start date. The earliest performed date moves there. Other items keep their gaps in lab calendar days regardless of selection order. **Include quantities** starts on. **Include time** and **Include notes** start off. Date-only records stay date-only.
3. Review one assignment per original group. Active groups start selected. Other groups start **Unassigned**, even if another group shares the name. A selected Passage automatically connects follow-ups to the matching new destination. You can override any assignment.
4. From a destination's History, a Passage starts with the branch leading to that group. Choose **Include all destinations** to bring in siblings. From the original source, all destinations are included. Each keeps its own quantities and starts with a blank name.
5. Choose **Open new schedule**. Review weekdays, dates, groups and individual items. Cancel to discard the draft or save to create pending items. The draft uses the latest corrected records and excludes voided entries.

### Find and complete work

- After saving from Cultures, **View plans** takes you to the earliest dated item you just saved. If all items are undated, it takes you to an unscheduled item and keeps the current calendar week.
- **Calendar** shows two or four weeks. Drag a pending item to another day and use **Undo** to reverse the move. In **List**, use **Group by** to organize the schedule by **Date**, **Plan** or **Culture**. List includes overdue pending items and undated work regardless of the calendar range.
- **Completed** starts checked and **Canceled** starts unchecked. Expand **Past items** in List to review older completed or canceled entries. **Select items** works across plans. Hidden items stay outside selections and copies.
- Open a pending item to **Edit**, **Duplicate**, complete a task or record an operation. Assign a group if needed. **Link planned group** previews the pending items that will move to an actual group. Matching names alone never assign a group.
- **Record now** opens an editable form. **As planned** copies proposed quantities. Confirm the matching schedule item before saving. For a Passage, select an actual destination for each set of pending follow-ups or **Keep planned group** to defer. Existing plans retain proposed quantities when actual values differ.
- **More actions** includes **Schedule history**, **Link existing record**, **Postpone from here** and **Cancel item** when applicable. Postponing moves the selected item and later pending dates in its plan together. Review the dates before confirming. Review unresolved assignments marked **Needs review** in Plans.

### Print a checklist

Choose **Print** in Plans to preview today's pending items in the lab time zone, a date range or a single plan. In **List → Group by → Plan**, choose **Print** beside a plan to start there. For a custom list, use **Select items → Print selected**. Only explicitly selected undated items appear under **Unscheduled** at the end.

**Notes** starts on. Enable **Plan name** or **Completed** as needed. Canceled items never print. Each day starts with its date and weekday. Items with a scheduled time come first, followed by those without a time. The checklist includes groups, proposed passage destinations and a checkbox for each item.

Choose Letter (default) or A4 in portrait orientation, then use the browser's print dialog to print or **Save as PDF**. Printing leaves the schedule, history and actual records unchanged.

## Lineage

Select **Lineage** on an active or ended culture row or in a History heading. The page starts in **Timeline** with the scope set to **Ancestors**. Follow the selected group back through its recorded sources. Ancestor tracks stop at the relevant transfer. **Family** includes other branches and continuing sources.

Use **View** to switch between **Timeline** and **Family tree**. Both keep the selected group, scope, event filters and Back history. The tree reads from parents at the top to their children below. A pooled group connects to each of its sources. Dashed lines mark Split. Reused names show a short record ID. Scroll within a large tree to see other branches.

Select a timeline row or tree node to focus that group. **Back** returns to the previous selection. **History** opens the selected group's records, using a dialog if the group is outside the current inventory page. Choose **Lineage** there to return to the same group with the same display settings. **Cultures** returns to the inventory and keeps the search and sort order.

In the chart details, **Edit passage** adjusts the selected group's passage number. **Edit record** and **Edit linked record** open the original record for correction. Review the effects when prompted. History shows the changes.

Turn on **Observation** or **Medium change** independently to see those events on the groups where they were recorded. Both start off. The timeline groups closely spaced events. A tree node shows the percentage for one observation and a count for multiple events of the same type. Select the group to see individual records with dates in the detail area. The settings affect only Lineage.

## Compare

Choose **Compare** on a culture row, a grid card, in History or in Lineage. The selected group is the reference. Check any active or ended group of the same cell line and clone to add its observations. Search, filter or sort the table without losing selections. Return through **History** or **Lineage** to keep the same reference.

**Closest match** gives equal weight to the six checked **Match fields** by default. Choose among passage, vessel, medium, treatment, initial quantity and start type. Adjust the passage and initial quantity tolerances from ±5 passages and ±50%. Cultr skips unknown reference values and counts missing or incompatible candidate values as nonmatches. Hover over a score for the number of matches. A dash means no fields qualified.

The chart starts in **Elapsed days**. **Calendar** also includes groups with an unknown start. Filled points show measurements and open points show estimates. A split shares earlier readings. A passage starts a new curve. Open an observation to review its original record. A correction to a shared observation appears on every affected curve.

Hover over a group in the legend to highlight it. Click to hold or release the highlight. Use **×** to remove one group or **Clear all** to keep the reference. The browser saves the axis, event visibility, sort order, match fields and tolerances. Reloading clears selected overlays and temporary filters.

## Export records

Choose **Export** in History or Compare. History starts with the group currently open, including a source group opened from another history. Compare starts with the reference and every selected group, including groups hidden by filters. Use **Add groups** to search active and ended groups. Removing a group in this dialog leaves Compare unchanged.

- **Current episode** includes earlier records inherited through Split. It stops at registration, thaw or the passage that started the episode.
- **Previous N passages** follows up to the specified number of recorded passages on each source path. Enter a positive whole number. Unknown passage numbers work. Split and thaw do not use up a passage.
- **All ancestors** follows all source paths, including contributors to a shared suspension and the origin of managed frozen stock.

The export stops each inherited history at the relevant transfer. A later seeding or thaw uses the original collection or freeze as the source cutoff. A source selected directly also contributes its own subsequent history. Shared records appear once, with the applicable selected group IDs in `applies_to`.

Expand **Optional fields** to change the six export choices. The collapsed summary lists every selected field or **None**. Notes and treatment details start on. Correction history, performed by, storage location and linked plans start off. The browser remembers the choices. Records use corrected values even when edits are hidden. Omitting a field also excludes its corrections. Linked plans include only completed items linked directly to included records, with proposed amounts separate from actual amounts.

Choose **JSON** (default) or **Markdown**, then **Preview**. Check the included groups, distinct record count, lab-local dates and event totals. **Download** uses that snapshot. To refresh it, choose **Back** and preview again. Both formats include a field guide, identifiers, units and time zone. Cultr does not send the file to an AI service. Review labels and free text for private information before sharing.

## Passage and Split

**Passage** records all destinations together. Choose **Add destination** for another group. Each destination has a vessel type, required count and editable label. The optional amount starts blank for both methods. An omitted amount stays unknown and requires confirmation under **Missing seeding amount**. Cultr lists the affected groups together. Calculations that require missing inputs stay blank.

**New** suggests the next available name. It increments a trailing number, preserving padding where possible (`G009` → `G010`), or appends `-1`. **Keep** offers a source name when that source will end and another destination has not claimed the name. Choosing it creates a new group ID. Suggestions never replace a typed name automatically.

**Counter reading** starts at **Uncounted**. In that mode, optional suspension volume appears under **More options**. Counted modes display the volume with the other measurement fields and retain access to **Counting details** and presets. Each destination's **More options** starts with the source medium and location. Initial treatment starts blank.

**More actions → Split** is available for groups with at least two vessels. Enter a label and count on each destination row. The live balance shows what remains under the original ID and label. A full split needs at least two destinations. New groups inherit the source episode, passage, start date and earlier relevant History.

To correct a missed destination, choose **Edit** on the saved Passage or Split and add the row. Removing a saved destination requires Preview. Later records, descendants and pending or completed assignments can block removal. Resolve pending items in Plans first. Retained destinations keep their IDs and later records.

Use a group of one for a separately labeled vessel. Record all destinations together in Passage. To add a missed destination, edit the original entry in History.

## Frozen stock, collections and End

- **Freeze** stores one stock with one or more vials. Record the source vessel count separately from the vial count. Use a separate stock for each separately labeled vial. **Unknown** contents require confirmation. A missing stock label gives a warning in Preview. Location and note are optional.
- **Inventory → Frozen stock** shows original and remaining counts, contents and a link to the source group. Unnamed stocks show **Unlabeled** and the local date, with time when recorded. Short IDs distinguish duplicate names.
- **Thaw** records the vials used separately from destination vessels. A managed thaw inherits the passage recorded at freezing. **Thaw external vials** creates a new group without affecting managed balances.
- **Harvest cells** subtracts the affected vessels from the active count. **Collect supernatant** leaves the count unchanged. Both accept optional, repeatable sample labels and optional volumes in mL or μL.
- **End** defaults to the full active count. Enter a smaller positive number to keep the rest active. Use **Note** for any explanation. Groups with no active vessels appear under **Ended cultures**.

## Codex MCP

Add the matching `[mcp_servers.cultr]` entry to the client configuration, or run the command below for local use. Select a single URL per registration. [Local configuration](config/codex.local.example.toml) · [Server configuration](config/codex.server.example.toml)

```sh
codex mcp add cultr --url http://127.0.0.1:4317/mcp
```

Use a calendar date such as `2026-12-10` for `occurred_at` or `replacement_at`. To specify a time, include the UTC offset, for example `2026-12-10T09:37-05:00` or `2026-12-10T14:37Z`. The same time format applies to `started_at` and `counted_at`. New inputs with seconds are truncated to minutes. Existing timestamps are preserved. Events in the same minute use entry order.

Use `get_reference_data`, `list_cultures` and `get_culture_history` to read. `get_reference_data` includes frozen stock balances, reference IDs and supported operations. History and inventory results are paginated.

For each write, send one `operation` to `preview_operation`, review the changes, then pass the draft ID and a new request ID to `commit_operation`. After a lost response, use `get_operation_result` or retry the same draft and request ID. The tool schemas describe all arguments.

| Type | New operation kinds |
| --- | --- |
| Reference data | `register_cell_line`, `register_vessel`, `edit_cell_line`, `edit_vessel` |
| Groups and routine entries | `register_group`, `observe`, `feed`, `treat`, `note`, `passage`, `split_group` |
| Inventory and corrections | `freeze`, `thaw`, `harvest_cells`, `harvest_supernatant`, `end`, `correct` |

A `feed` or `treat` with `confluence_pct` also saves an observation. A `note` requires a group, performed date and text. Use `stock_id` for a managed thaw or `cell_line_id` for an external thaw, with an optional `external_source`. To preview a vessel registration, send the following object.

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

For a personal installation, follow [Update a local installation](#update-a-local-installation).

For a shared-server update, finish pending operator edits and retain the current release ID. From the Mac, check out the desired revision and run:

```sh
ssh my-server 'readlink -f ~/ShinyApps/cultr'
git rev-parse HEAD
bash scripts/deploy.sh my-server live
ssh my-server 'basename "$(readlink -f ~/ShinyApps/cultr)"'
python3 tests/server_acceptance.py my-server --live-read-only
```

Compare the published directory basename with the intended Git commit. The installer restores the pinned library, takes an online backup, checks the snapshot against the current schema and publishes an app-specific startup profile and release via an atomic symlink switch. The existing database remains at `~/.local/share/cultr/live/data/cultures.sqlite`. The shared server manages workers on demand. Refresh just Cultr with `ssh my-server touch ShinyApps/cultr/restart.txt`. The isolated acceptance instance retains its own DB and loopback port. [Deployment decision](docs/adr/0001-shiny-mcp.md)

## Back up and restore in Shiny

Open **Options → Backup & restore** to see the last successful backup, the next eligible time, storage use and backup history. Only Shiny users can manage backups. MCP requests never trigger a backup or change the schedule.

- **Automatic backup** starts enabled. Cultr saves the first backup when you open the app with saved data. It then checks on each visit and saves at most one copy if data changed and at least 7 days have elapsed since the last successful backup of any type. Changes saved through MCP count. Choose days or weeks and how many automatic copies to keep, then select **Save settings**. The default is 10. Cultr removes older automatic copies only after verifying a new one.
- **Back up now** saves a manual copy with an optional note. Manual and **Before restore** copies remain until you delete them.
- If a backup fails, you can keep entering records. **Options** shows a warning until a backup succeeds. Open the backup page to see the problem and select **Retry now**, or let Cultr retry an automatic backup on the next eligible visit.

The app stores standalone SQLite files and a separate `catalog.db` beside the database in `<database path>.backups/`. Use **Download** to keep a copy on another device. A backup contains the entire database, including fields you may omit from record exports. Keep the files private. Restoring a backup preserves the local backup settings and history.

To roll back, choose **Restore** in the history or **Restore from file** for a current-format Cultr `.sqlite` file up to 128 MiB. Check the **Current** and **Restore target** counts and latest record times. Finish pending work in every tab before confirming. If the data has changed since the comparison, review a fresh preview.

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

Take a baseline after first setup and repeat the backup command in routine use. Each deployment also takes a pre-update online backup and checks its schema and integrity. The copy utility includes committed WAL changes, verifies SQLite integrity and foreign keys, and requires a new destination for either operation. A restore can be exercised by starting a separate local worker with `CULTR_DB` set to the restored file and a free `CULTR_PORT`. Retain the original backup for repeat restores.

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
(cd "$release" && CULTR_LIBRARY="$CULTR_LIBRARY" Rscript --vanilla scripts/check-db.R "$work/recovered/cultures.sqlite")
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

These results describe the original concurrency, recovery and access drills. See [verification notes](docs/verification.md) for checks by release.

| Check | macOS local worker | Shared Shiny Server on my-server |
| --- | --- | --- |
| Concurrent tabs | Two Chrome tabs previewed changes at the same revision. One save succeeded. The other received a stale-preview error, saw the winning edit and saved a fresh preview. | Same result on the port 3838 user-directory route. MCP history contained exactly one winning feed and one subsequent reconciled feed. |
| MCP retry | Two independent Codex clients sent the same freeze draft and request ID. Both obtained the same receipt. One stock was created, and a different payload with the same key returned `CONFLICT`. | Same result. The same request ID and draft still returned the original receipt after restoring and reopening the DB. |
| Point-in-time recovery | A running worker was backed up, a marker was committed afterwards and a fresh worker opened the recovered DB at the same URL. The saved inventory, thaw provenance, history and receipt matched. The later marker was absent. | A temporary sibling of the live app used its deployed release and R library with separate synthetic data. Its route was withdrawn, workers drained, its data directory switched to the restored copy and the same URL republished. Chrome and Codex reopened it. |
| Access boundary | Loopback accepted Chrome and Codex. The worker port refused a connection addressed to the Mac's own LAN IPv4 address. Invalid Host and Origin requests were rejected. | The lab Mac reached the production URL. The shared IPv4 listener bound to all interfaces on port 3838. Production returned HTTP 403 for both an untrusted Host and an untrusted Origin. |

**Network scope.** A24 covers rejection of invalid Host and Origin headers. Network operations manages and verifies network isolation, including LAN, VPN and external reachability.

**Recovery scope.** Production received read-only client checks. The shared-server recovery switched a synthetic database. Replacing live records, recovery after host reboot or disk loss, and restoring from off-host media remain untested. After an uncertain write, retain its draft and request ID, look up the result, and retry that same pair if necessary. On a stale preview, reload the affected record and review a fresh preview before saving.

## Reproduce the checks

Run from the project root after R setup. The R suites use temporary databases. The two Compare unit tests use Node.js.

```sh
Rscript --vanilla -e 'source("scripts/library.R"); use_cultr_library(); options(warnPartialMatchDollar=TRUE); for (f in list.files("tests", "^test_.*[.]R$", full.names=TRUE)) source(f, local=new.env(parent=globalenv()))'
node tests/compare_match.mjs
node tests/compare_chart.mjs
```

### Current browser checks

Install Python 3, Node.js 20+, pnpm and Google Chrome. Make sure `Rscript` and `node` are on the command path. Set `CULTR_CHROME` to the executable path for a custom Chrome installation.

```sh
pnpm --dir tests install --frozen-lockfile
python3 tests/m12_acceptance.py
```

This runner starts a local Shiny worker and a fresh temporary database for each scenario. It covers routine entry, editing and voiding, History, branching, schedules and follow-ups, Compare, export and Help. No running app or Codex CLI is required. Use `python3 tests/m12_acceptance.py --help` to list individual scenarios. To repeat just the schedule draft from History, run `python3 tests/m12_acceptance.py history-plan`.

Set `CULTR_TRACES` to a local directory to capture a failed scenario or `CULTR_SCREENSHOTS` for supported layout checks. Diagnostic files can contain page contents and requests. Use disposable data. To inspect a saved trace, run `pnpm --dir tests exec playwright show-trace ../.local/traces/history-plan.zip` with the path to your trace.

### MCP and operational checks

`python3 tests/branch_acceptance.py` additionally uses the installed Codex CLI to exercise a local browser write, receipt replay and a worker restart. Use `python3 tests/probe.py` for the isolated MCP connection probe. Server acceptance requires the separate deployment described [above](#shiny-server-deployment).

See the [verification notes](docs/verification.md) for the environments and test results for each release. The shared operational drill creates and withdraws a temporary app on the server.

[Schema and assumptions](docs/data_dictionary.md) · [Executed tests and verification boundaries](docs/verification.md)
