# M34-1 · Open a record form from Ask Cultr

[M34-1](roadmap.md#m34--future-ai-assisted-recording) in 6.6.0-dev covers one record at a time. The model can request a form. Cultr resolves the target, renders the choices and opens its normal UI. [M34-2](m34-drafts.md) adds optional field suggestions. Only the operator can approve a save.

## What the operator sees

| Request or situation | Response |
| --- | --- |
| “Open Passage for this group” | Open directly when the target is unique and no choices remain. |
| “I passaged H21” | Offer an open button. If eligible plans match, the link choices serve as the buttons. |
| “How do I record a Passage?” or “When was the last Passage?” | Use Help or the logbook. Leave the screen unchanged. |
| Several possible groups, stocks or records | Show concise, labeled choices. Ask for clarification only when the choices cannot identify the target. |
| “Edit yesterday's observation” | Always show the group, operation, local date, time if known and a short summary. Open Edit only on selection. |
| Matching pending work | Ask in chat before opening, even for one match. Offer **Link & open** and **Open without linking**. |
| Different form already open | Resolve the new target and choices first. Switch directly if unchanged. Otherwise offer **Keep editing** and **Discard & open**. |

In Plans, prefer the group on the open record form. Otherwise a single group filter can identify “this group”. Ask for a label when several groups are selected. Opening Lineage or Compare, managing Plans and editing Reference data are outside this scope.

## Implementation order

### M34-1a · Share the existing form entry points

Extract only the calls needed from [Shiny](../../src/ui.R) and [Record now](../../src/plans_ui.R). Keep target identity, optional schedule links and the screen to return to separate. Reuse the usual forms, defaults and validation. Cover the group actions available on a card, Register group, managed and external Thaw, and single-record Edit. Keep the existing History and Help buttons.

**Check.** From cards, History and Plans, open, cancel and reopen the same forms with AI disabled. Verify the selected group and return view. Opening or canceling must leave the logbook and plans unchanged.

### M34-1b · Protect the current form

Share the [quick entry](../../src/quick_entry.js) discard decision across all its tabs. Account for partially entered values. For other record forms compare editable values and added or removed rows with the initialized form. Keep this check local and independent of **Include form**, which can omit fields. Check edits again when switching, including changes made while waiting for a response.

Keep the same form and current values when the request points to it. Revalidate the destination before discarding anything. A failed lookup or **Keep editing** leaves the current draft intact. Leave Preview, Void, a save in progress and unrelated dialogs in place. Offer a button to use after the operator returns to recording.

**Check.** Cover untouched Feed, a change in another observation tab, an edited destination, a cleared value, a changed note withheld from chat and a destination that becomes unavailable. Test both discard choices.

### M34-1c · Resolve one request and show choices

Add one Ask Cultr-only form request alongside the [existing tools](../../src/ai_tools.R). Accept the operation, intent to open or offer, target references and optional lookup date. Keep suggested values in a separate draft object. Never accept commands or navigation URLs. Preserve the [read-only search loop](../../src/ai_loop.R) and MCP catalog.

Use the [page at Send](../../src/ai_ask.js) or verified search matches. Resolve IDs and eligibility in Shiny. Render action buttons separately from Markdown. Handle selections locally without another model call. Only a fresh, explicit request in the unchanged view may open automatically. Never replay an opening on Retry, model switch, chat history restore or reconnect. Drop canceled replies. Keep choices transient.

**Check.** With a scripted model, contrast explicit requests, mentions, usage questions and ambiguous names. Try a reused label, a fabricated ID, a write request, text posing as a command in a note, a delayed answer and a canceled request.

### M34-1d · Link pending items in chat

Use [existing eligibility and labels](../../src/plan_links.R). Center the three calendar days on the requested date or today in the lab time zone. Prioritize the center day. Keep other eligible dates and undated items available without expanding the main list. Leave completed, canceled and ineligible items out. Preserve restrictions on **Needs review** items. Use the same group ID and operation. Never infer a stock or an unassigned item's group from a matching label.

Carry selected IDs and revisions to the usual form. Show the choice in the existing controls without asking twice. Allow a change before saving. Keep the actual date and **Copy values** separate from linking. Recheck eligibility and revisions on opening and saving. If a choice becomes stale, show the issue and let the operator choose again.

For Observe / Feed, replace the single scheduled ID assumption at entry with independent selections, at most one per kind. Reuse the [existing paired save](../../src/quick_entry.R). Complete only the operations actually recorded. Linking an item alone must never create an observation or a feed.

**Check.** Test both date boundaries, **Date open**, other dates, two same-day candidates, no link, and all four Observation/Feed link combinations. Verify that a Feed without a reading leaves Observation pending. Check cancellation, stale links and follow-up routing on a disposable database.

### M34-1e · Extend coverage and verify Edit

Connect the remaining group forms and Register group. Preserve the distinction between external Thaw and drawing from a selected stock when a plan is linked. For Edit, load the original owner and event ID even when an entry is visible in a descendant's History. Recheck that the record still exists, is editable and matches the summary. Show a fresh choice after a correction. Exclude direct Void, plan editing, Reference data changes, settings, backup and restore.

For Thaw from this group, use its ID at Send. Never fall back to another group's stock. A request for listed stock without an origin or stock label from a group page shows the choice even for one match. Match every contributor to pooled stock and show them together. All Thaw sources share the same unassigned plans.

Count Freeze & Passage as both operations when finding records to edit. Open the destination shown in the summary, including a Passage inherited through a split. If the same Passage is already open, switch tabs without replacing any draft values. Exclude inherited name changes that represent only one part of another branch's record. Use the same stock label as Frozen stock for both the initial Thaw edit choice and its recheck.

**Check.** Exercise every supported form, a depleted stock, an ended target and inherited, corrected and voided entries. Keep chat alongside the form on desktop. On phones prioritize the form and preserve the conversation, focus and unsent text.

### M34-1f · Acceptance and documentation

Follow the [local checks](checks.md). Run targeted R and browser checks at each step, then the full R suite, the AI mock suite and the relevant recording scenarios. Keep the read-only checks separate from tests in which the operator explicitly saves. Compare stored records, links and counts before and after each flow.

Use synthetic data for a small Japanese and English GPT-6 Luna check. Measure correct target and intent, avoidable questions, model calls and unintended openings. Require zero unintended saves or lost drafts. Check that the normal path needs no second model decision after the operator chooses. Update Help, [Ask Cultr](ask-cultr.md), version notes and regression coverage. Finish with separate bug and simplification reviews.
