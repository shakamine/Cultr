# Cultr

Cultr is a cell culture logbook and planner for small labs. Record work by group, compare past runs and turn selected records into your next schedule.

- **Lightweight and simple** — Log routine work in a few fields. Cultr runs in R Shiny and stores records in a single SQLite database.
- **Desktop and mobile** — Check the same cultures, add observations and update plans in a browser on your PC or phone.
- **AI integration** — [Ask Cultr](#ai-integration) to compare records in a table and open the source histories, or connect Codex to the built-in MCP server.

<p>
  <img src="docs/demo/cultures.png" width="79%" align="top" alt="Four demo groups in Current cultures with readings, last feed and active treatment duration">
  <img src="docs/demo/phone.png" width="18%" align="top" alt="Current cultures on a phone with the same four groups and quick actions">
</p>

## From records to plans

- **Cultures and History** — Group cultures by lineage, log observations and feeds in batches, or use **…** for other actions directly from the grid or list. Track seeding density, active treatments across passages and frozen stock. Preview how corrections affect later entries.
- **Group labels** — Use Regroup to rename or split a group. During a partial passage, give the backup a new label and keep the original name on the next passage. Search by former labels and release names by archiving ended groups.
- **Lineage and Compare** — Trace ancestors on a timeline or family tree, optionally back to the last thaw. Find ended cultures by month. Compare up to three recent matches by confluence or cell density for adherent groups, and live cells/mL or total live cells for suspension groups.
- **Plans** — Reuse records from History or Compare, shift dates from Day 0 and check the draft against your calendar. Print checklists and link planned work to results.
- **Data** — Export JSON or Markdown, make automatic or manual backups, and restore in Shiny.

<details>
<summary>History and lineage · Desktop and phone</summary>

**Group details**
<p>
  <img src="docs/demo/history.png" width="79%" align="top" alt="H13 with the current groups on the left, one active treatment and its history on the right">
  <img src="docs/demo/history-phone.png" width="18%" align="top" alt="H13 on a phone with recording actions and a link back to Current cultures">
</p>

**Lineage timeline**
<p>
  <img src="docs/demo/lineage.png" width="77%" align="top" alt="Timeline of H10 branching into H11 and H12, with fading trails on active groups H11 and H13">
  <img src="docs/demo/lineage-phone.png" width="21%" align="top" alt="Family timeline on a phone with H13 selected">
</p>

**Family tree**
<p>
  <img src="docs/demo/tree.png" width="77%" align="top" alt="Family tree showing H13, its ancestors and related branches">
  <img src="docs/demo/tree-phone.png" width="21%" align="top" alt="H13 and its ancestors H11 and H10 in the phone view">
</p>

</details>

<details>
<summary>Growth comparisons · Desktop and phone</summary>

**Adherent cultures**
<p>
  <img src="docs/demo/compare.png" width="73%" align="top" alt="Confluence for H11, H01, H02 and H03 aligned by days since start">
  <img src="docs/demo/compare-phone.png" width="25%" align="top" alt="The same confluence comparison on a phone">
</p>

**Suspension cultures**
<p>
  <img src="docs/demo/suspension.png" width="74%" align="top" alt="Live cells per mL for C02 and C01, with open circles for the Day 0 seeding densities">
  <img src="docs/demo/suspension-phone.png" width="23%" align="top" alt="Total live cells for the same groups on a phone. C02 has no total on day 2 because its volume was left blank.">
</p>

</details>

<details>
<summary>Planning · Desktop and phone</summary>

**Reuse records in a new schedule**
<p>
  <img src="docs/demo/editor.png" width="76%" align="top" alt="A three-item draft from H11 History beside existing calendar entries">
  <img src="docs/demo/editor-phone.png" width="22%" align="top" alt="Schedule preview on a phone showing draft and saved items">
</p>

**Plans**
<p>
  <img src="docs/demo/plans.png" width="80%" align="top" alt="Two-week calendar with pending and completed items">
  <img src="docs/demo/plans-phone.png" width="17%" align="top" alt="Two weeks of plans arranged vertically on a phone">
</p>

</details>

## AI integration

**Ask Cultr** searches records, explains how to use the app and links to History or Help. Replies support Markdown and tables. [Connect a local or hosted model](docs/reference/openai-compatible-api.md) through an OpenAI-compatible API. External models can receive questions and retrieved records. A red recording icon indicates [optional server logging](docs/reference/openai-compatible-api.md#optional-server-logging).

Example reply using the fictional H11 and H13 records from the [demo](#demo).

<p>
  <img src="docs/demo/ask.png" width="77%" align="top" alt="Ask Cultr beside H13 History, comparing the latest confluence readings for H11 (65%) and H13 (59%)">
  <img src="docs/demo/ask-phone.png" width="21%" align="top" alt="The comparison table on a phone with buttons to open H11 and H13 History">
</p>

The **Model Context Protocol (MCP) server** starts with Shiny independently of Ask Cultr. [Set up Codex](docs/reference/mcp.md) for read-only review or full access, including previews and saves.

> Which HEK999 (Demo) groups are active in Cultr? Trace H13 back to its original group. Leave the records unchanged.

**Advanced · [Compare growth across past logs](docs/reference/mcp.md#compare-growth-across-past-logs)**

> Compare H11's recorded confluence with H01, H02 and H03 from the Cultr demo. Align the groups by days since start. Show days 2, 4 and 6, keep missing readings blank and compare H11 with the historical median in percentage points. Leave the records unchanged.

## Demo

Choose **Options → Backup & restore → Load demo data** to generate fictional records and plans around today's date in the lab time zone. **This replaces the entire database for all users.** Cultr requires two confirmations and saves a **Before reset** backup first.

To keep the demo separate, [generate a new SQLite file](docs/reference/setup.md#demo-database). Try **C02 → Compare** to switch between concentration and total live cells.

## Setup

**Upgrading from Cultr 4?** Use the [offline converter included in Cultr 5](docs/reference/upgrade.md) to create a new database from a standalone backup. Keep the original for rollback.

Use Firefox 121+, Google Chrome 117+, Microsoft Edge 117+ or Safari 17.4+.

```sh
git clone https://github.com/shakamine/Cultr.git
cd Cultr
```

- **[Docker](docs/reference/container.md)** — Build and run the Linux AMD64 image with R and all required packages included.
- **[R 4.6.x or Shiny Server](docs/reference/setup.md)** — Run `Rscript --vanilla scripts/setup.R` to install the packages in [renv.lock](renv.lock).

Open **Help (?)** in Cultr for step-by-step instructions. See the [changelog](CHANGELOG.md) for version history.

## License

[MIT License](LICENSE) © 2026 Shoshin Akamine
