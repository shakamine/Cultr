import assert from 'node:assert/strict';

export async function exerciseInputValidation({page, click, tap, fill, save, screenshot, openGroup}) {
  const date = page.locator('#performed_day input');
  const note = page.locator('#note');
  const notes = page.locator('#details [data-event-kind=note]');
  const observation = page.locator('#details [data-event-kind=observe]');
  const modal = page.locator('#shiny-modal');

  async function reject(action, field) {
    await click(action);
    await field.and(page.locator(':focus:invalid')).waitFor();
    assert.ok(await modal.locator('.record-form').isVisible());
    assert.equal(await page.locator('#record-review').count(), 0);
  }

  async function clearDate(action) {
    await date.clear();
    await date.press('Tab');
    await reject(action, date);
    assert.equal(await date.inputValue(), '');
  }

  await openGroup('G01');
  await click('action_note');
  await note.fill('Date validation');
  for (const raw of ['2026-11-31', '2026-12-', 'badDate']) {
    await date.selectText();
    await date.pressSequentially(raw);
    await date.press('Tab');
    await reject('save_record', date);
    assert.equal(await date.inputValue(), raw);
  }
  await clearDate('save_record');
  assert.equal(await note.inputValue(), 'Date validation');
  assert.equal(await notes.count(), 0);

  // Like autofill, fill() changes the text without firing a keyup.
  await date.fill('2026-12-09');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await notes.filter({hasText:'Date validation'}).waitFor();
  assert.equal(await notes.locator('.history-time').getAttribute('datetime'), '2026-12-09');

  await click('action_freeze');
  await clearDate('preview');
  await date.pressSequentially('2026-12-09');
  await click('preview');
  await page.locator('#record-review').filter({hasText:'2026-12-09'}).waitFor();
  await click('edit_record');
  await tap('.modal-footer [data-dismiss=modal]');
  await modal.waitFor({state:'detached'});

  await observation.locator('[data-correct-id]').click();
  const clock = page.locator('#performed_clock');
  assert.equal(await clock.inputValue(),'10:00');
  assert.ok(await clock.isVisible());
  const more = '.extra-fields:has(#edit_sampled_quantity) > summary';
  await tap(more);
  const sampled = page.locator('#edit_sampled_quantity');
  assert.equal(await sampled.inputValue(), '1');
  await sampled.selectText();
  await sampled.pressSequentially('2e');
  await note.fill('Updated estimate');
  assert.ok(await sampled.evaluate(el => el.validity.badInput));
  await tap(more);
  assert.ok(await sampled.isHidden());
  await reject('save_record', sampled);
  assert.equal(await note.inputValue(), 'Updated estimate');
  assert.equal(await observation.locator('.history-note').innerText(), 'Visual estimate');
  assert.equal(await observation.locator('.history-change').count(), 0);

  // Chrome exposes both an unfinished exponent and an empty number as value="".
  await sampled.selectText();
  await sampled.press('Backspace');
  assert.ok(await sampled.evaluate(el => el.validity.valid && el.value === ''));
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await observation.locator('.history-note').filter({hasText:'Updated estimate'}).waitFor();
  const changes = observation.locator('.history-change');
  assert.equal(await changes.count(), 1);
  assert.match(await changes.textContent(), /Sampled quantity\s*1\s*→\s*\(empty\)/);

  // Date precision and manual values survive switching controls and editing.
  await click('observe');
  const pct = modal.locator('.confluence-number');
  await pct.waitFor();
  const readingStyle = prop => modal.locator('.confluence-slider').evaluate((el,key)=>getComputedStyle(el)[key],prop);
  const unsetAccent = await readingStyle('accentColor');
  assert.equal(await modal.locator('select#performed_mode').count(),0);
  assert.ok(await clock.isHidden());
  await screenshot('observe-date');
  await page.setViewportSize({width:320,height:680});
  await screenshot('observe-date-small');
  await page.setViewportSize({width:1280,height:720});
  await date.fill('2026-12-08');
  await date.blur();
  await tap('.optional-time summary');
  await clock.fill('937');
  await pct.click();
  assert.equal(await pct.inputValue(),'');
  const background = () => modal.locator('.confluence-value').evaluate(el=>getComputedStyle(el).backgroundColor);
  const unsetBackground = await background();
  assert.ok(await page.locator('#save_record').isDisabled());
  await pct.fill('101');
  await reject('save_record',pct);
  await pct.fill('62.5');
  assert.notEqual(await background(),unsetBackground);
  await screenshot('observe-number');
  await page.setViewportSize({width:320,height:680});
  await screenshot('observe-number-small');
  assert.ok(await modal.locator('.modal-body').evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await page.setViewportSize({width:1280,height:720});
  await pct.blur();
  assert.equal(await modal.locator('#confluence_pct').getAttribute('data-chosen'),'62.5');
  const selectedAccent = await readingStyle('accentColor');
  assert.notEqual(selectedAccent,unsetAccent);
  assert.equal(await pct.inputValue(),'62.5');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  const added = observation.filter({hasText:'62.5% confluence'});
  await added.locator('.history-time').filter({hasText:'2026-12-08 09:37'}).waitFor();
  await added.locator('[data-correct-id]').click();
  assert.equal(await readingStyle('accentColor'),selectedAccent);
  assert.equal(await pct.inputValue(),'62.5');
  await pct.click();
  await page.keyboard.type('0');
  assert.equal(await pct.inputValue(),'0');
  await tap('.optional-time summary');
  assert.ok(await clock.isHidden());
  await click('save_record');
  await modal.waitFor({state:'detached'});
  const corrected = observation.filter({has:page.locator('.history-time[datetime="2026-12-08"]')});
  await corrected.locator('.history-headline').filter({hasText:/^0% confluence/}).waitFor();

  // Follow a full-label search through a rename.
  await click('back_to_cultures');
  const search = page.locator('#search');
  await search.fill('g01');
  await search.blur();
  await openGroup('G01');
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  await fill('edit_group_label', 'Renamed');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  const heading = page.locator('#details h2');
  await heading.filter({hasText:/^Renamed$/}).waitFor();
  assert.equal(await search.inputValue(), 'Renamed');

  // Changing inventory must keep the new ID, even when an earlier match
  // for the same substring sorts ahead of it.
  await click('back_to_cultures');
  await page.locator('#inventory').selectOption('ended');
  await page.locator('#inventory_title').filter({hasText:'Ended'}).waitFor();
  await click('new_group');
  await fill('label', 'name');
  await fill('quantity', '2');
  await tap('#start_unknown');
  await date.fill('2026-12-01');
  await date.blur();
  await tap('#performed_mode summary');
  await clock.fill('0937');
  await clock.blur();
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await heading.filter({hasText:/^name$/}).waitFor();
  await page.waitForFunction(() => document.querySelectorAll('#group_rail [data-rail-id]').length === 2);
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  await clock.waitFor();
  assert.equal(await date.inputValue(),'2026-12-01');
  assert.equal(await clock.inputValue(),'09:37');
  await modal.getByRole('button',{name:'Cancel'}).click();
  await modal.waitFor({state:'detached'});
  await click('action_note');
  assert.match(await modal.locator('.modal-title').innerText(), /\bname\b/);
  await modal.getByRole('button',{name:'Cancel'}).click();
  await modal.waitFor({state:'detached'});

  // Correcting a partial End keeps the ended group's history open but
  // clears the filter, even if another group matches the same text.
  await click('action_end');
  await fill('quantity','1');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await tap('#details [data-event-kind=end] [data-correct-id]');
  assert.equal(await search.inputValue(),'name');
  await fill('edit_quantity','2');
  await save();
  await page.locator('#group_header .card-passage').filter({hasText:'Ended'}).waitFor();
  assert.equal(await heading.innerText(),'name');
  await click('back_to_cultures');
  const renamed = page.locator('#current_table [data-culture-id]').filter({hasText:/^Renamed$/});
  await renamed.waitFor();
  await page.waitForFunction(() => document.querySelector('#search').value === '');

  // An accidental registration should not leave the dashboard filtered to a missing group.
  await click('new_group');
  await fill('label','Accidental');
  await fill('quantity','1');
  // An unknown start ignores the inactive calendar, even after an invalid date.
  await tap('#start_unknown');
  await date.fill('2026-11-31');
  await date.press('Tab');
  await reject('save_record',date);
  await tap('#start_unknown');
  await date.waitFor({state:'hidden'});
  await click('save_record');
  await heading.filter({hasText:/^Accidental$/}).waitFor();
  assert.equal(await search.inputValue(),'Accidental');
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  assert.ok(await modal.locator('#start_unknown').isChecked());
  await click('pick_void');
  await click('confirm_void');
  await modal.waitFor({state:'detached'});
  await renamed.waitFor();
  assert.ok(await page.locator('#group_page').isHidden());
  assert.equal(await search.inputValue(),'');
}
