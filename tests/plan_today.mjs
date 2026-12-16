import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'plan-today', async ({page,click,tap,press,change,fill,screenshot}) => {
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  const find=s=>page.locator(s);
  const rows=find('.pv-today .pv-item');
  const badge=n=>find('#plans_count').filter({hasText:n+' today'}).waitFor();
  const modal=find('#shiny-modal');
  const closed=()=>modal.waitFor({state:'detached'});
  const cancel=async()=>{await tap('.modal-footer [data-dismiss=modal]');await closed();};
  await badge(7);
  const today=await find('[data-plan-day][aria-current=date]').getAttribute('data-plan-day');
  const yesterday=await page.evaluate(day=>window.cultrDates.add(day,-1),today);
  await click('plans_count');
  assert.equal(await rows.count(),7);
  assert.equal(await rows.locator('[data-plan-record]').count(),4);
  assert.equal(await rows.filter({hasText:/Unassigned|Planned/}).locator('[data-plan-record]').count(),0);
  assert.match(await find('.pv-today-start').innerText(),/Record observations \(2\).*first observation per group/is);
  await screenshot('plans-today');
  for (const width of [920,750,555,320]) {
    await page.setViewportSize({width,height:740});
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
    assert.ok(await rows.evaluateAll(items=>items.every(i=>i.scrollWidth<=i.clientWidth+1)));
  }
  await screenshot('plans-today-phone');
  // Tasks stay separate from records. Clicking Record skips the item dialog.
  await tap('.pv-today [data-plan-task]');
  await badge(6);
  assert.equal(await rows.count(),6);
  await rows.filter({hasText:'Treat'}).locator('[data-plan-record]').click();
  await modal.locator('#treatment').waitFor();
  assert.equal(await find('#plan_dialog').isVisible(),false);
  await cancel();
  await press('.pv-today','Back to Plans');
  // The list for Today includes all pending items, even with a saved filter.
  await tap('[data-plan-view=list]');
  await tap('[data-plan-grouping=date]');
  await tap('[data-plan-filters]');
  await tap('[data-plan-filter^="group:"]');
  await click('plans_count');
  assert.equal(await rows.count(),6);
  await click('tab_plans');
  assert.match(await find('[data-plan-filters]').innerText(),/Filters \(1\)/);
  await press('#plans_view','Clear filters');

  const past=find('.pv-block').filter({hasText:yesterday});
  const scheduled=async title=>{
    await past.locator('.pv-open').filter({hasText:title}).click();
    await press('#plan_dialog','Record now');
    await modal.locator('.plan-date-hint').waitFor();
  };
  const useDay=modal.locator('.plan-date-hint [data-performed-day]');
  const performed=modal.locator('#performed_day input');
  await scheduled('Treat');
  assert.match(await modal.locator('.plan-date-hint').innerText(),new RegExp(yesterday+'.*14:30.*'+today,'s'));
  assert.equal(await performed.inputValue(),today);
  await tap('#performed_mode > summary');
  await change('#performed_clock','12:23');
  await useDay.click();
  assert.equal(await performed.inputValue(),yesterday);
  assert.equal(await find('#performed_clock').inputValue(),'12:23');
  assert.equal(await useDay.isVisible(),false);
  await cancel();
  await scheduled('Register group');
  assert.equal(await find('#start_unknown').isChecked(),true);
  await useDay.click();
  await performed.waitFor();
  assert.equal(await performed.inputValue(),yesterday);
  assert.equal(await find('#performed_mode').evaluate(el=>el.open),false);
  await cancel();

  // Using the planned day keeps the exact pending Feed selected.
  const feed=past.locator('.pv-open').filter({hasText:'Medium change'});
  const feedId=await feed.getAttribute('data-plan-open');
  await feed.click();
  await press('#plan_dialog','Record now');
  await tap('.quick-scheduled [data-performed-day]');
  assert.equal(await performed.inputValue(),yesterday);
  assert.equal(await modal.locator('.quick-link[data-kind=feed] input').isChecked(),true);
  await click('save_record');
  await closed();
  await click('tab_plans');
  await tap('[data-plan-past]');
  await find('.pv-completed[data-plan-item="'+feedId+'"]').waitFor();

  // One observation per distinct group, in the order shown. A later
  // observation for the same group must remain available for individual entry.
  await click('plans_count');
  await tap('[data-plan-observations]');
  const current=modal.locator('.quick-nav strong');
  await current.filter({hasText:'G02'}).waitFor();
  assert.equal(await modal.locator('.quick-tabs button').count(),2);
  await fill('confluence_pct','25');
  await click('quick_next');
  await current.filter({hasText:'G01'}).waitFor();
  await fill('confluence_pct','35');
  await click('save_record');
  await closed();
  await badge(4);
  assert.equal(await rows.count(),4);
  assert.equal(await rows.filter({hasText:'09:00'}).count(),0);
  const later=rows.filter({hasText:'10:00'});
  await later.locator('[data-plan-record]').click();
  await current.filter({hasText:'G01'}).waitFor();
  await fill('confluence_pct','45');
  await click('save_record');
  await closed();
  await badge(3);
  assert.equal(await later.count(),0);

  // A shared unassigned item can be offered on both panels, but only
  // one recorded observation can complete it. Focus the duplicate picker.
  await click('tab_cultures');
  await find('.culture-card [data-quick-action=observe]').first().click();
  await current.waitFor();
  const first = await current.innerText();
  const other = modal.locator('#quick_observe_link');
  const selectUnassigned = async () => {
    await find('#confluence_pct').press('Home');
    await tap('.quick-details > summary');
    const id = await other.locator('option').filter({hasText:'Unassigned'}).getAttribute('value');
    await other.selectOption(id);
    await tap('.quick-details > summary');
  };
  await selectUnassigned();
  await click('quick_next');
  const second = await current.innerText();
  await selectUnassigned();
  await click('quick_prev');
  await click('save_record');
  await find('#record-error').filter({hasText:'already selected for '+first}).waitFor();
  assert.equal(await current.innerText(),second);
  assert.ok(await other.evaluate(el=>el===document.activeElement));
  await badge(3);
  // Feed alone ignores the hidden observation selection.
  await find('#quick_feed').check();
  await tap('.confluence-clear');
  await click('save_record');
  await closed();
  await badge(2);
  assert.deepEqual(errors,[]);
  console.log('PASS: today list, date shortcuts, scheduled observations and duplicate link checks.');
});
