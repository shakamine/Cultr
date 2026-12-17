import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'ended', async ({page,fill,click,screenshot}) => {
  const list = page.locator('#current_table');
  const row = name => list.locator('tbody tr').filter({has:page.locator('[data-culture-id]').filter({hasText:name})});
  const modal = page.locator('#shiny-modal');
  await list.locator('[data-culture-id]').first().waitFor();
  await fill('inventory','ended');
  await list.locator('td[data-column="Ended"]').first().waitFor();
  assert.deepEqual(await list.locator('th').allTextContents(),
    ['Group / cell line','Ended','Operation','Destination / reason','View']);
  assert.equal(await row('G02').locator('time').innerText(),'2026-12-06 Sun');
  assert.match(await row('G02').innerText(),/P4[\s\S]*Example line[\s\S]*Freeze & Passage/);
  assert.equal(await row('G03').locator('td[data-column="Destination / reason"]').innerText(),'Project complete');
  for (const parent of ['G04','G05']) {
    assert.deepEqual(await row(parent).locator('.ended-links button').allInnerTexts(),['G06','Stock · Lot C']);
  }
  for (const width of [1280,360]) {
    await page.setViewportSize({width,height:850});
    assert.ok(await list.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
    await screenshot('ended-'+width);
  }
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
  console.log('PASS: final operation, end date, disposal reason, pooled destinations, stock and group links.');
});
