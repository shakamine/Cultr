# M36 · Seeding density across Cultr

Design review of the 6.4.0-dev code at `54017c4`. The notes below describe that baseline. Version 6.5.0-dev implements direct targets in schema 3. See the [data dictionary](../data_dictionary.md) for the stored fields. Earlier builds cannot edit the new units reliably. Use the current build for writing and keep a backup before any downgrade.

## Input rule

Choose the density unit from the **destination** culture mode for Passage or the **new group** for registration. Keep live cells per vessel available in both modes. Passage also offers split ratio. Derive Passage defaults from the source using existing inheritance rules, allow changes per destination and support mixed outputs of a single Passage.

| Destination | Density target | To derive live cells per vessel | If the conversion factor is missing |
| --- | --- | --- | --- |
| Adherent | Live cells/cm² | Use the selected vessel's recorded culture area. | Retain the target. Leave the derived count and dependent amounts unknown. |
| Suspension | Live cells/mL | Use the destination volume per vessel at seeding. | Retain the target as today. Leave the derived count and dependent amounts unknown. |

Keep the entered method, dose and unit together. Switching between modes must never reinterpret a value. The prototype retains separate draft values and uses only the active one. A method with a blank dose is still a valid plan. An unknown value, a measured zero and an omitted target have different meanings.

## Findings and proposed changes

| Surface | Current code and implications |
| --- | --- |
| Plans and reuse | [Planned fields](../../src/plan_amounts.R) whitelist the method and dose but omit culture mode. [History reuse](../../src/history_plan.R) copies that whitelist. Add an explicit destination mode when chosen, including for ratio and per-vessel entries. Preserve implicit defaults for existing plans. Update [the editor](../../src/plans_amounts.js), its duplicate and reorder paths and the saved item summary. |
| Copy values | [Plan transfer](../../src/plan_record_ui.R) sets Suspension for an mL target on existing tabs. [New tabs](../../src/branch_ui.R) handle it separately. Apply the same rules to matching, blank and newly created destinations, including a change back to Adherent. Preserve manual values for unspecified fields. Review conflicts with an entered value in a different unit. |
| Passage and Freeze & Passage | [Destination controls](../../src/branch_ui.R), [form assembly](../../src/ui.R) and [browser handlers](../../src/forms.js) route inputs by mode. Unknown modes currently fall back to ratio in some paths. Update routing, copying, keyboard focus, validation and [tooltips](../../src/tooltips.js) together. Reuse destination logic for pooled sources and combined records. |
| Calculations and stock | [Passage calculations](../../src/branching.R) convert a volume target before [allocation](../../src/calculations.R). Add a corresponding area conversion. Keep the raw target even if a conversion is unavailable. Use the same derived per-vessel result for shortfall checks, shared suspension totals, preview, inserts and updates. Count the frozen portion once. |
| Corrections and references | [Branch edits](../../src/branch_edit.R) and [replay](../../src/inventory.R) recalculate allocations. [Vessel edits](../../src/references.R) currently recompute historical density from per-vessel count when area changes. For an explicit area target, preserve that target and recalculate dependent values. For a count or ratio, retain the existing direction. Preview affected derived values and keep event details and allocation rows consistent, including when an area is cleared or supplied later. |
| Display and printing | [History](../../src/history_ui.R), [edit previews](../../src/edit_ui.R), [planned summaries](../../src/plan_record.js) and [paper layouts](../../src/plans_paper.js) special-case mL or fall back to vessel units. Include cm² explicitly, distinguish a target from a derived value and preserve the unit on a blank worksheet field. Check group and Lineage detail views that reuse these summaries. |
| Compare and inventory | [Compare](../../src/compare.R) currently derives adherent Day 0 from count and area. A target with no area needs a direct path if plotted. Label it as a target and keep unavailable totals blank in [chart details](../../src/compare_chart.js). Keep [initial-quantity matching](../../src/compare_match.js) in comparable per-vessel units. Preserve the [inventory](../../src/culture_grid.R) rule that only suspension groups show seeding density in place of a missing observation. |
| External interfaces | Update [MCP validation and field labels](../../src/contracts.R), correction payloads, [export fields and definitions](../../src/export_fields.R), [Ask Cultr context](../../src/ai_context.R) and [unsaved form capture](../../src/ai_form.js). An observation, a source counter reading and a destination target must stay distinguishable. Check Help, tool descriptions and the data dictionary. |

## Inputs that keep their meaning

- Observation, including a reading added to Feed or Treat, keeps confluence for adherent groups and live cells/mL for suspension groups. Keep viability, observation volume and the original readings on correction.
- A counter reading describes a collected sample, even if the original culture was adherent. Leave concentration in cells/mL for Passage, Freeze and Thaw. Keep total suspension volume distinct from destination volume per vessel.
- Keep vial contents, nominal cells per vial, measured thaw counts and collection volumes separate. Do not infer a new target from a measured total. Regroup and Rename do not create a seeding event.

## Register group

Offer direct seeding density in both the actual registration form and a planned registration. Use one optional method and one value. Offer live cells per vessel or the applicable density, with no split ratio. Keep the existing option to supply neither. The registration value describes initial seeding and does not create an observation.

- The [form](../../src/ui.R) and [edit screen](../../src/edit_ui.R) currently use only `seed_live_per_unit`. The [record writer](../../src/service.R) stores that number in registration event details and the [correction path](../../src/record_edits.R) permits an explicit zero. Preserve counts and zeroes from existing records. Track which unit the operator entered. A density must not be saved as a per-vessel count.
- Add the selected method, culture mode and value to [planned registration](../../src/plan_amounts.R), [Copy values](../../src/plan_record_ui.R) and [History reuse](../../src/history_plan.R). Keep the unit through duplicate, correction, printing and reopening. Changing a method must not reuse a value in a different unit.
- Preserve an entered density when area or volume is unknown. Recompute only dependent values when a vessel, reference area or initial volume is corrected. Later observations must not change the initial basis. Check [Compare Day 0](../../src/compare.R), [History](../../src/history_ui.R), [exports](../../src/export_fields.R) and [MCP edits](../../src/service_edits.R) against the stored input, including missing factors and zero counts.

## Storage and verification

The [schema](../../src/schema.sql) stores plan amounts as JSON and limits allocation modes to `ratio` and `live_cells`. Existing suspension targets keep their original mode in the event and use a normalized allocation. Prefer the same approach for a proposed `live_cells_cm2` mode. Preserve existing events and check older readers, backup validation and correction replay before deciding on a schema or export version change. A normalized allocation alone cannot recover the entered unit.

An in-memory check of the current code verified that a planned mL target is accepted, an area target and an explicit plan destination culture mode are rejected, and changing a vessel's area updates derived density while leaving an mL target unchanged. With no destination volume, the mL target survives and the normalized count stays unknown.

Before shipping, extend the [plan](../../tests/test_plan_amounts.R), [transfer](../../tests/plan_amounts.mjs), [mixed destination](../../tests/test_suspension_groups.R), [reference edit](../../tests/test_inventory_edits.R), [Compare](../../tests/test_compare_density.R), [MCP edit](../../tests/test_mcp_edits.R), [export](../../tests/test_export_fields.R) and [print](../../tests/plan_print.mjs) checks. Exercise a mixed Passage through reuse, copying, a changed vessel, save, reopen, correction and void. Test missing, later supplied and removed area or volume, legacy targets, duplicate tabs and swapped destinations. Verify that changing one destination never changes a sibling's input or a recorded observation.
