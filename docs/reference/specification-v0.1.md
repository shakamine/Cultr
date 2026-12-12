# Cell culture management Shiny app

English implementation reference for the December 11, 2026 handoff, version 0.1. The sections follow the original handoff. **Decided** requirements take precedence over earlier conversations. **Recommended** designs can change with a recorded ADR. **Verify** items require evidence from the actual environment. Read the [roadmap and acceptance matrix](roadmap.md) for milestone boundaries and the [data dictionary](../data_dictionary.md) for current storage details.

## 0. Purpose and decisions

**Passage recording clarification, December 11, 2026.** Record each distribution, including an entered live-cell target when the count is unknown. Missing measurements produce a warning for an unverified target and leave unsupported quantities unknown. Tube volume is optional. The operator-facing forms omit liquid balances. A fully harvested parent can pass its display label to one successor with a separate ID and episode. The current storage and calculation rules are documented in the [data dictionary](../data_dictionary.md).

Begin at the current-cultures list. Select a culture and record daily work with few inputs. History and provenance follow from those operations. The first release runs in a single lab, for one operator, on a trusted intranet. Shiny Server is the main deployment, with local launch supported. Unify routine startup, shutdown and upgrades. One-time setup and auxiliary processes are acceptable.

Prioritize the active list, observation, feed, passage, groups, counter input and external MCP reads and writes. A group normally stores only a label and a vessel count. Actual physical identification may begin at registration or later. Standard seeding quantities use live cells. Confluence is a separate metric. Preserve the scope and independence of observations throughout a group's history.

## 1. Release scope

M0–M4 together form the initial release. Maintain minimal masters for lines/clones, vessels, media, treatments and locations. Allow accession of an ongoing culture. Daily records ultimately include observation, feed, passage, group split, treatment, cell or supernatant collection, termination and disposal. Freeze/thaw records connect source cultures to vials or vial groups, counts, storage locations and destinations. A detailed freezer map is optional. Support transaction safety, duplicate protection, correction history, backups and restoration. The UI must reflect external writes.

Defer lineage graphs, historical curve comparison, growth estimation, culture plans, protocol output and AI review. Keep future multi-user support possible. Initial scope excludes login, OAuth, user administration, roles, multiple labs, cloud synchronization, offline merge, image analysis, custom model editors, chat and arbitrary SQL/R execution. Add tables and screens as their workflows become usable.

## 2. Operator workflow

Show one row or grid card per active group. Default to the list and remember the layout in the browser. Switching layouts preserves search, sort order, pagination and selected group. Expand identified units or history on demand. Display the label, searchable cell line/clone, nullable passage and its provenance, vessel type and occupied quantity, medium, treatment, location, elapsed time since seeding/thawing, status and the latest observation with unit, scope and date. Frozen inventory is a separate view. Internal IDs remain stable as display labels change. Long notes belong in details. Use English UI, code comments, logs and test output. Accept UTF-8 labels and notes.

For passage, choose all parents, a count or identified units. State whether several parents are collected separately or physically pooled. Enter recovery and optional counting, then enter one destination row per condition with vessel, quantity and seeding instruction. Reuse applicable values. Preview the source consumption, remaining parents, destination quantities and conditions, required live cells, suspension volume and warnings. After save, return to current groups and the recorded history.

Order cultures by last observation (newest first by default) or elapsed time in either direction. Use the latest eligible pre-split or pre-identification observation for both display and sorting. Start history with the oldest record, keep events on the selected branch and allow a one-step return when browsing ancestors. Warn at preview when important optional context is missing. Preserve validation of identity, inventory, chronology and operation-specific constraints.

Allow accession with unknown ancestry, passage or start. With an unknown parent passage, allow the operator to supply the destination number during passage. Keep registration time separate from seeding time. Preserve day-only precision for historical dates. Corrections must retain the original value, replacement, any supplied reason and recording time. Protect descendants from destructive edits. If a correction's downstream impact cannot be handled, restrict that operation explicitly.

## 3. Episodes, groups, provenance and scope

An episode spans a biological start (seeding or thawing) through passage or termination. A group is a set of like-condition vessels within that episode.

