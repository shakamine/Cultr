import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'inventory-lineage', async ({page,click,change,tap,fill,save,openGroup,screenshot}) => {
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  const table = page.locator('#current_table');
  const toggle = page.locator('.lineage-toggle');
  const sections = table.locator('.inventory-lineage');
  const labels = '[data-culture-id]';
  const ordered = async expected => {
    await page.waitForFunction(order=>Array.from(document.querySelectorAll('#current_table [data-culture-id]'),
      node=>node.textContent).join()===order.join(),expected);
    assert.equal(await table.locator(labels).count(),new Set(expected).size);
  };
  const flat = ['G01','G02','G03','G04','G05','G06','G07','G08'];
  const grouped = ['G01','G02','G03','G07','G04','G08','G05','G06'];
  const origin = name=>sections.locator('button').filter({hasText:name}).first();
  await table.locator('.culture-card').first().waitFor();
  assert.ok(await page.isChecked('#group_by_lineage'));
  await change('#culture_sort','label_asc');
  await ordered(grouped);
  assert.equal(await sections.count(),5);
  assert.equal(await sections.last().locator('button').count(),2);
  assert.equal(await table.locator('.culture-card [data-inventory-origin]').count(),0);
  // The header spans its cards, even for a lineage with only one group.
  const headerWidths = () => sections.evaluateAll(nodes=>nodes.map(n=>n.offsetWidth));
  const widths = await headerWidths();
  assert.equal(widths[0],await table.locator('.culture-card').first().evaluate(n=>n.offsetWidth));
  assert.ok(widths[1]>widths[0]);
  assert.equal(await sections.evaluateAll(nodes=>new Set(nodes.map(n=>n.offsetTop)).size),5);
  await screenshot('overview-grouped');
  const layout = mode=>tap('#culture_view [data-view='+mode+']');
  const compact = table.locator('.compact-grid');
  await layout('compact');
  await compact.waitFor();
  await ordered(grouped);
  assert.deepEqual(await headerWidths(),widths);
  const tops = await compact.locator('section').evaluateAll(nodes=>nodes.map(n=>n.offsetTop));
  assert.equal(tops[0],tops[1]);
  await screenshot('overview-compact');
  await toggle.click();
  await ordered(flat);
  assert.ok(await page.isHidden('[data-view=compact]'));
  assert.equal(await page.getAttribute('#culture_view [aria-pressed=true]','data-view'),'grid');
  // A flat inventory can interleave branches. Start on the chosen group even
  // when its tab moves, then advance in the order shown by the lineage bars.
  const tabs=page.locator('.quick-tabs');
  const bars=tabs.locator('.quick-lineage-bar');
  const closeBatch=async()=>{
    await click('quick_cancel');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  };
  const quick=async(label,kind)=>{
    await table.locator('.culture-card').filter({hasText:label}).locator('[data-quick-action='+kind+']').click();
    await tabs.locator('[aria-current=true]').filter({hasText:label}).waitFor();
  };
  await page.setViewportSize({width:320,height:740});
  await quick('G07','observe');
  assert.deepEqual((await bars.allTextContents()).map(s=>s.trim()),['G01','G02','G04','G05','G04 + G05']);
  assert.deepEqual(await tabs.locator('button b').allTextContents(),grouped);
  assert.ok(await tabs.evaluate(el=>{
    const current=el.querySelector('[aria-current=true]').getBoundingClientRect();
    const strip=el.getBoundingClientRect();
    return current.left>=strip.left-1 && current.right<=strip.right+1 && el.scrollWidth>el.clientWidth;
  }));
  await screenshot('batch-lineage-phone');
  await click('quick_next');
  assert.equal(await page.locator('.quick-nav strong').innerText(),'G04');
  await click('quick_prev');
  assert.equal(await page.locator('.quick-nav strong').innerText(),'G07');
  await closeBatch();
  await page.setViewportSize({width:1280,height:850});
  await toggle.click();
  await compact.waitFor();
  await page.reload();
  await compact.waitFor();
  await change('#culture_sort','label_asc');
  await ordered(grouped);
  for (const width of [320,375,760,1280]) {
    await page.setViewportSize({width,height:750});
    assert.ok(await compact.evaluate(el=>[el,...el.querySelectorAll('section,.culture-card')]
      .every(n=>n.scrollWidth<=n.clientWidth+1)), 'compact fits '+width);
    if(width===375) await screenshot('compact-phone');
  }
  await origin('G05').click();
  await ordered(['G05','G06']);
  await click('clear_origin');
  await ordered(grouped);
  await quick('G03','observe');
  assert.ok(await bars.evaluateAll(nodes=>nodes.every(bar=>{
    const buttons=bar.parentElement.querySelectorAll('button');
    const rect=bar.getBoundingClientRect();
    return Math.abs(rect.left-buttons[0].getBoundingClientRect().left)<=1 &&
      Math.abs(rect.right-buttons[buttons.length-1].getBoundingClientRect().right)<=1;
  })));
  await screenshot('batch-lineage');
  await click('quick_next');
  await page.locator('.quick-nav strong').filter({hasText:'G07'}).waitFor();
  await closeBatch();

  await tap('#culture_view [data-view=list]');
  await table.locator('tbody .inventory-lineage').first().waitFor();
  await ordered(grouped);
  assert.equal(await table.locator('thead').count(),1);
  await screenshot('overview-list');
  await layout('compact');
  await compact.waitFor();
  await ordered(grouped);
  await layout('list');
  await table.locator('tbody .inventory-lineage').first().waitFor();
  for (const [name,expected] of [['G04',['G04','G08','G06']],['G05',['G05','G06']]]) {
    await origin(name).click();
    await ordered(expected);
    await click('clear_origin');
    await ordered(grouped);
    await change('#search',name);
    await ordered(expected);
    await click('clear-search');
    await ordered(grouped);
  }
  await openGroup('G06');
  assert.deepEqual(await page.locator('#group_rail [data-rail-id] strong').allTextContents(),grouped);
  await click('back_to_cultures');
  await table.locator('.chosen').scrollIntoViewIfNeeded();
  await layout('compact');
  await compact.locator('.chosen[data-cue=target]').waitFor();
  await table.evaluate(el=>el.scrollTop=0);
  await page.setViewportSize({width:760,height:550});
  await layout('list');
  await table.locator('tbody .chosen').waitFor();
  assert.equal(await table.evaluate(el=>el.scrollTop),0);
  assert.equal(await table.locator('[data-cue]').count(),0);
  await page.setViewportSize({width:1280,height:850});
  await change('#search','G0');
  await toggle.click();
  await ordered(flat);
  assert.equal(await sections.count(),0);
  assert.equal(await page.inputValue('#search'),'G0');
  assert.equal(await page.inputValue('#culture_sort'),'label_asc');
  await toggle.click();
  await ordered(grouped);
  await page.reload();
  await table.locator('tbody .inventory-lineage').first().waitFor();
  assert.ok(await page.isChecked('#group_by_lineage'));
  await page.setViewportSize({width:375,height:720});
  await sections.last().locator('button').filter({hasText:'G04'}).click();
  await ordered(['G04','G08','G06']);
  assert.equal(await table.evaluate(el=>el.scrollTop),0);
  assert.ok(await table.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await table.locator('[data-culture-id]').last().scrollIntoViewIfNeeded();
  await screenshot('overview-pooled');
  await click('inventory_more');
  await change('#search','missing');
  await table.getByText(/No matches in this lineage/).waitFor();
  await click('clear-search');
  await ordered(['G04','G08','G06']);
  await change('#search','missing');
  await table.getByText(/No matches in this lineage/).waitFor();
  await click('inventory_more');
  await click('clear_inventory');
  await ordered(grouped);
  assert.equal(await page.inputValue('#search'),'');
  assert.equal(await page.locator('#clear_origin').count(),0);
  await tap('#culture_view [data-view=grid]');
  await table.locator('.culture-card').first().waitFor();
  for (const width of [1024,760,390,320]) {
    await page.setViewportSize({width,height:750});
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth &&
      Array.from(document.querySelectorAll('.inventory-filters,#current_table,.culture-card,.inventory-lineage'))
        .every(el=>el.scrollWidth<=el.clientWidth+1)), 'fits '+width);
    if (width===390 || width===320) await screenshot('overview-'+width);
  }
  for (const value of ['ended','frozen']) {
    await page.selectOption('#inventory',value);
    await toggle.waitFor({state:'hidden'});
    await sections.first().waitFor({state:'detached'});
  }
  await page.selectOption('#inventory','active');
  await sections.first().waitFor();
  // Correcting an origin must refresh both the section and the clear button
  // without dropping the pooled descendant from the selected lineage.
  await page.setViewportSize({width:1280,height:850});
  await origin('G04').click();
  await ordered(['G04','G08','G06']);
  await openGroup('G04');
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  const corrected='Corrected origin with a long name';
  await change('#edit_group_label',corrected);
  await click('save_record');
  await click('commit');
  await page.locator('#details h2').filter({hasText:'Corrected'}).waitFor();
  await click('back_to_cultures');
  await origin('Corrected').waitFor();
  assert.match(await page.locator('#clear_origin').innerText(),/Corrected/);
  await ordered([corrected,'G08','G06']);
  await page.setViewportSize({width:320,height:740});
  await quick('G08','feed');
  assert.equal(await bars.first().getAttribute('title'),corrected);
  for (const text of [bars.first().locator('b'),tabs.locator('button b').first()])
    assert.ok(await text.evaluate(el=>el.scrollWidth>el.clientWidth &&
      getComputedStyle(el).textOverflow==='ellipsis' && getComputedStyle(el).whiteSpace==='nowrap'));
  await screenshot('batch-lineage-long');
  await closeBatch();
  await page.setViewportSize({width:1280,height:850});
  await click('clear_origin');
  await sections.last().waitFor();
  await toggle.click();
  await page.reload();
  await table.locator('.culture-card').first().waitFor();
  assert.ok(!await page.isChecked('#group_by_lineage'));
  assert.equal(await sections.count(),0);
  // Both sources remain in the inventory after a partial pooled Passage.
  await table.locator('.culture-card').filter({has:page.getByRole('button',{name:corrected,exact:true})})
    .locator('[data-quick-action=passage]').click();
  await fill('dest_1_label','Pooled');
  await fill('dest_1_ratio','4');
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await page.locator('#extra_parents').evaluate(select=>{
    const picker=select.selectize;
    picker.addItem(Object.values(picker.options).find(o=>o.label==='G05').value);
  });
  await change('#pool_counts input','1');
  await save();
  await page.locator('.saved-notice').waitFor();
  assert.deepEqual((await table.locator('[data-cue=saved] '+labels).allTextContents()).sort(),
    [corrected,'G05','Pooled']);
  const marked=table.locator('[data-cue=saved]');
  assert.deepEqual(await marked.first().evaluate(el=>[
    getComputedStyle(el).animationDuration,
    getComputedStyle(el.querySelector('.card-passage'),'::before').animationDuration
  ]),['1.5s','1.5s']);
  await marked.first().waitFor({state:'detached'});

  // Scheduled batches follow the list, even when the same lineage recurs.
  await click('plans_count');
  const earlier=page.locator('.pv-earlier .pv-today-start');
  assert.match(await earlier.innerText(),/G02 09:00 · G01 10:00 · G03 11:00/);
  await earlier.locator('[data-plan-observations]').click();
  await tabs.waitFor();
  assert.deepEqual(await tabs.locator('button b').allTextContents(),['G02','G01','G03']);
  assert.deepEqual((await bars.allTextContents()).map(s=>s.trim()),['G02','G01','G02']);
  await page.locator('.confluence-number').press('Enter');
  assert.equal(await page.locator('.quick-nav strong').innerText(),'G01');
  await click('quick_next');
  assert.equal(await page.locator('.quick-nav strong').innerText(),'G03');
  await closeBatch();
  assert.deepEqual(errors,[]);
  console.log('PASS: flat and grouped inventory, pooled origins, search, quick order, layout and browser preferences.');
});
