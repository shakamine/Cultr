import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'passage-counts', async ({page, click, fill, set, change, screenshot}) => {
  const review = page.locator('#record-review');
  const destination = review.locator('.review-section + .review-grid .review-card');
  const metric = name => destination.locator('dt:text-is("' + name + '") + dd').innerText();
  async function check(cells, density, missing) {
    await review.locator('#commit').waitFor();
    assert.equal(await metric('Live cells'), cells);
    assert.equal(await metric('Live cells/cm²'), density);
    const warnings = await review.locator('.record-warning').allInnerTexts();
    assert.deepEqual(warnings,missing ? ['To calculate live cells from the split ratio, enter ' + missing + '.'] : []);
  }
  async function back() {
    await review.getByRole('button',{name:'Back to edit'}).click();
    await review.waitFor({state:'detached'});
  }
  await page.locator('#details').getByRole('heading',{name:'G01',exact:true}).waitFor();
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
  await change('#concentration','1.1M');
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
