# Cultr

Cultr is a cell culture logbook and planner for small labs. Record work by group, compare past runs and turn selected records into your next schedule.

- **Lightweight and simple** — Log routine work in a few fields. Cultr runs in R Shiny and stores records in a single SQLite database.
- **Desktop and mobile** — Check the same cultures, add observations and update plans in a browser on your PC or phone.
- **AI integration** — [Connect Codex](#ai-integration) to the built-in MCP server and ask questions about your records without exporting files.

![Current cultures in the default Light theme. Four active demo groups appear in one row, with H11 selected and its history below.](docs/demo/cultures.png)

## From records to plans

- **Cultures and History** — Track vessel counts, passage numbers and frozen stock. Log observations, medium changes, treatments and collections. Preview how corrections affect later entries.
- **Lineage and Compare** — Trace passages, splits, freezes and thaws on a timeline or family tree. Compare confluence or live cell density over time across similar groups.
- **Plans** — Build tasks from past records, shift dates, print checklists and link planned work to actual results.
- **Data** — Export JSON or Markdown, make automatic or manual backups, and restore in Shiny.

<details>
<summary>Lineage timeline, family tree, phone view and calendar</summary>

![Timeline showing H10 branching into H11 and H12, with H13 split from H11. Dots show recorded confluence.](docs/demo/lineage.png)

<p>
  <img src="docs/demo/tree.png" width="75%" alt="Family tree with H13 selected and its source H11 above it">
  <img src="docs/demo/phone.png" width="20%" alt="Two-column grid on a phone with quick actions for H13">
</p>

![Two-week calendar with scheduled and completed tasks](docs/demo/plans.png)

</details>

## AI integration

The Model Context Protocol (MCP) server starts with Shiny. [Set up Codex](docs/reference/mcp.md) for read-only review or full access, including previews and saves. Try this with the [demo](#demo).

> Which HEK999 (Demo) groups are active in Cultr? Trace H13 back to its original group. Leave the records unchanged.

**Advanced · [Compare growth across past logs](docs/reference/mcp.md#compare-growth-across-past-logs)**

> Compare H11's recorded confluence with H01, H02 and H03 from the Cultr demo. Align the groups by days since start. Show days 2, 4 and 6, keep missing readings blank and compare H11 with the historical median in percentage points. Leave the records unchanged.

## Demo

Choose **Options → Backup & restore → Load demo data** to generate fictional records and plans around today's date in the lab time zone. **This replaces the entire database for all users.** Cultr requires two confirmations and saves a **Before reset** backup first.

To keep the demo separate, [generate a new SQLite file](docs/reference/setup.md#demo-database).

## Setup

Use R 4.6.x with Firefox 121+, Google Chrome 117+, Microsoft Edge 117+ or Safari 17.4+.

```sh
git clone https://github.com/shakamine/Cultr.git
cd Cultr
Rscript --vanilla scripts/setup.R
```

Setup installs the packages in [renv.lock](renv.lock). See [startup and configuration](docs/reference/setup.md) for the Shiny entry point and database settings.

Open **Help (?)** in Cultr for step-by-step instructions.

## License

[MIT License](LICENSE) © 2026 Shoshin Akamine
