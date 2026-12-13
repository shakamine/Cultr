# Data dictionary

Schema 8 allows optional sample labels. Schema 7 added branch-specific passage corrections. Schema 6 introduced linked corrections and reference revisions. Schema 5 introduced record editing, optional stock details and counting presets. IDs are immutable random 128-bit identifiers encoded as lowercase hex. Labels and notes accept UTF-8. Input validation trims surrounding Unicode whitespace. Names and labels must fit on one line. Notes can span lines and use LF internally. Missing values use SQL NULL. [Migration files](../migrations)

| Table | Meaning and constraints |
| --- | --- |
| `schema_migrations` | One numbered migration, SHA-256 digest and application timestamp. Digests use LF line endings. Existing CRLF digests remain valid. Other changes, gaps and future versions stop startup. |
| `cell_lines` | ID, name, optional clone, source, note and registration time. The name and clone together identify a master entry. |
| `vessels` | ID, unique name, quantity unit (dish, plate or flask), optional area per unit in cm² and its source. The source is optional when an area is entered. Schema 15 retains historical `well` references for existing groups only. |
| `episodes` | ID, cell-line FK, `started_at` or `started_on`, precision (`second`, `date`, `unknown`), initial passage and source. The legacy `second` tag identifies any timed start, including new entries precise to a minute. A missing passage is distinct from zero. The registration event identifies the initial group and its episode. |
| `group_passages` | A per-group correction wins over the shared episode value, including an explicit unknown. New splits and identified units inherit the source correction. |
| `group_episodes` | Read view of the effective passage, its source and the unchanged episode ID and start information for each group. |
| `culture_groups` | ID, episode and vessel FKs, display label, active quantity in vessel units, original medium, initial treatment, location, status and revision. Older rows can retain a cached treatment value. A partial unique index enforces one active group per label. Ended groups retain their IDs at quantity zero. |
| `events` | ID, group FK, kind, performed and recorded times, actor, channel, client, optional named performer, quantity at entry, revision before the operation, note and medium. Group and performed time are indexed. Registration time records accession, including when the actual start is unknown. |
| `event_day_order`, `ordered_events` | Schema 14 adds a separate chronological key for day-only records and a read view for ordering mixed dates and instants. Schema 16 truncates the view's sort key to the minute. Earlier records keep their original values. |
| `observations` | Event FK and primary key, confluence in percent, scope, optional sampled quantity, method and measured/estimate basis. Exactly one observation row represents one event. Confluence supports representative, group estimate and, for an identified singleton, individual. Pooled counts belong to the suspension. |
| `operation_drafts` | Draft ID, canonical normalized operation JSON, target revision, SHA-256 of operation and revision, creation and expiration. Drafts last 15 minutes. Expired uncommitted drafts are collected during the next preview. Committed drafts retain their input. |
| `operation_results` | Request ID primary key, unique draft FK, durable result JSON, commit time, actor, channel and client. The result identifies the entity and each created event. This table also audits master creation. |
| `change_state` | Singleton monotonically increasing version. Each new committed operation increments it in the same transaction. Shiny polls it for external writes. |

The latest observation and medium use performed time, with insertion order as a tie-breaker. Observation lookup follows the same split and identification path as history. Only readings before the respective transfer are inherited. The original scope, sample size and corrected percentage remain available. `last_observation_group_id` and `last_observation_group_label` identify the owner of the reading. The computed observation time determines ordering before pagination. A late-entered, earlier feed appears in history without replacing a later medium. The current list returns 50 groups by default, up to 100 per page. History and master reads use the same limit and offset contract. SQLite NOCASE uses ASCII case folding. Other UTF-8 text remains searchable by its original spelling.

A group of five unidentified dishes has one group row, one episode and quantity five. A group estimate over five dishes also has one observation row. The event stores the size of the group at entry. The observation stores how many vessels were sampled when known. Internal IDs do not imply that a physical vessel has been identified.

