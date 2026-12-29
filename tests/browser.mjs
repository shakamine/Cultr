// Run via the Python acceptance scripts with an isolated fixture.
import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';
import { exerciseForms } from './form_layout.mjs';
import { exerciseInputValidation } from './input_validation.mjs';
import { exerciseLineage } from './lineage.mjs';
import { exerciseGrid } from './grid.mjs';
import { exerciseCompare } from './compare.mjs';
import { exerciseDensity } from './density.mjs';
import { exerciseExport } from './export.mjs';
import { exercisePlans } from './plans.mjs';
import { exercisePlanLinks } from './plan_links.mjs';
import { exercisePlanShift } from './plan_shift.mjs';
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
  branch: 'multi-destination passage, full and partial splits, treatment and inherited observations',
  lifecycle: 'freeze, partial thaw, live balance refresh, harvests, end and corrections',
  'two-tabs': 'one committed concurrent edit, one stale draft and a successful fresh entry',
  forms: 'responsive input, time selection, dose switching and external thaw',
  'input-validation': 'strict dates, incomplete numbers and selection after renaming or registering a group',
  edits: 'label conflicts, history edits and unlabeled frozen stock',
  inventory: 'reference, quantity, passage, duplicate frozen names and count format edits',
  collections: 'optional sample labels and collection volume editing in both units',
  'split-sort': 'partial split, inventory sorting, destination passage, source history and End',
  lineage: 'timeline and tree switching, branch selection, filters, History and responsive layout',
  grid: 'Options, culture grid and list, selection, preferences, sorting and Lineage navigation',
  compare: 'Compare filtering, mobile layout, shared record edits and History navigation',
  density: 'Compare cell density, elapsed and calendar axes, missing readings and original records',
  export: 'History and Compare export settings, previews and JSON and Markdown downloads',
  plans: 'Plans workspace, scheduling, editing, duplication and view preferences',
  'plan-links': 'scheduled records, manual links and group transitions',
  'plan-shift': 'preview and postpone remaining items in a plan',
  'plan-print': 'schedule print scopes, filters and multipage Letter and A4 checklists and worksheets',
  'plan-amounts': 'selected quantity, optional schedule amounts, record drafts and independent actuals',
  backup: 'automatic and manual backups, download, upload, two-tab restore, double-confirmed resets and rollback',
  help: 'contextual Help, glossary, tooltips and intact Passage and schedule drafts',
  'backup-failure': 'persistent backup warning, blocked reset without a safety backup, continued entry and retry'
};

if (!url || !Object.hasOwn(result, mode))
  throw new Error('Expected a URL and a test mode from ' + Object.keys(result).join(', '));
if (mode.startsWith('backup') && (url !== process.env.CULTR_BACKUP_FIXTURE || new URL(url).hostname !== '127.0.0.1'))
  throw new Error('Run restore checks only on a disposable loopback app from the Python test runners.');

async function raceTwoTabs(first) {
  // Feed saves directly. Open the same saved entry for editing in both tabs
  // so both drafts share a revision and only one of them can commit.
  await first.openGroup('G01');
  await first.click('feed');
  await first.fill('medium','Shared entry');
  await first.click('save_record');
  await first.page.locator('#shiny-modal').waitFor({state:'detached'});
  const tabs = [first, await first.openTab()];
  for (const [index, tab] of tabs.entries()) {
    if (index) await tab.openGroup('G01');
    await tab.page.locator('#details [data-event-kind=feed] [data-correct-id]').click();
    await tab.fill('edit_medium', 'Tab medium ' + (index + 1));
    await tab.page.locator('#save_record').waitFor();
  }
  await Promise.all(tabs.map(({page}) => page.locator('#save_record').click()));
  const outcomes = await Promise.all(tabs.map(async ({page}) => {
    const message = page.locator('.shiny-notification').filter({hasText:/Changes saved\.|Records changed\./});
    return (await message.first().innerText()).includes('Records changed.');
  }));
  assert.equal(outcomes.filter(Boolean).length, 1);
  const {until, fill, click, tap, page} = tabs[outcomes.indexOf(true)];
  await until(text('Tab medium ' + (outcomes.indexOf(false) + 1)), 'winning edit in the conflicted tab');
  await until('!document.getElementById("record-review") && !!document.getElementById("edit_medium")?.getClientRects().length',
    'editable draft after the conflict');
  await tap('.modal-footer [data-dismiss=modal]');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await click('feed');
  await fill('medium', 'Reconciled medium');
  await click('save_record');
  for (const {page} of tabs) {
    await page.locator('#details .history-headline').filter({hasText:'Reconciled medium'}).waitFor();
    assert.equal(await page.locator('#details [data-event-kind=feed]').count(),2);
    assert.equal(await page.locator('#details [data-event-kind=feed] .history-change').count(),1);
  }
}

