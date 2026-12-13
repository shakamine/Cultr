import assert from 'node:assert/strict';

export async function exerciseCompare({page, click, fill, save, tap, screenshot}) {
  // G02 shares the original reading with G01. Editing it must target its owner.
  await click('action_split_group');
  await fill('dest_1_label','G02');
  await save();
  await page.locator('#details h2').filter({hasText:/^G02$/}).waitFor();
  const open = () => tap('#details .history-head [data-compare-id]');
  await open();
  const compare = page.locator('#compare_page');
  const candidate = compare.getByRole('checkbox',{name:'Compare G01'});
  const pin = compare.getByRole('button',{name:'Highlight G01'});
  const point = percent => compare.getByRole('button',{name:new RegExp('G01 · '+percent+'%.*Shared by')});
  await candidate.check();
  assert.equal(await compare.locator('#cm-name').innerText(),'G02');
  const id = await point(60).getAttribute('data-event-id');

  // Hiding a selected row must leave its curve and selection intact.
  const search = compare.getByRole('searchbox');
  const filters = compare.getByRole('button',{name:'Filters',exact:true});
  await search.fill('missing');
  await compare.locator('.cm-empty').waitFor();
  assert.equal(await candidate.count(),0);
  assert.ok(await pin.isVisible());
  await search.clear();
  await filters.click();
  await compare.getByLabel('Status',{exact:true}).selectOption('ended');
  await compare.locator('.cm-empty').waitFor();
  await compare.locator('.cm-settings').getByRole('button',{name:'Clear filters'}).click();
  assert.ok(await candidate.isChecked());
  await filters.click();

  await page.setViewportSize({width:320,height:568});
  await page.waitForFunction(() => {
    const chart = document.querySelector('.cm-chart');
    return chart.querySelector('svg')?.width.baseVal.value === chart.clientWidth;
  });
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= 320));
  if (process.env.CULTR_SCREENSHOTS) await page.locator('.shiny-notification').first().waitFor({state:'hidden'});
  await screenshot('compare-phone');
  const plotY = percent => point(percent).evaluate(mark => mark.getCTM().f);
  const before = await plotY(60);
  await point(60).click();
  const edit = page.locator('#shiny-modal').getByRole('button',{name:'Edit record'});
  assert.equal(await edit.getAttribute('data-correct-id'),id);
  await edit.click();
  await page.locator('#shiny-modal .modal-title').filter({hasText:'Edit record · G01'}).waitFor();
  await page.locator('#field').selectOption('confluence_pct');
  assert.equal(await page.locator('#field option[value="passage"]').count(),0);
  await page.locator('#replacement_pct').press('ArrowRight');
  await fill('reason','Compare correction');
  await save();
  assert.equal(await point(65).getAttribute('data-event-id'),id);
  assert.ok(await plotY(65) < before, 'The corrected point moves up on the chart');
  assert.equal(await point(60).count(),0);

  await click('compare_history');
  await page.locator('#details .history-item').filter({hasText:'Earlier · G01'})
    .filter({hasText:'65% confluence'}).waitFor();
  await open();
  await point(65).waitFor();
  assert.equal(await compare.locator('#cm-name').innerText(),'G02');
  assert.ok(await candidate.isChecked());
}
