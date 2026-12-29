// Only the disposable G01 fixture. Distinct dummy values make field swaps visible.
import assert from 'node:assert/strict';

export async function exercisePlanAmounts({page,click,fill,tap,press,change,screenshot,openGroup}) {
  const value = selector => page.locator(selector).inputValue();
  const waitValue = (selector,v) => page.waitForFunction(
    ([s,expected]) => document.querySelector(s)?.value===expected, [selector,v]);
  const waitText = (selector,text) => page.waitForFunction(
    ([s,term]) => document.querySelector(s)?.innerText.includes(term), [selector,text]);
  const header = '#details .detail-head';
  const upcoming = '#details .plan-upcoming button';
  const first = '.pe-row:first-child ';
  const field = (key,prefix=first) => prefix+'[name=amount_'+key+']';
  const vialMode = (name,prefix=first) => page.locator(prefix+'.pe-vial-mode').getByRole('radio',{name,exact:true});
  const output = (n,key) => field(key,first+'.pe-amount-output:nth-child('+n+') ');
  const problem = selector => page.locator(selector).evaluate(input=>input.validationMessage);
  const dialogButton = name => press('#plan_dialog',name);
  const closed = () => page.locator('#plan_dialog[open]').waitFor({state:'detached'});
  const modalClosed = () => page.locator('#shiny-modal').waitFor({state:'detached'});

  async function start(kind) {
    await tap('#details [data-schedule]');
    await page.click('#pe-advanced');
    const select = page.locator(first+'[name=kind]');
    await select.waitFor();
    if (!await select.locator('option[value='+kind+']').count()) await tap(first+'.pe-kind-toggle');
    await select.selectOption(kind);
    if (!await page.locator(first+'details.pe-amounts[open]').count())
      await tap(first+'details.pe-amounts > summary');
  }
  async function savePlan() {
    await click('pe-save');
    await closed();
  }
  async function recordNow() {
    await dialogButton('Record now');
    await closed();
    await page.locator('#use_planned').waitFor();
  }
  async function dismiss() {
    await tap('.modal-footer [data-dismiss=modal]');
    await modalClosed();
  }
  async function layout(width,height,name) {
    await page.setViewportSize({width,height});
    await page.waitForFunction(w => window.innerWidth===w &&
      [document.documentElement,document.querySelector('#plan_dialog')].every(n=>n.scrollWidth<=n.clientWidth+1),width);
    await screenshot(name);
  }

  await openGroup('G01');
  await waitText(header,'5 ×');
  await page.locator('[data-plan-day][aria-current=date]').waitFor({state:'attached'});
  await start('freeze');
  await change(field('quantity'),'2');
  await tap('.pe-vials summary');
  await change(field('vials'),'1.5');
  assert.match(await problem(field('vials')),/Vials to freeze.*whole number/);
  await change(field('vials'),'4');
  assert.ok(await vialMode('Cell count').isChecked());
  assert.equal(await problem(field('cells_per_vial')),'');
  await change(field('cells_per_vial'),'0');
  assert.match(await problem(field('cells_per_vial')),/Cells per vial.*greater than zero/);
  await change(field('cells_per_vial'),'4,300');
  await vialMode('Well equivalents').check();
  await change(field('wells_per_vial'),'2');
  await vialMode('Cell count').check();
  await tap('.pe-duplicate');
  const second='.pe-row:nth-child(2) ';
  assert.equal(await value(second+'.pe-vial-mode input:checked'),'cells');
  assert.equal(await value(field('cells_per_vial',second)),'4.3E3');
  await vialMode('Well equivalents',second).check();
  assert.equal(await value(first+'.pe-vial-mode input:checked'),'cells');
  await change(field('wells_per_vial',second),'1');
  assert.ok(await problem(field('confluence_pct',second)));
  await change(field('wells_per_vial',second),'');
  assert.equal(await problem(field('confluence_pct',second)),'');
  await tap('.pe-row:nth-child(2) .pe-remove');
  await savePlan();
  await waitText(upcoming,'Freeze');
  await tap(upcoming);
  await waitText('#plan_content','4.3E3');
  await dialogButton('Edit');
  await change(field('cells_per_vial'),'5.6k');
  await change(first+'[name=notes]','Edited fixture');
  await savePlan();
  await page.locator('.pv-open[title*="Edited fixture"]').waitFor({state:'attached'});
  await fill('cell_format','grouped');

  // Direct entry from the group can read the matching plan without completing it.
  await click('action_freeze');
  await waitText('.plan-transfer-summary','5,600');
  assert.equal(await page.locator('.plan-transfer select').count(),0);
  assert.match(await page.locator('.plan-transfer-detail').innerText(),/G01.*Freeze/);
  assert.equal(await value('#vials'),'1','Copying still requires Copy values');
  const link=page.locator('.plan-on-save');
  assert.ok(await link.isChecked());
  const today=await value('#performed_day input');
  const yesterday=await page.evaluate(day=>window.cultrDates.add(day,-1),today);
  await change('#performed_day input',yesterday);
  assert.ok(!await link.isChecked());
  await tap('.plan-use-date');
  assert.ok(await link.isChecked());
  assert.equal(await value('#vials'),'1');
  await link.uncheck();
  await fill('vial_mode','wells');
  await tap('#use_planned');
  await tap('.plan-keep');
  assert.equal(await value('#vials'),'1');
  await tap('#use_planned');
  await tap('#replace_planned');
  await waitValue('#vial_mode input:checked','cells');
  await waitValue('#cells_per_vial','5,600');
  assert.ok(!await link.isChecked());
  await click('preview');
  await waitValue('#plan_link','none');
  await waitText('#record-review','Values copied from');
  await page.locator('#plan_link').selectOption({index:1});
  await page.locator('.plan-copy-source').waitFor({state:'hidden'});
  await click('edit_record');
  await link.waitFor();
  assert.ok(await link.isChecked());
  await change('#performed_day input',yesterday);
  assert.ok(await link.isChecked());
  await tap('.plan-use-date');
  await dismiss();
  await waitText(upcoming,'Freeze');
  await click('tab_plans');
  const freeze = '.pv-open[title*="Freeze"]';
  const id = await page.locator(freeze).getAttribute('data-plan-open');
  await tap(freeze);
  await waitText('#plan_content','5,600');
  await recordNow();
  // Switching from a scheduled Freeze retains the suggested link and maps
  // the planned source count to the shared collection field.
  await fill('quantity','1');
  await fill('vials','7');
  await click('freeze_to_passage');
  await page.locator('#include_freeze:checked').waitFor();
  await tap('#use_planned');
  await tap('.plan-keep');
  assert.equal(await value('#harvested'),'1');
  assert.equal(await value('#vials'),'7');
  await tap('#use_planned');
  await tap('#replace_planned');
  await waitValue('#harvested','2');
  await waitValue('#vials','4');
  await waitValue('#cells_per_vial','5,600');
  await fill('dest_1_label','Shared destination');
  await fill('dest_1_ratio','3');
  await click('preview');
  await waitValue('#plan_link',id);
  await click('edit_record');
  await page.locator('#include_freeze').uncheck();
  await page.locator('.plan-transfer').waitFor({state:'hidden'});
  const copiedFreeze = page.locator('.plan-copy-from');
  await copiedFreeze.waitFor();
  assert.match(await copiedFreeze.innerText(),/Values copied from .*Freeze/);
  assert.equal(await value('#harvested'),'2');
  await page.locator('#include_freeze').check();
  await page.locator('.plan-transfer').waitFor();
  assert.ok(await copiedFreeze.isHidden());
  await page.locator('#include_freeze').uncheck();
  await copiedFreeze.waitFor();
  await click('preview');
  await page.locator('#commit').waitFor();
  assert.equal(await page.locator('#plan_link').count(),0);
  await click('edit_record');
  await dismiss();
  await tap(freeze);
  await recordNow();
  await fill('label','Fixture lot');
  await tap('#use_planned');
  await page.locator('#cells_per_vial').waitFor();
  await waitValue('#cells_per_vial','5,600');
  assert.equal(await value('#quantity'),'2');
  assert.equal(await value('#vials'),'4');
  assert.equal(await value('#label'),'Fixture lot');
  // Override planned fields. Only the actual values affect the saved inventory.
  await fill('quantity','1');
  await fill('cells_per_vial','7800');
  // Leave room for a second Freeze performed yesterday in the later preview.
  await change('#performed_day input',yesterday);
  await click('preview');
  await waitText('#record-review','7,800');
  await page.locator('#commit').waitFor();
  assert.equal(await value('#plan_link'),id);
  await click('commit');
  await modalClosed();
  await page.locator('.pv-completed '+freeze).waitFor();
  await tap(freeze);
  await waitText('#plan_content','5,600');
  await dialogButton('More actions');
  await dialogButton('Schedule history');
  await waitText('#plan_content','4,300');
  await waitText('#plan_content','5,600');
  await dialogButton('Close');
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  await waitText(header,'4 ×');
  await waitText('#details .history-list','7,800');

  // Removing an earlier destination must keep the other two sets of fields
  // with their labels. A missing planned value leaves existing input alone.
  await start('passage');
  await change(field('harvested'),'2');
  for (const [index,label] of ['Omitted','Fixture A','Fixture B'].entries()) {
    if (index) await tap('.pe-add-output');
    if (index===2) {
      const third='.pe-amount-output:nth-child(3) [name=destination]';
      await page.locator(third).selectOption({label:'Fixture A · planned'});
      assert.match(await problem(third),/Destination 3.*destination 2/);
      await change(third,'new');
      assert.equal(await problem(third),'');
    }
    await change('.pe-amount-output:nth-child('+(index+1)+') [name=destination_label]',label);
  }
  await change(output(2,'quantity'),'3');
  await change(output(2,'mode'),'ratio');
  await change(output(2,'dose'),'7K');
  assert.match(await problem(output(2,'dose')),/split ratio.*1:3, enter 3/);
  await change(output(2,'dose'),'7');
  await tap('.pe-amount-output:nth-child(2) .pe-initial summary');
  await change(output(2,'treatment'),'Planned marker');
  await tap(output(2,'ongoing'));
  await change(output(3,'culture_mode'),'suspension');
  await change(output(3,'volume_per_vessel_ml'),'7.5');
  await change(output(3,'mode'),'live_cells_ml');
  await change(output(3,'dose'),'9.1K');
  assert.equal(await problem(output(3,'dose')),'');
  await change(output(3,'mode'),'live_cells');
  assert.equal(await value(output(3,'dose')),'');
  const toggles=page.locator('.pe-dest-toggle');
  await toggles.nth(1).click();
  assert.match(await toggles.nth(2).textContent(),/ · Live cells\/vessel$/);
  await toggles.nth(2).click();
  await change(output(3,'dose'),'9.1E3');
  await tap('.pe-amount-output:first-child .pe-remove');
  await layout(320,720,'phone-plan-amounts');
  await layout(1366,900,'desktop-plan-amounts');
  await savePlan();
  await waitText(upcoming,'Fixture A');
  await click('tab_plans');
  await tap('[data-plan-print=today]');
  await tap('#pp-notes');
  await waitText('.pp-page','9,100');
  await fill('cell_format','compact');
  await waitText('.pp-page','9.1K');
  await waitText('.pp-page','1:7');
  await waitText('.pp-page','Planned marker');
  await waitText('.pp-page','Suspension · 7.5 mL/vessel');
  await change('#pp-format','worksheet');
  await waitText('.pp-page','Total suspension');
  await waitText('.pp-page','Planned marker');
  await waitText('.pp-page','Suspension · 7.5 mL/vessel');
  assert.equal(await page.locator('.pp-targets > svg path').count(),1);
  assert.equal(await page.locator('.pp-targets .pp-dest').count(),2);
  await fill('cell_format','grouped');
  await waitText('.pp-page','9,100');
  await click('pp-close');
  await tap('.pv-open[title*="Passage"]');
  await recordNow();
  await fill('dest_2_quantity','6');
  await waitText('.plan-transfer-summary','Suspension · 7.5 mL/vessel');
  const summary=await page.locator('.plan-transfer-summary').textContent();
  assert.match(summary,/G01 × 2 → Fixture A × 3.*1:7.*\+ Fixture B/);
  assert.doesNotMatch(await page.locator('.plan-transfer-detail').innerText(),/\d{4}-\d{2}-\d{2}/);
  for (const name of ['Fixture A','Fixture B']) assert.equal(summary.split(name).length,2);
  assert.equal(await value('#dest_1_treatment'),'');
  await tap('#use_planned');
  await waitValue('#dest_2_cells','9,100');
  await waitValue('#dest_1_treatment','Planned marker');
  assert.ok(await page.locator('#dest_1_ongoing').isChecked());
  assert.equal(await value('#dest_2_treatment'),'');
  for (const [selector,v] of Object.entries({
    '#harvested':'2','#dest_1_label':'Fixture A','#dest_1_quantity':'3',
    '#dest_1_mode input:checked':'ratio','#dest_1_ratio':'7',
    '#dest_2_label':'Fixture B','#dest_2_quantity':'6','#dest_2_mode input:checked':'live_cells'
  })) assert.equal(await value(selector),v,selector);
  await dismiss();
  await page.locator('.pv-pending .pv-open[title*="Passage"]').waitFor();

  // Wait for Shiny to acknowledge the edited label before applying the plan.
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  await click('action_passage');
  await page.locator('#use_planned').waitFor();
  await tap('#rename_remaining > summary');
  await fill('retained_label','Fixture A');
  await waitText('#retained_label_status','Reserved for a planned group');
  await fill('retained_label','Reserve dishes');
  await waitText('#retained_label_status','available');
  await fill('dest_1_label','Fixture B');
  await fill('dest_1_quantity','6');
  await fill('dest_1_ratio','11');
  const plannedItem = await value('#planned_choice');
  await page.locator('#dest_1_label_status:not(:empty)').waitFor({state:'attached'});
  await tap('#use_planned');
  // The plan switches this tab from ratio to live cells. Nothing should
  // change, including the number of tabs, before an explicit replacement.
  await tap('.plan-keep');
  assert.equal(await value('#dest_1_mode input:checked'),'ratio');
  assert.equal(await value('#dest_1_ratio'),'11');
  assert.equal(await page.locator('#destination_tabs a').count(),1);
  await tap('#use_planned');
  await tap('#replace_planned');
  await waitValue('#dest_2_label','Fixture A');
  assert.equal(await value('#retained_label'),'Reserve dishes');
  await waitValue('#dest_1_cells','9,100');
  assert.equal(await value('#dest_1_quantity'),'6');
  assert.equal(await value('#dest_2_quantity'),'3');
  assert.equal(await value('#dest_2_ratio'),'7');
  assert.equal(await value('#dest_2_treatment'),'Planned marker');
  // Removing the added destination keeps the original entry and exact plan revision.
  await tap('#destination_tabs a[data-value="2"]');
  await click('remove_output');
  await page.locator('#dest_2_label').waitFor({state:'detached'});
  assert.equal(await value('#dest_1_label'),'Fixture B');
  assert.equal(await value('#dest_1_quantity'),'6');
  assert.equal(await value('#dest_1_cells'),'9,100');
  assert.equal(await value('#planned_choice'),plannedItem);
  await dismiss();

  // Keep an unrelated named tab intact. Use the blank tab for A and append B.
  await click('action_passage');
  await page.locator('#use_planned').waitFor();
  await fill('dest_1_label','Fixture X');
  await fill('dest_1_quantity','6');
  await fill('dest_1_ratio','13');
  await click('add_output');
  await page.locator('#dest_2_label').waitFor({state:'attached'});
  await tap('#use_planned');
  await waitValue('#harvested','2');
  assert.equal(await value('#dest_1_label'),'Fixture X');
  assert.equal(await value('#dest_1_quantity'),'6');
  assert.equal(await value('#dest_1_ratio'),'13');
  assert.equal(await value('#dest_2_label'),'Fixture A');
  assert.equal(await value('#dest_2_quantity'),'3');
  assert.equal(await value('#dest_2_ratio'),'7');
  await waitValue('#dest_3_label','Fixture B');
  await waitValue('#dest_3_cells','9,100');
  await fill('dest_2_quantity','1');
  await tap('#use_planned');
  await tap('#replace_planned');
  await waitValue('#dest_2_quantity','3');
  assert.equal(await page.locator('#destination_tabs a').count(),3);
  await dismiss();

  // Verify a non-default volume unit and the other vial display mode.
  for (const [kind,fields,expected] of [
    ['harvest_supernatant',{quantity:'2',volume:'14',volume_unit:'uL'},
      {quantity:'2',volume_ml:'14',volume_unit:'uL'}],
    ['freeze',{wells_per_vial:'2.5',confluence_pct:'0'},
      {'vial_mode input:checked':'wells',wells_per_vial:'2.5',confluence_pct:'0'}]
  ]) {
    await start(kind);
    if (kind==='freeze') await vialMode('Well equivalents').check();
    if (kind==='harvest_supernatant') await tap('.pe-collect-count summary');
    for (const [key,v] of Object.entries(fields)) await change(field(key),v);
    await savePlan();
    await click('action_'+kind);
    if (kind==='freeze') {
      // A value in the default mode counts as an edit even when the
      // operator never touched the mode selector.
      await fill('cells_per_vial','731');
      await tap('#use_planned');
      await tap('.plan-keep');
      assert.equal(await value('#vial_mode input:checked'),'cells');
      assert.equal(await value('#cells_per_vial'),'731');
      await tap('#use_planned');
      await tap('#replace_planned');
    } else await tap('#use_planned');
    for (const [key,v] of Object.entries(expected)) await waitValue('#'+key,v);
    await dismiss();
  }

  // A second pending entry can be selected without applying the first item's values.
  await start('freeze');
  await tap('.pe-vials summary');
  await change(field('vials'),'8');
  await change(field('cells_per_vial'),'900');
  await vialMode('Well equivalents').check();
  await savePlan();
  await click('action_freeze');
  const choice = page.locator('#planned_choice');
  await choice.locator('option').nth(1).waitFor({state:'attached'});
  assert.equal(await choice.locator('option').count(),3);
  assert.equal(await choice.inputValue(),'');
  for (const index of [1,2]) {
    await choice.selectOption({index});
    if ((await page.locator('.plan-transfer-summary').innerText()).includes('8 vials')) break;
  }
  await waitText('.plan-transfer-summary','8 vials');
  const freezeKey=await choice.inputValue();
  const alternateKey=await choice.locator('option:not([value=""])').evaluateAll(
    (options,key)=>options.find(o=>o.value!==key).value,freezeKey);
  await fill('quantity','3');
  await fill('cells_per_vial','731');
  await tap('#use_planned');
  await waitValue('#vials','8');
  assert.equal(await value('#quantity'),'3');
  assert.equal(await value('#cells_per_vial'),'731');
  await dismiss();

  const alternateId=alternateKey.split(':')[0];
  async function previewBackdatedFreeze(initialKey) {
    const includeFreeze=page.locator('#include_freeze');
    await click('freeze_to_passage');
    await page.locator('#include_freeze:checked').waitFor();
    assert.equal(await choice.inputValue(),initialKey);
    if (initialKey) {
      // Only an automatic link follows today's Passage when Freeze is off.
      await includeFreeze.uncheck();
      assert.ok(await choice.isVisible());
      assert.ok(await choice.isEnabled());
      assert.equal(await choice.locator('option:enabled:not([hidden])[value="'+plannedItem+'"]').count(),1);
      await waitValue('#planned_choice',initialKey===freezeKey ? plannedItem : '');
      if (initialKey===alternateKey) assert.ok(!await link.isChecked());
      await includeFreeze.check();
      await waitValue('#planned_choice',initialKey);
    }
    await change('#performed_day input',yesterday);
    assert.equal((await choice.inputValue()).split(':')[0],alternateId);
    assert.ok(await link.isChecked());
    if (initialKey===freezeKey) {
      // Changing the link leaves today's copied values and source intact.
      assert.equal(await value('#harvested'),'1');
      assert.equal(await value('#vials'),'8');
      const source=page.locator('.plan-copy-from');
      assert.ok(await source.isVisible());
      assert.ok((await source.innerText()).includes(today));
      assert.match(await source.innerText(),/Freeze/);
    }
    await fill('dest_1_label','Shared destination');
    await fill('dest_1_ratio','3');
    await click('preview');
    await waitValue('#plan_link',alternateId);
    await click('edit_record');
    if (initialKey===alternateKey) {
      // A new explicit choice supersedes the previous Freeze.
      await includeFreeze.uncheck();
      await choice.selectOption(plannedItem);
      await includeFreeze.check();
      assert.equal(await choice.inputValue(),plannedItem);
      assert.ok(await link.isChecked());
    }
    await dismiss();
  }

  // A choice made in Preview must win over both the original Record now
  // item and today's Passage, then stay pinned when the date changes.
  await click('tab_plans');
  await tap('[data-plan-open="'+freezeKey.split(':')[0]+'"]');
  await recordNow();
  assert.equal(await choice.inputValue(),freezeKey);
  await fill('quantity','1');
  await click('preview');
  await page.locator('#plan_link').selectOption(alternateId);
  await click('edit_record');
  await link.waitFor();
  assert.ok(await link.isChecked());
  assert.equal(await choice.inputValue(),alternateKey);
  await previewBackdatedFreeze(alternateKey);

  // Move one Freeze to yesterday. Starting from Cultures without choosing
  // a plan lets the link follow the date after switching to Freeze & Passage.
  await tap('[data-plan-open="'+alternateId+'"]');
  await dialogButton('Edit');
  await change(first+'[name=day]',yesterday);
  await savePlan();
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  // The same group's old header can still be visible during the tab switch.
  await page.locator('html:not(.shiny-busy) #group_page').waitFor();
  await click('action_freeze');
  await waitValue('#planned_choice',freezeKey);
  await fill('quantity','1');
  await tap('#use_planned');
  await waitValue('#vials','8');
  await previewBackdatedFreeze(freezeKey);

  // With no match at the switch, changing the date to yesterday should still
  // select its only Freeze in both the combined form and Preview.
  await click('action_freeze');
  await waitValue('#planned_choice',freezeKey);
  const unmatchedDay=await page.evaluate(day=>window.cultrDates.add(day,-2),today);
  await change('#performed_day input',unmatchedDay);
  await tap('#shiny-modal .modal-title'); // Close the date picker above the switch.
  await fill('quantity','1');
  assert.equal(await choice.inputValue(),'');
  assert.ok(!await link.isChecked());
  await previewBackdatedFreeze('');

  // A split plan supplies an amount for the first added group only. Both
  // the form and Auto must respect the names reserved for the passage.
  await start('split_group');
  await change(field('quantity'),'2');
  await savePlan();
  await click('action_split_group');
  await page.locator('#retained_label').waitFor();
  assert.equal(await page.locator('.split-row').count(),0);
  await fill('retained_label','Fixture A');
  await waitText('#retained_label_status','Reserved for a planned group');
  await fill('retained_label','G01');
  await tap('#use_planned');
  await waitValue('#dest_1_quantity','2');
  assert.equal(await value('#retained_label'),'G01');
  assert.equal(await value('#dest_1_label'),'');
  await fill('dest_1_label','Fixture B');
  await waitText('#dest_1_label_status','Reserved for a planned group');
  assert.ok(await page.locator('#preview').isDisabled());
  await tap('.split-editor .auto-label');
  await waitText('#dest_1_label_status','available');
  const plannedLabel=await value('#dest_1_label');
  await fill('dest_1_quantity','1');
  await tap('#use_planned');
  await tap('#replace_planned');
  await waitValue('#dest_1_quantity','2');
  assert.equal(await value('#dest_1_label'),plannedLabel);
  assert.equal(await page.locator('.split-row').count(),1);
  // All vessels assigned to a single name normalize to a rename. A pending
  // split should neither prevent that rename nor be completed by it.
  assert.ok(await link.isChecked());
  const total=await page.locator('.split-editor').getAttribute('data-quantity');
  await fill('dest_1_quantity',total);
  await waitText('#split_balance','Rename');
  assert.ok(await link.isHidden());
  await click('preview');
  await waitText('#record-review','Rename');
  assert.equal(await page.locator('#plan_link').count(),0);
  await click('edit_record');
  await fill('dest_1_quantity','2');
  await link.waitFor();
  assert.ok(await link.isChecked());
  await dismiss();

  // A target per mL also selects suspension on an existing destination tab.
  await start('passage');
  await change(output(1,'culture_mode'),'suspension');
  await change(output(1,'mode'),'live_cells_ml');
  await change(output(1,'dose'),'8.2K');
  await savePlan();
  await click('action_passage');
  await choice.locator('option').nth(1).waitFor({state:'attached'});
  for (const index of [1,2]) {
    await choice.selectOption({index});
    if ((await page.locator('.plan-transfer-summary').innerText()).includes('live cells/mL')) break;
  }
  await waitText('.plan-transfer-summary','8,200 live cells/mL');
  await tap('#use_planned');
  await waitValue('#dest_1_density','8,200');
  assert.ok(await page.locator('#dest_1_culture_mode').isChecked());
  assert.equal(await value('#dest_1_mode input:checked'),'live_cells_ml');
  await dismiss();

  // A plan may carry just a treatment. Copy explicitly, then end it only
  // on the first destination of a partial transfer and undo that end in Edit.
  await start('treat');
  await change(field('treatment'),'Active marker');
  await tap(field('ongoing'));
  await savePlan();
  await click('action_treat');
  await page.locator('#use_planned').waitFor();
  assert.equal(await value('#treatment'),'');
  await tap('#use_planned');
  await waitValue('#treatment','Active marker');
  assert.ok(await page.locator('#ongoing').isChecked());
  await click('save_record');
  await click('commit');
  await modalClosed();
  await waitText('.ongoing-strip','Active marker');
  await click('action_passage');
  await fill('harvested','1');
  await fill('dest_1_label','End here');
  await fill('dest_1_ratio','4');
  const button=page.locator('#dest_1_end_treatment_ids button');
  await button.click();
  assert.equal(await button.innerText(),'Undo');
  await click('add_output');
  await fill('dest_2_label','Continue here');
  await fill('dest_2_ratio','4');
  assert.equal(await page.locator('#dest_2_end_treatment_ids button').innerText(),'End treatment');
  await click('preview');
  await waitText('#record-review','Ended Active marker');
  await waitText('#record-review','Continued Active marker');
  await click('commit');
  await modalClosed();
  await openGroup('End here');
  assert.equal(await page.locator('.ongoing-strip').count(),0);
  await openGroup('Continue here');
  await waitText('.ongoing-strip','Active marker');
  await openGroup('G01');
  await waitText('.ongoing-strip','Active marker');
  await tap('#details [data-event-kind=passage] [data-correct-id]');
  await button.waitFor();
  assert.equal(await button.innerText(),'Undo');
  await button.click();
  await page.locator('#preview').waitFor();
  await click('preview');
  await waitText('#record-review','Active marker');
  await click('commit');
  await modalClosed();
  await openGroup('End here');
  await waitText('.ongoing-strip','Active marker');
}
