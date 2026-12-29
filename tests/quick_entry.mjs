import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'quick-entry', async ({page, openTab, openGroup, click, change, tap, screenshot}) => {
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const find = selector => page.locator(selector);
  const modal = find('#shiny-modal');
  const quick = find('.quick-entry');
  const card = name => find('.culture-card').filter({hasText:name});
  const open = async (name, kind) => {
    await back();
    await card(name).locator('[data-quick-action='+kind+']').click();
    if (kind==='passage') await modal.locator('.modal-title').filter({hasText:name}).waitFor();
    else await modal.locator('.quick-nav strong').filter({hasText:name}).waitFor();
  };
  const save = async () => {
    await click('save_record');
    await modal.waitFor({state:'detached'});
  };
  const history = kind => find('#details [data-event-kind='+kind+']');
  const saveText = () => find('#save_record').textContent();
  const planned = find('#quick_observe_link'), feedPlan = find('#quick_feed_link');
  const count = find('#quick_link_count'), review = find('#quick_link_review');
  const selected = kind => find('#quick_'+kind+'_link').evaluate(el=>el.parentElement.dataset.plan);
  const optionId = (field,text) => field.locator('option:not([disabled])').filter({hasText:text}).getAttribute('value');
  const back = async () => {
    if (await find('#group_page').isVisible()) await click('back_to_cultures');
  };
  const guideDefault = find('#area_guide_default');
  const guideToggle = quick.locator('.area-guide-toggle');
  const guide = quick.locator('.area-guide');
  const checkGuide = async (reading=null) => {
    assert.equal(await guideToggle.getAttribute('aria-expanded'),'true');
    assert.ok(await guide.isVisible());
    const {unset,diagrams,different} = await guide.evaluate(el => {
      let first, different = false;
      const diagrams = Array.from(el.querySelectorAll('canvas'),canvas => {
        const {width,height} = canvas;
        const pixels = canvas.getContext('2d').getImageData(0,0,width,height).data;
        let painted = 0;
        for (let i=3; i<pixels.length; i+=4) {
          if (pixels[i]) painted++;
          if (first && Boolean(pixels[i])!==Boolean(first[i])) different = true;
        }
        first ??= pixels;
        return {label:canvas.getAttribute('aria-label'),pct:100*painted/(Math.PI*width*height/4)};
      });
      return {unset:el.classList.contains('area-unset'),diagrams,different};
    });
    assert.equal(unset,reading===null);
    assert.equal(diagrams.length,2);
    assert.equal(diagrams[0].pct,diagrams[1].pct);
    if (reading===50) assert.ok(different,'The two patterns must cover different pixels at 50%');
    for (const diagram of diagrams) {
      assert.ok(diagram.label.endsWith(reading==null ? 'Not entered' : reading+'%'));
      assert.ok(Math.abs(diagram.pct-(reading??0))<0.1);
    }
  };
  // The browser preference survives a reload. Collapsing the guide in
  // one Feed leaves the next Feed expanded.
  await card('G01').waitFor();
  await tap('.display-options summary');
  assert.equal(await guideDefault.isChecked(),false);
  await guideDefault.check();
  await tap('.display-options summary');

  // Hold the server's replies until both clicks have left the same form.
  // The first save starts a new group before the browser sees the change.
  let replies, client;
  await page.routeWebSocket('**/*', socket => {
    client = socket;
    const server = socket.connectToServer();
    server.onMessage(message => replies ? replies.push(message) : socket.send(message));
  });
  await page.reload();
  await card('G01').waitFor();
  page.setDefaultTimeout(7000);
  await tap('.display-options summary');
  assert.match(await find('.app-version').innerText(),/^Cultr \d+\.\d+\.\d+(?:-dev)?$/);
  assert.ok(await guideDefault.isChecked());
  await tap('.display-options summary');

  // Opening a ready-to-save Feed is not an edit. A real change on a
  // different panel must still be protected when cancelling the batch.
  const recent = () => modal.locator('.recent-media button').allTextContents();
  const usual = ['Second medium','DMEM plain','DMEM + serum'];
  await open('G02','feed');
  assert.ok(!await find('.confluence-number').evaluate(el=>el===document.activeElement));
  await checkGuide();
  await guideToggle.click();
  assert.ok(await guide.isHidden());
  assert.deepEqual(await recent(),usual);
  assert.equal(await find('#save_record').isDisabled(),false);
  assert.equal(await count.innerText(),'1 linked');
  assert.equal(await selected('feed'),await optionId(feedPlan,'08:30'));
  assert.ok(await planned.isHidden());
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),false);
  await click('quick_cancel');
  await modal.waitFor({state:'detached'});
  await open('G02','feed');
  assert.ok(await guide.isVisible());
  // A preference change in another tab applies to the next form only.
  const other = await openTab();
  await other.tap('.display-options summary');
  await other.page.locator('#area_guide_default:checked').uncheck();
  await find('#area_guide_default:not(:checked)').waitFor({state:'attached'});
  await other.page.close();
  await checkGuide();
  await click('quick_reset');
  assert.equal(await find('#save_record').isDisabled(),true);
  assert.ok(await count.isHidden());
  await click('quick_cancel');
  await modal.waitFor({state:'detached'});
  await open('G02','feed');
  assert.equal(await guideToggle.getAttribute('aria-expanded'),'false');
  assert.ok(await guide.isHidden());
  await change('#performed_day input','2026-12-32');
  await click('quick_cancel');
  await tap('.quick-discard [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});
  await open('G02','feed');
  await find('#washed').check();
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),true);
  await click('quick_cancel');
  await click('quick_keep');
  const medium = find('#medium');
  await medium.fill('dmem');
  assert.deepEqual(await recent(),usual);
  await medium.press('Space');
  assert.deepEqual(await recent(),['DMEM plain','DMEM + serum','dMEM + HIGH']);
  await medium.press('Backspace');
  assert.deepEqual(await recent(),usual);
  await medium.fill('dmem +');
  assert.deepEqual(await recent(),['DMEM + serum','dMEM + HIGH','DMEM + low']);
  await medium.fill('dmem + l');
  const closest = ['DMEM + low','DMEM + serum','dMEM + HIGH'];
  assert.deepEqual(await recent(),closest);
  await click('quick_prev');
  assert.deepEqual(await recent(),['Example medium','DMEM basic','DMEM + high']);
  await click('quick_next');
  assert.equal(await medium.inputValue(),'dmem + l');
  assert.deepEqual(await recent(),closest);
  await tap('.recent-media button');
  assert.equal(await medium.inputValue(),'DMEM + low');
  await click('quick_cancel');
  await tap('.quick-discard [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  // Re-rank a typed draft on a line change without replacing the input.
  await openGroup('G01');
  await history('register_group').locator('[data-correct-id]').click();
  await tap('.extra-fields:has(#edit_medium) > summary');
  await find('#edit_medium').fill('DMEM +');
  assert.deepEqual(await recent(),['DMEM + high','DMEM + low','DMEM + serum']);
  await find('#edit_line').selectOption({label:'Second line'});
  assert.deepEqual(await recent(),['DMEM + serum','dMEM + HIGH','DMEM + low']);
  assert.equal(await find('#edit_medium').inputValue(),'DMEM +');
  await tap('.modal-footer [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  // An unselected group with no previous observation is still actionable.
  await open('G02','observe');
  assert.equal(await find('#quick_feed').isChecked(),false);
  assert.equal(await guideToggle.getAttribute('aria-expanded'),'false');
  assert.ok(await guide.isHidden());
  await guideToggle.click();
  await checkGuide();
  assert.equal(await find('.confluence-number').inputValue(),'');
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),false);
  assert.equal(await find('#save_record').isDisabled(),true);
  // Visiting G02 without entering anything does not lock it to today.
  // An explicit day on G01 must survive even though G01 has no reading.
  const day = find('#performed_day input');
  await click('quick_prev');
  await checkGuide();
  await change('#performed_day input','2026-12-09');
  await click('quick_next');
  assert.equal(await day.inputValue(),'2026-12-09');
  await find('#confluence_pct').press('Enter');
  await checkGuide(50);
  assert.equal(await saveText(),'Save observation');
  await click('quick_reset');
  await checkGuide();
  assert.equal(await find('#save_record').isDisabled(),true);
  await find('#confluence_pct').press('Home');
  await checkGuide(0);
  assert.equal(await saveText(),'Save observation');
  await find('#quick_feed').check();
  await find('#washed').check();
  await change('#medium','');
  assert.equal(await saveText(),'Save observation & feed');
  await tap('.quick-details > summary');
  await change('#performed_day input','2026-12-08');
  await change('#note','Saved from details');
  assert.equal(await find('#sampled_quantity,#scope,#value_basis').count(),0);
  await change('#performed_day input','2026-12-32');
  await click('quick_next');
  assert.equal(await find('.quick-nav strong').innerText(),'G02');
  assert.ok(await find('#performed_day input:invalid').count());
  await change('#performed_day input','2026-12-08');
  const number = find('.confluence-number');
  await number.press('Enter');
  assert.equal(await find('.quick-nav strong').innerText(),'G03');
  assert.equal(await find('.quick-details').evaluate(el => el.open),false);
  assert.equal(await find('#performed_day input').inputValue(),'2026-12-08');
  assert.equal(await find('#note').inputValue(),'');
  assert.equal(await find('#quick_feed').isChecked(),false);
  assert.equal(await find('#washed').isChecked(),false);
  assert.ok(await number.evaluate(el=>el===document.activeElement));
  assert.equal(await number.inputValue(),'');
  await checkGuide();
  await number.fill('46.7');
  await checkGuide(46.7);
  await tap('.confluence-clear');
  await checkGuide();
  assert.equal(await saveText(),'Save 1 group');
  await number.fill('101');
  await checkGuide();
  await change('.confluence-number','46.7');
  await number.press('Enter');
  assert.equal(await saveText(),'Save 2 groups');
  await click('quick_prev');
  assert.equal(await find('#note').inputValue(),'Saved from details');
  assert.equal(await find('#confluence_pct').inputValue(),'0');
  await checkGuide(0);
  assert.ok(await find('#washed').isChecked());
  await click('quick_prev');
  assert.equal(await day.inputValue(),'2026-12-09');
  await find('#quick_feed').check();
  assert.equal(await saveText(),'Save 3 groups');
  assert.deepEqual(await find('.quick-tabs time').allTextContents(),['12/09','12/08','12/08']);
  await click('quick_reset');
  assert.deepEqual(await find('.quick-tabs time').allTextContents(),['','','']);
  assert.equal(await saveText(),'Save 2 groups');
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),true);
  assert.equal(await day.inputValue(),'2026-12-08');
  await find('.quick-tabs button').nth(2).click();
  assert.equal(await number.inputValue(),'46.7');
  await checkGuide(46.7);
  // A server-side error must reopen the right panel without saving the others.
  await click('quick_prev');
  await change('#performed_day input','2026-11-30');
  await click('quick_next');
  await click('save_record');
  await find('#record-error').filter({hasText:/G02/}).waitFor();
  assert.equal(await find('.quick-nav strong').innerText(),'G02');
  assert.equal(await find('#save_record').getAttribute('aria-busy'),null);
  assert.ok(await quick.evaluate(el=>!el.closest('[inert]')));
  await change('#performed_day input','2026-12-08');
  await click('quick_next');
  assert.equal(await number.inputValue(),'46.7');
  await change('.confluence-number','100');
  // Discard must be explicit, and a second click cannot replay the batch.
  await click('quick_cancel');
  await click('quick_keep');
  replies = [];
  await find('#save_record').dblclick({delay:60});
  for (const message of replies) client.send(message);
  replies = null;
  await modal.waitFor({state:'detached'});
  await openGroup('G03');
  await find('.saved-notice summary').click();
  assert.deepEqual(await find('.saved-notice time').allTextContents(),['2026-12-08','2026-12-08']);
  await click('action_note');
  const previousDay = find('.previous-day[data-performed-day="2026-12-08"]');
  if (await find('#performed_day input').inputValue()!=='2026-12-08') {
    await previousDay.click();
    assert.equal(await find('#performed_day input').inputValue(),'2026-12-08');
    assert.ok(await find('#performed_clock').isHidden());
  }
  await tap('.modal-footer [data-dismiss=modal]');
  assert.equal(await history('observe').count(),1);
  assert.equal(await history('feed').count(),0);
  assert.match(await history('observe').innerText(),/100%/);
  await openGroup('G02');
  assert.match(await history('observe').innerText(),/0%/);
  assert.match(await history('feed').innerText(),/Washed/);
  assert.match(await history('feed').innerText(),/Saved from details/);
  assert.equal(await history('observe').locator('.history-note').count(),0);
  await history('feed').locator('[data-correct-id]').click();
  assert.equal(await find('#edit_washed').isChecked(),true);
  await find('#edit_medium').fill('DMEM + l');
  assert.deepEqual(await recent(),closest);
  await find('#edit_medium').fill('');
  assert.deepEqual(await recent(),usual);
  await find('#edit_washed').uncheck();
  await save();
  await page.waitForFunction(()=>!document.querySelector('#details [data-event-kind=feed] .history-headline').innerText.includes('Washed'));

  await page.setViewportSize({width:360,height:760});
  await open('G01','feed');
  assert.ok(await guide.isHidden());
  assert.equal(await find('#quick_feed').isChecked(),true);
  assert.equal(await saveText(),'Save feed');
  assert.ok(await quick.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  // Keep the group strip, date and short save action usable on a phone.
  assert.equal(await quick.locator('.quick-tabs button').count(),3);
  assert.ok(await modal.evaluate(el=>{
    const rect=s=>el.querySelector(s).getBoundingClientRect();
    const day=rect('#performed_day input'), label=rect('#performed_day label');
    const summary=rect('.quick-summary'), save=rect('#save_record');
    return label.right<=day.left && label.top>=day.top && label.bottom<=day.bottom &&
      summary.top>=save.top && summary.bottom<=save.bottom;
  }));
  const initialDay = await day.inputValue();
  await tap('#performed_mode summary');
  await find('#performed_clock').waitFor();
  await tap('#performed_mode summary');
  await find('#performed_clock').waitFor({state:'hidden'});
  assert.equal(await day.inputValue(),initialDay);
  // Switching to Feed alone leaves the observation plan pending.
  assert.ok(await planned.isHidden());
  assert.ok(await count.isHidden());
  await find('#quick_feed').uncheck();
  await tap('.quick-details > summary');
  const planId = await optionId(planned,'Date open');
  await planned.selectOption(planId);
  assert.ok(await count.isHidden());
  // A standalone note needs explicit consent. Adding Feed clears that consent.
  const keepNote = find('#keep_note');
  await change('#note','Feed comment');
  await keepNote.check();
  assert.equal(await saveText(),'Save note');
  assert.ok(await planned.isHidden());
  await find('#quick_feed').check();
  assert.ok(await keepNote.isHidden());
  assert.equal(await keepNote.isChecked(),false);
  assert.ok(await planned.isHidden());
  await save();
  await openGroup('G01');
  assert.equal(await history('observe').count(),1);

  // If a reading is present, its plan belongs to the
  // companion observation, even after changing the primary action to Feed.
  await open('G01','observe');
  await tap('.quick-details > summary');
  await planned.selectOption(planId);
  await find('#confluence_pct').press('Home');
  await find('#quick_feed').check();
  if (!await find('.quick-details').evaluate(el=>el.open)) await tap('.quick-details > summary');
  assert.equal(await saveText(),'Save observation & feed');
  assert.equal(await count.innerText(),'1 linked');
  assert.ok(await modal.locator('.modal-footer').evaluate(el=>
    el.scrollWidth<=el.clientWidth+1 &&
    el.querySelector('#quick_cancel').offsetTop===el.querySelector('#save_record').offsetTop));
  assert.ok(await keepNote.isHidden());
  assert.equal(await find('#quick_observe_link').inputValue(),planId);
  await save();
  await openGroup('G01');
  const measured = history('observe').filter({hasText:/\b0% confluence/});
  await measured.locator('summary').click();
  assert.doesNotMatch(await measured.innerText(),/sampled|Scope \/ quantity/i);
  assert.equal(await history('feed').count(),2);
  await open('G01','observe');
  assert.ok(await planned.isHidden());
  assert.ok(await count.isHidden());
  await click('quick_cancel');
  await open('G02','passage');
  await find('#harvested').waitFor();
  await tap('.modal-footer [data-dismiss=modal]');
  await tap('#culture_view [data-view=list]');
  await tap('#current_table tr:has-text("G03") [data-quick-action=observe]');
  await quick.waitFor();
  assert.equal(await find('.quick-nav strong').innerText(),'G03');
  await click('quick_cancel');
  await tap('#culture_view [data-view=grid]');

  await openGroup('G01');
  const treat = async (name,ongoing) => {
    await click('action_treat');
    await change('#treatment',name);
    const keep = modal.getByRole('checkbox',{name:'Keep active',exact:true});
    await keep.waitFor();
    if (name==='Single') {
      const center = box => box.y + box.height/2;
      for (const width of [1280,360]) {
        await page.setViewportSize({width,height:760});
        assert.ok(Math.abs(center(await find('#treatment').boundingBox()) - center(await keep.boundingBox())) < 2);
        await screenshot('treat-'+width);
      }
    }
    assert.equal(await find('#ongoing').isChecked(),false);
    if (ongoing) await find('#ongoing').check();
    await save();
    await history('treat').locator('.history-headline').filter({hasText:new RegExp('^'+name)}).waitFor();
  };
  await treat('Single',false);
  assert.equal(await find('.ongoing-strip').count(),0);
  await history('treat').locator('[data-correct-id]').click();
  await modal.getByRole('checkbox',{name:'Keep active',exact:true}).waitFor();
  await tap('.modal-footer [data-dismiss=modal]');
  await treat('A',true);
  await treat('B',true);
  await find('.ongoing-strip > span').nth(1).waitFor();
  const started = find('.ongoing-strip time').first();
  assert.equal(await started.innerText(),await started.getAttribute('datetime'));
  await back();
  await card('G01').getByText('+1',{exact:true}).waitFor();
  // Only the passage number gets a check. The ongoing treatment count stays readable.
  for (const layout of ['list','grid']) {
    await tap('#culture_view [data-view='+layout+']');
    const group = find(layout==='list'?'#current_table tr':'#current_table article')
      .filter({has:find('.treatment-more')});
    await group.locator('[data-quick-action=observe]').click();
    await change('.confluence-number',layout==='list'?'41':'43');
    await save();
    await group.and(find('[data-cue=saved]')).waitFor();
    assert.deepEqual(await group.evaluate(row=>{
      const overlay = row.querySelector('.treatment-more');
      return [getComputedStyle(row.querySelector('span.card-passage'),'::before').animationName,
        getComputedStyle(overlay,'::before').content,getComputedStyle(overlay,'::after').content];
    }),['cultr-check','none','none']);
  }
  await openGroup('G01');
  await click('action_end_treatment');
  await find('#treatment_ids input').first().check();
  await save();
  await history('end_treatment').waitFor();
  assert.equal(await find('.ongoing-strip > span').count(),1);
  assert.equal(await history('treat').count(),3);

  // Leave yesterday available as a shortcut in the next form.
  const yesterday = await page.evaluate(day=>cultrDates.add(day,-1),initialDay);
  await open('G01','feed');
  await change('#performed_day input',yesterday);
  await save();

  // An ambiguous observation needs a choice. A Feed matches independently.
  await open('G02','observe');
  const early = await optionId(planned,'09:00'), late = await optionId(planned,'10:00');
  assert.equal(await selected('observe'),'');
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),false);
  assert.ok(await count.isHidden());
  await planned.selectOption(late);
  await planned.selectOption('');
  await planned.selectOption(early);
  // A choice under the reading must not shift the next group's slider.
  await modal.locator('.modal-content').evaluate(el=>Promise.all(el.getAnimations().map(a=>a.finished)));
  const y = async () => (await find('.confluence-slider').boundingBox()).y;
  const before = await y();
  await click('quick_next');
  assert.ok(Math.abs(await y()-before)<2);
  await click('quick_prev');
  assert.equal(await selected('observe'),early);
  await click('quick_reset');
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),false);
  await number.fill('0');
  assert.equal(await count.innerText(),'0 linked');
  await planned.selectOption(early);
  await find('#quick_feed').check();
  assert.equal(await count.innerText(),'2 linked');
  const feedId = await selected('feed');
  await click('quick_link_count');
  const batchObserve = review.locator('[data-kind=observe] select:visible');
  const feedRow = review.locator('div:has([data-kind=feed])');
  const batchFeed = feedRow.locator('select');
  assert.equal(await batchObserve.inputValue(),early);
  await batchObserve.selectOption(late);
  assert.equal(await selected('observe'),late);
  await feedPlan.selectOption('');
  assert.equal(await batchFeed.inputValue(),'');
  assert.equal(await count.innerText(),'1 linked');
  await screenshot('quick-linked-phone');
  const otherDay = await page.evaluate(day=>cultrDates.add(day,-2),initialDay);
  await change('#performed_day input',otherDay);
  assert.equal(await selected('observe'),late);
  assert.equal(await selected('feed'),'');
  await tap('.quick-scheduled [data-performed-day]');
  assert.equal(await day.inputValue(),initialDay);
  assert.equal(await selected('feed'),'');
  await batchFeed.selectOption(feedId);
  assert.equal(await count.innerText(),'2 linked');

  // One performed day covers both operations. Keep both details but offer
  // each different date once, even when one matches the previous save.
  const hints = quick.locator('.record-plan-date:visible');
  const shortcuts = () => hints.locator('button:visible').evaluateAll(nodes=>nodes.map(n=>n.dataset.performedDay).sort());
  const reviewDates = review.getByRole('button',{name:'Use date'});
  const previous = quick.locator('.previous-day');
  assert.equal(await previous.getAttribute('data-performed-day'),yesterday);
  await change('#performed_day input',otherDay);
  assert.ok(await previous.isVisible());
  assert.match(await hints.filter({hasText:'Observation'}).innerText(),/10:00/);
  assert.match(await hints.filter({hasText:'Feed'}).innerText(),/08:30/);
  assert.deepEqual(await shortcuts(),[initialDay]);
  assert.equal(await reviewDates.count(),1);
  await batchObserve.selectOption(await optionId(planned,'07:30'));
  assert.deepEqual(await shortcuts(),[yesterday,initialDay]);
  assert.equal(await reviewDates.count(),2);
  assert.ok(await previous.isHidden());
  // Removing Feed from the open review must also hide its Use date button.
  await find('#quick_feed').uncheck();
  assert.ok(await feedRow.isHidden());
  assert.ok(await batchObserve.isVisible());
  assert.equal(await reviewDates.count(),1);
  await find('#quick_feed').check();
  assert.ok(await feedRow.isVisible());
  assert.equal(await reviewDates.count(),2);
  await hints.filter({hasText:'Observation'}).locator('button').click();
  assert.equal(await day.inputValue(),yesterday);
  assert.deepEqual(await shortcuts(),[initialDay]);
  await batchObserve.selectOption(late);
  await hints.locator('button:visible').click();
  assert.equal(await day.inputValue(),initialDay);
  assert.equal(await reviewDates.count(),0);
  assert.ok(await previous.isVisible());
  await click('quick_next');
  assert.ok(await planned.isHidden());
  // Use date on G02 while G03 is visible. Both blank groups follow the
  // new default until a reading pins G01 to its own date.
  await batchObserve.selectOption(await optionId(batchObserve,'07:30'));
  await reviewDates.click();
  assert.equal(await day.inputValue(),yesterday);
  await find('.quick-tabs button').first().click();
  assert.equal(await day.inputValue(),yesterday);
  await number.fill('42');
  await feedRow.getByRole('button',{name:'Use date'}).click();
  assert.equal(await day.inputValue(),yesterday);
  await click('quick_reset');
  await find('.quick-tabs button').last().click();
  assert.equal(await day.inputValue(),initialDay);
  await batchObserve.selectOption('');
  assert.equal(await count.innerText(),'1 linked');
  await click('quick_prev');
  assert.equal(await selected('observe'),'');
  await planned.selectOption(late);
  assert.equal(await batchObserve.inputValue(),late);
  await find('#confluence_pct').press('End');
  assert.equal(await count.innerText(),'2 linked');
  await save();
  await openGroup('G02');
  const latest = history('observe').filter({hasText:'100% confluence'});
  await latest.locator('summary').click();
  assert.doesNotMatch(await latest.innerText(),/sampled/i);
  await open('G02','observe');
  assert.equal(await selected('observe'),early);
  assert.ok(await count.isHidden());
  assert.equal(await quick.evaluate(f=>f.hasUnsavedEntries()),false);
  await change('#performed_day input',otherDay);
  assert.equal(await selected('observe'),'');
  await change('#performed_day input',initialDay);
  assert.equal(await selected('observe'),early);
  await tap('.quick-nav strong'); // dismiss the calendar before opening Notes

  // A comment cannot silently become an observation or complete a plan.
  await tap('.quick-details > summary');
  assert.equal(await find('.quick-details > summary').innerText(),'Notes & details');
  await change('#note','Review later');
  await tap('.quick-details > summary');
  await click('quick_next');
  await change('.confluence-number','42');
  assert.equal(await saveText(),'Check G02');
  await click('save_record');
  await find('#record-error').filter({hasText:'Keep as note'}).waitFor();
  assert.ok(await keepNote.isVisible());
  await keepNote.check();
  assert.equal(await find('#record-error').count(),0);
  assert.ok(await planned.isHidden());
  assert.ok(await count.isHidden());
  await click('quick_next');
  assert.equal(await saveText(),'Save 2 groups');
  await click('quick_prev');
  assert.ok(await keepNote.isChecked());
  assert.ok(await quick.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await save();
  await openGroup('G02');
  await history('note').filter({hasText:'Review later'}).waitFor();
  assert.equal(await history('observe').count(),2);
  await open('G02','observe');
  assert.equal(await selected('observe'),early);
  await click('quick_cancel');
  await openGroup('G03');
  await history('observe').filter({hasText:'42% confluence'}).waitFor();
  assert.deepEqual(errors,[]);
  console.log('PASS: area guide, batch drafts, explicit notes, planned links, dates, navigation, rollback, washed corrections and ongoing treatment selection.');
});
