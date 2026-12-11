# Data dictionary

Schema 4 applies the initial, branching, lifecycle and passage-record migrations in order. IDs are immutable random 128-bit identifiers encoded as lowercase hex. Labels and notes accept UTF-8. Missing values use SQL NULL. All timestamps with an exact time use UTC seconds. Calendar-only dates retain their original precision. [Migration files](../migrations)

| Table | Meaning and constraints |
| --- | --- |
| `schema_migrations` | One numbered migration, SHA-256 file digest and application timestamp. A changed migration, gap or future version stops startup. |
| `cell_lines` | ID, name, optional clone, source, note and registration time. The name and clone together identify a master entry. |
| `vessels` | ID, unique name, quantity unit (dish, occupied well or flask), optional area per unit in cm² and its source. The service requires area and source together. |
| `episodes` | ID, cell-line FK, `started_at` or `started_on`, precision (second, date, unknown), nullable passage and passage source. A missing passage is distinct from zero. The registration event identifies the initial group and its episode. |
| `culture_groups` | ID, episode and vessel FKs, display label, active quantity in vessel units, original medium, treatment, location, status and revision. A partial unique index enforces one active group per label. Ended groups retain their IDs at quantity zero. |
| `events` | ID, group FK, kind, performed and recorded times, actor, channel, client, optional named performer, quantity at entry, revision before the operation, note and medium. Group and performed time are indexed. Registration time records accession, including when the actual start is unknown. |
| `observations` | Event FK and primary key, confluence in percent, scope, optional sampled quantity, method and measured/estimate basis. Exactly one observation row represents one event. Confluence supports representative, group estimate and, for an identified singleton, individual. Pooled counts belong to the suspension. |
| `operation_drafts` | Draft ID, canonical normalized operation JSON, target revision, SHA-256 of operation and revision, creation and expiration. Drafts last 15 minutes. Expired uncommitted drafts are collected during the next preview. Committed drafts retain their input. |
| `operation_results` | Request ID primary key, unique draft FK, durable result JSON, commit time, actor, channel and client. The result identifies the entity and each created event. This table also audits master creation. |
| `change_state` | Singleton monotonically increasing version. Each new committed operation increments it in the same transaction. Shiny polls it for external writes. |

The latest observation and medium use performed time, with insertion order as a tie-breaker. A late-entered, earlier feed appears in history without replacing a later medium. The current list returns 50 groups by default, up to 100 per page. History and master reads use the same limit and offset contract. SQLite NOCASE uses ASCII case folding. Other UTF-8 text remains searchable by its original spelling.

A group of five unidentified dishes has one group row, one episode and quantity five. A group estimate over five dishes also has one observation row. The event stores the size of the group at entry. The observation stores how many vessels were sampled when known. Internal IDs do not imply that a physical vessel has been identified.

## Operation integrity

Writers use SQLite foreign keys, WAL, a five-second busy timeout and an immediate transaction. Preview persists the validated operation, expected revision and proposed changes. Commit validates again, writes the record and receipt and updates the change counter atomically. A repeated request for the same payload and revision returns its receipt. A reused key with a different payload or revision, a second key for a committed draft or a stale target returns `CONFLICT`. An expired or missing draft returns `DRAFT_UNAVAILABLE`. Input errors carry `VALIDATION_ERROR` and a field name.

The actor is `local_operator`. The channel is `shiny` or `mcp`; the client string is reported by the transport. A named performer is an optional operator entry. Each records provenance. Access control resides at the network boundary.

## Accession and observation conventions

- M1's midpoint accession creates an episode with optional start time and passage. A date-only start supports calendar-day display. Full timestamps accept seconds and an explicit UTC offset. Display defaults to America/New_York and accepts an IANA name through `CULTR_TZ`.
- Labels are unique among active groups. A passage can reuse a fully harvested parent's label for one successor. Other writes reject existing labels, including archived labels. Vessel area requires a stated source. Quantities count occupied units. The UI and MCP accept one million units per group, up to 120 characters for most labels and 2,000 for notes.
- Observe records confluence as a percentage. Representative entry defaults to one sampled vessel. A group estimate may have an unknown sample count. Feed records the medium used. Free-text medium, treatment and location can later migrate to masters.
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
| `group_relations` | Event, parent and child IDs with passage, split or identify relation type. Both directions are indexed. A child history returns its immediate parents. Earlier observations remain on the original group. |
| `identified_units` | Immutable ID, unique physical label, singleton group and identification time. A new biological episode can receive a new label. Administrative identification preserves the episode and removes one unit from the source. |
| `event_details` | Frozen input, changes and children for branch events, and optional initial live dose for accession. Original source balances and pooled readings remain available through history. |
| `draft_versions` | Per-source revision snapshot for a pooled preview. Commit rechecks every source under the write lock. Follow-up seeding uses the suspension revision. |

