import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'passage-shortfall', async ({page, openGroup, click, fill, set}) => {
  const selected = name => page.locator('#details').getByRole('heading',{name,exact:true}).waitFor();
  const review = page.locator('#record-review');
  const warning = review.locator('.record-warning').filter({hasText:/exceed|insufficient/i}).first();
  const passage = page.locator('#details [data-event-kind=passage]');
  async function confirmWarning() {
    await warning.waitFor();
    await review.getByRole('button',{name:'Save record',exact:true}).click();
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  }

  await openGroup('G01');
  await fill('cell_format','grouped');
  await click('action_passage');
  await set('#volume_ml','1');
  await set('#dest_1_label','Fixture child');
  await set('#dest_1_quantity','2');
  await set('#dest_1_ratio','1');

  // G01 has only five vessels. An invalid debit must never offer confirmation.
  await set('#harvested','6');
  await click('save_record');
  const error = page.locator('.shiny-notification-error').filter({hasText:/Passage for "G01".*5 vessels available.*entered 6/i});
  await error.waitFor();
  assert.doesNotMatch(await error.innerText(),/harvested\s*[—:]/i);
  assert.equal(await review.count(),0);

  // With a valid debit the calculated shortfall is reviewable on both paths.
  await set('#harvested','1');
  await click('save_record');
  await warning.waitFor();
  await review.getByRole('button',{name:'Back to edit'}).click();
  await review.waitFor({state:'detached'});
  assert.equal(await page.locator('#dest_1_quantity').inputValue(),'2');
  await click('preview');
  await confirmWarning();
  await page.locator('.saved-notice [data-saved-view]').click();
  await selected('Fixture child');
  await passage.locator('.history-headline').filter({hasText:'From G01 · 2 dishes'}).waitFor();

  // A revised target also needs confirmation, without a second inventory debit.
  await passage.locator('[data-correct-id]').click();
  await page.locator('#volume_ml').waitFor();
  assert.equal(await page.locator('#volume_ml').inputValue(),'1');
  assert.equal(await page.locator('#counter_preset,#consumed_ul,#uncorrected_dilution,#instrument').count(),0);
  await fill('count_mode','live');
  await set('#concentration','3');
  await fill('dest_1_mode','live_cells');
  await set('#dest_1_cells','11');
  await click('save_record');
  await confirmWarning();
  await passage.locator('.history-headline').filter({hasText:'11 live cells/dish (target)'}).waitFor();
  await click('back_to_cultures');
  await fill('search','G01');
  await openGroup('G01');
  assert.match(await page.locator('#details .detail-head').innerText(),/4 × Example 10 cm dish/);
  assert.equal(await passage.count(),1);
  console.log('PASS: Passage warnings on Save, Preview and edit, with source inventory enforced.');
});