## Performed dates and times

The Shiny and MCP operations accept either a calendar date (`YYYY-MM-DD`) or a timestamp with an explicit offset in `occurred_at` and in time corrections through `replacement_at`. A date stays a date in the database and API. Passage, Additional seeding and Thaw preserve date-only episode starts in `started_on`.

Timed inputs use `YYYY-MM-DDTHH:MMZ` or a numeric offset such as `-05:00`. New values for `occurred_at`, `replacement_at`, `started_at` and `counted_at` are truncated to the minute and stored in UTC with a `:00Z` suffix. Existing timestamps retain their seconds. Re-entering the displayed minute does not create a correction. Audit timestamps such as `recorded_at` retain second precision.

The ordering key uses the lab day's lower boundary or the latest preceding relevant record on that day, including known start and count times. Insertion order resolves ties. Only ordering, consistency checks and chart positioning use this key. Day boundaries follow the lab time zone, including daylight-saving changes. Exact midnight remains distinguishable from an omitted time. Time corrections recalculate affected ordering keys in insertion order. Preview and commit reject a move beyond a later linked record with a known time.

## Planning in schemas 10 through 13

| Table | Meaning |
| --- | --- |
| `plans` | Stable ID, optional name and creation instant. An unnamed single item has its own plan. |
| `planned_groups` | Shared placeholder IDs with labels. They never create an inventory group or a lineage edge. |
| `plan_items` | Operation kind or task, optional notes, date and local wall time, plan ID and at most one actual or planned group ID. The date and time describe a schedule in the configured lab zone. Actual completion instants are UTC. Each completed operation references a unique event. A task has no event. |
| `plan_history` | Ordered item revisions with before and after snapshots, action, UTC instant, optional reason and optional copy source. The latest sequence drives the schedule refresh across Shiny sessions. |
| `plan_destinations` | Schema 11 adds ordered references from a scheduled passage to its proposed groups. Each placeholder appears at most once per passage. The original intent is preserved if the final labels change. |
| `plan_templates` | Schema 12 stores a name, JSON snapshot, creation and optional archive timestamps and a template change counter. Active names are unique. Rows store item kind, task title, notes, days from the first date, local time, group role and ordered destination roles. An absent offset means unscheduled. A role used as a destination maps to a planned group. |

Schema 13 adds nullable `plan_items.amounts_json`. The application exposes this object as `amounts` in item snapshots, history and template rows. An absent value leaves the record form unchanged. Existing rows have no planned quantities after migration.

- The item kind determines which fields apply. Vessel IDs refer to `vessels`. A collected volume retains its entered `volume_unit` (`mL` or `uL`).
- Passage `outputs` follow the order of `plan_destinations`. A null slot keeps subsequent quantities aligned. Without named destinations there is one slot. Each slot can include `quantity`, `vessel_id` and a paired `mode` and `dose`. Additional seeding has one slot.
- Freeze accepts `quantity`, `vials` and either `cells_per_vial` or both `wells_per_vial` and `confluence_pct`. The actual record retains its own values.

Postponement updates only the day and revision of each affected item in one transaction. Each change adds a `plan_history` entry with the number of days and optional reason. Template application creates a fresh plan with new item IDs and records the template name in the initial history entries. Free text is retained verbatim in the template, including any names the author typed.

Pending, completed and canceled are persisted states. Needs review flags a deferred group decision. Overdue is derived from the lab clock. Only a successful transaction publishes a group transfer or a new record link. The existing operation receipt stores a hash of any schedule choices so a replay cannot change them.

## Operation integrity

Writers use SQLite foreign keys, WAL, a five-second busy timeout and an immediate transaction. Preview persists the validated operation, expected revision and proposed changes. Commit validates again, writes the record and receipt and updates the change counter atomically. A repeated request for the same payload and revision returns its receipt. A reused key with a different payload or revision, a second key for a committed draft or a stale target returns `CONFLICT`. An expired or missing draft returns `DRAFT_UNAVAILABLE`. Input errors carry `VALIDATION_ERROR` and a field name.

