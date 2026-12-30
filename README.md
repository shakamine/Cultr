# Cultr

Cultr is a cell culture logbook and planner for small labs. Record confluence and feeds from the grid, compare growth across runs and turn past records into your next schedule.

## Highlights

<p align="center">
  <a href="docs/demo/highlights.gif"><img src="docs/demo/highlights.gif" width="604" alt="Lightweight and easy to use, desktop and mobile, lineage and growth comparison, culture planning, AI integration and flexible deployment"></a>
</p>

Use the same logbook on your computer and phone. Cultr runs in R Shiny and keeps your records in one SQLite database.

- **Trace and compare** — Follow a family tree or timeline. Compare confluence, cell density or, for suspension cultures (beta), total live cells.
- **Plan ahead** — Schedule several groups in a grid or reuse past records. Print a checklist or worksheet and link tasks to the work you record.
- **Export records** — From **History** or **Compare**, choose **Export** to save selected records as JSON or Markdown.
- **[Ask Cultr](#ai-integration) (beta)** — Find records and review suggested entries before saving. Connect Codex through the built-in MCP server.
- **[Set up Cultr](#setup)** — Run it in R, on Shiny Server or with Docker (beta).

<p align="center">
  <a href="docs/demo/desktop.gif"><img src="docs/demo/desktop.gif" width="536" alt="Set confluence to 75% for Control Cells, switch to the Treated Cells tab, set 60% and save both observations."></a>
</p>

<p align="center">
  <a href="docs/demo/feed.gif"><img src="docs/demo/feed.gif" width="244" alt="Tap Feed on Control Cells, set confluence to 75% and save both records."></a>
</p>

> **For local or trusted private LAN use only.** Cultr has no built-in login. Do not expose the app or its MCP endpoint to the public internet.

<details>
<summary><strong>View all screenshots</strong> · Lineage, Plans, Compare and Ask Cultr</summary>

### Follow two groups after passage

**Lineage** traces Control Cells and Treated Cells back to the same parent.

<p align="center">
  <a href="docs/demo/tree.png"><img src="docs/demo/tree-focus.png" width="360" alt="Starting culture at P3 leads to Parent culture at P4, then Control Cells and Treated Cells at P5."></a>
</p>

Use **Reuse in Plans** in the parent’s History to copy its observation schedule. Here, **Day +0** is the first planned observation, one day after passage.

<p align="center">
  <a href="docs/demo/plan-days.png"><img src="docs/demo/plan-days-focus.png" width="440" alt="The parent’s observation dates become Day +0, Day +2 and Day +3 for Control Cells."></a>
</p>

### How did the two groups grow?

In **Compare**, day 0 marks the passage that created these groups. By day 4, confluence reached **75%** in Control Cells and **60%** in Treated Cells.

<p align="center">
  <a href="docs/demo/growth.png"><img src="docs/demo/growth-focus.png" width="400" alt="The two groups had similar confluence on day 1 and diverged by day 4."></a>
</p>

On your phone, **Ask Cultr** can summarize the same observations.

<p align="center">
  <a href="docs/demo/summary.png"><img src="docs/demo/summary-focus.png" width="280" alt="From day 3 to day 4 after passage, confluence rose from 55% to 75% in Control Cells and from 45% to 60% in Treated Cells."></a>
</p>

<p align="center"><sub>This example uses fictional records and a mock AI model. Answer quality depends on the model you connect.</sub></p>

### Plan the next week

In **Plans → Grid entry**, choose **Observe** or **Feed** and pick dates in each group’s row. Here, one save schedules six observations and two feeds.

<p align="center">
  <a href="docs/demo/grid-entry.png"><img src="docs/demo/grid-entry-focus.png" width="604" alt="Grid entry with three observations and one feed scheduled for each of the two groups."></a>
</p>

</details>

## AI integration

**Ask Cultr (beta)** can [prepare a draft](docs/reference/ask-cultr.md#open-a-record-form) from your message. You review the values in Preview and decide what to save. [Connect a local or hosted model](docs/reference/openai-compatible-api.md) through an OpenAI-compatible API. External models can receive questions, retrieved records and [unsaved form fields](docs/reference/ask-cultr.md#form-attachments). Use **Review fields** or clear **Include form** before sending. A red recording icon indicates [optional server logging](docs/reference/openai-compatible-api.md#optional-server-logging).

The **Model Context Protocol (MCP) server** starts with Shiny by default and works without Ask Cultr. [Set up Codex](docs/reference/mcp.md) to review records or preview and approve changes to records and plans.

[Try the example prompts](docs/reference/mcp.md#compare-growth-across-past-logs) to compare readings across earlier cultures.

## Setup

Use Firefox 121+, Google Chrome 117+, Microsoft Edge 117+ or Safari 17.4+.

```sh
git clone https://github.com/shakamine/Cultr.git
cd Cultr
```

- **[Run on your computer with R](docs/reference/setup.md#r-environment)** — With R 4.6.x installed, run `Rscript --vanilla scripts/setup.R` in a terminal to install the packages. Then run `Rscript --vanilla scripts/run.R` to start Cultr.
- **[Host on Shiny Server](docs/reference/setup.md#shiny-server-user-directories)** — Install the R packages on the server and configure the app directory and database for the account that runs Cultr.
- **[Run with Docker (beta)](docs/reference/container.md)** — Build a Linux AMD64 image locally with R and all required packages.

**Migrating from a development build?** If your logbook predates Cultr 6, [convert a standalone backup](docs/reference/upgrade.md) and keep the original for rollback. Conversion removes three retired observation fields.

## Backup & restore

Open **Options → Backup & restore** to back up the entire logbook, manage automatic backups or restore a previous copy. To save a standalone SQLite file, choose **Download** in **Backup history**.

Open **Help (?)** in Cultr for step-by-step instructions. See the [changelog](CHANGELOG.md) for version history.

## License

[MIT License](LICENSE) © 2026 Shoshin Akamine
