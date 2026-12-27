# Cultr

Cultr is a cell culture logbook and planner for small labs. Record observations, compare growth across runs and turn past records into your next schedule.

<p>
  <img src="docs/demo/cultures.png" width="79%" align="top" alt="Four demo groups side by side with Group by lineage turned off">
  <img src="docs/demo/phone.png" width="18%" align="top" alt="The same ungrouped grid and quick actions on a phone">
</p>

## Highlights

- **Lightweight and easy to use** — Record observations and feeds for several groups in one save. Cultr runs in R Shiny and stores the logbook in a single SQLite database.
- **Desktop and mobile** — Open the same logbook in a PC or phone browser. Record work from the grid or list, check History and update plans on either device.
- **Lineage and growth comparison** — Trace ancestors on a timeline or family tree. Compare confluence or cell density across runs. For **suspension cultures (beta)**, compare live cells per mL or total live cells.
- **Culture planning** — Reuse records from History or Compare, set Day 0 and preview the calendar. Print a checklist or a worksheet with space for measurements, then link results to the plan.
- **[AI integration](#ai-integration)** — **Ask Cultr (beta)** answers questions, links to History or Help and opens record forms. The built-in MCP server also works with Codex.
- **[Flexible deployment](#setup)** — Run Cultr directly in R, on Shiny Server or with **Docker (beta)**.

> **For local or trusted private LAN use only.** Cultr has no built-in login. Do not expose the app or its MCP endpoint to the public internet.

## Screenshots on desktop and mobile

<details>
<summary>Current cultures, Observe / Feed and History</summary>

**Group by lineage**

Current cultures groups related entries by default. H11 and H13 share the same origin, H10. Turn off **Group by lineage** for the compact grid shown above.

<p>
  <img src="docs/demo/grouped-list.png" width="80%" align="top" alt="Current cultures in List view with four groups under three lineage headings">
  <img src="docs/demo/grouped-phone.png" width="17%" align="top" alt="The default grouped grid on a phone with H11 and H13 together under H10">
</p>

**One save for two groups**

H11 has a reading. H13 has a reading and a feed. Save skips the two blank groups.

<p>
  <img src="docs/demo/entry.png" width="62%" align="top" alt="Observe / Feed with H11 at 70%, H13 at 60% with Feed checked, and the Save 2 groups button">
  <img src="docs/demo/entry-phone.png" width="36%" align="top" alt="The same two drafts on a phone with Prev, Next and Reset controls">
</p>

**Group history**

Track treatments and frozen stock, rename or split groups with Regroup, and preview how corrections affect later entries. Find groups by former labels and free up names by archiving ended groups.

<p>
  <img src="docs/demo/history.png" width="79%" align="top" alt="H13 with the current groups on the left, one active treatment and its history on the right">
  <img src="docs/demo/history-phone.png" width="18%" align="top" alt="H13 on a phone with recording actions and a link back to Current cultures">
</p>

</details>

<details>
<summary>Lineage timeline and family tree</summary>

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
<summary>Growth comparisons</summary>

**Adherent cultures**
<p>
  <img src="docs/demo/compare.png" width="74%" align="top" alt="Confluence for H11, H01, H02 and H03 aligned by days since start">
  <img src="docs/demo/compare-phone.png" width="24%" align="top" alt="The same confluence comparison on a phone">
</p>

**Suspension cultures (beta)**
<p>
  <img src="docs/demo/suspension.png" width="76%" align="top" alt="Live cells per mL for C02 and C01, with open circles for the Day 0 seeding densities">
  <img src="docs/demo/suspension-phone.png" width="22%" align="top" alt="Total live cells for the same groups on a phone. C02 has no total on day 2 because its volume was left blank.">
</p>

</details>

<details>
<summary>From History to a new schedule</summary>

**Reuse in Plans**

Filter H11 History by operation and select all three observations. Changing Day 0 preserves the two-day gaps.

<p>
  <img src="docs/demo/reuse.png" width="76%" align="top" alt="H11 History filtered to three observations on days 0, 2 and 4 with H11 as the target">
  <img src="docs/demo/reuse-phone.png" width="22%" align="top" alt="The same selected records and Open new schedule on a phone">
</p>

**Day 0 preview**
<p>
  <img src="docs/demo/editor.png" width="76%" align="top" alt="Three observations from H11 History scheduled for Day 0, Day 2 and Day 4">
  <img src="docs/demo/editor-phone.png" width="22%" align="top" alt="Reviewing copied items and changing the starting day on a phone">
</p>

**Schedule in grid**

Choose an action and tap the days for each group. Saved items stay visible while you plan follow-ups for new groups.

<p>
  <img src="docs/demo/matrix.png" width="76%" align="top" alt="One week of plans by group with saved and draft actions">
  <img src="docs/demo/matrix-phone.png" width="22%" align="top" alt="The same planning grid with a pinned group column on a phone">
</p>

**Plans**
<p>
  <img src="docs/demo/plans.png" width="84%" align="top" alt="Two-week calendar with pending and completed items">
  <img src="docs/demo/plans-phone.png" width="14%" align="top" alt="Two weeks of plans arranged vertically on a phone">
</p>

</details>

## AI integration

**Ask Cultr (beta)** can [prepare a draft](docs/reference/ask-cultr.md#open-a-record-form) from your message. You review the values in Preview and decide what to save. [Connect a local or hosted model](docs/reference/openai-compatible-api.md) through an OpenAI-compatible API. External models can receive questions, retrieved records and [unsaved form fields](docs/reference/ask-cultr.md#form-attachments). Use **Review fields** or clear **Include form** before sending. A red recording icon indicates [optional server logging](docs/reference/openai-compatible-api.md#optional-server-logging).

The **Model Context Protocol (MCP) server** starts with Shiny and works without Ask Cultr. [Set up Codex](docs/reference/mcp.md) for read-only review or full access, including previews and saves.

<details>
<summary>Example reply and prompts · Desktop and phone</summary>

This sample reply uses a mock API and fictional [demo](#demo) records. Use the History buttons to check the source readings.

<p>
  <img src="docs/demo/ask.png" width="77%" align="top" alt="Ask Cultr beside H13 History, comparing the latest confluence readings for H11 (65%) and H13 (59%)">
  <img src="docs/demo/ask-phone.png" width="21%" align="top" alt="The comparison table on a phone with buttons to open H11 and H13 History">
</p>

**Trace a group**

> Which HEK999 (Demo) groups are active in Cultr? Trace H13 back to its original group. Leave the records unchanged.

**Advanced · [Compare growth across past logs](docs/reference/mcp.md#compare-growth-across-past-logs)**

> Compare H11's recorded confluence with H01, H02 and H03 from the Cultr demo. Align the groups by days since start. Show days 2, 4 and 6, keep missing readings blank and compare H11 with the historical median in percentage points. Leave the records unchanged.

</details>

## Setup

**New installation?** Cultr 6 creates an empty database on first use.

**Upgrading from Cultr 5?** [Convert a standalone backup](docs/reference/upgrade.md) before starting Cultr 6 with your data. Keep the original for rollback. The converter removes three retired observation fields.

Use Firefox 121+, Google Chrome 117+, Microsoft Edge 117+ or Safari 17.4+.

```sh
git clone https://github.com/shakamine/Cultr.git
cd Cultr
```

- **[R 4.6.x or Shiny Server](docs/reference/setup.md)** — Run `Rscript --vanilla scripts/setup.R` to install the packages in [renv.lock](renv.lock). For direct use, start Cultr with `Rscript --vanilla scripts/run.R`.
- **[Docker (beta)](docs/reference/container.md)** — Use the Dockerfile to build a Linux AMD64 image locally with R and all required packages.

Export records as JSON or Markdown. Use **Options → Backup & restore** for manual and automatic backups or to restore the database.

## Demo

[Generate a separate demo database](docs/reference/setup.md#demo-database) to try Cultr with fictional records and plans dated around today. Try **H11 → History → Reuse in Plans** or **C02 → Compare**.

Using **Options → Backup & restore → Load demo data** in the app replaces **the entire database for all users**. Cultr asks twice for confirmation and creates a **Before reset** backup first.

Open **Help (?)** in Cultr for step-by-step instructions. See the [changelog](CHANGELOG.md) for version history.

## License

[MIT License](LICENSE) © 2026 Shoshin Akamine
