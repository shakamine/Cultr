// Synthetic G01 fixture. Test actual Shiny dialogs as well as the client-side planner.
import assert from 'node:assert/strict';
import {setTimeout as delay} from 'node:timers/promises';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exercisePlanLinks({click,fill,until,evaluate,send,session}) {
  const el = s => 'document.querySelector(' + JSON.stringify(s) + ')';
  const upcoming = '#details .plan-upcoming button';
  const empty = el('#details .plan-upcoming') + '?.textContent==="No upcoming items"';
  const history = 'document.querySelectorAll("#details .history-item").length';
  const link = el('#plan_link');
  async function tap(target) {
    await until(target + '?.getClientRects().length','visible ' + target);
    await evaluate(target + '.click()');
  }
  async function dialogButton(name) {
    await tap('Array.from(document.querySelectorAll("#plan_dialog[open] button")).find(b=>b.textContent===' +
      JSON.stringify(name) + ')');
  }
  async function schedule(kind) {
    await until(empty,'no pending item on selected group');
    await tap(el('#details [data-schedule]'));
    await until(el('.pe-row [name=group]') + '?.value===' + el('#details [data-schedule]') + '.dataset.schedule',
      'selected group prefilled');
    await evaluate(`(() => {
      const field=document.querySelector('.pe-row [name=kind]');
      field.value=${JSON.stringify(kind)};
      field.dispatchEvent(new Event('change',{bubbles:true}));
    })()`);
    await click('pe-save');
    await until('!document.querySelector("#plan_dialog[open]") && ' + el(upcoming) + '?.getClientRects().length',
      'scheduled item appears in Cultures');
  }
  async function recordNow() {
    await tap(el(upcoming));
    await dialogButton('Record now');
    await until('!document.querySelector("#plan_dialog[open]") && ' + el('#preview') + '?.getClientRects().length',
      'normal record form from Plans');
  }
  async function preview(id,value) {
    await fill(id,value);
    await delay(350); // Shiny debounces text fields.
    await click('preview');
    await until(el('#commit') + '?.getClientRects().length','preview ready');
  }
  async function commit() {
    await click('commit');
    await until('!document.getElementById("shiny-modal")','record saved');
  }

  await until(empty + ' && ' + history + '>=2','G01 history and planner');
  const before = await evaluate(history);
  await schedule('feed');
  await click('tab_plans');
  await tap(el('#plans_view [data-plan-open]'));
  await dialogButton('Record now');
  await until('!document.querySelector("#plan_dialog[open]") && ' + el('#preview') + '?.getClientRects().length',
    'normal record form while the Cultures workspace is hidden');
  await preview('medium','Unlinked fixture');
  const id = await evaluate(link + '.value');
  assert.match(id,/^[0-9a-f]{32}$/);
  await fill('plan_link','none');
  await commit();
  await click('tab_cultures');
  await until(history + '===' + (before+1) + ' && ' + el(upcoming) + '?.textContent.includes("Medium change")',
    'declining link records the event and leaves its item pending');

  // A normal dashboard entry offers the same pending item with no automatic link.
  await click('feed');
  await preview('medium','Linked fixture');
  assert.equal(await evaluate(link + '.value'),'none');
  await fill('plan_link',id);
  await commit();
  await until(empty + ' && ' + history + '===' + (before+2),'confirmed link');

  await schedule('feed');
  await tap(el(upcoming));
  await dialogButton('Link existing record');
  const select = el('#plan_content .plan-field select');
  await until(select + '?.options.length>=2','unclaimed record offered');
  await evaluate(select + '.selectedIndex=1');
  await dialogButton('Confirm link');
  await until(empty,'late link clears next item');
  assert.equal(await evaluate(history),before+2);

  // Transfer another item to a newly created successor by its preview position.
  await schedule('observe');
  await click('action_split_group');
  await preview('dest_1_label','G02');
  const route = el('#record-review select[id^=plan_route_]');
  await until(route + '?.textContent.includes("Move to G02")','successor offered');
  await fill(await evaluate(route + '.id'),'move_1');
  await commit();
  await until(el('#details h2') + '?.textContent==="G02" && ' + el(upcoming) + '?.textContent.includes("Observation")',
    'scheduled item follows the new group');
  await recordNow();
  await preview('confluence_pct','75');
  assert.match(await evaluate(link + '.value'),/^[0-9a-f]{32}$/);
  await commit();
  await until(empty + ' && ' + el('#details') + '.innerText.includes("75%")','successor record completes item');

  // A planned change of label is independent of its actual record. Explicitly
  // assign follow-ups to the second output after changing its proposed label.
  async function change(selector,value) {
    await until(el(selector)+'?.getClientRects().length',selector);
    await evaluate(`(() => {const field=${el(selector)}; field.value=${JSON.stringify(value)};
      for (const type of ['input','change']) field.dispatchEvent(new Event(type,{bubbles:true})); })()`);
  }
  const first='.pe-row:first-child ';
  await tap(el('#details [data-schedule]'));
  await change(first+'[name=kind]','passage');
  await tap(el('.pe-add-output'));
  await change('[name=destination_label]','Planned child');
  await click('pe-another');
  const second='.pe-row:nth-child(2) ';
  assert.match(await evaluate(el(second+'[name=group]')+'.selectedOptions[0].textContent'),/Planned child/);
  await change(second+'[name=kind]','observe');
  await tap(el('.pe-add-output'));
  await change('.pe-destination:nth-child(2) [name=destination_label]','Another child');
  if (process.env.CULTR_SCREENSHOTS) {
    const image=await send('Page.captureScreenshot',{format:'png'},session);
    writeFileSync(join(process.env.CULTR_SCREENSHOTS,'desktop-plan-passage.png'),Buffer.from(image.data,'base64'));
  }
  await click('pe-save');
  await until(el(upcoming)+'?.textContent.includes("→ Planned child, Another child")','intended destinations');
  await recordNow();
  assert.equal(await evaluate(el('#dest_1_label')+'.value'),'Planned child');
  assert.equal(await evaluate(el('#dest_2_label')+'.value'),'Another child');
  await preview('dest_2_label','Actual child');
  const assign=el('#record-review select[id^=plan_assign_]');
  await until(assign+'?.getClientRects().length && '+assign+'.textContent.includes("Assign to Actual child")','follow-up options');
  assert.equal(await evaluate(assign+'.value'),'none');
  await fill(await evaluate(assign+'.id'),'2');
  await commit();
  await click('tab_plans');
  await until(el('#plans_view')+'.innerText.includes("Actual child")','explicitly linked follow-up');
  assert.ok(await evaluate(el('#plans_view')+'.innerText.includes("Planned child")'));
}
