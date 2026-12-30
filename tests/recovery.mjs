import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'recovery', async ({page,tap,openGroup}) => {
  // Use a live worker. Drop just the WebSocket, as when a suspended tab wakes.
  let socket, holdSave=false, submissions=0;
  await page.routeWebSocket('**/*', route => {
    socket = route;
    const server = route.connectToServer();
    route.onMessage(message=>{
      if (holdSave && String(message).includes('"quick_save"')) submissions++;
      else server.send(message);
    });
  });
  const inventory = page.locator('#current_table [data-culture-id]').first();
  const notice = page.locator('#connection-notice');
  let loads = 0;
  page.on('framenavigated', frame => { if (frame===page.mainFrame()) loads++; });
  await page.reload();
  await inventory.waitFor();
  const close = async () => {
    await socket.close();
    await page.locator('#shiny-disconnected-overlay').waitFor({state:'attached'});
  };
  const wake = () => page.evaluate(() => window.dispatchEvent(new Event('focus')));
  // Empty selection modes are idle after the user clears the last item.
  await openGroup('G01');
  await tap('#details .history-plan-toggle');
  const reading = page.locator('#details [data-event-kind=observe] .history-select');
  await reading.check();
  await reading.uncheck();
  await tap('#tab_plans');
  await tap('[data-plan-select]');
  await tap('[data-plan-item] .pv-open');
  await page.locator('.pv-bulk').getByRole('button',{name:'Clear',exact:true}).click();

  // Hold Shiny's retry notice past the initial 1.5 s check. Leave the tab
  // visible and focused when retries end with the disconnect overlay still up.
  await close();
  await page.evaluate(() => Shiny.showReconnectDialog(3000));
  await page.locator('#shiny-reconnect-time').filter({hasText:'...'}).waitFor();
  assert.equal(loads,1);
  await page.evaluate(() => Shiny.hideReconnectDialog());
  await page.waitForEvent('framenavigated', {predicate:f=>f===page.mainFrame()});
  await inventory.waitFor();
  assert.equal(loads,2);
  await close();
  await notice.filter({hasText:'Disconnected again'}).waitFor();
  assert.equal(loads,2);

  async function freshPage() {
    await page.evaluate(()=>sessionStorage.clear());
    await page.reload();
    await inventory.waitFor();
  }
  async function expectProtected() {
    const before = loads;
    await close();
    await wake();
    await notice.filter({hasText:'unsaved work'}).waitFor();
    assert.equal(loads,before);
  }
  // A record and a schedule both survive a disconnect without resubmission.
  for (const form of ['record','schedule']) {
    await freshPage();
    await openGroup('G01');
    let field;
    if (form==='record') {
      await tap('#details #action_note');
      field=page.locator('#note');
    } else {
      await tap('#details .plan-schedule');
      await page.click('#pe-advanced');
      field=page.locator('#pe-name');
    }
    await field.fill('Keep this draft');
    await expectProtected();
    assert.equal(await field.inputValue(),'Keep this draft');
  }

  // A closed Ask Cultr panel retains its draft. This fixture needs no AI service.
  await freshPage();
  await page.evaluate(() => {
    let prompt = document.getElementById('ask_prompt');
    if (!prompt) {
      prompt = document.createElement('textarea');
      prompt.id = 'ask_prompt';
      prompt.hidden = true;
      document.body.append(prompt);
    }
    prompt.value = 'Keep this question';
  });
  await expectProtected();
  assert.equal(await page.locator('#ask_prompt').inputValue(),'Keep this question');

  // Settings and notes survive closing Backup & restore without saving.
  const desktop = page.viewportSize();
  await page.setViewportSize({width:375,height:760});
  for (const [field,value] of [['interval','12'],['note','Keep this note']]) {
    await freshPage();
    await tap('.display-options > summary');
    await tap('#backup_open');
    const input = page.locator('#backup_'+field);
    await page.locator('#backup_page[aria-busy=false]').waitFor();
    await input.fill(value);
    await tap('#backup_back');
    await expectProtected();
    // The notice overlaps Options on a phone. Dismissing it must leave
    // the disconnected page intact so the operator can retrieve the draft.
    const dismiss = notice.getByRole('button',{name:'Dismiss connection notice'});
    if (field==='interval') await dismiss.press('Enter');
    else await dismiss.click();
    await notice.waitFor({state:'detached'});
    await tap('.display-options > summary');
    await tap('#backup_open');
    await input.waitFor();
    assert.equal(await input.inputValue(),value);
  }
  await page.setViewportSize(desktop);

  // Selecting an item and switching weeks removes the card from the DOM.
  await freshPage();
  await tap('#tab_plans');
  await tap('[data-plan-select]');
  await tap('[data-plan-item] .pv-open');
  const next = page.getByRole('button',{name:'Next week',exact:true});
  await next.click();
  await next.click();
  assert.equal(await page.locator('.pv-selected').count(),0);
  assert.equal(await page.locator('.pv-count').innerText(),'1 selected · 1 outside dates');
  await expectProtected();

  // The earlier group's selection survives a change of History panel.
  await freshPage();
  await openGroup('G01');
  await tap('#details .history-plan-toggle');
  await tap('#details [data-event-kind=observe] .history-select');
  const returnHome = async () => {
    await tap('.brand');
    await page.locator('#inventory_page').waitFor();
  };
  await returnHome();
  await tap('#current_table .chosen [data-culture-id]');
  await page.locator('#group_records .history-plan-close:focus').waitFor();
  assert.equal(await page.locator('.history-select:checked').count(),1);
  await returnHome();
  await openGroup('G02');
  assert.equal(await page.locator('.history-select:checked').count(),0);
  await expectProtected();
  // Hold the request so no success can arrive before the connection drops.
  await freshPage();
  await tap('#current_table [data-quick-action=feed]');
  const save=page.locator('#save_record');
  await save.waitFor();
  await page.locator('#medium').fill('Keep this medium');
  holdSave=true;
  const width=(await save.boundingBox()).width;
  await save.evaluate(button=>{button.click();button.click();});
  await page.locator('#save_record[data-wait="Saving…"]').waitFor();
  await page.locator('#save_record[data-wait="Still saving…"]').waitFor();
  assert.equal((await save.boundingBox()).width,width);
  assert.equal(submissions,1);
  await page.evaluate(()=>Shiny.shinyapp.dispatchMessage(JSON.stringify({
    custom:{'cultr-save-finished':{token:'previous-form',message:'Stale error'}}
  })));
  assert.equal(await save.getAttribute('aria-busy'),'true');
  assert.ok(await save.evaluate(el=>el.closest('.modal-content').inert));
  assert.equal(await page.locator('#record-error').count(),0);
  await close();
  await notice.filter({hasText:'Save result unknown'}).waitFor();
  assert.equal(await page.locator('.saved-notice').count(),0);
  await save.waitFor();
  assert.ok(await save.evaluate(el=>!el.closest('[inert]')));
  assert.equal(await page.locator('#medium').inputValue(),'Keep this medium');
  assert.equal(submissions,1);
  console.log('PASS: recovery, protected drafts and selections, and a single pending save with a lost connection.');
});
