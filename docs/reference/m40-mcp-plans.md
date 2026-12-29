# M40 · Manage Plans through MCP

Implementation plan for **6.8.0-dev**. An operator can review and confirm schedule changes in an external MCP client with the browser closed. Ask Cultr keeps its existing tools. Backup, restore and reset stay in Shiny.

## Decisions from M40-1 through M40-5

- Add one tool, `preview_plan_changes`. Accept a mix of schedule actions in one draft. Extend `preview_operation` for a performed record and its related schedule choices. Both use `commit_operation` and `get_operation_result`.
- The client obtains approval for the displayed proposal. Cultr validates and saves exactly that proposal. The server cannot verify a conversation. Keep tool descriptions and user documentation to inputs, effects, approval and recovery. Leave wording, layout and choice of model to the client.
- Use the existing 64 KiB request limit. Count up to 100 distinct affected schedule items after expansion, including related changes. Reject an oversized proposal in full. Return the count and the cause.
- Keep a draft for 30 minutes. A preview may persist a draft but must leave schedules, label reservations, inventory, records and their histories unchanged.

## M40-7 · Implementation order

Start on `develop` after integrating any release changes. Set the development version and changelog at implementation time. Use disposable local databases for each check.

### 7a · Access and tool discovery

Apply `CULTR_MCP_ACCESS` at the [MCP endpoint](../../app.R). Use `full` by default, `read` for the existing read catalog and `off` to disable the endpoint. Reject invalid settings at startup. Use the same catalog for discovery and invocation. Client allowlists can narrow access further. Keep the full internal catalog available to Shiny.

**Check** List and call tools over HTTP in each mode, including direct calls to hidden tools. Verify that ordinary Shiny saves and Ask Cultr still work. Cover the new preview and shared commit in the restore guard.

### 7b · Shared drafts and receipts

Extract only the common draft, expiry, retry and receipt handling from [service.R](../../src/service.R). Use the existing [draft and result tables](../../src/schema.sql) with a distinct JSON payload for plan changes. No schema migration is planned. Keep record validation separate and preserve existing receipts. A plan-only commit advances plan history without changing the culture version.

**Check** After a lost response, look up the original request ID or retry the same draft and request ID. Verify one receipt and one write across a worker restart. Test expiry, conflicting request IDs and restore. Restore discards open drafts and preserves committed receipts.

### 7c · Create and append plans

Start with one item from preview through commit, including validation at both steps. Extend to all [planned actions and amounts](m36-planning.md#m36-4--fields-by-action), multiple plans, branches and follow-ups. Reuse `search_records` to locate existing items. Resolve existing IDs and draft-local `plan_key` and `planned_key` references before applying changes. Support multiple groups and dates for independent items. Specify each operation that creates destinations individually. Return saved IDs for new references.

**Check** Cover automatic names, Date open, unnamed branches, a second generation, cross-plan references, label collisions and 100 versus 101 items. Confirm that the open Plans page refreshes after an MCP save.

### 7d · Mixed changes and dependencies

Reuse [plan mutations](../../src/plans.R), [batch actions](../../src/plan_batch.R) and [date shifts](../../src/plan_shift.R) within one transaction. Cover pending edits, duplication, moves between plans, postponement, cancellation, restoration and task completion or reopening. Preserve fields omitted from an edit. Keep the existing WebUI entry points.

Resolve the selected items first. Evaluate timing and missing starts against the combined final schedule so a temporary conflict between two moves does not reject a valid result. Account for reassigned follow-ups before expanding cancellations. Report conflicts across plans. Require explicit inclusion of additional changes. Use the same operations for a rolled-back preview and a committed write.

Apply planned group assignments after the other changes. Keep the selected pending item fixed and resolve its remaining pending siblings across plans, including new, duplicated and restored items. Count each affected item once. Require a fresh preview if the resulting membership or revisions change before confirmation.

**Check** Move a start from Monday to Wednesday and its follow-up in another plan from Tuesday to Thursday. Reject moving the start alone. A failure on the last item must leave both plans and their histories unchanged. Test a related cancellation that takes the total over 100.

### 7e · Links to actual records

Support linking an existing compatible event, assigning planned groups and resolving Needs review. For a new record, reuse [link and routing checks](../../src/plan_links.R) for the main event, a companion observation and pending follow-ups. Include the proposed destination mapping and keep, move, copy, cancel or defer choices in the reviewed draft. Save the record and related changes together.

**Check** Cover a renamed destination, two ambiguous destinations, a partial Passage, an already linked event and a changed follow-up. Never infer an assignment from label or position alone. Keep unrelated plan edits in a separate proposal.

### 7f · Review and revalidation

Return compact differences, counts, warnings and conflicts. Group identical changes only when every affected item remains identifiable. Separate client-declared suggestions, cancellations and exceptions. Return specific affected items for conflicts that the client can resolve.

Recompute effects under the write lock. Compare affected membership, revisions, assignments and meaningful values using stable references for new groups and items. Exclude generated IDs and audit timestamps from that comparison. Require fresh review if the effects changed. Unrelated activity must not invalidate a schedule draft.

**Check** Exercise 5, 20 and 50 items including one exception. Compare the review with saved history. Change the affected set in Shiny between preview and commit, then repeat with an unrelated observation.

### 7g · Integration and release checks

Run the [local checks](checks.md) across R, MCP over HTTP and Shiny with synthetic data. Verify browser-free use, safe retries and database compatibility with an existing 6.x fixture. Update Help and the [MCP guide](mcp.md) with access settings, limits, optional client confirmation and recovery. Keep examples short. Review correctness and unnecessary complexity independently before release.
