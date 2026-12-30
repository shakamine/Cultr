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
  const percent = modal.locator('.confluence-number');
  assert.equal(await percent.inputValue(),'60');
  await percent.selectText();
  await percent.pressSequentially('2e');
  await note.fill('Updated estimate');
  assert.ok(await percent.evaluate(el => el.validity.badInput));
  await reject('save_record',percent);
  assert.equal(await note.inputValue(), 'Updated estimate');
  assert.equal(await observation.locator('.history-note').innerText(), 'Visual estimate');
  assert.equal(await observation.locator('.history-change').count(), 0);
  await percent.fill('60');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await observation.locator('.history-note').filter({hasText:'Updated estimate'}).waitFor();
  const changes = observation.locator('.history-change');
  assert.equal(await changes.count(), 1);
  assert.match(await changes.textContent(), /Visual estimate\s*→\s*Updated estimate/);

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
  // The unset thumb is already at 50, so a tap may not change the native range.
  const slider = modal.locator('#confluence_pct');
  await modal.locator('label[for=confluence_pct]').tap();
  assert.equal(await pct.inputValue(),'');
  await slider.tap();
  assert.equal(await pct.inputValue(),'50');
  assert.ok(await page.locator('#save_record').isEnabled());
  // The thumb is still at 50 after typing 52. Only a direct tap selects 50.
  await pct.fill('52');
  await modal.locator('label[for=confluence_pct]').tap();
  assert.equal(await pct.inputValue(),'52');
  await slider.tap();
  assert.equal(await pct.inputValue(),'50');
  assert.equal(await slider.getAttribute('data-chosen'),'50');
  await modal.locator('.confluence-clear').tap();
  assert.equal(await pct.inputValue(),'');
  assert.ok(await page.locator('#save_record').isDisabled());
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
  // A range clamps to its endpoints before the number field is corrected.
  const track = await slider.boundingBox();
  await slider.click({position:{x:track.width-7,y:track.height/2}});
  assert.equal(await pct.inputValue(),'100');
  assert.equal(await slider.getAttribute('data-chosen'),'100');
  await pct.fill('-1');
  await slider.tap({position:{x:7,y:track.height/2}});
  assert.equal(await pct.inputValue(),'0');
  assert.equal(await slider.getAttribute('data-chosen'),'0');
  // Click directly from the focused number field without dismissing it first.
  await pct.fill('52.2');
  await slider.click();
  assert.equal(await pct.inputValue(),'50');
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
  assert.equal(await modal.locator('.optional-time').evaluate(el=>el.open),false);
  await clock.waitFor({state:'hidden'});
  await click('save_record');
  await modal.waitFor({state:'detached'});
  const corrected = observation.filter({has:page.locator('.history-time[datetime="2026-12-08"]')});
  await corrected.locator('.history-headline').filter({hasText:/^0% confluence/}).waitFor();

  // The corrected label appears in History without replacing the typed search.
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
  assert.equal(await search.inputValue(), 'g01');

  // Changing inventory must keep the new ID, even when an earlier match
  // for the same substring sorts ahead of it.
  await click('back_to_cultures');
  await search.fill('');
  await search.blur();
  await page.locator('#inventory').selectOption('ended');
  await page.locator('#inventory_title').filter({hasText:'Ended'}).waitFor();
  assert.ok(await page.locator('#new_group').isHidden());
  await page.locator('#inventory').selectOption('active');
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

  // Correcting a partial End keeps the ended group's history open.
  await click('action_end');
  await fill('quantity','1');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await tap('#details [data-event-kind=end] [data-correct-id]');
  assert.equal(await search.inputValue(),'');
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
  assert.equal(await search.inputValue(),'');
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  assert.ok(await modal.locator('#start_unknown').isChecked());
  await click('pick_void');
  await click('confirm_void');
  await modal.waitFor({state:'detached'});
  await renamed.waitFor();
  assert.ok(await page.locator('#group_page').isHidden());
  assert.equal(await search.inputValue(),'');
}
