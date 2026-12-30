# Connect Codex to Cultr

Cultr runs a Streamable HTTP Model Context Protocol (MCP) server alongside Shiny. Codex uses the same records and plans you see in the browser. Backup, restore and reset are available only in Shiny.

Set `CULTR_MCP_ACCESS` before starting the app. The default `full` permits reads, previews and commits. Set `read` for read tools only or `off` to disable the endpoint. This applies to every MCP client. Shiny and Ask Cultr keep their existing access.

## 1. Find the endpoint

[Start Cultr](setup.md) or use a running instance. Append `/mcp` to the app URL, keeping the full app path. A browser tab can stay closed.

- With the default [launcher](../../scripts/run.R) on the same computer as Codex, use `http://127.0.0.1:4317/mcp`.
- For an app at `https://shiny.example.org/users/example/Cultr/`, use `https://shiny.example.org/users/example/Cultr/mcp`.

## 2. Choose one Codex configuration

**For review only**, add the following section to `~/.codex/config.toml` or edit the existing Cultr section. Replace the URL with your endpoint. The [tool allowlist](https://developers.openai.com/codex/mcp/) limits this Codex connection to group search and record review. Other clients keep their own settings.

```toml
[mcp_servers.cultr]
url = "http://127.0.0.1:4317/mcp"
enabled_tools = ["list_cultures", "search_records", "get_review_snapshot"]
```

**For full access**, including drafts and saves, register the endpoint with the Codex CLI instead.

```sh
codex mcp add cultr --url http://127.0.0.1:4317/mcp
```

For an existing entry, remove the `enabled_tools` line to allow all tools the server exposes. To request confirmation for saves in Codex, add `tools.commit_operation.approval_mode = "prompt"` under `[mcp_servers.cultr]`. The [direct launch](../../config/codex.local.example.toml) and [hosted app](../../config/codex.server.example.toml) examples include startup timeouts.

## 3. Verify the connection

`codex mcp list` shows the saved configuration. Start a new Codex session and use `/mcp` to check the connection. With the [demo database](setup.md#demo-database) loaded, try these prompts.

> Use Cultr to list the active groups for HEK999 (Demo). Return just the group labels.

Expect **H11 and H13**. The other two active groups belong to different demo lines.

> Use Cultr to trace H13 through its ancestors. Summarize the group labels and record count. Exclude notes and treatment details.

The demo has **10 records** along **H10 → H11 → H13**. Tool results become part of the Codex conversation. Use the demo first and select only the fields you need for real records.

If the server appears in the list but tools fail, check that Codex can reach the running app and that the URL ends in `/mcp`. A browser GET to the endpoint returns HTTP 405 because the tools use POST.

### Compare growth across past logs

This advanced example uses `list_cultures` and `get_review_snapshot`. The four fictional groups share a cell line, passage number and vessel type. H11 is active, and H01–H03 have ended.

> In Cultr, find H11 and the ended groups H01, H02 and H03 for HEK999 (Demo). Use each group's own log. Compare recorded confluence on days 2, 4 and 6, counting the start date in the lab time zone as day 0. Make a table with one column per group. Leave missing observations blank. For each day, show the median of the available historical readings and H11 minus that median in percentage points. Exclude notes and treatment details. Leave the records unchanged.

| Day | H11 | H01 | H02 | H03 | Historical median | H11 minus median |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 24% | 25% | 23% | 27% | 25% | −1 pp |
| 4 | 48% | 53% | 50% | | 51.5% | −3.5 pp |
| 6 | 65% | 76% | 72% | 74% | 74% | −9 pp |

To check the result visually, open **Compare** for H11, select H01, H02 and H03, and choose **Confluence → Elapsed days**. Only the markers are observations. The line for H03 connects days 2 and 6 across the missing day 4 reading.

![H11 and three ended groups plotted by days since start. H03 has no marker on day 4.](../demo/compare.png)

## 4. Preview a change with full access

> In the Cultr demo, preview a note for H13 dated today in the lab time zone with the text “Reviewed shared history.” Show the proposed change and wait for my confirmation before saving.

The preview stores a draft for 30 minutes. Check the proposal in your client before approving it. A client with full access can perform both steps. Cultr checks the draft and its effects at commit. It cannot verify what you approved in chat.

For schedules, try “Preview two observation dates for H13 next week. Wait for approval before saving.” A single proposal can cover multiple plans. Each request is limited to 64 KiB and each proposal may affect up to 100 schedule items, including related changes.

<details>
<summary>MCP tool reference</summary>

### Search records

For the latest observation, call `list_cultures` with the exact `group_id` and `status="all"` to include ended groups. Select `id`, `label`, `last_observed_at` and either `last_confluence_pct` or `last_live_cells_ml`. This uses the same corrected and inherited readings as the culture list.

Use `search_records` to find work by performed day across active, ended and archived groups. Both events and plans use `kind="observe"` for observations. Unsupported kinds return a validation error. An unknown exact cell line name can return suggestions in `lookup_hint` without changing the matches.

Event searches include `distinct_days` across all matches. Request `lab_time` for local dates and times, `culture_day` for observations relative to the start of the episode (Day 0), or `observation_event_id` for an observation saved with Feed or Treat. The event fields `label` and `group_label` are equivalent.

For Passage, `source_live_cells` is Total source before allocation. Request `vessels_harvested` for the number collected and `destination_labels` for the new groups. A pooled Passage leaves `vessels_before` blank because a single group's count would be misleading.

```json
{"domain":"events","kind":"observe","day_from":"2026-11-01","day_to":"2026-11-30","fields":["id","group_id","label","occurred_at","confluence_pct"]}
```

| Domain | Day in the lab time zone |
| --- | --- |
| `events` | Performed day, using corrected records. Each transfer appears once under its owner. Use `group_id` for a participant and History for inherited records. |
| `plans` | Scheduled day. Includes unassigned tasks. Use `plan_id` for a whole schedule and `ids` for individual items. Filter `status` by `pending`, `completed` or `canceled`. |
| `stocks`, `samples` | Freeze or collection day. Stock status is `available` or `exhausted`. |
| `cell_lines`, `vessels` | No date filter. |
| `corrections`, `voids` | Day of correction or cancellation. Use review snapshots for structured edits. |

Combine inclusive day bounds with `search` for literal text, `group_id`, or an array of record `ids`. The `kind`, `status`, `cell_line` and `clone` filters match exactly, ignoring case, where available. In events, `kind="freeze"` also finds a combined Freeze & Passage, which retains its original `passage` kind.

Set `summary_only` to true for the count and available fields. Request `excerpt` for part of a note, `note` for the full text or `amounts` for planned quantities. These details are omitted by default.

The first page returns up to 20 rows. Use `limit` (1–100) and pass `next_offset` as `offset` while `has_more` is true. Each search sees the latest data. Use a review snapshot for consistent paging across edits. To select just the names of active groups, call `list_cultures` with `{"fields":["label"]}`.

### Review a schedule conflict

For a rare conflict across plans, a read-only MCP client can compare options. Keep the search small by requesting just the fields needed. Use `search_records` across plans so that a follow-up in a different plan is visible.

```json
{"domain":"plans","fields":["id","plan_id","plan_name","day","time","kind","status","group_label","planned_id","planned_outputs"]}
```

Each entry in `planned_outputs` has a `planned_id` and a label that may be blank. Match the ID to a follow-up's `planned_id`. A matching name alone does not establish a dependency. Check all pages before claiming the list is complete. Exclude canceled starts and consider the earliest dated start if several remain. Compare times on the same day only when both are known.

### Change schedules

`preview_plan_changes` accepts a `changes` array. Choose an existing `plan_id` or group new items by `plan_key` (default `default`). Use a shared `planned_key` for a new destination and its follow-ups. Keys are local to one draft. The receipt returns saved IDs.

```json
{"changes":[{"action":"create","kind":"task","title":"Review plans","days":["2027-01-04","2027-01-07"]}]}
```

Edit by `item_id` or `item_ids`. Use `clear` to remove optional values. Omitted fields normally keep their values. Changing `kind` clears the previous title and quantities. Clearing the day also clears the time. Removing a destination drops its planned quantities.

To replace all planned quantities in one edit, send `"clear":["amounts"]` together with the complete new `amounts` object. Include any quantities you want to keep when switching entry methods.

A postponement starts at one item and stays within its plan. Include necessary changes in other plans explicitly. Set `suggested: true` on additional proposals. The preview groups identical changes and lists each affected item. Conflicts reject the entire request.

For a planned collection, `amounts.volume` uses `amounts.volume_unit` directly. For example, 100 µL is `{"volume":100,"volume_unit":"uL"}`. Supply both fields when changing units. Performed records use `volume_ml` in mL.

For a Passage edit, supply one `amounts.outputs` object per destination in the proposed order. Use `{}` to keep a destination unchanged. Changing `mode` clears the previous `dose` unless the edit includes a new value.

Thaw and Register group start a new culture. Leave their source empty. Duplicating a start together with its assigned follow-ups reconnects them to the copied destination. A follow-up copied alone retains an active assignment.

To assign a planned group to an active culture, use `assign` with one pending `item_id` and the target `group_id`. Cultr applies the assignment last, regardless of request order. It includes new, restored and copied items that still refer to that planned group and skips canceled or redirected items.

For an existing record, use `link` with an `item_id` and an unclaimed `event_id`. For a new record, pass `schedule` alongside `operation` to `preview_operation`. Optional links identify the main event and a companion observation. Assignments pair planned IDs with exact new destination labels. Pending source items without a routing choice go to **Needs review** after a branch or end.

### Read and write records

Use a calendar date such as `2026-12-10` for `occurred_at` or `replacement_at`. To specify a time, include the UTC offset, for example `2026-12-10T09:37-05:00` or `2026-12-10T14:37Z`. The same time format applies to `started_at`. New inputs with seconds are truncated to minutes. Events in the same minute use entry order.

Use `get_reference_data`, `list_cultures` and `get_culture_history` to read. `get_reference_data` includes frozen stock balances, reference IDs and supported operations. History and inventory results are paginated.

`list_cultures` matches current and former names. Archived groups remain in ended results under their updated labels. Use the full group ID to distinguish repeated names. Archiving is available only from **Ended cultures** in Shiny.

For `search_records` on events or voids, rename results include `previous_label` and `replacement_label` by default. A text search matches either name. Request `remaining` for the primary source count after the operation. In History, look for `details.changes.rename` on a `split_group` or `passage` event.

In inherited History, `rename_only: true` means only the source name change applies to this branch. The event retains its original ID and kind. Read the original group's History for the full transfer. Do not count this entry as another split or passage.

For either preview, pass the approved draft ID and a new request ID to `commit_operation`. After a lost response, use `get_operation_result` or retry the same draft and request ID. If the proposal has changed or expired, preview it again.

| Type | New operation kinds |
| --- | --- |
| Reference data | `register_cell_line`, `register_vessel`, `edit_cell_line`, `edit_vessel` |
| Groups and routine entries | `register_group`, `observe`, `feed`, `treat`, `end_treatment`, `note`, `passage`, `split_group` |
| Inventory and corrections | `freeze`, `thaw`, `harvest_cells`, `harvest_supernatant`, `end`, `correct`, `void` |

**Regroup** uses `split_group` with the source `group_id`, `occurred_at` and an `outputs` array. Each new group needs a `label` and a positive integer `quantity`.

- For Rename alone, supply `retained_label` and `outputs: []`. The group ID, episode, quantity and scheduled items stay the same.
- For a split, supply new groups in `outputs`. Omit `retained_label` to keep the original name, or supply a new one if at least one vessel remains.
- Moving the entire quantity to a single new name records a Rename. A full split into multiple groups ends the source. Check `changes.rename`, `changes.remaining` and `changes.successors` in the preview before committing.

The original name stays reserved until Archive. A standalone Rename cannot complete a scheduled Split or accept destination edits. After a rename, use Regroup for a further name change. The creation record's label is locked. Void the latest rename to undo it before Archive.

**Partial Passage** accepts an optional `retained_label` for the primary source when `harvested` is below its available count. For example, if H3 has two vessels, submit a single `passage` with `harvested: 1`, `retained_label: "H3-backup"` and one output labeled H3. Include the usual destination fields. The original ID belongs to H3-backup and the H3 destination receives a new ID. Check `changes.sources`, `changes.rename` and `changes.allocations` before confirming. A later Passage can continue that label.

Omit `retained_label` to leave the remaining group unchanged. Additional pooled sources keep their names. The same option works with `freeze`. Edits must preserve the recorded name transfer and at least one retained vessel at the time of the Passage. Void reverses the whole event when its dependencies allow it.

Use `culture_mode` (`adherent` or `suspension`) on registration, Thaw or each Passage destination. A managed Thaw inherits the stock's mode and resets the volume. A suspension Passage inherits the primary group's default `volume_per_vessel_ml` for the same vessel ID. To suppress this default, send `clear_volume_per_vessel_ml: true` without a volume. Regroup and Rename preserve settings.

For registration, supply at most one initial value using `seed_live_per_unit`, `seed_live_per_cm2` (adherent) or `seed_live_per_ml` (suspension). All accept zero. Use the selected field and `replacement_value` when correcting it. A new unit replaces the old one.

For an adherent destination, use `mode: "live_cells_cm2"` with the target per cm². An unknown reference area leaves the count per vessel undetermined. For a suspension destination, use `mode: "live_cells_ml"` with `dose` in live cells/mL. The destination's `volume_per_vessel_ml` determines the equivalent per-vessel target. The source `volume_ml` is the separately recorded total collected volume.

For `observe`, supply exactly one reading. Use `confluence_pct` for adherent groups or `live_cells_ml` for suspension groups. For the latter, optionally supply a positive `volume_per_vessel_ml` and `viability_pct` from 0 to 100. A `feed` or `treat` with a reading also saves a separate observation. Use `note` for optional context. A standalone `note` operation leaves observation and feed plans pending.

Select `culture_mode`, `last_live_cells_ml`, `last_volume_per_vessel_ml` and `last_total_live_cells` in `list_cultures`. For historical values, request `live_cells_ml`, `volume_per_vessel_ml`, `target_quantity` and `total_live_cells` from `search_records` in the events domain. Missing volume means the total is unknown. A zero reading with known volume gives zero. Readings retain their original units after a mode correction.

Use `correct` with `replacement_value` for `live_cells_ml`, or `replacement_volume_ml` or `clear_value` for `volume_per_vessel_ml`. For registration or Thaw use `replacement_text` for `culture_mode`. On Passage use `destination_changes` with each changed child ID. When changing a per-mL target to adherent culture, switch to `live_cells` or `ratio` and supply a new dose or clear it.

A `note` requires a group, performed date and text. Use `stock_id` for a managed thaw or `cell_line_id` for an external thaw, with an optional `external_source`.

The optional `washed` flag belongs to `feed`. A `treat` is a one-time entry unless `ongoing` is true. Active treatments automatically continue into new `passage` destinations with their original IDs and start dates. To add an initial treatment, supply `treatment` and optional `ongoing: true` on the output. A matching name keeps the inherited start. Use `destination_changes` to correct either field. Clearing the initial treatment clears its active flag. Void a linked End treatment before removing the start.

Use `list_cultures` to read `last_feed_at` and `last_feed_kind`. The kind is `passage` when the date comes from the Passage that created the group and `feed` for a recorded Feed. Split carries both values forward.

For active treatments, request `ongoing_treatments`. To end selected entries, pass their returned IDs as `treatment_ids` to `end_treatment` with the current group ID and performed date. Other branches stay active and the original entries remain in History.

`passage`, `freeze` and `thaw` accept the same optional counter fields. Use `count_mode` (`live` or `total`) with the recorded `concentration` in cells/mL and any known `volume_ml`, `viability_pct`, `consumed_ml`, `uncorrected_dilution` and `instrument`. For a vial label, supply `cells_per_vial` separately. A measured count covers the entire suspension. Review calculated shortfall warnings before committing a Passage.

For a combined Freeze & Passage, submit one `passage` with its regular `outputs` and an optional `freeze` object. Include `vials` and any known stock fields (`label`, `storage_location`, `cells_per_vial` or the pair `wells_per_vial` and `confluence_pct`). Keep source quantities and counter fields on the parent operation. Submitting a separate Freeze for the same vessels would deduct them twice.

Standalone and nested Freeze records also accept `freezing_medium` and `volume_per_vial_ml` (positive mL per vial). These optional fields describe the frozen stock.

To preview a vessel registration, send the following object.

```json
{"operation":{"kind":"register_vessel","name":"Example dish","unit":"dish"}}
```

### Correct or void a record

Use the original event's `id` and owning `group_id` from `get_culture_history`. An inherited event can belong to a different group. Preview one correction at a time. Supply the optional editor in `performed_by` and a `reason` if useful. Ask Codex to show the old and new values, affected groups and warnings before committing.

If a correction ends a group, `changes.pending_items` lists the items that will need review in Plans. If a correction or void removes a group, `changes.canceled_items` lists the canceled items that will lose their assignment. They stay canceled until restored. These items count toward the 100-item limit. If the effects change before approval, preview again.

For example, ask “Find the Thaw that started this group. Preview a change to its start date, list all affected groups and wait for my approval.” With the actual IDs, the preview arguments look like this.

```json
{"operation":{"kind":"correct","group_id":"<owner ID>","event_id":"<Thaw event ID>","field":"occurred_at","replacement_at":"2026-12-10"}}
```

| Record | Field and replacement |
| --- | --- |
| Register group | `culture_start` with `replacement_at` changes the culture start. Use `clear_value: true` to mark it unknown. The registration timestamp stays intact. |
| Thaw, Observe, Feed, Treat, End treatment, Note | `occurred_at` with `replacement_at`. The Thaw date also updates the episode start. |
| Register group and Thaw | `group_label`, `location` or `initial_treatment` with `replacement_text`. Use `replacement_id` for `vessel_id` or `cell_line_id`. Managed Thaws keep the stock's cell line. |
| Register group or Thaw | `replacement_value` for `seed_live_per_unit` on registration or `cells_per_vial` on Thaw. Zero is a recorded value. |
| Passage, Freeze, Thaw | `measurement` with the complete `replacement_measurement` object using the counter fields above. Omitted measurement fields are cleared. |
| Passage | `freeze` with the complete `replacement_freeze` object to add or replace its stock. Include `vials` and all stock details to retain. |
| Passage and Split | `destinations` with a `destination_changes` array. Include a child `group_id` to edit it, omit the ID to add a row, or supply just that ID and `remove: true` to remove a row. Unmentioned rows and fields stay unchanged. |

Split rows accept `label` and `quantity`. New Passage rows also require `vessel_id` and `mode`. Changing the mode of a row with a dose requires a new dose or `clear_dose` because the units change. Use `clear_dose`, `clear_medium`, `clear_location` or `clear_treatment` on an existing row to clear an optional value. Set the flag to true and omit the corresponding value. Existing sources and transfer dates stay fixed.

Changing or clearing a location on registration, Thaw or a Passage destination also updates existing Split descendants in that episode. Review the affected groups in the preview. Other Passage destinations and later Passages keep their recorded locations.

To remove a registration or Thaw location, initial treatment, initial count, Thaw label count, entire measurement or unused combined stock, supply `clear_value: true` instead of a replacement. Review the original record before replacing a whole object. Corrections preserve the same date order, dependent records and inventory checks as History. A changed preview may require a fresh review.

For a duplicate or erroneous record, preview `kind: "void"` with its owning `group_id` and `event_id`. Review the original entry, balances, affected groups and any plan item that will reopen. **Void is permanent.** Obtain explicit approval before committing. The original record and its edits remain in the browser's void history. Backup, restore and database reset have no MCP operations.

### Review records

Filter `list_cultures` by the group's current `culture_mode` using `"adherent"` or `"suspension"`. The `search` argument matches names and locations. For example, to list active suspension groups and their latest readings, use

```json
{"culture_mode":"suspension","fields":["id","label","last_observed_at","last_live_cells_ml"]}
```

Use `list_cultures` to find group IDs. The default is `active`. Use `status="all"` to include ended groups. Combine the existing substring search with exact `cell_line` and `clone` filters, `passage_min` and `passage_max`, and `started_from` and `started_to` in the lab time zone. Either bound can stand alone. The bounds are inclusive and use the current corrected passage. A range excludes groups missing that value. For example, these arguments search both active and ended groups.

```json
{"status":"all","cell_line":"HEK999 (Demo)","passage_min":3,"passage_max":8,"started_from":"2026-01-01"}
```

Pass up to 100 returned IDs to `get_review_snapshot` in `group_ids`. The default scope is `current`. Choose `previous` with a positive whole number of `passages`, or `ancestors` for all source paths. The scopes and data match the export options in **Help → Export & MCP**.

With treatment details enabled, Passage records with selected destinations list any `inherited_treatments`. Each entry identifies the original start by `id`, `treatment` and `occurred_at`, even when that start precedes the selected history. Use the ID to match an `end_treatment` record.

Substitute actual group IDs in the example below.

```json
{
  "group_ids": ["0123456789abcdef0123456789abcdef"],
  "scope": "previous",
  "passages": 2,
  "fields": {"notes": false, "plans": true},
  "summary_only": true
}
```

The summary lists groups, distinct record count, date range and event counts. Set `summary_only` to false or omit it to fetch records. The client may request any combination of `notes` and `treatment` (on by default), and `corrections`, `operator`, `storage` and `plans` (off by default). Plans include completed items linked to the selected records. Browser preferences apply only to file exports. This tool reads data without creating drafts.

1. Request a first page directly or pass the summary's `snapshot_id` to check that its selection is still current. The first page includes the field guide, groups and lineage links. The default `limit` is 25 records and the maximum is 100.
2. While `has_more` is true, repeat the selection and `snapshot_id` with `offset` set to the returned `next_offset`. Append each page's `records` in order.
3. On `CONFLICT`, discard earlier pages and restart without `offset` or `snapshot_id`. Each request rereads the selection. An unrelated edit can leave the ID unchanged.

</details>
