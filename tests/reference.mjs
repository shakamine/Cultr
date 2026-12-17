import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'reference', async ({page,click,tap,change,save,screenshot}) => {
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  const ref=page.locator('#reference_page');
  const tab=key=>tap('#reference_tabs [data-value='+key+']');
  const count=range=>ref.locator('.pager-bar:visible [role=status]').filter({hasText:range}).waitFor();
  const rows=ref.locator('.reference-row:visible');
  const selected=page.locator('#details h2').filter({hasText:'G02'});
  await change('#search','G0');
  await tap('#current_table [data-culture-id]:text("G02")');
  await selected.waitFor();
  await click('masters');
  await count('1–20 of 22');
  assert.equal(await rows.count(),20);
  assert.ok(await page.locator('#inventory_page').isHidden());
  assert.equal(await page.locator('#shiny-modal').count(),0);
  await click('help_open');
  await page.locator('#help_page[open][data-topic=reference]').waitFor();
  await click('help_back');
  await screenshot('reference-lines');

  // Search the complete set and treat user text as literal, including %.
  await change('#lines_search','c21');
  await count('1–1 of 1');
  assert.match(await rows.innerText(),/Series 21/);
  await change('#lines_search','100%');
  await count('1–20 of 21');
  await click('lines_next');
  await count('21–21 of 21');
  await rows.locator('button').click();
  await change('#clone','Revised');
  await save();
  await rows.filter({hasText:'Revised'}).waitFor();
  await count('21–21 of 21');
  await tab('vessels');
  await count('1–20 of 22');
  assert.match(await rows.first().innerText(),/Example 10 cm dish/);
  await change('#vessels_search','lot 21');
  await count('1–1 of 1');
  assert.match(await rows.innerText(),/Tray 21/);
  await page.setViewportSize({width:320,height:720});
  await screenshot('reference-vessels-phone');
  assert.ok(await ref.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await click('clear-vessels_search');
  await count('1–20 of 22');
  await tab('lines');
  await count('21–21 of 21');
  assert.equal(await page.locator('#lines_search').inputValue(),'100%');

  // A rename can remove the final row on a page. Keep a valid page.
  await rows.locator('button').click();
  await change('#source','Changed');
  await save();
  await count('1–20 of 20');
  await change('#lines_search','No match');
  await ref.getByText('No matches.').waitFor();
  await click('clear-lines_search');
  await count('1–20 of 22');
  await click('lines_next');
  await count('21–22 of 22');
  await click('lines_prev');
  await count('1–20 of 22');
  await click('reference_close');
  await selected.waitFor();
  assert.equal(await page.locator('#search').inputValue(),'G0');
  assert.ok(await page.locator('#masters').isHidden());
  const title = await page.locator('#inventory_title h1').boundingBox();
  const register = await page.locator('#new_group').boundingBox();
  assert.ok(register.y < title.y+title.height && register.y+register.height > title.y);
  await tap('.display-options summary');
  await click('mobile_masters');
  await ref.waitFor();
  assert.ok(await page.locator('#mobile_masters').isHidden());
  await tap('.mast .brand');
  await selected.waitFor();
  // Reference data is also accessible from Options while Backups covers the workspace.
  for (const tabId of ['tab_cultures','tab_plans']) {
    await click(tabId);
    await tap('.display-options summary');
    await click('backup_open');
    await page.locator('#backup_page').waitFor();
    await tap('.display-options summary');
    await click('mobile_masters');
    await ref.waitFor();
    assert.ok(await page.locator('#backup_page').isHidden());
    assert.equal(await page.locator('.workspace-nav [aria-current=page]').getAttribute('id'),'tab_cultures');
    await click('reference_close');
    await selected.waitFor();
  }
  assert.deepEqual(errors,[]);
  console.log('PASS: reference tabs, search across pages, editing, phone layout and retained inventory.');
});