| Operation | Episode and quantity semantics |
| --- | --- |
| Passage/reseed | Create new destination episodes. Link the actual source groups and quantities used. Unused parents continue. |
| Thaw | Start a new episode linked to the source vial or vial group. |
| Administrative split | Redistribute quantity within the same episode. Preserve passage and start time. Keep any unassigned vessels in the original group. End the group when all vessels move to successors. Include individual identification in the Split form. |
| Identification | Track real labels from their identification time. Split identified members into a new group when appropriate. |
| Feed, observe, treat | Record an event or condition change within the episode. Represent reseeding separately when treatment includes it. |
| Cell collection | End only consumed units. The unused remainder can continue. |
| Supernatant collection | Record sample provenance and volume. The cultured vessels continue. |

Represent biological and administrative relations with distinct types. Use a relation table allowing multiple parents. For five unidentified dishes, store one group with quantity five. After consuming one unidentified dish, record the group-level source and quantity one, leaving four. Splitting those four into two groups of two preserves their combined quantity. Do not generate dish IDs 1–5. Earlier group history can be referenced by a later identified unit but remains group history. With plates, count used wells. The plate ID is physical placement. Store well positions only when known.

Distinguish individual, representative, group estimate and pooled observations, with a sampled quantity where known. An estimate over five dishes is one observation. One representative dish at 60% is one reading. Only separately measured units can generate separate individual measurements. Freeze the original target and scope across subsequent splits.

Batch handling does not imply physical pooling. A pooled suspension has its own identity, actual source groups, counts used and identification status. Several destination conditions can share the same single counter reading. Exclude mixed cell lines or incompatible passages from routine pooling. Do not silently average unlike vessels.

## 4. Counter inputs and calculation rules

Accept scientific notation. The primary inputs are live or total concentration in cells/mL, full represented suspension volume in mL and optional viability in percent. Secondary modes may accept live plus dead concentrations or total/live/dead cell numbers explicitly representing the entire suspension. Counts from a counter's sampled field require a known sampled volume before extrapolation. Keep secondary modes out of the main form until needed.

Let V be full suspension volume, v be viability divided by 100 and C be concentration after outstanding dilution correction. For live input, Nlive = Clive × V, Ctotal = Clive / v when v > 0, Cdead = Ctotal − Clive. Multiply the concentrations by V for total and dead numbers. For total input, Clive = Ctotal × v and Cdead = Ctotal × (1 − v). Multiply each concentration by V for its cell number. With unknown viability, live input still gives Nlive and total input gives Ntotal. At zero viability do not invert a live reading. Reject positive live concentration paired with zero viability. Example: 1.2E6 live cells/mL in 5 mL at 80% gives 6E6 live, 7.5E6 total and 1.5E6 dead cells.

Store original reading, unit, mode, measurement time, optional method/instrument and formula version. Apply only outstanding dilution. A corrected instrument display uses factor one. The full volume represents the suspension, independent of slide volume. Track optional sampling consumption separately from volume available for seeding. Zero and missing have different meanings.

Require nonnegative concentrations and numbers, positive volume and 0–100% viability. If multiple readings are supplied, retain the chosen calculation basis and original displays. Distinguish rounding discrepancies from material inconsistencies using explicit tested tolerance settings.

## 5. Seeding by live cells and split ratio

Use live cells per dish or occupied well. Where area is known, also express live cells/cm². Use the vessel master's documented area. A vessel name or nominal diameter cannot establish growth area. Multiply each dose by the number of destinations and sum across output rows. Calculate required mL when concentration supports it. Leave unknown values missing.

**Decided:** 1:r assigns 1/r of the recovered cells from one parent-dish equivalent to one destination. Let P be the number actually harvested, Vref the fixed homogeneous reference volume and Nlive,ref its total live count.

```text
parent equivalents per destination = 1/r
fraction of reference pool per destination = 1/(P*r)
mL per destination = Vref/(P*r)
live cells per destination = Nlive,ref/(P*r)
```

Harvesting one of five uses P=1. Pooling all five uses P=5. Separate recoveries use their own references. Five pooled dishes, 10 mL, 5E6 live cells and 1:10 give 0.2 mL and 1E5 live cells per destination. Six destinations use 1.2 mL and 6E5 live cells. The next identical aliquot remains 0.2 mL even after the first draw leaves 9.8 mL.

Keep reference and available volume separate. Fix the reference after final resuspension and counting. A subsequent dilution or mixture requires a new explicit state or an unsupported-operation restriction. A pooled parent equivalent is an average, without individual dish measurements. Do not assume a vessel-area correction when mixing unlike parents. The default is compatible source vessels and lines. For unlike sizes, prefer live-cell specification. A dish-to-well ratio keeps its parent-equivalent meaning. Never derive cell count or child confluence from coverage alone. Reject over-allocation. Validate what can be checked without counting and disclose unavailable estimates.

