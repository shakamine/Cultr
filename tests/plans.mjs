// Disposable G01 fixture only. The calendar itself supplies lab-local dates.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exercisePlans({send,session,click,fill,until,evaluate,openTab,useTab}) {
  const el = s => 'document.querySelector('+JSON.stringify(s)+')';
  const all = s => 'Array.from(document.querySelectorAll('+JSON.stringify(s)+'))';
  const visible = s => '!!'+el(s)+'?.getClientRects().length';
  const count = n => all('[data-plan-item]')+'.length==='+n;
  const row = (n,field) => '.pe-row:nth-child('+n+') [name="'+field+'"]';
  const view = name => '[data-plan-view="'+name+'"]';
  const day = date => '[data-plan-day="'+date+'"]';
  const item = id => '[data-plan-item="'+id+'"]';
  const completed = '[data-plan-status="completed"]', canceled = '[data-plan-status="canceled"]';
  const closed = '!'+el('#plan_dialog')+'.open';
  async function pointer(start, end=start) {
    const pos=async selector=>selector ? evaluate(`(() => {
      const rect=${el(selector)}.getBoundingClientRect();
      return {x:rect.left+6,y:rect.top+6};
    })()`) : {x:3,y:3};
    const down=await pos(start), up=await pos(end);
    await send('Input.dispatchMouseEvent',{type:'mousePressed',button:'left',clickCount:1,...down},session);
    if (start!==end) await send('Input.dispatchMouseEvent',{type:'mouseMoved',buttons:1,...up},session);
    await send('Input.dispatchMouseEvent',{type:'mouseReleased',button:'left',clickCount:1,...up},session);
  }
  async function tap(selector) {
    await until(visible(selector),'visible '+selector);
    await evaluate(el(selector)+'.click()');
  }
  async function press(container,label) {
    const button = all(container+' button')+'.find(b=>b.getClientRects().length && b.textContent.trim()==='+JSON.stringify(label)+')';
    await until('!!'+button,container+' '+label);
    await evaluate(button+'.click()');
  }
  async function set(selector,value) {
    await until(visible(selector),'field '+selector);
    const actual = await evaluate(`(() => {
      const field = ${el(selector)};
      field.value = ${JSON.stringify(value)};
      for (const type of ['input','change']) field.dispatchEvent(new Event(type,{bubbles:true}));
      return field.value;
    })()`);
    assert.equal(actual,value,selector);
  }
  async function commit(expected) {
    await tap('#pe-save');
    await until('('+closed+' && '+count(expected)+') || '+visible('#plan_error'),'schedule save');
    assert.equal(await evaluate(closed),true,await evaluate(el('#plan_error')+'.textContent'));
  }
  async function layout(width,height,name) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<721},session);
    await until('window.innerWidth==='+width,'viewport '+width);
    const result=await evaluate(`(() => {
      const dialog=document.querySelector('#plan_dialog[open]');
      const panel=dialog || document.getElementById('plans_view');
      window.scrollTo(0,0);
      panel.scrollTop=0;
      const outside=[...panel.querySelectorAll('button,input,select,.pv-day,.pv-item,.pe-row')].filter(n=>{
        const r=n.getBoundingClientRect();
        return r.width && (r.left < -1 || r.right > innerWidth+1);
      });
      return {page:document.documentElement.scrollWidth-document.documentElement.clientWidth,
        panel:panel.scrollWidth-panel.clientWidth, outside:outside.map(n=>n.className)};
    })()`);
    assert.ok(result.page<=1 && result.panel<=1 && !result.outside.length,name+' '+JSON.stringify(result));
    if (process.env.CULTR_SCREENSHOTS) {
      const image=await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,name+'.png'),Buffer.from(image.data,'base64'));
    }
  }

  await until(visible('#details [data-schedule]')+' && '+all('[data-plan-day]')+'.length===14','default Cultures and two-week plan');
  const g01=await evaluate(el('#details [data-schedule]')+'.dataset.schedule');
  const dates=await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)');
  const today=await evaluate(el('[data-plan-day][aria-current=date]')+'.dataset.planDay');
  const history=await evaluate(el('#details .history-list')+'.innerText');
  await tap('#details [data-schedule]');
  assert.equal(await evaluate(el(row(1,'group'))+'.value'),g01);
  assert.equal(await evaluate(el(row(1,'day'))+'.value'),today);
  const choices=all(row(1,'kind')+' option')+'.map(o=>o.value).filter(Boolean)';
  assert.deepEqual(await evaluate(choices),['task','observe','feed','passage','freeze']);
  await tap('.pe-kind-toggle');
  assert.equal((await evaluate(choices)).length,13);
  await set(row(1,'kind'),'treat');
  await tap('.pe-kind-toggle');
  await tap('.pe-duplicate');
  assert.equal(await evaluate(el(row(2,'kind'))+'.value'),'treat');
  await tap('.pe-row:nth-child(2) .pe-remove');
  await pointer(null);
  assert.equal(await evaluate(el(row(1,'kind'))+'.value'),'treat');
  await set(row(1,'kind'),'observe');
  await commit(1);
  await until(visible('.plan-upcoming button'),'single unnamed operation on Cultures');
  assert.equal(await evaluate(el('#details .history-list')+'.innerText'),history);
  await click('tab_plans');
  await until(visible(view('calendar')+'[aria-pressed=true]'),'initial calendar');
  assert.deepEqual(await evaluate(all('[data-plan-weeks]')+'.map(b=>b.dataset.planWeeks)'),['2','4']);
  assert.ok(await evaluate(visible('[data-plan-weeks="2"][aria-pressed=true]')));
  const single=await evaluate(el(day(today)+' [data-plan-item]')+'.dataset.planItem');
  assert.equal(await evaluate(el(completed)+'.checked'),true);
  assert.equal(await evaluate(el(canceled)+'.checked'),false);
  await tap(item(single)+' .pv-open');
  await pointer('.plan-focus');
  await pointer('.plan-focus',null);
  assert.equal(await evaluate(closed),false);
  await pointer(null);
  await until(closed,'dismissed item from backdrop');
  await tap(day(dates[8])+' .pv-day-head');
  assert.equal(await evaluate(el(row(1,'day'))+'.value'),dates[8]);
  await set(row(1,'kind'),'task');
  await set(row(1,'title'),'Review records');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'Future G02');
  await set(row(1,'time'),'14:30');
  await click('pe-another');
  assert.ok(await evaluate(el(row(2,'group'))+'.selectedOptions[0].text.includes("Future G02")'));
  await set(row(2,'kind'),'feed');
  await set(row(2,'day'),dates[10]);
  await click('pe-another');
  await set(row(3,'kind'),'task');
  await set(row(3,'title'),'Check notes');
  await set(row(3,'group'),'');
  await tap('.pe-row:nth-child(3) .pe-clear');
  assert.equal(await evaluate(el(row(3,'time'))+'.disabled'),true);
  await fill('pe-name','Follow-up');
  await layout(1366,880,'desktop-plans-editor');
  await layout(390,844,'phone-plans-editor');
  await layout(320,640,'small-phone-plans-editor');
  await commit(4);
  await until(visible('.pv-list [data-plan-task]'),'undated task in Unscheduled');
  await until('!'+visible('#plan_notice'),'calendar free of save toast');
  await layout(390,844,'phone-plans-calendar');
  await layout(320,640,'small-phone-plans-calendar');
  await layout(798,684,'tablet-plans-calendar');
  await layout(1366,840,'desktop-plans-calendar');
  const task=await evaluate(el(day(dates[8])+' [data-plan-task]')+'.dataset.planTask');
  assert.ok(await evaluate(el(item(task)) + '.innerText.includes("Future G02")'));
  await tap(item(task)+' .pv-open');
  await press('.plan-tools','Link planned group');
  assert.equal(await evaluate(all('.plan-summary')+'.length'),2);
  await set('.plan-body select',g01);
  await press('.plan-actions','Preview');
  await press('.plan-actions','Confirm assignment');
  await until(closed+' && '+all('.pv-slots .pv-group')+'.filter(g=>g.textContent==="G01").length===3','shared assignment');

  // Exercise the actual drag event listeners, then the revision-bound Undo.
  const moved=await evaluate(`(() => {
    const src=${el(item(task))}, dest=${el(day(dates[9]))}, dataTransfer=new DataTransfer();
    const fire=(n,type)=>n.dispatchEvent(new DragEvent(type,{dataTransfer,bubbles:true,cancelable:true}));
    if (!src.draggable) return false;
    fire(src,'dragstart');
    const accepted=!fire(dest,'dragover');
    fire(dest,'drop');
    fire(src,'dragend');
    return accepted;
  })()`);
  assert.ok(moved);
  await until(visible(day(dates[9])+' '+item(task)),'moved item');
  assert.ok(await evaluate(el(item(task))+'.innerText.includes("14:30")'));
  await press('#plan_notice','Undo');
  await until(visible(day(dates[8])+' '+item(task)),'restored date');
  await tap(item(task)+' .pv-open');
  await press('.plan-actions','Schedule history');
  await until(all('.plan-log')+'.length>=4','assignment and move history');
  assert.ok(await evaluate(el('.plan-body')+'.innerText.includes("Undid move")'));
  await pointer(null);
  await until(closed,'dismissed schedule history from backdrop');
  await tap(item(task)+' [data-plan-task]');
  await until(visible(item(task)+'.pv-completed'),'task completed');
  assert.equal(await evaluate(el(item(task))+'.draggable'),false);
  await tap('[data-plan-select]');
  await tap(item(task)+' .pv-open');
  await tap(completed);
  assert.equal(await evaluate(el(item(task))+'===null'),true);
  assert.equal(await evaluate(el('.pv-count')+'.textContent'),'0 selected');
  await press('.pv-bulk','Select range');
  assert.equal(await evaluate(all('.pv-selected')+'.length'),2);
  await tap('[data-plan-select]');
  await tap(view('plan'));
  assert.equal(await evaluate(el(item(task))+'===null'),true);
  assert.ok(await evaluate(el('#plans_view')+'.innerText.includes("1 of 3 completed")'));
  await press('.pv-list-head','Duplicate visible');
  assert.equal(await evaluate(all('.pe-row')+'.length'),2);
  await click('pe-cancel');
  await tap(view('agenda'));
  assert.equal(await evaluate(el(item(task))+'===null'),true);
  await tap(completed);
  await tap(view('calendar'));
  await tap(item(task)+' [data-plan-task]');
  await until(visible(item(task)+'.pv-pending'),'task reopened');

  // A range can include unrelated plans. Copy those items into one new plan.
  await tap('[data-plan-select]');
  await press('.pv-bulk','Select range');
  assert.equal(await evaluate(all('.pv-selected')+'.length'),3);
  await press('.pv-bulk','Duplicate');
  assert.equal(await evaluate(el('#pe-combine')+'.checked'),false);
  await click('pe-combine');
  await fill('pe-start',dates[1]);
  await tap('#pe-preview');
  assert.equal(await evaluate(all('.pe-compare')+'.length'),3);
  await commit(7);
  await tap('[data-plan-select]');
  await tap(view('plan'));
  assert.equal(await evaluate(all('.pv-block')+'.length'),3);
  await tap(view('calendar'));
  await tap('[data-plan-weeks="4"]');
  const fourWeeks=await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)');
  assert.equal(fourWeeks.length,28);
  assert.deepEqual(fourWeeks.slice(0,14),dates);
  assert.equal(Date.parse(fourWeeks.at(-1))-Date.parse(fourWeeks[0]),27*86400000);
  await layout(320,640,'small-phone-plans-four-weeks');
  await layout(1366,840,'desktop-plans-four-weeks');
  await tap(view('agenda'));
  const before=await evaluate('performance.timeOrigin');
  await send('Page.reload',{},session);
  await until('performance.timeOrigin!=='+before+' && '+visible('#details [data-schedule]')+' && '+count(7),'reload starts on Cultures');
  assert.equal(await evaluate(el('#details .history-list')+'.innerText'),history);
  await click('tab_plans');
  await until(visible(view('agenda')+'[aria-pressed=true]'),'restored agenda');
  // One pending item, updated, canceled and restored without creating History.
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Edit');
  await set(row(1,'notes'),'Agenda edit');
  await commit(7);
  await until(el(item(single)+' .pv-open')+'.title.includes("Agenda edit")','saved note');
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Cancel item');
  await set('.plan-body .plan-field input','Changed plans');
  await press('.plan-actions','Cancel item');
  await until(closed+' && '+count(6),'canceled item hidden by default');
  await tap(canceled);
  await until(visible(item(single)+'.pv-canceled'),'canceled item shown');
  await tap(view('calendar'));
  assert.ok(await evaluate(visible(item(single)+'.pv-canceled')));
  await tap(canceled);
  await tap(view('plan'));
  assert.equal(await evaluate(el(item(single))+'===null'),true);
  await tap(canceled);
  await tap(view('agenda'));
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Restore');
  await until(closed+' && '+visible(item(single)+'.pv-pending'),'item restored');
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Schedule history');
  await until(el('.plan-body')+'.innerText.includes("Changed plans")','preserved reason');
  await press('.plan-head','Close');
  await tap(view('calendar'));
  assert.ok(await evaluate(visible('[data-plan-weeks="4"][aria-pressed=true]')));
  assert.deepEqual(await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)'),fourWeeks);
  await tap('[data-plan-weeks="2"]');
  assert.deepEqual(await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)'),dates);
  assert.ok(await evaluate(visible(day(today)+' '+item(single))));

  // Draft duplication preserves all selected dates and the placeholder
  // reference. Each saved task is independent, even within the same plan.
  const a=dates[1], b=dates[10];
  await tap(day(a)+' .pv-day-head');
  await set(row(1,'kind'),'task');
  await set(row(1,'title'),'Check calendar');
  await set(row(1,'notes'),'First notes');
  await set(row(1,'time'),'12:30');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'g01');
  assert.match(await evaluate(el('.pe-label-status')+'.textContent'),/Cultures/);
  await set(row(1,'planned_label'),'Shared draft');
  await tap('.pe-dates-toggle');
  if (a.slice(0,7)!==b.slice(0,7)) await tap('.pe-month-next');
  await tap('[data-pe-date="'+b+'"]');
  assert.equal(await evaluate(el('#pe-save')+'.textContent'),'Save 2 items');
  await layout(1366,890,'desktop-plans-multidate');
  await layout(320,670,'phone-plans-multidate');
  await layout(798,760,'tablet-plans-multidate');
  await tap('.pe-dates-toggle');
  await tap('.pe-duplicate');
  assert.equal(await evaluate(el('#pe-save')+'.textContent'),'Save 4 items');
  for (const name of ['kind','title','notes','day','time'])
    assert.equal(await evaluate(el(row(2,name))+'.value'),await evaluate(el(row(1,name))+'.value'));
  assert.match(await evaluate(el(row(2,'group'))+'.value'),/^draft:/);
  await set(row(2,'group'),'new');
  await set(row(2,'planned_label'),' shared DRAFT ');
  assert.equal(await evaluate(all('.pe-new [aria-invalid=true]')+'.length'),2);
  await click('pe-save');
  assert.equal(await evaluate(closed),false);
  await set(row(2,'group'),await evaluate(el(row(2,'group'))+'.querySelector("optgroup option").value'));
  await set(row(2,'title'),'Another task');
  await tap('.pe-row:nth-child(2) [data-pe-remove="'+a+'"]');
  assert.equal(await evaluate(el(row(2,'day'))+'.value'),b);
  assert.equal(await evaluate(el(row(1,'day'))+'.value'),a);
  assert.equal(await evaluate(el('#pe-save')+'.textContent'),'Save 3 items');
  await commit(10);
  const matches = date=>all(day(date)+' [data-plan-item]')+'.filter(n=>n.innerText.includes("Check calendar"))';
  const other = await evaluate(matches(b)+'[0].dataset.planItem');
  const first = await evaluate(matches(a)+'[0].dataset.planItem');
  assert.notEqual(first,other);
  await tap(item(first)+' [data-plan-task]');
  await until(visible(item(first)+'.pv-completed'),'first date completed');
  assert.ok(await evaluate(visible(item(other)+'.pv-pending')));
  await tap(day(today)+' .pv-day-head');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'Shared draft');
  assert.match(await evaluate(el('.pe-label-status')+'.textContent'),/Already planned/);
  await click('pe-cancel');

  // The short list never replaces a less common kind in an existing schedule.
  await tap(day(today)+' .pv-day-head');
  await tap('.pe-kind-toggle');
  await set(row(1,'kind'),'treat');
  await commit(11);
  await tap(day(today)+' .pv-open[title*="Treat"]');
  await press('.plan-actions','Edit');
  assert.equal(await evaluate(el(row(1,'kind'))+'.value'),'treat');
  await tap('.pe-kind-toggle');
  assert.equal(await evaluate(el(row(1,'kind'))+'.value'),'treat');
  await click('pe-cancel');

  // Renaming the plan revises both siblings, including the completed task.
  // Wait for the background view to refresh while its original dialog stays open.
  const second=await openTab();
  useTab(second);
  await until(visible('#details [data-schedule]'),'second tab ready');
  await click('tab_plans');
  for (const [id,action,where,status] of [[other,'Complete task','.plan-tools','pending'],
      [first,'Reopen task','.plan-actions','completed']]) {
    useTab(session);
    await tap(item(id)+' .pv-open');
    useTab(second);
    await tap(item(other)+' .pv-open');
    await press('.plan-actions','Edit');
    await fill('pe-name','Changed '+status);
    await commit(11);
    useTab(session);
    await until(el(item(id)+' .pv-open')+'.title.includes("Changed '+status+'")','plan change from second tab');
    await press(where,action);
    await until(visible('#plan_error'),'stale task action rejected');
    assert.match(await evaluate(el('#plan_error')+'.textContent'),/Item changed/);
    await press('.plan-head','Close');
    assert.ok(await evaluate(visible(item(id)+'.pv-'+status)));
  }

  // Advance the lab clock without changing the browser's clock or the database.
  await tap('[data-plan-print=today]');
  const result=await send('Runtime.evaluate',{returnByValue:true,awaitPromise:true,expression:`(async()=>{
    const tick=(today,now)=>Shiny.shinyapp.dispatchMessage(JSON.stringify({custom:{'cultr-plan-clock':{today,now}}}));
    const late=()=>!!${el(item(other)+' .pv-late')};
    await tick('${today}','23:59');
    const dateOnly=!!${el(item(single)+' .pv-late')};
    await tick('${b}','12:30');
    const due=late(), printed=!!${el('.pp-row[data-id="'+other+'"]')};
    const badge=${el('#plans_count')}.textContent===${all(day(b)+' .pv-pending')}.length+' today';
    const rollover=!!${el(item(single)+' .pv-late')} && !!${el(day(b)+'[aria-current=date]')};
    await tick('${b}','12:31');
    const overdue=late(), card=${el(item(other))};
    await tick('${b}','12:32');
    const unchanged=card===${el(item(other))};
    await tick('${b}','12:29');
    return {dateOnly,rollover,printed,badge,due,overdue,unchanged,rewound:late()};
  })()`},session);
  assert.deepEqual(result.result.value,{dateOnly:false,rollover:true,printed:true,badge:true,
    due:false,overdue:true,unchanged:true,rewound:false});
  await click('pp-close');
}
