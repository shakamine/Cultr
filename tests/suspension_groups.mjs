import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'suspension-groups', async ({page,openGroup,click,tap,fill,set,save,screenshot}) => {
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const find = selector => page.locator(selector);
  const modal = find('#shiny-modal');
  const value = id => find('#'+id).inputValue();
  const conditions = id => tap('details:has(#'+id+') > summary');
  const closed = () => modal.waitFor({state:'detached'});
  const cancel = async () => {
    await modal.getByRole('button',{name:'Cancel',exact:true}).click();
    await closed();
  };
  const fits = async () => assert.deepEqual(await page.evaluate(() =>
    [...document.querySelectorAll('html,.modal-body,.culture-settings')].filter(el =>
      el.scrollWidth>el.clientWidth+1).map(el => [el.className,el.scrollWidth,el.clientWidth])),[]);

  await click('new_group');
  await conditions('culture_mode');
  assert.equal(await find('#culture_mode').isChecked(),false);
  await find('#culture_mode').check();
  await find('#volume_per_vessel_ml').waitFor();
  assert.equal(await value('volume_per_vessel_ml'),'');
  await cancel();

  // The sibling and the successor have different IDs. The successor uses
  // the original name of the second destination in this group's History.
  await openGroup('H03 kept');
  const birth = find('#details [data-event-kind=passage]').filter({hasText:'From H01'});
  await birth.locator('[data-correct-id]').click();
  await find('.tab-pane.active #dest_2_label').waitFor();
  assert.equal(await find('#destination_tabs .active a').innerText(),'H03 kept');
  await conditions('dest_2_culture_mode');
  assert.ok(await find('#dest_2_culture_mode').isChecked());
  assert.equal(await value('dest_2_volume_per_vessel_ml'),'12');
  await set('#dest_2_volume_per_vessel_ml','9');
  await click('preview');
  const review = find('#record-review');
  await review.waitFor();
  assert.match(await review.innerText(),/H03 kept/);
  assert.match(await review.innerText(),/12 mL per vessel/);
  assert.match(await review.innerText(),/9 mL per vessel/);
  assert.doesNotMatch(await review.innerText(),/H02/);
  await click('commit');
  await closed();
  await find('#details .history-identity').filter({hasText:'9 mL per vessel'}).waitFor();

  await click('action_split_group');
  await find('#retained_label').waitFor();
  assert.equal(await modal.locator('.culture-settings').count(),0);
  await cancel();

  // The primary source is Flask A. Both vessel entries use the same unit.
  await click('action_passage');
  await fill('cell_format','grouped');
  await find('#volume_ml').waitFor();
  assert.equal(await value('volume_ml'),'');
  await set('#volume_ml','27');
  await fill('count_mode','live');
  await set('#concentration','1,000');
  await set('#dest_1_label','Same type');
  await set('#dest_1_ratio','10');
  await conditions('dest_1_culture_mode');
  assert.equal(await value('dest_1_volume_per_vessel_ml'),'9');
  await click('add_output');
  await set('#dest_2_label','Changed type');
  await set('#dest_2_ratio','10');
  await conditions('dest_2_culture_mode');
  const vessel = find('#dest_2_vessel_id');
  // As planned can send a change for the already selected vessel.
  await set('#dest_2_volume_per_vessel_ml','');
  await vessel.selectOption({label:'Flask A'});
  assert.equal(await value('dest_2_volume_per_vessel_ml'),'');
  await set('#dest_2_volume_per_vessel_ml','9');
  await vessel.selectOption({label:'Flask B'});
  assert.equal(await value('dest_2_volume_per_vessel_ml'),'');
  const suggestion = find('.tab-pane.active .use-source-volume');
  await suggestion.click();
  await vessel.selectOption({label:'Flask B'});
  assert.equal(await value('dest_2_volume_per_vessel_ml'),'9');
  await set('#dest_2_volume_per_vessel_ml','5');
  const density = find('#dest_2_mode input[value=live_cells_ml]');
  await density.check();
  await set('#dest_2_density','200');
  await find('#dest_2_culture_mode').uncheck();
  assert.ok(await density.isHidden());
  assert.equal(await value('dest_2_mode input:checked'),'ratio');
  await find('#dest_2_culture_mode').check();
  await set('#dest_2_volume_per_vessel_ml','5');
  await density.check();
  assert.equal(await value('dest_2_density'),'200');
  assert.equal(await value('dest_1_volume_per_vessel_ml'),'9');
  await page.setViewportSize({width:360,height:760});
  await tap('[data-passage-step=seeding]');
  await fits();
  await screenshot('suspension-destination-phone');
  await click('preview');
  await review.waitFor();
  const cards = review.locator('.review-outputs .review-card');
  assert.equal(await cards.locator('dt:text-is("Live cells/cm²")').count(),0);
  assert.match(await cards.nth(1).innerText(),/200 \/ mL/);
  assert.match(await cards.nth(0).innerText(),/1:10/);
  await cards.nth(0).locator('summary').click();
  assert.match(await cards.nth(0).innerText(),/300 \/ mL/);
  await cards.nth(1).locator('summary').click();
  assert.match(await cards.nth(1).innerText(),/1,000 \/ flask/);
  assert.equal((await cards.nth(1).innerText()).match(/200 \/ mL/g).length,1);
  await click('commit');
  await closed();
  await page.setViewportSize({width:1280,height:800});
  await openGroup('Changed type');
  await find('#details .history-identity').filter({hasText:'5 mL per vessel'}).waitFor();
  const seeded = find('#details [data-event-kind=passage]').filter({hasText:'200 live cells/mL (target)'});
  await seeded.locator('[data-correct-id]').click();
  await find('.tab-pane.active #dest_2_density').waitFor();
  assert.equal(await value('dest_2_density'),'200');
  assert.equal(await value('volume_ml'),'27');
  await cancel();
  await click('back_to_cultures');
  await fill('inventory','frozen');
  await find('#current_table tr').filter({hasText:'Suspension lot'}).locator('[data-thaw-id]').click();
  await conditions('culture_mode');
  assert.ok(await find('#culture_mode').isChecked());
  assert.equal(await value('volume_per_vessel_ml'),'');
  await cancel();
  await click('external_thaw');
  await conditions('culture_mode');
  assert.equal(await find('#culture_mode').isChecked(),false);
  assert.equal(await value('volume_per_vessel_ml'),'');
  await cancel();
  assert.deepEqual(errors,[]);
});
console.log('PASS: registration, destination tabs, vessel defaults, independent edits and Thaw on desktop and phone layouts.');
