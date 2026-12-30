import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'ended', async ({page,fill,click,tap,openGroup,screenshot}) => {
  const list = page.locator('#current_table');
  const row = name => list.locator('tbody tr').filter({has:page.locator('[data-culture-id]').filter({hasText:name})});
  const modal = page.locator('#shiny-modal');
  const activeSort = page.locator('#culture_sort');
  const endedSort = page.locator('#ended_sort');
  const order = labels => page.waitForFunction(expected=>
    Array.from(document.querySelectorAll('#current_table tbody [data-culture-id]'),b=>b.textContent).join()===expected.join(),labels);
  const newest = ['From B','G03','G04','G05','G02','G01','Earlier'];
  const oldest = ['Earlier','G01','G02','G03','G04','G05','From B'];
  await list.locator('[data-culture-id]').first().waitFor();
  await activeSort.selectOption('label_asc');
  // Leaving Reuse via Reference data can keep the hidden History mounted.
  await openGroup('G06');
  await tap('#group_records .history-plan-toggle');
  await tap('#group_records .history-select');
  await tap('.display-options summary');
  await tap('#reference_open');
  await page.locator('#reference_page').waitFor();
  await tap('.mast .brand');
  await list.waitFor();
  await fill('inventory','ended');
  await list.locator('td[data-column="Ended"]').first().waitFor();
  await row('G02').locator('[data-lineage-id]').click();
  await page.locator('#group_lineage[aria-current]').waitFor();
  await page.locator('#group_header h2').filter({hasText:'G02'}).waitFor();
  await tap('#back_to_cultures');
  await list.waitFor();
  assert.ok(await activeSort.isHidden());
  assert.equal(await endedSort.inputValue(),'end_date_desc');
  assert.deepEqual(await endedSort.locator('option').allTextContents(),[
    'End date · newest first','End date · oldest first',...await activeSort.locator('option').allTextContents()
  ]);
  await order(newest);
  await endedSort.selectOption('end_date_asc');
  await order(oldest);
  await fill('search','G0');
  await order(oldest.slice(1,-1));
  await fill('search','');
  await order(oldest);
  await fill('inventory','active');
  await list.locator('.culture-card').first().waitFor();
  assert.equal(await activeSort.inputValue(),'label_asc');
  assert.equal(await activeSort.locator('option[value^=end_date]').count(),0);
  await fill('inventory','ended');
  await order(oldest);
  assert.equal(await endedSort.inputValue(),'end_date_asc');
  assert.deepEqual(await list.locator('th').allTextContents(),
    ['Group / cell line','Ended','Operation','Destination / reason','View']);
  assert.equal(await row('G02').locator('time').innerText(),'2026-12-06 Sun');
  assert.match(await row('G02').innerText(),/P4[\s\S]*Example line[\s\S]*Freeze & Passage/);
  assert.equal(await row('G03').locator('td[data-column="Destination / reason"]').innerText(),'Project complete');
  for (const parent of ['G04','G05']) {
    assert.deepEqual(await row(parent).locator('.ended-links button').allInnerTexts(),['G06','Stock · Lot C']);
  }
  const chart = list.locator('.ended-timeline');
  const lane = name => chart.locator('.lineage-lane').filter({has:page.locator('[data-culture-id]').filter({hasText:name})});
  await fill('ended_view','lineage');
  await lane('G02').waitFor();
  assert.ok(await endedSort.isHidden());
  await page.locator('#ended_month option[value="2026-12"]').waitFor({state:'attached'});
  assert.equal(await page.locator('#ended_month').inputValue(),'2026-12');
  assert.equal(await lane('G02').locator('time').innerText(),'2026-12-06 Sun');
  assert.equal(await chart.locator('.lineage-link.passage').count(),1);
  assert.equal(await chart.locator('.lineage-link.thaw').count(),1);
  assert.equal(await lane('Earlier').count(),0);
  for (const width of [1280,390,320]) {
    await page.setViewportSize({width,height:850});
    assert.ok(await list.evaluate(el=>el.scrollWidth<=el.clientWidth+1 &&
      document.documentElement.scrollWidth<=innerWidth+1),'lineage fits '+width);
    await screenshot('ended-lineage-'+width);
  }
  await fill('ended_span','2');
  await lane('Earlier').locator('.earlier').waitFor();
  await lane('G02').locator('[data-lineage-id]').click();
  await page.locator('#lineage_view .lineage-summary').waitFor();
  await click('back_to_cultures');
  await lane('Earlier').waitFor();
  await page.setViewportSize({width:1280,height:850});
  // A response to one month must not overwrite a newer selection.
  const option = await page.locator('#ended_month option[value="2026-11"]').elementHandle();
  await fill('ended_month','2026-11');
  await lane('G02').waitFor({state:'detached'});
  assert.ok(await option.evaluate(el=>el.isConnected),'unchanged month choices stay in place');
  await lane('Earlier').waitFor();
  await fill('search','G03');
  await lane('G03').waitFor();
  assert.equal(await chart.locator('.lineage-link').count(),0);
  await lane('G03').locator('[data-culture-id]').click();
  await page.locator('#details .history-list').filter({hasText:'Project complete'}).waitFor();
  await click('back_to_cultures');
  await chart.waitFor();
  await fill('search','');
  await fill('ended_view','list');
  await order(oldest);
  await endedSort.selectOption('end_date_desc');
  await order(newest);
  for (const width of [1280,360]) {
    await page.setViewportSize({width,height:850});
    assert.ok(await list.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
    await screenshot('ended-'+width);
  }
  await click('inventory_more');
  await endedSort.selectOption('end_date_asc');
  await order(oldest);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await screenshot('ended-sort-phone');
  await click('inventory_more');
  await row('G01').locator('[data-read-stock]').click();
  const longLabel = modal.locator('.review-card-head strong');
  assert.equal(await longLabel.innerText(),'AB1234'.repeat(20));
  assert.ok(await modal.locator('.review-card').evaluate(card=>card.scrollWidth<=card.clientWidth+1));
  await modal.locator('.modal-footer button').click();
  await modal.waitFor({state:'detached'});
  await row('G02').locator('[data-source-id]').click();
  await page.locator('#details .history-list').filter({hasText:'Project complete'}).waitFor();
  assert.equal(await page.locator('#group_header h2').innerText(),'G03');
  await click('back_to_cultures');
  await list.waitFor();
  assert.equal(await page.locator('#inventory').inputValue(),'ended');
  await row('G05').locator('[data-read-stock]').click();
  await modal.locator('.review-card').filter({hasText:'Lot C'}).waitFor();
  assert.match(await modal.innerText(),/2 remaining[\s\S]*Box C/);
  await modal.locator('.modal-footer button').click();
  await row('G03').locator('[data-culture-id]').click();
  await page.locator('#details').filter({hasText:'Project complete'}).waitFor();
  console.log('PASS: end date sorting, final operation, disposal reason, pooled destinations, stock and group links.');
});
