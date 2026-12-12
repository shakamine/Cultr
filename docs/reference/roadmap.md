# Cultr roadmap and acceptance matrix

Read the [English v0.1 specification](specification-v0.1.md) for definitions and the [verification record](../verification.md) for tested behavior. A requirement in this roadmap describes the target. Check migrations, tests and the verification record for its implementation status. A new checkout needs only this repository to restore dependencies and run the synthetic scenarios. Follow the [README](../../README.md) from the project root.

| Stage | Work | Exit evidence |
| --- | --- | --- |
| M0 | Inspect repo, R, Shiny, SQLite, Codex and host. Establish storage and probe colocated HTTP MCP or document the same-host fallback. | Real Codex discovery, read, preview and commit without a browser; SQLite recovery, Shiny display, app subpath and idle reconnect. Verify the allowlist and replay. Record unavailable environments separately. |
| M1 | Line/vessel masters, accession, current list, observation, feed, history and first migration. | Register five unidentified dishes, observe once, restart and recover the same scope and quantity. |
| M2 | Partial passage, counts, seeding by live cells or split ratio, group split, treatment and identification. | Complete the branching scenario below with conserved quantities and provenance. Exercise UI and MCP using the same service. |
| M3 | Freeze/thaw, cell and supernatant harvest, end/dispose, corrections, backup/restore and external change notification. | Preserve origins and quantities, recover after errors and restoration, and explain restricted operations. |
| M4 | Operational acceptance on local and Shiny Server, multiple tabs, MCP replay, HTTP request checks and upgrade procedures. | Initial acceptance suite and repeatable deployment/runbook with explicit verification boundaries. |
| M5 | [Lineage](specification-v0.1.md#m5-lineage-presentation) with a horizontal timeline and a selectable family tree. | Verify A27–A32 locally, including selection, event filters and navigation in both views. |

**Current handoff, December 11, 2026.** M0 through M3 are deployed on the shared Shiny Server. M4 local and shared-server operational drills passed for competing browser updates, MCP replay and recovery at the original URL. A24 covers the application's Host and Origin checks. Network operations owns reachability controls and their verification. Local schema 9 combines partial splits and individual identification in one form, orders cultures by observation or elapsed time and accepts a reported destination passage when the parent number is unknown. Preview warns about missing optional details. Passage corrections apply to the selected group and its descendants. History shows earlier events across splits and identification, with a summary for the selected destination and expandable details. Inventory corrections, reference edits, date-based frozen stock names and selectable cell count formats are available locally. A future Help page will explain the Scope / quantity and Entry columns. See the [M4 results and remaining limits](../../README.md#m4-verification-and-remaining-limits) and the [update and recovery instructions](../../README.md#shiny-server-deployment).

After M5, add planning/protocols, historical comparisons, growth prediction and external AI review in stages. Preserve evidence and provenance at each stage. The first Codex session was scoped to M0 and the first M1 workflow. Use the current milestone request for subsequent work.

## Branching scenario

Register G01 as five like-condition 10 cm dishes seeded with 5E5 live cells each. Assign no individual IDs. Two days later passage one unidentified dish into the wells actually used on a six-well plate. Leave four G01 dishes active. Give the child wells a new episode. Administratively divide the remaining four into G02 and G03 with two each. Preserve their original episode, seeding time and passage. Record the distinct treatments Plasmid A and Plasmid B as condition labels. Earlier observations retain their original target. After restart check quantities, conditions, biological provenance and administrative links.

| ID | Acceptance criterion |
| --- | --- |
| A01 | One of five passaged leaves four and an unspecified parent dish. |
| A02 | Splitting four into two plus two or moving two while keeping two in the source preserves quantity, passage and seeding time. |
| A03 | Mid-episode identification starts individual history at identification. Earlier readings remain group-scoped. |
| A04 | Three occupied wells on a six-well plate count as three culture units. |
| A05 | One representative reading for five dishes stays one independent observation. |
| A06 | Live 1.2E6/mL, 5 mL, 80% gives 6E6 live, 7.5E6 total, 1.5E6 dead. |
| A07 | Total 1.5E6/mL at the same volume and viability gives identical results. |
| A08 | Missing or zero viability yields only supported values. Reject contradictions. |
| A09 | Apply only outstanding dilution. Keep an instrument-corrected display unchanged. |
| A10 | Five pooled parents, 10 mL, 5E6 live and 1:10 give 0.2 mL and 1E5 live per destination. |
| A11 | Six such destinations use 1.2 mL and 6E5 live cells. |
| A12 | A subsequent identical aliquot still uses 0.2 mL. |
| A13 | Excess parent use or excess allocation is rejected atomically. |
| A14 | The UI and MCP produce the same calculation, validation and stored structure with channel provenance. |
| A15 | Same request and payload commits once. Different payload with the same ID fails. |
| A16 | A concurrent change after preview requires a new preview. |
| A17 | A mid-save failure rolls back parents, children, relations and history. |
| A18 | MCP commits refresh Shiny and the receipt remains retrievable. |
| A19 | Supernatant collection continues the culture; full cell recovery ends only the affected units. |
| A20 | Partial thaw preserves vial balance and links the new culture. |
| A21 | Correcting an observation retains its original and any supplied reason, including after a split. |
| A22 | Protect a passage with descendants against simple deletion. |
| A23 | Restore to a different DB and compare quantities, provenance, history and schema version. |
| A24 | Reject requests with an invalid Host or Origin. |
| A25 | Connect without a browser and reconnect after idle worker shutdown. Report untested environments. |
| A26 | Preserve unknown passage and date-only start without inventing zero or a precise time. |

Prioritize scenario and invariant tests over a coverage percentage. Keep test databases separate from operational records.

## M5 lineage acceptance

Use local Shiny with synthetic data. Include a pre-split observation, a medium change, a continuing parent, a sibling and a destination that reuses a label.

| ID | Acceptance criterion |
| --- | --- |
| A27 | Open Lineage on a descendant. The timeline starts in Ancestors with only lineage events. Exclude sibling transfers and later events on the continuing parent. |
| A28 | Exercise all four combinations of Observation and Medium change. Each toggle affects only its own events. Keep the same lineage links, selected group and History records throughout. |
| A29 | Switch to Family and back. Keep both filter settings and the selection. Verify that a corrected pre-split observation appears once on the original group with its original scope when enabled. |
| A30 | Follow a reused label, Split, Identify, pooled passage with multiple sources, additional seeding and freeze/stock/thaw. Check the actual source links, episode boundaries and date precision. |
| A31 | Switch between Timeline and Family tree in either direction. Preserve the selected group ID, scope, both event settings and Back history. Keep the selected node visible even if the tree requires scrolling. |
| A32 | Open the dedicated Lineage page from active and ended culture rows and History. Switch to the history of a same-label parent outside the filtered list, then return to Lineage. Verify group IDs, filter settings, Back and the original inventory search. |