## 6. Storage, time and integrity

Use SQLite on persistent local disk, with DBI/RSQLite and shared R functions. Place DB files outside release directories and live network/sync folders. Separate stable IDs from labels. Use SQL NULL for missing data. Store exact instants in UTC and configure display time zone, initially America/New_York. Maintain current state and immutable historical snapshots without requiring complete event sourcing.

| Concept | Data to retain |
| --- | --- |
| Line/clone and vessel | Stable master IDs, name, clone, source and notes; vessel unit and culture area with source. |
| Episode and group | Line, biological start and precision, passage, start event; group ID, episode, label, vessel, active quantity, conditions, status and revision. |
| Identified unit | Real ID, identification start, group membership history. |
| Event and target | Operation, performed/recorded time, channel, target quantity, identification and target revision at the event. |
| Observation | Original value, unit, method, scope, target, time and measured/derived/estimated basis. |
| Suspension and measurement | Sources and actual counts harvested, reference volume, original counter values, calculated results and available balance. |
| Allocation and relationships | Parent, child, suspension, event, amount, relation type and provenance precision. |
| Frozen stock | Count, identification status, storage, source and thaw use. |
| Draft and audit | Proposed changes, request ID, payload hash, target revisions, committed state, correction trail. |
| Schema and change versions | Numbered migrations, applied versions and transactional change counter. |

Commit one complete operation atomically. Avoid external calls while holding a DB transaction. Replay of the same request ID and payload returns the original result. A different payload with the same ID fails. Reject stale previews, including conflicts between two tabs. Preserve history on correction. Use consistent SQLite backups (e.g. online backup), with first-use, pre-update and routine backup instructions plus a restore test on a separate DB.

## 7. Architecture and external tools

Use Shiny for normal operation. Keep service, domain, storage, UI and integration responsibilities distinct. First verify MCP on the Shiny app's own HTTP listener. A development package such as shinymcp requires compatibility testing. If colocation fails, use a small same-host MCP process sharing the same R service and common lifecycle. A blocking MCP server does not belong in a Shiny reactive handler. Stdio is useful for same-host clients. Verify the actual remote client route separately. An independent REST API needs a demonstrated requirement. Pin tested dependencies and record the transport decision in an ADR.

Offer bounded current list/search, group history, reference data, operation preview, explicit commit and request-result lookup. Return structured, versioned fields and units. Use stable error codes such as VALIDATION_ERROR, CONFLICT and INSUFFICIENT_QUANTITY. Preview returns a draft ID, changes, calculations and warnings. Commit checks the stored revisions and request ID. The MCP client must invoke ordinary tools and recover confirmed writes without a browser. UI embedding is optional. Reflect external commits through a DB change counter, for example with reactivePoll.

Preview and commit help prevent mistakes. They do not authenticate a person or prove human approval. Document client confirmation settings for consequential writes. Later, a stronger deployment may require approval in Shiny.

## 8. Trust boundary

Network operations owns network isolation and verification of reachability across LAN, VPN and external boundaries. Application acceptance covers the listener configuration and request validation below.

Local default is 127.0.0.1. Limit server access to the trusted intranet or management devices. Every device/process that can reach the endpoint may read and write. Validate Host and Origin, bound body sizes and page sizes, disable unnecessary CORS and validate inputs on both channels. MCP recommends authentication; this initial deployment deliberately relies on restricted reachability. Expanding access requires authentication first. Record fixed actor local_operator, input channel, reporting client and optional named experimenter separately. Future authenticated identities should enter via call context. Avoid names in primary keys or derived file paths. Publish only allowlisted operations. Exclude arbitrary SQL, R, shell and file access.

## 9. Future extensions

### M5 lineage presentation

**Decided, December 12, 2026.** Start with a horizontal Timeline, oldest to newest from left to right. The View control switches between Timeline and Family tree. Preserve the selected group ID, scope, event filters and Back history in both directions. In the tree, show each group once with its parents above it. Connect each contributing parent to a pooled destination. Display a short record ID for repeated names. Keep the selected node visible when switching to a large tree.

Generate both views from typed relations. A graph database is unnecessary for the current list.

