// Disposable G01 fixture only. The calendar itself supplies lab-local dates.
import assert from 'node:assert/strict';

export async function exercisePlans(controls) {
  const {page,click,fill,until,tap,set,press,screenshot,openTab,openGroup}=controls;
  const value=s=>page.locator(s).inputValue();
  const dialog=page.locator('#plan_dialog');
  const planDays=()=>page.locator('[data-plan-day]').evaluateAll(days=>days.map(n=>n.dataset.planDay));
  const count=n=>'document.querySelectorAll("[data-plan-item]").length==='+n;
  const row = (n,field) => '.pe-row:nth-child('+n+') [name="'+field+'"]';
  const view = name => '[data-plan-view="'+name+'"]';
  const list = async grouping => {
    await tap(view('list'));
    await tap('[data-plan-grouping="'+grouping+'"]');
  };
  const more = async action => {
    await tap('#plan_more');
    await press('#plan_more_panel',action);
  };
  const day = date => '[data-plan-day="'+date+'"]';
  const item = id => '[data-plan-item="'+id+'"]';
  const completed = '[data-plan-status="completed"]', canceled = '[data-plan-status="canceled"]';
  const backdrop=()=>page.mouse.click(3,3);
  async function commit(expected,tab=controls) {
    await tab.tap('#pe-save');
    await tab.until('(!document.querySelector("#plan_dialog").open && '+count(expected)+') || '+
      'document.querySelector("#plan_error").getClientRects().length','schedule save');
    assert.ok(await tab.page.locator('#plan_dialog').isHidden(),await tab.page.locator('#plan_error').textContent());
  }
  async function layout(width,height,name) {
    await page.setViewportSize({width,height});
    const result=await page.evaluate(()=>{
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
    });
    assert.ok(result.page<=1 && result.panel<=1 && !result.outside.length,name+' '+JSON.stringify(result));
    await screenshot(name);
  }

  await until('document.querySelectorAll("[data-plan-day]").length===14','two-week plan');
  await openGroup('G01');
  const schedule=page.locator('#details [data-schedule]');
  await schedule.waitFor();
  const g01=await schedule.getAttribute('data-schedule');
  const dates=await planDays();
  const today=await page.locator('[data-plan-day][aria-current=date]').getAttribute('data-plan-day');
  const history=await page.locator('#details .history-list').innerText();
  await tap('#details [data-schedule]');
  await page.click('#pe-advanced');
  assert.equal(await value(row(1,'group')),g01);
  assert.equal(await value(row(1,'day')),today);
  const choices=()=>page.locator(row(1,'kind')+' option').evaluateAll(opts=>opts.map(o=>o.value).filter(Boolean));
  assert.deepEqual(await choices(),['task','observe','feed','passage','freeze']);
  await tap('.pe-kind-toggle');
  assert.equal((await choices()).length,12);
  await set(row(1,'kind'),'treat');
  await tap('.pe-kind-toggle');
  await tap('.pe-duplicate');
  assert.equal(await value(row(2,'kind')),'treat');
  await tap('.pe-row:nth-child(2) .pe-remove');
  await tap('.pe-row:first-child .pe-row-toggle');
  await backdrop();
  assert.equal(await value(row(1,'kind')),'treat');
  await set(row(1,'kind'),'observe');
  await commit(1);
  await page.locator('.plan-upcoming button').waitFor();
  assert.equal(await page.locator('#details .history-list').innerText(),history);
  await click('tab_plans');
  await page.locator(view('calendar')+'[aria-pressed=true]').waitFor();
  assert.deepEqual(await page.locator('[data-plan-weeks]').evaluateAll(opts=>opts.map(n=>n.dataset.planWeeks)),['2','4']);
  assert.ok(await page.locator('[data-plan-weeks="2"][aria-pressed=true]').isVisible());
  const single=await page.locator(day(today)+' [data-plan-item]').getAttribute('data-plan-item');
  assert.ok(await page.locator(completed).isChecked());
  assert.ok(!await page.locator(canceled).isChecked());
  await tap(item(single)+' .pv-open');
  // Neither a click inside the dialog nor a drag ending outside dismisses it.
  await tap('.plan-focus');
  const {x,y}=await page.locator('.plan-focus').boundingBox();
  await page.mouse.move(x+6,y+6);
  await page.mouse.down();
  await page.mouse.move(3,3);
  await page.mouse.up();
  assert.ok(await dialog.isVisible());
  await backdrop();
  await dialog.waitFor({state:'hidden'});
  await tap(day(dates[8])+' .pv-day-head');
  await page.click('#pe-advanced');
  assert.equal(await value(row(1,'day')),dates[8]);
  await set(row(1,'kind'),'task');
  await click('pe-save');
  assert.match(await page.locator(row(1,'title')).evaluate(input=>input.validationMessage),/task description/);
  await set(row(1,'title'),'Review records');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'Future G02');
  await tap('.pe-more summary');
  await tap('[name=show_time]');
  await set(row(1,'time'),'14:30');
  await click('pe-another');
  assert.match(await page.locator(row(2,'group')+' option:checked').textContent(),/Future G02/);
  await set(row(2,'kind'),'feed');
  await set(row(2,'day'),dates[10]);
  await click('pe-another');
  await set(row(3,'kind'),'task');
  await set(row(3,'title'),'Check notes');
  await set(row(3,'group'),'');
  await set(row(3,'time'),'08:45');
  await tap('.pe-row:nth-child(3) .pe-clear');
  assert.ok(await page.locator(row(3,'time')).isDisabled());
  await click('pe-another');
  const summary=page.locator('.pe-row:nth-child(3) .pe-row-toggle');
  assert.match(await summary.innerText(),/^Date open · /);
  await tap('.pe-row:nth-child(4) .pe-remove');
  await summary.click();
  await set(row(3,'day'),dates[10]);
  await summary.click();
  assert.match(await summary.innerText(),/08:45 · /);
  await summary.click();
  await tap('.pe-row:nth-child(3) .pe-clear');
  await click('pe-preview');
  assert.doesNotMatch(await page.locator('.pe-unscheduled').innerText(),/08:45/);
  await click('pe-back');
  await fill('pe-name','Follow-up');
  await layout(1366,880,'desktop-plans-editor');
  await layout(390,844,'phone-plans-editor');
  await layout(320,640,'small-phone-plans-editor');
  await commit(4);
  await page.locator('.pv-list [data-plan-task]').waitFor();
  assert.doesNotMatch(await page.locator('.pv-list .pv-open').innerText(),/08:45/);
  // The phone Save button and the receipt can occupy the same screen area.
  await page.mouse.move(0,0);
  await page.locator('#plan_notice').waitFor({state:'hidden'});
  await layout(390,844,'phone-plans-calendar');
  await layout(320,640,'small-phone-plans-calendar');
  await layout(798,684,'tablet-plans-calendar');
  await layout(1366,840,'desktop-plans-calendar');
  const task=await page.locator(day(dates[8])+' [data-plan-task]').getAttribute('data-plan-task');
  assert.match(await page.locator(item(task)).innerText(),/Future G02/);
  await tap(item(task)+' .pv-open');
  await more('Link planned group');
  assert.equal(await page.locator('.plan-summary').count(),2);
  await set('.plan-body select',g01);
  await press('.plan-actions','Preview');
  await press('.plan-actions','Confirm assignment');
  await dialog.waitFor({state:'hidden'});
  await until('Array.from(document.querySelectorAll(".pv-slots .pv-group")).filter(g=>g.textContent==="G01").length===3',
    'shared assignment');

  // Move the task by dragging its card, then exercise the revision-bound Undo.
  const card=page.locator(item(task));
  assert.ok(await card.evaluate(n=>n.draggable));
  await card.dragTo(page.locator(day(dates[9])));
  await page.locator(day(dates[9])+' '+item(task)).waitFor();
  await page.locator('#plan_notice').filter({hasText:'Moved to'}).waitFor();
  assert.equal(await card.getAttribute('data-cue'),'plan');
  assert.match(await card.innerText(),/14:30/);
  await press('#plan_notice','Undo');
  await page.locator(day(dates[8])+' '+item(task)).waitFor();
  await page.locator('#plan_notice').filter({hasText:'Move undone'}).waitFor();
  assert.equal(await card.getAttribute('data-cue'),'plan');
  await tap(item(task)+' .pv-open');
  await more('Schedule history');
  await page.locator('.plan-log').nth(3).waitFor();
  assert.match(await page.locator('.plan-body').innerText(),/Undid move/);
  await backdrop();
  await dialog.waitFor({state:'hidden'});
  await tap(item(task)+' [data-plan-task]');
  await page.locator(item(task)+'.pv-completed').waitFor();
  assert.equal(await card.evaluate(n=>n.draggable),false);
  await tap('[data-plan-select]');
  await tap(item(task)+' .pv-open');
  await tap(completed);
  assert.equal(await card.count(),0);
  assert.equal(await page.locator('.pv-count').textContent(),'0 selected');
  await tap('[data-plan-range-toggle]');
  await press('.pv-bulk','Select range');
  assert.equal(await page.locator('.pv-selected').count(),2);
  await tap('[data-plan-select]');
  await list('plan');
  assert.equal(await card.count(),0);
  assert.match(await page.locator('#plans_view').innerText(),/1 of 3 completed/);
  await tap('.pv-list-head:has-text("1 of 3 completed") .pv-more summary');
  await press('.pv-list-head','Duplicate visible');
  assert.equal(await page.locator('.pe-row').count(),2);
  await click('pe-cancel');
  await list('date');
  assert.equal(await card.count(),0);
  await tap(completed);
  await tap(view('calendar'));
  await tap(item(task)+' [data-plan-task]');
  await page.locator(item(task)+'.pv-pending').waitFor();

  // A range can include unrelated plans. Copy those items into one new plan.
  await tap('[data-plan-select]');
  await tap('[data-plan-range-toggle]');
  await press('.pv-bulk','Select range');
  assert.equal(await page.locator('.pv-selected').count(),3);
  await press('.pv-bulk','Duplicate');
  assert.ok(!await page.locator('#pe-combine').isChecked());
  await click('pe-combine');
  await fill('pe-start',dates[1]);
  await click('pe-details');
  await tap('#pe-preview');
  assert.equal(await page.locator('.pe-compare').count(),3);
  await commit(7);
  await tap('[data-plan-select]');
  await list('plan');
  assert.equal(await page.locator('.pv-block').count(),3);
  await tap(view('calendar'));
  await tap('[data-plan-weeks="4"]');
  const fourWeeks=await planDays();
  assert.equal(fourWeeks.length,28);
  assert.deepEqual(fourWeeks.slice(0,14),dates);
  assert.equal(Date.parse(fourWeeks.at(-1))-Date.parse(fourWeeks[0]),27*86400000);
  await layout(320,640,'small-phone-plans-four-weeks');
  await layout(1366,840,'desktop-plans-four-weeks');
  await list('date');
  await page.reload();
  await until(count(7),'reload starts on Cultures');
  await openGroup('G01');
  assert.equal(await page.locator('#details .history-list').innerText(),history);
  await click('tab_plans');
  await page.locator(view('list')+'[aria-pressed=true]').waitFor();
  await page.locator('[data-plan-grouping=date][aria-pressed=true]').waitFor();
  // Bulk preview should identify the same unnamed destination as the editor.
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Edit');
  await set(row(1,'kind'),'passage');
  await click('pe-another');
  await set(row(2,'kind'),'feed');
  const target=await page.locator(row(2,'group')+' option:checked').textContent();
  assert.equal(target,'Destination 1 · G01 · '+today+' · planned');
  await click('pe-preview');
  assert.equal(await page.locator('.pe-compare').nth(1).locator('.pe-summary strong').textContent(),
    'Medium change · '+target);
  await click('pe-cancel');

  // One pending item, updated, canceled and restored without creating History.
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Edit');
  await set(row(1,'notes'),'List edit');
  await commit(7);
  await page.locator(item(single)+' .pv-open[title*="List edit"]').waitFor();
  await tap(item(single)+' .pv-open');
  await more('Cancel item');
  await set('.plan-body .plan-field input','Changed plans');
  await press('.plan-actions','Cancel item');
  await dialog.waitFor({state:'hidden'});
  await until(count(6),'canceled item hidden by default');
  await tap(canceled);
  await page.locator(item(single)+'.pv-canceled').waitFor();
  await tap(view('calendar'));
  assert.ok(await page.locator(item(single)+'.pv-canceled').isVisible());
  await tap(canceled);
  await list('plan');
  assert.equal(await page.locator(item(single)).count(),0);
  await tap(canceled);
  await list('date');
  await tap(item(single)+' .pv-open');
  await press('.plan-actions','Restore');
  await dialog.waitFor({state:'hidden'});
  await page.locator(item(single)+'.pv-pending').waitFor();
  await tap(item(single)+' .pv-open');
  await more('Schedule history');
  await page.locator('.plan-body').getByText('Changed plans',{exact:true}).waitFor();
  await press('.plan-head','Close');
  await tap(view('calendar'));
  assert.ok(await page.locator('[data-plan-weeks="4"][aria-pressed=true]').isVisible());
  assert.deepEqual(await planDays(),fourWeeks);
  await tap('[data-plan-weeks="2"]');
  assert.deepEqual(await planDays(),dates);
  assert.ok(await page.locator(day(today)+' '+item(single)).isVisible());

  // Draft duplication preserves all selected dates and the placeholder
  // reference. Each saved task is independent, even within the same plan.
  const a=dates[1], b=dates[10];
  await tap(day(a)+' .pv-day-head');
  await page.click('#pe-advanced');
  await set(row(1,'kind'),'task');
  await set(row(1,'title'),'Check calendar');
  await set(row(1,'notes'),'First notes');
  await tap('.pe-more summary');
  await tap('[name=show_time]');
  await set(row(1,'time'),'12:30');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'g01');
  assert.match(await page.locator('.pe-label-status').textContent(),/Cultures.*different label/);
  await set(row(1,'planned_label'),'Shared draft');
  await tap('.pe-dates-toggle');
  assert.deepEqual(await page.locator('.pe-month-grid > span').allTextContents(),['Su','Mo','Tu','We','Th','Fr','Sa']);
  const firstDay=page.locator('.pe-month-grid [data-pe-date]').first();
  const firstDate=await firstDay.getAttribute('data-pe-date');
  assert.equal(await firstDay.evaluate(b=>b.style.gridColumnStart),String(new Date(firstDate).getUTCDay()+1));
  if (a.slice(0,7)!==b.slice(0,7)) await tap('.pe-month-next');
  await tap('[data-pe-date="'+b+'"]');
  assert.equal(await page.locator('#pe-save').textContent(),'Save 2 items');
  await layout(1366,890,'desktop-plans-multidate');
  await layout(320,670,'phone-plans-multidate');
  await layout(798,760,'tablet-plans-multidate');
  await tap('.pe-dates-toggle');
  await tap('.pe-duplicate');
  assert.equal(await page.locator('#pe-save').textContent(),'Save 4 items');
  for (const name of ['kind','title','notes','day','time'])
    assert.equal(await value(row(2,name)),await value(row(1,name)));
  assert.match(await value(row(2,'group')),/^draft:/);
  await set(row(2,'group'),'new');
  await set(row(2,'planned_label'),' shared DRAFT ');
  assert.equal(await page.locator('.pe-new [aria-invalid=true]').count(),2);
  assert.match(await page.locator(row(2,'planned_label')).evaluate(input=>input.validationMessage),/New in this plan/);
  await click('pe-save');
  assert.ok(await dialog.isVisible());
  await set(row(2,'group'),await page.locator(row(2,'group')+' optgroup option').first().getAttribute('value'));
  await set(row(2,'title'),'Another task');
  await tap('.pe-row:nth-child(2) [data-pe-remove="'+a+'"]');
  assert.equal(await value(row(2,'day')),b);
  assert.equal(await value(row(1,'day')),a);
  assert.equal(await page.locator('#pe-save').textContent(),'Save 3 items');
  await commit(10);
  const checkId=date=>page.locator(day(date)+' [data-plan-item]').filter({hasText:'Check calendar'}).getAttribute('data-plan-item');
  const other=await checkId(b);
  const first=await checkId(a);
  assert.notEqual(first,other);
  await tap(item(first)+' [data-plan-task]');
  await page.locator(item(first)+'.pv-completed').waitFor();
  assert.ok(await page.locator(item(other)+'.pv-pending').isVisible());
  await tap(day(today)+' .pv-day-head');
  await page.click('#pe-advanced');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'Shared draft');
  assert.match(await page.locator('.pe-label-status').textContent(),/already in use.*Planned groups/);
  await click('pe-cancel');

  // Only the last pending reference releases the shared name.
  const remaining=await page.locator(day(b)+' [data-plan-item]').filter({hasText:'Shared draft'})
    .evaluateAll(cards=>cards.map(card=>card.dataset.planItem));
  assert.equal(remaining.length,2);
  for (const id of remaining) {
    await tap(item(id)+' [data-plan-task]');
    await page.locator(item(id)+'.pv-completed').waitFor();
  }
  await tap(day(today)+' .pv-day-head');
  await page.click('#pe-advanced');
  await set(row(1,'group'),'new');
  await set(row(1,'planned_label'),'SHARED DRAFT');
  assert.match(await page.locator('.pe-label-status').textContent(),/Label available/);
  await click('pe-cancel');
  for (const id of remaining) {
    await tap(item(id)+' [data-plan-task]');
    await page.locator(item(id)+'.pv-pending').waitFor();
  }

  // The short list never replaces a less common kind in an existing schedule.
  await tap(day(today)+' .pv-day-head');
  await page.click('#pe-advanced');
  await tap('.pe-kind-toggle');
  await set(row(1,'kind'),'treat');
  await commit(11);
  await tap(day(today)+' .pv-open[title*="Treat"]');
  await press('.plan-actions','Edit');
  assert.equal(await value(row(1,'kind')),'treat');
  await tap('.pe-kind-toggle');
  assert.equal(await value(row(1,'kind')),'treat');
  await click('pe-cancel');

  // Renaming the plan revises both siblings, including the completed task.
  // Wait for the background view to refresh while its original dialog stays open.
  const second=await openTab();
  await second.page.locator('#inventory_page').waitFor();
  await second.click('tab_plans');
  for (const [id,action,where,status] of [[other,'Complete task','.plan-actions','pending'],
      [first,'Reopen task','.plan-actions','completed']]) {
    await tap(item(id)+' .pv-open');
    await second.tap(item(other)+' .pv-open');
    await second.press('.plan-actions','Edit');
    await second.fill('pe-name','Changed '+status);
    await commit(11,second);
    await page.locator(item(id)+' .pv-open[title*="Changed '+status+'"]').waitFor();
    await press(where,action);
    await page.locator('#plan_error').waitFor();
    assert.match(await page.locator('#plan_error').textContent(),/Check calendar.*changed.*Reopen it in Plans/);
    await press('.plan-head','Close');
    assert.ok(await page.locator(item(id)+'.pv-'+status).isVisible());
  }

  // Advance the lab clock without changing the browser's clock or the database.
  await tap('[data-plan-print=today]');
  const result=await page.evaluate(async ({today,b,other,single})=>{
    const tick=(today,now)=>Shiny.shinyapp.dispatchMessage(JSON.stringify({custom:{'cultr-plan-clock':{today,now}}}));
    const card=id=>document.querySelector('[data-plan-item="'+id+'"]');
    const late=id=>!!card(id)?.querySelector('.pv-late');
    await tick(today,'23:59');
    const dateOnly=late(single);
    await tick(b,'12:30');
    const current=document.querySelector('[data-plan-day][aria-current=date]');
    const rollover=late(single) && current.dataset.planDay===b;
    const badge=document.getElementById('plans_count').textContent===current.querySelectorAll('.pv-pending').length+' today';
    const due=late(other), printed=!!document.querySelector('.pp-row[data-id="'+other+'"]');
    await tick(b,'12:31');
    const overdue=late(other), before=card(other);
    await tick(b,'12:32');
    const unchanged=before===card(other);
    await tick(b,'12:29');
    return {dateOnly,rollover,printed,badge,due,overdue,unchanged,rewound:late(other)};
  },{today,b,other,single});
  assert.deepEqual(result,{dateOnly:false,rollover:true,printed:true,badge:true,
    due:false,overdue:true,unchanged:true,rewound:false});
  await click('pp-close');

  // View plans should find the saved item even when it is many weeks away.
  const future=new Date(Date.parse(dates[6])+56*86400000).toISOString().slice(0,10);
  await page.setViewportSize({width:360,height:560});
  async function scheduleTask(title,date) {
    await click('tab_cultures');
    await page.locator('#inventory_page').waitFor();
    await openGroup('G01');
    await tap('#details [data-schedule]');
    await page.click('#pe-advanced');
    await set(row(1,'kind'),'task');
    await set(row(1,'title'),title);
    if (date) await set(row(1,'day'),date);
    else await tap('.pe-clear');
    await click('pe-save');
    await press('#plan_notice','View plans');
    const focus=page.locator('[data-plan-open]:focus');
    assert.match(await focus.innerText(),new RegExp(title));
    assert.ok(await focus.evaluate(n=>{
      const box=n.getBoundingClientRect();
      return box.top>=0 && box.bottom<=innerHeight;
    }),'Saved item is in the viewport');
  }
  await scheduleTask('Future review',future);
  const savedWeek=await planDays();
  assert.equal(savedWeek[6],future);
  await click('tab_cultures');
  await click('tab_plans');
  assert.deepEqual(await planDays(),savedWeek);
  await list('culture');
  await scheduleTask('Unscheduled review');
  assert.ok(await page.locator('[data-plan-grouping=culture][aria-pressed=true]').isVisible());
  await tap(view('calendar'));
  assert.deepEqual(await planDays(),savedWeek);

  // The former label must be flagged as soon as it is typed, before blur or save.
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  await tap('#group_header .more-actions summary');
  await tap('#action_split_group');
  await fill('retained_label','G02');
  await click('save_record');
  await page.locator('#details').getByRole('heading',{name:'G02',exact:true}).waitFor();
  await tap('#details [data-schedule]');
  await page.click('#pe-advanced');
  await page.locator(row(1,'group')+' option:checked').filter({hasText:/^G02$/}).waitFor({state:'attached'});
  await set(row(1,'kind'),'passage');
  await set(row(1,'group'),'new');
  for (const [field,unused] of [['planned_label','G03'],['destination_label','G04']]) {
    const input=page.locator(row(1,field));
    const status=page.locator('.pe-new:has([name='+field+']) .pe-label-status');
    await input.fill(' g01 ');
    assert.match(await status.textContent(),/Cultures.*different label/);
    assert.equal(await input.getAttribute('aria-invalid'),'true');
    await input.fill(unused);
    assert.equal(await input.getAttribute('aria-invalid'),'false');
  }
  await click('pe-cancel');
}
