import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'saved-links', async ({page,openTab,openGroup,tap,click,press,fill,screenshot}) => {
  const notice=page.locator('.saved-notice');
  const batch=page.locator('.saved-batch');
  const dialog=page.locator('#plan_dialog');
  const picker=dialog.locator('select');
  const summary=(parent,n)=>parent.locator('.saved-totals').filter({hasText:'3 records · '+n+' plan items completed'}).waitFor();
  const save=async()=>{
    await click('save_record');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
    await notice.waitFor();
  };
  const badge=n=>page.locator('#plans_count').filter({hasText:n+' today'}).waitFor();
  const choose=async time=>{
    await dialog.waitFor();
    assert.ok(await dialog.getByRole('button',{name:'Confirm link'}).isDisabled());
    const option=picker.locator('option').filter({hasText:time});
    await picker.selectOption(await option.getAttribute('value'));
  };
  const finish=async action=>{
    await press('#plan_dialog',action);
    await dialog.waitFor({state:'hidden'});
  };
  const history=page.locator('#details .history-item');
  const inHistory=id=>history.filter({has:page.locator('[data-link-event="'+id+'"]')});
  await badge(5);
  // Even today's single record gets ten seconds when the choice is unresolved.
  await tap('.culture-card:has-text("G01") [data-quick-action=observe]');
  await fill('confluence_pct','37');
  await save();
  assert.equal(await notice.getAttribute('data-seconds'),'10');
  await notice.getByRole('button',{name:'Link to plan',exact:true}).click();
  await choose('11:00');
  await finish('Confirm link');
  await badge(4);
  await notice.getByText('1 group · 1 record · 1 plan item completed').waitFor();
  assert.ok(await notice.locator('.saved-suggestion').isHidden());
  await page.setViewportSize({width:375,height:740});
  await tap('.display-options > summary');
  await tap('#theme_choice [data-mode=dark]');
  await tap('.culture-card:has-text("G01") [data-quick-action=feed]');
  await fill('confluence_pct','0');
  await click('quick_next');
  await fill('confluence_pct','65');
  await save();
  await badge(2);
  await summary(notice,2);
  assert.equal(await notice.getAttribute('data-seconds'),'10');
  assert.match(await notice.innerText(),/Saved 2 groups/);
  assert.ok(await notice.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('saved-links-phone');
  await notice.getByRole('button',{name:'Link to plan',exact:true}).click();
  assert.match(await dialog.innerText(),/G01 · Observation/);
  await choose('10:00');
  await finish('Cancel');
  await notice.locator('summary').click();
  const event=await notice.locator('[aria-label="Edit Observation for G01"]').getAttribute('data-saved-edit');
  await notice.getByRole('button',{name:'Link to plan',exact:true}).click();
  await choose('09:00');
  await finish('Cancel');
  await notice.locator('.dismiss-saved').click();
  await click('review_batch');
  await summary(batch,2);
  await press('.saved-batch','Link to plan');
  await choose('10:00');
  await finish('Confirm link');
  await badge(1);
  await summary(batch,3);
  assert.equal(await batch.locator('[data-saved-edit]').count(),3);
  assert.equal(await batch.getByRole('button',{name:'Link to plan'}).count(),0);
  await tap('.modal-footer [data-dismiss=modal]');
  await openGroup('G01');
  await inHistory(event).locator('summary').click();
  await inHistory(event).getByText(/Completed.*Morning checks.*10:00/).waitFor();
  assert.equal(await inHistory(event).getByRole('button',{name:'Link to plan'}).count(),0);
  const before=await history.count();

  // Declining the only remaining match suppresses the prompt. Opening the
  // performed row later still allows the operator to link it deliberately.
  await click('observe');
  await fill('confluence_pct','72');
  await page.locator('#quick_observe_link').selectOption('');
  await save();
  assert.equal(await notice.getAttribute('data-seconds'),'6');
  assert.ok(await notice.locator('.saved-suggestion').isHidden());
  const declined=await notice.locator('[data-saved-edit]').getAttribute('data-saved-edit');
  await inHistory(declined).locator('summary').click();
  await inHistory(declined).getByRole('button',{name:'Link to plan'}).click();
  await choose(/09:00/);

  // Another tab finishes that exact item first. The opened revision must
  // fail without falling back to yesterday's pending observation.
  const other=await openTab();
  await other.openGroup('G01');
  const row=other.page.locator('[data-event-id="'+declined+'"]');
  await row.locator('summary').click();
  await row.getByRole('button',{name:'Link to plan'}).click();
  await other.page.locator('#plan_dialog select').selectOption({index:1});
  await other.press('#plan_dialog','Confirm link');
  await other.page.locator('#plan_dialog').waitFor({state:'hidden'});
  await other.page.close();
  await press('#plan_dialog','Confirm link');
  await dialog.locator('#plan_error').filter({hasText:'changed'}).waitFor();
  await finish('Cancel');
  await inHistory(declined).getByText(/Completed.*09:00/).waitFor();
  assert.equal(await history.count(),before+1);

  // Use the Earlier queue with a Plans filter in force. Both observations
  // and the companion Feed are counted from the committed event IDs.
  await page.setViewportSize({width:1200,height:850});
  await tap('.display-options > summary');
  await tap('#theme_choice [data-mode=light]');
  await click('tab_plans');
  await tap('[data-plan-filters]');
  await tap('[data-plan-filter^="group:"]');
  await click('plans_count');
  await tap('[data-plan-observations]');
  await tap('.quick-scheduled [data-performed-day]');
  await fill('confluence_pct','50');
  await page.locator('#quick_feed').check();
  await click('quick_next');
  await fill('confluence_pct','40');
  await save();
  await summary(notice,3);
  await notice.locator('summary').click();
  assert.equal(await notice.locator('.saved-plan:visible').count(),3);
  assert.ok(await notice.locator('.saved-suggestion').isHidden());
  await screenshot('saved-links-plans');
  console.log('PASS: committed receipt counts, missing links, opt-out, Last batch, History and stale choices.');
});
