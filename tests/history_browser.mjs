// Run against the disposable database created by tests/test_m12_history.R.
import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'history', async ({page, tap, change, click, openGroup, screenshot}) => {
  await openGroup('Child');
  const panel = page.locator('#details .history-browser');
  await panel.waitFor().catch(async error => {
    console.error((await page.locator('body').innerText()).slice(-420));
    throw error;
  });
  const visible = panel.locator('.history-item:not([hidden])');
  assert.equal(await visible.count(), 54);
  assert.equal(await page.locator('#details .history-number').innerText(),'P?');
  assert.match(await page.locator('#details .history-parents').innerText(), /Parent\(s\):\s*Initial/);
  assert.equal((await panel.locator('.history-plan-toggle').innerText()).trim(),'Reuse in Plans');
  assert.equal(await panel.locator('[data-history-jump] svg').count(),2);
  assert.equal(await panel.getByRole('button',{name:'Void',exact:true}).count(),0);
  assert.equal(await panel.locator('.history-filters').isVisible(), false);
  await tap('#details .history-filter');
  await change('#details .history-filters select', 'note');
  await change('#details .history-filters input', 'MEMO');
  assert.equal(await visible.count(), 51);
  assert.equal(await panel.locator('.history-day:not([hidden])').count(), 1);
  await tap('#details .history-filter');
  assert.equal(await panel.locator('.history-clear').isVisible(), true);
  // A collapsed filter still applies to all matching rows, even below the fold.
  const list = panel.locator('.history-list');
  const scroll = await list.evaluate(el=>{el.scrollTop=120;return el.scrollTop;});
  await tap('#details .history-plan-toggle');
  await panel.getByRole('button',{name:'Select matches (51)'}).click();
  assert.equal(await panel.locator('.history-select:checked').count(),51);
  assert.equal(await panel.locator('.history-plan-target strong').innerText(),'Initial');
  await tap('#details .history-clear');
  await tap('#details .history-plan-close');
  assert.equal(await visible.count(),51);
  assert.equal(await list.evaluate(el=>el.scrollTop),scroll);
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
  await panel.locator('[data-history-jump]:visible').first().waitFor({state:'hidden'});
  await change('#details .history-filters select', 'feed');
  await change('#details .history-filters input', 'Attached note');
  assert.equal(await visible.count(), 0);
  await tap('#details .history-show-voided');
  assert.equal(await visible.count(), 1);
  assert.equal(await panel.locator('[data-history-jump]:visible').count(),0);
  await tap('#details .history-edited');
  assert.match(await panel.locator('.history-changes').innerText(), /Duplicate/);
  await tap('#details .history-clear');
  assert.equal(await visible.count(), 55);
  // Show voided can reveal a match without making it reusable.
  await change('#details .history-filters input','Entry');
  await tap('#details .history-plan-toggle');
  assert.equal(await visible.count(),55);
  await panel.getByRole('button',{name:'Select matches (54)'}).click();
  assert.equal(await panel.locator('.history-select:checked').count(),54);
  assert.equal(await panel.locator('.history-voided .history-select').count(),0);
  await tap('#details .history-plan-close');
  await tap('#details .history-clear');

  const modal = page.locator('#shiny-modal');
  const cancel = async () => {
    await click('edit_record');
    await tap('.modal-footer [data-dismiss=modal]');
    await modal.waitFor({state:'detached'});
  };
  const openVoid = modal.getByRole('button',{name:'Void',exact:true});
  const memo = panel.locator('.history-item').filter({hasText:'Memo 51'});
  const child = await panel.getAttribute('data-history-id');
  const parent = await page.locator('#details .history-parents [data-source-id]').getAttribute('data-source-id');
  await memo.locator('[data-correct-id]').click();
  await change('#note','Unsaved draft');
  assert.equal(await modal.locator('.record-form').getAttribute('data-group-id'),parent);
  await tap('.record-form .extra-fields summary');
  await change('#reason','Edit reason');
  await openVoid.click();
  const review = page.locator('#record-review');
  await review.waitFor();
  assert.equal(await modal.locator('.record-form').getAttribute('data-group-id'),parent);
  assert.equal(await review.locator('.help-open').getAttribute('data-help'),'void');
  assert.match(await review.innerText(),/Note · Initial[\s\S]*Memo 51/);
  assert.equal((await review.innerText()).match(/Memo 51/g).length,1);
  assert.doesNotMatch(await review.innerText(),/Unsaved draft/);
  assert.equal(await page.locator('#void_reason').inputValue(),'');
  await change('#void_reason','Void reason');
  await click('edit_record');
  await modal.locator('#pick_void:focus').waitFor();
  assert.equal(await page.locator('#note').inputValue(),'Unsaved draft');
  assert.equal(await page.locator('#reason').inputValue(),'Edit reason');
  await openVoid.click();
  await review.waitFor();
  await cancel();
  assert.equal(await memo.count(),1);
  assert.equal(await memo.locator('.history-edited').count(),0);

  const historyOf = id => page.locator('#details [data-history-id="'+id+'"]').waitFor();
  await tap('#details [data-source-id]');
  await historyOf(parent);
  await tap('#details .history-filter');
  await change('#details .history-filters input', 'Memo 51');
  assert.equal(await visible.count(), 1);
  await page.setViewportSize({width: 320,height: 618});
  await tap('#previous_group');
  await historyOf(child);
  assert.equal(await visible.count(), 55);
  assert.ok(await panel.evaluate(el => el.scrollWidth <= el.clientWidth + 1));
  await panel.locator('[data-event-kind=register_group] [data-correct-id]').click();
  await openVoid.waitFor();
  assert.ok(await openVoid.isDisabled());
  assert.ok(await openVoid.evaluate(el => el.getBoundingClientRect().right <
    document.querySelector('.modal-footer [data-dismiss=modal]').getBoundingClientRect().left));
  const tooltip = page.locator('#cultr_tooltip');
  await openVoid.hover();
  await tooltip.waitFor();
  assert.match(await tooltip.innerText(),/Initial is needed by Note .* and \d+ more/);
  assert.ok(await tooltip.evaluate(el=>el.getBoundingClientRect().bottom <= innerHeight));
  await page.mouse.move(0,0);
  await modal.getByRole('button',{name:'Cancel'}).press('Shift+Tab');
  await tooltip.waitFor();
  assert.equal(await openVoid.getAttribute('aria-describedby'),'cultr_tooltip');
  await openVoid.press('Enter');
  const blocked = modal.locator('#void_blocked');
  assert.equal(await blocked.innerText(),await openVoid.getAttribute('aria-description'));
  assert.equal(await openVoid.getAttribute('aria-expanded'),'true');
  assert.ok(await blocked.evaluate(el=>el.scrollWidth<=el.clientWidth+1 && el.getBoundingClientRect().bottom<=innerHeight));
  // A tap still reaches the aria-disabled button, which has no Shiny action.
  await openVoid.click({force:true});
  assert.equal(await blocked.isVisible(),false);
  await openVoid.click({force:true});
  assert.equal(await blocked.isVisible(),true);
  assert.equal(await review.count(),0);
  await tap('#start_unknown');
  await change('#performed_day input','2026-12-02');
  const note = 'Worksheet\n' + 'AB1234'.repeat(10);
  await change('#note',note);
  await click('save_record');
  await review.waitFor();
  const rows = review.locator('.edit-change');
  assert.equal(await rows.count(),2);
  const start = rows.filter({hasText:'Culture start'});
  assert.equal(await start.locator('.edit-after').innerText(),'2026-12-02');
  const added = rows.filter({hasText:'Note'});
  assert.equal(await added.locator('.edit-before').innerText(),'(empty)');
  assert.equal(await added.locator('.edit-after').innerText(),note);
  assert.ok(await review.locator('.modal-body, .edit-diff').evaluateAll(elements =>
    elements.every(el => el.scrollWidth <= el.clientWidth + 1 && el.getBoundingClientRect().right <= innerWidth + 1)));
  assert.deepEqual(await review.locator('.review-impact td').allTextContents(),
    ['Child','Culture start','Unknown','2026-12-02']);
  await screenshot('phone-edit-preview');
  await cancel();
  await tap('#details [data-event-kind=split_group] [data-correct-id]');
  await openVoid.click();
  await review.waitFor();
  assert.equal(await modal.locator('.record-form').getAttribute('data-group-id'),parent);
  assert.match(await review.locator('.review-card').innerText(),/Initial → Child × 1/);
  assert.match(await review.innerText(),/Group removed/);
  await cancel();
  await tap('#details [data-source-id]');
  await historyOf(parent);
  assert.equal(await visible.count(),1);
  await memo.locator('[data-correct-id]').click();
  await openVoid.click();
  await review.waitFor();
  assert.match(await review.innerText(),/Memo 51/);
  await change('#void_editor','Reviewer');
  await change('#void_reason','Mistake');
  await click('confirm_void');
  await modal.waitFor({state:'detached'});
  await tap('#previous_group');
  await historyOf(child);
  await memo.locator('.history-edited').click();
  assert.match(await memo.locator('.history-changes').innerText(),/Voided by Reviewer[\s\S]*Mistake/);

  await tap('#back_to_cultures');
  await tap('#inventory_more');
  await change('#search','Vessel review');
  await openGroup('Vessel review');
  await panel.locator('.history-headline').filter({hasText:'4 × T25'}).waitFor();
  await panel.locator('.history-show-voided').check();
  const end = panel.locator('.history-voided[data-event-kind=end]');
  await end.locator('summary').click();
  assert.match(await end.locator('.history-headline').innerText(),/1 dish ended/);
  assert.match(await end.locator('.history-meta').innerText(),/Scope \/ quantity\s*1 dish/);
  const freeze = panel.locator('.history-voided[data-event-kind=freeze]');
  await freeze.locator('summary').click();
  assert.match(await freeze.locator('.history-body').innerText(),/2 dishes harvested for freezing/);
  await tap('#back_to_cultures');
  await change('#inventory','ended');
  await tap('.history-archive > summary');
  await tap('.history-archive .history-edited');
  assert.match(await page.locator('.history-archive .history-changes').innerText(), /Entered by mistake/);
  console.log('PASS: History filters, order, jumps, source History, edit and void, archive and small viewport.');
});
