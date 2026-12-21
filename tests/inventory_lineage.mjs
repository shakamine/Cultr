import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'inventory-lineage', async ({page,click,change,tap,openGroup,screenshot}) => {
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
  assert.deepEqual(errors,[]);
  console.log('PASS: flat and grouped inventory, pooled origins, search, quick order, layout and browser preferences.');
});