Each passage increments a known parent passage by one. Unknown passage stays unknown. A cross-group pool requires a common line, vessel and known passage. Destination conditions default to the first selected parent's conditions at harvest and accept explicit overrides. Each destination row defines a new episode/group for passage; rows in an administrative split share the source episode. Structural operations follow the existing event chronology. Observations cannot be backdated across a membership change. Repeat seeding targets a suspension, consumes zero additional source vessels and records the prior suspension revision.

A ratio-only entry may omit volume and counts. Shiny accepts and displays the volume taken for counting in µL. The MCP operation and stored measurement use `consumed_ml` in mL (1,000 µL = 1 mL). An omitted counting volume is distinct from an explicit zero. Specify an individual destination as one occupied unit with its own physical label. Register additional labeled destinations as separate rows.

Schema 4 allows target-only live-cell seeding. For live-cell mode, `dose` and `live_per_unit` represent the entered target. New allocation details identify its `live_basis` as `target`. For ratio mode the basis is `from_count`, and missing inputs leave the derived live count unknown. A live concentration supports required mL independently of total tube volume. Counter measurement version 2 retains per-mL readings even when whole-tube counts are unknown. UI density is rounded to the nearest whole cell/cm² at or above one, and to two significant figures below one.

An unknown `fraction_per_unit` or `available_fraction` is stored as SQL NULL. Checks still reject allocations that already exceed the known quantity, even when an earlier target has an unknown fraction. Shiny displays the seeding amounts and parent vessel counts. MCP retains the optional calculation results for existing callers.

## Schema 3 operations and provenance

| Record | Meaning |
| --- | --- |
| `frozen_stocks` | Immutable lot ID and unique label, storage location, freeze event FK, initial and remaining vials, tracking flag and revision. The freeze event identifies the source group and records the affected vessel count. An individual label represents a single physical vial. Grouped vials have no invented identities. |
| `thaw_draws` | Thaw event FK, stock FK, balance before draw, consumed vial count and destination group FK. Each draw from managed stock creates a new episode and a typed relation from the culture that supplied that stock. Vial count and destination vessel count are independent. |
| `harvest_samples` | Labeled sample, event FK, material, count of source vessels and collected volume in mL. Supernatant requires volume. Its source group retains its quantity. Cell harvest consumes the affected units. |
| `event_corrections` | Append order, corrective event and original event FKs, field name, previous and replacement JSON scalars, and required reason. Audit time, channel and operator come from the corrective event. Index by target, field and sequence supports repeated amendments. |
| `effective_events`, `effective_observations` | Read views overlay the latest amendment on the original note or percentage. History exposes `original_note` and `original_confluence_pct`. Observations retain the original event ID, scope, number sampled and observation time. |
| `end` event | Stores the reason, ended/disposed disposition, affected units and source balance in event details. Reaching zero closes the group. Both dispositions are accessible in ended inventory. |

M3 uses the passage at freezing for thawed cultures and preserves unknown passage. One freeze uses one source group. A managed thaw draws from one stock and produces one destination group. Each draw has its own receipt. Destination medium, treatment and location describe the new culture and are optional. Preview binds the thaw to the stock revision. Other lifecycle operations bind to the group revision, including corrections after the group ends.

Correcting a number or note keeps the original and every amendment. Repeated corrections target the original event. Supported corrections leave quantity and provenance unchanged. Counts, event times, scope and biological relations are protected because editing them can affect descendants. The service has no event deletion operation. Each committed change advances the same counter used by the Shiny inventory, history and frozen stock views.


### External vial provenance

A thaw from outside the managed freezer uses the existing schema-3 thaw event and its `event_details` record. The episode holds the registered cell line, thaw time and nullable reported passage. The event records the source label, vials used, new culture group and occupied destination vessels. Its `changes.source_type` is `external`. Managed thaws continue to use `thaw_draws`, the stock revision and the source culture relation. Older managed thaw details may omit `source_type`. An external entry has no local parent, managed stock ID or remaining vial balance.
