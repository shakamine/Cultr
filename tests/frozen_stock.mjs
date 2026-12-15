import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'frozen-stock', async ({page,click,fill,tap,save,screenshot}) => {
  const source = name => page.locator('#current_table td[data-column="Source culture"]')
    .filter({has:page.getByRole('button',{name,exact:true})});
  await page.locator('#details .history-head').waitFor();
  await fill('inventory','frozen');
  const unknown = source('G01');
  const combined = source('G02');
  await combined.waitFor();
  assert.match(await unknown.innerText(),/P\?\s+Frozen 2026-12-04 Fri/);
  assert.match(await combined.innerText(),/P4\s+Frozen 2026-12-06 Sun/);
  assert.equal(await combined.locator('time').getAttribute('datetime'),'2026-12-06');
  await screenshot('frozen-stock');

  await page.setViewportSize({width:375,height:740});
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1));
  assert.ok(await page.locator('#current_table').evaluate(el=>el.scrollHeight<=el.clientHeight+1));
  assert.ok(await combined.locator('time').isVisible());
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
  console.log('PASS: stock source history, corrected passage, date-only and timed freezes, and mobile layout.');
});
