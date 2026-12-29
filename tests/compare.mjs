import assert from 'node:assert/strict';

export async function exerciseCompare({page, click, fill, save, tap, screenshot, openGroup}) {
  // G02 shares the original reading with G01. Editing it must target its owner.
  await openGroup('G01');
  await click('action_split_group');
  await click('add_output');
  await fill('dest_1_label','G02');
  await click('add_output');
  await fill('dest_2_label','G03');
  await save();
  await page.locator('#details h2').filter({hasText:/^G02$/}).waitFor();
  const open = () => tap('#group_compare');
  await open();
  const compare = page.locator('#compare_page');
  const candidate = compare.getByRole('checkbox',{name:'Compare G01'});
  const pin = compare.getByRole('button',{name:'Highlight G01'});
  const point = percent => compare.getByRole('button',{name:new RegExp('G01 · '+percent+'%.*Shared by')});
  await candidate.waitFor();
  assert.equal(await compare.locator('.cm-chip').count(),1,'Shared readings alone add no new curve');
  await candidate.check();
  assert.equal(await compare.locator('#cm-name').innerText(),'G02');
  const id = await point(60).getAttribute('data-event-id');
  const opacity = compare.getByRole('combobox',{name:'Line opacity',exact:true});
  const sharedOpacity = () => point(60).evaluate(mark=>getComputedStyle(mark).opacity);
  const swatches = () => compare.locator('.cm-pin').evaluateAll(pins=>
    pins.map(pin=>getComputedStyle(pin,'::before').opacity));
  assert.equal(await compare.getByRole('combobox',{name:/opacity/i}).count(),1);
  assert.equal(await sharedOpacity(),'1');
  await opacity.selectOption({label:'75%'});
  assert.equal(await sharedOpacity(),'0.75');
  assert.deepEqual(await swatches(),['0.75','0.75']);
  await pin.click();
  assert.equal(await sharedOpacity(),'0.75');
  await pin.click();
  assert.equal(await sharedOpacity(),'0.75');

  // Hiding a selected row must leave its curve and selection intact.
  const search = compare.getByRole('searchbox');
  const filters = compare.getByRole('button',{name:'Filters',exact:true});
  await search.fill('missing');
  await compare.locator('.cm-empty').waitFor();
  assert.equal(await candidate.count(),0);
  assert.ok(await pin.isVisible());
  await pin.click();
  for (const name of ['G01','G02']) {
    const history=compare.getByRole('button',{name:'History · '+name,exact:true});
    await history.click();
    const source=page.locator('#source_records');
    await source.getByRole('heading',{name,exact:true}).waitFor();
    assert.ok(await source.locator('.history-plan-toggle').isVisible());
    await page.locator('#shiny-modal').getByRole('button',{name:'Close',exact:true}).click();
    await source.waitFor({state:'detached'});
    assert.equal(await pin.getAttribute('aria-pressed'),'true');
    assert.equal(await search.inputValue(),'missing');
    assert.equal(await opacity.inputValue(),'0.75');
    assert.equal(await compare.locator('#cm-name').innerText(),'G02');
  }
  await pin.click();
  await search.clear();
  await filters.click();
  await compare.getByLabel('Status',{exact:true}).selectOption('ended');
  await compare.locator('.cm-empty').waitFor();
  await compare.locator('.cm-settings').getByRole('button',{name:'Clear filters'}).click();
  assert.ok(await candidate.isChecked());
  await filters.click();
  await compare.getByLabel('Sort candidates').selectOption('name');
  await compare.getByRole('button',{name:'Calendar',exact:true}).click();
  assert.equal(await opacity.inputValue(),'0.75');
  assert.equal(await sharedOpacity(),'0.75');

  await page.setViewportSize({width:320,height:568});
  await page.waitForFunction(() => {
    const chart = document.querySelector('.cm-chart');
    return chart.querySelector('svg')?.width.baseVal.value === chart.clientWidth;
  });
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= 320));
  await compare.locator('.cm-legend').scrollIntoViewIfNeeded();
  await opacity.selectOption({label:'25%'});
  assert.equal(await sharedOpacity(),'0.25');
  if (process.env.CULTR_SCREENSHOTS) await page.locator('.shiny-notification').first().waitFor({state:'hidden',timeout:35000});
  await screenshot('compare-phone');
  const plotY = percent => point(percent).evaluate(mark => mark.getCTM().f);
  const before = await plotY(60);
  await point(60).click();
  const edit = page.locator('#shiny-modal').getByRole('button',{name:'Edit record'});
  assert.equal(await edit.getAttribute('data-correct-id'),id);
  await edit.click();
  assert.match(await page.locator('.edit-title').innerText(),/Edit observation\s+G01/);
  assert.equal(await page.locator('#edit_passage').count(),0);
  await page.locator('#replacement_pct').press('ArrowRight');
  await fill('reason','Compare correction');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  assert.equal(await point(65).getAttribute('data-event-id'),id);
  assert.ok(await plotY(65) < before, 'The corrected point moves up on the chart');
  assert.equal(await point(60).count(),0);

  await click('group_history');
  await page.locator('#details .history-item').filter({hasText:'Earlier · G01'})
    .filter({hasText:'65% confluence'}).waitFor();
  await open();
  await point(65).waitFor();
  assert.equal(await compare.locator('#cm-name').innerText(),'G02');
  assert.ok(await candidate.isChecked());
  assert.equal(await opacity.inputValue(),'0.25');
  assert.deepEqual(await swatches(),['0.25','0.25']);
  await compare.getByRole('button',{name:'Reset to defaults'}).click();
  assert.equal(await opacity.inputValue(),'1');
  assert.deepEqual(await swatches(),['1','1']);

  // Removing the reference through its own split must return to a usable inventory.
  await page.setViewportSize({width:1200,height:800});
  await compare.locator('[data-kind=split_group]').first().click();
  await edit.click();
  await tap('[data-remove-split="1"]');
  await save();
  await page.locator('#inventory_title h1').waitFor();
  await fill('search','G03');
  await openGroup('G03');
  await open();
  await compare.locator('#cm-name').filter({hasText:/^G03$/}).waitFor();
  assert.equal(await page.locator('.shiny-output-error').count(),0);
}
