# M34-2 · Prepare a draft in Ask Cultr

Part of 6.6.0-dev alongside [M34-1](m34-forms.md). Cultr fills the ordinary form and highlights the fields it changed. The operator can finish there without returning to chat.

| Operation | New or unfinished record | Correction to a saved record |
| --- | --- | --- |
| Observe and Feed | Either or both for one group, including suspension cultures | Select the specific Observation or Feed before applying changes |
| Note | Standalone note | Select the note before applying changes |
| Passage | One source group and one or more destinations | Open Edit for manual entry |

Keep pooling across groups, combined Freeze & Passage and renaming the remaining group in the manual form. Other operations retain [the existing form-opening behavior](m34-forms.md#what-the-operator-sees).

## Interaction

1. Resolve the group, operation and any matching schedule items using M34-1. For a correction, always show the record summary and wait for the operator to select it. Keep the date used to find a record separate from a proposed replacement date.
2. If required details are missing, ask for them together and offer **Open form** in the same reply. Retain the supplied details whichever path the operator chooses. Mention useful optional details briefly. Use past entries for follow-up questions only.
3. Apply unambiguous values directly to blank fields or untouched defaults. Skip identical values. Preserve all unrelated fields. A manual edit stays protected even after clearing the field or returning it to the default. Protect saved values and values copied from a plan too.
4. For conflicts, show **Replace existing values?** once in the form. Each checked row shows the field, its destination when needed, and the current and proposed values. **Keep existing** skips all conflicting replacements. **Apply selected** changes only checked rows. Neither action saves a record. Preserve nonconflicting changes in both cases.
5. Require **Preview** before **Save** once an AI value has been applied. Show the entire proposed save, including linked items and warnings. Show before and after values for corrections. Returning to the form invalidates the preview. A manual record or an opening without AI input keeps its usual save flow.

For example, if a draft contains a manually entered observation and the user requests a different value plus a new note, fill the note and ask only about the observation. Keeping the existing observation must leave the new note in place.

In quick entry, a suggested date keeps the selected schedule links. A reading or Feed that would convert a standalone note needs confirmation as one change. After **Reset**, a reply already in progress offers a button instead of filling the form automatically.

For Passage, check all destination units before adding tabs. If neither the form nor the proposal specifies a counter reading type, ask the operator to choose **Live**, **Total** or **Skip count** before applying a concentration or viability.

## Implementation order and local checks

### M34-2a · Shared proposal and review flow

Extend the [Ask-only form request](../../src/ai_tools.R) with a bounded set of fields for each supported operation. Each request can describe up to 12 destinations within the existing 4,096-character argument limit. Use [Shiny's existing target checks](../../src/ai_record.R) and keep proposed values in the current session. The model cannot specify controls, trigger Save or bypass operator confirmation. Keep MCP and the database schema unchanged.

Track manual edits and plan transfers locally, independently of the [optional form attachment](../../src/ai_form.js). Check the target and current values again when a reply arrives and when replacements are accepted. Never silently apply a reply to a different draft or replay it from chat history.

**Check.** Exercise unchanged defaults, edits made while waiting, a cleared field, a restored default, a withheld note, partial acceptance, cancellation and a changed target. Verify that opening, filling or abandoning a draft leaves records and schedules unchanged.

### M34-2b · Note from request to Save

Use one standalone Note to connect direct entry, highlighting, conflict selection and the [existing preview and save handlers](../../src/ui.R). Enforce review on the server as well as in the buttons. Keep the proposal controls out of ordinary manual entry.

**Check.** Open a new Note, update an unfinished one, go back from Preview and revise it. Verify that only the latest reviewed text can be saved, once, by the operator.

### M34-2c · Observe and Feed

Apply values to the intended group in [quick entry](../../src/quick_entry.js). Preserve other tabs. Share validation and schedule checks with [the existing batch save](../../src/quick_entry.R). If the batch contains an assisted entry, preview every entry that will be saved together. Keep the existing atomic save and independent Observation and Feed links.

**Check.** Cover both culture modes, blank versus zero, paired and standalone entries, Reset, mixed manual and assisted tabs, and a changed plan before Save. A Feed without an observation must leave the observation pending.

### M34-2d · Passage

When opening a new Passage with reported destinations, create tabs only for those destinations. Keep the linked plan available for **Copy values**, even if its labels differ or are blank. On an existing form, reuse [destination matching](../../src/plan_record_ui.R) before allocating new tabs. Clarify ambiguous targets and preserve other tabs. Keep the performed date independent of the plan. Do not ask again for facts already supplied in the draft or confirmed by the operator.

**Check.** Exercise one and several destinations, partial entry, reordered or removed tabs, manual changes to a planned value and a matching plan with a different performed date. Verify the selected destination and preserved inputs on desktop and phone layouts.

### M34-2e · Corrections

Use the selected event and its actual owner, including inherited History. Limit changes to the [editable fields](../../src/edit_ui.R) of Observe, Feed and Note. Reuse [correction review and conflict checks](../../src/record_edits.R). For a Passage correction, preserve M34-1 destination selection and leave all values untouched.

**Check.** Exercise a linked pair, inherited records, a corrected or voided event, a declined replacement and a stale preview. Verify the saved change history and that unrelated events remain intact.

### M34-2f · Acceptance

Run [local checks](checks.md) with synthetic data, including the full R suite, mock API and desktop and phone browser scenarios. Check representative Japanese and English requests with GPT-6 Luna. Verify target selection, unnecessary follow-up questions, preservation of drafts and zero unintended saves. Update Help, Ask Cultr documentation and release notes, then review correctness and unnecessary complexity independently.
