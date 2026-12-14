# Cultr

Cultr is a cell culture logbook and planner for small labs. Record work by group, compare past runs and turn selected records into your next schedule.

- **Lightweight and simple** — Log routine work in a few fields. Cultr runs in R Shiny and stores records in a single SQLite database.
- **Desktop and mobile** — Check the same cultures, add observations and update plans in a browser on your PC or phone.
- **AI integration** — [Connect Codex](#ai-integration) to the built-in MCP server and ask questions about your records without exporting files.

![Lineage timeline showing A01 branching into A02 and A03, with A04 split from A02. Dots show confluence readings.](docs/demo/lineage.png)

## From records to plans

- **Cultures and History** — Track vessel counts, passage numbers and frozen stock. Log observations, medium changes, treatments and collections. Preview how corrections affect later entries.
- **Lineage and Compare** — Trace passages, splits, freezes and thaws on a timeline or family tree. Compare confluence or live cell density over time across similar groups.
- **Plans** — Build tasks from past records, shift dates, print checklists and link planned work to actual results.
- **Data** — Export JSON or Markdown, make automatic or manual backups, and restore in Shiny.

<details>
<summary>Desktop and phone screenshots, family tree and calendar</summary>

<p>
  <img src="docs/demo/cultures.png" width="71%" alt="Desktop inventory with six active groups and their latest observations">
  <img src="docs/demo/phone.png" width="24%" alt="Group A03 on a phone, with quick actions, a scheduled task and its history">
</p>

![Family tree showing the shared origin of A02 and A03](docs/demo/tree.png)

![Two-week calendar with scheduled and completed tasks](docs/demo/plans.png)

</details>

## AI integration

The Model Context Protocol (MCP) server starts with Shiny. [Set up Codex](docs/reference/mcp.md) for read-only review or full access, including previews and saves. Try this with the [demo](#demo).

> Which active Aster groups are in Cultr? Trace A04 back to its original group. Leave the records unchanged.

## Demo

In a test instance, choose **Options → Backup & restore → Load demo data**. Both confirmations are required. **This replaces the entire database for all users.** Cultr saves a **Before reset** backup first.

To keep demo data separate, point `CULTR_DB` to a writable copy of [demo.sqlite](docs/demo/demo.sqlite) before starting Cultr.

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