The actor is `local_operator`. The channel is `shiny` or `mcp`; the client string is reported by the transport. A named performer is an optional operator entry. Each records provenance. Access control resides at the network boundary.

## Accession and observation conventions

- M1's midpoint accession creates an episode with optional start time and passage. A date-only start supports calendar-day display. Display defaults to America/New_York and accepts an IANA name through `CULTR_TZ`.
- Labels are unique among active groups. A passage can reuse a fully harvested parent's label for one successor. Other writes reject existing labels, including archived labels. An area without a source raises a warning. Quantities count occupied units. The UI and MCP accept one million units per group, up to 120 characters for most labels and 2,000 for notes.
- Observe records confluence as a percentage. Representative entry defaults to one sampled vessel. A group estimate may have an unknown sample count. Feed records the medium used. Free-text medium, treatment and location can later migrate to masters.
- Each Treat adds an event with its own ID, performed time and `event_details.operation.treatment`. The group revision advances. Repeated names remain separate. Older records can include `changes.previous_treatment` on disk. The first such entry in membership order preserves the initial condition, including an explicit null. New events omit this field.
- For Passage and Additional seeding, the original destination input in `operation.outputs` determines the initial treatment across the episode. Matching the child ID to its output position distinguishes an explicitly entered value from an automatic copy made by an older version. The original data stays on disk.
- For `list_cultures`, `initial_treatment` holds the starting metadata and `treatment_count` counts dated entries. `recent_treatments` contains up to two entries in descending performed time and insertion order. The legacy `treatment` field returns the latest label or the initial value when there are no events. Use `get_culture_history` for the full sequence.
- Administrative splits retain the episode, start and passage. Biological passage creates new destination episodes. Saved observations and feed records are append-only here. Schema 3 adds append-only corrections.

## Numerical conventions

`cell_counts()` accepts concentration in cells/mL and an optional full tube volume in mL. When both are known, total live cells equal live concentration times volume. With a total concentration, multiply by the supplied viability fraction to obtain live concentration first. Use 1 for `uncorrected_dilution` when the instrument has already corrected the reading. Unknown viability preserves quantities that can be computed. A positive live concentration at zero viability is rejected.

`split_allocation()` uses the actual number of harvested parents. At 1:r, one destination receives 1/r of one parent equivalent and 1/(harvested parents × r) of the reference pool. Five harvested dishes at 1:10 use 1/50 of the pool per destination. One harvested dish from a five-dish group uses 1/10 of its suspension. The fixed reference volume determines the dose. The available remainder determines whether another allocation fits.

## Schema 2 operations and provenance

| Table | Meaning |
| --- | --- |
| `suspensions` | One physical recovery with its own ID, collection event and time, harvested parent count, fixed reference mL and live cells, remaining fraction and revision. Measurement JSON preserves displayed input, calculation basis, outstanding dilution, optional sampling consumption, source device, time and formula version. Template JSON freezes the primary parent's conditions for later allocations. |
| `suspension_sources` | One row per actual source group with the harvested count and, when known, real unit ID. Separate physical recoveries use separate suspension IDs. |
| `allocations` | One row per destination group. Quantities are occupied units. Dose is a parent-equivalent ratio denominator or live cells per unit. Derived fraction, mL, live cells per unit and live cells/cm² refer to the fixed reference. |
| `group_relations` | Event, parent and child IDs with passage, split or identify relation type. Both directions are indexed. A child history returns its immediate parents. Earlier observations remain on the original group. History follows split and identify links back to the episode start. It includes earlier records and incoming links on that path, skipping transfers to other branches and their edits. The source group keeps all its own events. Later edits to those events appear with the original records. The owning group stays in `group_id`. `history_group_id` and `history_group_label` identify the branch at that point in history. |
| `identified_units` | Immutable ID, unique physical label, singleton group and identification time. A new biological episode can receive a new label. Administrative identification preserves the episode and removes one unit from the source. |
| `event_details` | Effective input and changes for treatments and branch events, children for branches, and optional initial live dose for accession. Correction events preserve previous and revised values. Committed operation drafts preserve original inputs. |
| `draft_versions` | Per-source revision snapshot for a pooled preview. Commit rechecks every source under the write lock. Follow-up seeding uses the suspension revision. |

