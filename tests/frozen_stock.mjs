import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'frozen-stock', async ({page,click,fill,tap,save,screenshot}) => {
  const source = name => page.locator('#current_table tr.stock-lot')
    .filter({has:page.getByRole('button',{name,exact:true})});
  const label = 'AB1234'.repeat(20);
  const stock = page.getByRole('button',{name:label,exact:true});
  async function checkLabel() {
    assert.ok(await page.locator('#current_table').evaluate(el=>el.scrollWidth<=el.clientWidth+1));
    assert.equal(await stock.textContent(),label);
    await stock.click();
    const detail=page.locator('.stock-detail:visible');
    assert.equal(await detail.locator('strong').innerText(),label);
    assert.ok(await detail.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
    await combined.locator('.stock-label').click();
    assert.equal(await detail.locator('strong').innerText(),'Lot B');
    await combined.locator('.stock-label').click();
  }
  await page.locator('#current_table [data-culture-id]').first().waitFor();
  await fill('inventory','frozen');
  const unknown = source('G01');
  const combined = source('G02');
  const pooled = source('G04');
  await combined.waitFor();
  await checkLabel();
  const header=page.locator('.stock-heading').first();
  assert.match(await header.innerText(),/Example Line \/ Second clone/);
  await header.click();
  assert.ok(await pooled.isHidden());
  await header.click();
  assert.equal(await unknown.locator('.stock-rack svg').count(),3);
  assert.equal(await unknown.locator('.stock-pass').innerText(),'P?');
  assert.equal(await unknown.locator('time').innerText(),'2026-12-04 Fri');
  assert.equal(await combined.locator('.stock-pass').innerText(),'P4');
  assert.equal(await combined.locator('time').getAttribute('datetime'),'2026-12-06');
  assert.match(await pooled.locator('.stock-source').innerText(),/G04\s*\+\s*G05/);
  assert.equal(await pooled.locator('.stock-pass').innerText(),'P3');
  assert.deepEqual(await page.locator('#current_table time').evaluateAll(nodes=>nodes.map(el=>el.dateTime)),
    ['2026-12-08','2026-12-06','2026-12-04']);
  await screenshot('frozen-stock');

  await page.setViewportSize({width:375,height:740});
  await checkLabel();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1));
  assert.ok(await page.locator('#current_table').evaluate(el=>el.scrollHeight<=el.clientHeight+1));
  assert.ok(await combined.locator('time').isVisible());
  const search = page.locator('#stock_search');
  assert.ok(await search.isVisible());
  await search.fill('clone P4 2026-12');
  await pooled.waitFor({state:'detached'});
  assert.ok(await combined.isVisible());
  await tap('.stock-filters');
  const allClones={label:'Example Line · All clones'};
  await page.locator('#stock_scope').selectOption(allClones);
  await page.locator('#stock_order').selectOption('oldest');
  await tap('.stock-filters');
  await tap('#clear-stock_search');
  await unknown.waitFor();
  await page.locator('#inventory_title').filter({hasText:'7 vials'}).waitFor();
  // Oldest first sorts within each clone, while the newest group stays first.
  assert.equal(await page.locator('.stock-lot time').first().innerText(),'2026-12-06 Sun');
  await tap('.stock-chips button[aria-label="Remove Oldest first"]');
  await page.locator('.stock-lot time').first().filter({hasText:'2026-12-08'}).waitFor();
  await search.fill(label);
  await pooled.waitFor({state:'detached'});
  assert.ok(await unknown.isVisible(),'matches a full stock label');
  await search.fill('example line');
  await pooled.waitFor();
  assert.ok(await combined.isVisible(),'matches the cell line');
  await search.fill('  g05  ');
  await combined.waitFor({state:'detached'});
  assert.ok(await pooled.isVisible(),'matches a second pool contributor');
  assert.equal(await pooled.locator('.stock-pass').innerText(),'P3');
  await search.fill('box b');
  await combined.waitFor();
  assert.ok(await pooled.isHidden(),'storage location');
  await search.fill('No matching vial');
  await page.locator('#current_table .empty').waitFor();
  await tap('.stock-reset');
  await pooled.waitFor();
  assert.equal(await search.inputValue(),'');
  assert.ok(await search.isVisible());
  assert.equal(await page.locator('#stock_scope').inputValue(),'');
  await pooled.scrollIntoViewIfNeeded();
  assert.ok(await pooled.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('frozen-stock-mobile');
  await combined.getByRole('button',{name:'G02',exact:true}).click();
  await page.locator('#details .history-list').filter({hasText:'Freeze & Passage'}).waitFor();
  assert.equal(await page.locator('#group_header h2').innerText(),'G02');

  // A correction must update the source passage shown on the same stock.
  await page.setViewportSize({width:1280,height:800});
  await tap('#details [data-passage-group]');
  await page.locator('#edit_passage').waitFor();
  await fill('edit_passage','0');
  await save();
  await tap('#back_to_cultures');
  await combined.filter({hasText:'P0'}).waitFor();
  assert.equal(await page.locator('#inventory').inputValue(),'frozen');
  assert.equal(await combined.locator('time').innerText(),'2026-12-06 Sun');

  // Editing the second contributor must not attribute the pool's passage to the first.
  await pooled.getByRole('button',{name:'G05',exact:true}).click();
  await page.locator('#group_header h2').filter({hasText:'G05'}).waitFor();
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  await fill('edit_passage','4');
  await click('preview');
  await page.locator('#record-review .record-warning').filter({hasText:'downstream pool'}).waitFor();
  await click('commit');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await tap('#back_to_cultures');
  await pooled.locator('.stock-pass').filter({hasText:'P4'}).waitFor();
  for (const [name,number] of [['G04',3],['G05',4]]) {
    await pooled.getByRole('button',{name,exact:true}).click();
    await page.locator('#group_header h2').filter({hasText:name}).waitFor();
    assert.equal(await page.locator('#group_header .history-number').innerText(),'P'+number);
    await tap('#back_to_cultures');
    await pooled.waitFor();
  }
  await screenshot('frozen-stock-corrected');
  await tap('#tab_plans');
  await tap('[data-plan-view=list]');
  await tap('.pv-open');
  await page.locator('#plan_dialog').getByRole('button',{name:'Record now',exact:true}).click();
  const picker=page.locator('.stock-picker');
  await picker.locator('.stock-filters').click();
  const scope=picker.locator('#pick_scope');
  await scope.selectOption({label:'Example line / Example clone'});
  await picker.locator('.stock-heading').filter({hasText:'3 vials'}).waitFor();
  await picker.locator('.stock-lot').filter({hasText:'Lot C'}).waitFor({state:'detached'});
  await scope.selectOption(allClones);
  await picker.locator('.stock-lot').filter({hasText:'Lot C'}).waitFor();
  assert.equal(await picker.locator('.stock-lot').count(),3);
  await page.locator('#pick_search').fill('G05');
  await picker.locator('[data-source-id]').filter({hasText:'G01'}).waitFor({state:'detached'});
  await picker.locator('.stock-heading').filter({hasText:'1 lot'}).waitFor();
  await picker.locator('.stock-label').click();
  for (const name of ['G04','G05']) {
    const source=picker.getByRole('button',{name,exact:true});
    await source.click();
    const view=page.locator('#stock_history');
    await view.locator('.modal-title').filter({hasText:name}).waitFor();
    assert.equal(await view.locator('[data-correct-id], .saved-plan, .history-select').count(),0);
    await view.locator('.history-event summary').first().click();
    await view.locator('.history-body').first().waitFor();
    await tap('#pick_back');
    assert.equal(await picker.locator('#pick_search').inputValue(),'G05');
    assert.ok(await picker.locator('.stock-detail').isVisible());
    assert.ok(await source.evaluate(el=>el===document.activeElement));
  }
  await tap('#pick_table [data-thaw-id]');
  await page.locator('.thaw-stock strong').filter({hasText:'Lot C'}).waitFor();
  console.log('PASS: stock labels and search, source links, pooled passage corrections and warning, freeze dates and mobile layout.');
});
