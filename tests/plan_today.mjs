import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'plan-today', async ({page,click,tap,press,change,fill,screenshot,openGroup}) => {
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  const find=s=>page.locator(s);
  const modal=find('#shiny-modal');
  const rows=find('.pv-today > .pv-list .pv-item');
  const earlier=find('[data-plan-earlier]');
  const queue=()=>modal.locator('.quick-entry').evaluate(form=>JSON.parse(form.dataset.quick).groups.map(g=>g.scheduled));
  const observationIds=where=>where.locator('.pv-open').filter({hasText:'Observation'})
    .evaluateAll(nodes=>nodes.map(n=>n.dataset.planOpen));
  const badge=n=>find('#plans_count').filter({hasText:n+' today'}).waitFor();
  const closed=()=>modal.waitFor({state:'detached'});
  const cancel=async()=>{await tap('.modal-footer [data-dismiss=modal]');await closed();};
  await badge(7);
  const today=await find('[data-plan-day][aria-current=date]').getAttribute('data-plan-day');
  const yesterday=await page.evaluate(day=>window.cultrDates.add(day,-1),today);
  // The date drives an automatic link even after a copy. The displayed
  // source and copied values stay put when the link follows a different day.
  await openGroup('G01');
  await click('action_treat');
  await tap('#use_planned');
  await page.waitForFunction(()=>document.querySelector('#treatment').value==='First marker');
  const original=await find('#planned_choice').inputValue();
  await change('#performed_day input',yesterday);
  const earlierKey=await find('#planned_choice').inputValue();
  assert.ok(earlierKey && earlierKey!==original);
  assert.ok((await find('.plan-copy-from').innerText()).includes(today));
  assert.equal(await find('#treatment').inputValue(),'First marker');
  await click('save_record');
  assert.equal(await find('#plan_link').inputValue(),earlierKey.split(':')[0]);
  assert.ok((await find('.plan-copy-source').innerText()).includes(today));
  await click('edit_record');
  await cancel();
  await click('back_to_cultures');
  // View a move hidden by Overdue, then undo it from the same notice.
  await click('tab_plans');
  const previous=find('[data-plan-day="'+yesterday+'"]');
  if (!await previous.count()) await tap('[data-plan-nav="0"]');
  await tap('[data-plan-filters]');
  await find('.pv-attention').getByText('Overdue').click();
  await tap('[data-plan-filters]');
  const move=previous.locator('.pv-item').filter({hasText:'Medium change'});
  const tomorrow=find('.pv-day[aria-current=date] + .pv-day');
  await move.dragTo(tomorrow);
  await press('#plan_notice','View');
  assert.match(await tomorrow.locator('[data-cue=plan]').innerText(),/Medium change/);
  await press('#plan_notice','Undo');
  await move.waitFor();
  await click('plans_count');
  assert.equal(await rows.count(),7);
  assert.equal(await rows.locator('[data-plan-record]').count(),4);
  assert.equal(await rows.filter({hasText:/Unassigned|Planned/}).locator('[data-plan-record]').count(),0);
  assert.match(await find('.pv-today-start').innerText(),/Record observations \(2\).*G02 08:00 · G01 09:00.*first observation per group/is);
  assert.equal(await earlier.innerText(),'Earlier (6)');
  assert.equal(await earlier.getAttribute('aria-expanded'),'false');
  await tap('[data-plan-assign]');
  assert.equal(await find('.plan-head h2').innerText(),'Assign group');
  await press('#plan_dialog','Close');
  await tap('[data-plan-link]');
  assert.equal(await find('.plan-head h2').innerText(),'Link planned group');
  await press('#plan_dialog','Close');
  await screenshot('plans-today');
  for (const width of [920,750,555,320]) {
    await page.setViewportSize({width,height:740});
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
    assert.ok(await rows.evaluateAll(items=>items.every(i=>i.scrollWidth<=i.clientWidth+1)));
  }
  await screenshot('plans-today-phone');
  await earlier.click();
  const prior=find('.pv-earlier');
  assert.equal(await prior.locator('.pv-item').count(),6);
  assert.match(await prior.locator('.pv-today-start').innerText(),/G01 08:00 · G02 09:00/);
  const priorIds=await observationIds(prior);
  await prior.locator('[data-plan-observations]').click();
  assert.deepEqual(await queue(),[priorIds[0],priorIds[2]]);
  await cancel();
  await earlier.click();
  // Only an assigned group has History. Returning from any group tab
  // restores Today's list at the same position.
  await rows.locator('.pv-open').filter({hasText:'Future group'}).click();
  assert.equal(await find('.plan-group-history').count(),0);
  await press('#plan_dialog','Close');
  const linked=rows.locator('.pv-open').filter({hasText:'G02'}).first();
  await linked.click();
  const position=await page.evaluate(()=>scrollY);
  await tap('.plan-group-history');
  await find('#group_header h2').filter({hasText:'G02'}).waitFor();
  assert.match(await find('#back_to_cultures').innerText(),/Plans/);
  assert.equal(await find('#plan_dialog').isVisible(),false);
  await click('group_lineage');
  await find('#lineage_page').waitFor();
  await click('back_to_cultures');
  await linked.waitFor();
  assert.equal(await page.evaluate(()=>scrollY),position);
  // Tasks stay separate from records. Clicking Record skips the item dialog.
  await tap('.pv-today [data-plan-task]');
  await badge(6);
  assert.equal(await rows.count(),6);
  await find('#plan_notice').getByRole('button',{name:'View',exact:true}).waitFor();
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
  const batch=find('[data-plan-observations]');
  assert.equal(await batch.count(),0); // One visible group, even with duplicate observations.
  await press('#plans_view','Clear filters');
  assert.equal(await batch.count(),1);
  assert.equal(await batch.getAttribute('data-plan-observations'),yesterday);
  await tap('[data-plan-select]');
  assert.equal(await batch.count(),0);
  await tap('[data-plan-select]');
  await tap('[data-plan-grouping=plan]');
  assert.equal(await batch.count(),0);
  await tap('[data-plan-grouping=date]');
  await find('.pv-completed .pv-open').filter({hasText:'Review images'}).click();
  assert.equal(await find('#plan_dialog').getByRole('button',{name:'View record'}).count(),0);
  await press('#plan_dialog','Close');

  const past=find('.pv-block').filter({hasText:yesterday});
  const scheduled=async title=>{
    await past.locator('.pv-open').filter({hasText:title}).click();
    await press('#plan_dialog','Record now');
    await modal.locator('.plan-transfer').waitFor();
  };
  const useDay=modal.locator('.plan-date-hint [data-performed-day], .plan-use-date');
  const performed=modal.locator('#performed_day input');
  await scheduled('Treat');
  assert.ok(await modal.locator('#use_planned').isHidden());
  assert.ok(await modal.locator('.plan-on-save').isChecked());
  assert.equal(await modal.locator('.plan-date-hint').count(),0);
  assert.equal(await find('#planned_choice').inputValue(),earlierKey);
  assert.match(await find('#planned_choice option:checked').innerText(),new RegExp(yesterday+'.*14:30.*Daily checks'));
  assert.equal(await performed.inputValue(),today);
  await tap('#performed_mode > summary');
  await change('#performed_clock','12:23');
  await useDay.click();
  assert.equal(await performed.inputValue(),yesterday);
  assert.equal(await find('#performed_clock').inputValue(),'12:23');
  assert.equal(await useDay.isVisible(),false);
  await cancel();
  await scheduled('Register group');
  // The unnamed placeholder remains linkable but has no entries to copy.
  assert.ok(await modal.locator('.plan-on-save').isChecked());
  assert.equal(await modal.locator('#use_planned').count(),0);
  assert.match(await modal.locator('.plan-date-hint').innerText(),new RegExp(yesterday));
  assert.doesNotMatch(await modal.locator('.plan-transfer-detail').innerText(),/\d{4}-\d{2}-\d{2}/);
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
  const hint=modal.locator('.quick-scheduled');
  await hint.waitFor();
  assert.ok(await hint.evaluate(e=>e.nextElementSibling.matches('.quick-reading')));
  assert.ok((await hint.innerText()).includes(yesterday));
  const feedLink=modal.locator('.quick-link[data-kind=feed]');
  assert.equal(await feedLink.getAttribute('data-plan'),feedId);
  await find('#quick_feed').uncheck();
  assert.ok(await hint.isHidden());
  await find('#quick_feed').check();
  const feedPicker=modal.locator('#quick_feed_link');
  await feedPicker.selectOption('');
  assert.ok(await hint.isHidden());
  await feedPicker.selectOption(feedId);
  await tap('.quick-scheduled [data-performed-day]');
  assert.equal(await performed.inputValue(),yesterday);
  assert.ok(!(await hint.innerText()).includes(yesterday));
  assert.equal(await feedLink.getAttribute('data-plan'),feedId);
  await click('save_record');
  await closed();
  await click('tab_plans');
  await tap('[data-plan-past]');
  await find('.pv-completed[data-plan-item="'+feedId+'"]').waitFor();

  // The overdue heading takes only the first eligible observation for each
  // visible group. Backdating is explicit and carries to untouched groups.
  const overdue=past.locator('.pv-pending .pv-open').filter({hasText:'Observation'});
  const ids=await overdue.evaluateAll(nodes=>nodes.map(n=>n.dataset.planOpen));
  assert.equal(ids.length,3);
  const current=modal.locator('.quick-nav strong');
  assert.match(await batch.innerText(),/Record observations \(2\)/);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await batch.evaluate(el=>el.scrollIntoView({block:'center'}));
  await screenshot('plans-overdue-phone');
  await batch.click();
  await current.filter({hasText:'G01'}).waitFor();
  assert.deepEqual(await queue(),[ids[0],ids[2]]);
  assert.equal(await performed.inputValue(),today);
  const previousDay=modal.locator('.previous-day');
  assert.equal(await previousDay.getAttribute('data-performed-day'),yesterday);
  assert.ok(await previousDay.isHidden());
  // Two items have the same time, plan and group. Only matching labels need IDs.
  assert.ok((await hint.innerText()).includes(ids[0].slice(0,8)));
  await tap('#performed_mode > summary');
  await change('#performed_clock','11:30');
  await tap('.quick-scheduled [data-performed-day]');
  assert.equal(await performed.inputValue(),yesterday);
  assert.equal(await find('#performed_clock').inputValue(),'11:30');
  assert.match(await hint.innerText(),/Planned for 08:00/);
  assert.ok(await hint.locator('button').isHidden());
  // A mistyped date must not remove the only shortcut back to the planned day.
  for (const invalid of ['', '2026-02-31']) {
    await performed.fill(invalid);
    await performed.blur();
    assert.ok((await hint.innerText()).includes(yesterday));
    assert.ok(await previousDay.isHidden());
    await hint.getByText('Use date').click();
    assert.equal(await performed.inputValue(),yesterday);
    assert.equal(await find('#performed_clock').inputValue(),'11:30');
    assert.ok(await hint.locator('button').isHidden());
  }
  await fill('confluence_pct','15');
  await click('quick_next');
  await current.filter({hasText:'G02'}).waitFor();
  assert.equal(await performed.inputValue(),yesterday);
  assert.match(await hint.innerText(),/09:00/);
  assert.ok(!(await hint.innerText()).includes(ids[2].slice(0,8)));
  await fill('confluence_pct','20');
  await click('save_record');
  await closed();
  await badge(6);
  const completed=id=>find('.pv-completed [data-plan-open="'+id+'"]');
  await completed(ids[0]).waitFor();
  await completed(ids[2]).waitFor();
  assert.equal(await overdue.getAttribute('data-plan-open'),ids[1]);
  assert.equal(await batch.count(),0);
  await tap('.pv-completed [data-plan-task]');
  await badge(7);

  // One observation per distinct group, in the order shown. A later
  // observation for the same group must remain available for individual entry.
  await click('plans_count');
  await page.setViewportSize({width:1280,height:800});
  assert.equal(await earlier.innerText(),'Earlier (3)');
  const todayIds=await observationIds(rows.filter({has:find('[data-plan-record]')}));
  await tap('[data-plan-observations]');
  await current.filter({hasText:'G02'}).waitFor();
  assert.deepEqual(await queue(),todayIds.slice(0,2));
  assert.ok(await modal.locator('.confluence-number').evaluate(el=>el===document.activeElement));
  assert.ok(await previousDay.isVisible());
  assert.ok(await hint.locator('button').isHidden());
  assert.ok(!(await hint.innerText()).includes(today));
  await page.setViewportSize({width:320,height:740});
  assert.equal(await modal.locator('.quick-tabs button').count(),2);
  await fill('confluence_pct','25');
  await click('quick_next');
  await current.filter({hasText:'G01'}).waitFor();
  await fill('confluence_pct','35');
  await click('save_record');
  await closed();
  // A second action must leave its notice reachable above the phone safe area.
  await badge(5);
  await find('.saved-notice').waitFor();
  await tap('.pv-today [data-plan-task]');
  await badge(4);
  await press('#plan_notice','View');
  assert.ok(await find('.saved-notice').isHidden());
  await click('plans_count');
  assert.equal(await rows.count(),4);
  assert.equal(await rows.filter({hasText:'09:00'}).count(),0);
  const later=rows.filter({hasText:'10:00'});
  const lastId=await later.getAttribute('data-plan-item');
  assert.equal(lastId,todayIds[2]);
  await later.locator('[data-plan-record]').click();
  await current.filter({hasText:'G01'}).waitFor();
  await fill('confluence_pct','45');
  await click('save_record');
  await closed();
  await badge(3);
  assert.equal(await later.count(),0);
  await find('.saved-notice').getByRole('button',{name:'View plan',exact:true}).click();
  await completed(lastId).waitFor();
  assert.equal(await find('.pv-completed[data-cue=plan]').getAttribute('data-plan-item'),lastId);

  // View the earlier linked record, not the latest reading. Returning stays
  // on the same item in the date list with past items expanded.
  await click('tab_plans');
  await completed(ids[0]).click();
  await press('#plan_dialog','View record');
  await find('#plan_dialog .history-meta').waitFor();
  const detail=find('#plan_dialog .plan-body');
  const actual=await detail.innerText();
  assert.match(actual,/Observation · G01/);
  assert.match(actual,new RegExp('Performed '+yesterday));
  assert.match(actual,/15% confluence/);
  assert.equal(await detail.locator('input,button,select,textarea').count(),0);
  assert.ok(await find('#plan_dialog').evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('plans-view-record-phone');
  await press('#plan_dialog','Back');
  assert.match(await find('#plan_dialog .plan-focus').innerText(),/08:00/);
  await press('#plan_dialog','Close');
  assert.ok(await completed(ids[0]).isVisible());

  // A shared unassigned item can be offered on both panels, but only
  // one recorded observation can complete it. Focus the duplicate picker.
  await click('tab_cultures');
  await find('.culture-card [data-quick-action=observe]').first().click();
  await current.waitFor();
  const first = await current.innerText();
  const other = modal.locator('#quick_observe_link');
  const selectUnassigned = async () => {
    await find('#confluence_pct').press('Home');
    const id = await other.locator('option').filter({hasText:/^Unassigned/}).getAttribute('value');
    await other.selectOption(id);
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
