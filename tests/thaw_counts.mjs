import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'thaw-counts', async ({page, click, fill, set, save, tap}) => {
  const selected = name => page.locator('#details').getByRole('heading', {name, exact:true}).waitFor();
  const label = page.getByLabel('Cells per vial (label)');
  const mode = page.locator('input[name=count_mode]:checked');
  const modal = page.locator('#shiny-modal');
  const countingDetails = () => tap('.extra-fields:has(#instrument) > summary');
  async function cancelEdit() {
    await modal.getByRole('button',{name:'Cancel'}).click();
    await modal.waitFor({state:'detached'});
  }
  await selected('G01');
  await fill('cell_format','grouped');

  // The Freeze reading and the label must survive independently.
  await click('action_freeze');
  await set('#performed_day input','2026-12-04');
  await fill('label','Fixture stock');
  await fill('vials','3');
  await fill('vial_mode','cells');
  await fill('cells_per_vial','17');
  await tap('input[name=count_mode][value=live]');
  await set('#concentration','29');
  await set('#volume_ml','2');
  await countingDetails();
  await set('#instrument','Fixture counter');
  await set('#preset_name','Fixture preset');
  await click('save_preset');
  await page.waitForFunction(() => document.querySelector('#counter_preset')?.value === 'Fixture preset');
  await save();
  await tap('#details [data-event-kind=freeze] [data-correct-id]');
  assert.equal(await page.locator('#cells_per_vial').inputValue(),'17');
  assert.equal(await mode.inputValue(),'live');
  assert.equal(await page.locator('#concentration').inputValue(),'29');
  assert.equal(await page.locator('#volume_ml').inputValue(),'2');
  assert.equal(await page.locator('#instrument').inputValue(),'Fixture counter');
  await cancelEdit();

  // A managed thaw starts with a copy of the stock label only.
  await fill('inventory','frozen');
  await tap('#current_table [data-thaw-id]');
  assert.equal(await label.inputValue(),'17');
  assert.equal(await mode.inputValue(),'');
  await set('#performed_day input','2026-12-07');
  await set('#vials','2');
  await set('#cells_per_vial','23');
  await fill('label','Managed');
  await save();
  await selected('Managed');
  const thaw = page.locator('#details [data-event-kind=thaw]');
  await thaw.locator('[data-correct-id]').click();
  assert.equal(await label.inputValue(),'23');
  assert.equal(await mode.inputValue(),'');
  assert.equal(await modal.locator('#performed_mode').inputValue(),'day');
  assert.equal(await modal.locator('#performed_day input').inputValue(),'2026-12-07');

  await set('#edit_group_label','reserved');
  await click('save_record');
  await modal.locator('#record-error').filter({hasText:'reserved for a planned group'}).waitFor();
  await set('#edit_group_label','Managed');

  // Reject an impossible date, then correct the same record without another stock debit.
  await set('#performed_day input','2026-12-03');
  await click('preview');
  await page.locator('.shiny-notification-error').filter({hasText:/cannot be before the Freeze.*2026-12-04/}).waitFor();
  assert.equal(await thaw.locator('.history-time').innerText(),'2026-12-07');
  await set('#performed_day input','2026-12-05');
  await fill('performed_mode','pick');
  await set('#performed_clock','09:17');
  await click('preview');
  const change = page.locator('#record-review .edit-comparison');
  assert.match(await change.innerText(),/Before\s+2026-12-07\s+After\s+2026-12-05 09:17/);
  await click('commit');
  await modal.waitFor({state:'detached'});
  await thaw.locator('.history-time').filter({hasText:'2026-12-05 09:17'}).waitFor();
  await fill('inventory','frozen');
  const stock = page.locator('#current_table tr').filter({hasText:'Fixture stock'});
  await stock.filter({hasText:'1 / 3'}).waitFor();
  await stock.getByText('17 cells per vial',{exact:true}).waitFor();

  // An external thaw can record both a label and a separate reading.
  await tap('#external_thaw');
  assert.equal(await label.inputValue(),'');
  await set('#performed_day input','2026-12-09');
  await fill('external_source','Fixture lot');
  await fill('label','External');
  await fill('quantity','2');
  await set('#cells_per_vial','37');
  await tap('input[name=count_mode][value=total]');
  await set('#concentration','220');
  await set('#volume_ml','3');
  await set('#viability_pct','50');
  await countingDetails();
  assert.equal(await page.locator('#instrument').inputValue(),'');
  await set('#counter_preset','Fixture preset');
  await click('apply_preset');
  await page.waitForFunction(() => document.querySelector('#instrument')?.value === 'Fixture counter');
  await save();
  await selected('External');
  await tap('#details .history-head [data-compare-id]');
  const compare = page.locator('#compare_page');
  const reference = compare.locator('.cm-reference');
  await reference.filter({hasText:'165 / dish'}).waitFor();
  assert.match(await reference.innerText(),/Measured at thaw/);
  const managed = compare.locator('tbody tr').filter({hasText:'Managed'});
  assert.match(await managed.innerText(),/46 \/ dish\s*Vial label \(estimate\)/);
  assert.equal(await managed.locator('.cm-start').getAttribute('title'),'2026-12-05 09:17');
  await compare.getByRole('button',{name:'Cell density',exact:true}).click();
  await compare.locator('[data-kind=seeding][aria-label*="3 cells/cm²"]').click();
  await modal.getByRole('button',{name:'Edit record'}).click();
  assert.equal(await label.inputValue(),'37');
  assert.equal(await mode.inputValue(),'total');
  assert.equal(await page.locator('#instrument').inputValue(),'Fixture counter');
  // Correct the time and reading together, then change only the counts.
  await fill('performed_mode','pick');
  await set('#performed_clock','10:37');
  await set('#concentration','440');
  await save();
  await reference.filter({hasText:'330 / dish'}).waitFor();
  await compare.locator('[data-kind=seeding][aria-label*="6 cells/cm²"]').click();
  await modal.getByRole('button',{name:'Edit record'}).click();
  assert.equal(await modal.locator('#performed_mode').inputValue(),'pick');
  assert.equal(await modal.locator('#performed_clock').inputValue(),'10:37');
  await tap('input[name=count_mode][value=""]');
  await set('#cells_per_vial','110');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await reference.filter({hasText:'55 / dish'}).waitFor();
  assert.match(await reference.innerText(),/Vial label \(estimate\)/);
  assert.equal(await reference.locator('.cm-start').getAttribute('title'),'2026-12-09 10:37');
  await compare.locator('[data-kind=seeding][aria-label*="1 cells/cm²"]').click();
  assert.match(await modal.innerText(),/Estimated cells\/cm²\s+1\s+Estimated cells\s+110/);
  await modal.getByRole('button',{name:'Edit record'}).click();
  assert.equal(await mode.inputValue(),'');
  assert.equal(await page.locator('#concentration').inputValue(),'');
  await cancelEdit();
  console.log('PASS: Freeze and Thaw readings, shared presets, stock label, date corrections and Compare.');
});
