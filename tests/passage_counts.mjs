import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'passage-counts', async ({page, openGroup, click, fill, set, screenshot}) => {
  const review = page.locator('#record-review');
  const destination = review.locator('.review-outputs .review-card');
  const metric = name => destination.locator('dt:text-is("' + name + '") + dd').innerText();
  async function check(cells, density, missing) {
    await review.locator('#commit').waitFor();
    assert.equal(await metric('Split ratio'),'1:10');
    assert.ok(await destination.locator('.flow-details').isHidden());
    await destination.locator('summary').click();
    assert.equal(await metric('Live cells'), cells);
    assert.equal(await metric('Live cells/cm²'), density);
    await destination.locator('summary').click();
    const warnings = await review.locator('.record-warning').allInnerTexts();
    assert.deepEqual(warnings,missing ? ['To calculate live cells from the split ratio, enter ' + missing + '.'] : []);
  }
  async function back() {
    await review.getByRole('button',{name:'Back to edit'}).click();
    await review.waitFor({state:'detached'});
  }
  await openGroup('G01');
  await fill('cell_format','grouped');
  await click('action_passage');
  await set('#dest_1_label','Ratio result');
  await set('#dest_1_ratio','10');
  await set('#harvested','1');
  // An uncounted passage can still show the recorded volume per destination.
  await set('#volume_ml','5');
  await click('preview');
  await check('Unknown','Unknown','Counter reading, Concentration (cells/mL)');
  assert.equal(await metric('Volume to seed'),'500 μL / dish');
  await back();
  await set('#volume_ml','');
  await fill('count_mode','live');
  const desktop = page.viewportSize();
  const concentration = page.locator('#concentration');
  await page.setViewportSize({width:375,height:620});
  await concentration.fill('1.1M');
  await concentration.dispatchEvent('keydown',{key:'Enter',isComposing:true});
  assert.ok(await concentration.evaluate(el=>el===document.activeElement));
  // Reduce the available height while typing. Native focus must bring the
  // next field into view, including when the optional viability is skipped.
  await page.setViewportSize({width:375,height:335});
  for (const id of ['viability_pct','volume_ml']) {
    await page.keyboard.press('Enter');
    assert.ok(await page.locator('#'+id).evaluate(el=>{
      const field=el.getBoundingClientRect(), body=el.closest('.modal-body').getBoundingClientRect();
      return el===document.activeElement && field.top>=body.top && field.bottom<=body.bottom;
    }),id+' is focused and visible');
  }
  await page.keyboard.press('Enter');
  assert.equal(await page.locator('#volume_ml:focus').count(),0);
  assert.equal(await page.locator('.passage-sheet').getAttribute('data-stage'),'collection');
  await page.setViewportSize(desktop);
  await click('preview');
  await check('Unknown','Unknown','Cell suspension (mL, total)');
  await back();
  // Activate Preview while the last numeric input still has focus, before
  // either a change event or Shiny's delayed numeric update has fired.
  await page.locator('#volume_ml').evaluate(el => {
    el.focus();
    el.value='5';
    el.dispatchEvent(new Event('input',{bubbles:true}));
    document.getElementById('preview').click();
  });
  await check('550,000 / dish','10,000 / cm²');
  await screenshot('passage-counts-live');
  await back();
  await fill('count_mode','total');
  await click('preview');
  await check('Unknown','Unknown','Viability (%)');
  await back();
  await set('#viability_pct','80');
  await click('preview');
  await check('440,000 / dish','8,000 / cm²');
  await screenshot('passage-counts-total');
  await click('commit');
  await page.locator('.saved-notice [data-saved-view]').click();
  const entry = page.locator('#details [data-event-kind=passage]');
  await page.locator('#details').getByRole('heading',{name:'Ratio result',exact:true}).waitFor();
  await entry.locator('summary').first().click();
  assert.equal(await entry.locator('td[data-column="Live cells/cm²"]').innerText(),'8,000 / cm²');
  console.log('PASS: Split ratio counts and densities.');
});
