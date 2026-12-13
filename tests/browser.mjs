// Run via the Python acceptance scripts with an isolated fixture.
import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';
import { exerciseForms } from './form_layout.mjs';
import { exerciseLineage } from './lineage.mjs';
import { exerciseGrid } from './grid.mjs';
import { exerciseCompare } from './compare.mjs';
import { exerciseExport } from './export.mjs';
import { exercisePlans } from './plans.mjs';
import { exercisePlanLinks } from './plan_links.mjs';
import { exercisePlanShift } from './plan_shift.mjs';
import { exercisePlanTemplates } from './plan_templates.mjs';
import { exercisePlanPrint } from './plan_print.mjs';
import { exercisePlanAmounts } from './plan_amounts.mjs';
import { exerciseBackup, exerciseBackupFailure } from './backup.mjs';
import { exerciseHelp } from './help.mjs';

const [url, mode] = process.argv.slice(2);
const text = value => 'document.body?.innerText.includes(' + JSON.stringify(value) + ')';
const result = {
  live: 'Shiny records, live MCP refresh and browser entry workflow',
  verify: 'Shiny records after restart',
  'read-only': 'live browser inventory',
  branch: 'browser partial passage, counted seeding, split, treatment and identification',
  lifecycle: 'freeze, partial thaw, live balance refresh, harvests, end and corrections',
  'two-tabs': 'one committed concurrent edit, one stale preview and a successful fresh edit',
  forms: 'responsive input, time selection, dose switching and external thaw',
  edits: 'label conflicts, history edits and unlabeled frozen stock',
  inventory: 'reference, quantity, passage, duplicate frozen names and count format edits',
  collections: 'optional sample labels and collection volume editing in both units',
  'split-sort': 'partial split, identification, inventory sorting, destination number and optional disposal reason',
  lineage: 'timeline and tree switching, branch selection, filters, History and responsive layout',
  grid: 'Options, culture grid and list, selection, preferences, sorting and Lineage navigation',
  compare: 'Compare filtering, mobile layout, shared record edits and History navigation',
  export: 'History and Compare export settings, previews and JSON and Markdown downloads',
  plans: 'Plans workspace, scheduling, editing, duplication and view preferences',
  'plan-links': 'scheduled records, manual links and group transitions',
  'plan-shift': 'preview and postpone remaining items in a plan',
  'plan-templates': 'save and apply templates with shared group roles',
  'plan-print': 'schedule print scopes, filters and multipage Letter and A4 checklists',
  'plan-amounts': 'selected quantity, optional schedule amounts, record drafts and independent actuals',
  backup: 'automatic and manual backups, download, upload, two-tab restore and rollback',
  help: 'contextual Help, glossary, tooltips and intact Passage and schedule drafts',
  'backup-failure': 'persistent backup warning, continued entry and successful retry'
};

if (!url || !Object.hasOwn(result, mode))
  throw new Error('Expected a URL and a test mode from ' + Object.keys(result).join(', '));
if (mode.startsWith('backup') && (url !== process.env.CULTR_BACKUP_FIXTURE || new URL(url).hostname !== '127.0.0.1'))
  throw new Error('Run restore checks only on the disposable loopback app in tests/backup_acceptance.py.');

async function raceTwoTabs(first) {
  const tabs = [first, await first.openTab()];
  for (const [index, tab] of tabs.entries()) {
    await tab.until(text('60% confluence'), 'source history in each tab');
    await tab.click('feed');
    await tab.fill('medium', 'Tab medium ' + (index + 1));
    await tab.click('preview');
    await tab.page.locator('#commit').waitFor();
  }
  await Promise.all(tabs.map(({page}) => page.locator('#commit').click()));
  const outcomes = await Promise.all(tabs.map(async ({page}) => {
    const message = page.locator('.shiny-notification').filter({hasText:/Record saved\.|Group changed after preview\./});
    return (await message.first().innerText()).includes('Group changed after preview.');
  }));
  assert.equal(outcomes.filter(Boolean).length, 1);
  const {until, fill, save} = tabs[outcomes.indexOf(true)];
  await until(text('Tab medium ' + (outcomes.indexOf(false) + 1)), 'winning edit in the conflicted tab');
  await until('!document.getElementById("record-review") && !!document.getElementById("medium")?.getClientRects().length',
    'editable draft after the conflict');
  await fill('medium', 'Reconciled medium');
  await save();
  for (const {page} of tabs) await page.getByText('Reconciled medium').first().waitFor();
}

