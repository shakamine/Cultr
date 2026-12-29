// Run on the private synthetic G01 fixture via tests/browser.mjs.
import assert from 'node:assert/strict';

export async function exerciseForms({page, click, fill, until, evaluate, save, tap, screenshot, openGroup}) {
  const inputValue = id => page.locator('#' + id).inputValue();
  const visible = selector => `!!document.querySelector(${JSON.stringify(selector)})?.getClientRects().length`;
  const contains = (selector, text) => `document.querySelector(${JSON.stringify(selector)})?.textContent.replace(/\\s+/g," ").includes(${JSON.stringify(text)})`;
  async function openPreview() {
    await click('preview');
    await until(visible('#commit') + ' || !!document.querySelector(".shiny-notification-error")', 'operation preview');
    assert.ok(await evaluate(visible('#commit')), await evaluate('document.querySelector(".shiny-notification-error")?.innerText'));
    assert.deepEqual(await page.locator('#record-review .modal-footer button').allInnerTexts(),['Back to edit','Save record']);
  }
  async function checkFreezeLabel(label) {
    await click('action_freeze');
    await until(contains('#quantity-label',label), 'freeze source unit');
    await tap('.modal-footer [data-dismiss="modal"]');
  }
  async function viewport(width, height) {
    await page.setViewportSize({width,height});
    await until('document.documentElement.clientWidth === ' + width, 'viewport resize');
  }
  async function selectVessel(id, name) {
    await page.locator('#' + id).selectOption({label:name});
  }
  async function checkFit(name, footer='#preview', allFieldsFit=true) {
    await until(visible(footer), 'visible footer action');
    const sizes = await page.locator(footer).evaluate(action => {
      const body = document.querySelector('.modal-body');
      const v = document.documentElement;
      const button = action.getBoundingClientRect();
      const controls = [...body.querySelectorAll('input, select, textarea, button')].map(el=>el.getBoundingClientRect())
        .filter(r=>r.width>0 && r.height>0);
      return {width:v.clientWidth, height:v.clientHeight, pageWidth:v.scrollWidth,
        bodyWidth:body.clientWidth, bodyContentWidth:body.scrollWidth, bodyHeight:body.clientHeight,
        contentHeight:body.scrollHeight, scrollable:['auto','scroll'].includes(getComputedStyle(body).overflowY),
        footerBottom:Math.ceil(button.bottom),
        overflow:controls.some(r=>r.right>v.clientWidth+1 || r.left < -1)};
    });
    console.log(name, JSON.stringify(sizes));
    assert.equal(sizes.pageWidth, sizes.width);
    assert.ok(sizes.bodyContentWidth <= sizes.bodyWidth + 1 && !sizes.overflow);
    assert.ok(sizes.footerBottom <= sizes.height + 1);
    if (sizes.contentHeight > sizes.bodyHeight + 1) assert.ok(!allFieldsFit && sizes.scrollable,
      name + ' fields need a scrollable modal body');
    await screenshot(name);
  }

  await viewport(1366,768);
  await until(contains('.mast-zone','Time zone:'),'configured time zone');
  assert.equal(await page.locator('.mast-zone').getAttribute('title'), 'America/New_York');
  assert.match(await page.locator('.mast-zone').textContent(), /^Time zone: E[SD]T$/);
  await click('new_group');
  assert.equal(await inputValue('quantity'),'');
  await fill('quantity','1');
  await fill('label','G0');
  await until(contains('#label_status','available'),'short label availability');
  await fill('label','g01');
  await until(contains('#label_status','already in use'),'existing group label');
  await tap('.auto-label');
  await until(contains('#label_status','available'),'incremented label');
  assert.equal(await inputValue('label'),'g02');
  await fill('label','Sample');
  assert.equal(await page.locator('.auto-label:enabled:not([data-label="Sample-1"])').count(),0,
    'a suggestion for the previous label must not be selectable');
  await tap('.auto-label');
  await until('document.getElementById("label").value === "Sample-1"', 'suffix for a text label');
  await fill('label','g00');
  await tap('.auto-label');
  await until('document.getElementById("label").value === "g02"', 'skip reserved G01');
  await checkFit('desktop-registration','#save_record');
  await tap('#start_unknown');
  await tap('#performed_mode summary');
  await checkFit('desktop-registration-time','#save_record');
  await tap('.modal-footer [data-dismiss="modal"]');
  await fill('search','No matching fixture');
  await until(contains('#current_table','No cultures match'), 'filtered inventory');
  await tap('#clear-search');
  await until(contains('#current_table','G01'), 'cleared inventory');
  assert.equal(await evaluate('document.activeElement.id'), 'search');
  await openGroup('G01');
  await page.locator('.history-time').filter({hasText:'2026-12-03 10:00'}).first().waitFor({state:'attached'});
  await click('action_split_group');
  const retained = page.locator('#retained_label');
  const available = page.locator('#retained_quantity');
  const balance = page.locator('#split_balance');
  const disabled = async () => {
    assert.ok(await page.locator('#save_record').isDisabled());
    assert.ok(await page.locator('#preview').isDisabled());
  };
  assert.equal(await retained.inputValue(),'G01');
  assert.equal(await available.innerText(),'5');
  assert.ok(await balance.isHidden());
  assert.equal(await page.locator('.split-row').count(),0);
  assert.equal(await page.locator('#performed_mode summary').innerText(),'+ Time');
  await disabled();
  await fill('retained_label',' G01 ');
  await disabled();
  await fill('retained_label','Dish A');
  await openPreview();
  await until(contains('#record-review','G01 → Dish A'),'rename with no new groups');
  assert.equal(await page.locator('#record-review .review-card').count(),1);
  await tap('#edit_record');
  await click('add_output');
  assert.equal(await inputValue('dest_1_quantity'),'1');
  assert.equal(await page.locator('.split-editor .quantity-max').count(),0);
  await fill('dest_1_label','dish A');
  await until(contains('#dest_1_label_status','another row'),'check against retained label');
  await disabled();
  await tap('.split-editor .auto-label');
  await until(contains('#dest_1_label_status','available'),'Auto resolves duplicate');
  await fill('dest_1_label','Dish B');
  await checkFit('desktop-regroup','#preview',false);
  await openPreview();
  await until(contains('#record-review','G01 → Dish A'),'mixed rename and split');
  assert.equal(await page.locator('#record-review .review-outputs strong').innerText(),'Dish B');
  await tap('#edit_record');
  await fill('dest_1_quantity','4');
  assert.equal(await available.innerText(),'1');
  assert.ok(await balance.isHidden());
  await click('add_output');
  await fill('dest_2_label','Dish C');
  assert.equal(await available.innerText(),'0 Ends');
  assert.equal(await retained.inputValue(),'Dish A');
  assert.ok(!await retained.isEditable());
  await disabled();
  await tap('#restore_label');
  assert.equal(await retained.inputValue(),'G01');
  await until(contains('#split_balance','source group ends'),'full split with original label');
  await fill('dest_2_quantity','3');
  assert.equal(await inputValue('dest_1_quantity'),'4','keep manually entered amounts');
  await until(contains('#split_balance','Exceeds available quantity by 2'),'overdraw');
  await disabled();
  await viewport(320,568);
  await checkFit('small-phone-split','#preview',false);
  await tap('[data-remove-split="2"]');
  await until(contains('#retained_quantity','1'),'restore partial split');
  assert.ok(await balance.isHidden());
  await viewport(1366,768);
  await fill('dest_1_quantity','5');
  assert.match(await balance.innerText(),/Rename · All 5 dishes stay together/);
  await openPreview();
  await until(contains('#record-review','G01 → Dish B'),'all vessels to one group is a rename');
  assert.equal(await page.locator('#record-review .review-card').count(),1);
  await tap('#edit_record');
  await fill('dest_1_quantity','1');
  await openPreview();
  await until(contains('#record-review','4 of 5 remain in the source group'), 'split preview');
  const vessels = page.locator('#record-review .review-card-head .review-quantity');
  assert.equal(await vessels.innerText(),'1 × Example 10 cm dish');
  assert.equal(await vessels.locator('svg').count(),1);
  await tap('#edit_record');
  await tap('[data-remove-split="1"]');
  await until(contains('#retained_quantity','5'),'remove only added group');
  await disabled();
  await tap('.modal-footer [data-dismiss="modal"]');

  await click('action_freeze');
  await until(contains('#quantity-label','Dishes harvested for freezing'), 'freeze source quantity');
  await tap('#quantity-limit');
  assert.equal(await inputValue('quantity'),'5');
  assert.equal(await page.locator('#vials-limit').count(),0);
  await fill('quantity','2'); await fill('vials','3');
  await fill('vial_mode','cells');
  await fill('cells_per_vial','1166666.6789');
  await fill('label','Freeze preview'); await fill('storage_location','Fixture box');
  await openPreview();
  const source = page.locator('#record-review .review-card').filter({hasText:'G01'});
  assert.match(await source.innerText(),/Used 2 of 5 dishes\s+3 remain/);
  await until(contains('#record-review','3 vials frozen'), 'frozen vial output');
  // Only read-only counts are rounded. Switching notation keeps the original
  // amount in both the draft input and the preview's source data.
  const vialCount = page.locator('#record-review .frozen-node .cell-count');
  assert.equal(Number(await vialCount.getAttribute('data-count')),1166666.6789);
  for (const [style,expected] of [['grouped','1,166,666.68'],['compact','1.17M'],
    ['power','1.17 x 10^6'],['scientific','1.17E6']]) {
    await fill('cell_format',style);
    assert.equal(await vialCount.textContent(),expected);
  }
  assert.equal(await inputValue('cells_per_vial'),'1.1666666789E6');
  assert.equal(await page.evaluate(()=>window.cultrCounts.format(999500)),'1.0E6');
  await tap('#edit_record');
  await tap('.modal-footer [data-dismiss="modal"]');

  await click('action_passage');
  await until(visible('#dest_1_ratio'), 'ratio input');
  assert.equal(await page.locator('#performed_mode summary').innerText(),'+ Time');
  assert.ok(await evaluate(visible('#performed_day input')));
  const clock = page.locator('#performed_clock');
  assert.ok(await clock.isHidden());
  await until(visible('#harvested-limit'),'visible harvest limit');
  assert.equal(await page.locator('#harvested-limit').innerText(),'Max 5');
  assert.equal(await page.locator('#harvested').getAttribute('max'),'5');
  assert.equal(await page.locator('#dest_1_quantity-limit').count(),0);
  assert.equal(await page.locator('.destination details:has(#dest_1_medium) > summary').innerText(),'Conditions');
  assert.equal(await page.locator('.record-form > details:has(#performed_by) > summary').innerText(),'Performed by');
  assert.equal(await page.locator('#counter_preset,#consumed_ul,#uncorrected_dilution,#instrument,#preset_name').count(),0);
  const volume = page.locator('#collection_section #volume_ml');
  assert.equal(await volume.count(),1);
  assert.ok(await volume.isVisible());
  assert.ok(await page.locator('#concentration').isHidden());
  assert.ok(await page.locator('#viability_pct').isHidden());
  await checkFit('desktop-passage');
  await fill('volume_ml','5.125');
  const volumeNode = await volume.elementHandle();
  for (const mode of ['live','total','']) {
    await fill('count_mode',mode);
    assert.ok(await volume.isVisible());
    assert.ok(await volume.evaluate((node,original)=>node===original,volumeNode));
    assert.equal(await volume.inputValue(),'5.125');
  }
  await fill('count_mode','live');
  await until(visible('#volume_ml'),'total suspension volume outside details');
  await fill('concentration','1200000');
  await fill('viability_pct','80');
  assert.equal(await page.locator('input[name=count_mode]').count(),3);
  // The suspension-only choice stays mounted when hidden.
  assert.deepEqual(await page.locator('input[name=dest_1_mode]:visible').evaluateAll(
    inputs=>inputs.map(input=>input.value)),['ratio','live_cells','live_cells_cm2']);
  assert.equal(await evaluate(visible('#destination_tabs')), false);
  await checkFit('desktop-counting','#preview',false);

  await viewport(390,844);
  await checkFit('phone-collection','.step-next');
  await tap('.step-next');
  await checkFit('phone-seeding');
  await viewport(320,568);
  await checkFit('small-phone-seeding', '#preview',false);
  await tap('[data-passage-step="collection"]');
  await checkFit('small-phone-collection', '.step-next',false);
  await viewport(390,844);

  await fill('volume_ml','5');

  // Select a date and quarter-hour using the app's displayed (lab) zone.
  const clockValue = () => inputValue('performed_clock');
  const previewTime = () => page.locator('#record-review .review-context time').innerText();
  await tap('#performed_mode summary');
  await clock.waitFor();
  await fill('performed_clock','937');
  assert.equal(await clockValue(),'09:37');
  await tap('#performed_day input');
  await until(visible('.datepicker-dropdown'), 'open calendar');
  await evaluate(`void $('#performed_day input').bsDatepicker('setUTCDate',new Date(Date.UTC(2026,11,10))).trigger('change')`);
  await tap('.datepicker-dropdown .day.active');
  await until(`Array.from(document.getElementById('performed_slot').options)
    .some(o=>o.value === '2026-12-10T15:15:00Z' && o.text === '10:15')`, 'local time choices');
  assert.equal(await clockValue(),'09:37','changing the date preserves a typed minute');
  await fill('performed_slot','2026-12-10T15:15:00Z');
  assert.equal(await clockValue(),'10:15');
  await tap('.step-next');
  assert.ok(await page.locator('#performed_day input').isVisible());
  assert.ok(await clock.isVisible());
  await fill('dest_1_label','First plates');
  await selectVessel('dest_1_vessel_id','Example plate');
  await until(contains('#dest_1_quantity-label','Number of plates'), 'plate quantity label');
  await until(contains('#dest_1_mode','Live cells per plate'), 'plate dose radio');
  await fill('dest_1_quantity','2');
  assert.equal(await inputValue('dest_1_ratio'), '');
  await fill('dest_1_ratio','10');
  await fill('dest_1_mode','live_cells');
  await until(visible('#dest_1_cells'), 'cell-count default');
  assert.equal(await inputValue('dest_1_cells'), '');
  await fill('dest_1_cells','120000');
  await fill('dest_1_mode','ratio');
  await until(visible('#dest_1_ratio'), 'ratio default');
  assert.equal(await inputValue('dest_1_ratio'), '10');
  await fill('dest_1_mode','live_cells');
  await until(visible('#dest_1_cells'), 'retained edited cell count');
  assert.equal(await inputValue('dest_1_cells'), '1.2E5');
  await tap('#add_output');
  await until(visible('#dest_2_ratio'), 'selected second destination');
  await until(visible('#dest_2_label[data-cue=destination]'), 'mark the new destination');
  await fill('dest_2_label','Draft dish');
  await fill('dest_2_ratio','10');
  await until(contains('#dest_2_mode','Live cells per dish'), 'independent second dose label');
  await tap('#add_output');
  await until(visible('#dest_3_ratio'), 'new third destination');
  await tap('#remove_output');
  await until(visible('#dest_2_ratio'), 'previous destination after removal');
  await tap('#destination_tabs a[data-value="1"]');
  await until(visible('#dest_1_cells'), 'return to first destination');
  assert.equal(await inputValue('dest_1_label'), 'First plates');
  const editor = page.locator('#shiny-modal .modal-content > .modal-body');
  const editTop = await editor.evaluate(el=>{el.scrollTop=100; return el.scrollTop;});
  await openPreview();
  assert.equal(await previewTime(),'2026-12-10 10:15');
  await until(contains('.modal-body','1.2E5 / plate'), 'per-plate preview');
  const flow = page.locator('#record-review .review-flow');
  assert.equal(await flow.locator('.review-path').count(),2);
  assert.match(await flow.locator('.review-origin').innerText(),/Total source\s+6\.0E6 live cells/);
  assert.equal((await flow.innerText()).match(/1\.2E5 \/ plate/g).length,1);
  await checkFit('phone-preview','#commit',false);
  await flow.locator('.review-origin summary').click();
  assert.equal(await flow.locator('dt:text-is("Suspension (mL)") + dd').innerText(),'5');
  await checkFit('phone-preview-counts','#commit',false);
  await tap('#edit_record');
  await until(visible('#dest_1_cells'),'editing first destination again');
  assert.equal(await editor.evaluate(el=>el.scrollTop),editTop);
  assert.equal(await inputValue('dest_1_cells'), '1.2E5');
  assert.equal(await inputValue('volume_ml'), '5');
  assert.equal(await inputValue('performed_slot'), '2026-12-10T15:15:00Z');

  // The browser is in Tokyo. Preview uses the configured New York date and time.
  for (const [typed, expected] of [['937','09:37'],['1438','14:38'],['16:09','16:09']]) {
    await tap('[data-passage-step="collection"]');
    await fill('performed_clock',typed);
    await tap('.step-next');
    await openPreview();
    assert.equal(await previewTime(),'2026-12-10 ' + expected);
    await tap('#edit_record');
    await until(visible('#dest_1_cells'),'return from preview');
    assert.equal(await clockValue(),expected);
  }
  await tap('[data-passage-step="collection"]');
  await tap('#performed_mode summary');
  assert.ok(await page.locator('#performed_day input').isVisible());
  await clock.waitFor({state:'hidden'});
  assert.ok(await page.locator('#performed_slot').isHidden());
  await tap('.step-next');
  await openPreview();
  assert.equal(await previewTime(),'2026-12-10');
  await tap('#edit_record');
  await until(visible('#dest_1_cells'),'return from date-only preview');
  await tap('[data-passage-step="collection"]');
  assert.equal(await page.locator('#performed_mode summary').innerText(),'+ Time');
  assert.ok(await clock.isHidden());
  await tap('#performed_mode summary');
  await clock.waitFor();
  assert.equal(await clockValue(),'16:09');
  await fill('performed_slot','2026-12-10T15:15:00Z');
  await tap('.step-next');
  await tap('#destination_tabs a[data-value="2"]');
  assert.equal(await inputValue('dest_2_label'), 'Draft dish');
  await fill('dest_2_label','Second dish');
  for (const index of [2,1]) {
    await tap('#destination_tabs a[data-value="'+index+'"]');
    await fill('dest_'+index+'_treatment','Paired marker');
    await click('dest_'+index+'_ongoing');
  }
  await openPreview();
  await until(contains('#record-review','Second dish'), 'updated destination in fresh preview');
  await tap('#commit');
  await until('!document.getElementById("shiny-modal")', 'saved passage');
  await tap('.saved-notice summary');
  await tap('.saved-notice [data-saved-view]');
  await until(contains('.detail h2','First plates'), 'plate group selected');
  const headline = await page.locator('.history-headline').first().innerText();
  assert.ok(headline.includes('From G01 · 2 plates') && headline.includes('1.2E5 live cells/plate')
    && !headline.includes('Second dish'),headline);
  for (const [width, height] of [[1366,768], [782,768], [320,568], [390,844]]) {
    await viewport(width,height);
    const item = '#details .history-event';
    const summarySize = await page.locator(item).first().evaluate(event => {
      return {width:innerWidth,open:event.open,height:event.offsetHeight,headline:event.querySelector('.history-headline').offsetHeight,
        text:event.querySelector('.history-text').offsetHeight};
    });
    assert.ok(!summarySize.open && summarySize.height<=118,JSON.stringify(summarySize));
    await tap(item + ' > summary');
    await until(visible(item+'[open] .history-body table'),'full-width details');
    await tap(item + ' .extra-fields > summary');
    await until(visible(item+' .extra-fields table'),'count details by measure');
    const fit = await page.locator('#details .history-item').first().evaluate(row => {
      const summary=row.querySelector('.history-event > summary');
      const edit=row.querySelector('button').getBoundingClientRect();
      const time=row.querySelector('time').getBoundingClientRect();
      const details=row.querySelector('.history-body');
      return {width:row.clientWidth,summary:summary.clientHeight,body:details.clientWidth,
        table:Math.min(...Array.from(details.querySelectorAll('table'),table=>table.offsetWidth)),
        overflow:row.scrollWidth>row.clientWidth+1 ||
          details.scrollWidth>details.clientWidth+1 || edit.left<time.right};
    });
    console.log('history',JSON.stringify(fit));
    assert.ok(!fit.overflow && fit.table > fit.width*0.85 && fit.body===fit.width);
    await tap(item + ' .extra-fields > summary');
    await tap(item + ' > summary');
  }
  await checkFreezeLabel('Plates harvested for freezing');
  await click('action_passage');
  await until(contains('#harvested-label','Harvested plates'),'plate source unit');
  assert.equal(await page.locator('#harvested-limit').innerText(),'Max 2');
  const selectSource = (label,method='addItem') => page.locator('#extra_parents').evaluate((select,{label,method}) => {
    const picker = select.selectize;
    picker[method](Object.values(picker.options).find(o => o.label === label).value);
  },{label,method});
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await selectSource('G01');
  await until(visible('#pool_counts .quantity-max'),'pooled source limit');
  assert.equal(await page.locator('#pool_counts .quantity-max').innerText(),'Max 4');
  assert.equal(await page.locator('#pool_counts input').getAttribute('max'),'4');
  const pooled = await page.locator('#pool_counts input').getAttribute('id');
  const carry = page.locator('#dest_1_end_treatment_ids');
  assert.doesNotMatch(await carry.textContent(),/First plates/);
  await tap('#pool_counts .quantity-max');
  await tap('#harvested-limit');
  assert.equal(await inputValue(pooled),'4');
  assert.equal(await inputValue('harvested'),'2');
  for (const value of ['3', '', '1.5']) {
    await fill(pooled,value);
    await selectSource('Second dish');
    await until('document.querySelectorAll("#pool_counts input").length === 2','add a second source');
    const labels = await carry.locator('button').evaluateAll(buttons=>buttons.map(b=>b.getAttribute('aria-label')));
    assert.equal(labels.length,2);
    for (const source of ['First plates','Second dish']) {
      const label = labels.find(s=>s.includes(source));
      assert.match(label,/Paired marker.*[0-9a-f]{8}$/);
      assert.ok((await carry.textContent()).includes(label.slice(-8)));
    }
    assert.equal(await inputValue(pooled),value);
    await selectSource('Second dish','removeItem');
    await until('document.querySelectorAll("#pool_counts input").length === 1','remove the second source');
    assert.doesNotMatch(await carry.textContent(),/First plates|Second dish/);
    assert.equal(await inputValue(pooled),value);
  }
  await tap('.modal-footer [data-dismiss="modal"]');
  await click('action_passage');
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await selectSource('G01');
  await until(visible('#' + pooled),'reopen passage and select the same source');
  assert.equal(await inputValue(pooled),'1');
  await tap('.modal-footer [data-dismiss="modal"]');

  await click('back_to_cultures');
  await fill('inventory','frozen');
  await until(contains('#current_table','No frozen stock'), 'empty managed stock');
  await tap('#external_thaw');
  await fill('external_source','Incoming lot A');
  assert.equal(await page.locator('.quantity-max').count(),0);
  await fill('vials','2');
  await fill('label','External thaw');
  await selectVessel('vessel_id','Example flask');
  await until(contains('#quantity-label','Number of flasks'), 'external thaw count label');
  await fill('quantity','3');
  await checkFit('phone-external-thaw','#preview',false);
  await tap('#performed_mode summary');
  await fill('performed_clock','09:37');
  await checkFit('phone-external-thaw-time','#preview',false);
  await save();
  await tap('.saved-notice [data-saved-view]');
  await until(contains('#details .history-list','External vials · Incoming lot A'), 'readable external history');
  await until(contains('[data-event-kind=thaw] .history-time','09:37'), 'external thaw time');
  await checkFreezeLabel('Flasks harvested for freezing');
  assert.equal(await evaluate('document.documentElement.scrollWidth'), 390);
  await click('back_to_cultures');
  await click('new_group');
  await fill('quantity','7');
  for (const [name,unit,plural] of [
    ['Example plate','plate','plates'],
    ['Example flask','flask','flasks'],
    ['Example 10 cm dish','dish','dishes'],
    ['Example plate','plate','plates']
  ]) {
    await selectVessel('vessel_id',name);
    await until(contains('#quantity-label','Number of ' + plural), 'registration count for ' + name);
    await until(contains('#seed_live_per_unit-label','Initial live cells per ' + unit), 'registration dose for ' + name);
    assert.equal(await inputValue('quantity'),'7');
  }
  await checkFit('phone-registration','#save_record');
  await tap('.modal-footer [data-dismiss="modal"]');
  await tap('.display-options summary');
  await click('mobile_masters');
  await tap('#reference_tabs [data-value=vessels]');
  await click('add_vessel');
  await fill('unit', 'plate');
  await until(contains('#area_cm2-label','Culture area per plate'), 'vessel area label');
  assert.deepEqual(await page.locator('#unit option').allTextContents(),['Dish','Plate','Flask']);
  await tap('.modal-footer [data-dismiss="modal"]');
  await click('reference_close');
  await page.locator('#current_table').waitFor();

  await fill('search','Second dish');
  await openGroup('Second dish');
  const sourceId = await evaluate('document.querySelector(".detail").dataset.groupId');
  await click('action_passage');
  await tap('.step-next');
  await fill('dest_1_mode','live_cells');
  await fill('dest_1_cells','500000');
  await until(visible('[data-reuse-label]'),'source label suggestion');
  const suggestions = await page.locator('.label-suggestions button').allInnerTexts();
  assert.equal(suggestions[0],'Second dish · Keep label');
  assert.match(suggestions[1],/ · New label$/);
  // Preview immediately without waiting for the asynchronous label check.
  await tap('[data-reuse-label]');
  await openPreview();
  const destination = page.locator('#record-review .review-outputs .review-card');
  await until(contains('#record-review','Paired marker'),'inherited treatment before destination cards');
  assert.equal(await destination.locator('.review-card-head strong').innerText(),'Second dish');
  await until(contains('#record-review','saved as a target'), 'uncounted dose warning');
  await destination.locator('summary').click();
  await until(contains('#record-review','9.09E3'), 'rounded density');
  await tap('#commit');
  await tap('.saved-notice [data-saved-view]');
  await until('document.querySelector(".detail")?.dataset.groupId !== ' + JSON.stringify(sourceId)
    + ' && ' + contains('#details .history-list','9.09E3'),'same-label child history');

  await click('action_passage');
  await fill('count_mode','total');
  await until(visible('#volume_ml'),'Total reading shows optional suspension volume');
  assert.equal(await inputValue('volume_ml'),'');
  await fill('concentration','1000000');
  await fill('viability_pct','80');
  await tap('.step-next');
  await fill('dest_1_label','From concentration');
  await fill('dest_1_mode','live_cells');
  await fill('dest_1_cells','400000');
  await openPreview();
  await until(contains('#record-review','500 μL / dish'),'concentration-only seeding volume');
  await tap('#commit');
  await tap('.saved-notice [data-saved-view]');
  await until(contains('.detail h2','From concentration'),'concentration-only child');
  await click('observe');
  await until(visible('#confluence_pct'),'confluence slider');
  assert.equal(await page.locator('#confluence_pct').getAttribute('step'), '5');
  await page.locator('#confluence_pct').press('ArrowRight');
  await until('document.querySelector(".confluence-number").value === "55"','keyboard slider step');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await until(contains('#details .history-list','55% confluence'),'saved slider value');

  // A rename keeps the same group, selection and history, even with one vessel.
  const originalId = await page.locator('#details .detail').getAttribute('data-group-id');
  await click('action_split_group');
  await retained.waitFor();
  assert.equal(await page.locator('#add_output').count(),0);
  assert.equal(await available.innerText(),'1');
  await fill('retained_label','G01');
  await until(contains('#retained_label_status','already in use'),'existing group collision');
  await disabled();
  await fill('retained_label','Renamed dish');
  await save();
  await until(contains('#details h2','Renamed dish'),'renamed selection');
  assert.equal(await page.locator('#details .detail').getAttribute('data-group-id'),originalId);
  assert.equal(await inputValue('search'),'Second dish');
  await until(contains('#details .history-list','From concentration → Renamed dish'),'rename in history');
  await tap('#details [data-event-kind=rename] [data-correct-id]');
  await page.locator('#pick_void').waitFor();
  assert.equal(await page.locator('.split-editor').count(),0);
  await tap('.modal-footer [data-dismiss="modal"]');
  await page.locator('#details [data-event-kind=passage] [data-correct-id]').last().click();
  assert.equal(await inputValue('dest_1_label'),'From concentration');
  assert.ok(!await page.locator('#dest_1_label').isEditable());
  await tap('.modal-footer [data-dismiss="modal"]');

  await click('back_to_cultures');
  await fill('search','G01');
  await openGroup('G01');
  await click('action_split_group');
  await fill('retained_label','Main dish');
  await click('add_output');
  await fill('dest_1_label','Separate dish');
  await click('save_record');
  await until(contains('#details h2','Main dish'),'combined save selects renamed source');
  assert.equal(await inputValue('search'),'G01');
  await until(contains('#details .history-list','Separate dish'),'new group recorded alongside rename');
  await tap('#details [data-event-kind=regroup] [data-correct-id]');
  assert.equal(await inputValue('dest_1_label'),'Separate dish');
  assert.equal(await retained.count(),0);
  assert.equal(await balance.innerText(),'3 of 4 dishes remain');
  await click('pick_void');
  await until(contains('#record-review','Group label'),'Void restores the original name');
  await click('confirm_void');
  await until(contains('#details h2','G01'),'restored group stays selected after Void');
  assert.equal(await inputValue('search'),'G01');

  // The optional rename belongs to the primary source, even when the
  // collection and seeding sections are shown on separate mobile steps.
  const groupId = () => page.locator('#details .detail').getAttribute('data-group-id');
  const firstSource = await groupId();
  const rename = '#rename_remaining > summary';
  const keep = '#seeding_section [data-reuse-label="G01"]';
  const selected = name => page.locator('#details').getByRole('heading',{name,exact:true}).waitFor();
  await click('action_passage');
  await tap(rename);
  assert.equal(await retained.inputValue(),'');
  await fill('retained_label','g01');
  await until(contains('#retained_label_status','different label'),'case-only rename blocked');
  await fill('retained_label','');
  await tap('#rename_remaining .auto-label');
  await until(contains('#retained_label_status','available'),'remaining group Auto label');
  const backup = await retained.inputValue();
  assert.equal(backup,'G02');
  assert.equal(await page.locator('#rename_remaining .reuse-label').count(),0);
  await checkFit('phone-passage-rename','.step-next',false);
  await tap('.step-next');
  await page.locator(keep).waitFor();
  await fill('dest_1_label',backup.toLowerCase());
  await until(contains('#dest_1_label_status','remaining group'),'duplicate retained and seeded group labels');
  await fill('dest_1_label','Temporary');
  await fill('dest_1_ratio','2');
  await fill('dest_1_quantity','2');
  await tap('[data-passage-step="collection"]');
  await tap(rename);
  await tap('.step-next');
  await page.locator(keep).waitFor({state:'detached'});
  await openPreview();
  assert.ok(!(await page.locator('#record-review').innerText()).includes(backup));
  await tap('#edit_record');
  await tap('[data-passage-step="collection"]');
  await tap(rename);
  assert.equal(await retained.inputValue(),backup);
  await tap('#harvested-limit');
  await page.locator(rename).waitFor({state:'hidden'});
  await tap('.step-next');
  await page.locator(keep).waitFor();
  await openPreview();
  assert.ok(!(await page.locator('#record-review').innerText()).includes(backup));
  await tap('#edit_record');
  await tap('[data-passage-step="collection"]');
  await fill('harvested','1');
  await retained.waitFor();
  assert.equal(await retained.inputValue(),backup);
  await tap('.step-next');
  await tap(keep);
  await openPreview();
  const renamedSource = page.locator('#record-review .review-origin');
  assert.equal(await renamedSource.locator('strong').innerText(),'G01');
  assert.match(await renamedSource.innerText(),/3 remain as G02/);
  const seeded = page.locator('#record-review .review-outputs .review-card');
  assert.equal(await seeded.locator('.review-card-head strong').innerText(),'G01');
  assert.match(await seeded.locator('.review-card-head').innerText(),/2 × Example 10 cm dish/);
  await tap('#commit');
  await selected(backup);
  assert.equal(await groupId(),firstSource);
  await tap('.saved-notice [data-saved-view]');
  await selected('G01');
  assert.notEqual(await groupId(),firstSource);
  await tap('#details [data-event-kind=passage] [data-correct-id]');
  await until(contains('.recorded-rename','G01 → G02'),'recorded rename is fixed during edits');
  assert.equal(await retained.count(),0);
  await tap('.step-next');
  assert.ok(!await page.locator('#dest_1_label').isEditable());
  await tap('.modal-footer [data-dismiss="modal"]');

  // Transfer the name again on a second partial Passage. The one-dish
  // successor can still Keep the same name on a later full Passage.
  await click('action_passage');
  await tap(rename);
  await fill('retained_label','Second backup');
  await tap('.step-next');
  await tap(keep);
  await fill('dest_1_ratio','2');
  await click('save_record');
  await selected('Second backup');
  await tap('.saved-notice [data-saved-view]');
  await selected('G01');
  await click('action_passage');
  await page.locator('#harvested').waitFor();
  assert.equal(await page.locator('#rename_remaining').count(),0);
  await tap('.step-next');
  await tap(keep);
  await fill('dest_1_ratio','2');
  await openPreview();
  await until(contains('#record-review','Group ends'),'ordinary full Passage after repeated transfers');
  await tap('#edit_record');
  await tap('.modal-footer [data-dismiss="modal"]');
}
