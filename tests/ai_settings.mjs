import assert from 'node:assert/strict';
import {setTimeout as delay} from 'node:timers/promises';
import {runBrowser} from './browser_session.mjs';
import {exerciseAsk} from './ai_ask.mjs';
import {exerciseChat} from './ai_chat.mjs';

const [base,fixture,key] = process.argv.slice(2);
const log = async path => (await fetch(fixture + path)).json();

async function inventory(tab,value,title) {
  await tab.selectOption('#inventory',value);
  await tab.locator('#inventory_title h1').filter({hasText:title}).waitFor();
}

async function readMcp() {
  const reply = await fetch(base+'mcp',{
    method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/event-stream'},
    body:JSON.stringify({jsonrpc:'2.0',id:1,method:'tools/call',params:{name:'list_cultures',arguments:{}}})
  });
  const {result} = await reply.json();
  assert.ok(result.structuredContent.cultures.some(row => row.label === 'H11'));
}

async function settings(tab) {
  await tab.locator('#inventory_title h1').waitFor();
  await tab.click('.display-options > summary');
  await tab.click('#ai_settings_open');
  await tab.locator('#ai_body').waitFor();
}

async function save(tab) {
  await tab.click('#ai_save');
  await tab.locator('#ai_message').filter({hasText:'Shared settings saved.'}).waitFor();
}

async function checkExternalPreference(page,remote,quick) {
  const option = '#ai_confirm_external';
  await page.uncheck(option);
  await page.reload();
  await settings(page);
  assert.equal(await page.isChecked(option),false);
  const other = await page.context().browser().newPage();
  await other.goto(base);
  await settings(other);
  assert.ok(await other.isChecked(option));
  await other.close();

  // Testing a connection still needs its own permission.
  await page.selectOption('#ai_selection',remote);
  await page.click('#ai_test');
  await page.locator('#ai_confirm').waitFor();
  await page.click('#ai_cancel');
  await page.click('#ai_close');
  await page.click('#ask_open');
  const start = (await log('/requests')).length;
  const send = async () => {
    await page.fill('#ask_prompt','Which page is open?');
    await page.click('#ask_send');
  };
  for (const [index,selection] of [remote,quick].entries()) {
    await page.selectOption('#ask_model',selection);
    await send();
    await page.locator('.ask-answer').nth(index).waitFor();
  }
  assert.deepEqual((await log('/requests')).slice(start),['good','busy','good']);
  await page.click('#ask_settings');
  await page.check(option);
  await page.click('#ai_close');
  await send();
  await page.locator('#ask_confirm').waitFor();
  assert.equal((await log('/requests')).length,start+3);
  await page.click('#ask_decline');
  await page.locator('#ask_send').waitFor();
  await page.click('#ask_close');
}

