# Data dictionary

Schema 1 is defined by [001_initial.sql](../migrations/001_initial.sql). IDs are immutable random 128-bit identifiers encoded as lowercase hex. Labels and notes accept UTF-8. Missing values use SQL NULL. All timestamps with an exact time use UTC seconds. Calendar-only dates retain their original precision.

| Table | Meaning and constraints |
| --- | --- |
| `schema_migrations` | One numbered migration, SHA-256 file digest and application timestamp. A changed migration, gap or future version stops startup. |
| `cell_lines` | ID, name, optional clone, source, note and registration time. The name and clone together identify a master entry. |
| `vessels` | ID, unique name, quantity unit (dish, occupied well or flask), optional area per unit in cm² and its source. The service requires area and source together. |
| `episodes` | ID, cell-line FK, `started_at` or `started_on`, precision (second, date, unknown), nullable passage and passage source. A missing passage is distinct from zero. The registration event identifies the initial group and its episode. |
| `culture_groups` | ID, episode and vessel FKs, unique display label, positive active quantity in vessel units, original medium, treatment, location, status and revision. An index supports active-group listing. M1 creates active groups only. |
| `events` | ID, group FK, kind, performed and recorded times, actor, channel, client, optional named performer, quantity at entry, revision before the operation, note and medium. Group and performed time are indexed. Registration time records accession, including when the actual start is unknown. |
| `observations` | Event FK and primary key, confluence in percent, scope, optional sampled quantity, method and measured/estimate basis. Exactly one observation row represents one event. Schema vocabulary reserves individual and pooled scopes for appropriate future targets. M1 confluence entry supports representative and group estimate. |
| `operation_drafts` | Draft ID, canonical normalized operation JSON, target revision, SHA-256 of operation and revision, creation and expiration. Drafts last 15 minutes. Expired uncommitted drafts are collected during the next preview. Committed drafts retain their input. |
| `operation_results` | Request ID primary key, unique draft FK, durable result JSON, commit time, actor, channel and client. The result identifies the entity and each created event. This table also audits master creation. |
| `change_state` | Singleton monotonically increasing version. Each new committed operation increments it in the same transaction. Shiny polls it for external writes. |

The latest observation and medium use performed time, with insertion order as a tie-breaker. A late-entered, earlier feed appears in history without replacing a later medium. The current list returns 50 groups by default, up to 100 per page. History and master reads use the same limit and offset contract. SQLite NOCASE uses ASCII case folding. Other UTF-8 text remains searchable by its original spelling.

A group of five unidentified dishes has one group row, one episode and quantity five. A group estimate over five dishes also has one observation row. The event stores the size of the group at entry. The observation stores how many vessels were sampled when known. Internal IDs do not imply that a physical vessel has been identified.

## Operation integrity

Writers use SQLite foreign keys, WAL, a five-second busy timeout and an immediate transaction. Preview persists the validated operation, expected revision and proposed changes. Commit validates again, writes the record and receipt and updates the change counter atomically. A repeated request for the same payload and revision returns its receipt. A reused key with a different payload or revision, a second key for a committed draft or a stale target returns `CONFLICT`. An expired or missing draft returns `DRAFT_UNAVAILABLE`. Input errors carry `VALIDATION_ERROR` and a field name.

The actor is `local_operator`. The channel is `shiny` or `mcp`; the client string is reported by the transport. A named performer is an optional operator entry. Each records provenance. Access control resides at the network boundary.

## Reversible M1 assumptions

- M1's midpoint accession creates an episode with optional start time and passage. A date-only start supports calendar-day display. Full timestamps accept seconds and an explicit UTC offset. Display defaults to America/New_York and accepts an IANA name through `CULTR_TZ`.
- Culture labels are unique. Vessel area requires a stated source. Quantities count occupied units. The UI and MCP accept one million units per group, up to 120 characters for most labels and 2,000 for notes.
- Observe records confluence as a percentage. Representative entry defaults to one sampled vessel. A group estimate may have an unknown sample count. Feed records the medium used. Free-text medium, treatment and location can later migrate to masters.
- Separate episode and group identities will support administrative splits retaining start and passage. M2 will add actual use, biological relationships, optional individual identities and suspension allocation. Counter and allocation formulas are pure functions only in M1. Saved observations and feed records are append-only here. Corrections are a later milestone.

## Numerical conventions

`cell_counts()` accepts concentration in cells/mL and the full represented suspension volume in mL. With a live concentration, live cells equal concentration times volume. With a total concentration, multiply by the supplied viability fraction to obtain live concentration first. Only the outstanding dilution factor belongs in `uncorrected_dilution`; use 1 for a corrected instrument reading. Unknown viability preserves quantities that can be computed. A positive live concentration at zero viability is rejected.

`split_allocation()` uses the actual number of harvested parents. At 1:r, one destination receives 1/r of one parent equivalent and 1/(harvested parents × r) of the reference pool. Five harvested dishes at 1:10 use 1/50 of the pool per destination. One harvested dish from a five-dish group uses 1/10 of its suspension. The fixed reference volume determines the dose. The available remainder determines whether another allocation fits. These functions do not create passage or seeding records in M1.