Each passage increments a known parent passage by one. For an unknown parent, optional `destination_passage` sets the number on all new groups, including later seeding from the same suspension. The parent stays unknown. Omitting the number keeps both unknown. A cross-group pool requires a common line, vessel and known passage. Destination conditions default to the first selected parent's conditions at harvest and accept explicit overrides. Each passage destination has its own episode. Administrative splits share the source episode. Structural operations follow the existing event chronology. Observations cannot be backdated across a membership change. Repeat seeding targets a suspension, consumes zero additional source vessels and records the prior suspension revision.

A ratio-only entry may omit volume and counts. Shiny accepts and displays the volume taken for counting in µL. The MCP operation and stored measurement use `consumed_ml` in mL (1,000 µL = 1 mL). An omitted counting volume is distinct from an explicit zero. Specify an individual destination as one occupied unit with its own physical label. Register additional labeled destinations as separate rows.

Schema 4 allows target-only live-cell seeding. For live-cell mode, `dose` and `live_per_unit` represent the entered target. New allocation details identify its `live_basis` as `target`. For ratio mode the basis is `from_count`, and missing inputs leave the derived live count unknown. A live concentration supports required mL independently of total tube volume. Counter measurement version 2 retains per-mL readings even when whole-tube counts are unknown. UI density is rounded to the nearest whole cell/cm² at or above one, and to two significant figures below one.

An unknown `fraction_per_unit` or `available_fraction` is stored as SQL NULL. Checks still reject allocations that already exceed the known quantity, even when an earlier target has an unknown fraction. Shiny displays the seeding amounts and parent vessel counts. MCP retains the optional calculation results for existing callers.

## Schema 3 operations and provenance

| Record | Meaning |
| --- | --- |
| `counter_presets` | A unique name for a Shiny preset, optional counting volume in µL, dilution multiplier and optional counter or method. Applying a preset copies values into the form. The saved measurement uses its own snapshot in mL. |
| `frozen_stocks` | Immutable lot ID, optional unique label and location, freeze event FK, initial and remaining vials, tracking flag and revision. Contents may be unknown, `cells_per_vial` or `wells_per_vial` with `confluence_pct`. Unlabeled lots use SQL NULL. The displayed name includes the local freeze date and minute. Equal display names include distinct ID prefixes. |
| `thaw_draws` | Thaw event FK, stock FK, balance before draw, consumed vial count and destination group FK. Each draw from managed stock creates a new episode and a typed relation from the culture that supplied that stock. Vial count and destination vessel count are independent. |
| `harvest_samples` | Sample ID, optional unique label, event FK, material, count of source vessels and collected volume in mL. Missing labels use SQL NULL. The UI converts μL to mL before preview. `display_volume_unit` and `replacement_volume_unit` select `mL` or `uL` in the event details. The API always accepts `volume_ml` and `replacement_volume_ml` in mL. Volume is optional for both materials. Supernatant collection preserves source quantity. Cell harvest consumes the affected units. |
| `event_corrections` | Append order, corrective event and original event FKs, field name, previous and replacement JSON values and an optional reason. Audit time, channel and operator come from the corrective event. Index by target, field and sequence supports repeated amendments. |
| `effective_events`, `effective_observations` | Read views overlay the latest amendment on the original note or percentage. History exposes `original_note` and `original_confluence_pct`. Observations retain the original event ID, scope and number sampled. |
| `end` event | Stores an optional reason, ended/disposed disposition, affected units and source balance in event details. Reaching zero closes the group. Both dispositions are accessible in ended inventory. |

