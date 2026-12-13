// Called by the existing Chrome harness with a private synthetic database.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

export async function exerciseForms({send, session, click, fill, until, evaluate, save}) {
  const visible = selector => `!!document.querySelector(${JSON.stringify(selector)})?.getClientRects().length`;
  const contains = (selector, text) => `document.querySelector(${JSON.stringify(selector)})?.textContent.replace(/\\s+/g," ").includes(${JSON.stringify(text)})`;
  async function tap(selector) {
    await until(visible(selector), 'visible ' + selector);
    await evaluate(`document.querySelector(${JSON.stringify(selector)}).click()`);
  }
  async function openPreview() {
    await delay(350);
    await click('preview');
    await until(visible('#commit') + ' || !!document.querySelector(".shiny-notification-error")', 'operation preview');
    assert.ok(await evaluate(visible('#commit')), await evaluate('document.querySelector(".shiny-notification-error")?.innerText'));
  }
  async function checkFreezeLabel(label) {
    await click('action_freeze');
    await until(contains('#quantity-label',label), 'freeze source unit');
    await tap('.modal-footer [data-dismiss="modal"]');
  }
  async function viewport(width, height) {
    await send('Emulation.setDeviceMetricsOverride', {width, height, deviceScaleFactor:1, mobile:width<721}, session);
    await until('document.documentElement.clientWidth === ' + width, 'viewport resize');
  }
  async function selectVessel(id, name) {
    await until(visible("#" + id), "visible vessel picker");
    const value = await evaluate(`Array.from(document.getElementById(${JSON.stringify(id)}).options)
      .find(o => o.text === ${JSON.stringify(name)}).value`);
    await fill(id, value);
  }
  async function checkFit(name, footer='#preview', allFieldsFit=true) {
    await until(visible(footer), 'visible footer action');
    const sizes = await evaluate(`(() => {
      const body = document.querySelector('.modal-body');
      const v = document.documentElement;
      const button = document.querySelector(${JSON.stringify(footer)}).getBoundingClientRect();
      const controls = [...body.querySelectorAll('input, select, textarea, button')].map(el=>el.getBoundingClientRect())
        .filter(r=>r.width>0 && r.height>0);
      return {width:v.clientWidth, height:v.clientHeight, pageWidth:v.scrollWidth,
        bodyWidth:body.clientWidth, bodyContentWidth:body.scrollWidth, bodyHeight:body.clientHeight,
        contentHeight:body.scrollHeight, footerBottom:Math.ceil(button.bottom),
        overflow:controls.some(r=>r.right>v.clientWidth+1 || r.left < -1)};
    })()`);
    console.log(name, JSON.stringify(sizes));
    assert.equal(sizes.pageWidth, sizes.width);
    assert.ok(sizes.bodyContentWidth <= sizes.bodyWidth + 1 && !sizes.overflow);
    assert.ok(sizes.footerBottom <= sizes.height + 1);
    if (allFieldsFit) assert.ok(sizes.contentHeight <= sizes.bodyHeight + 1, 'Default fields require scrolling');
    if (process.env.CULTR_SCREENSHOTS) {
      const image = await send('Page.captureScreenshot', {format:'png'}, session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS, name + '.png'), Buffer.from(image.data,'base64'));
    }
  }

  await send('Emulation.setTimezoneOverride',{timezoneId:'Asia/Tokyo'},session);
  await viewport(1366,768);
  await until(contains('.mast-zone','TZ: UTC'),'configured time zone');
  assert.equal(await evaluate('document.querySelector(".mast-zone").title'), 'America/New_York');
  assert.match(await evaluate('document.querySelector(".mast-zone").textContent'), /^TZ: UTC-[45]$/);
  assert.ok(await evaluate('[...document.querySelectorAll(".history-time")].some(td=>td.textContent === "2026-12-03 10:00")'));
  await click('new_group');
  await fill('label','G0');
  await delay(400);
  assert.equal(await evaluate('document.getElementById("label_status").textContent'),'');
  await fill('label','g01');
  await until(contains('#label_status','already in use'),'existing group label');
  await tap('.auto-label');
  await until(contains('#label_status','available'),'incremented label');
  assert.equal(await evaluate('document.getElementById("label").value'),'g02');
  await fill('label','Sample');
  await tap('.auto-label');
  await until('document.getElementById("label").value === "Sample-1"', 'suffix for a text label');
  await fill('label','g00');
  await tap('.auto-label');
  await until('document.getElementById("label").value === "g02"', 'skip reserved G01');
  await tap('.modal-footer [data-dismiss="modal"]');
  await fill('search','No matching fixture');
  await until(contains('#current_table','No cultures match'), 'filtered inventory');
  await tap('#clear-search');
  await until(contains('#current_table','G01'), 'cleared inventory');
  assert.equal(await evaluate('document.activeElement.id'), 'search');
  assert.equal(await evaluate('!!document.querySelector("#action_identify")'),false);
  await click('action_split_group');
  await fill('split_mode','identify');
  await until(contains('.modal-body', 'Track this dish individually'), 'tracking explanation');
  await until(contains('#label-label','Label on the dish'), 'physical dish label');
  await fill('label','Dish A');
  await openPreview();
  await until(contains('.modal-body','4 remaining in the source group'), 'tracking preview');
  await tap('.modal-footer [data-dismiss="modal"]');

  await click('action_freeze');
  await until(contains('#quantity-label','Dishes harvested for freezing'), 'freeze source quantity');
  await fill('quantity','2'); await fill('vials','3');
  await fill('label','Freeze preview'); await fill('storage_location','Fixture box');
  await openPreview();
  await until(contains('.modal-body','2 dishes harvested for freezing'), 'freeze inputs in preview');
  await until(contains('.modal-body','3 of 5 still active'), 'freeze source balance in preview');
  await until(contains('.modal-body','3 vials frozen'), 'frozen vial output');
  await tap('.modal-footer [data-dismiss="modal"]');

  await click('action_passage');
  await until(visible('#dest_1_ratio'), 'ratio input');
  assert.equal(await evaluate('document.getElementById("performed_mode").value'),'day');
  assert.ok(await evaluate(visible('#performed_day input')));
  assert.ok(!await evaluate(visible('#performed_clock')));
  await until(visible('#harvested-limit'),'visible harvest limit');
  assert.equal(await evaluate('document.querySelector("#harvested-limit").innerText'),'Max 5');
  assert.equal(await evaluate('document.querySelector("#harvested").max'),'5');
  await fill('count_mode','live');
  await until(visible('#volume_ml'),'total suspension volume outside details');
  await fill('concentration','1200000');
  await fill('viability_pct','80');
  assert.equal(await evaluate('document.querySelectorAll("input[name=count_mode]").length'),3);
  assert.equal(await evaluate('document.querySelectorAll("input[name=dest_1_mode]").length'),2);
  assert.equal(await evaluate(visible('#destination_tabs')), false);
  await checkFit('desktop-passage');

  await viewport(390,844);
  await checkFit('phone-collection','.step-next');
  await tap('.step-next');
  await checkFit('phone-seeding');
  await viewport(320,568);
  await checkFit('small-phone-seeding', '#preview');
  await tap('[data-passage-step="collection"]');
  await checkFit('small-phone-collection', '.step-next');
  await viewport(390,844);

  await tap('#collection_section .extra-fields:has(#consumed_ul) > summary');
  await until(visible('#consumed_ul'),'expanded counting inputs');
  await fill('volume_ml','5');
  await until(contains('#consumed_ul-label','Volume taken for counting (µL)'), 'counting volume unit');
  await fill('consumed_ul','12.5');
  assert.ok(await evaluate('document.querySelector("#consumed_ul").validity.valid'));
  await fill('instrument','Example counter');
  await fill('uncorrected_dilution','2');
  await fill('preset_name','Example preset');
  await click('save_preset');
  await until('document.getElementById("counter_preset").value === "Example preset"','saved preset');
  await fill('instrument','');
  await fill('consumed_ul','3');
  await fill('uncorrected_dilution','1');
  await click('apply_preset');
  await until('document.getElementById("instrument").value === "Example counter" && document.getElementById("consumed_ul").value === "12.5" && document.getElementById("uncorrected_dilution").value === "2"','three preset values');
  await fill('uncorrected_dilution','1');
  await tap('#collection_section .extra-fields:has(#consumed_ul) > summary');

  // Select a date and quarter-hour using the app's displayed (lab) zone.
  const clockValue = () => evaluate('document.getElementById("performed_clock").value');
  const previewTime = () => evaluate(`Array.from(document.querySelectorAll('#record-review .pairs dt'))
    .find(dt => dt.textContent === 'performed at')?.nextElementSibling.textContent`);
  await fill('performed_mode','pick');
  await until(visible('#performed_clock'), 'clock after selecting date and time');
  await fill('performed_clock','937');
  assert.equal(await clockValue(),'09:37');
  await tap('#performed_day input');
  await evaluate("document.querySelector('#performed_day input').focus()");
  await until(visible('.datepicker-dropdown'), 'open calendar');
  await evaluate(`void $('#performed_day input').bsDatepicker('setUTCDate',new Date(Date.UTC(2026,11,10))).trigger('change')`);
  await tap('.datepicker-dropdown .day.active');
  await until(`Array.from(document.getElementById('performed_slot').options)
    .some(o=>o.value === '2026-12-10T15:15:00Z' && o.text === '10:15')`, 'local time choices');
  assert.equal(await clockValue(),'09:37','changing the date preserves a typed minute');
  await fill('performed_slot','2026-12-10T15:15:00Z');
  assert.equal(await clockValue(),'10:15');
  await tap('.step-next');
  await fill('dest_1_label','First plates');
  await selectVessel('dest_1_vessel_id','Example plate');
  await until(contains('#dest_1_quantity-label','Number of plates'), 'plate quantity label');
  await until(contains('#dest_1_mode','Live cells per plate'), 'plate dose radio');
  await fill('dest_1_quantity','2');
  assert.equal(await evaluate('document.querySelector("#dest_1_ratio").value'), '10');
  await fill('dest_1_mode','live_cells');
  await until(visible('#dest_1_cells'), 'cell-count default');
  assert.equal(await evaluate('document.querySelector("#dest_1_cells").value'), '5.0E5');
  await fill('dest_1_cells','120000');
  await fill('dest_1_mode','ratio');
  await until(visible('#dest_1_ratio'), 'ratio default');
  assert.equal(await evaluate('document.querySelector("#dest_1_ratio").value'), '10');
  await fill('dest_1_mode','live_cells');
  await until(visible('#dest_1_cells'), 'retained edited cell count');
  assert.equal(await evaluate('document.querySelector("#dest_1_cells").value'), '1.2E5');
  await tap('#add_output');
  await until(visible('#dest_2_ratio'), 'selected second destination');
  await fill('dest_2_label','Draft dish');
  await until(contains('#dest_2_mode','Live cells per dish'), 'independent second dose label');
  await tap('#add_output');
  await until(visible('#dest_3_ratio'), 'new third destination');
  await tap('#remove_output');
  await until(visible('#dest_2_ratio'), 'previous destination after removal');
  await tap('#destination_tabs a[data-value="1"]');
  await until(visible('#dest_1_cells'), 'return to first destination');
  assert.equal(await evaluate('document.querySelector("#dest_1_label").value'), 'First plates');
  await openPreview();
  assert.equal(await previewTime(),'2026-12-10 10:15 EST');
  await until(contains('.modal-body','1.2E5 / plate'), 'per-plate preview');
  await until(contains('.modal-body','12.5 µL taken for counting'), 'counting volume in preview');
  assert.ok(!await evaluate(contains('#record-review','Remaining (mL)')));
  await checkFit('phone-preview','#commit',false);
  await tap('#edit_record');
  await until(visible('#dest_1_cells'),'editing first destination again');
  assert.equal(await evaluate('document.querySelector("#dest_1_cells").value'), '1.2E5');
  assert.equal(await evaluate('document.querySelector("#consumed_ul").value'), '12.5');
  assert.equal(await evaluate('document.querySelector("#performed_slot").value'), '2026-12-10T15:15:00Z');

  // The browser is in Tokyo. Preview uses the configured New York date and time.
  for (const [typed, expected] of [['937','09:37'],['1438','14:38'],['16:09','16:09']]) {
    await tap('[data-passage-step="collection"]');
    await fill('performed_clock',typed);
    await tap('.step-next');
    await openPreview();
    assert.equal(await previewTime(),'2026-12-10 ' + expected + ' EST');
    await tap('#edit_record');
    await until(visible('#dest_1_cells'),'return from preview');
    assert.equal(await clockValue(),expected);
  }
  await tap('[data-passage-step="collection"]');
  await fill('performed_mode','day');
  await until(visible('#performed_day input') + ' && !' + visible('#performed_clock'),'date without a clock');
  assert.ok(!await evaluate(visible('#performed_slot')));
  await tap('.step-next');
  await openPreview();
  assert.equal(await previewTime(),'2026-12-10');
  await tap('#edit_record');
  await until(visible('#dest_1_cells'),'return from date-only preview');
  await tap('[data-passage-step="collection"]');
  assert.equal(await evaluate('document.getElementById("performed_mode").value'),'day');
  assert.ok(!await evaluate(visible('#performed_clock')));
  await fill('performed_mode','pick');
  await until(visible('#performed_clock'),'restore time input');
  assert.equal(await clockValue(),'16:09');
  await fill('performed_slot','2026-12-10T15:15:00Z');
  await tap('.step-next');
  await tap('#destination_tabs a[data-value="2"]');
  assert.equal(await evaluate('document.querySelector("#dest_2_label").value'), 'Draft dish');
  await fill('dest_2_label','Second dish');
  await openPreview();
  await until(contains('#record-review','Second dish'), 'updated destination in fresh preview');
  await tap('#commit');
  await until('!document.getElementById("shiny-modal")', 'saved passage');
  await until(contains('.detail','12.5 µL taken for counting'), 'counting volume in saved history');
  await until(contains('.detail h2','First plates'), 'plate group selected');
  const headline = await evaluate('document.querySelector(".history-headline").innerText');
  assert.ok(headline.includes('From G01 · 2 plates') && headline.includes('1.2E5 live cells/plate')
    && !headline.includes('Second dish'),headline);
  for (const [width, height] of [[1366,768], [782,768], [320,568], [390,844]]) {
    await viewport(width,height);
    const item = '.detail .history-event';
    const summarySize = await evaluate(`(() => {
      const event=document.querySelector('.detail .history-event');
      return {width:innerWidth,open:event.open,height:event.offsetHeight,headline:event.querySelector('.history-headline').offsetHeight,
        text:event.querySelector('.history-text').offsetHeight};
    })()`);
    assert.ok(!summarySize.open && summarySize.height<=118,JSON.stringify(summarySize));
    await tap(item + ' > summary');
    await until(visible(item+'[open] .history-body table'),'full-width details');
    await tap(item + ' .extra-fields > summary');
    await until(visible(item+' .extra-fields table'),'count details by measure');
    const fit = await evaluate(`(() => {
      const row=document.querySelector('.detail .history-item');
      const summary=row.querySelector('.history-event > summary');
      const edit=row.querySelector('button').getBoundingClientRect();
      const time=row.querySelector('time').getBoundingClientRect();
      const details=row.querySelector('.history-body');
      return {width:row.clientWidth,summary:summary.clientHeight,body:details.clientWidth,
        table:Math.min(...Array.from(details.querySelectorAll('table'),table=>table.offsetWidth)),
        overflow:row.scrollWidth>row.clientWidth+1 ||
          details.scrollWidth>details.clientWidth+1 || edit.left<time.right};
    })()`);
    console.log('history',JSON.stringify(fit));
    assert.ok(!fit.overflow && fit.table > fit.width*0.85 && fit.body===fit.width);
    await tap(item + ' .extra-fields > summary');
    await tap(item + ' > summary');
  }
  await checkFreezeLabel('Plates harvested for freezing');
  await click('action_passage');
  await until(contains('#harvested-label','Harvested plates'),'plate source unit');
  assert.equal(await evaluate('document.querySelector("#harvested-limit").innerText'),'Max 2');
  const selectSource = (label,method='addItem') => evaluate(`(() => {
    const picker = document.querySelector('#extra_parents').selectize;
    picker.${method}(Object.values(picker.options).find(o => o.label === ${JSON.stringify(label)}).value);
  })()`);
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await selectSource('G01');
  await until(visible('#pool_counts .harvest-quantity span'),'pooled source limit');
  assert.equal(await evaluate('document.querySelector("#pool_counts .harvest-quantity span").innerText'),'Max 4');
  assert.equal(await evaluate('document.querySelector("#pool_counts .harvest-quantity input").max'),'4');
  const pooled = await evaluate('document.querySelector("#pool_counts input").id');
  for (const value of ['3', '', '1.5']) {
    await fill(pooled,value);
    await selectSource('Second dish');
    await until('document.querySelectorAll("#pool_counts input").length === 2','add a second source');
    assert.equal(await evaluate(`document.getElementById("${pooled}").value`),value);
    await selectSource('Second dish','removeItem');
    await until('document.querySelectorAll("#pool_counts input").length === 1','remove the second source');
    assert.equal(await evaluate(`document.getElementById("${pooled}").value`),value);
  }
  await tap('.modal-footer [data-dismiss="modal"]');
  await click('action_passage');
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await selectSource('G01');
  await until(visible('#' + pooled),'reopen passage and select the same source');
  assert.equal(await evaluate(`document.getElementById("${pooled}").value`),'1');
  await tap('.modal-footer [data-dismiss="modal"]');

  await tap('#action_seed_more');
  await until(contains('.modal-body','Suspension from an earlier passage'), 'remaining suspension');
  assert.ok(!await evaluate(contains('#suspension_id','% remaining')));
  await fill('dest_1_label','Later dish');
  await save();
  await until(contains('.detail h2','Later dish'), 'subsequent seeding');

  await fill('inventory','frozen');
  await until(contains('#current_table','No frozen stock'), 'empty managed stock');
  await tap('#external_thaw');
  await fill('external_source','Incoming lot A');
  await fill('vials','2');
  await fill('label','External thaw');
  await selectVessel('vessel_id','Example flask');
  await until(contains('#quantity-label','Number of flasks'), 'external thaw count label');
  await fill('quantity','3');
  await checkFit('phone-external-thaw');
  await save();
  await until(contains('.detail','External vials · Incoming lot A'), 'readable external history');
  await checkFreezeLabel('Flasks harvested for freezing');
  assert.equal(await evaluate('document.documentElement.scrollWidth'), 390);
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
    assert.equal(await evaluate('document.getElementById("quantity").value'),'7');
  }
  await checkFit('phone-registration');
  await tap('.modal-footer [data-dismiss="modal"]');
  await click('masters'); await click('add_vessel');
  await fill('unit', 'plate');
  await until(contains('#area_cm2-label','Culture area per plate'), 'vessel area label');
  assert.equal(await evaluate('!!document.querySelector("#unit option[value=well]")'),false);
  await tap('.modal-footer [data-dismiss="modal"]');

  await fill('search','Second dish');
  await until(contains('.detail h2','Second dish'),'single-dish source');
  const sourceId = await evaluate('document.querySelector(".detail").dataset.groupId');
  await click('action_passage');
  await tap('.step-next');
  await tap('[data-reuse-label]');
  await fill('dest_1_mode','live_cells');
  await openPreview();
  await until(contains('#record-review','saved as a target'), 'uncounted dose warning');
  await until(contains('#record-review','9.091E3'), 'rounded density');
  await tap('#commit');
  await until('document.querySelector(".detail")?.dataset.groupId !== ' + JSON.stringify(sourceId)
    + ' && ' + contains('.detail','9.091E3'),'same-label child history');

  await click('action_passage');
  await fill('count_mode','total');
  await until(visible('#volume_ml'),'Total reading shows optional suspension volume');
  await until(contains('#counter_preset','Example preset'),'preset available after reopening the form');
  await fill('concentration','1000000');
  await fill('viability_pct','80');
  await tap('.step-next');
  await fill('dest_1_label','From concentration');
  await fill('dest_1_mode','live_cells');
  await fill('dest_1_cells','400000');
  await openPreview();
  await until(contains('#record-review','0.5 mL / dish'),'concentration-only seeding volume');
  await tap('#commit');
  await until(contains('.detail h2','From concentration'),'concentration-only child');
  await click('observe');
  await until(visible('#confluence_pct'),'confluence slider');
  assert.equal(await evaluate('document.querySelector("#confluence_pct").step'), '5');
  await evaluate('document.querySelector("#confluence_pct").focus()');
  await send('Input.dispatchKeyEvent',{type:'keyDown',key:'ArrowRight',code:'ArrowRight',windowsVirtualKeyCode:39},session);
  await send('Input.dispatchKeyEvent',{type:'keyUp',key:'ArrowRight',code:'ArrowRight',windowsVirtualKeyCode:39},session);
  await until(contains('.confluence-field output','55%'),'keyboard slider step');
  await save();
}
