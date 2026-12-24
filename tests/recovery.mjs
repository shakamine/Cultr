import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'recovery', async ({page,tap,openGroup}) => {
  // Use a live worker. Drop just the WebSocket, as when a suspended tab wakes.
  let socket;
  await page.routeWebSocket('**/*', route => {
    socket = route;
    route.connectToServer();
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
  assert.equal(await page.locator('.pv-count').innerText(),'1 selected');
  await expectProtected();

  // The earlier group's selection survives a change of History panel.
  await freshPage();
  await openGroup('G01');
  await tap('#details .history-plan-toggle');
  await tap('#details [data-event-kind=observe] .history-select');
  const nextGroup = page.locator('#group_rail [data-rail-id]').filter({hasText:'G02'});
  const id = await nextGroup.getAttribute('data-rail-id');
  await nextGroup.click();
  await page.locator('#details [data-history-id="'+id+'"]').waitFor();
  assert.equal(await page.locator('.history-select:checked').count(),0);
  await expectProtected();
  console.log('PASS: recover once after Shiny stops retrying, protect drafts and offscreen plan and history selections.');
});
