# Ask Cultr

Ask Cultr can find and compare records, explain features and [open a record form](#open-a-record-form). [Configure a model connection](openai-compatible-api.md) to open it from the header. The shared search is also available to [MCP clients](mcp.md#search-records).

## M14-1 · Shared record lookup

For “When was this group last observed?”, use `list_cultures` with the page's `group_id` and `status="all"`. Request `id` and `label` for the History link, plus `last_observed_at` and the relevant reading. These values include corrections and observations inherited across splits. If only a name is available, check exact matches and clarify any ambiguity. Stop once the requested facts are verified.

For “How are the suspension cultures growing?”, use `list_cultures` with `culture_mode="suspension"`. Start with active groups unless the question specifies another scope. Read each group's History by ID and compare at least two dated observations in the same units when available. If there is only one reading, say that the trend is unknown. Describe the change and cite any benchmark used to assess it.

Start with “Which HEK groups did I work on last month?” Search by the performed date in the lab time zone, including ended and archived groups. A group started earlier can qualify. A scheduled task or a later correction alone does not count as work. Keep the existing culture start filters for questions about when a culture started.

For “What is H01 called now?”, search current and former labels with `list_cultures`. Match the group ID to `previous_label` and `replacement_label` in event results. A name can be reused after Archive, so distinguish matches by ID and date. Ask Cultr can explain a rename. To change a label, use **More actions → Regroup** or the [MCP write workflow](mcp.md).

1. Extract a validated read-only subset of the [tool contracts](../../src/contracts.R) and [service](../../src/service.R). Call the same R functions directly from Shiny and through MCP. Preserve existing MCP defaults and write paths. Ask Cultr has no access to the database's draft or commit tools, receipts, backups, restore, reset, arbitrary SQL or server configuration.
2. Return compact matches with stable IDs, labels, dates and the matching operation. Support selected fields, short text matches, counts and paging. Fetch details by ID only when relevant. Reuse [history and review](../../src/review.R), [Lineage](../../src/lineage.R) and [Compare](../../src/compare.R) rules for corrected values, shared ancestry and missing observations.
3. Cover notes, treatments, reference data, stocks, samples and [plans](../../src/plans.R), including pending, canceled, unassigned and completed items. Make edits and void history available on request. Keep voided entries out of normal results.

**First check.** Use a temporary database with an earlier start, a late entry, a reused label and a plan without a linked record. Compare MCP and direct R results under SQLite query-only mode. Check that omitted fields stay out of responses and that existing [review calls](../../tests/test_review.R) still work.

## M14-2 · Connections and models

Keep AI off until configured. Set endpoint URLs, local or external classification and credentials on the Shiny server. Store shared model names, editable profiles and fallback duration separately from culture data. Manage these shared settings in the web UI. Offer Quick, Standard and Deep, plus manual model selection. Remember the selection per browser.

Each profile may name one fallback. Show where data may go, including the fallback. By default, ask before the first question each session for each external model or profile, including when a shared profile gains an external fallback. Turning off **Confirm external questions each session** skips this prompt for the current browser and app address. This preference applies to new questions and retries. Each external test has separate approval. Never select an unconfigured alternative.

**Test connection** checks for a text reply. **Test search** separately checks whether the model requests a synthetic lookup and returns the code it receives. It uses the same parser as Ask Cultr and accepts one fixed request. Neither test opens the logbook, sends chat context or writes conversation logs. A temporary failure restarts the test on the configured fallback with a fresh prompt. See [testing a model](openai-compatible-api.md#3-add-and-test-a-model) for costs and an optional demo check.

The default fallback interval is 15 minutes. On a transient connection failure, timeout, rate limit or service outage, use the fallback for that profile in this session. Retry the primary on the first request after expiry or on **Retry primary**. Skip fallback for cancellation, invalid configuration, authentication or oversized input. Test with a simulated clock.

Use a nonblocking server-side adapter for OpenAI-compatible endpoints. Start with one active question per session. Run short database reads between model calls and release the transaction before waiting. Check that another browser and MCP remain usable during a delayed response. Discard late replies after cancellation, reset, restore or disconnection.

## M14-3 · Context and search loop

The [browser](../../src/ai_ask.js) captures the view and relevant IDs at Send, before any external confirmation. Navigation alone sends nothing. The [system prompt and context builder](../../src/ai_context.R) include the lab date, time zone and date ranges for this week, last week and the last seven days. Weeks begin on Sunday. This week's recorded work runs through today. Plans can cover the whole week.

The model receives the question (up to 4,000 characters), up to five complete recent exchanges (6,000 characters combined) and up to eight recent group IDs. Earlier exchanges distinguish the page you opened from the History links below an answer. A link may point to the source of a Passage when you ask about its destinations. The model can reformat an earlier answer directly. New facts and requests to double-check a value call for a fresh lookup.

Compare selections and Plans filters include up to eight IDs per list. A longer list carries its total count so the model can report what was omitted. Retries and saved conversations preserve the counts.

The [server](../../src/ai_loop.R) accepts the five shared [read tools](../../src/ai_tools.R) and two tools specific to Ask Cultr, `get_cultr_help` and `request_form`. Each batch of logbook queries uses a short-lived read-only SQLite connection. Queries start with compact fields and can request detail, including free text. Neither settings test grants permission to send [question data and form attachments](#form-attachments) to an external model.

For “How do I rename a group?”, the model can request **Regroup** from the [current Help content](../../src/help_content.R). A Help lookup returns just that topic as plain text. A batch with only Help lookups opens no database. Cultr adds buttons for the verified topics below the answer, including in saved chats.

Each question allows five search rounds and 12 tool calls. The shared [question timeout](openai-compatible-api.md#4-choose-profiles-and-fallback) defaults to 90 seconds. Each model request uses that model's own reasoning effort, including after fallback.

Results are limited to 8,000 characters per call and 24,000 in total. When a page of cultures, events or search results is too large, Cultr returns whole rows and a continuation offset. A page covers omitted rows if it uses the same filters and sort order and includes all the original fields. It can include extra fields. If any omitted rows go unchecked, the answer carries a warning and Cultr blocks form requests for that question. If even one row cannot fit or the result cannot be split, the model gets a suggestion to narrow the query.

A repeated search or an exhausted search budget triggers one final answer request without tools. A partial answer carries a reason. The browser receives up to 6,000 characters of answer text and group references from the records. Raw tool responses stay out of browser history.

If every lookup fails, Cultr reports that it could not verify the records. A successful search can return zero matches. Warnings remain visible if a later search succeeds on a different topic or the provider cuts an answer short. Cultr skips interrupted tool requests, even if their arguments look complete.

**Context check.** The [browser scenario](../../tests/ai_ask.mjs) asks about H11, navigates to H13 before approval and follows up from H13. The [loop tests](../../tests/test_ai_loop.R) re-read a corrected note, reject a requested write and check repeated queries, size limits, timeout and cancellation.

## M14-4 · Conversation and navigation

Open **Ask Cultr** from the header. The [chat panel](../../src/ai_chat.js) appears on the right on desktop, with a full-screen toggle. Narrow screens start full screen. Selecting an example fills the question box. Send with the arrow or press Enter on desktop. Shift+Enter adds a line.

Open **Ask Cultr** in a record or schedule form or from a plan action. Press Escape in chat to return to your entries, or use **Back** in full screen. On desktop, Escape in a schedule field still closes the schedule. Chat keeps an unsent question. You can open Help from a reply while editing. Finish or close the form before following a History link.

### Form attachments

The selected model and its fallback, including external providers, can receive your question, recent conversation, the current view and IDs, attached unsaved fields and records the model retrieves, including saved notes.

Try “What do I still need to fill in?” **Include form** starts on for each new record or schedule form. Choose **Review fields** to inspect the attachment. Draft notes, **Keep as note**, reasons and operator names are excluded unless you add them for that question. Clearing **Include form** omits only the attachment. It stays off for that draft, even if you change the input method, reopen chat or switch from Freeze to Freeze & Passage.

When editing, “this group” refers to the group that owns the record, even during Preview or Void. For example, editing a parent’s observation from a child’s History selects the parent for questions until you close the editor. This also applies with **Include form** off.

For an attached schedule, “this group” follows the **Group** or **Source group** shared by all items, including during Preview. If any item is unassigned, targets a planned group or uses a different group, Cultr sends no single group ID. Name the group in your question. With **Include form** off, only the underlying page supplies context for the current view.

In a **Reuse in Plans** draft, task titles copied from standalone notes follow the notes setting, including duplicates. Once you save the schedule, these titles are ordinary task names.

If an external model requires confirmation, the prompt identifies the form attached when you pressed **Send**. To change the attachment, cancel the request and ask again.

The [browser](../../src/ai_form.js) reads form controls when you send a new question. This includes defaults, collapsed options and other destinations. In Observe / Feed, “this group” refers to the visible group and only its draft is attached. Destinations follow the order on screen, starting at 1 for each schedule item. A dash indicates a blank field. The attachment is limited to 48 fields and 4,000 characters across their labels and values. Review shows a warning if anything exceeds the limits.

The model receives the attachment as `unsaved_form`, separate from saved records. **Retry** and **Try another model** omit the attachment. Send a new question to share updated values. Cultr keeps the attachment out of browser chat history and server conversation logs. Questions, replies and search arguments can still contain the same details.

### Replies and history

The counter beside **Checking…** shows seconds since sending or confirming a question. The time beside the answer is the server's processing time, including searches and fallback. It excludes time spent waiting for approval. Each retry has its own time. Saved answers from before 6.3.0 have no timing.

Replies support headings, emphasis, lists, block quotes, inline code, code blocks and pipe tables. Scroll a wide table sideways or expand the panel. Questions stay plain text. Chat history stores the original reply and applies the same formatting when reopened.

The [renderer](../../src/ai_markdown.js) uses the bundled [Marked 17.0.5](../../src/assets/marked-17.0.5/LICENSE.md) lexer only when AI is enabled. It builds supported elements directly in the browser. Raw HTML stays text, and model-supplied links and images display only their labels.

Use a History button below an answer to open the original group. Cultr builds these buttons from verified query results. A group whose label was reused still opens by its original ID. A missing ID produces a notice. On desktop, the chat stays beside History and follow-up questions use the open group's context. On a phone, the chat stays below History. **Expand chat** returns to the conversation and any unsent draft.

**Retry** asks the same question again using the original page. **Try another model** does this with a one-time selection. Both keep earlier answers. **New chat** clears the active conversation. The [browser history](../../src/ai_history.js) stores the ten most recently updated conversations per app and supports individual and bulk deletion. History is on by default. Switching it off starts a fresh chat without saving new exchanges in browser history. Switching it back on starts another fresh chat. Previously saved chats remain available until deleted or evicted.

The banner and red dot indicate [server logging](openai-compatible-api.md#optional-server-logging), which is off by default. The dot stays visible after the banner is dismissed. Logging operates independently of browser history and provider retention.

Chat storage is scoped to the browser profile, site and app path. Operator names do not isolate conversations. Logbook backups, restores and resets leave browser history untouched. Review **Help → Ask Cultr** before sharing a browser or enabling an external model.

## Development checks

- Use synthetic records and a scripted loopback API server for [automated checks](checks.md). Simulate tool calls, errors, delays and fallback. Exercise cancellation, desktop and phone navigation, history on and off, retry, fallback consent and disabled AI without a live model.
- Reserve live checks for model behavior and integration, including how a question selects tools, resolves an ambiguous group or cites results. Default to GPT-6 Luna (`gpt-6-luna`) for Codex CLI development checks. Report an unavailable model explicitly. This test preference leaves user profiles unchanged.

## M14-5 · OpenAI-compatible API setup

The [setup guide](openai-compatible-api.md) covers server configuration, model choices, external access, fallback and troubleshooting. Cultr uses the same HTTP interface for a hosted API, a local model server or a separately managed gateway. Provider sign-in and process management stay outside Cultr.

## Open a record form

Try “Open Passage for this group”. Cultr opens the usual form when the target is clear. “I passaged H11” offers a button. “How do I record a Passage?” opens no form. For “Edit yesterday’s observation”, check the original group, date and summary before choosing **Edit**.

Choose matching pending items for the requested day or today and the adjacent lab dates. Find other dates and **Date open** under **Other scheduled items**. Select **Link & open** or **Open without linking**. A link leaves the performed date and **Copy values** under your control.

In Observe / Feed, choose each link separately. Saving only a Feed leaves the Observation pending. For Treat, **Open without linking** applies to both the treatment and any observation you enter with it. You can still choose either link in Confirm.

Try “Enter 62% confluence for H11 and add the note 'Checked twice'”. Ask Cultr can fill **Observe**, **Feed** (with or without an observation), **Note** and **Passage** from one source. For a suspension observation, specify live cells/mL. For Passage, name each destination and include the quantity and seeding method when known. If asked for missing details, answer in chat or finish the draft in the form.

If you name the destinations for a new Passage, **Link & open** keeps those destinations. Choose **Copy values** to copy planned entries, including any additional destinations.

For a correction, select a saved Observation, Feed or Note first. Distinguish the date of the original entry from a new date you want to enter. Use manual entry for Passage corrections, pooling, combined Freeze & Passage and renaming a remaining group.

[Shiny](../../src/ai_record.R) rechecks the target and links. Selecting a button needs no further model call. Switching forms checks for changes locally, even if you omitted the form from the question. Saved chats contain no live controls. Retrying a question cannot automatically reopen a form.

Review the highlighted fields. **Keep existing** skips all conflicting replacements. **Apply selected** replaces only checked values. Both keep additions to untouched fields. **Preview** shows every entry in the batch, including other tabs and selected schedule links. Check the groups, dates, units and values before choosing **Save**. **Back to edit** requires a fresh preview. Ask Cultr cannot save, void a record, change Plans or manage backups.

## Future work

The [recording proposal](roadmap.md#m34--future-ai-assisted-recording) requires human approval of every proposed save. Scheduling assistance remains [deferred](roadmap.md#deferred-ideas).