await runBrowser(url, mode, async controls => {
  const {page, click, fill, until, evaluate, save, tap, openGroup} = controls;
  const selected = name => page.locator('#details').getByRole('heading',{name,exact:true}).waitFor();
  const history = (kind, root='#details') => page.locator(root+' [data-event-kind='+kind+']');
  const closeRecord = async id => {
    await click(id);
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  };
  const direct = () => closeRecord('save_record');
  async function openEdit(kind) {
    await history(kind).first().locator('[data-correct-id]').click();
    await page.locator('#shiny-modal #note').waitFor();
  }
  async function changes(kind, root) {
    const row = history(kind,root).first();
    const toggle = row.locator('.history-edited');
    if (await toggle.getAttribute('aria-expanded') !== 'true') await toggle.click();
    return (await row.locator('.history-changes').innerText()).replace(/\s+/g,' ');
  }
  if (mode === 'read-only') {
    await until('!!document.querySelector("#current_table .empty, #current_table [data-culture-id]")', 'the live inventory');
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
    const quantity = mode === 'lineage' ? 7 : 5;
    await until(['G01', '60%', quantity+' ×'].map(text).join(' && '),
      'the starting culture and its last observation');
  }
  if (mode === 'verify') {
    await page.locator('#current_table').getByRole('button',{name:'UI group',exact:true}).click();
    await page.locator('#details .history-list').filter({hasText:'Browser feed'}).waitFor();
  }
  if (mode === 'live') {
    await openGroup('G01');
    process.stdout.write('READY\n');
    await until(text('External feed fixture'), 'MCP write to appear without refreshing');
    await click('back_to_cultures');
    await click('masters'); await click('add_line'); await fill('line_name', 'Browser line'); await direct();
    await tap('#reference_tabs [data-value=vessels]');
    await click('add_vessel'); await fill('vessel_name', 'Browser dish'); await direct();
    await click('reference_close');
    await click('new_group'); await fill('label', 'UI group');
    await page.locator('#cell_line_id').evaluate((el, label) => {
      el.selectize.setValue(Object.values(el.selectize.options).find(o => o.label === label).value);
    }, 'Browser line');
    await page.locator('#vessel_id').selectOption({label:'Browser dish'});
    await fill('quantity','5');
    await direct();
    await selected('UI group');
    await click('observe'); await fill('confluence_pct', '60'); await direct();
    await history('observe').filter({hasText:'60% confluence'}).waitFor();
    await click('feed'); await fill('medium', 'Browser feed'); await direct();
    await history('feed').filter({hasText:'Browser feed'}).waitFor();
  }
  const scenarios = {
    'input-validation': exerciseInputValidation,
    forms:exerciseForms, lineage:exerciseLineage, grid:exerciseGrid, compare:exerciseCompare, export:exerciseExport,
    density:exerciseDensity, plans:exercisePlans,
    'plan-links':exercisePlanLinks, 'plan-shift':exercisePlanShift,
    'plan-print':exercisePlanPrint, 'plan-amounts':exercisePlanAmounts, 'two-tabs':raceTwoTabs,
    backup:exerciseBackup, 'backup-failure':exerciseBackupFailure, help:exerciseHelp
  };
  if (scenarios[mode]) await scenarios[mode](controls);
  if (mode === 'inventory') {
    await tap('#culture_view [data-view=list]');
    await page.locator('#current_table tbody tr').first().waitFor();
    await click('masters');
    await tap('[data-kind=edit_cell_line]');
    await fill('line_name','Renamed line');
    await fill('reason','Confirmed name');
    await save();
    await until(text('Renamed line'), 'revised cell line');
    await tap('[data-kind=edit_cell_line]');
    await until('document.querySelector(".modal-body")?.textContent.includes("Confirmed name")','reference edit history');
    await tap('.modal-footer [data-dismiss=modal]');
    await tap('#reference_tabs [data-value=vessels]');
    await tap('[data-kind=edit_vessel]');
    await fill('vessel_name','Revised dish');
    await fill('reason','Confirmed vessel');
    await save();
    await click('reference_close');
    await until(text('Revised dish'), 'revised vessel name in inventory');
    await openGroup('G01');
    async function previewCorrection(kind, field, value) {
      await openEdit(kind);
      await fill(field,value);
      await fill('reason','Corrected worksheet');
      await click('preview');
    }
    const change = page.locator('#record-review .edit-change');
    async function singleChange(before,after) {
      await change.waitFor();
      assert.equal(await change.locator('.edit-before').innerText(),before);
      assert.equal(await change.locator('.edit-after').innerText(),after);
    }
    await openEdit('register_group');
    await fill('edit_quantity','7');
    await click('preview');
    await singleChange('5','7');
    assert.equal(await change.locator('.edit-field').innerText(),'Vessel quantity');
    const observation=page.locator('#record-review .review-impact tr').filter({hasText:'Vessels at Observation'});
    await observation.waitFor();
    assert.deepEqual((await observation.locator('td').allTextContents()).slice(-2),['5','7']);
    await closeRecord('commit');
    await until(text('7 × Revised dish'), 'updated group');
    await page.locator('.history-event summary').filter({hasText:'60% confluence'}).click();
    await until(text('Entry'), 'updated observation details');
    await previewCorrection('register_group','edit_passage','3');
    await closeRecord('commit');
    await page.locator('#details .history-number').filter({hasText:'P3'}).waitFor();
    assert.match(await changes('register_group'),/Passage number\s*\(empty\)\s*→\s*3/);
    await openEdit('register_group');
    await tap('details:has(#edit_seed_live_per_unit) > summary');
    await fill('edit_seed_live_per_unit','2e');
    await click('save_record');
    await page.locator('#edit_seed_live_per_unit:focus.record-error-field').waitFor();
    await fill('edit_seed_live_per_unit','500000');
    await direct();
    await history('register_group').filter({hasText:'live cells / dish'}).waitFor();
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
      await controls.set('#performed_day input','2026-12-10');
      await tap('#performed_mode > summary');
      await controls.set('#performed_slot','2026-12-10T15:15:00Z');
      assert.equal(await page.locator('#performed_clock').inputValue(),'10:15');
      await save();
      await until(text('Unlabeled 2026-12-10 10:15') + ' && ' + text('5.0E5 cells per vial'), 'freeze time and count');
      if (n===1) assert.ok(!await evaluate('/Unlabeled 2026-12-10 10:15 · [a-f0-9]{8}/.test(document.body.innerText)'));
    }
    // Rounded display would otherwise show 5.0E5 on both sides of the edit.
    await openEdit('freeze');
    await fill('edit_vials','3');
    await fill('cells_per_vial','500001');
    await fill('reason','Corrected worksheet');
    await click('preview');
    const cells = change.filter({hasText:'Cells per vial'});
    assert.equal(await cells.locator('.edit-before').innerText(),'5.0E5');
    assert.equal(await cells.locator('.edit-after').innerText(),'5.00001E5');
    await controls.screenshot('vial-edit-preview');
    await click('edit_record');
    await fill('cells_per_vial','500000');
    await click('preview');
    await closeRecord('commit');
    await click('back_to_cultures');
    await fill('inventory','frozen');
    await until(text('3 / 3'), 'new frozen balance');
    const names = await evaluate('Array.from(document.querySelectorAll("#current_table tbody tr"), tr=>tr.cells[0].firstChild.textContent.trim())');
    assert.equal(new Set(names).size,2);
    assert.ok(names.every(name=>/^Unlabeled 2026-12-10 10:15 · [a-f0-9]{8}$/.test(name)),names);
    await fill('cell_format','grouped');
    await until(text('500,000 cells per vial'), 'comma display');
    await fill('inventory','active');
    await openGroup('G01');
    await click('action_passage');
    await fill('dest_1_label','New group');
    await click('add_output');
    await fill('dest_1_label','G02');
    await fill('dest_2_label','G00');
    await tap('.group-label-field:has(#dest_2_label) .auto-label[data-label=G03]');
    await until('document.getElementById("dest_2_label").value==="G03"', 'skip both saved and pending names');
    await fill('dest_1_label','New group');
    await fill('dest_2_label','Sibling group');
    await fill('dest_1_ratio','5'); await fill('dest_2_ratio','5');
    await save();
    await tap('.saved-notice summary');
    await tap('.saved-notice [data-saved-view]');
    await selected('New group');
    const event = history('passage').locator('.history-event');
    const summary = event.locator('summary').first();
    assert.equal(await event.getAttribute('open'),null);
    assert.ok(!(await summary.textContent()).includes("Sibling group"));
    await summary.click();
    await until(text('Parent group') + ' && ' + text('Sibling group'), 'expanded history');
    assert.ok(await event.evaluate(el => el.querySelector('table').offsetWidth > el.offsetWidth * 0.85));
    await summary.click();
    await tap('.detail [data-passage-group]');
    assert.match(await page.locator('.edit-title').innerText(),/Edit passage number\s+New group/);
    assert.equal(await evaluate('document.getElementById("edit_passage").value'),'4');
    await fill('edit_passage','7');
    await fill('reason','Correct child only');
    await click('preview');
    await until('document.getElementById("record-review")?.innerText.includes("New group")','child passage preview');
    await singleChange('4','7');
    assert.equal(await change.locator('.edit-field').innerText(),'Passage number');
    assert.ok(await evaluate('!/(Sibling group|G01)/.test(document.getElementById("record-review").innerText)'));
    await closeRecord('commit');
    await page.locator('#details .history-number').filter({hasText:'P7'}).waitFor();
    assert.match(await changes('passage'),/Passage number\s*4\s*→\s*7/);
    await click('back_to_cultures');
    await fill('search','');
    const cultureRows = page.locator('#current_table tr:has([data-culture-id])');
    await cultureRows.nth(2).waitFor();
    assert.equal(await cultureRows.count(),3);
    const passages = await cultureRows.evaluateAll(rows=>Object.fromEntries(
      rows.map(row=>[row.querySelector('[data-culture-id]').textContent.trim(),row.querySelector('.card-passage').textContent.trim()])));
    assert.equal(passages['New group'],'P7');
    assert.equal(passages['Sibling group'],'P4');
    assert.equal(passages.G01,'P3');
    await openGroup('New group');
    await previewCorrection('passage','dest_1_quantity','2');
    await singleChange('1','2');
    const diff = await page.locator('#record-review .edit-diff').innerText();
    assert.match(diff,/New group/);
    assert.doesNotMatch(diff,/Sibling group|Revised dish/);
    await controls.screenshot('destination-edit-preview');
    await closeRecord('commit');
    await until(text('2 × Revised dish'), 'corrected destination quantity');
    assert.match(await history('passage').locator('.history-headline').innerText(),/2 dishes/);
    assert.match(await changes('passage'),/Corrected worksheet/);
    await page.reload();
    await until('document.getElementById("cell_format")?.value === "grouped"','display preference after reload');
  }
  if (mode === 'edits') {
    await openGroup('G01');
    await openEdit('observe');
    await fill('note','Reviewed reading');
    await fill('performed_by','Reviewer');
    await fill('reason','Reviewed the log');
    await direct();
    await history('observe').filter({hasText:'60% confluence'}).waitFor();
    const audit = await changes('observe');
    assert.match(audit,/Visual estimate\s*→\s*Reviewed reading/);
    assert.match(audit,/Performed by\s*\(empty\)\s*→\s*Reviewer/);
    assert.match(audit,/Reviewed the log/);
    await click('action_passage');
    await fill('dest_1_label','G01');
    await until('document.getElementById("dest_1_label_status").textContent.includes("in use")','partial passage conflict');
    assert.equal(await evaluate('!!document.querySelector("[data-reuse-label]")?.getClientRects().length'),false);
    await fill('harvested','5');
    await until('document.getElementById("dest_1_label_status").textContent.includes("reused")','full passage reuse');
    await fill('dest_1_label','First child');
    await click('add_output');
    await tap('.group-label-field:has(#dest_2_label) [data-reuse-label]');
    assert.equal(await page.locator('#dest_2_label').inputValue(),'G01');
    await fill('dest_1_label','G01');
    await until('document.getElementById("dest_2_label_status").textContent.includes("another destination")','duplicate across tabs');
    await tap('.modal-footer [data-dismiss=modal]');
    await click('action_freeze');
    await fill('vial_mode','cells');
    await fill('cells_per_vial','3000');
    await fill('vial_mode','wells');
    await fill('wells_per_vial','1.5');
    await fill('confluence_pct','70');
    await click('preview');
    await page.locator('#record-review .record-warning').filter({hasText:'Missing stock label'}).waitFor();
    const frozen = page.locator('#record-review .frozen-node');
    assert.equal(await frozen.locator('dt:text-is("Well equivalents per vial") + dd').innerText(),'1.5 at 70% confluence');
    assert.equal(await frozen.locator('dt:text-is("Cells per vial")').count(),0);
    await closeRecord('commit');
    await history('freeze').filter({hasText:'Unlabeled'}).waitFor();
    await openEdit('freeze');
    assert.equal(await page.locator('#vial_mode input:checked').inputValue(),'wells');
    await fill('edit_stock_label','Lot A');
    await direct();
    await history('freeze').filter({hasText:'Lot A'}).waitFor();
    await openEdit('freeze');
    await fill('edit_stock_label','');
    await fill('edit_vials','2');
    await click('preview');
    await page.locator('#record-review .record-warning').filter({hasText:'Missing stock label'}).waitFor();
    await click('edit_record');
    await page.locator('#record-review').waitFor({state:'detached'});
    await fill('edit_stock_label','Lot A');
    await fill('edit_vials','1');
    await fill('vial_mode','cells');
    await fill('cells_per_vial','4.5K');
    await direct();
    await history('freeze').filter({hasText:'4.5E3 cells per vial'}).waitFor();
    const contents = await changes('freeze');
    assert.match(contents,/wells per vial 1\.5/);
    assert.match(contents,/cells per vial 4\.5E3/);
    await fill('cell_format','power');
    await until(text('4.5 x 10^3 cells per vial'), 'power display');
    await fill('cell_format','compact');
    await until(text('4.5K cells per vial'), 'compact display in history');
    await page.reload();
    await openGroup('G01');
    await until('document.getElementById("cell_format")?.value === "compact" && '+text('4.5K cells per vial'),
      'compact display preference after reload');
    await fill('cell_format','grouped');
    await click('back_to_cultures');
    await fill('inventory','frozen');
    await until(text('Lot A') + ' && ' + text('4,500 cells per vial'), 'revised lot in frozen inventory');
    await fill('inventory','active');
    await openGroup('G01');
    await openEdit('freeze');
    await fill('cells_per_vial','');
    await click('save_record');
    await page.locator('.important-omission').filter({hasText:'Unknown contents per vial'}).waitFor();
    await closeRecord('commit');
    await openEdit('freeze');
    assert.equal(await page.locator('#cells_per_vial').inputValue(),'');
    await tap('.modal-footer [data-dismiss=modal]');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
    await click('action_passage');
    await fill('dest_1_label','Linked child');
    await fill('dest_1_ratio','4');
    await save();
    await tap('.saved-notice [data-saved-view]');
    await selected('Linked child');
    await openEdit('passage');
    assert.match(await page.locator('.edit-title').innerText(),/Edit passage\s+G01/);
    await fill('note','Linked revision');
    await fill('reason','Checked shared history');
    await direct();
    await history('passage').filter({hasText:'Linked revision'}).waitFor();
    assert.match(await changes('passage'),/Checked shared history/);
    await tap('.detail [data-previous-id]');
    await tap('.detail [data-source-id]');
    await selected('G01');
    assert.match(await changes('passage'),/Checked shared history/);
  }
  if (mode === 'split-sort') {
    await tap('#culture_view [data-view=list]');
    await page.locator('#current_table tbody tr').first().waitFor();
    const order = 'Array.from(document.querySelectorAll("#current_table [data-culture-id]"),b=>b.textContent).join(",")';
    const review = async message => {
      await click('preview');
      await until('document.getElementById("record-review")?.innerText.includes('+JSON.stringify(message)+')',message);
      await click('commit');
      await until('!document.getElementById("shiny-modal")','commit completed');
    };
    assert.equal(await evaluate('document.getElementById("culture_sort").value'),'last_observation_desc');
    await openGroup('G01');
    await click('action_split_group');
    await click('add_output');
    await fill('dest_1_label','A01'); await fill('dest_1_quantity','2');
    assert.equal(await page.locator('#retained_quantity').innerText(),'3');
    await review('3 of 5 remain in the source group');
    await until('document.querySelector(".detail h2")?.textContent==="A01" && '+text('Earlier · G01'),'inherited observation');
    await click('back_to_cultures');
    assert.equal(await page.inputValue('#search'),'');
    await until(order+'==="G01,A01"','keep the existing inventory order after Regroup');
    await click('tab_cultures');
    await until(order+'==="A01,G01" && '+text('3 ×')+' && document.querySelector("#current_table tr:has([data-culture-id])").innerText.includes("From G01")',
      'inherited observation and source have the same timestamp');
    await tap('#current_table tr:has-text("A01") [data-quick-action=observe]');
    await page.locator('.quick-reading small').filter({hasText:'From G01'}).waitFor();
    await fill('confluence_pct','70'); await direct();
    await until(order+'==="A01,G01" && document.querySelector("#current_table tr:has([data-culture-id])").innerText.includes("70%")','latest observation first');
    await fill('culture_sort','last_observation_asc');
    await until(order+'==="G01,A01"','oldest observation first');
    await fill('culture_sort','label_asc');
    await until(order+'==="A01,G01"','group label order');
    await fill('culture_sort','last_observation_asc');
    await until(order+'==="G01,A01"','restore observation order');
    await openGroup('A01');
    await click('action_passage');
    await until('!!document.getElementById("destination_passage")','destination number when source unknown');
    assert.equal(await evaluate('document.getElementById("destination_passage").closest("details").open'),false);
    await tap('details:has(#destination_passage) > summary');
    await fill('destination_passage','8'); await fill('dest_1_label','Z01');
    await fill('dest_1_quantity','2'); await fill('dest_1_ratio','4');
    await review('P8');
    await tap('.saved-notice [data-saved-view]');
    await until('document.querySelector("#details .history-number")?.textContent==="P8"','reported destination number');
    await click('back_to_cultures');
    assert.equal(await page.inputValue('#search'),'');
    await fill('culture_sort','time_since_start_asc');
    await until(order+'==="Z01,A01,G01"','shortest duration first with label tie-break');
    await fill('culture_sort','time_since_start_desc');
    await until(order+'==="A01,G01,Z01"','longest duration first');
    await openGroup('Z01');
    await click('action_passage');
    await until('!!document.getElementById("dest_1_label")','passage with a known source number');
    assert.equal(await evaluate('!!document.getElementById("destination_passage")'),false);
    await tap('.modal-footer [data-dismiss=modal]');
    await until('!document.getElementById("shiny-modal")','close passage');
    await click('action_split_group');
    await click('add_output');
    await fill('dest_1_label','Tracked'); await direct();
    await selected('Tracked');
    assert.equal(await page.locator('#action_split_group').count(),1);
    const historyTitle = 'document.querySelector("#group_header h2")?.textContent';
    const parentLink = page.locator('#details [data-source-id]').first();
    const orderButton = 'document.querySelector("#details [data-history-order]")';
    await tap('.detail [data-source-id]');
    await until(historyTitle+'==="Z01" && '+orderButton+'.dataset.historyOrder==="desc"','oldest first in source history');
    await tap('#details [data-history-order]');
    await until(orderButton+'.dataset.historyOrder==="asc"','switch the first source to newest first');
    await tap('.detail [data-previous-id]');
    await page.locator('#group_previous .previous-head').filter({hasText:'A01'}).waitFor();
    await parentLink.click();
    await until(historyTitle+'==="A01"','second source');
    await tap('#details [data-history-order]');
    await until(orderButton+'.dataset.historyOrder==="desc"','second source in ascending order');
    await parentLink.click();
    await until(historyTitle+'==="G01"','original source');
    await click('previous_group');
    await until(historyTitle+'==="A01" && '+orderButton+'.dataset.historyOrder==="desc"','back one source');
    await click('previous_group');
    await until(historyTitle+'==="Z01" && '+orderButton+'.dataset.historyOrder==="asc"','restore source sort');
    await click('previous_group');
    await until('!document.getElementById("shiny-modal") && document.querySelector(".detail h2").textContent==="Tracked"','back to the original group');
    const search = page.locator('#search');
    assert.equal(await search.inputValue(),'');
    await click('action_end');
    assert.equal(await page.locator('#quantity').inputValue(),'1');
    await direct();
    await click('back_to_cultures');
    await until(order+'==="A01,G01,Z01"','active list after ending the selected group');
    assert.equal(await search.inputValue(),'');
    await fill('inventory','ended');
    await openGroup('Tracked');
    await history('end').filter({hasText:'1 dish ended · 0 remaining'}).waitFor();
    assert.equal(await history('end').locator('.history-note').count(),0);

    // Registration and a partial Freeze leave the full inventory available.
    await click('back_to_cultures');
    await fill('inventory','active');
    await click('new_group');
    await fill('label','Fixture group');
    await fill('quantity','2');
    await direct();
    await selected('Fixture group');
    await click('action_freeze');
    await save();
    await history('freeze').waitFor();
    assert.equal(await search.inputValue(),'');
    await click('action_freeze');
    await save();
    await click('back_to_cultures');
    await until(order+'==="A01,G01,Z01"','active list after freezing the last vessel');
    assert.equal(await search.inputValue(),'');

    // A search entered by the operator should survive a full End.
    await fill('search','Example line');
    await openGroup('A01');
    await click('action_end');
    await direct();
    await click('back_to_cultures');
    await until(order+'==="G01,Z01"','other groups matching the manual search');
    assert.equal(await search.inputValue(),'Example line');
  }
  if (mode === 'branch') {
    await openGroup('G01');
    // A later entry now depends on the unit. Even direct Save must show the review.
    await openEdit('register_group');
    await page.locator('#edit_vessel').selectOption({label:'Example plate'});
    await click('save_record');
    const review=await page.locator('#record-review').innerText();
    assert.match(review,/Example 10 cm dish \(dish\)[\s\S]*Example plate \(plate\)/);
    assert.match(review,/Unit · Observation.*dish\s+plate/);
    assert.equal(await page.locator('#record-review [data-dismiss=modal]').count(),0);
    await click('edit_record');
    await tap('.modal-footer [data-dismiss=modal]');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
    await click('action_passage');
    await fill('volume_ml', '5'); await fill('count_mode', 'live'); await fill('concentration','1200000');
    await fill('viability_pct','80'); await fill('dest_1_label','Child plates'); await fill('dest_1_quantity','3');
    await page.locator('#dest_1_vessel_id').selectOption({label:'Example plate'});
    await fill('dest_1_ratio','10');
    await tap('.destination details:has(#dest_1_medium) > summary');
    for (const id of ['dest_1_medium','dest_1_location']) {
      assert.ok(await page.locator('#'+id).inputValue());
      await fill(id,'');
    }
    await click('add_output');
    await fill('dest_2_label','Extra plate');
    await tap('.destination details:has(#dest_2_medium) > summary');
    await fill('dest_2_medium','');
    await tap('.recent-media button[aria-controls=dest_2_medium]');
    assert.equal(await page.locator('#dest_2_medium').inputValue(),'Example medium');
    assert.equal(await page.locator('#dest_1_medium').inputValue(),'');
    await page.locator('#dest_2_vessel_id').selectOption({label:'Example plate'});
    await fill('dest_2_mode','live_cells');
    await fill('dest_2_cells','600000');
    await save();
    await page.locator('#group_rail [data-rail-id]').filter({hasText:'Child plates'}).waitFor();
    assert.equal(await page.locator('#search').inputValue(),'');
    await selected('G01');
    assert.equal(await page.locator('.saved-notice [data-saved-view]').count(),2);
    await tap('.saved-notice summary');
    await tap('.saved-notice [data-saved-view]');
    await selected('Child plates');
    await click('back_to_cultures');
    assert.doesNotMatch(await page.locator('.culture-card.chosen').innerText(), /Example medium|Example incubator/);
    // Search labels without matching the shared origin. Wait for the filtered
    // inventory before opening G01 so the button cannot move during the click.
    await tap('.lineage-toggle');
    await fill('search','G01');
    await page.locator('#current_table [data-culture-id]').filter({hasText:'Child plates'}).waitFor({state:'hidden'});
    await openGroup('G01');
    await click('action_split_group');
    await click('add_output');
    await fill('dest_1_label','G02'); await fill('dest_1_quantity','2');
    assert.equal(await page.locator('#retained_quantity').innerText(),'2');
    await click('add_output');
    await fill('dest_2_label','G03'); await fill('dest_2_quantity','2'); await save();
    await selected('G02');
    assert.equal(await page.inputValue('#search'),'G01');
    await click('action_treat'); await fill('treatment','Plasmid A'); await direct();
    await page.locator('#details .history-item').filter({hasText:'Plasmid A'}).waitFor();
    await click('action_split_group');
    await click('add_output');
    await fill('dest_1_label','Tracked dish'); await save();
    await selected('Tracked dish');
    assert.equal(await page.locator('#action_split_group').count(),1);
    await until(text('Earlier · G01')+' && '+text('Earlier · G02')+' && '+text('60% confluence')+' && '+text('Plasmid A'),
      'earlier records from both splits');
    await until('document.querySelector("#group_header").innerText.includes("From G01")','inherited Last observation');
    const times = 'Array.from(document.querySelectorAll("#details .history-time"),t=>t.dateTime)';
    const ascending = await evaluate(times);
    assert.deepEqual(ascending,ascending.slice().sort());
    await tap('#details [data-history-order]');
    await until('document.querySelector("#details [data-history-order]").dataset.historyOrder==="asc"','newest first');
    assert.deepEqual(await evaluate(times),ascending.reverse());
    await click('observe'); await fill('confluence_pct','65'); await direct();
    await page.locator('#details .history-item').filter({hasText:'65% confluence'}).waitFor();
  }
  if (mode === 'collections') {
    await openGroup('G01');
    await click('action_harvest_supernatant');
    await until('!!document.querySelector("#volume_unit")','collection unit selector');
    await click('quantity-limit');
    assert.equal(await page.locator('#quantity').inputValue(),'5');
    // Log the collection before the existing Dec 3 observation in this same group.
    await controls.set('#performed_day input','2026-12-02');
    assert.equal(await evaluate('document.querySelector("#volume_unit").value'),'mL');
    await fill('volume_unit','uL');
    await fill('volume_ml','250');
    await direct();
    const media = history('harvest_supernatant');
    await media.filter({hasText:'250 μL'}).waitFor();
    assert.equal(await media.locator('.history-time').innerText(),'2026-12-02');
    assert.match(await page.locator('#group_header').innerText(),/5 ×/);
    assert.doesNotMatch(await media.innerText(),/active vessels/);
    await openEdit('harvest_supernatant');
    assert.equal(await page.locator('#edit_quantity-limit').innerText(),'Max 5');
    assert.equal(await page.locator('#edit_quantity').inputValue(),'5');
    assert.equal(await evaluate('document.getElementById("edit_volume_unit").value'),'uL');
    assert.equal(await evaluate('document.getElementById("edit_volume_ml").value'),'250');
    await fill('edit_volume_unit','mL');
    await fill('edit_volume_ml','0.5');
    await fill('reason','Unit correction');
    await direct();
    await media.filter({hasText:'0.5 mL'}).waitFor();
    assert.match(await changes('harvest_supernatant'),/250 μL\s*→\s*0\.5 mL/);
    await openEdit('harvest_supernatant');
    assert.equal(await page.locator('#edit_volume_unit').inputValue(),'mL');
    assert.equal(await page.locator('#edit_volume_ml').inputValue(),'0.5');
    await fill('edit_volume_unit','uL');
    await fill('edit_volume_ml','500');
    await fill('edit_sample_label','Renamed');
    await direct();
    await media.locator('.history-headline').filter({hasText:'500 μL'}).waitFor();
    assert.match(await changes('harvest_supernatant'),/0\.5 mL\s*→\s*500 μL/);
    await click('action_harvest_cells');
    assert.equal(await page.locator('#quantity-limit').innerText(),'Max 5');
    await page.locator('#quantity-limit').hover();
    await page.locator('#cultr_tooltip').filter({hasText:'Use the maximum available quantity.'}).waitFor();
    await save();
    await until(text('5 → 4 active vessels'),'unlabeled cell harvest with no volume');

    // A withdrawal edit must leave enough for a later End. An earlier
    // observation can still cover the whole group present at that time.
    await click('action_end');
    assert.equal(await page.locator('#quantity-limit').innerText(),'Max 4');
    await fill('quantity','2');
    await direct();
    await openEdit('harvest_cells');
    await page.locator('#edit_quantity-limit').hover();
    await page.locator('#cultr_tooltip').filter({hasText:'Later records may require a lower quantity.'}).waitFor();
    await click('edit_quantity-limit');
    assert.equal(await page.locator('#edit_quantity').inputValue(),'3');
    await page.locator('#preview').waitFor();
    await tap('.modal-footer [data-dismiss=modal]');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
    await openEdit('observe');
    assert.equal(await page.locator('#edit_sampled_quantity,#edit_scope,#edit_value_basis').count(),0);
  }
  if (mode === 'lifecycle') {
    await openGroup('G01');
    await click('action_freeze'); await fill('label', 'Fixture frozen stock'); await fill('vials', '4');
    await fill('storage_location','Fixture freezer'); await save();
    await click('back_to_cultures');
    await fill('inventory','frozen');
    await until(text('Fixture frozen stock') + ' && ' + text('4 / 4'), 'stock and freezer balance');
    process.stdout.write('STOCK READY\n');
    await until(text('3 / 4'), 'remote thaw to update the open inventory');
    await tap('[data-thaw-id]');
    await fill('label','Browser thaw'); await fill('quantity','2'); await save();
    await tap('.saved-notice [data-saved-view]');
    await until('document.querySelector(".detail h2")?.textContent === "Browser thaw"', 'new culture');
    await click('action_harvest_supernatant'); await fill('label','Media fixture'); await fill('volume_ml','1'); await direct();
    await until(text('Media fixture · 1 mL'), 'collected volume in history');
    assert.ok(!await evaluate(text('2 → 2 active vessels')));
    await click('action_harvest_cells'); await fill('label','Cells fixture'); await save();
    await until(text('1 ×'), 'one vessel left after cell harvest');
    await click('action_end'); await fill('note','Fixture complete'); await save();
    await click('back_to_cultures');
    await fill('inventory','ended');
    await openGroup('Browser thaw');
    await until(text('Fixture complete'), 'ended group history');
    await openEdit('end');
    await fill('note','Reviewed end note'); await fill('reason','Add recorder note'); await direct();
    await history('end').filter({hasText:'Reviewed end note'}).waitFor();
    assert.match(await changes('end'),/Fixture complete\s*→\s*Reviewed end note[\s\S]*Add recorder note/);
    await click('back_to_cultures');
    await fill('inventory','active'); await fill('search','G01');
    await openGroup('G01');
    await until('document.querySelector(".detail h2")?.textContent === "G01"', 'source culture');
    await openEdit('observe');
    await fill('replacement_pct','65'); await fill('reason','Fixture transcription'); await direct();
    await history('observe').filter({hasText:'65% confluence'}).waitFor();
    assert.match(await changes('observe'),/60%\s*→\s*65%[\s\S]*Fixture transcription/);
  }
});
console.log('PASS: ' + result[mode] + '.');