await runBrowser(url, mode, async controls => {
  const {page, click, fill, until, evaluate, save, tap} = controls;
  if (mode === 'read-only') {
    await until('!!document.querySelector("#current_table .empty, #current_table tbody tr")', 'the live inventory');
    await fill('inventory', 'frozen');
    await until(text('No frozen stock on this page.') + ' || ' + text('Remaining / frozen'), 'the live frozen inventory');
    await until('!!document.querySelector("#external_thaw")?.getClientRects().length', 'external vial action');
    await fill('inventory', 'ended');
    await until('document.querySelector("#inventory_title")?.textContent === "Ended cultures"', 'the ended inventory');
    await click('tab_plans');
    await until('document.querySelector("#plans_view [data-plan-view]")?.getClientRects().length', 'the Plans workspace');
    await click('tab_cultures');
    await until('document.querySelector("#inventory_title")?.getClientRects().length && document.querySelector("#inventory_title").textContent === "Ended cultures"', 'return to the same inventory');
  } else {
    await until(['G01', '60%', 'representative', '5 ×'].map(text).join(' && '),
      'the five-dish culture and its representative observation');
  }
  if (mode === 'verify') {
    await page.locator('#current_table').getByRole('button',{name:'UI group',exact:true}).click();
    await page.locator('#details .history-list').filter({hasText:'Browser feed'}).waitFor();
  }
  if (mode === 'live') {
    process.stdout.write('READY\n');
    await until(text('External feed fixture'), 'MCP write to appear without refreshing');
    await click('masters'); await click('add_line'); await fill('line_name', 'Browser line'); await save();
    await click('masters'); await click('add_vessel'); await fill('vessel_name', 'Browser dish'); await save();
    await click('new_group'); await fill('label', 'UI group');
    await page.locator('#cell_line_id').evaluate((el, label) => {
      el.selectize.setValue(Object.values(el.selectize.options).find(o => o.label === label).value);
    }, 'Browser line');
    await page.locator('#vessel_id').selectOption({label:'Browser dish'});
    await save();
    await until('document.querySelector(".detail h2")?.textContent === "UI group"', 'browser-created group');
    await click('observe'); await fill('confluence_pct', '60'); await save();
    await until(text('60% confluence'), 'saved browser observation');
    await click('feed'); await fill('medium', 'Browser feed'); await save();
    await until(text('Browser feed'), 'saved browser feed');
  }
  const scenarios = {
    forms:exerciseForms, lineage:exerciseLineage, grid:exerciseGrid, compare:exerciseCompare, export:exerciseExport,
    plans:exercisePlans,
    'plan-links':exercisePlanLinks, 'plan-shift':exercisePlanShift, 'plan-templates':exercisePlanTemplates,
    'plan-print':exercisePlanPrint, 'plan-amounts':exercisePlanAmounts, 'two-tabs':raceTwoTabs,
    backup:exerciseBackup, 'backup-failure':exerciseBackupFailure, help:exerciseHelp
  };
  if (scenarios[mode]) await scenarios[mode](controls);
  async function openEdit(title, field) {
    const entry = page.locator('.detail .history-item').filter({hasText:title}).locator('[data-correct-id]').first();
    await entry.click();
    if (field) await fill('field',field);
  }
  if (mode === 'inventory') {
    assert.equal(await evaluate('document.querySelector(".history-guide")'),null);
    async function reference(kind) {
      await click('masters');
      await tap('[data-kind=' + kind + ']');
    }
    await reference('edit_cell_line');
    await fill('line_name','Renamed line');
    await fill('reason','Confirmed name');
    await save();
    await until(text('Renamed line'), 'revised cell line');
    await reference('edit_cell_line');
    await until('document.querySelector(".modal-body")?.textContent.includes("Confirmed name")','reference edit history');
    await tap('.modal-footer [data-dismiss=modal]');
    await reference('edit_vessel');
    await fill('vessel_name','Revised dish');
    await fill('reason','Confirmed vessel');
    await save();
    await until(text('Revised dish'), 'revised vessel name in inventory');
    async function correct(title, field, value, id='edit_' + field) {
      await openEdit(title,field);
      await fill(id,value);
      await fill('reason','Corrected worksheet');
      await save();
    }
    await correct('Group registered','quantity','7');
    await until(text('7 × Revised dish'), 'updated group');
    await page.locator('.history-event summary').filter({hasText:'60% confluence'}).click();
    await until(text('sampled out of 7') + ' && ' + text('Entry'), 'updated observation details');
    await correct('Group registered','passage','3');
    await until(text('Passage number · (empty) → 3'), 'passage edit history');
    await fill('cell_format','compact');
    await click('action_freeze');
    await fill('vial_mode','cells');
    const countField='document.getElementById("cells_per_vial").value';
    for (const [input,short,grouped] of [
      ['999','999','999'],['1000','1K','1,000'],['5k','5K','5,000'],
      ['999999','999.999K','999,999'],['1M','1M','1,000,000'],
      ['1.000001 m','1.000001M','1,000,001'],['2.5E6','2.5M','2,500,000']
    ]) {
      await fill('cells_per_vial',input);
      assert.equal(await evaluate(countField),short);
      await fill('cell_format','grouped');
      assert.equal(await evaluate(countField),grouped);
      await fill('cell_format','compact');
      assert.equal(await evaluate(countField),short);
    }
    for (const bad of ['1MK','5K2','1e3K','1,20M']) {
      await fill('cells_per_vial',bad);
      assert.equal(await evaluate(countField),bad);
    }
    await tap('.modal-footer [data-dismiss=modal]');
    await fill('cell_format','scientific');
    for (const n of [1,2]) {
      await click('action_freeze');
      await fill('vial_mode','cells');
      await fill('cells_per_vial',n===1?'500,000':'5.0 x 10^5');
      await fill('performed_mode','pick');
      await evaluate(`void $('#performed_day input').bsDatepicker('setUTCDate',new Date(Date.UTC(2026,11,10))).trigger('change')`);
      await until('!!document.querySelector("#performed_slot option[value=\\\"2026-12-10T15:15:00Z\\\"]")','time choices');
      await fill('performed_slot','2026-12-10T15:15:00Z');
      await save();
      await until(text('Unlabeled 2026-12-10 10:15') + ' && ' + text('5.0E5 cells per vial'), 'freeze time and count');
      if (n===1) assert.ok(!await evaluate('/Unlabeled 2026-12-10 10:15 · [a-f0-9]{8}/.test(document.body.innerText)'));
    }
    await correct('vial frozen','vials','3');
    await fill('inventory','frozen');
    await until(text('3 / 3'), 'new frozen balance');
    const names = await evaluate('Array.from(document.querySelectorAll("#current_table tbody tr"), tr=>tr.cells[0].firstChild.textContent.trim())');
    assert.equal(new Set(names).size,2);
    assert.ok(names.every(name=>/^Unlabeled 2026-12-10 10:15 · [a-f0-9]{8}$/.test(name)),names);
    await fill('cell_format','grouped');
    await until(text('500,000 cells per vial'), 'comma display');
    await fill('inventory','active');
    await click('action_passage');
    await fill('dest_1_label','New group');
    await click('add_output');
    await fill('dest_1_label','G02');
    await fill('dest_2_label','G00');
    await tap('.group-label-field:has(#dest_2_label) .auto-label');
    await until('document.getElementById("dest_2_label").value==="G03"', 'skip both saved and pending names');
    await fill('dest_1_label','New group');
    await fill('dest_2_label','Sibling group');
    await save();
    await until(text('Edit linked record'), 'linked passage');
    const event = page.locator('.detail .history-event').first();
    const summary = event.locator('summary').first();
    assert.equal(await event.getAttribute('open'),null);
    assert.ok(!(await summary.textContent()).includes("Sibling group"));
    await summary.click();
    await until(text('Parent group') + ' && ' + text('Sibling group'), 'expanded history');
    assert.ok(await event.evaluate(el => el.querySelector('table').offsetWidth > el.offsetWidth * 0.85));
    await summary.click();
    await tap('.detail [data-passage-group]');
    await until(text('Edit passage · New group'),'correction anchored at selected child');
    assert.equal(await evaluate('document.getElementById("edit_passage").value'),'4');
    await fill('edit_passage','7');
    await fill('reason','Correct child only');
    await click('preview');
    await until('document.getElementById("record-review")?.innerText.includes("New group")','child passage preview');
    assert.ok(await evaluate('!/(Sibling group|G01)/.test(document.getElementById("record-review").innerText)'));
    await click('commit');
    await until(text('Passage number · 4 → 7'),'child passage audit');
    await fill('search','');
    await until('document.querySelectorAll("#current_table tbody tr").length===3','both siblings and source');
    const passages = await evaluate('Object.fromEntries(Array.from(document.querySelectorAll("#current_table tbody tr"),tr=>[tr.cells[0].querySelector("button").textContent.trim(),tr.cells[1].textContent.trim()]))');
    assert.equal(passages['New group'],'7');
    assert.equal(passages['Sibling group'],'4');
    assert.equal(passages.G01,'3');
    await correct('Parent group','destination_quantities','2','edit_destination_quantities_1');
    await until(text('2 × Revised dish') + ' && ' + text('New group 1, Sibling group 1 → New group 2'),'corrected destination quantity');
    await page.reload();
    await until('document.getElementById("cell_format")?.value === "grouped"','display preference after reload');
  }
  if (mode === 'edits') {
    async function edit(record, field) {
      await openEdit(record,field);
      await fill('reason','Reviewed the log');
    }
    await edit('60% confluence','method');
    await fill('edit_method','Updated method');
    await save();
    await until(text('60% confluence · Updated method') + ' && ' + text('Visual estimate → Updated method'), 'revised observation and audit');
    await click('action_passage');
    await fill('dest_1_label','G01');
    await until('document.getElementById("dest_1_label_status").textContent.includes("in use")','partial passage conflict');
    assert.equal(await evaluate('!!document.querySelector("[data-reuse-label]")?.getClientRects().length'),false);
    await fill('harvested','5');
    await until('document.getElementById("dest_1_label_status").textContent.includes("reused")','full passage reuse');
    await click('add_output');
    await tap('.group-label-field:has(#dest_2_label) [data-reuse-label]');
    assert.equal(await page.locator('#dest_2_label').inputValue(),'G01');
    await until('document.getElementById("dest_2_label_status").textContent.includes("another destination")','duplicate across tabs');
    await tap('.modal-footer [data-dismiss=modal]');
    await click('action_freeze');
    await fill('vial_mode','cells');
    await fill('cells_per_vial','3000');
    await fill('vial_mode','wells');
    await fill('wells_per_vial','1.5');
    await fill('confluence_pct','70');
    await click('preview');
    await until(text('No frozen stock label entered') + ' && ' + text('1.5 well equivalents per vial at 70%'), 'unlabeled stock warning and optional contents');
    await click('commit');
    await until('!document.getElementById("shiny-modal")', 'freeze save');
    await edit('Unlabeled','stock_label');
    await fill('edit_stock_label','Lot A');
    await save();
    await edit('Lot A','vial_contents');
    await fill('vial_mode','cells');
    await fill('cells_per_vial','4.5K');
    await save();
    await until(text('1.5 well equivalents per vial at 70% confluence → 4.5E3 cells per vial'), 'stock contents audit');
    await fill('cell_format','power');
    await until(text('4.5 x 10^3 cells per vial'), 'power display');
    await fill('cell_format','compact');
    await until(text('4.5K cells per vial'), 'compact display in history');
    await page.reload();
    await until('document.getElementById("cell_format")?.value === "compact" && '+text('4.5K cells per vial'),
      'compact display preference after reload');
    await fill('cell_format','grouped');
    await fill('inventory','frozen');
    await until(text('Lot A') + ' && ' + text('4,500 cells per vial'), 'revised lot in frozen inventory');
    await fill('inventory','active');
    await click('action_passage');
    await fill('dest_1_label','Linked child');
    await save();
    await until(text('Edit linked record'), 'edit action on child history');
    await tap('.detail [data-correct-id]');
    await until(text('Edit record · G01'), 'edit on original group');
    await fill('replacement_note','Linked revision');
    await fill('reason','Checked shared history');
    await save();
    await until(text('Checked shared history') + ' && ' + text('Linked revision'), 'child audit');
    await tap('.detail [data-source-id]');
    await until('document.querySelector("#source_records")?.textContent.includes("Checked shared history")', 'parent audit');
  }
  if (mode === 'split-sort') {
    const order = 'Array.from(document.querySelectorAll("#current_table [data-culture-id]"),b=>b.textContent).join(",")';
    const review = async message => {
      await click('preview');
      await until('document.getElementById("record-review")?.innerText.includes('+JSON.stringify(message)+')',message);
      await click('commit');
      await until('!document.getElementById("shiny-modal")','commit completed');
    };
    assert.equal(await evaluate('document.getElementById("culture_sort").value'),'last_observation_desc');
    await click('action_split_group');
    await fill('dest_1_label','A01'); await fill('dest_1_quantity','2');
    await until(text('3 of 5 dishes remain'),'inline balance for a partial split');
    await review('3 of 5 remain in the source group');
    await until('document.querySelector(".detail h2")?.textContent==="A01" && '+text('Earlier · G01'),'inherited observation');
    await fill('search','');
    await until(order+'==="A01,G01" && '+text('3 ×')+' && document.querySelector("#current_table tbody tr").innerText.includes("From G01")',
      'inherited observation and source have the same timestamp');
    await click('observe'); await fill('confluence_pct','70'); await save();
    await until(order+'==="A01,G01" && document.querySelector("#current_table tbody tr").innerText.includes("70%")','latest observation first');
    await fill('culture_sort','last_observation_asc');
    await until(order+'==="G01,A01"','oldest observation first');
    await click('action_passage');
    await until('!!document.getElementById("destination_passage")','destination number when source unknown');
    assert.equal(await evaluate('document.getElementById("destination_passage").closest("details").open'),false);
    await tap('details:has(#destination_passage) > summary');
    await fill('destination_passage','8'); await fill('dest_1_label','Z01');
    await review('Destination passage · 8');
    await until(text('Passage 8'),'reported destination number');
    await fill('search','');
    await fill('culture_sort','time_since_start_asc');
    await until(order+'==="Z01,A01,G01"','shortest duration first with label tie-break');
    await fill('culture_sort','time_since_start_desc');
    await until(order+'==="A01,G01,Z01"','longest duration first');
    await click('action_passage');
    await until('!!document.getElementById("dest_1_label")','passage with a known source number');
    assert.equal(await evaluate('!!document.getElementById("destination_passage")'),false);
    await tap('.modal-footer [data-dismiss=modal]');
    await until('!document.getElementById("shiny-modal")','close passage');
    await click('action_split_group');
    await until('document.getElementById("split_mode")?.value==="identify"','single vessel identification');
    await fill('label','Tracked'); await save();
    await until(text('Identified as Tracked'),'individual label saved');
    const historyTitle = 'document.querySelector("#source_records .history-head h3")?.textContent';
    const parentLink = page.locator('#source_records [data-source-id]').first();
    const orderButton = 'document.querySelector("#source_records [data-history-order]")';
    await tap('.detail [data-source-id]');
    await until(historyTitle+'==="Z01" && '+orderButton+'.dataset.historyOrder==="desc"','oldest first in source history');
    await tap('#source_records [data-history-order]');
    await until(orderButton+'.dataset.historyOrder==="asc"','switch the first source to newest first');
    await parentLink.click();
    await until(historyTitle+'==="A01"','second source');
    await tap('#source_records [data-history-order]');
    await until(orderButton+'.dataset.historyOrder==="desc"','second source in ascending order');
    await parentLink.click();
    await until(historyTitle+'==="G01"','original source');
    await click('source_back');
    await until(historyTitle+'==="A01" && '+orderButton+'.dataset.historyOrder==="desc"','back one source');
    await click('source_back');
    await until(historyTitle+'==="Z01" && '+orderButton+'.dataset.historyOrder==="asc"','restore source sort');
    await click('source_back');
    await until('!document.getElementById("shiny-modal") && document.querySelector(".detail h2").textContent==="Tracked"','back to inventory');
    await click('action_end'); await fill('disposition','disposed');
    await click('preview');
    await until('document.querySelector("#record-review .record-warning")?.textContent.includes("reason for ending") && '+
      'document.getElementById("record-review").innerText.includes("disposed")','disposal and optional reason warning');
    await click('commit');
    await until('!document.getElementById("shiny-modal")','disposal committed');
    await fill('inventory','ended');
    await until(text('disposed')+' && '+text('Identified as Tracked'),'disposal without a reason in history');
  }
  if (mode === 'branch') {
    const selected = name => page.locator('#details').getByRole('heading',{name,exact:true}).waitFor();
    await selected('G01');
    await click('action_passage');
    await fill('volume_ml', '5'); await fill('count_mode', 'live'); await fill('concentration','1200000');
    await fill('viability_pct','80'); await fill('dest_1_label','Child plates'); await fill('dest_1_quantity','3');
    await page.locator('#dest_1_vessel_id').selectOption({label:'Example plate'});
    await save();
    // A save first filters to the new child. Wait for that round-trip before
    // changing the search, otherwise the pending refresh closes More actions.
    await selected('Child plates');
    await fill('search','G01');
    await page.locator('#current_table').getByRole('button',{name:'G01',exact:true}).click();
    await selected('G01');
    await click('action_split_group');
    await fill('dest_1_label','G02'); await fill('dest_1_quantity','2');
    await until(text('2 of 4 dishes remain'),'split remainder');
    await click('add_output');
    await fill('dest_2_label','G03'); await fill('dest_2_quantity','2'); await save();
    await selected('G02'); await click('action_treat'); await fill('treatment','Plasmid A'); await save();
    await page.locator('#details .history-item').filter({hasText:'Plasmid A'}).waitFor();
    await click('action_split_group'); await fill('split_mode','identify');
    await fill('label','Tracked dish'); await save();
    await selected('Tracked dish');
    await until(text('Earlier · G01')+' && '+text('Earlier · G02')+' && '+text('60% confluence')+' && '+text('Plasmid A'),
      'inherited pre-split and pre-identification records');
    await until('document.querySelector("#current_table").innerText.includes("From G01")','inherited Last observation');
    const times = 'Array.from(document.querySelectorAll(".detail .history-time"),t=>t.dateTime)';
    const ascending = await evaluate(times);
    assert.deepEqual(ascending,ascending.slice().sort());
    await tap('.detail [data-history-order]');
    await until('document.querySelector(".detail [data-history-order]").dataset.historyOrder==="asc"','newest first');
    assert.deepEqual(await evaluate(times),ascending.reverse());
    await click('observe'); await fill('scope','individual'); await fill('confluence_pct','65'); await save();
  }
  if (mode === 'collections') {
    await click('action_harvest_supernatant');
    await until('!!document.querySelector("#volume_unit")','collection unit selector');
    assert.equal(await evaluate('document.querySelector("#volume_unit").value'),'mL');
    await fill('volume_unit','uL');
    await fill('volume_ml','250');
    await click('preview');
    await until(text('250 μL'),'volume in input unit');
    await click('commit');
    await until('!document.getElementById("shiny-modal") && '+text('250 μL'),'unlabeled collection');
    await until(text('5 ×'),'unchanged count after collecting supernatant');
    const media = page.locator('.detail .history-item').filter({hasText:'Collect supernatant'});
    assert.ok(!(await media.textContent()).includes('active vessels'));
    await openEdit('Collect supernatant','volume_ml');
    assert.equal(await evaluate('document.getElementById("edit_volume_unit").value'),'uL');
    assert.equal(await evaluate('document.getElementById("edit_volume_ml").value'),'250');
    await fill('edit_volume_unit','mL');
    await fill('edit_volume_ml','0.5');
    await fill('reason','Unit correction');
    await save();
    await until(text('250 μL → 0.5 mL'),'unit-aware edit history');
    await click('action_harvest_cells');
    await save();
    await until(text('5 → 4 active vessels'),'unlabeled cell harvest with no volume');
  }
  if (mode === 'lifecycle') {
    await click('action_freeze'); await fill('label', 'Fixture frozen stock'); await fill('vials', '4');
    await fill('storage_location','Fixture freezer'); await save();
    await fill('inventory','frozen');
    await until(text('Fixture frozen stock') + ' && ' + text('4 / 4'), 'stock and freezer balance');
    process.stdout.write('STOCK READY\n');
    await until(text('3 / 4'), 'remote thaw to update the open inventory');
    await tap('[data-thaw-id]');
    await fill('label','Browser thaw'); await fill('quantity','2'); await save();
    await until('document.querySelector(".detail h2")?.textContent === "Browser thaw"', 'new culture');
    await click('action_harvest_supernatant'); await fill('label','Media fixture'); await fill('volume_ml','1'); await save();
    await until(text('Media fixture · 1 mL'), 'collected volume in history');
    assert.ok(!await evaluate(text('2 → 2 active vessels')));
    await click('action_harvest_cells'); await fill('label','Cells fixture'); await save();
    await until(text('1 ×'), 'one vessel left after cell harvest');
    await click('action_end'); await fill('reason','Fixture complete'); await save();
    await fill('inventory','ended');
    await until(text('Fixture complete'), 'ended group history');
    await openEdit('Fixture complete');
    await fill('replacement_note','Reviewed end note'); await fill('reason','Add recorder note'); await save();
    await until(text('Add recorder note') + ' && ' + text('Reviewed end note'), 'recorded end annotation');
    await fill('inventory','active'); await fill('search','G01');
    await until('document.querySelector(".detail h2")?.textContent === "G01"', 'source culture');
    await openEdit('60% confluence');
    await fill('replacement_pct','65'); await fill('reason','Fixture transcription'); await save();
    await until(text('65% confluence') + ' && ' + text('Fixture transcription'), 'effective observation and correction');
  }
});
console.log('PASS: ' + result[mode] + '.');