M3 uses the passage at freezing for thawed cultures and preserves unknown passage. One freeze uses one source group. A managed thaw draws from one stock and produces one destination group. Each draw has its own receipt. Destination medium, treatment and location describe the new culture and are optional. Preview binds the thaw to the stock revision. Other lifecycle operations bind to the group revision, including corrections after the group ends.

Repeated corrections target the original event. The service commits the audit row, current values, affected revisions and change counter together. The original request and all later edits remain available. For `correct`, supply `replacement_note`, `replacement_pct`, `replacement_at`, `replacement_volume_ml` or `replacement_text` according to the field. For `vial_contents` supply the same contents fields as `freeze`. To remove an optional value use `clear_value=true`. Observation and feed times stay within their original membership interval. The observation scope and lineage links remain fixed.

### Inventory ordering and split operations

- `get_culture_history.order` defaults to `asc` (oldest first). Use `desc` for newest first. Events with the same performed time follow insertion order in the selected direction. Ordering precedes pagination.

- `list_cultures.sort` accepts `last_observation_desc` (default), `last_observation_asc`, `time_since_start_desc` and `time_since_start_asc`. Unknown dates sort last. Labels and IDs break ties before pagination. A date-only start uses calendar days in the configured time zone.
- `split_group.outputs` accepts one or more destinations. Their quantities are deducted from the original group. It keeps its ID and label while any quantity remains. Consuming the whole source requires at least two destinations. The same Shiny form can submit `identify` for one physical label, including the last vessel.
- Schema 9 allows missing observation methods, collected volumes and edit reasons. A feed without a medium leaves the last recorded medium in the inventory. Previews warn when important details are missing. Supplied values still undergo validation.

### Inventory and reference edits

- `quantity`, `sampled_quantity` and `vials` accept `replacement_quantity`. The value describes the original event. Register and thaw quantities set initial membership. Freeze, collection and end quantities describe the affected vessels. Supernatant collection leaves active membership unchanged.
- `source_quantities` and `destination_quantities` take `replacement_quantities`, an ordered array of objects with one positive integer `quantity` per existing row. For a partial split the source absorbs the quantity difference and must retain at least one unit at the split. A full split preserves the destination total. Changes to pooled quantities or destination counts replay allocations through all subsequent draws on the suspension.
- `passage` takes `replacement_passage` or `clear_value`. The supplied `group_id` anchors the correction. Use an event owned by that group or the event that created it as a child. Follow parent-to-child links only. Passage and additional seeding add one. Thaw, split and identification preserve the number. Ancestors, siblings and unrelated pooled sources retain their values and revisions. When a downstream pool includes other sources, preview warns that destinations and subsequent seeding follow the corrected branch. Clearing is unavailable for a pooled source. Previous corrections remain in the history.
- Preview runs the inventory changes under a savepoint and rolls them back. Membership follows event insertion order, including backdated observations. Commit rechecks dependencies and applies the same changes in one transaction. `correction_groups` associates the correction with affected groups for history. `draft_dependencies` records data and reference versions to detect changes since preview.
- `edit_cell_line` and `edit_vessel` require `reference_id` and the full set of desired registration values. The edit reason is optional. Omitted optional values are cleared. The ID stays fixed. Vessel corrections refresh the stored unit and area-based density. `reference_edits` retains before and after values, reason, time, client and channel.


### External vial provenance

A thaw from outside the managed freezer uses the existing schema-3 thaw event and its `event_details` record. The episode holds the registered cell line, thaw time and nullable reported passage. The event records the optional source label, vials used, new culture group and occupied destination vessels. Its `changes.source_type` is `external`. Managed thaws continue to use `thaw_draws`, the stock revision and the source culture relation. Older managed thaw details may omit `source_type`. An external entry has no local parent, managed stock ID or remaining vial balance.
