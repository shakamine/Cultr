// Run against the disposable database created by tests/test_m12_history.R.
import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'history', async ({page, tap, change}) => {
  const panel = page.locator('#details .history-browser');
  await panel.waitFor().catch(async error => {
    console.error((await page.locator('body').innerText()).slice(-420));
    throw error;
  });
  const visible = panel.locator('.history-item:not([hidden])');
  assert.equal(await visible.count(), 54);
  assert.equal(await panel.locator('.history-filters').isVisible(), false);
  await tap('#details .history-filter');
  await change('#details .history-filters select', 'note');
  await change('#details .history-filters input', 'MEMO');
  assert.equal(await visible.count(), 51);
  assert.equal(await panel.locator('.history-day:not([hidden])').count(), 1);
  await tap('#details .history-filter');
  assert.equal(await panel.locator('.history-clear').isVisible(), true);
  for (const order of ['asc','desc']) {
    if (order === 'desc') {
      await tap('#details [data-history-order]');
      await page.locator('#details .history-browser[data-order=desc]').waitFor();
    }
    for (const [action,n] of [['latest',51],['oldest',1]]) {
      await tap('#details [data-history-jump='+action+']');
      assert.match(await panel.locator('summary:focus .history-headline').innerText(), new RegExp('Memo '+n+'$'));
    }
  }
  await tap('#details .history-filter');
  await change('#details .history-filters input', 'no match');
  assert.equal(await visible.count(), 0);
  assert.equal(await panel.locator('.history-empty').isVisible(), true);
  assert.equal(await panel.locator('[data-history-jump]:disabled').count(), 2);
  await change('#details .history-filters select', 'feed');
  await change('#details .history-filters input', 'Attached note');
  assert.equal(await visible.count(), 0);
  await tap('#details .history-show-voided');
  assert.equal(await visible.count(), 1);
  await tap('#details .history-edited');
  assert.match(await panel.locator('.history-changes').innerText(), /Duplicate/);
  await tap('#details .history-clear');
  assert.equal(await visible.count(), 55);
  await tap('#details [data-source-id]');
  await tap('#source_records .history-filter');
  await change('#source_records .history-filters input', 'Memo 51');
  assert.equal(await page.locator('#source_records .history-item:not([hidden])').count(), 1);
  await page.setViewportSize({width: 320,height: 618});
  await tap('#source_back');
  assert.equal(await visible.count(), 55);
  assert.ok(await panel.evaluate(el => el.scrollWidth <= el.clientWidth + 1));
  await change('#inventory','ended');
  await tap('.history-archive > summary');
  await tap('.history-archive .history-edited');
  assert.match(await page.locator('.history-archive .history-changes').innerText(), /Entered by mistake/);
  console.log('PASS: History filters, order, jumps, source History, archive and small viewport.');
});
