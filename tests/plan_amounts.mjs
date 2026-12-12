// Only the disposable G01 fixture. Distinct dummy values make field swaps visible.
import assert from 'node:assert/strict';
import {setTimeout as delay} from 'node:timers/promises';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exercisePlanAmounts({send,session,click,fill,until,evaluate}) {
  const el=s=>'document.querySelector('+JSON.stringify(s)+')';
  const value=s=>evaluate(el(s)+'.value');
  const has=(s,v)=>el(s)+'?.innerText.includes('+JSON.stringify(v)+')';
  const visible=s=>el(s)+'?.getClientRects().length';
  const closed='!'+el('#plan_dialog')+'.open';
  const header='#details .detail-head';
  const schedule='#details [data-schedule]';
  const upcoming='#details .plan-upcoming button';
  const first='.pe-row:first-child ';
  const field=(key,prefix=first)=>prefix+'[name=amount_'+key+']';
  const output=(n,key)=>field(key,first+'.pe-amount-output:nth-child('+n+') ');
  async function tap(selector) {
    await until(visible(selector),selector);
    await evaluate(el(selector)+'.click()');
  }
  async function press(name) {
    const btn='Array.from(document.querySelectorAll("#plan_dialog button")).find(b=>'+
      'b.getClientRects().length && b.textContent==='+JSON.stringify(name)+')';
    await until('!!'+btn,name);
    await evaluate(btn+'.click()');
  }
  async function change(selector,v) {
    await until(visible(selector),selector);
    await evaluate('(()=>{const f='+el(selector)+';f.value='+JSON.stringify(v)+
      ';for(const type of ["input","change"]) f.dispatchEvent(new Event(type,{bubbles:true}))})()');
  }
  async function start(kind) {
    await tap(schedule);
    if (!await evaluate(el(first+'[name=kind]')+'.querySelector("option[value='+kind+']")!==null'))
      await tap(first+'.pe-kind-toggle');
    await change(first+'[name=kind]',kind);
    await tap(first+'details.pe-amounts > summary');
  }
  async function layout(width,height,name) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<721},session);
    await until('window.innerWidth==='+width+' && [document.documentElement,'+el('#plan_dialog')+
      '].every(n=>n.scrollWidth<=n.clientWidth+1)',name);
    if (process.env.CULTR_SCREENSHOTS) {
      const shot=await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,name+'.png'),Buffer.from(shot.data,'base64'));
    }
  }
  await until(has(header,'5 ×')+' && '+el('[data-plan-day][aria-current=date]'),'quantity in group details');
  await start('freeze');
  await change(field('quantity'),'2');
  await change(field('vials'),'4');
  await change(field('vial_mode'),'cells');
  await change(field('cells_per_vial'),'4,300');
  await tap('.pe-duplicate');
  assert.equal(await value(field('cells_per_vial','.pe-row:nth-child(2) ')),'4.3E3');
  await tap('.pe-row:nth-child(2) .pe-remove');
  await click('pe-save');
  await until(closed+' && '+has(upcoming,'Freeze'),'scheduled item from group');
  await tap(upcoming);
  await until(has('#plan_content','4.3E3'),'default count display');
  await press('Edit');
  await change(field('cells_per_vial'),'5.6k');
  await change(first+'[name=notes]','Edited fixture');
  await click('pe-save');
  await until(closed+' && !!'+el('.pv-open[title*="Edited fixture"]'),'revised item');
  await fill('cell_format','grouped');

  // Direct entry from the group can read the matching plan without completing it.
  await click('action_freeze');
  await until(has('.plan-transfer-summary','5,600'),'summary before transfer');
  await tap('#use_planned');
  await until(el('#cells_per_vial')+'?.value==="5,600"','matching plan from Cultures');
  await tap('.modal-footer [data-dismiss=modal]');
  await until('!'+el('#shiny-modal')+' && '+has(upcoming,'Freeze'),'cancel leaves item pending');
  await click('tab_plans');
  const freeze='.pv-open[title*="Freeze"]';
  const id=await evaluate(el(freeze)+'.dataset.planOpen');
  await tap(freeze);
  await until(has('#plan_content','5,600'),'edited amount in plan details');
  await press('Record now');
  await until(closed+' && '+visible('#use_planned'),'editable record from plan');
  await fill('label','Fixture lot');
  await tap('#use_planned');
  await until(el('#cells_per_vial')+'?.value==="5,600" && '+visible('#cells_per_vial'),'planned fields applied');
  assert.equal(await value('#quantity'),'2');
  assert.equal(await value('#vials'),'4');
  assert.equal(await value('#label'),'Fixture lot');
  // Override planned fields and leave the reason blank. Only the actual values
  // should affect the remaining quantity and the saved inventory record.
  await fill('quantity','1');
  await fill('cells_per_vial','7800');
  await delay(350);
  await click('preview');
  await until(has('#record-review','7,800')+' && '+visible('#commit'),'actual amount in confirmation');
  assert.equal(await value('#plan_link'),id);
  await click('commit');
  await until('!'+el('#shiny-modal')+' && '+visible('.pv-completed '+freeze),'linked record saved');
  await tap(freeze);
  assert.ok(await evaluate(has('#plan_content','5,600')));
  await press('Schedule history');
  await until(has('#plan_content','4,300')+' && '+has('#plan_content','5,600'),'both planned amounts in history');
  await press('Close');
  await click('tab_cultures');
  await until(has(header,'4 ×')+' && '+has('#details .history-list','7,800'),'actual quantity and count');

  // Removing an earlier destination must keep the other two sets of fields
  // with their labels. A missing planned value leaves existing input alone.
  await start('passage');
  await change(field('harvested'),'2');
  for (const [index,label] of ['Omitted','Fixture A','Fixture B'].entries()) {
    await tap('.pe-add-output');
    await change('.pe-destination:nth-child('+(index+1)+') [name=destination_label]',label);
  }
  await change(output(2,'quantity'),'3');
  await change(output(2,'mode'),'ratio');
  await change(output(2,'dose'),'7K');
  assert.equal(await evaluate(el(output(2,'dose'))+'.validity.valid'),false);
  await change(output(2,'dose'),'7');
  await change(output(3,'mode'),'live_cells');
  await change(output(3,'dose'),'9.1E3');
  await tap('.pe-destination:first-child .pe-remove');
  await layout(320,720,'phone-plan-amounts');
  await layout(1366,900,'desktop-plan-amounts');
  await click('pe-save');
  await until(closed+' && '+has(upcoming,'Fixture A'),'updated destination order');
  await click('tab_plans');
  await tap('[data-plan-print=today]');
  await tap('#pp-notes');
  await until(has('.pp-page','9,100'),'quantities print independently of notes');
  await fill('cell_format','compact');
  await until(has('.pp-page','9.1K')+' && '+has('.pp-page','1:7'),'compact counts on the printout');
  await fill('cell_format','grouped');
  await until(has('.pp-page','9,100'),'restore the grouped print format');
  await click('pp-close');
  await tap('.pv-open[title*="Passage"]');
  await press('Record now');
  await until(closed+' && '+visible('#use_planned'),'destination record');
  await fill('dest_2_quantity','6');
  await tap('#use_planned');
  await until(el('#dest_2_cells')+'?.value==="9,100"','second destination count');
  for (const [selector,v] of Object.entries({
    '#harvested':'2','#dest_1_label':'Fixture A','#dest_1_quantity':'3',
    '#dest_1_mode input:checked':'ratio','#dest_1_ratio':'7',
    '#dest_2_label':'Fixture B','#dest_2_quantity':'6','#dest_2_mode input:checked':'live_cells'
  })) assert.equal(await value(selector),v,selector);
  await tap('.modal-footer [data-dismiss=modal]');
  await until('!'+el('#shiny-modal')+' && '+visible('.pv-pending .pv-open[title*="Passage"]'),'cancel preserves plan');

  // Starting in Cultures, preserve a draft tab bearing the second label and
  // add the missing destination without reassigning the first set of fields.
  await click('tab_cultures');
  await click('action_passage');
  await until(visible('#use_planned'),'matching multi-destination plan');
  await fill('dest_1_label','Fixture B');
  await fill('dest_1_quantity','6');
  await delay(350);
  await tap('#use_planned');
  await until(el('#dest_2_label')+'?.value==="Fixture A" && '+el('#dest_1_cells')+'?.value==="9,100"',
    'matching labeled destination and newly added tab');
  assert.equal(await value('#dest_1_quantity'),'6');
  assert.equal(await value('#dest_2_quantity'),'3');
  assert.equal(await value('#dest_2_ratio'),'7');
  await tap('.modal-footer [data-dismiss=modal]');
  await until('!'+el('#shiny-modal'),'close passage draft');

  // Explicitly verify a non-default volume unit and the other vial display mode.
  for (const [kind,fields,expected] of [
    ['harvest_supernatant',{quantity:'2',volume:'14',volume_unit:'uL'},
      {quantity:'2',volume_ml:'14',volume_unit:'uL'}],
    ['freeze',{vial_mode:'wells',wells_per_vial:'2.5',confluence_pct:'0'},
      {vial_mode:'wells',wells_per_vial:'2.5',confluence_pct:'0'}]
  ]) {
    await start(kind);
    for (const [key,v] of Object.entries(fields)) await change(field(key),v);
    await click('pe-save');
    await until(closed,'save '+kind);
    await click('action_'+kind);
    await tap('#use_planned');
    for (const [key,v] of Object.entries(expected))
      await until(el('#'+key)+'?.value==='+JSON.stringify(v),'copy '+key);
    await tap('.modal-footer [data-dismiss=modal]');
    await until('!'+el('#shiny-modal'),'dismiss '+kind);
  }

  // A second pending entry of the same kind can be selected without
  // accidentally applying the first item's values.
  await start('freeze');
  await change(field('vials'),'8');
  await click('pe-save');
  await until(closed,'second pending freeze');
  await click('action_freeze');
  await until(el('#planned_choice')+'?.options.length===2','pending choices only');
  for (const index of [0,1]) {
    const key=await evaluate(el('#planned_choice')+'.options['+index+'].value');
    await change('#planned_choice',key);
    if (await evaluate(has('.plan-transfer-summary','8 vials'))) break;
  }
  await until(has('.plan-transfer-summary','8 vials'),'summary of chosen item');
  await fill('quantity','3');
  await tap('#use_planned');
  await until(el('#vials')+'?.value==="8"','chosen item copied');
  assert.equal(await value('#quantity'),'3');
  await tap('.modal-footer [data-dismiss=modal]');
  await until('!'+el('#shiny-modal'),'close without saving');
}
