// Run only with the disposable single-group browser fixture.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exercisePlanTemplates({send,session,click,fill,until,evaluate}) {
  const el=s=>'document.querySelector('+JSON.stringify(s)+')';
  const all=s=>'Array.from(document.querySelectorAll('+JSON.stringify(s)+'))';
  const row=(n,field)=>'.pe-row:nth-child('+n+') [name="'+field+'"]';
  const closed='!'+el('#plan_dialog')+'.open';
  const value=s=>evaluate(el(s)+'.value');
  async function tap(s) {
    await until(el(s)+'?.getClientRects().length',s);
    await evaluate(el(s)+'.click()');
  }
  async function press(label,scope='#plan_dialog') {
    const button=all(scope+' button')+'.find(b=>b.getClientRects().length && b.textContent.trim()==='+JSON.stringify(label)+')';
    await until('!!'+button,label);
    await evaluate(button+'.click()');
  }
  async function set(s,v) {
    await until(el(s)+'?.getClientRects().length',s);
    await evaluate('(()=>{const f='+el(s)+';f.value='+JSON.stringify(v)+
      ';for (const type of ["input","change"]) f.dispatchEvent(new Event(type,{bubbles:true}))})()');
    assert.equal(await value(s),v);
  }
  async function layout(width,height,name) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<721},session);
    await until('window.innerWidth==='+width,'viewport');
    assert.ok(await evaluate('[document.documentElement,'+el('#plan_dialog[open]')+
      '].every(n=>!n || n.scrollWidth<=n.clientWidth+1)'),name);
    if (process.env.CULTR_SCREENSHOTS) {
      const shot=await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,name+'.png'),Buffer.from(shot.data,'base64'));
    }
  }
  await until(all('[data-plan-day]')+'.length===14','calendar');
  const dates=await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)');
  await tap('#details [data-schedule]');
  const actual=await value(row(1,'group'));
  await set(row(1,'kind'),'passage');
  await set(row(1,'day'),dates[0]);
  await tap('.pe-add-output');
  await set(row(1,'destination_label'),'Original destination');
  await click('pe-another');
  await set(row(2,'kind'),'task');
  await set(row(2,'title'),'Check notes');
  await set(row(2,'day'),dates[2]);
  await set(row(2,'time'),'13:15');
  await set(row(2,'notes'),'Review');
  await click('pe-another');
  await set(row(3,'kind'),'task');
  await set(row(3,'title'),'Later');
  await set(row(3,'day'),'');
  await fill('pe-name','Original');
  await click('pe-save');
  await until(closed+' && '+all('[data-plan-item]')+'.length===3','original items');
  await click('tab_plans');
  await tap('[data-plan-view="plan"]');
  await press('Save as template','.pv-block');
  assert.equal(await value('#template_name'),'Original');
  await fill('template_name','Review cycle');
  await press('Save template');
  await until(closed,'template saved');
  await layout(390,844,'phone-templates-by-plan');
  await tap('[data-plan-templates]');
  await press('Use template');
  await fill('template_start',dates[5]);
  assert.equal(await value('[data-role=A]'),'');
  assert.equal(await value('[data-role=B]'),'new');
  assert.equal(await evaluate(all('.pt-role')+'.length'),2);
  await set('[data-role=A]','new');
  await fill('template_label_A','Next source');
  await fill('template_label_B','original DESTINATION');
  assert.ok(await evaluate(el('#template_label_B')+'.validity.customError'));
  await fill('template_label_B','Next destination');
  await layout(390,844,'phone-plan-template');
  await layout(320,640,'small-plan-template');
  await layout(1240,820,'desktop-plan-template');
  await press('Review items');
  assert.equal(await value(row(1,'planned_label')),'Next source');
  assert.equal(await value(row(1,'destination_label')),'Next destination');
  const shared=await value(row(2,'group'));
  assert.match(shared,/^draft:/);
  assert.equal(await value(row(3,'group')),shared);
  assert.equal(await value(row(1,'day')),dates[5]);
  assert.equal(await value(row(2,'day')),dates[7]);
  assert.equal(await value(row(2,'time')),'13:15');
  assert.equal(await value(row(2,'notes')),'Review');
  assert.equal(await value(row(3,'day')),'');
  assert.equal(await value('#pe-name'),'');
  await set(row(1,'destination_label'),'Adjusted');
  await set(row(3,'title'),'Edited task');
  await click('pe-save');
  await until(closed+' && '+all('[data-plan-item]')+'.length===6','independent schedule');
  const labels=()=>evaluate(all('.pv-open')+'.map(n=>n.title)');
  const saved=await labels();
  assert.equal(saved.filter(s=>s.includes('Adjusted')).length,3);
  assert.equal(saved.filter(s=>s.includes('Original destination')).length,3);
  assert.equal(saved.filter(s=>s.includes('Edited task')).length,1);
  // Reusing an existing group is explicit. Canceling review writes nothing.
  await tap('[data-plan-templates]');
  await press('Use template');
  await set('[data-role=A]',actual);
  const planned=await evaluate(all('[data-role=B] option')+'.find(o=>o.text.startsWith("Adjusted")).value');
  await set('[data-role=B]',planned);
  await press('Review items');
  assert.equal(await value(row(1,'group')),actual);
  assert.equal(await value(row(1,'destination')),planned);
  assert.equal(await value(row(2,'group')),planned);
  await click('pe-cancel');
  await tap('[data-plan-templates]');
  await press('Archive');
  await press('Archive template');
  await until(closed,'template archived');
  await tap('[data-plan-select]');
  await tap('.pv-open');
  await press('Save as template','.pv-bulk');
  assert.equal(await evaluate(all('.plan-summary')+'.length'),1);
  await press('Close');
  await tap('[data-plan-templates]');
  assert.ok(await evaluate(el('.plan-body')+'.innerText.includes("No templates yet")'));
  assert.deepEqual(await labels(),saved);
  // A template may consist of just one unassigned, undated task.
  await press('Close');
  await tap('[data-plan-select]');
  await tap('[data-plan-new]');
  await set(row(1,'kind'),'task');
  await set(row(1,'title'),'Inbox');
  await set(row(1,'day'),'');
  await click('pe-save');
  await until(closed+' && '+all('[data-plan-item]')+'.length===7','single undated task');
  await tap('[data-plan-select]');
  await tap('.pv-open[title*="Inbox"]');
  await press('Save as template','.pv-bulk');
  await fill('template_name','Inbox template');
  await press('Save template');
  await until(closed,'undated template');
  await press('View templates','#plan_notice');
  await press('Use template');
  assert.equal(await evaluate(all('#template_start,.pt-role')+'.length'),0);
  await press('Review items');
  assert.equal(await value(row(1,'day')),'');
  assert.equal(await value(row(1,'group')),'');
  assert.equal(await value(row(1,'title')),'Inbox');
  await click('pe-cancel');
}
