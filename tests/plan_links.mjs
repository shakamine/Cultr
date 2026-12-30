// Synthetic G01 fixture. Test actual Shiny dialogs as well as the client-side planner.
import assert from 'node:assert/strict';

export async function exercisePlanLinks({page,click,fill,tap,press,change,screenshot,openGroup}) {
  const upcoming = '#details .plan-upcoming button';
  const history = page.locator('#details .history-item');
  const feedLink = page.locator('#quick_feed_link');
  const effective = kind => page.locator('.quick-link[data-kind='+kind+']').getAttribute('data-plan');
  const reselectDay = async () => {
    await tap('#performed_day input');
    await tap('.datepicker-dropdown td.day.active');
  };
  const empty = () => page.locator('#details .plan-upcoming').filter({hasText:/^No upcoming items$/}).waitFor();
  const dialogButton = name => press('#plan_dialog[open]',name);
  const closed = () => page.locator('#plan_dialog[open]').waitFor({state:'detached'});

  async function schedule(kind) {
    await empty();
    const schedule = page.locator('#details').getByRole('button',{name:'Schedule',exact:true});
    await schedule.click();
    await page.click('#pe-advanced');
    assert.equal(await page.locator('.pe-header h2').innerText(),'Add items');
    assert.equal(await page.locator('.pe-row [name=group]').inputValue(),await schedule.getAttribute('data-schedule'));
    await change('.pe-row [name=kind]',kind);
    await click('pe-save');
    await closed();
    await page.locator(upcoming).waitFor();
  }
  async function recordNow(selector=upcoming) {
    await tap(selector);
    await dialogButton('Record now');
    await closed();
    await page.locator('#save_record').waitFor();
  }
  async function preview(id,value) {
    await fill(id,value);
    await click(await page.locator('#preview').isVisible()?'preview':'save_record');
    await page.locator('#commit').waitFor();
  }
  async function commit() {
    await click('commit');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  }

  await openGroup('G01');
  await empty();
  await history.nth(1).waitFor({state:'attached'});
  const before = await history.count();
  await schedule('feed');
  await click('back_to_cultures');
  const marker = kind => page.locator('[data-quick-action='+kind+'] .scheduled-today');
  await marker('feed').waitFor();
  assert.ok(await marker('observe').isHidden());
  await tap('#culture_view [data-view=list]');
  await page.locator('.record-table [data-quick-action=feed] .scheduled-today').waitFor();
  await tap('#culture_view [data-view=grid]');
  await click('tab_plans');
  await recordNow('#plans_view [data-plan-open]');
  await fill('medium','Unlinked fixture');
  assert.ok(await effective('feed'));
  await feedLink.selectOption('');
  assert.ok(await page.locator('.quick-scheduled').isHidden());
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  await history.nth(before).waitFor({state:'attached'});
  assert.equal(await history.count(),before+1);
  await page.locator(upcoming).filter({hasText:/Medium change/}).waitFor();

  // A normal dashboard entry selects the one eligible item for this date.
  await click('feed');
  await fill('medium','Linked fixture');
  assert.ok(await effective('feed'));
  await reselectDay();
  assert.ok(await effective('feed'));
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await empty();
  await history.nth(before+1).waitFor({state:'attached'});
  assert.equal(await history.count(),before+2);
  await click('back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await marker('feed').waitFor({state:'hidden'});
  await openGroup('G01');

  await schedule('feed');
  await tap(upcoming);
  await dialogButton('More actions');
  await dialogButton('Link existing record');
  const select = page.locator('#plan_content .plan-field select');
  await select.locator('option').nth(1).waitFor({state:'attached'});
  await select.selectOption({index:1});
  await dialogButton('Confirm link');
  await empty();
  assert.equal(await history.count(),before+2);

  // Adjust the suggestion by date, then keep the explicit choice across dates.
  await schedule('observe');
  await click('back_to_cultures');
  await marker('observe').waitFor();
  await openGroup('G01');
  await click('observe');
  await fill('confluence_pct','55');
  const observationLink=page.locator('#quick_observe_link');
  const match=await effective('observe');
  assert.ok(match);
  await screenshot('observation-link-today');
  await tap('.quick-details > summary');
  await change('#note','Follow up');
  assert.equal(await page.locator('#note').inputValue(),'Follow up');
  await reselectDay();
  assert.equal(await effective('observe'),match);
  const today = await page.locator('#performed_day input').inputValue();
  const yesterday = await page.evaluate(day=>window.cultrDates.add(day,-1),today);
  await change('#performed_day input',yesterday);
  assert.equal(await effective('observe'),'');
  await observationLink.selectOption(match);
  await change('#performed_day input',today);
  assert.equal(await effective('observe'),match);
  await observationLink.selectOption('');
  assert.equal(await page.locator('#note').inputValue(),'Follow up');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await page.locator(upcoming).filter({hasText:/Observation/}).waitFor();

  // Record now already identifies the target, so Save completes it directly.
  await click('tab_plans');
  await recordNow('#plans_view .pv-pending [data-plan-open]');
  const reading=page.locator('.confluence-number:focus');
  await reading.waitFor();
  assert.equal(await reading.inputValue(),'');
  await page.keyboard.type('65');
  assert.equal(await reading.inputValue(),'65');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  await empty();
  await history.filter({hasText:'65% confluence'}).waitFor({state:'attached'});

  // Transfer another item to a newly created successor by its preview position.
  await schedule('observe');
  await click('action_split_group');
  await click('add_output');
  await preview('dest_1_label','G02');
  const moved = page.locator('#record-review select[id^=plan_route_]').filter({hasText:/Move to G02/});
  await moved.selectOption('move_1');
  await click('edit_record');
  await preview('note','Keep the scheduled observation');
  assert.equal(await moved.inputValue(),'move_1');
  await commit();
  await page.locator('#details h2').filter({hasText:/^G02$/}).waitFor();
  await page.locator(upcoming).filter({hasText:/Observation/}).waitFor();
  await recordNow();
  await fill('confluence_pct','75');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await empty();
  await page.waitForFunction(()=>document.querySelector('#details').innerText.includes('75%'));

  // Route an existing Feed and assign planned follow-ups to the second output.
  await tap('#details [data-schedule]');
  await page.click('#pe-advanced');
  await change('.pe-row:first-child [name=kind]','passage');
  await change('[name=destination_label]','Planned child');
  await click('pe-another');
  const second = page.locator('.pe-row').nth(1);
  assert.match(await second.locator('[name=group] option:checked').textContent(),/Planned child/);
  await second.locator('[name=kind]').selectOption('observe');
  await tap('.pe-row:first-child .pe-row-toggle');
  await tap('.pe-add-output');
  await change('.pe-amount-output:nth-child(2) [name=destination_label]','Another child');
  await screenshot('desktop-plan-passage');
  await click('pe-save');
  await page.locator(upcoming).filter({hasText:/→ Planned child, Another child/}).waitFor();
  await tap('#details [data-schedule]');
  await tap('[data-quick-kind=feed]');
  await tap('[data-quick-day]');
  await click('pe-save');
  await closed();
  // Review must still open the exact child across the Plans → Cultures switch.
  await click('tab_plans');
  const passage = '.pv-pending .pv-open[title*="Passage"]';
  const planned = await page.locator(passage).getAttribute('data-plan-open');
  await recordNow(passage);
  assert.equal(await page.locator('#dest_1_label').inputValue(),'Planned child');
  assert.equal(await page.locator('#dest_2_label').inputValue(),'Another child');
  await preview('dest_2_label','Temporary child');
  // A later checkbox change wins over the last Preview decision in either direction.
  const link = page.locator('.plan-on-save');
  const reviewLink = page.locator('#plan_link');
  assert.equal(await reviewLink.inputValue(),planned);
  await reviewLink.selectOption('none');
  await click('edit_record');
  await link.waitFor();
  assert.ok(!await link.isChecked());
  await link.check();
  await click('preview');
  assert.equal(await reviewLink.inputValue(),planned);
  const followUp = page.locator('#record-review select[id^=plan_assign_]');
  const feedRoute = page.locator('#record-review select[id^=plan_route_]:visible');
  await followUp.selectOption('2');
  await feedRoute.selectOption('move_2');
  await click('edit_record');
  await preview('dest_2_label','Actual child');
  const assign = page.locator('#record-review select[id^=plan_assign_]').filter({hasText:/Assign to Actual child/});
  await assign.waitFor();
  assert.equal(await assign.inputValue(),'none');
  assert.equal(await feedRoute.inputValue(),'later');
  await click('edit_record');
  await link.uncheck();
  await click('preview');
  assert.equal(await reviewLink.inputValue(),'none');
  await reviewLink.selectOption(planned);
  await click('edit_record');
  await link.waitFor();
  assert.ok(await link.isChecked());
  await link.uncheck();
  await click('preview');
  assert.equal(await reviewLink.inputValue(),'none');

  // Changing the link in Preview and then editing only a note keeps both decisions.
  await reviewLink.selectOption(planned);
  await assign.selectOption('2');
  await feedRoute.selectOption('move_2');
  await click('edit_record');
  await preview('note','Remember this assignment');
  assert.equal(await reviewLink.inputValue(),planned);
  assert.equal(await assign.inputValue(),'2');
  assert.equal(await feedRoute.inputValue(),'move_2');
  await commit();
  await tap('.saved-notice summary');
  await page.locator('.saved-notice [data-saved-view]').first().click();
  await page.locator('#details h2').filter({hasText:/^Planned child$/}).waitFor();
  await click('tab_plans');
  const actual = page.locator('#plans_view .pv-pending .pv-open').filter({hasText:'Actual child'});
  await actual.filter({hasText:'Observation'}).waitFor();
  await actual.filter({hasText:'Medium change'}).waitFor();
  assert.match(await page.locator('#plans_view').innerText(),/Planned child/);

  // The completed proposal must not reserve its actual successor's name.
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  const previous = await openGroup('Planned child');
  await click('action_passage');
  await tap('[data-reuse-label="Planned child"]');
  assert.equal(await page.locator('#dest_1_label').inputValue(),'Planned child');
  await preview('dest_1_ratio','2');
  await commit();
  const successor = page.locator('.saved-notice [data-saved-view]');
  const nextId = await successor.getAttribute('data-saved-view');
  assert.notEqual(nextId,previous);
  assert.equal(await page.inputValue('#search'),'');
  await successor.click();
  await page.locator(`#details [data-group-id="${nextId}"] h2`)
    .filter({hasText:/^Planned child$/}).waitFor();
  assert.equal(await page.inputValue('#search'),'');

  // A correction to an earlier End can close a group with outstanding work.
  await click('back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await fill('search','G01');
  await openGroup('G01');
  assert.equal(await page.locator('#current_table .chosen [data-culture-id]').textContent(),'G01');
  await tap('#details .more-actions summary');
  await tap('#action_end');
  const available = await page.locator('#quantity').inputValue();
  assert.ok(Number(available)>1);
  await fill('quantity','1');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await schedule('observe');
  await tap('#details [data-event-kind=end] [data-correct-id]');
  await preview('edit_quantity',available);
  const route = page.locator('#record-review select[id^=plan_route_]');
  assert.equal(await route.inputValue(),'later');
  assert.doesNotMatch(await route.textContent(),/Move to/);
  // Inspecting Void and returning to the edit keeps the choice for the pending observation.
  await route.selectOption('cancel');
  await click('edit_record');
  await click('pick_void');
  await page.locator('#confirm_void').waitFor();
  await click('edit_record');
  await click('preview');
  assert.equal(await route.inputValue(),'cancel');
  await route.selectOption('later');
  await commit();
  await click('tab_plans');
  await page.locator('#plans_view [data-plan-open]').filter({hasText:'G01'}).locator('.pv-review').waitFor();
}
