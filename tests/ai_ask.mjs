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
  // No group is selected until the operator opens one from the overview.
  await page.locator('#current_table [data-culture-id]').first().waitFor();
  assert.ok(await page.locator('#group_page').isHidden());
  const initial = await send(page,'ask',{selection:slow,question:where});
  assert.equal(initial.answer,'active');
  assert.ok(!initial.page.group_id);

  // Testing an external fallback did not grant permission to share records.
  const before = await log('/requests');
  await page.locator('#current_table [data-culture-id]').filter({hasText:'H11'}).click();
  const h11 = await page.locator('#details .detail').getAttribute('data-group-id');
  const consent = await ask('Which group is this?');
  assert.equal(consent.type,'confirm');
  assert.match(consent.message,/attached form fields/);
  const row = page.locator('#group_rail [data-rail-id]').filter({hasText:'H13'});
  const h13 = await row.getAttribute('data-rail-id');
  await row.click();
  await page.locator(`#details .detail[data-group-id="${h13}"]`).waitFor();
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
  await page.click('#group_lineage');
  await page.locator(`#lineage_view [data-selected-id="${h13}"]`).waitFor();
  const lineage = await ask(where);
  assert.equal(lineage.answer,'lineage');
  assert.equal(lineage.page.group_id,h13);
  await page.click('#group_compare');
  await page.locator(`#compare_page [data-series="${h13}"]`).waitFor();
  const compare = await ask(where);
  assert.equal(compare.answer,'compare');
  assert.equal(compare.page.group_id,h13);
  assert.ok(compare.page.group_ids.includes(h13));
  await page.click('#back_to_cultures');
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

  const start = (await log('/requests')).length;
  const latest = await ask('When was H11 last observed?');
  assert.equal(latest.partial,false);
  assert.match(latest.answer,/H11 .*65%/);
  assert.deepEqual(latest.references,[{group_id:h11,label:'H11'}]);
  assert.deepEqual((await log('/requests')).slice(start),['good','good']);

  const c02 = await page.locator('#current_table [data-culture-id]').filter({hasText:'C02'}).getAttribute('data-culture-id');
  const trend = await ask('How have live cells/mL changed in active suspension groups?');
  assert.equal(trend.type,'answer',trend.message);
  assert.deepEqual(trend.page,{name:'active'});
  assert.equal(trend.partial,false);
  assert.deepEqual(trend.references,[{group_id:c02,label:'C02'}]);
  assert.match(trend.answer,/^C02 recorded /);
  const readings = [...trend.answer.matchAll(/([\d,]+) live cells\/mL on (\d{4}-\d{2}-\d{2})/g)];
  assert.deepEqual(readings.map(r => r[1]),['110,000','173,000','365,000']);
  assert.ok(readings[0][2]<readings[1][2] && readings[1][2]<readings[2][2]);

  const failed = await ask('Check for observations.');
  assert.equal(failed.type,'error');
  assert.match(failed.message,/could not verify/);
  assert.equal(failed.answer,undefined);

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
