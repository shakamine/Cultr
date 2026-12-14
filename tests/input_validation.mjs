import assert from 'node:assert/strict';

export async function exerciseInputValidation({page, click, tap, fill}) {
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

  // Now ignores the inactive calendar even if it still contains invalid text.
  await click('action_note');
  await note.fill('Use current time');
  await date.fill('2026-11-31');
  await date.press('Tab');
  await page.locator('#performed_mode').selectOption('now');
  await date.waitFor({state:'hidden'});
  await click('save_record');
  await notes.filter({hasText:'Use current time'}).waitFor();

  await observation.locator('[data-correct-id]').click();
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

  // The first search result is selected implicitly. Follow a full-label
  // search through a rename, even without a click on the group.
  const search = page.locator('#search');
  await search.fill('g01');
  await search.blur();
  await tap('#details [data-event-kind=register_group] [data-correct-id]');
  await fill('edit_group_label', 'Renamed');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  const heading = page.locator('#details h2');
  await heading.filter({hasText:/^Renamed$/}).waitFor();
  assert.equal(await search.inputValue(), 'Renamed');

  // Changing inventory must keep the new ID, even when an earlier match
  // for the same substring sorts ahead of it.
  await page.locator('#inventory').selectOption('ended');
  await page.locator('#inventory_title').filter({hasText:'Ended'}).waitFor();
  await click('new_group');
  await fill('label', 'name');
  await fill('quantity', '2');
  await click('save_record');
  await modal.waitFor({state:'detached'});
  await heading.filter({hasText:/^name$/}).waitFor();
  assert.equal(await page.locator('#current_table [data-culture-id]').count(), 2);
  await click('action_note');
  assert.match(await modal.locator('.modal-title').innerText(), /\bname\b/);
}
