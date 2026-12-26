# Data dictionary

Cultr initializes an empty SQLite database from [schema.sql](../src/schema.sql). [Storage](../src/storage.R) checks the application ID and format version before opening an existing database. [Operation contracts](../src/contracts.R) define accepted request fields.

Use IDs to join records. Entity IDs are 32 lowercase hexadecimal characters. Labels can repeat across generations. SQL NULL represents a missing scalar value. An explicit zero remains zero.

## Database upgrades

The database schema version (also called the format version) is stored in SQLite’s `PRAGMA user_version`. It is independent of the Cultr release number and the MCP response schema version.

Cultr 6 uses SQLite application ID `0x43554C54` and schema 3. Cultr 5 uses the same ID and schema 2. [Convert a standalone Cultr 5 backup](reference/upgrade.md) to a new schema 3 file. Keep the original file for rollback. Earlier formats require their own release's upgrade path first.

**Version 6.5.0-dev** keeps schema 3. An earlier build can open the file but may omit new information. In a test with 6.4.0-dev, a planned registration lost its visible destination and Compare showed no initial count for a registration entered in cells/cm². Both values were visible again in 6.5.0-dev. Back up before upgrading. Use the new build for edits and restore the earlier backup if you roll back.

When a major version introduces a new format, ship a standalone converter with that version. It must work from a backup without the previous application or Git history. Startup and restore accept only the current format and direct users with older files to the converter. Before release, test conversion of a populated backup, restore and rollback.

## Groups and reference data

| Table or view | Meaning |
| --- | --- |
| `cell_lines` | A name and optional clone identify a reference entry. Source and note are optional. |
| `vessels` | Unique name, quantity unit (`dish`, `plate` or `flask`), optional area and area source. |
| `reference_edits` | Before and after values, reference ID, timestamp, channel, client and optional reason. |
| `counter_presets` | Named defaults for the count form. Saved records retain their own inputs. |
| `episodes` | Cell line, culture start and initial passage with provenance. The start may be timed, date-only or unknown. |
| `culture_groups` | Episode, vessel, current label, quantity, entry conditions, status and revision. Each group owns its `culture_mode` and optional suspension default `volume_per_vessel_ml`. A split copies both. Rename keeps the group ID and episode. Active group labels are unique. An ended group has zero vessels. Archiving changes the label and revision while preserving the group ID and status. |
| `group_passages`, `group_episodes` | A group correction overrides the episode passage, including an explicit unknown. The view returns the effective value and provenance. |
| `group_relations` | Event, parent and child IDs for Passage, Split and managed Thaw. Split children share the source episode and inherit eligible earlier history. |

## Records and inventory

`occurred_at` stores a calendar date or a UTC instant at minute precision. `recorded_at` is the audit timestamp. The configured lab time zone determines local calendar days. Event insertion order breaks time ties and sets membership boundaries.

| Table or view | Meaning |
| --- | --- |
| `events` | One operation on a group. Includes the kind, timestamps, performer, channel, group size at entry and optional note. A standalone Note requires text. |
| `event_details` | Operation inputs, resulting changes and destination IDs. Passage, Freeze and Thaw store the counter input and calculated counts in `changes.measurement` and use the operation date and optional time. |
| `event_day_order`, `ordered_events` | Ordering keys place date-only entries alongside timed entries while preserving their recorded precision. |
| `observations` | Each `event_id` has exactly one of `confluence_pct` (0–100) or `live_cells_ml` (nonnegative). Only a concentration can have a positive `volume_per_vessel_ml`. Schema 3 drops `scope`, `sampled_quantity` and `value_basis`. Historical JSON may still mention them. The vessel count at observation remains in `events.target_quantity`. |
| `suspensions`, `suspension_sources` | Each Passage has a source snapshot, a total vessel count and one row per contributing group. |
| `allocations` | One row per Passage destination. Vessel count and mode are required. An omitted amount and any results that depend on it stay unknown. |
| `frozen_stocks` | One stock per Freeze or combined Freeze & Passage. The stock tracks the primary source's culture mode at Freeze, initial and remaining vials, optional unique label, location, contents and revision. A managed Thaw inherits the mode and starts with a blank volume. |
| `thaw_draws` | Managed stock, Thaw event, prior balance, vials used and destination group. An external Thaw has no stock draw. |
| `harvest_samples` | Sample ID, event, material, affected count, optional volume and optional repeatable label. Collect supernatant leaves the group count unchanged. |

Feed or Treat with a reading creates two independently editable events in one transaction. The note stays on the primary record. The latest observation, medium and dated treatments follow performed order within the group's membership history.

The observation total is `effective_live_cells_ml × effective_volume_ml × events.target_quantity`. Missing volume leaves the total unknown. The recorded group size applies even after a split. A quantity correction can change the historical group size. The sample size and current inventory never enter this calculation. Observations retain their original metric when the group mode changes. The Passage counter, seeding method, group volume and vial volume are independent fields.

Suspension observations may store `operation.viability_pct` (0–100) in `event_details`. History, search and exports expose the effective value as `viability_pct`. Missing and cleared values are distinct from zero. The concentration already counts live cells, so viability never scales the observation total.

On Passage, **Total source** describes the full harvest before allocation. The live count is `measurement.counts.live_cells`. Each destination has its own `live_per_unit`.

