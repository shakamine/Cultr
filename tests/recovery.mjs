import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'recovery', async ({page,tap}) => {
  // Use a live worker. Drop just the WebSocket, as when a suspended tab wakes.
  let socket;
  await page.routeWebSocket('**/*', route => {
    socket = route;
    route.connectToServer();
  });
  const inventory = page.locator('#details h2');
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
  await tap('#details .history-plan-toggle');
  const reading = page.locator('#details [data-event-kind=observe] .history-select');
  await reading.check();
  await reading.uncheck();
  await tap('#tab_plans');
  await tap('[data-plan-select]');
  await tap('[data-plan-item] .pv-open');
  await page.locator('.pv-bulk').getByRole('button',{name:'Clear',exact:true}).click();
  await close();
  await wake();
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
    let field;
    if (form==='record') {
      await tap('#details #action_note');
      field=page.locator('#note');
    } else {
      await tap('#details .plan-schedule');
      field=page.locator('#pe-name');
    }
    await field.fill('Keep this draft');
    await expectProtected();
    assert.equal(await field.inputValue(),'Keep this draft');
  }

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
  await tap('#details .history-plan-toggle');
  await tap('#details [data-event-kind=observe] .history-select');
  await tap('[data-culture-id]:text-is("G02")');
  await inventory.filter({hasText:'G02'}).waitFor();
  assert.equal(await page.locator('.history-select:checked').count(),0);
  await expectProtected();
  console.log('PASS: recover a dropped WebSocket once, protect drafts and offscreen plan and history selections.');
});
