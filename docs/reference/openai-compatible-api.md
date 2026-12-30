# Set up an OpenAI-compatible API for Ask Cultr

Ask Cultr (beta) runs on the computer hosting Shiny. The **server operator** sets the API address and credentials. Anyone using the logbook can then [add a model in Cultr](#3-add-and-test-a-model). If **Options → AI settings** is already visible, start there.

You need a running endpoint, a model ID and, if required, a bearer key. The model must support **Chat Completions with function calling**. Cultr sends a question, runs the model's requested read tools and returns the results to the model for its answer. A text-only connection test checks just the first exchange.

## 1. Choose a connection

Save **one** of these examples as `~/.config/cultr/ai.json` under the account running R. Create the directory if needed. Use UTF-8 JSON and keep the file outside the checkout. Replace the example address with the address reachable from the Shiny worker.

### Hosted API with a key

Copy [config/ai.example.json](../../config/ai.example.json). If the service gives you `https://models.example/v1/chat/completions`, keep the part through `/v1`.

```json
{
  "connections": [
    {
      "id": "hosted",
      "label": "Hosted models",
      "external": true,
      "base_url": "https://models.example/v1",
      "key_env": "CULTR_AI_KEY"
    }
  ]
}
```

### Local model without a key

This example assumes the service runs alongside Shiny and keeps requests local. The address `127.0.0.1` refers to the environment running R. With the [Docker image](container.md#settings), that is the container. Use an address and API prefix reachable from there.

```json
{
  "connections": [
    {
      "id": "local",
      "label": "Lab computer",
      "external": false,
      "base_url": "http://127.0.0.1:1234/v1"
    }
  ]
}
```

| Field | What to enter |
| --- | --- |
| `id` | A unique, stable ID of 1–80 characters. Start with a letter or digit. Use ASCII letters, digits, dots, underscores and hyphens. Saved models refer to this ID. |
| `label` | A unique name shown in the connection menu and permission prompt. |
| `external` | Set to `true` if requests can leave your local environment. A local gateway that forwards to a cloud model is external. This flag controls confirmation and does not enforce routing. |
| `base_url` | The API prefix, including any required path. Cultr appends `/models` or `/chat/completions`. Use HTTPS for remote services. Omit credentials, query strings and fragments. Redirects are disabled. |
| `key_env` | The **name** of the environment variable holding the raw API key. Cultr adds the `Bearer` prefix. Omit this field entirely for keyless connections. |
| `allowed_models` | Optional nonempty array of exact model IDs for this connection. **List models** shows only matching IDs. Cultr rejects other IDs when saving settings or sending requests, including saved fallbacks. Omit this field to allow all provider models. |

For multiple services, put their objects in the same `connections` array, separated by commas. One connection can serve several models. For local-only operation, configure only services that keep requests local, including any fallback.

## 2. Start Shiny with the configuration

Set `CULTR_AI_CONFIG` to the absolute path of the JSON file. Set each variable named by `key_env` in the **same R worker environment**. Restart the worker after changing the file or rotating a key. Cultr checks every entry at startup, including unused connections.

### Run in a container

Make the connection file readable by the container user and set `CULTR_AI_CONFIG` to its path inside the container. Pass any variables named by `key_env` at runtime. See the [image settings](container.md#settings).

### Run from a terminal

After [R setup](setup.md), use one terminal in the project directory for all steps through launch.

**Optional first run with fictional records.** Run `Rscript --vanilla scripts/demo.R .local/ask-demo.sqlite` with an unused filename. Set `CULTR_DB` to the new file's absolute path before launching Cultr.

- PowerShell — `$env:CULTR_DB = (Resolve-Path ".local/ask-demo.sqlite").Path`
- Bash — `export CULTR_DB="$PWD/.local/ask-demo.sqlite"`

Use a fresh browser profile or **New chat** when switching databases at the same app address. Each database has its own model settings. Leave the regular logbook untouched during this check.

In the same terminal, run the commands for your shell one line at a time. For a **keyless** endpoint, run only the first and last lines. If a secret manager already supplies the key, use its environment variable name in the JSON and also run only those two lines.

**PowerShell**

```powershell
$env:CULTR_AI_CONFIG = (Resolve-Path "$HOME/.config/cultr/ai.json").Path
$secret = Read-Host "API key" -AsSecureString
$env:CULTR_AI_KEY = [System.Net.NetworkCredential]::new("", $secret).Password
Rscript --vanilla scripts/run.R
```

**Bash**

```bash
export CULTR_AI_CONFIG="$HOME/.config/cultr/ai.json"
read -rs -p 'API key: ' CULTR_AI_KEY
printf '\n'
export CULTR_AI_KEY
Rscript --vanilla scripts/run.R
```

The prompts keep the key out of shell command history. The variables remain available in this shell until you close it. The `--vanilla` launcher uses the inherited environment and skips R startup files.

### Run under Shiny Server

Supply the variables through the service running the worker. For a [user directory with startup profiles enabled](setup.md#shiny-server-user-directories), you can also add these lines to the app's existing `.Rprofile`. Here `~` is the worker account's home directory.

```r
Sys.setenv(CULTR_AI_CONFIG = path.expand("~/.config/cultr/ai.json"))
readRenviron(path.expand("~/.config/cultr/ai.env"))
```

For the hosted example, put a line of the form `CULTR_AI_KEY=your-key-here` in the private `ai.env` file and replace the placeholder. Restrict that file to the worker account. Omit the `readRenviron` line when the service supplies the key or the endpoint is keyless. Restart all workers serving the app.

## 3. Add and test a model

1. Open **Options → AI settings → Add model**. Choose the connection and enter a short **Model label** such as *Lab assistant*.
2. Click **List models** and choose the exact **Model ID**. This immediately sends `GET /models` with the configured credentials and no logbook data. If listing is unavailable, enter the ID supplied by the service.
3. Choose **Save settings**. Under **Use in this browser**, select the model directly under **Manual models** to test it without fallback.
4. Click **Test connection**. For an external service, review the destination and choose **Allow external test**. Cultr sends only “Reply with OK.” as the prompt. Check for **Connected to** followed by the intended model label.
5. Optionally choose **Test search**. Cultr asks the model to request a fictional lookup, then returns a fresh code. **Verified on** means the model used that code in its reply. A text-only reply leaves search unverified. Check the selected model's function calling support if this happens.
6. To try actual record lookup in a fresh demo, select **H11** in **Current cultures**, then open **Ask Cultr**. Ask “When was this group last observed, and what was its confluence?” Expect **65%** and the day before the demo was generated. Open the **H11** link under the answer to check History.

**Reasoning effort** applies to the selected model in both tests and in chat. **Default** omits `reasoning_effort` entirely. **None** sends `"none"` explicitly. Other choices are `minimal`, `low`, `medium`, `high`, `xhigh` and `max`. Check which levels the endpoint supports **with function calling**. A gateway can ignore or override a setting. A successful search confirms the lookup worked with the request as sent. It cannot prove which effort the provider applied.

To compare two levels, add the same model ID twice with distinct labels and select a different effort for each. If your gateway already sets effort through a model ID suffix, leave the drop-down at **Default** or remove the suffix first.

The two tests report results separately. Neither sends logbook records or chats. Each model can receive one request for the text test and up to two for the search test. A profile can repeat the test on its fallback after a temporary failure. Providers may charge for these requests.

A single question can also incur multiple charges. The model may request records over several [search rounds](ask-cultr.md#m14-3--context-and-search-loop) before it answers. A fallback, **Retry** or **Try another model** can send additional requests. Cultr does not set a spending limit.

By default, Cultr asks once per session for each model or profile with an external primary or fallback. Editing shared settings requires fresh approval. To skip the question prompt, turn off **Confirm external questions each session** in **AI settings**. This applies immediately to this browser and app address. Each external test still asks separately.

External models and fallbacks can receive unsaved form fields and saved records. Review [what can be sent and saved](ask-cultr.md#form-attachments) before enabling them. Clear **Include form** to omit the attachment.

## 4. Choose profiles and fallback

**Question timeout (seconds)** is shared across browsers. Choose 10 to 600 whole seconds (default 90). All search rounds, the final reply and any fallback share the same deadline. External approval pauses the clock. A retry starts a new clock. With a fallback configured, a single primary request can use up to two thirds of the configured timeout. A fallback only has the time left. Settings tests use the same per-request limits. Listing models has a separate 60-second limit.

Start with a single manual model or assign a **Primary model** to **Quick**, **Standard** or **Deep**. These are editable names. Each profile can have one different **Fallback model**. Leave it at **None** to disable automatic switching. Save the profile and optionally choose it as the **Shared default**.

After a timeout, temporary connection failure, rate limit or service outage, a successful fallback stays active for that profile in the current session. The default interval is 15 minutes, adjustable from 1 to 1,440. The next request after expiry tries the primary again. **Retry primary** immediately repeats the profile's last test on the primary model. It runs **Test connection** if there was no previous test. A rejected key, invalid request or oversized prompt does not trigger fallback.

Model and profile changes are shared by everyone using the same database. They live in `<CULTR_DB>.ai.sqlite`, separately from logbook backups and resets. Each browser remembers its choice, including **Shared default**. With no saved choice, Ask Cultr selects the profile named **Quick** if available. Otherwise it uses the shared default if configured. **Try another model** affects one answer only. Chat history belongs to the browser and app address.

## Optional server logging

Logging is **off by default**. To review how Ask Cultr handles questions, create a dedicated private directory outside the app, web root and backup directory. Restrict access to the worker and server operators. Set these variables in the worker environment and restart all workers.

```text
CULTR_AI_LOG_DIR=/private/path/to/cultr-logs
CULTR_AI_LOG_DAYS=30
```

Use an existing writable directory and a positive whole number of days. The default is 30 days, including today in UTC. While enabled, the server checks for expired files at startup and every 24 hours. Unset `CULTR_AI_LOG_DIR` and restart to stop logging and cleanup. Existing files remain on disk.

Each `cultr-ask-YYYY-MM-DD.jsonl` file contains one UTF-8 JSON object per exchange. Entries include the Cultr version, timestamps, a chat ID when available, the question, the displayed answer, status and the last model used. Each search records its model, round, tool name, arguments, result count and any error. Search diagnostics include the response length in characters, the remaining character budget after the round, whether the page was shortened and any continuation offset.

If a temporary failure triggers a fallback, `switches` records both model IDs and a short reason. Subsequent requests during the fallback interval do not repeat that failure.

The exchange's `elapsed_ms` matches the processing time shown in chat before rounding. Each entry in `requests` identifies the model and requested `effort` (`default` if omitted). Completed calls include `elapsed_ms` and any available `usage` counts in tokens. The provider may report prompt, completion and total counts, plus cached prompt tokens and reasoning tokens. These breakdowns are already included in the corresponding counts. Missing values are unknown. An interrupted request can lack timing or usage.

Questions, answers and arguments may contain sensitive records. Cultr omits raw tool results, provider error bodies, connection credentials and both settings tests. Conversations in external MCP clients are outside this log.

When logging is enabled, Ask Cultr shows a banner explaining what the server records to help improve AI responses. **Dismiss** hides the banner until the page reloads. **Never show again** saves that choice for this app in this browser. Hover over the red dot or focus it with the keyboard to see the explanation again.

Hiding the banner, turning off browser history or deleting a chat has no effect on server logging. Only server operators can configure logging or read the files. The web UI and MCP expose neither the files nor the settings.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Both AI controls are missing | Check the worker's `CULTR_AI_CONFIG`, file permissions and JSON. One invalid entry or missing key disables AI for the whole worker. Check the startup log for **AI disabled**. |
| A connection is unavailable after editing JSON | Restore its original `id` or select a replacement connection for each affected model and save. |
| **List models** fails | Check the prefix and the service's listing endpoint. A valid listing returns a JSON `data` array of objects with an `id`. Try a known model ID directly. |
| Access denied or model not found | Check the raw key, permissions and exact model ID. Verify the final URL contains the API prefix and `/chat/completions` exactly once. |
| Test succeeds but record searches fail | Choose a model supporting non-streaming Chat Completions, function `tools`, `tool_calls` with JSON-string arguments and follow-up `tool` messages. A service offering only the Responses API cannot run this workflow. |
| The model rejects the effort or search configuration | Try **Default** or **None**, save and run **Test search**. A rejected request does not trigger automatic fallback. |
| Connection fails or requests time out | Check reachability and certificate trust from the worker. Each HTTP response is limited to 4 MiB. Try a narrower question, reduce reasoning effort or increase **Question timeout**. |

To disable Ask Cultr, unset `CULTR_AI_CONFIG` and restart the workers. This leaves the logbook and MCP available. Saved settings and browser chats remain until removed.
