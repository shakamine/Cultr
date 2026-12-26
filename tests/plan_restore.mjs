import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'plan-restore',async ({page,click,tap})=>{
  const dialog=page.locator('#plan_dialog');
  const action=name=>dialog.getByRole('button',{name,exact:true}).click();
  const closed=()=>dialog.waitFor({state:'hidden'});
  const entry=title=>page.locator('.pv-open').filter({has:page.locator('.pv-title',{hasText:title})});
  const feed=entry('Medium change');
  const legacy=entry('Observation');
  async function cancel(item) {
    await item.click();
    await action('More actions');
    await action('Cancel item');
  }
  async function restore(item) {
    await item.click();
    await action('Restore');
    await tap('.plan-include input');
    await action('Restore 2 items');
    await closed();
  }
  await click('tab_plans');
  await tap('[data-plan-view=list]');
  await tap('[data-plan-status=canceled]');
  const label=()=>feed.locator('.pv-group').innerText();
  const first=await label();
  assert.match(first,/Thaw · \d{4}-\d\d-\d\d/);
  await cancel(entry('Thaw').first());
  await dialog.locator('.plan-include').waitFor();
  assert.ok((await dialog.locator('.plan-batch-row').innerText()).includes(first));
  await tap('.plan-include input');
  await action('Cancel 2 items');
  await closed();
  await page.locator('.pv-canceled').filter({has:feed}).waitFor();
  const later=await label();
  assert.notEqual(first,later);
  await restore(feed);
  await page.locator('.pv-pending').filter({has:feed}).waitFor();
  assert.equal(await label(),first);
  await feed.click();
  await action('More actions');
  await action('Schedule history');
  const log=dialog.locator('.plan-log');
  await log.first().waitFor();
  for (const [index,before,after] of [[0,later,first],[1,first,later]]) {
    const parts=await log.nth(index).locator('div').allInnerTexts();
    assert.ok(parts[0].includes(before) && parts[1].includes(after));
  }
  await action('Close');
  await cancel(legacy);
  await dialog.getByText(/Undo unavailable.*valid start/).waitFor();
  await action('Cancel item');
  await closed();
  await page.locator('.pv-canceled').filter({has:legacy}).waitFor();
  assert.equal(await page.locator('#plan_notice button').count(),0);
  await restore(legacy);
  await page.locator('.pv-pending').filter({has:entry('Passage')}).waitFor();
  console.log('PASS: original and final group names in batch history, unavailable Undo and explicit restore.');
});
