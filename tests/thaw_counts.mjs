import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'thaw-counts', async ({page, click, fill, set, save, tap, openGroup, screenshot}) => {
  const selected = name => page.locator('#details').getByRole('heading', {name, exact:true}).waitFor();
  const label = page.getByLabel('Cells per vial (label)');
  const mode = page.locator('input[name=count_mode]:checked');
  const modal = page.locator('#shiny-modal');
  const timeToggle = modal.locator('#performed_mode summary');
  const removedControls = modal.locator('#counter_preset,#consumed_ul,#uncorrected_dilution,#instrument,#preset_name');
  async function cancelEdit() {
    await modal.getByRole('button',{name:'Cancel'}).click();
    await modal.waitFor({state:'detached'});
  }
  async function enterReading(concentration,viability,volume) {
    const reading = modal.locator('#concentration');
    await reading.fill(concentration);
    assert.equal(await reading.getAttribute('enterkeyhint'),'next');
    for (const [id,value,hint] of [['viability_pct',viability,'next'],['volume_ml',volume,'done']]) {
      await page.keyboard.press('Enter');
      const field=modal.locator('#'+id+':focus');
      assert.equal(await field.getAttribute('enterkeyhint'),hint);
      assert.equal(await field.getAttribute('inputmode'),'decimal');
      if (value) await field.fill(value);
    }
    await page.keyboard.press('Enter');
    assert.equal(await modal.locator('#volume_ml:focus').count(),0);
    assert.ok(await reading.isVisible());
  }
  await openGroup('G01');
  await fill('cell_format','grouped');

  // The Freeze reading and the label must survive independently.
  await click('action_freeze');
  await set('#performed_day input','2026-12-04');
  await fill('label','Fixture stock');
  await fill('vials','3');
  await fill('vial_mode','cells');
  await fill('cells_per_vial','17');
  await tap('input[name=count_mode][value=live]');
  await enterReading('29','','2');
  assert.equal(await removedControls.count(),0);
  await save();
  await tap('#details [data-event-kind=freeze] [data-correct-id]');
  assert.equal(await page.locator('#cells_per_vial').inputValue(),'17');
  assert.equal(await mode.inputValue(),'live');
  assert.equal(await page.locator('#concentration').inputValue(),'29');
  assert.equal(await page.locator('#volume_ml').inputValue(),'2');
  assert.equal(await removedControls.count(),0);
  await cancelEdit();

  // A managed thaw starts with a copy of the stock label only.
  await tap('#back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await fill('inventory','frozen');
  await set('#stock_search','Fixture');
  await tap('#current_table [data-thaw-id]');
  const balance=page.locator('.stock-projection');
  await balance.filter({hasText:'3 → 2'}).waitFor();
  assert.ok(await page.locator('.stock-shortage').isHidden());
  for (const value of ['0','1.5','4','']) {
    await set('#vials',value);
    assert.match(await balance.innerText(),/whole number/);
  }
  await click('vials-limit');
  await balance.filter({hasText:'3 → 0'}).waitFor();
  assert.equal(await page.locator('#vials').inputValue(),'3');
  assert.equal(await page.locator('#quantity-limit').count(),0);
  assert.equal(await timeToggle.innerText(),'+ Time');
  assert.ok(await modal.locator('#performed_clock').isHidden());
  assert.equal(await label.inputValue(),'17');
  assert.equal(await mode.inputValue(),'');
  await set('#performed_day input','2026-12-07');
  await set('#vials','2');
  await set('#cells_per_vial','23');
  await fill('label','Managed');
  await click('preview');
  const origin = page.locator('#record-review .review-origin');
  assert.equal(await origin.locator('dt:text-is("Vials remaining") + dd').innerText(),'1 of 3');
  assert.equal(await origin.locator('dt:text-is("Cells/vial (label)") + dd').innerText(),'23');
  assert.equal(await page.locator('#record-review .review-outputs strong').innerText(),'Managed');
  await screenshot('preview-managed-thaw');
  await click('edit_record');
  await balance.filter({hasText:'3 → 1'}).waitFor();
  await click('preview');
  await click('commit');
  await page.locator('.saved-notice [data-saved-view]').waitFor();
  assert.equal(await page.locator('#inventory').inputValue(),'frozen');
  assert.equal(await page.locator('#stock_search').inputValue(),'Fixture');
  await page.locator('#current_table').getByText('1 / 3').waitFor();
  await tap('.saved-notice [data-saved-view]');
  await selected('Managed');
  const thaw = page.locator('#details [data-event-kind=thaw]');
  await thaw.locator('[data-correct-id]').click();
  assert.equal(await page.locator('#edit_vials-limit').innerText(),'Max 3');
  assert.equal(await page.locator('#edit_quantity-limit').count(),0);
  assert.equal(await label.inputValue(),'23');
  assert.equal(await mode.inputValue(),'');
  assert.equal(await timeToggle.innerText(),'+ Time');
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
  await timeToggle.click();
  await set('#performed_clock','09:17');
  await click('preview');
  const diff = page.locator('#record-review .edit-diff');
  const change = diff.locator('.edit-change');
  await change.waitFor();
  assert.ok(await diff.getByRole('columnheader',{name:'Before'}).isVisible());
  assert.ok(await diff.getByRole('columnheader',{name:'After'}).isVisible());
  assert.equal(await change.locator('.edit-field').innerText(),'Thaw and culture start');
  assert.equal(await change.locator('.edit-before').innerText(),'2026-12-07');
  assert.equal(await change.locator('.edit-after').innerText(),'2026-12-05 09:17');
  await click('commit');
  await modal.waitFor({state:'detached'});
  await thaw.locator('.history-time').filter({hasText:'2026-12-05 09:17'}).waitFor();
  await tap('#back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await fill('inventory','frozen');
  const stock = page.locator('#current_table tr').filter({hasText:'Fixture stock'});
  await stock.filter({hasText:'1 / 3'}).waitFor();
  await stock.locator('.stock-per').filter({hasText:'17 cells'}).waitFor();

  // An external thaw can record both a label and a separate reading.
  await tap('#external_thaw');
  assert.equal(await label.inputValue(),'');
  const date = modal.locator('#performed_day input');
  const clock = modal.locator('#performed_clock');
  assert.equal(await modal.locator('select#performed_mode').count(),0);
  assert.equal(await timeToggle.innerText(),'+ Time');
  assert.ok(await clock.isHidden());
  await set('#performed_day input','2026-12-09');
  await timeToggle.click();
  await set('#performed_clock','09:17');
  assert.equal(await timeToggle.innerText(),'Remove time');
  await timeToggle.click();
  assert.equal(await date.inputValue(),'2026-12-09');
  await fill('external_source','Fixture lot');
  await fill('label','External');
  await fill('quantity','2');
  await set('#cells_per_vial','37');
  await tap('input[name=count_mode][value=total]');
  await enterReading('220','50','3');
  assert.equal(await removedControls.count(),0);
  await save();
  await page.locator('.saved-notice [data-saved-view]').waitFor();
  assert.equal(await page.locator('#inventory').inputValue(),'frozen');
  await tap('.saved-notice [data-saved-view]');
  await selected('External');
  assert.equal(await thaw.locator('.history-time').innerText(),'2026-12-09');
  await tap('#group_compare');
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
  assert.equal(await removedControls.count(),0);
  // Only an active time change should require preview.
  assert.ok(await clock.isHidden());
  await timeToggle.click();
  await modal.locator('#preview').waitFor();
  await set('#performed_clock','10:37');
  await timeToggle.click();
  await modal.locator('#save_record').waitFor();
  await timeToggle.click();
  // Correct the time and reading together, then change only the counts.
  await set('#concentration','440');
  await save();
  await reference.filter({hasText:'330 / dish'}).waitFor();
  await compare.locator('[data-kind=seeding][aria-label*="6 cells/cm²"]').click();
  await modal.getByRole('button',{name:'Edit record'}).click();
  await clock.waitFor();
  assert.equal(await clock.inputValue(),'10:37');
  await timeToggle.click();
  await modal.locator('#preview').waitFor();
  await timeToggle.click();
  await modal.locator('#save_record').waitFor();
  await tap('input[name=count_mode][value=""]');
  await set('#cells_per_vial','110');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await reference.filter({hasText:'55 / dish'}).waitFor();
  assert.match(await reference.innerText(),/Vial label \(estimate\)/);
  assert.equal(await reference.locator('.cm-start').getAttribute('title'),'2026-12-09 10:37');
  await compare.locator('[data-kind=seeding][aria-label*="1 cells/cm²"]').click();
  assert.match(await modal.innerText(),/Estimated cells\/cm²\s+1 \/ cm²\s+Estimated cells\s+110/);
  await modal.getByRole('button',{name:'Edit record'}).click();
  assert.equal(await mode.inputValue(),'');
  assert.equal(await page.locator('#concentration').inputValue(),'');
  await cancelEdit();
  console.log('PASS: Freeze and Thaw readings, stock label, date corrections and Compare.');
});
