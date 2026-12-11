// Browser acceptance through Chrome's DevTools pipe. Run via tests/acceptance.py.
import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import assert from 'node:assert/strict';
import { exerciseForms } from './form_layout.mjs';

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
  if (mode === 'two-tabs') await raceTwoTabs(session);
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
    await fill('viability_pct','80'); await fill('dest_1_label','Child wells'); await fill('dest_1_quantity','3');
    const well = await evaluate('Array.from(document.querySelector("#dest_1_vessel_id").options).find(x => x.text === "Example well").value');
    await fill('dest_1_vessel_id',well); await save();
    await choose('G01'); await click('action_split_group');
    await fill('dest_1_label','G02'); await fill('dest_1_quantity','2');
    await fill('dest_2_label','G03'); await fill('dest_2_quantity','2'); await save();
    await choose('G02'); await click('action_treat'); await fill('treatment','Plasmid A'); await save();
    await choose('G02'); await click('action_identify'); await fill('label','Tracked dish'); await save();
    await choose('Tracked dish'); await click('observe'); await fill('scope','individual'); await fill('confluence_pct','65'); await save();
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
    await until(text('Media fixture') + ' && ' + text('2 → 2 active vessels'), 'continuing culture');
    await click('action_harvest_cells'); await fill('label','Cells fixture'); await save();
    await until(text('1 ×'), 'one vessel left after cell harvest');
    await click('action_end'); await fill('reason','Fixture complete'); await save();
    await fill('inventory','ended');
    await until(text('Fixture complete'), 'ended group history');
    await evaluate('Array.from(document.querySelectorAll(".detail tr")).find(row => row.textContent.includes("Fixture complete")).querySelector("[data-correct-id]").click()');
    await fill('replacement_note','Reviewed end note'); await fill('reason','Add recorder note'); await save();
    await until(text('Add recorder note') + ' && ' + text('Reviewed end note'), 'recorded end annotation');
    await fill('inventory','active'); await fill('search','G01');
    await until('document.querySelector(".detail h2")?.textContent === "G01"', 'source culture');
    await evaluate('Array.from(document.querySelectorAll(".detail tr")).find(row => row.textContent.includes("60% confluence")).querySelector("[data-correct-id]").click()');
    await fill('replacement_pct','65'); await fill('reason','Fixture transcription'); await save();
    await until(text('65% confluence') + ' && ' + text('Fixture transcription'), 'effective observation and correction');
  }
  const result = {'forms':'responsive input, time selection, dose switching and external thaw','two-tabs':'one committed concurrent edit, one stale preview and a successful fresh edit','lifecycle':'freeze, partial thaw, live balance refresh, harvests, end and corrections','branch':'browser partial passage, counted seeding, split, treatment and identification','live': 'Shiny records, live MCP refresh and browser entry workflow',
    'verify': 'Shiny records after restart', 'read-only': 'live browser inventory'};
  console.log('PASS: ' + result[mode] + '.');
} finally {
  try { await send('Browser.close'); } catch {}
  await Promise.race([closed, delay(3000)]);
  if (browser.exitCode === null && browser.signalCode === null) { browser.kill('SIGTERM'); await closed; }
  assert.notEqual(spawnSync('ps', ['-p', String(browser.pid)], {stdio:'ignore'}).status, 0);
  rmSync(profile, {recursive:true, force:true});
}
