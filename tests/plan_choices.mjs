import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'plan-choices',async ({page,click,tap,fill,openGroup})=>{
  const el=q=>page.locator(q);
  const link=el('#plan_link');
  const option=label=>link.locator('option').filter({hasText:label});
  async function pool(label,method='addItem') {
    const id=await el('#extra_parents').evaluate((select,{label,method})=>{
      const picker=select.selectize;
      const id=Object.values(picker.options).find(o=>o.label===label).value;
      picker[method](id);
      return id;
    },{label,method});
    await el('#harvest_'+id).waitFor({state:method==='addItem'?'attached':'detached'});
  }
  async function preview(expected) {
    await click('preview');
    assert.equal(await link.inputValue(),expected);
  }

  // G04 has no Passage plan. A link chosen in Preview still offers its date.
  await openGroup('G04');
  await click('action_passage');
  const day=el('#performed_day input');
  const yesterday=await page.evaluate(d=>window.cultrDates.add(d,-1),await day.inputValue());
  const bar=el('.plan-transfer');
  assert.ok(await bar.isHidden());
  await fill('dest_1_label','G04 next');
  await fill('dest_1_ratio','3');
  await preview('none');
  const unassigned=await option('Unassigned').getAttribute('value');
  await link.selectOption(unassigned);
  await click('edit_record');
  await bar.waitFor();
  assert.ok(await el('.plan-on-save').isChecked());
  assert.match(await bar.innerText(),/Unassigned/);
  assert.ok(await el('#use_planned').isHidden());
  await tap('.plan-transfer .plan-use-date');
  assert.equal(await day.inputValue(),yesterday);
  await el('.plan-on-save').uncheck();
  await preview('none');
  await click('edit_record');
  await el('.plan-on-save').check();

  // A manual Freeze link is suspended while Freeze is unchecked.
  const freeze=el('#include_freeze');
  await freeze.check();
  await fill('label','G04 stock');
  await fill('vials','1');
  await preview(unassigned);
  const frozen=await option('Freeze').getAttribute('value');
  await link.selectOption(frozen);
  await click('edit_record');
  await freeze.uncheck();
  assert.ok(await bar.isHidden());
  await preview('none');
  assert.equal(await option('Freeze').count(),0);
  await click('edit_record');
  await freeze.check();
  assert.match(await bar.innerText(),/Freeze/);
  await preview(frozen);
  await click('edit_record');
  await tap('.modal-footer [data-dismiss=modal]');
  await el('#shiny-modal').waitFor({state:'detached'});

  await openGroup('G01');
  await click('action_passage');
  const main=await el('#planned_choice').inputValue();
  await fill('dest_1_label','Combined');
  await fill('dest_1_ratio','3');
  // Checking the only visible Passage explicitly replaces a suspended Freeze.
  await freeze.check();
  await fill('label','G01 stock');
  await fill('vials','1');
  await preview(main.split(':')[0]);
  await link.selectOption(await option('Freeze').getAttribute('value'));
  await click('edit_record');
  await freeze.uncheck();
  await el('.plan-on-save').check();
  await freeze.check();
  await preview(main.split(':')[0]);
  await click('edit_record');
  await freeze.uncheck();
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await pool('G02');
  await preview(main.split(':')[0]);
  const second=await option('G02').getAttribute('value');
  await link.selectOption(second);
  await click('edit_record');
  await pool('G03');
  await preview(second);
  assert.equal(await option('G03').count(),1);
  await click('edit_record');
  await pool('G02','removeItem');
  await preview('none');
  assert.equal(await option('G02').count(),0);
  await click('edit_record');
  assert.ok(!await el('.plan-on-save').isChecked());
  await pool('G02');
  await preview('none');
  assert.equal(await option('G02').count(),1);

  // The link supplies the date. G01 remains the source for Copy values.
  await link.selectOption(unassigned);
  await click('edit_record');
  await tap('.plan-transfer .plan-use-date');
  assert.equal(await day.inputValue(),yesterday);
  assert.equal(await el('#planned_choice').inputValue(),main);
  await preview(unassigned);
  await click('edit_record');
  await tap('#use_planned');
  await page.waitForFunction(()=>document.querySelector('#harvested').value==='2');
  assert.ok(await el('.plan-copy-from').isVisible());
  const singleSource=await el('.plan-copy-from').innerText();
  assert.match(singleSource,/G01/);
  assert.ok(!singleSource.includes(main.slice(0,8)));
  await preview(unassigned);
  assert.equal(await el('.plan-copy-source').innerText(),singleSource);
  await click('commit');
  await el('#shiny-modal').waitFor({state:'detached'});
  await el('.saved-notice .saved-totals').filter({hasText:'1 plan item completed'}).waitFor();
  // The completed item was yesterday's. All three of today's plans remain pending.
  await el('#plans_count').filter({hasText:'3 today'}).waitFor();

  // Only the short ID distinguishes the three Freeze captions. Keep the copied
  // item's ID even when another item is linked and the form switches to Passage.
  await openGroup('G05');
  await click('action_freeze');
  const choice=el('#planned_choice');
  const [source]=await choice.selectOption({index:2});
  const caption=await choice.locator('option:checked').textContent();
  assert.ok(caption.endsWith(source.slice(0,8)));
  await fill('label','G05 stock');
  await tap('#use_planned');
  await page.waitForFunction(()=>document.querySelector('#quantity').value==='3');
  const [target]=await choice.selectOption({index:1});
  async function checkSource(selector) {
    await el(selector).waitFor();
    assert.equal(await el(selector).innerText(),'Values copied from '+caption);
  }
  await checkSource('.plan-copy-from');
  await click('freeze_to_passage');
  await el('#include_freeze:checked').waitFor();
  assert.equal(await el('#harvested').inputValue(),'3');
  await checkSource('.plan-copy-from');
  await fill('dest_1_label','G05 next');
  await fill('dest_1_ratio','3');
  await preview(target.split(':')[0]);
  await checkSource('.plan-copy-source');
  console.log('PASS: pooled Passage choices, unassigned plan dates, manual Freeze links and copied plan IDs.');
});