await runBrowser(base,'ai-settings',async ({page,screenshot}) => {
  if (!fixture) {
    await page.locator('#inventory_title h1').waitFor();
    await page.click('.display-options > summary');
    assert.ok(await page.locator('#ai_settings_open').isHidden());
    assert.equal(await page.locator('#ask_open').count(),0);
    assert.equal(await page.evaluate(() => typeof window.CultrAsk),'undefined');
    console.log('PASS: AI settings disabled without server configuration.');
    return;
  }

  // Inspect traffic as well as the rendered settings. The server owns both
  // the connection URL and credentials, even during model discovery.
  const errors = [];
  const privateValues = [new URL(fixture).host,key,'CULTR_FIXTURE_KEY','server-logs','CULTR_AI_LOG_DIR'];
  const inspect = value => {
    for (const secret of privateValues)
      if (value.includes(secret)) errors.push('Server-only connection details reached the browser.');
  };
  page.on('pageerror',error => errors.push(error.message));
  page.on('request',req => inspect(req.url()));
  page.on('websocket',socket => socket.on('framereceived',event => inspect(event.payload)));
  inspect(await (await page.reload()).text());
  await settings(page);
  const profiles = page.locator('#ai_profiles .ai-profile');
  assert.deepEqual(await profiles.locator('.ai-label').evaluateAll(inputs => inputs.map(el => el.value)),
                   ['Quick','Standard','Deep']);
  assert.equal(await page.inputValue('#ai_minutes'),'15');
  assert.equal(await page.inputValue('#ai_timeout'),'90');
  assert.equal(await page.inputValue('#ai_selection'),'');
  assert.ok(await page.isChecked('#ai_confirm_external'));
  async function model(label,connection,id,effort='') {
    await page.click('#ai_add_model');
    const row = page.locator('#ai_models .ai-model').last();
    await row.locator('.ai-label').fill(label);
    await row.locator('.ai-connection').selectOption(connection);
    assert.equal(await row.locator('.ai-effort').inputValue(),'');
    if (effort) await row.locator('.ai-effort').selectOption(effort);
    if (id === 'slow') {
      await row.locator('.ai-list').click();
      await row.locator('.ai-picker').selectOption(id);
      assert.equal(await row.locator('.ai-model-id').inputValue(),id);
    } else await row.locator('.ai-model-id').fill(id);
    return row.getAttribute('data-id');
  }
  const slow = await model('Delayed','local','slow');
  assert.ok(await profiles.first().locator(`.ai-primary option[value="${slow}"]`).isEnabled());
  const busy = await model('Busy','local','busy','low');
  const good = await model('Remote','cloud','good','high');
  const fast = await model('Local','local','fast');
  const quick = await profiles.first().getAttribute('data-id');
  await profiles.first().locator('.ai-primary').selectOption(slow);
  await page.fill('#ai_minutes','8');
  await page.fill('#ai_timeout','180');
  await page.click('#ai_close');
  assert.equal(await page.locator('#ai_settings_dialog[data-unsaved]').count(),1);
  await settings(page);
  await save(page);
  assert.equal(await page.locator('#ai_settings_dialog[data-unsaved]').count(),0);
  // The first browser choice does not require a shared default or write a preference.
  assert.equal(await page.inputValue('#ai_default'),'');
  assert.equal(await page.inputValue('#ai_selection'),quick);
  assert.equal(await page.evaluate(() => localStorage.getItem('cultr.ai.selection.'+location.pathname)),null);
  await page.selectOption('#ai_default',quick);
  await save(page);
  await page.selectOption('#ai_selection',slow);
  await page.reload();
  await settings(page);
  assert.equal(await page.inputValue('#ai_selection'),slow);
  assert.match(await page.innerText('#ai_route'),/Local fixture/);

  // A fresh browser context shares the saved profile but not the manual selection.
  const other = await page.context().browser().newPage();
  await other.goto(base);
  async function openAsk(tab) {
    await tab.locator('#inventory_title h1').waitFor();
    await tab.click('#ask_open');
    await tab.locator('#ask_model:enabled').waitFor();
    return tab.inputValue('#ask_model');
  }
  assert.equal(await openAsk(other),quick);
  await other.selectOption('#ask_model','');
  await other.reload();
  assert.equal(await openAsk(other),'');
  await other.click('#ask_close');
  await settings(other);
  assert.equal(await other.inputValue('#ai_selection'),'');
  assert.equal(await other.inputValue('#ai_default'),quick);
  assert.equal(await other.inputValue('#ai_minutes'),'8');
  assert.equal(await other.inputValue('#ai_timeout'),'180');
  assert.equal(await other.locator('#ai_models .ai-effort').nth(2).inputValue(),'high');
  await other.click('#ai_close');
  assert.deepEqual(await log('/requests'),[]);

  await page.click('#ai_test');
  const deadline = Date.now()+10000;
  while (!await log('/pending')) {
    assert.ok(Date.now()<deadline,'Delayed request never reached the fixture.');
    await delay(50);
  }
  await page.click('#ai_close');
  await Promise.all([inventory(page,'frozen','Frozen stock'),inventory(other,'ended','Ended cultures'),readMcp()]);
  assert.ok(await log('/pending'),'Shiny and MCP must respond before the model finishes.');
  await settings(page);
  const status = text => page.locator('#ai_message').filter({hasText:text}).waitFor();
  await status('Connected to Delayed.');
  await page.selectOption('#ai_selection',quick);
  await page.click('#ai_close');

  // Another operator adds an external fallback to a previously local profile.
  await settings(other);
  const profile = other.locator('#ai_profiles .ai-profile').first();
  await profile.locator('.ai-primary').selectOption(busy);
  await profile.locator('.ai-fallback').selectOption(good);
  await save(other);
  await other.close();
  await settings(page);
  await page.locator('#ai_route').filter({hasText:'External fixture'}).waitFor();
  assert.equal(await page.inputValue('#ai_selection'),quick);
  await screenshot('ai-settings');
  await page.setViewportSize({width:320,height:640});
  const dialog = page.locator('#ai_settings_dialog');
  assert.ok(await dialog.evaluate(el => el.scrollWidth<=el.clientWidth+1 && el.offsetWidth<=innerWidth));
  await screenshot('ai-settings-phone');
  await page.click('#ai_test');
  await page.locator('#ai_message').filter({hasText:'External fixture'}).waitFor();
  assert.ok(await page.locator('#ai_cancel:focus').isVisible());
  await screenshot('ai-settings-confirm-phone');
  await page.click('#ai_cancel');
  await status('Canceled.');
  assert.deepEqual(await log('/requests'),['slow']);
  await page.click('#ai_test');
  await page.click('#ai_confirm');
  await status('Connected to Remote (fallback).');
  assert.deepEqual(await log('/requests'),['slow','busy','good']);
  assert.deepEqual(await log('/efforts'),['omitted','low','high']);
  await page.click('#ai_test');
  await status('Connected to Remote (fallback).');
  assert.deepEqual(await log('/requests'),['slow','busy','good','good']);
  await page.click('#ai_retry');
  await status('Connected to Remote (fallback).');
  assert.deepEqual(await log('/requests'),['slow','busy','good','good','busy','good']);
  await page.click('#ai_close');
  await page.setViewportSize({width:1280,height:720});
  await inventory(page,'active','Current cultures');
  await exerciseAsk(page,log,quick,slow);
  await exerciseChat(page,log,screenshot,fast,good);
  await settings(page);
  assert.equal(await page.inputValue('#ai_default'),quick);
  assert.equal(await page.inputValue('#ai_selection'),fast);
  await checkExternalPreference(page,good,quick);
  await settings(page);
  // A text reply does not establish that the model can use a search result.
  const beforeTests = (await log('/requests')).length;
  await page.selectOption('#ai_selection',fast);
  await page.click('#ai_test');
  await status('Text · Connected to Local.');
  await page.click('#ai_search');
  await status('Search · Local: Received text only.');
  assert.match(await page.innerText('#ai_message'),/Connected to Local/);
  assert.doesNotMatch(await page.innerText('#ai_message'),/Synthetic text/);
  await page.selectOption('#ai_selection',good);
  assert.equal(await page.innerText('#ai_message'),'');
  await page.click('#ai_test');
  await page.click('#ai_confirm');
  await status('Connected to Remote.');
  await page.click('#ai_search');
  await status('Allow search tests');
  assert.ok(await page.isDisabled('#ai_search'));
  await page.click('#ai_cancel');
  await status('Canceled.');
  assert.deepEqual((await log('/requests')).slice(beforeTests),['fast','fast','good']);
  await page.click('#ai_search');
  await page.click('#ai_confirm');
  await status('Search · Verified on Remote.');
  assert.match(await page.innerText('#ai_message'),/Connected to Remote/);
  assert.deepEqual((await log('/requests')).slice(beforeTests),['fast','fast','good','good','good']);
  await page.setViewportSize({width:320,height:640});
  await page.selectOption('#ai_selection',quick);
  await page.click('#ai_search');
  await page.click('#ai_confirm');
  await status('Search · Verified on Remote (fallback).');
  // Checking a different model must not change what Retry primary repeats.
  await page.selectOption('#ai_selection',fast);
  await page.click('#ai_search');
  await status('Search · Local: Received text only.');
  await page.selectOption('#ai_selection',quick);
  await status('Search · Verified on Remote (fallback).');
  await page.click('#ai_retry');
  await status('Search · Verified on Remote (fallback).');
  assert.deepEqual((await log('/requests')).slice(-3),['busy','good','good']);
  assert.deepEqual((await log('/efforts')).slice(-3),['low','high','high']);
  assert.ok(await dialog.evaluate(el => el.scrollWidth<=el.clientWidth+1));
  await page.setViewportSize({width:1280,height:720});
  await page.selectOption('#ai_selection',slow);
  await page.click('#ai_test');
  await page.click('#ai_cancel');
  await status('Canceled.');

  await page.click('#ai_close');
  await page.click('#ask_open');
  await page.fill('#ask_prompt','Which page is open?');
  await page.click('#ask_send');
  await page.locator('#ask_elapsed').filter({hasText:/[1-9] s/}).waitFor();
  await page.click('#ask_stop');
  await page.locator('#ask_progress').filter({hasText:'Canceled.'}).waitFor();
  assert.equal(await page.textContent('#ask_elapsed'),'');
  await page.click('#ask_close');
  await settings(page);
  await page.locator('#ai_models .ai-effort').last().selectOption('max');
  await save(page);
  await page.selectOption('#ai_selection',fast);
  await page.click('#ai_test');
  await status('Connected to Local.');
  await page.click('#ai_search');
  await status('Try None or Default');
  assert.doesNotMatch(await page.innerText('#ai_message'),/Synthetic provider error/);

  // An incomplete model ID must not detach the shared profile while typing.
  const primaryId = page.locator(`#ai_models [data-id="${busy}"] .ai-model-id`);
  await primaryId.fill('');
  await primaryId.pressSequentially('sl');
  assert.ok(await profiles.first().locator('.ai-primary option:checked').isDisabled());
  await primaryId.pressSequentially('ow');
  await save(page);
  await page.reload();
  await settings(page);
  assert.equal(await primaryId.inputValue(),'slow');
  assert.equal(await profiles.first().locator('.ai-primary').inputValue(),busy);
  assert.equal(await profiles.first().locator('.ai-fallback').inputValue(),good);
  assert.equal(await page.inputValue('#ai_default'),quick);

  // A user can remove the last shared model and start over.
  const remove = page.locator('#ai_models .ai-remove');
  while (await remove.count()) await remove.first().click();
  assert.equal(await page.inputValue('#ai_default'),'');
  await save(page);
  await page.reload();
  await settings(page);
  assert.equal(await remove.count(),0);
  assert.ok(await page.isDisabled('#ai_test'));
  assert.ok(await page.isDisabled('#ai_search'));
  await page.click('#ai_close');
  await page.click('#ask_open');
  await page.click('#ask_notice button');
  await page.locator('#ai_settings_dialog[open]').waitFor();
  inspect(await page.content());
  assert.deepEqual(errors,[]);
  console.log('PASS: shared AI settings, private browser choice, responsive Shiny and MCP, external consent and fallback.');
});
