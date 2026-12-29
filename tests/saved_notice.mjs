import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'saved-notice', async ({page,openGroup,openTab,click,tap,set,fill,save,screenshot}) => {
  const notice = page.locator('.saved-notice');
  const modal = page.locator('#shiny-modal');
  const batch = modal.locator('.saved-batch');
  const reading = modal.locator('.confluence-number');
  const highlight = modal.locator('.confluence-field.edit-changed');
  const editIds = parent => parent.locator('[data-saved-edit]').evaluateAll(buttons=>buttons.map(b=>b.dataset.savedEdit));
  const reviewBatch = async () => {
    await click('review_batch');
    await batch.waitFor();
    return editIds(batch);
  };
  const cancel = async () => {
    await tap('.modal-footer [data-dismiss=modal]');
    await modal.waitFor({state:'detached'});
  };
  const back = async () => {
    if (await page.locator('#group_page').isVisible()) await click('back_to_cultures');
    await page.locator('#inventory_page').waitFor();
  };
  const listed = name => page.locator('#current_table').getByRole('button',{name,exact:true}).waitFor();
  const selected = name => page.locator('#details').getByRole('heading',{name,exact:true}).waitFor();
  const card = label => page.locator('.culture-card').filter({hasText:label});
  const order = () => page.locator('#current_table [data-culture-id]').allTextContents();
  const submit = async () => {
    await click('save_record');
    await modal.waitFor({state:'detached'});
  };

  await listed('G01');
  assert.equal(await page.locator('#review_batch').count(),0);
  await click('groups_next');
  await listed('G21');
  assert.deepEqual(await order(),['G21','G22']);
  await page.setViewportSize({width:375,height:667});
  await page.emulateMedia({reducedMotion:'reduce'});
  await tap('.display-options > summary');
  await tap('#theme_choice [data-mode=dark]');
  await tap('#culture_view [data-view=compact]');
  await page.locator('.compact-grid').waitFor();
  await card('G21').locator('[data-quick-action=feed]').click();
  assert.equal(await modal.locator('.modal-content').evaluate(el=>getComputedStyle(el).animationName),'none');
  await set('#performed_day input','2026-12-08');
  await page.locator('#washed').check();
  await page.locator('#confluence_pct').press('Home');
  await click('quick_next');
  await page.locator('#confluence_pct').press('End');
  await submit();
  await listed('G22');
  await notice.waitFor();
  assert.equal(await notice.getAttribute('data-seconds'),'10');
  assert.equal(await page.locator('.culture-card[data-cue=saved]').count(),2);
  assert.ok(await card('G21').evaluate(el=>{
    window.cultrFeedback.mark(el);
    return el.dataset.cue==='saved' && getComputedStyle(el).animationName==='none' &&
      getComputedStyle(el.querySelector('.card-passage'),'::before').animationName==='none';
  }));
  assert.equal(await notice.locator('details[open]').count(),0);
  await notice.locator('summary').click();
  assert.match(await notice.innerText(),/Saved 2 groups/);
  assert.match(await notice.innerText(),/G21[\s\S]+2026-12-08[\s\S]+Washed[\s\S]+0%/);
  assert.match(await notice.innerText(),/G22[\s\S]+100%/);
  const ids = await editIds(notice);
  assert.equal(ids.length,3);
  assert.equal(new Set(ids).size,3);
  assert.ok(await notice.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('batch-notice-phone');

  // G22 is selected. Open the companion observation on G21 directly.
  await notice.getByRole('button',{name:'Edit Observation for G21'}).click();
  await modal.locator('.modal-title').filter({hasText:'G21'}).waitFor();
  assert.equal(await reading.inputValue(),'0');
  await set('.confluence-number','1.5');
  assert.ok(await highlight.isVisible());
  await set('.confluence-number','0.0');
  assert.ok(await highlight.isHidden());
  await fill('replacement_pct','35');
  assert.ok(await highlight.isVisible());
  await set('#performed_day input','2026-12-09');
  await submit();
  await card('G21').getByText('35%',{exact:true}).waitFor();
  await listed('G22');
  assert.deepEqual(await order(),['G21','G22']);
  assert.ok(await page.locator('.compact-grid').isVisible());
  await page.emulateMedia({reducedMotion:'no-preference'});
  assert.deepEqual(await reviewBatch(),ids);
  assert.deepEqual(await batch.locator('time').allTextContents(),['2026-12-08','2026-12-09','2026-12-08']);
  assert.match(await batch.innerText(),/G21[\s\S]*35%[\s\S]*G22/);
  assert.ok(await batch.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('last-batch-phone');
  await batch.getByRole('button',{name:'Edit Observation for G21'}).click();
  assert.equal(await reading.inputValue(),'35');
  assert.ok(await highlight.isHidden());
  await fill('replacement_pct','80');
  assert.ok(await highlight.isVisible());
  await set('.confluence-number','35');
  assert.ok(await highlight.isHidden());
  await set('.confluence-number','80');
  await click('pick_void');
  const summary = page.locator('#record-review .review-card');
  await summary.waitFor();
  assert.match(await summary.innerText(),/35% confluence/);
  assert.doesNotMatch(await summary.innerText(),/80%/);
  await click('edit_record');
  await cancel();

  // A canceled preview must not block the next edit or change either record.
  assert.deepEqual(await reviewBatch(),ids);
  await batch.getByRole('button',{name:'Edit Feed for G21'}).click();
  await click('pick_void');
  await summary.waitFor();
  assert.match(await summary.innerText(),/Washed/);
  await click('confirm_void');
  await modal.waitFor({state:'detached'});
  assert.deepEqual(await reviewBatch(),ids.slice(1));
  assert.match(await modal.innerText(),/1 voided record omitted/);
  await cancel();
  await listed('G22');
  await tap('#culture_view [data-view=list]');
  await page.locator('#current_table tbody tr').first().waitFor();
  assert.deepEqual(await order(),['G21','G22']);
  await click('groups_prev');
  await listed('G01');
  assert.equal((await order()).at(-1),'G20');

  // Reopen to reapply the chosen sort across the page boundary.
  await click('tab_plans');
  await click('tab_cultures');
  await page.waitForFunction(()=>document.querySelector('#current_table [data-culture-id]').textContent==='G21');
  assert.deepEqual((await order()).slice(0,3),['G21','G22','G01']);
  await page.setViewportSize({width:1200,height:800});
  await set('#search','G2');
  await page.waitForFunction(()=>document.querySelectorAll('#current_table [data-culture-id]').length===3);
  // The lineage heading also contains G20. Follow the selectable culture row.
  const g20 = page.locator('#current_table tr').filter({has:page.getByRole('button',{name:'G20',exact:true})});
  await g20.locator('[data-quick-action=observe]').click();
  await set('#performed_day input','2026-12-10');
  await page.locator('#confluence_pct').press('End');
  await submit();
  await listed('G20');
  assert.deepEqual(await order(),['G21','G22','G20']);
  await notice.locator('.dismiss-saved').click();
  await notice.waitFor({state:'detached'});
  assert.deepEqual(await reviewBatch(),ids.slice(1));
  await cancel();
  await fill('culture_sort','last_observation_asc');
  await fill('culture_sort','last_observation_desc');
  await page.waitForFunction(()=>document.querySelector('#current_table [data-culture-id]').textContent==='G20');
  assert.deepEqual(await order(),['G20','G21','G22']);

  // The receipt links to this save even when a later record is on the card.
  await g20.locator('[data-quick-action=observe]').click();
  await set('#performed_day input','2026-12-05');
  await page.locator('#confluence_pct').press('Home');
  await submit();
  await notice.getByText('2026-12-05',{exact:true}).waitFor();
  await g20.getByText('100%').waitFor();
  await notice.locator('[data-saved-edit]').click();
  assert.equal(await reading.inputValue(),'0');
  await tap('.modal-footer [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  // An End takes its owner off the page. Its receipt still opens that record.
  await openGroup('G20');
  await click('action_end');
  await click('quantity-limit');
  await submit();
  await back();
  await g20.waitFor({state:'detached'});
  await listed('G21');
  assert.deepEqual(await order(),['G21','G22']);
  await notice.getByRole('button',{name:'Edit End for G20'}).click();
  await modal.locator('.modal-title').filter({hasText:'G20'}).waitFor();
  assert.equal(await page.locator('#edit_quantity').inputValue(),'5');
  await tap('.modal-footer [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  const search = page.locator('#search');
  const register = async (label,quantity,passage) => {
    await back();
    const prior = await search.inputValue();
    await click('new_group');
    await fill('label',label);
    await fill('quantity',quantity);
    await fill('passage',passage);
    await submit();
    await selected(label);
    assert.equal(await search.inputValue(),prior);
  };
  const startPassage = async (label,quantity='1') => {
    await click('action_passage');
    await fill('dest_1_label',label);
    await fill('dest_1_quantity',quantity);
    await fill('dest_1_ratio','4');
  };
  const pool = async label => {
    await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
    await page.locator('#extra_parents').evaluate((select,label) => {
      const picker = select.selectize;
      picker.addItem(Object.values(picker.options).find(o=>o.label===label).value);
    },label);
    await page.locator('#pool_counts input').waitFor();
  };
  const inventoryRestored = async () => {
    await back();
    assert.equal(await search.inputValue(),'');
    if (await page.locator('#groups_prev').isVisible()) await click('groups_prev');
    await listed('G01');
  };

  // Register a group outside the current search and keep its History usable.
  await register('Starter','2','3');
  await startPassage('Early');
  await submit();
  await page.locator('#details [data-event-kind=passage]').waitFor();
  assert.equal(await search.inputValue(),'G2');
  await startPassage('Batch A','2');
  await submit();
  await back();
  assert.equal(await search.inputValue(),'G2');
  await notice.getByRole('button',{name:'View culture Batch A'}).waitFor();

  // Pooling the newly registered group leaves the primary active.
  await set('#search','Batch');
  await listed('Batch A');
  await register('Batch','1','4');
  await openGroup('Batch A');
  await selected('Batch A');
  await startPassage('Combined');
  await pool('Batch');
  await page.locator('#include_freeze').check();
  await fill('cells_per_vial','100');
  await click('preview');
  const flow = page.locator('#record-review .review-flow');
  await flow.waitFor();
  assert.deepEqual(await flow.locator('.flow-source strong').allInnerTexts(),['Batch A','Batch']);
  assert.deepEqual(await flow.locator('.flow-balance span:last-child').allInnerTexts(),
    ['1 remains','Group ends']);
  assert.deepEqual(await flow.locator('.review-outputs .flow-passage').allInnerTexts(),['P5','P4']);
  await click('edit_record');
  await submit();
  await back();
  assert.equal(await search.inputValue(),'Batch');

  // A manual search survives a full Passage.
  // Grouped search also finds Combined through its pooled origin Batch.
  await listed('Combined');
  assert.deepEqual((await order()).sort(),['Batch A','Combined']);
  await openGroup('Batch A');
  await startPassage('Batch B');
  await submit();
  await openGroup('Batch B');
  assert.equal(await search.inputValue(),'Batch');

  // View culture selects the successor by ID even when the label stays the same.
  const endSuccessor = async label => {
    const prior = await search.inputValue();
    await startPassage(label);
    await submit();
    const view = notice.getByRole('button',{name:`View culture ${label}`});
    const id = await view.getAttribute('data-saved-view');
    await view.click();
    await view.waitFor({state:'detached'});
    await page.locator(`#details [data-group-id="${id}"]`).waitFor();
    assert.equal(await search.inputValue(),prior);
    await click('action_end');
    await submit();
    await notice.getByRole('button',{name:`Edit End for ${label}`}).waitFor();
    await back();
  };
  await back();
  await set('#search','Batch B');
  await openGroup('Batch B');
  await endSuccessor('Batch B');
  assert.equal(await search.inputValue(),'Batch B');
  await page.locator('#current_table .empty').waitFor();

  await click('clear-search');
  await listed('G01');
  await register('Repeat','1','3');
  await endSuccessor('Repeat');
  await inventoryRestored();

  // A correction exhausts both sources without replacing a manual search.
  await set('#search','Pair');
  await page.locator('#current_table .empty').waitFor();
  await register('Pair A','2','4');
  await register('Pair','2','4');
  await openGroup('Pair A');
  await selected('Pair A');
  await startPassage('Pooled');
  await pool('Pair');
  await submit();
  assert.equal(await search.inputValue(),'Pair');
  await notice.getByRole('button',{name:'Edit Passage for Pair A'}).click();
  await set('#harvested','2');
  await set('#collection_section input[id^=harvest_]','2');
  await save();
  await back();
  assert.equal(await search.inputValue(),'Pair');
  await click('clear-search');
  await listed('G01');

  // A new batch replaces the first one, survives notification expiry and
  // belongs only to this tab's Shiny session.
  await page.clock.install();
  await tap('#current_table [data-quick-action=observe]');
  await page.locator('#confluence_pct').press('Home');
  await click('quick_next');
  await page.locator('#confluence_pct').press('End');
  await submit();
  await notice.locator('summary').waitFor();
  const latest = await editIds(notice);
  assert.equal(latest.length,2);
  assert.ok(latest.every(id=>!ids.includes(id)));
  await page.clock.fastForward(32000);
  await notice.waitFor({state:'detached'});
  assert.deepEqual(await reviewBatch(),latest);
  await cancel();
  const other = await openTab();
  await other.page.locator('#inventory_title h1').waitFor();
  assert.equal(await other.page.locator('#review_batch').count(),0);
  await other.page.close();
  for (const id of latest) {
    await reviewBatch();
    await batch.locator(`[data-saved-edit="${id}"]`).click();
    await click('pick_void');
    await click('confirm_void');
    await modal.waitFor({state:'detached'});
  }
  await page.locator('#review_batch').waitFor({state:'detached'});
  console.log('PASS: session batch review, saved record actions, stable paging and sorting, and Passage search filters.');
});
