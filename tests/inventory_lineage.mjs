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
  await screenshot('overview-grouped');
  const layout = mode=>tap('#culture_view [data-view='+mode+']');
  const compact = table.locator('.compact-grid');
  await layout('compact');
  await compact.waitFor();
  await ordered(grouped);
  const tops = await compact.locator('section').evaluateAll(nodes=>nodes.map(n=>n.offsetTop));
  assert.equal(tops[0],tops[1]);
  await screenshot('overview-compact');
  await toggle.click();
  await ordered(flat);
  assert.ok(await page.isHidden('[data-view=compact]'));
  assert.equal(await page.getAttribute('#culture_view [aria-pressed=true]','data-view'),'grid');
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
  await table.locator('.culture-card').filter({hasText:'G03'}).locator('[data-quick-action=observe]').click();
  await page.locator('.quick-nav strong').filter({hasText:'G03'}).waitFor();
  await click('quick_next');
  await page.locator('.quick-nav strong').filter({hasText:'G07'}).waitFor();
  await click('quick_cancel');
  await page.locator('#shiny-modal').waitFor({state:'detached'});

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
      Array.from(document.querySelectorAll('.inventory-filters,#current_table,.culture-card'))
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
  await change('#edit_group_label','Corrected');
  await click('save_record');
  await click('commit');
  await page.locator('#details h2').filter({hasText:'Corrected'}).waitFor();
  await click('back_to_cultures');
  await origin('Corrected').waitFor();
  assert.match(await page.locator('#clear_origin').innerText(),/Corrected/);
  await ordered(['Corrected','G08','G06']);
  await click('clear_origin');
  await sections.last().waitFor();
  await toggle.click();
  await page.reload();
  await table.locator('.culture-card').first().waitFor();
  assert.ok(!await page.isChecked('#group_by_lineage'));
  assert.equal(await sections.count(),0);
  // Both sources remain in the inventory after a partial pooled Passage.
  await table.locator('.culture-card').filter({has:page.getByRole('button',{name:'Corrected',exact:true})})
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
    ['Corrected','G05','Pooled']);
  const marked=table.locator('[data-cue=saved]');
  assert.deepEqual(await marked.first().evaluate(el=>[
    getComputedStyle(el).animationDuration,
    getComputedStyle(el.querySelector('.card-passage'),'::before').animationDuration
  ]),['1.5s','1.5s']);
  await marked.first().waitFor({state:'detached'});
  assert.deepEqual(errors,[]);
  console.log('PASS: flat and grouped inventory, pooled origins, search, quick order, layout and browser preferences.');
});
