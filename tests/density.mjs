import assert from 'node:assert/strict';

export async function exerciseDensity({page, tap, fill, click, screenshot, openGroup}) {
  await fill('cell_format','grouped');
  await openGroup('G01');
  await tap('#group_compare');
  const compare = page.locator('#compare_page');
  const button = name => compare.getByRole('button',{name,exact:true});
  const candidate = name => compare.getByRole('checkbox',{name:'Compare '+name,exact:true});
  const chart = compare.locator('.cm-chart');
  const observation = chart.locator('.cp-mark[data-kind=observe]');
  const seeds = chart.locator('.cp-mark[data-kind=seeding]');
  const passage = chart.locator('.cp-mark[data-kind=passage]');
  const segment = chart.locator('.cp-segment');
  const x = point => point.evaluate(mark=>mark.getCTM().e);

  await observation.waitFor();
  assert.equal(await button('Confluence').getAttribute('aria-pressed'),'true');
  await button('Cell density').click();
  await chart.locator('.cp-plot-empty').waitFor();
  assert.equal(await chart.locator('.cp-mark').count(),0);
  await candidate('G05').check();
  const split = chart.locator('.cp-mark[data-kind=split_group]');
  assert.match(await split.getAttribute('aria-label'),/Day 1\.25/);
  assert.match(await passage.getAttribute('aria-label'),/2026-12-02 · Date only · Day 1(?: · |$)/);
  assert.equal(await x(passage),await x(split),'The date-only passage must not precede the split');
  await button('Calendar').click();
  assert.equal(await x(passage),await x(split));
  await button('Elapsed days').click();
  await candidate('G05').uncheck();

  await candidate('G03').check();
  const id = await seeds.getAttribute('data-event-id');
  assert.ok(id);
  assert.equal(await segment.count(),0,'A lone start has no endpoint');

  // G03 starts at the same instant that G02 ends, with a different reading.
  await candidate('G02').check();
  assert.equal(await passage.getAttribute('data-event-id'),id);
  assert.equal(await seeds.count(),2);
  const child = chart.locator('.cp-mark[data-kind=seeding][data-event-id="'+id+'"]');
  assert.ok(await x(child) < await x(passage),'Elapsed days align starts at day zero');
  assert.equal(await segment.count(),1);
  assert.notEqual(await segment.evaluate(line=>getComputedStyle(line).strokeDasharray),'none');
  await passage.hover();
  const tooltip = await chart.getByRole('tooltip').innerText();
  assert.match(tooltip,/G02/);
  assert.match(tooltip,/\b80\b/);
  assert.match(tooltip,/cm²/);
  assert.match(tooltip,/2026-12-04 22:00/);
  assert.match(tooltip,/Day 2\.5\b/);
  await passage.click();
  const modal = page.locator('#shiny-modal');
  const edit = modal.getByRole('button',{name:'Edit record'});
  assert.equal(await edit.getAttribute('data-correct-id'),id);
  assert.match(await modal.innerText(),/Stored reading/);
  await modal.locator('.modal-footer').getByRole('button',{name:'Close'}).click();
  await modal.waitFor({state:'detached'});

  // The destination point has its own value but editing it must open G02's
  // passage. A correction to the count changes only the source endpoint.
  await child.click();
  await edit.waitFor();
  assert.match(await modal.innerText(),/G03/);
  assert.match(await modal.innerText(),/Passage from G02/);
  assert.match(await modal.innerText(),/2,200/);
  await edit.click();
  assert.equal(await modal.locator('#concentration').inputValue(),'2,200');
  await fill('concentration','3300');
  await click('save_record');
  await modal.getByText('Preview edit · G02',{exact:true}).waitFor();
  const measurement = modal.locator('.edit-change');
  assert.equal(await measurement.locator('.edit-before').innerText(),'2,200 live cells/mL');
  assert.equal(await measurement.locator('.edit-after').innerText(),'3,300 live cells/mL');
  assert.match(await modal.locator('.review-impact').innerText(),/666\.7 μL/);
  await screenshot('measurement-edit-preview');
  await click('commit');
  await modal.waitFor({state:'detached'});
  await chart.locator('[data-kind=passage][aria-label*="120 cells/cm²"]').waitFor();
  assert.match(await child.getAttribute('aria-label'),/40 cells\/cm²/);
  await fill('cell_format','scientific');
  assert.match(await passage.getAttribute('aria-label'),/1\.2E2 cells\/cm²/);
  await fill('cell_format','grouped');

  await button('Calendar').click();
  assert.equal(await x(child),await x(passage),'Calendar aligns readings from the same record');
  const opacity = compare.getByRole('combobox',{name:'Line opacity',exact:true});
  await opacity.selectOption({label:'50%'});
  assert.deepEqual(await seeds.evaluateAll(marks=>marks.map(m=>getComputedStyle(m).opacity)),['0.5','0.5']);
  assert.equal(await passage.evaluate(m=>getComputedStyle(m).opacity),'0.5');
  await button('Confluence').click();
  await observation.waitFor();
  assert.equal(await seeds.count(),0);
  assert.equal(await passage.count(),0);
  assert.ok(await candidate('G02').isChecked() && await candidate('G03').isChecked());
  assert.equal(await opacity.inputValue(),'0.5');
  assert.equal(await observation.evaluate(m=>getComputedStyle(m).opacity),'0.5');
  await button('Cell density').click();
  assert.equal(await button('Calendar').getAttribute('aria-pressed'),'true');
  assert.equal(await segment.evaluate(line=>getComputedStyle(line).opacity),'0.5');

  // Open the first destination's seed while looking at its sibling. Edit
  // the active tab and verify the sibling's seeding stays unchanged.
  await page.locator('#group_rail [data-rail-id]').filter({hasText:'G07'}).click();
  await compare.locator('#cm-name').filter({hasText:'G07'}).waitFor();
  await button('Cell density').click();
  await candidate('G03').check();
  const seed = label => chart.locator('[data-kind=seeding][aria-label^="'+label+' ·"]');
  await seed('G03').click();
  await edit.waitFor();
  assert.match(await modal.innerText(),/G03/);
  await edit.click();
  const active = modal.locator('.tab-pane.active .destination');
  assert.equal(await active.locator('[id$="_label"]').inputValue(),'G03');
  await active.locator('[id$="_cells"]').fill('2750');
  await click('save_record');
  await modal.getByText('Preview edit · G02',{exact:true}).waitFor();
  await click('commit');
  await modal.waitFor({state:'detached'});
  await chart.locator('[data-kind=seeding][aria-label^="G03 ·"][aria-label*="50 cells/cm²"]').waitFor();
  assert.match(await seed('G07').getAttribute('aria-label'),/20 cells\/cm²/);
  assert.equal(await compare.locator('#cm-name').innerText(),'G07');

  // Switching in the desktop list preserves the tab. The original group
  // keeps its comparison settings and selected series on return.
  for (const label of ['G03','G01']) {
    await page.locator('#group_rail [data-rail-id]').filter({hasText:label}).click();
    await compare.locator('#cm-name').filter({hasText:label}).waitFor();
    assert.equal(await page.locator('#group_header h2').innerText(),label);
    assert.ok(await page.locator('#previous_group').isHidden());
  }
  assert.equal(await button('Cell density').getAttribute('aria-pressed'),'true');
  assert.equal(await opacity.inputValue(),'0.5');
  assert.ok(await candidate('G02').isChecked() && await candidate('G03').isChecked());
  await page.setViewportSize({width:320,height:568});
  assert.ok(await page.locator('#group_rail').isHidden());
  await page.waitForFunction(()=>{
    const chart = document.querySelector('.cm-chart');
    return chart.querySelector('svg')?.width.baseVal.value === chart.clientWidth;
  });
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=320));
  await chart.scrollIntoViewIfNeeded();
  await screenshot('compare-density-phone');
}