- **Navigation.** Each active or ended culture row and each History heading, including source history, opens a dedicated Lineage page for that exact group ID. Select a different group in either view to make it the target of History. Preserve the selection, view settings and navigation trail on a round trip. When a group falls outside the current inventory page, open its history in a dialog and keep the inventory filters intact.
- **Ancestors** is the initial scope. Include the selected group and every recorded path to its sources, including all contributors to a pool. Follow stable IDs even when a child reuses its parent's label. Omit transfers to other branches and later events on a source that continued after the relevant transfer.
- **Family** expands either view to include related branches and descendants. Changing scope keeps the selected group and its event filters.
- **Lineage events** are the only events visible by default. Show recorded origins, passage and additional seeding, pooling, freeze through frozen stock to thaw, and group endings. Distinguish Split and Identify from biological transfers. Both preserve the original episode. Respect unknown or date-only starts.
- **Observation** (`observe`) and **Medium change** (`feed`, shown as Feed in History) are independent switches, both off initially. Allow either, both or neither. Show enabled events at their effective performed times on the original group, within the displayed branch and time interval. Keep corrected values and original observation scope. A reading before a split appears once on its source. Turning a switch off hides only that event type. These filters apply to Lineage only.

### Later extensions

Store plans separately from actual operations. A plan must not mutate quantities or provenance. Confirm execution, then compare actual and planned values. Use lab templates for printable protocols, with possible later DOCX output.

Start comparisons with historical measured curves under comparable line, conditions, start type, initial density and method. Repeated readings of one culture are dependent. For an initial reusable growth model, use effective lag plus exponential growth: D(t) = D0 × 2^(max(0,t−L)/Td), with adherent-cell density in live cells/cm², lag L and doubling time Td. Near saturation, restrict extrapolation. Preserve model type and parameter version for later logistic models. Store source record IDs, estimates versus manual inputs, conditions, metrics and validity ranges. Seeding and thawing can have separate lag parameters. Two sparse observations cannot identify both lag and doubling time. Allow transfer between vessels with warnings for density extrapolation, predicted density beyond observed support, vessel/medium/treatment transfer or inadequate area/count/calibration. Confluence growth is distinct from cell doubling time. Preserve pool/scope and measured/derived distinctions. Model updates cannot overwrite evidence.

Keep AI review separate from MCP operation entry. Numerical analysis belongs in R. Export a bounded snapshot with evidence IDs, scope, conditions, derivatives and analysis version. Save interpretations, alternatives and limitations separately. A future Codex CLI review needs working server-user CLI, credentials and network access. Noninteractive structured output is a candidate. Prefer supplying an extract and running off the UI thread, possibly with ExtendedTask and an actual asynchronous worker. The first release needs no general CLI job queue. For local OpenAI-compatible models configure endpoint, model, timeout and output capabilities. A local client may still send to an external model. Verify that review processes cannot write the production DB.

## 10–12. Implementation sequence and acceptance

The [roadmap](roadmap.md) includes the original milestones, first-session remit, scenario, A01–A26 acceptance criteria and planned M5 checks. Start with environment/repository inspection and M0 before building features. Test numerical and service behavior first. Keep production data, backups and secrets out of Git. Supply README, ADR, data dictionary, pinned dependencies, numbered migrations, synthetic fixtures, MCP configuration, local/server instructions and executed results. Each milestone report should identify delivered scope, executed checks, unverified environments, departures and next work. Record reversible assumptions and preserve the decided biological meanings.

## 13. Technical references from the handoff

These are implementation candidates, not guarantees of compatibility. Recheck the deployed release before relying on a candidate.

- S1–S2: [shinymcp endpoint](https://jameshwade.github.io/shinymcp/reference/mcp_endpoint.html) and [changelog](https://jameshwade.github.io/shinymcp/news/index.html).
- S3: [mcptools server](https://posit-dev.github.io/mcptools/reference/server.html).
- S4–S5: [SQLite appropriate uses](https://www.sqlite.org/whentouse.html), [network storage](https://sqlite.org/useovernet.html), [backup API](https://www.sqlite.org/backup.html).
- S6–S7: [Shiny reactivePoll](https://shiny.posit.co/r/reference/shiny/latest/reactivepoll.html), [MCP HTTP transport](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http).
- S8–S10: [Codex noninteractive mode](https://learn.chatgpt.com/docs/non-interactive-mode), [Codex MCP](https://learn.chatgpt.com/docs/extend/mcp?surface=cli), [Shiny ExtendedTask](https://shiny.posit.co/r/reference/shiny/latest/extendedtask.html).