Suspension destinations use `live_per_ml` and adherent destinations use `live_per_cm2`. In `event_details`, the destination's `mode` and `dose` preserve the entered units. For `live_cells_ml` and `live_cells_cm2`, the `allocations` table stores the equivalent `live_cells` target per vessel, or a null dose if the destination volume or area was unknown. The recorded target density stays available in either case.

A registration plan with Density selected and the value undecided keeps `seed_method: "density"` in `amounts_json`. The culture mode determines the unit. Once a number is entered, the field name identifies the method.

Registration event details store at most one of `seed_live_per_unit`, `seed_live_per_cm2` or `seed_live_per_ml`. Zero is explicit. Day 0 uses initial culture volume or vessel area. A later observation does not change it. Planned Thaw and registration can each have one `plan_destinations` row with no source. The actual group ID becomes available on recording.

A Passage destination with `operation.outputs[i].ongoing` set to true starts an active initial treatment at the Passage time. An absent flag leaves the initial condition outside the active list. End treatment stores the original destination group ID for this start and the event ID for a regular Treat. This keeps starts distinct across destinations, even if names repeat or destination positions change. The Passage remains a single record.

New Passage records set `changes.inherit_treatments`. Each destination inherits the active treatment IDs at the transfer, including pooled sources. Multiple paths to one start count once. Earlier unflagged Passages and Thaw start independent treatment histories. An End treatment record stops the selected IDs on that branch.

Freeze and Thaw store the whole suspension reading separately from `operation.cells_per_vial`. A managed Thaw copies the label value into the form for review. It never copies the Freeze measurement. Compare uses the live count measured at Thaw, including zero. If unavailable, the estimated count is the label value times the number of vials thawed. The original destination quantity determines the per-vessel value.

For Freeze & Passage, `frozen_stocks.freeze_event_id` references the Passage event. The stock fields live in `operation.freeze`, including `operation.freeze.cells_per_vial` when known. The parent operation holds the shared count. The stock keeps the source passage number. Each source has one vessel deduction and Compare uses one measurement.

The optional `freezing_medium` and `volume_per_vial_ml` fields are part of the Freeze operation or the nested `freeze` object. Inventory reads them from the saved operation. Their values are independent of the culture medium and total suspension volume.

The Thaw event date and the start of its episode have the same value and precision. An edit updates both and the stored operation together. The correction history records the change once under `occurred_at`. Groups created through Split share that episode.

Passage retains the entered targets if their calculated demand exceeds the available suspension or live count. The preview warns before saving. Source vessel and vial balances cannot go below zero.

## Edits and cancellation

| Table or view | Meaning |
| --- | --- |
| `event_corrections` | A correction references the original event and records one field's previous and replacement values. The correction event identifies the editor. A `group_label` correction with `changes.archived` in its event details identifies the archived label for that group. |
| `edit_batches`, `correction_groups` | Batch IDs group fields saved together. Group links identify affected histories. |
| `effective_events`, `effective_observations` | Views apply the latest note, confluence, concentration and observation volume corrections, including an explicitly cleared volume. |
| `voided_records` | Read-only archive of the canceled event, prior edits, original position, affected groups, editor, cancellation time and optional reason. |

Regroup uses a dated `split_group` event. A name change stores `operation.retained_label` and `changes.rename` with `previous` and `replacement` in the event details. A standalone Rename has empty `outputs` and `children`, no relation rows and unchanged quantity. A combined Regroup records the rename and the split in a single event. The retained group is never one of its own children.

Earlier labels come from the group's live rename events since its last Archive, in recording order. Compare normalized names without regard to case. Archiving releases the group's reservations together. Historical names stay searchable, including after reuse. A voided event no longer reserves a name.

A partial `passage` can also store `operation.retained_label` and `changes.rename`. The original group ID stays with the unharvested vessels. Its name at collection and remaining count are in the first entry of `changes.sources`. Only the harvested quantities contribute to the suspension. When one output inherits the primary source label, `changes.rename.transferred` is true. On commit, `changes.rename.recipient_id` identifies that destination even after Archive or label reuse. This permits that recipient and later passages to keep the name while the earlier group's reservation still prevents unrelated reuse. No extra split or episode is created for the remaining vessels.

Passage and Split edits retain destination IDs. Later records, descendants and assigned pending or completed plan items block removal of a destination. Voiding a linked operation reopens its exact plan item in the same transaction.

## Plans

| Table | Meaning |
| --- | --- |
| `plans` | Schedule ID, name and creation time. New plans with no supplied name get a fixed name on save. Existing unnamed plans remain valid. |
| `plan_items` | Pending, completed or canceled operation or task. Day and optional time use the lab zone. An item can target an actual group, a planned group or neither. A completed operation links to one unique event. |
| `planned_groups`, `plan_destinations` | Stable proposed group IDs for Passage, Thaw and Register group. A blank label is valid. Follow-ups reference IDs. Passage quantities in `amounts_json.outputs` follow destination order. |
| `plan_history` | Item revision, action, timestamp, before and after snapshots, optional reason and copy source. |

## Write tracking

MCP requires preview and commit. `operation_drafts` stores the normalized request and its expiration. `draft_versions` and `draft_dependencies` capture revisions for conflict checks. `operation_results` stores the committed receipt by request ID for safe retries. `change_state` tracks committed data changes. Plan edits have their own sequence in `plan_history`.
