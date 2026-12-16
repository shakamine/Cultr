import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'saved-notice', async ({page,click,tap,set,fill,screenshot}) => {
  const notice = page.locator('.saved-notice');
  const modal = page.locator('#shiny-modal');
  const selected = name => page.locator('#details').getByRole('heading',{name,exact:true}).waitFor();
  const card = label => page.locator('.culture-card').filter({hasText:label});
  const order = () => page.locator('#current_table [data-culture-id]').allTextContents();
  const submit = async () => {
    await click('save_record');
    await modal.waitFor({state:'detached'});
  };

  await selected('G01');
  await click('groups_next');
  await selected('G21');
  assert.deepEqual(await order(),['G21','G22']);
  await page.setViewportSize({width:360,height:740});
  await card('G21').locator('[data-quick-action=feed]').click();
  await set('#performed_day input','2026-12-08');
  await page.locator('#washed').check();
  await page.locator('#confluence_pct').press('Home');
  await click('quick_next');
  await page.locator('#confluence_pct').press('End');
  await submit();
  await selected('G22');
  await notice.locator('summary').click();
  assert.match(await notice.innerText(),/Saved 2 groups/);
  assert.match(await notice.innerText(),/G21[\s\S]+2026-12-08[\s\S]+Washed[\s\S]+0%/);
  assert.match(await notice.innerText(),/G22[\s\S]+100%/);
  const edits = notice.locator('[data-saved-edit]');
  assert.equal(await edits.count(),3);
  assert.equal(new Set(await edits.evaluateAll(buttons=>buttons.map(b=>b.dataset.savedEdit))).size,3);
  assert.ok(await notice.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('batch-notice-phone');

  // G22 is selected. Open the companion observation on G21 directly.
  await notice.getByRole('button',{name:'Edit Observation for G21'}).click();
  await modal.locator('.modal-title').filter({hasText:'G21'}).waitFor();
  assert.equal(await page.locator('#replacement_pct').getAttribute('data-recorded'),'0');
  await fill('replacement_pct','35');
  await submit();
  await card('G21').getByText('35%',{exact:true}).waitFor();
  await selected('G22');
  assert.deepEqual(await order(),['G21','G22']);
  await tap('#culture_view [data-view=list]');
  await page.locator('#current_table tbody tr').first().waitFor();
  assert.deepEqual(await order(),['G21','G22']);
  await click('groups_prev');
  await selected('G01');
  assert.equal((await order()).at(-1),'G20');

  // Reopen to reapply the chosen sort across the page boundary.
  await click('tab_plans');
  await click('tab_cultures');
  await page.waitForFunction(()=>document.querySelector('#current_table [data-culture-id]').textContent==='G21');
  assert.deepEqual((await order()).slice(0,3),['G21','G22','G01']);
  await page.setViewportSize({width:1200,height:800});
  await set('#search','G2');
  await page.waitForFunction(()=>document.querySelectorAll('#current_table [data-culture-id]').length===3);
  await page.locator('#current_table tr').filter({hasText:'G20'}).locator('[data-quick-action=observe]').click();
  await set('#performed_day input','2026-12-09');
  await page.locator('#confluence_pct').press('End');
  await submit();
  await selected('G20');
  assert.deepEqual(await order(),['G21','G22','G20']);
  await notice.locator('.dismiss-saved').click();
  await notice.waitFor({state:'detached'});
  await fill('culture_sort','last_observation_asc');
  await fill('culture_sort','last_observation_desc');
  await page.waitForFunction(()=>document.querySelector('#current_table [data-culture-id]').textContent==='G20');
  assert.deepEqual(await order(),['G20','G21','G22']);

  // The receipt links to this save even when a later record is on the card.
  await click('observe');
  await set('#performed_day input','2026-12-05');
  await page.locator('#confluence_pct').press('Home');
  await submit();
  await notice.getByText('2026-12-05',{exact:true}).waitFor();
  await page.locator('#current_table tr').filter({hasText:'G20'}).getByText('100%').waitFor();
  await notice.locator('[data-saved-edit]').click();
  assert.equal(await page.locator('#replacement_pct').getAttribute('data-recorded'),'0');
  await tap('.modal-footer [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  // An End takes its owner off the page. Its receipt still opens that record.
  await click('action_end');
  await click('quantity-limit');
  await submit();
  await selected('G21');
  assert.deepEqual(await order(),['G21','G22']);
  await notice.getByRole('button',{name:'Edit End for G20'}).click();
  await modal.locator('.modal-title').filter({hasText:'G20'}).waitFor();
  assert.equal(await page.locator('#edit_quantity').inputValue(),'5');
  await tap('.modal-footer [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  const search = page.locator('#search');
  const register = async (label,quantity,passage) => {
    await click('new_group');
    await fill('label',label);
    await fill('quantity',quantity);
    await fill('passage',passage);
    await submit();
    await selected(label);
    assert.equal(await search.inputValue(),label);
  };
  const startPassage = async (label,quantity='1') => {
    await click('action_passage');
    await fill('dest_1_label',label);
    await fill('dest_1_quantity',quantity);
    await fill('dest_1_ratio','4');
  };
  const inventoryRestored = async () => {
    await page.locator('#current_table').getByRole('button',{name:'G01',exact:true}).waitFor();
    assert.equal(await search.inputValue(),'');
  };

  // Register filters to the source until its last dish is used.
  await register('Starter','2','3');
  await startPassage('Early');
  await submit();
  await page.locator('#details [data-event-kind=passage]').waitFor();
  assert.equal(await search.inputValue(),'Starter');
  await startPassage('Batch A','2');
  await submit();
  await inventoryRestored();
  await notice.getByRole('button',{name:'View culture Batch A'}).waitFor();

  // The automatic filter belongs to the pooled source. The primary stays active.
  await register('Batch','1','4');
  await page.locator('#current_table').getByRole('button',{name:'Batch A',exact:true}).click();
  await selected('Batch A');
  await startPassage('Combined');
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await page.locator('#extra_parents').evaluate(select => {
    const picker = select.selectize;
    picker.addItem(Object.values(picker.options).find(o=>o.label==='Batch').value);
  });
  await page.locator('#pool_counts input').waitFor();
  await page.locator('#include_freeze').check();
  await fill('cells_per_vial','100');
  await submit();
  await inventoryRestored();

  // The same text entered by the operator survives a full Passage.
  await set('#search','Batch');
  await page.waitForFunction(()=>document.querySelectorAll('#current_table [data-culture-id]').length===1);
  await selected('Batch A');
  await startPassage('Batch B');
  await submit();
  await selected('Batch B');
  assert.equal(await search.inputValue(),'Batch');
  console.log('PASS: saved record actions, stable paging and sorting, and Passage search filters.');
});
