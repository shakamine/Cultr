// Browser acceptance through Chrome's DevTools pipe. Run via tests/acceptance.py.
import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';
import { exerciseForms } from './form_layout.mjs';
import { exerciseLineage } from './lineage.mjs';
import { exerciseGrid } from './grid.mjs';

const [url, mode] = process.argv.slice(2);
const chrome = process.env.CULTR_CHROME || (process.platform === 'darwin'
  ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' : 'google-chrome');
const profile = mkdtempSync(join(tmpdir(), 'cultr-chrome-'));
const browser = spawn(chrome, ['--headless', '--no-first-run', '--disable-background-networking',
  '--disable-sync', '--disable-extensions', '--disable-component-update', '--remote-debugging-pipe',
  '--user-data-dir=' + profile, 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'] });
browser.stderr.resume();
const closed = new Promise(resolve => browser.once('close', resolve));
let seq = 0, buffer = Buffer.alloc(0), session;
const pending = new Map();
browser.stdio[4].on('data', chunk => {
  buffer = Buffer.concat([buffer, chunk]);
  let end;
  while ((end = buffer.indexOf(0)) >= 0) {
    const msg = JSON.parse(buffer.subarray(0, end).toString());
    buffer = buffer.subarray(end + 1);
    const cb = pending.get(msg.id);
    if (cb) { pending.delete(msg.id); cb(msg); }
  }
});
async function send(method, params = {}, sessionId) {
  const id = ++seq;
  const reply = new Promise((resolve, reject) => {
    const timer = setTimeout(() => { pending.delete(id); reject(Error('Chrome timeout: ' + method)); }, 12000);
    pending.set(id, msg => { clearTimeout(timer); msg.error ? reject(Error(msg.error.message)) : resolve(msg.result); });
  });
  browser.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0');
  return reply;
}
async function evaluate(expression) {
  const r = await send('Runtime.evaluate', { expression, returnByValue: true }, session);
  if (r.exceptionDetails) throw Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
  return r.result.value;
}
async function until(expression, description) {
  const deadline = Date.now() + 20000;
  while (Date.now() < deadline) {
    if (await evaluate(expression)) return;
    await delay(100);
  }
  const detail = mode === 'read-only' ? '' : (await evaluate('document.body?.innerText || ""')).slice(0, 1100);
  throw Error('Timed out waiting for ' + description + '\n' + detail);
}
const text = value => 'document.body?.innerText.includes(' + JSON.stringify(value) + ')';
async function click(id) {
  await until('!!document.getElementById(' + JSON.stringify(id) + ')', id);
  await evaluate(`(() => { const el = document.getElementById(${JSON.stringify(id)});
    for (let parent = el.closest('details'); parent; parent = parent.parentElement?.closest('details')) parent.open = true;
    el.click(); })()`);
}
async function fill(id, value) {
  await until('!!document.getElementById(' + JSON.stringify(id) + ')', id);
  await evaluate(`(() => { const el = document.getElementById(${JSON.stringify(id)});
    if (el.matches('[role="radiogroup"]')) {
      const radio = Array.from(el.querySelectorAll('input[type="radio"]')).find(r => r.value === ${JSON.stringify(value)});
      radio.click(); return;
    }
    el.value = ${JSON.stringify(value)}; el.dispatchEvent(new Event('input', {bubbles:true}));
    el.dispatchEvent(new Event('change', {bubbles:true})); })()`);
}
async function save() {
  await delay(350);
  await click('preview');
  await click('commit');
  await until('!document.getElementById("shiny-modal")', 'saved modal to close');
}
async function openTab() {
  const target = await send('Target.createTarget', {url: 'about:blank'});
  const tab = (await send('Target.attachToTarget', {targetId: target.targetId, flatten: true})).sessionId;
  await send('Page.navigate', {url}, tab);
  return tab;
}

async function raceTwoTabs(first) {
  const tabs = [first, await openTab()];
  for (const [index, tab] of tabs.entries()) {
    session = tab;
    await until(text('60% confluence'), 'source history in each tab');
    await click('feed');
    await fill('medium', 'Tab medium ' + (index + 1));
    await delay(350);
    await click('preview');
    await until('!!document.getElementById("commit")', 'a pending preview in each tab');
  }
  await Promise.all(tabs.map(tab => send('Runtime.evaluate', {
    expression: 'document.getElementById("commit").click()'
  }, tab)));
  const outcomes = [];
  for (const tab of tabs) {
    session = tab;
    await until(text('Record saved.') + ' || ' + text('Group changed after preview.'), 'commit result');
    outcomes.push(await evaluate(text('Group changed after preview.')));
  }
  assert.equal(outcomes.filter(Boolean).length, 1);
  session = tabs[outcomes.indexOf(true)];
  await until(text('Tab medium ' + (outcomes.indexOf(false) + 1)), 'winning edit in the conflicted tab');
  await until('!document.getElementById("record-review") && !!document.getElementById("medium")?.getClientRects().length',
    'editable draft after the conflict');
  await fill('medium', 'Reconciled medium');
  await save();
  for (const tab of tabs) {
    session = tab;
    await until(text('Reconciled medium'), 'fresh result in both tabs');
  }
}

try {
  session = await openTab();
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
    await until(text('G01') + ' && ' + text('60%'), 'the five-dish culture and its observation');
    assert.ok(await evaluate(text('representative') + ' && ' + text('5 ×')));
  }
  if (mode === 'live') {
    process.stdout.write('READY\n');
    await until(text('External feed fixture'), 'MCP write to appear without refreshing');
    await click('masters'); await click('add_line'); await fill('line_name', 'Browser line'); await save();
    await click('masters'); await click('add_vessel'); await fill('vessel_name', 'Browser dish'); await save();
    await click('new_group'); await fill('label', 'UI group');
    // Select the browser-created masters through their visible option labels.
    for (const [id, label] of [['cell_line_id','Browser line'], ['vessel_id','Browser dish']]) {
      await evaluate(`(() => { const el = document.getElementById(${JSON.stringify(id)});
        const value = ${JSON.stringify(label)};
        if (el.selectize) el.selectize.setValue(Object.values(el.selectize.options).find(o => o.label === value).value);
        else { el.value = Array.from(el.options).find(o => o.text === value).value; el.dispatchEvent(new Event('change', {bubbles:true})); } })()`);
    }
    await save();
    await until('document.querySelector(".detail h2")?.textContent === "UI group"', 'browser-created group');
    await click('observe'); await fill('confluence_pct', '60'); await save();
    await until(text('60% confluence'), 'saved browser observation');
    await click('feed'); await fill('medium', 'Browser feed'); await save();
    await until(text('Browser feed'), 'saved browser feed');
  }
  if (mode === 'forms') await exerciseForms({send, session, click, fill, until, evaluate, save});
  if (mode === 'lineage') await exerciseLineage({send, session, click, fill, until, evaluate, save});
  if (mode === 'grid') await exerciseGrid({send, session, click, fill, until, evaluate, save});
  if (mode === 'plans') {
    const {exercisePlans} = await import('./plans.mjs');
    await exercisePlans({send, session, click, fill, until, evaluate, openTab, useTab:tab=>{session=tab;}});
  }
  if (mode === 'plan-links') {
    const {exercisePlanLinks} = await import('./plan_links.mjs');
    await exercisePlanLinks({send, session, click, fill, until, evaluate, save});
  }
  if (mode === 'plan-shift') {
    const {exercisePlanShift} = await import('./plan_shift.mjs');
    await exercisePlanShift({send, session, click, fill, until, evaluate});
  }
  if (mode === 'plan-templates') {
    const {exercisePlanTemplates} = await import('./plan_templates.mjs');
    await exercisePlanTemplates({send, session, click, fill, until, evaluate});
  }
  if (mode === 'plan-print') {
    const {exercisePlanPrint} = await import('./plan_print.mjs');
    await exercisePlanPrint({send, session, click, fill, until, evaluate});
  }
  if (mode === 'plan-amounts') {
    const {exercisePlanAmounts} = await import('./plan_amounts.mjs');
    await exercisePlanAmounts({send, session, click, fill, until, evaluate});
  }
  if (mode === 'inventory') {
    assert.equal(await evaluate('document.querySelector(".history-guide")'),null);
    async function reference(kind) {
      await click('masters');
      const button = 'document.querySelector("[data-kind=' + kind + ']")';
      await until('!!' + button,kind);
      await evaluate(button + '.click()');
    }
    await reference('edit_cell_line');
    await fill('line_name','Renamed line');
    await fill('reason','Confirmed name');
    await save();
    await until(text('Renamed line'), 'revised cell line');
    await reference('edit_cell_line');
    await until('document.querySelector(".modal-body")?.textContent.includes("Confirmed name")','reference edit history');
    await evaluate('document.querySelector(".modal-footer [data-dismiss=modal]").click()');
    await reference('edit_vessel');
    await fill('vessel_name','Revised dish');
    await fill('reason','Confirmed vessel');
    await save();
    await until(text('Revised dish'), 'revised vessel name in inventory');
    async function correct(title, field, value, id='edit_' + field) {
      const row = 'Array.from(document.querySelectorAll(".detail .history-item")).find(tr => tr.querySelector("[data-correct-id]") && tr.textContent.includes(' + JSON.stringify(title) + '))';
      await until('!!(' + row + ')',title);
      await evaluate(row + '.querySelector("[data-correct-id]").click()');
      await fill('field',field);
      await fill(id,value);
      await fill('reason','Corrected worksheet');
      await save();
    }
    await correct('Group registered','quantity','7');
    await until(text('7 × Revised dish'), 'updated group');
    await evaluate('Array.from(document.querySelectorAll(".history-event summary")).find(s=>s.textContent.includes("60% confluence")).click()');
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
    await evaluate('document.querySelector(".modal-footer [data-dismiss=modal]").click()');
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
    await evaluate('document.querySelector("#dest_2_label").closest(".group-label-field").querySelector(".auto-label").click()');
    await until('document.getElementById("dest_2_label").value==="G03"', 'skip both saved and pending names');
    await fill('dest_1_label','New group');
    await fill('dest_2_label','Sibling group');
    await save();
    await until(text('Edit linked record'), 'linked passage');
    const event = 'document.querySelector(".detail .history-event")';
    assert.equal(await evaluate(event+'.open'),false);
    assert.ok(!(await evaluate(event+'.querySelector("summary").textContent')).includes("Sibling group"));
    await evaluate(event+'.querySelector("summary").click()');
    await until(text('Parent group') + ' && ' + text('Sibling group'), 'expanded history');
    assert.ok(await evaluate(event+'.querySelector("table").offsetWidth > '+event+'.offsetWidth * 0.85'));
    await evaluate(event+'.querySelector("summary").click()');
    await evaluate('document.querySelector(".detail [data-passage-group]").click()');
    await until(text('Edit passage · New group'),'correction anchored at selected child');
    assert.equal(await evaluate('document.getElementById("edit_passage").value'),'4');
    await fill('edit_passage','7');
    await fill('reason','Correct child only');
    await delay(350);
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
    await send('Page.reload', {}, session);
    await until('document.getElementById("cell_format")?.value === "grouped"','display preference after reload');
  }
  if (mode === 'edits') {
    async function edit(record, field) {
      const row = 'Array.from(document.querySelectorAll(".detail .history-item")).find(tr => tr.querySelector("[data-correct-id]") && tr.textContent.includes(' + JSON.stringify(record) + '))';
      await until('!!(' + row + ')',record);
      await evaluate(row + '.querySelector("[data-correct-id]").click()');
      await fill('field',field);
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
    await until('!!document.querySelector("#dest_2_label")?.closest(".group-label-field").querySelector("[data-reuse-label]")?.getClientRects().length','reuse beside the second label');
    await evaluate('document.getElementById("dest_2_label").closest(".group-label-field").querySelector("[data-reuse-label]").click()');
    assert.equal(await evaluate('document.getElementById("dest_2_label").value'),'G01');
    await until('document.getElementById("dest_2_label_status").textContent.includes("another destination")','duplicate across tabs');
    await evaluate('document.querySelector(".modal-footer [data-dismiss=modal]").click()');
    await click('action_freeze');
    await fill('vial_mode','cells');
    await fill('cells_per_vial','3000');
    await fill('vial_mode','wells');
    await fill('wells_per_vial','1.5');
    await fill('confluence_pct','70');
    await delay(350);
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
    await send('Page.reload', {}, session);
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
    await evaluate('document.querySelector(".detail [data-correct-id]").click()');
    await until(text('Edit record · G01'), 'edit on original group');
    await fill('replacement_note','Linked revision');
    await fill('reason','Checked shared history');
    await save();
    await until(text('Checked shared history') + ' && ' + text('Linked revision'), 'child audit');
    await evaluate('document.querySelector(".detail [data-source-id]").click()');
    await until('document.querySelector("#source_records")?.textContent.includes("Checked shared history")', 'parent audit');
  }
  if (mode === 'two-tabs') await raceTwoTabs(session);
  if (mode === 'split-sort') {
    const order = 'Array.from(document.querySelectorAll("#current_table [data-culture-id]"),b=>b.textContent).join(",")';
    const review = async message => {
      await delay(350);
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
    await evaluate('document.getElementById("destination_passage").closest("details").querySelector("summary").click()');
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
    await evaluate('document.querySelector(".modal-footer [data-dismiss=modal]").click()');
    await until('!document.getElementById("shiny-modal")','close passage');
    await click('action_split_group');
    await until('document.getElementById("split_mode")?.value==="identify"','single vessel identification');
    await fill('label','Tracked'); await save();
    await until(text('Identified as Tracked'),'individual label saved');
    const historyTitle = 'document.querySelector("#source_records .history-head h3")?.textContent';
    const parentLink = 'document.querySelector("#source_records [data-source-id]")';
    const orderButton = 'document.querySelector("#source_records [data-history-order]")';
    await evaluate('document.querySelector(".detail [data-source-id]").click()');
    await until(historyTitle+'==="Z01" && '+orderButton+'.dataset.historyOrder==="desc"','oldest first in source history');
    await evaluate(orderButton+'.click()');
    await until(orderButton+'.dataset.historyOrder==="asc"','switch the first source to newest first');
    await evaluate(parentLink+'.click()');
    await until(historyTitle+'==="A01"','second source');
    await evaluate(orderButton+'.click()');
    await until(orderButton+'.dataset.historyOrder==="desc"','second source in ascending order');
    await evaluate(parentLink+'.click()');
    await until(historyTitle+'==="G01"','original source');
    await click('source_back');
    await until(historyTitle+'==="A01" && '+orderButton+'.dataset.historyOrder==="desc"','back one source');
    await click('source_back');
    await until(historyTitle+'==="Z01" && '+orderButton+'.dataset.historyOrder==="asc"','restore source sort');
    await click('source_back');
    await until('!document.getElementById("shiny-modal") && document.querySelector(".detail h2").textContent==="Tracked"','back to inventory');
    await click('action_end'); await fill('disposition','disposed');
    await delay(350);
    await click('preview');
    await until('document.querySelector("#record-review .record-warning")?.textContent.includes("reason for ending") && '+
      'document.getElementById("record-review").innerText.includes("disposed")','disposal and optional reason warning');
    await click('commit');
    await until('!document.getElementById("shiny-modal")','disposal committed');
    await fill('inventory','ended');
    await until(text('disposed')+' && '+text('Identified as Tracked'),'disposal without a reason in history');
  }
  if (mode === 'branch') {
    const choose = async label => {
      await fill('search', label);
      const selector = 'Array.from(document.querySelectorAll(".group-link")).find(b => b.textContent === ' + JSON.stringify(label) + ')';
      await until('!!(' + selector + ')', label);
      await evaluate(selector + '.click()');
      await until('document.querySelector(".detail h2")?.textContent === ' + JSON.stringify(label), label);
    };
    await choose('G01'); await click('action_passage');
    await fill('volume_ml', '5'); await fill('count_mode', 'live'); await fill('concentration','1200000');
    await fill('viability_pct','80'); await fill('dest_1_label','Child plates'); await fill('dest_1_quantity','3');
    const plate = await evaluate('Array.from(document.querySelector("#dest_1_vessel_id").options).find(x => x.text === "Example plate").value');
    await fill('dest_1_vessel_id',plate); await save();
    await choose('G01'); await click('action_split_group');
    await fill('dest_1_label','G02'); await fill('dest_1_quantity','2');
    await until(text('2 of 4 dishes remain'),'split remainder');
    await click('add_output');
    await fill('dest_2_label','G03'); await fill('dest_2_quantity','2'); await save();
    await choose('G02'); await click('action_treat'); await fill('treatment','Plasmid A'); await save();
    await choose('G02'); await click('action_split_group'); await fill('split_mode','identify');
    await fill('label','Tracked dish'); await save();
    await choose('Tracked dish');
    await until(text('Earlier · G01')+' && '+text('Earlier · G02')+' && '+text('60% confluence')+' && '+text('Plasmid A'),
      'inherited pre-split and pre-identification records');
    await until('document.querySelector("#current_table").innerText.includes("From G01")','inherited Last observation');
    const times = 'Array.from(document.querySelectorAll(".detail .history-time"),t=>t.dateTime)';
    const ascending = await evaluate(times);
    assert.deepEqual(ascending,ascending.slice().sort());
    await evaluate('document.querySelector(".detail [data-history-order]").click()');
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
    await delay(350);
    await click('preview');
    await until(text('250 μL'),'volume in input unit');
    await click('commit');
    await until('!document.getElementById("shiny-modal") && '+text('250 μL'),'unlabeled collection');
    await until(text('5 ×'),'unchanged count after collecting supernatant');
    const media = 'Array.from(document.querySelectorAll(".detail .history-item")).find(row=>row.textContent.includes("Collect supernatant"))';
    assert.ok(!await evaluate(media+'.textContent.includes("active vessels")'));
    await evaluate(media+'.querySelector("[data-correct-id]").click()');
    await fill('field','volume_ml');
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
    await evaluate('document.querySelector("[data-thaw-id]").click()');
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
    await evaluate('Array.from(document.querySelectorAll(".detail .history-item")).find(row => row.textContent.includes("Fixture complete")).querySelector("[data-correct-id]").click()');
    await fill('replacement_note','Reviewed end note'); await fill('reason','Add recorder note'); await save();
    await until(text('Add recorder note') + ' && ' + text('Reviewed end note'), 'recorded end annotation');
    await fill('inventory','active'); await fill('search','G01');
    await until('document.querySelector(".detail h2")?.textContent === "G01"', 'source culture');
    await evaluate('Array.from(document.querySelectorAll(".detail .history-item")).find(row => row.textContent.includes("60% confluence")).querySelector("[data-correct-id]").click()');
    await fill('replacement_pct','65'); await fill('reason','Fixture transcription'); await save();
    await until(text('65% confluence') + ' && ' + text('Fixture transcription'), 'effective observation and correction');
  }
  const result = {'edits':'label conflicts, history edits and unlabeled frozen stock','forms':'responsive input, time selection, dose switching and external thaw','two-tabs':'one committed concurrent edit, one stale preview and a successful fresh edit','lifecycle':'freeze, partial thaw, live balance refresh, harvests, end and corrections','branch':'browser partial passage, counted seeding, split, treatment and identification','live': 'Shiny records, live MCP refresh and browser entry workflow',
    'verify': 'Shiny records after restart', 'read-only': 'live browser inventory'};
  result.inventory = 'reference, quantity, passage, duplicate frozen names and count format edits';
  result.collections = 'optional sample labels and collection volume editing in both units';
  result.lineage = 'timeline and tree switching, branch selection, filters, History and responsive layout';
  result.grid = 'Options, culture grid and list, selection, preferences, sorting and Lineage navigation';
  result.plans = 'Plans workspace, scheduling, editing, duplication and view preferences';
  result['plan-links'] = 'scheduled records, manual links and group transitions';
  result['plan-shift'] = 'preview and postpone remaining items in a plan';
  result['plan-templates'] = 'save and apply templates with shared group roles';
  result['plan-print'] = 'schedule print scopes, filters and multipage Letter and A4 checklists';
  result['plan-amounts'] = 'selected quantity, optional schedule amounts, record drafts and independent actuals';
  result['split-sort'] = 'partial split, identification, inventory sorting, destination number and optional disposal reason';
  console.log('PASS: ' + result[mode] + '.');
} finally {
  try { await send('Browser.close'); } catch {}
  await Promise.race([closed, delay(3000)]);
  if (browser.exitCode === null && browser.signalCode === null) { browser.kill('SIGTERM'); await closed; }
  assert.notEqual(spawnSync('ps', ['-p', String(browser.pid)], {stdio:'ignore'}).status, 0);
  rmSync(profile, {recursive:true, force:true});
}
