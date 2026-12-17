import assert from 'node:assert/strict';
import {setTimeout as delay} from 'node:timers/promises';

// Exercise the same request boundary that the conversation panel will use.
async function send(page,action,payload) {
  await page.evaluate(({action,payload}) => {
    window.askReply = null;
    document.addEventListener('cultr-answer',event => {window.askReply = event.detail;},{once:true});
    window.CultrAsk[action](payload);
  },{action,payload});
  await page.waitForFunction(() => window.askReply);
  return page.evaluate(() => window.askReply);
}

export async function exerciseAsk(page,log,quick,slow) {
  const ask = (question,history=[]) => send(page,'ask',{question,history,selection:quick});
  const where = 'Which page is open?';
  const open = async label => {
    const card = page.locator('#current_table [data-culture-id]').filter({hasText:label});
    const id = await card.getAttribute('data-culture-id');
    await card.click();
    await page.locator(`#details .detail[data-group-id="${id}"]`).waitFor();
    return id;
  };

  // The first card's automatically rendered details are not an explicit selection.
  await page.locator('#details .detail[data-group-id]').waitFor();
  const initial = await send(page,'ask',{selection:slow,question:where});
  assert.equal(initial.answer,'active');
  assert.ok(!initial.page.group_id);

  // Testing an external fallback did not grant permission to share records.
  const before = await log('/requests');
  const h11 = await open('H11');
  const consent = await ask('Which group is this?');
  assert.equal(consent.type,'confirm');
  const h13 = await open('H13');
  assert.deepEqual(await log('/requests'),before);
  const first = await send(page,'confirm',consent.token);
  assert.equal(first.type,'answer',first.message);
  assert.equal(first.page.name,'history');
  assert.equal(first.page.group_id,h11);
  assert.equal(first.answer,'H11');
  assert.equal(first.partial,false);
  assert.ok(first.references.some(r => r.group_id === h11 && r.label === 'H11'));

  const next = await ask('And this group?',[first]);
  assert.equal(next.page.group_id,h13);
  assert.equal(next.answer,'H11 then H13');
  await page.click('#details [data-lineage-id]');
  await page.locator(`#lineage_view [data-selected-id="${h13}"]`).waitFor();
  const lineage = await ask(where);
  assert.equal(lineage.answer,'lineage');
  assert.equal(lineage.page.group_id,h13);
  await page.click('#lineage_compare');
  await page.locator(`#compare_page [data-series="${h13}"]`).waitFor();
  const compare = await ask(where);
  assert.equal(compare.answer,'compare');
  assert.equal(compare.page.group_id,h13);
  assert.ok(compare.page.group_ids.includes(h13));
  await page.click('#compare_close');
  await page.locator('#inventory_page').waitFor();
  await page.click('#tab_plans');
  const plans = await ask(where);
  assert.equal(plans.answer,'plans');
  assert.ok(!plans.page.group_id);
  await page.click('[data-plan-filters]');
  const choice = page.locator('[data-plan-filter^="plan:"]').first();
  const planId = (await choice.getAttribute('data-plan-filter')).split(':')[1];
  await choice.check();
  await page.click('[data-plan-filters]');
  const filtered = await ask(where);
  assert.deepEqual(filtered.page.plan_ids,[planId]);
  await page.click('#tab_cultures');

  const blocked = await ask('Create a draft.');
  assert.equal(blocked.type,'error');
  assert.match(blocked.message,/blocked/i);
  assert.deepEqual((await log('/requests')).slice(before.length),Array(9).fill('good'));

  const pending = send(page,'ask',{selection:slow,question:where});
  const deadline = Date.now()+10000;
  while (!await log('/pending')) {
    assert.ok(Date.now()<deadline,'Question never reached the fixture.');
    await delay(50);
  }
  await page.evaluate(() => window.CultrAsk.cancel());
  assert.equal((await pending).type,'canceled');
  console.log('PASS: page snapshot, external consent, tool lookup, follow-up, rejected write and cancellation.');
}
