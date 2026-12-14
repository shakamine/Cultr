// Run against a disposable database from tests/test_history_plan.R.
import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'history-plan', async ({page, click, tap}) => {
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(7500);
  const panel=page.locator('#details .history-browser');
  const rows=page.locator('.pe-row');
  const field=(index,name)=>rows.nth(index).locator('[name='+name+']');
  const values=name=>page.locator('.pe-row [name='+name+']').evaluateAll(ns=>ns.map(n=>n.value));
  const settings=page.locator('.history-plan-settings');
  const targets=settings.locator('select[id^=history_target_]');
  const kind=type=>panel.locator('[data-event-kind='+type+']');
  const pick=async record=>record.locator('.history-select').check();
  async function defaults() {
    await settings.waitFor();
    assert.equal(await page.locator('#history_plan_amounts').isChecked(),true);
    assert.equal(await page.locator('#history_plan_time').isChecked(),false);
    assert.equal(await page.locator('#history_plan_notes').isChecked(),false);
  }
  try {
    await page.locator('[data-culture-id]').filter({hasText:/^Group$/}).first().click();
    await kind('feed').waitFor();
    await tap('#details .history-plan-toggle');
    assert.ok(await panel.locator('.history-create-schedule').isDisabled());
    assert.equal(await panel.locator('.history-voided .history-select').count(),0);
    await pick(kind('note').filter({hasText:'First line'}));
    await pick(kind('observe').filter({hasText:'40%'}));
    await pick(kind('feed'));
    await pick(kind('passage'));
    await tap('#details [data-history-order]');
    await page.locator('#details .history-browser[data-order=desc]').waitFor();
    assert.equal(await panel.locator('.history-selection-count').innerText(),'4 selected');
    await tap('#details .history-create-schedule');
    await defaults();
    assert.equal(await targets.count(),2);
    assert.equal(await targets.first().inputValue(),'');
    assert.match(await targets.last().inputValue(),/^draft:/);
    assert.match(await targets.last().locator('option:checked').textContent(),/^Destination 1 /);
    await page.locator('#history_plan_start input').evaluate(el=>{
      $(el).bsDatepicker('setUTCDate',new Date(Date.UTC(2026,10,1))).trigger('change');
    });
    await tap('#history_plan_time');
    await tap('#history_plan_notes');
    await tap('.history-plan-branch input');
    assert.match(await targets.last().locator('option:checked').textContent(),/^Destination 2 /);
    await click('history_plan_open');
    await rows.first().waitFor();
    assert.deepEqual(await values('kind'),['passage','feed','observe','task']);
    assert.deepEqual(await values('day'),['2026-11-01','2026-11-03','2026-11-03','2026-11-04']);
    assert.deepEqual(await values('time'),['22:00','09:15','09:15','']);
    assert.deepEqual(await values('notes'),['Source operation note','Latest','','First line\nSecond line']);
    assert.match(await rows.first().locator('.pe-weekday').innerText(),/Sun/);
    assert.equal(await field(3,'title').inputValue(),'First line');
    assert.deepEqual(await values('destination_label'),['','']);
    assert.deepEqual(await values('amount_quantity'),['1','3']);
    const groups=await values('group');
    assert.equal(groups[0],'');
    assert.match(groups[1],/^draft:/);
    assert.deepEqual(groups.slice(1),Array(3).fill(groups[1]));
    assert.match(await field(1,'group').locator('option:checked').textContent(),/Destination 2/);
    await click('pe-cancel');
    await tap('#details .history-plan-toggle');
    await pick(kind('feed'));
    await pick(kind('passage'));
    await page.setViewportSize({width:340,height:720});
    assert.ok(await panel.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
    await tap('#details .history-create-schedule');
    await defaults();
    assert.equal(await settings.locator('.history-plan-branch input').isChecked(),false);
    assert.equal(await settings.locator('optgroup[label="Planned groups"]').count(),0);
    await targets.last().selectOption('');
    await click('history_plan_open');
    await rows.first().waitFor();
    assert.deepEqual(await values('amount_quantity'),['3']);
    assert.deepEqual(await values('group'),['','']);
    assert.deepEqual(await values('time'),['','']);
    assert.deepEqual(await values('notes'),['','']);
    await click('pe-save');
    await page.locator('#plan_dialog').waitFor({state:'hidden'});
    await tap('#details [data-source-id]');
    await tap('#source_records .history-plan-toggle');
    await tap('#source_records [data-event-kind=passage] .history-select');
    await tap('#source_records .history-create-schedule');
    await defaults();
    assert.equal(await settings.locator('.history-plan-branch').count(),0);
    assert.equal(await settings.locator('optgroup[label="Planned groups"] option').count(),1);
    await click('history_plan_cancel');
    await page.locator('#source_records .history-planning').waitFor();
    assert.deepEqual(errors,[]);
    console.log('PASS: schedule drafts from History, branches, editable assignments and mobile source History.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-650));
    throw e;
  }
});
