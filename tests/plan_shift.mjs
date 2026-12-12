// The fixture supplies a lab-local Monday. All test items are free-text tasks.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exercisePlanShift({send,session,click,fill,until,evaluate}) {
  const el = s => 'document.querySelector('+JSON.stringify(s)+')';
  const all = s => 'Array.from(document.querySelectorAll('+JSON.stringify(s)+'))';
  const closed = '!'+el('#plan_dialog')+'.open';
  const row = (n,name) => '.pe-row:nth-child('+n+') [name="'+name+'"]';
  const card = title => '.pv-open[title*="'+title+'"]';
  const day = index => '[data-plan-day="'+dates[index]+'"]';
  const stamp = index => new Date(dates[index]+'T12:00:00Z').toLocaleDateString('en-US',
    {weekday:'short',month:'short',day:'numeric',year:'numeric',timeZone:'UTC'});
  async function tap(selector) {
    await until(el(selector)+'?.getClientRects().length',selector);
    await evaluate(el(selector)+'.click()');
  }
  async function press(label) {
    const button = all('.plan-actions button')+'.find(b=>b.textContent.trim()==='+JSON.stringify(label)+')';
    await until('!!'+button,label);
    await evaluate(button+'.click()');
  }
  async function set(selector,value) {
    await until(el(selector)+'?.getClientRects().length',selector);
    assert.equal(await evaluate(`(() => {
      const field=${el(selector)};
      field.value=${JSON.stringify(value)};
      for (const type of ['input','change']) field.dispatchEvent(new Event(type,{bubbles:true}));
      return field.value;
    })()`),value);
  }
  async function schedule(entries,total) {
    await tap('#details [data-schedule]');
    await fill('pe-name','Weekly review');
    for (const [index,[title,date,time]] of entries.entries()) {
      if (index) await click('pe-another');
      await set(row(index+1,'kind'),'task');
      await set(row(index+1,'title'),title);
      await set(row(index+1,'day'),dates[date] || '');
      if (time) await set(row(index+1,'time'),time);
    }
    await click('pe-save');
    await until(closed+' && '+all('[data-plan-item]')+'.length==='+total,'saved tasks');
  }
  async function preview(title,days) {
    await tap(card(title));
    await press('Postpone from here');
    assert.equal(await evaluate(el('#shift_days')+'.value'),'1');
    await fill('shift_days',String(days));
    await fill('shift_reason','Review postponed');
    await press('Preview');
    await until(el('.plan-shift-row')+'?.getClientRects().length','preview of proposed dates');
  }
  const previewRows = ()=>evaluate(all('.plan-shift-row')+'.map(n=>n.innerText)');
  async function capture(width,height,file) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<721},session);
    await until('window.innerWidth==='+width,'preview width '+width);
    const panel=el('#plan_dialog');
    assert.ok(await evaluate(panel+'.scrollWidth<='+panel+'.clientWidth+1'),'preview fits at '+width);
    if (process.env.CULTR_SCREENSHOTS) {
      const image=await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,file+'.png'),Buffer.from(image.data,'base64'));
    }
  }

  await until(el('#details [data-schedule]')+' && '+all('[data-plan-day]')+'.length===14','G01 and schedule');
  const dates=await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)');
  const history=await evaluate(el('#details .history-list')+'.innerText');
  const tasks=[
    ['Earlier date',3],['Any time Friday',4],['Morning review',4,'08:00'],
    ['Review notes',4,'14:30'],['Send reminder',4,'17:00'],['Follow up',7],
    ['Already done',8],['Unscheduled task',null]
  ];
  await schedule(tasks,tasks.length);
  // Identical plan names and groups must not merge the affected sets.
  await schedule([['Separate plan',8]],tasks.length+1);
  await click('tab_plans');
  const done=await evaluate(el(card('Already done'))+'.dataset.planOpen');
  await tap('[data-plan-task="'+done+'"]');
  await until(el('[data-plan-item="'+done+'"].pv-completed')+'!==null','completed task');
  const original=await evaluate(el(card('Review notes'))+'.dataset.planOpen');

  // Date-only anchors include the full day. Closing the preview changes nothing.
  await preview('Any time Friday',1);
  assert.equal((await previewRows()).length,5);
  await tap('.plan-head button');
  assert.ok(await evaluate(el(day(4)+' '+card('Any time Friday'))+'!==null'));
  assert.ok(await evaluate(el(day(7)+' '+card('Follow up'))+'!==null'));

  // A timed anchor excludes earlier times and date-only tasks on that day.
  await preview('Review notes',1);
  assert.equal((await previewRows()).length,3);
  await press('Back');
  await fill('shift_days','2');
  await fill('shift_reason','Review postponed');
  await press('Preview');
  await until(all('.plan-shift-row')+'.length===3','revised preview');
  const entries=await previewRows();
  for (const [title,date,time] of tasks.slice(3,6)) {
    const entry=entries.find(s=>s.includes(title));
    assert.ok(entry && entry.includes(stamp(date)) && entry.includes(stamp(date+2)),title+' dates');
    if (time) assert.ok(entry.includes(time),title+' time');
  }
  await capture(320,640,'phone-plan-shift-preview');
  await capture(1280,860,'plan-shift-preview');
  await press('Confirm shift');
  await until(closed+' && '+el(day(6)+' '+card('Review notes'))+'!==null','postponement saved');
  assert.equal(await evaluate(el(card('Review notes'))+'.dataset.planOpen'),original);
  for (const [title,date,time] of [...tasks,['Separate plan',8]]) {
    const moved=['Review notes','Send reminder','Follow up'].includes(title);
    const container=date==null?'.pv-list':day(date+(moved?2:0));
    const text=await evaluate(el(container+' '+card(title))+'?.title');
    assert.ok(text && (!time || text.includes(time)),title+' retained its expected date and time');
  }
  await tap(card('Review notes'));
  await press('Schedule history');
  await until(el('.plan-log')+'?.innerText.includes("Review postponed")','saved reason');
  const log=await evaluate(el('.plan-log')+'.innerText');
  assert.ok(log.includes(stamp(4)) && log.includes(stamp(6)),'previous and new schedule in history');
  await tap('.plan-head button');
  await click('tab_cultures');
  assert.equal(await evaluate(el('#details .history-list')+'.innerText'),history);
}
