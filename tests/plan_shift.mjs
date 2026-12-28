// The displayed week begins on Sunday.
import assert from 'node:assert/strict';

export async function exercisePlanShift({page,click,fill,until,tap,press,set,screenshot,openGroup}) {
  const dialog = page.locator('#plan_dialog');
  const previewRows = page.locator('.plan-shift-row');
  const action = label => press('.plan-actions',label);
  const row = (n,name) => '.pe-row:nth-child('+n+') [name="'+name+'"]';
  const card = title => '.pv-open[title*="'+title+'"]';
  const day = index => '[data-plan-day="'+dates[index]+'"]';
  const stamp = index => dates[index]+' '+new Date(dates[index]+'T12:00:00Z').toLocaleDateString('en-US',
    {weekday:'short',timeZone:'UTC'});
  async function schedule(entries,total) {
    await tap('#details [data-schedule]');
    await page.click('#pe-advanced');
    await fill('pe-name','Weekly review');
    await tap('.pe-more summary');
    await tap('[name=show_time]');
    for (const [index,[title,date,time]] of entries.entries()) {
      if (index) await click('pe-another');
      await set(row(index+1,'kind'),'task');
      await set(row(index+1,'title'),title);
      await set(row(index+1,'day'),dates[date] || '');
      if (time) await set(row(index+1,'time'),time);
    }
    await click('pe-save');
    await dialog.waitFor({state:'hidden'});
    await until('document.querySelectorAll("[data-plan-item]").length==='+total,'saved tasks');
  }
  async function preview(title,days) {
    await tap(card(title));
    await action('More actions');
    await press('#plan_more_panel','Postpone from here');
    assert.equal(await page.locator('#shift_days').inputValue(),'1');
    const plan = await dialog.locator('.plan-body > strong').innerText();
    await fill('shift_days',String(days));
    await fill('shift_reason','Review postponed');
    await action('Preview');
    await previewRows.first().waitFor();
    assert.equal(await dialog.locator('.plan-change-head h3').innerText(),plan);
    return plan;
  }
  async function capture(width,height,file) {
    await page.setViewportSize({width,height});
    assert.ok(await dialog.evaluate(n=>n.scrollWidth<=n.clientWidth+1),'preview fits at '+width);
    await screenshot(file);
  }

  await until('document.querySelectorAll("[data-plan-day]").length===14','calendar');
  await openGroup('G01');
  const dates=await page.locator('[data-plan-day]').evaluateAll(days=>days.map(n=>n.dataset.planDay));
  const history=await page.locator('#details .history-list').innerText();
  const tasks=[
    ['Earlier date',3],['Any time Thursday',4],['Morning review',4,'08:00'],
    ['Review notes',4,'14:30'],['Send reminder',4,'17:00'],['Follow up',7],
    ['Already done',8],['Unscheduled task',null]
  ];
  await schedule(tasks,tasks.length);
  // Identical plan names and groups must not merge the affected sets.
  await schedule([['Separate plan',8]],tasks.length+1);
  await click('tab_plans');
  const done=await page.locator(card('Already done')).getAttribute('data-plan-open');
  await tap('[data-plan-task="'+done+'"]');
  await page.locator('[data-plan-item="'+done+'"].pv-completed').waitFor();
  const original=await page.locator(card('Review notes')).getAttribute('data-plan-open');

  // Date-only anchors include the full day. Closing the preview changes nothing.
  assert.match(await preview('Any time Thursday',1),/^Weekly review · [a-f0-9]{8}$/);
  assert.equal(await previewRows.count(),5);
  await tap('.plan-head button');
  assert.ok(await page.locator(day(4)+' '+card('Any time Thursday')).isVisible());
  assert.ok(await page.locator(day(7)+' '+card('Follow up')).isVisible());

  // A timed anchor excludes earlier times and date-only tasks on that day.
  await preview('Review notes',1);
  assert.equal(await previewRows.count(),3);
  await action('Back');
  await fill('shift_days','2');
  await fill('shift_reason','Review postponed');
  await action('Preview');
  await previewRows.first().waitFor();
  const entries=await previewRows.allInnerTexts();
  assert.equal(entries.length,3);
  for (const [title,date,time] of tasks.slice(3,6)) {
    const entry=entries.find(s=>s.includes(title));
    assert.ok(entry && entry.includes(stamp(date)) && entry.includes(stamp(date+2)),title+' dates');
    if (time) assert.ok(entry.includes(time),title+' time');
  }
  await capture(320,640,'phone-plan-shift-preview');
  await capture(1280,860,'plan-shift-preview');
  await action('Confirm shift');
  await dialog.waitFor({state:'hidden'});
  await page.locator('#plan_notice').filter({hasText:'3 items postponed · +2 days'}).waitFor();
  assert.equal(await page.locator(day(6)+' '+card('Review notes')).getAttribute('data-plan-open'),original);
  for (const [title,date,time] of [...tasks,['Separate plan',8]]) {
    const moved=['Review notes','Send reminder','Follow up'].includes(title);
    const container=date==null?'.pv-list':day(date+(moved?2:0));
    const text=await page.locator(container+' '+card(title)).getAttribute('title');
    assert.ok(text && (!time || text.includes(time)),title+' retained its expected date and time');
  }
  await tap(card('Review notes'));
  await action('More actions');
  await press('#plan_more_panel','Schedule history');
  const log=await page.locator('.plan-log').first().innerText();
  assert.match(log,/Review postponed/);
  assert.ok(log.includes(stamp(4)) && log.includes(stamp(6)),'previous and new schedule in history');
  await tap('.plan-head button');
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  assert.equal(await page.locator('#details .history-list').innerText(),history);

  // A different plan can end the group between the old and proposed dates.
  for (const [kind,index] of [['feed',10],['end',11]]) {
    await tap('#details [data-schedule]');
    await page.click('#pe-advanced');
    if (kind==='end') await tap('.pe-kind-toggle');
    await set(row(1,'kind'),kind);
    await set(row(1,'day'),dates[index]);
    if (kind==='end') await set(row(1,'amount_quantity'),'5');
    await click('pe-save');
    await dialog.waitFor({state:'hidden'});
    await page.locator(day(index)+' [data-plan-item]').waitFor({state:'attached'});
  }
  await click('tab_plans');
  await preview('Medium change',2);
  assert.equal(await previewRows.count(),1);
  const warning=await dialog.locator('.record-warning').innerText();
  assert.ok(warning.includes('uses all vessels') && warning.includes(dates[11]) && warning.includes(dates[12]));
  await action('Confirm shift');
  await dialog.waitFor({state:'hidden'});
  await page.locator(day(12)+' '+card('Medium change')).waitFor();
}
