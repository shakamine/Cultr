import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'frozen-stock', async ({page,click,fill,tap,save,screenshot}) => {
  const source = name => page.locator('#current_table td[data-column="Source culture"]')
    .filter({has:page.getByRole('button',{name,exact:true})});
  const label = 'AB1234'.repeat(20);
  const stock = page.locator('#current_table td[data-column="Stock label"]').filter({hasText:label});
  async function checkLabel() {
    assert.ok(await page.locator('#current_table').evaluate(el=>el.scrollWidth<=el.clientWidth+1));
    assert.equal(await stock.innerText(),label);
    assert.ok(await stock.evaluate(el=>{
      const text = document.createRange();
      text.selectNodeContents(el);
      return text.getClientRects().length>1 && el.scrollWidth<=el.clientWidth+1 && el.scrollHeight<=el.clientHeight+1;
    }),'the full stock label wraps within its cell');
  }
  await page.locator('#details .history-head').waitFor();
  await fill('inventory','frozen');
  const unknown = source('G01');
  const combined = source('G02');
  const pooled = source('G04');
  await combined.waitFor();
  await checkLabel();
  for (const cell of [unknown,combined,pooled]) assert.match(await cell.innerText(),/Example line/);
  assert.match(await unknown.innerText(),/P\?\s+Frozen 2026-12-04 Fri/);
  assert.match(await combined.innerText(),/P4\s+Frozen 2026-12-06 Sun/);
  assert.equal(await combined.locator('time').getAttribute('datetime'),'2026-12-06');
  assert.match(await pooled.innerText(),/G04\s*\+\s*G05\s+Pooled · P3\s+Frozen 2026-12-08 Tue/);
  await screenshot('frozen-stock');

  await page.setViewportSize({width:375,height:740});
  await checkLabel();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1));
  assert.ok(await page.locator('#current_table').evaluate(el=>el.scrollHeight<=el.clientHeight+1));
  assert.ok(await combined.locator('time').isVisible());
  const search = page.locator('#stock_search');
  assert.ok(await search.isHidden());
  await click('inventory_more');
  await search.fill(label);
  await pooled.waitFor({state:'detached'});
  assert.ok(await unknown.isVisible(),'matches a full stock label');
  await search.fill('example line');
  await pooled.waitFor();
  assert.ok(await combined.isVisible(),'matches the cell line');
  await search.fill('  g05  ');
  await combined.waitFor({state:'detached'});
  assert.ok(await pooled.isVisible(),'matches a second pool contributor');
  assert.match(await pooled.innerText(),/G04\s*\+\s*G05\s+Pooled · P3/);
  await search.fill('box b');
  await combined.waitFor();
  assert.ok(await pooled.isHidden(),'storage location');
  await search.fill('No matching vial');
  await page.locator('#current_table .empty').waitFor();
  await click('clear-stock_search');
  await pooled.waitFor();
  await click('inventory_more');
  assert.ok(await search.isHidden());
  await pooled.scrollIntoViewIfNeeded();
  assert.ok(await pooled.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('frozen-stock-mobile');
  await combined.getByRole('button').click();
  await page.locator('#source_records').filter({hasText:'Freeze & Passage'}).waitFor();
  await click('source_back');
  await page.locator('#shiny-modal').waitFor({state:'detached'});

  // A correction must update the source passage shown on the same stock.
  await page.setViewportSize({width:1280,height:800});
  await fill('inventory','active');
  await fill('search','G02');
  await page.locator('#details h2').filter({hasText:'G02'}).waitFor();
  await tap('#details [data-passage-group]');
  await page.locator('#edit_passage').waitFor();
  await fill('edit_passage','0');
  await save();
  await fill('inventory','frozen');
  await combined.filter({hasText:'P0'}).waitFor();
  assert.equal(await combined.locator('time').innerText(),'2026-12-06 Sun');

  // Editing the second contributor must not attribute the pool's passage to the first.
  await fill('inventory','active');
  await fill('search','G05');
  await page.locator('#details h2').filter({hasText:'G05'}).waitFor();
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  await fill('edit_passage','4');
  await click('preview');
  await page.locator('#record-review .record-warning').filter({hasText:'downstream pool'}).waitFor();
  await click('commit');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await fill('inventory','frozen');
  await pooled.filter({hasText:'Pooled · P4'}).waitFor();
  for (const [name,number] of [['G04',3],['G05',4]]) {
    await pooled.getByRole('button',{name,exact:true}).click();
    await page.locator('#source_records h3').filter({hasText:name}).waitFor();
    assert.equal(await page.locator('#source_records .history-number').innerText(),'P'+number);
    await click('source_back');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  }
  await screenshot('frozen-stock-corrected');
  console.log('PASS: stock labels and search, source links, pooled passage corrections and warning, freeze dates and mobile layout.');
});
