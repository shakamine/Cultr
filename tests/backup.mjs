// Only the temporary app and data created by the local Python runners.
import assert from 'node:assert/strict';
import { buffer, text } from 'node:stream/consumers';

const original = 'Example medium';
const changed = 'Saved after backup';
const mediumShown = (page, value) => page.locator('#group_header').filter({hasText:value}).waitFor();

async function checkCulture(tab, medium) {
  await tab.openGroup('G01');
  await mediumShown(tab.page,medium);
}

async function openBackups(page) {
  await page.locator('details.display-options > summary').click();
  await page.locator('#backup_open').click();
  await page.locator('#backup_page').waitFor();
  assert.ok(!await page.locator('#current_table').isVisible());
}

async function saveFeed({page,click,fill}) {
  await click('feed');
  await fill('medium',changed);
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await mediumShown(page,changed);
}

export async function exerciseBackupFailure(tab) {
  const {page,tap,screenshot} = tab;
  const warning = page.locator('details.display-options > summary #backup_warning');
  await warning.waitFor();
  await checkCulture(tab,original);
  await saveFeed(tab);
  assert.ok(await warning.isVisible(),'saving a record must not clear the backup warning');
  await page.reload();
  await checkCulture(tab,changed);
  await warning.waitFor();
  await screenshot('backup-warning');
  await openBackups(page);
  await page.locator('#backup_retry').waitFor();
  await tap('#backup_reset_empty');
  await tap('#backup_confirm');
  await page.getByRole('button',{name:'Reset to empty',exact:true}).click();
  await page.locator('#backup_message').filter({hasText:'safety backup'}).waitFor();
  await tap('#backup_back');
  await mediumShown(page,changed);
  await openBackups(page);
  // Only the Python runner owns the temporary file blocking backup storage.
  process.stdout.write('READY\n');
  assert.equal((await text(process.stdin)).trim(),'RETRY');
  await tap('#backup_retry');
  await page.locator('#backup_history').getByText('Automatic',{exact:true}).waitFor();
  await tap('#backup_back');
  await mediumShown(page,changed);
  await warning.waitFor({state:'hidden'});
}

export async function exerciseBackup(tab) {
  const {page,tap,set,screenshot} = tab;
  const rows = page.locator('#backup_history [data-backup-id]');
  const generation = type => rows.filter({has:page.getByText(type,{exact:true})});
  const action = (row,name) => row.getByRole('button',{name,exact:true}).click();
  const enabled = page.locator('#backup_enabled');
  const message = page.locator('#backup_message');
  const dialog = page.locator('#backup_dialog');
  const upload = page.locator('#backup_upload');
  const note = 'Fixture <A> & notes';
  async function settings(on,interval,unit,keep) {
    assert.equal(await enabled.isChecked(),on);
    for (const [id,value] of Object.entries({interval,unit,keep}))
      assert.equal(await page.locator('#backup_'+id).inputValue(),value,id);
  }
  async function saveSettings() {
    await tap('#backup_save');
    await message.filter({hasText:'Backup settings saved.'}).waitFor();
  }
  async function preview(current,target) {
    await dialog.getByText('Current',{exact:true}).waitFor();
    await dialog.getByText('Restore target',{exact:true}).waitFor();
    const comparison = await dialog.locator('tr:has(td)').evaluateAll(rows => Object.fromEntries(rows.map(row=>{
      const [label,...values] = Array.from(row.cells,cell=>cell.textContent.trim());
      return [label,values];
    })));
    assert.deepEqual(comparison['Active cultures'],['1','1']);
    assert.deepEqual(comparison['Total groups'],['1','1']);
    assert.deepEqual(comparison.Records,[current,target]);
    assert.deepEqual(comparison['Frozen vials'],['0','0']);
    assert.ok(comparison['Latest record'].every(value=>/\d/.test(value)));
    assert.match(await dialog.innerText(),/unsaved/i);
    assert.match(await dialog.innerText(),/tabs/i);
  }
  async function cancel() {
    await tap('#backup_cancel');
    await dialog.waitFor({state:'hidden'});
  }
  const demoDate = async () => (await dialog.innerText()).match(/relative to (\d{4}-\d{2}-\d{2} [A-Z][a-z]{2})/)?.[1];
  async function reviewReset(target) {
    await tap('#backup_reset_'+target);
    await dialog.getByText('Review reset (1 of 2)').waitFor();
    await dialog.getByText('After reset',{exact:true}).waitFor();
    assert.match(await dialog.innerText(),/Before reset/);
    assert.match(await dialog.innerText(),/pending previews/);
    const groups=dialog.getByRole('row',{name:/Total groups/}).locator('td').last();
    if (target==='empty') assert.equal(await groups.innerText(),'0');
    else {
      assert.ok(Number(await groups.innerText())>0);
      assert.ok(await demoDate());
    }
  }
  async function confirmChoice(target) {
    const day=await demoDate();
    await dialog.getByRole('button',{name:'Confirm choice'}).click();
    await dialog.getByText(/\(2 of 2\)/).waitFor();
    assert.equal(await page.locator('#backup_confirm').innerText(),target);
    assert.equal(await demoDate(),day);
    assert.ok(await page.locator('#backup_cancel').evaluate(el=>el===document.activeElement));
  }
  async function reloadAfter(browser,selector,medium) {
    await Promise.all([browser.page.waitForEvent('domcontentloaded'),browser.tap(selector)]);
    if (medium) await checkCulture(browser,medium);
    else await browser.page.locator('#current_table').filter({hasText:'HEK999 (Demo)'}).waitFor();
    assert.ok(!await browser.page.locator('#commit').isVisible());
  }
  async function phone(selector,name) {
    await page.setViewportSize({width:320,height:720});
    assert.ok(await page.locator(selector).evaluate(el => innerWidth===320 &&
      [document.documentElement,el].every(n=>n.scrollWidth<=n.clientWidth+1)),name+' fits');
    await screenshot(name);
    await page.setViewportSize({width:1280,height:800});
  }

  await openBackups(page);
  await page.getByText('Storage used for backups',{exact:true}).waitFor();
  await generation('Automatic').waitFor();
  assert.equal(await rows.count(),1);
  await settings(true,'7','days','10');
  for (const id of ['last','next','size'])
    assert.match(await page.locator('#backup_'+id).innerText(),/\d/,id);
  await set('#backup_interval','0');
  await tap('#backup_save');
  assert.match(await message.innerText(),/whole number of days or weeks.*1/);
  await set('#backup_interval','2');
  await set('#backup_unit','weeks');
  await set('#backup_keep','1.5');
  await tap('#backup_save');
  assert.match(await message.innerText(),/Keep latest.*whole number.*1/);
  await set('#backup_keep','1');
  assert.equal(await message.innerText(),'');
  await enabled.uncheck();
  await saveSettings();
  await page.reload();
  await checkCulture(tab,original);
  await openBackups(page);
  assert.match(await page.locator('#backup_back').innerText(),/History/);
  await generation('Automatic').waitFor();
  await settings(false,'2','weeks','1');
  await enabled.check();
  await saveSettings();

  await set('#backup_note',note);
  await tap('#backup_now');
  await message.filter({hasText:'Manual backup saved.'}).waitFor();
  const manual = generation('Manual').filter({hasText:note});
  await manual.waitFor();
  assert.equal(await rows.count(),2);
  assert.equal(await rows.first().getAttribute('data-backup-id'),await manual.getAttribute('data-backup-id'));
  await screenshot('desktop-backup');
  await phone('#backup_page','phone-backup');
  async function downloadBackup(row) {
    const [download] = await Promise.all([page.waitForEvent('download'),action(row,'Download')]);
    const name = download.suggestedFilename();
    const id = await row.getAttribute('data-backup-id');
    assert.ok(name.startsWith('Cultr-') && name.endsWith('-'+id.slice(0,6)+'.sqlite'),name);
    assert.equal(await download.failure(),null);
    const data = await buffer(await download.createReadStream());
    assert.equal(data.subarray(0,16).toString(),'SQLite format 3\0');
    return {name,data};
  }
  const normal = await downloadBackup(manual);
  // A hosting layer may return an HTML page for a session download even
  // while the Shiny session and its backup history are working.
  const route = /\/session\/[^/]+\/download\//;
  let intercepted=0;
  await page.route(route, request => {
    intercepted++;
    return request.fulfill({status:404,contentType:'text/html',body:'<h1>Not Found</h1>'});
  });
  const {name,data} = await downloadBackup(manual);
  await page.unroute(route);
  assert.equal(intercepted,1);
  assert.equal(name,normal.name);
  assert.ok(data.equals(normal.data));

  // Return headers, then stall the body. Control the deadline so we can
  // check that an unrelated Shiny form still opens before the fallback.
  await page.evaluate(()=>{
    const fetch=window.fetch, timeout=AbortSignal.timeout;
    const deadline=new AbortController();
    AbortSignal.timeout=ms=>{
      AbortSignal.timeout=timeout;
      window.downloadTimeout=ms;
      return deadline.signal;
    };
    window.fetch=async (url,options)=>{
      if (!url.includes('/download/')) return fetch(url,options);
      window.fetch=fetch;
      return {ok:true,blob:()=>new Promise((resolve,reject)=>{
        options.signal.addEventListener('abort',()=>reject(options.signal.reason));
        window.expireDownload=()=>deadline.abort();
      })};
    };
  });
  async function whileStalled() {
    await page.waitForFunction(()=>!!window.expireDownload);
    const timeout=await page.evaluate(()=>window.downloadTimeout);
    assert.ok(timeout>0 && timeout<=30000);
    await tap('#tab_cultures');
    await page.locator('#inventory_page').waitFor();
    await checkCulture(tab,original);
    await tap('#feed');
    await page.locator('#shiny-modal #medium').waitFor();
    await tap('.modal-footer [data-dismiss=modal]');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
    await openBackups(page);
    assert.ok(await page.locator('#backup_now').isDisabled());
    await page.evaluate(()=>window.expireDownload());
  }
  const [retried]=await Promise.all([downloadBackup(manual),whileStalled()]);
  assert.ok(retried.data.equals(normal.data));
  assert.ok(await page.locator('#backup_now').isEnabled());

  // A save in another tab invalidates the displayed comparison. A rejected
  // restore must leave both the new record and the backup history intact.
  const other = await tab.openTab();
  await checkCulture(other,original);
  await action(manual,'Restore');
  await preview('2','2');
  await saveFeed(other);
  await tap('#backup_confirm');
  await message.filter({hasText:'changed'}).waitFor();
  await dialog.waitFor({state:'hidden'});
  assert.equal(await rows.count(),2);
  await tap('#backup_back');
  await mediumShown(page,changed);

  // Keep a preview open in the second tab while the first restores the DB.
  await other.click('action_end');
  await other.fill('quantity','1');
  await other.click('preview');
  await other.page.locator('#commit').waitFor();

  await openBackups(page);
  await upload.setInputFiles({name:'export.json',mimeType:'application/json',buffer:Buffer.from('{}')});
  await message.filter({hasText:'.sqlite extension'}).waitFor();
  await upload.setInputFiles({name:'invalid.sqlite',mimeType:'application/octet-stream',buffer:Buffer.from('Invalid')});
  await message.filter({hasText:/damaged or incompatible.*another Cultr \.sqlite backup/i}).waitFor();
  const wal=Buffer.from(data);
  wal[18]=wal[19]=2; // SQLite WAL read and write format versions.
  await upload.setInputFiles({name:'live.sqlite',mimeType:'application/octet-stream',buffer:wal});
  await message.filter({hasText:/missing recent changes.*Download in Backup history/}).waitFor();
  assert.ok(!await dialog.isVisible());
  await action(manual,'Restore');
  await preview('3','2');
  await cancel();
  await tap('#backup_back');
  await mediumShown(page,changed);

  await openBackups(page);
  await upload.setInputFiles({name,mimeType:'application/octet-stream',buffer:data});
  await preview('3','2');
  await screenshot('desktop-backup-preview');
  await phone('#backup_dialog','phone-backup-preview');
  await reloadAfter(tab,'#backup_confirm',original);
  await other.page.locator('#backup_reload').waitFor();
  await reloadAfter(other,'#backup_reload_now',original);
  for (const browser of [tab,other]) {
    const history = browser.page.locator('#details .history-list');
    await history.filter({hasText:'60% confluence'}).waitFor();
    assert.ok(!(await history.innerText()).includes(changed));
  }
  await other.page.close();

  // Restore the safety copy itself. Both generations must survive with keep=1.
  await openBackups(page);
  const before = generation('Before restore');
  await before.waitFor();
  const id = await before.getAttribute('data-backup-id');
  assert.equal(await rows.first().getAttribute('data-backup-id'),id);
  await action(before,'Restore');
  await preview('2','3');
  await reloadAfter(tab,'#backup_confirm',changed);
  await openBackups(page);
  await before.nth(1).waitFor();
  assert.equal(await before.nth(1).getAttribute('data-backup-id'),id);
  await settings(true,'2','weeks','1');

  // Neither choosing a target nor accepting the comparison changes the data.
  await reviewReset('empty');
  await cancel();
  await reviewReset('demo');
  await phone('#backup_dialog','phone-reset-review');
  await confirmChoice('Reset to demo data');
  await phone('#backup_dialog','phone-reset-confirm');
  await page.keyboard.press('Escape');
  await dialog.waitFor({state:'hidden'});
  await tap('#backup_back');
  await mediumShown(page,changed);
  const observer=await tab.openTab();
  await checkCulture(observer,changed);
  await openBackups(page);
  await manual.waitFor();
  assert.equal(await rows.count(),4);

  // Both resets require a second confirmation and retain all older backups.
  const safety=generation('Before reset');
  await reviewReset('demo');
  await confirmChoice('Reset to demo data');
  await reloadAfter(tab,'#backup_confirm');
  await page.locator('#plans_count').filter({hasText:'1 today'}).waitFor();
  await tap('#tab_plans');
  await page.locator('#plans_view .pv-day[aria-current=date] .pv-pending').filter({hasText:'H13'}).waitFor();
  await tap('#tab_cultures');
  await observer.page.locator('#backup_reload_title').filter({hasText:'Demo data loaded'}).waitFor();
  await reloadAfter(observer,'#backup_reload_now');
  await observer.page.close();
  await openBackups(page);
  await safety.waitFor();
  const recovery=await safety.getAttribute('data-backup-id');
  await reviewReset('empty');
  await confirmChoice('Reset to empty');
  await Promise.all([page.waitForEvent('domcontentloaded'),tap('#backup_confirm')]);
  await page.locator('#current_table .empty').waitFor();
  await openBackups(page);
  await safety.nth(1).waitFor();
  assert.equal(await rows.count(),6);
  assert.equal(await safety.nth(1).getAttribute('data-backup-id'),recovery);
  await settings(true,'2','weeks','1');
  await action(safety.nth(1),'Restore');
  await dialog.getByText('Restore target').waitFor();
  await reloadAfter(tab,'#backup_confirm',changed);
  await openBackups(page);
  await manual.waitFor();
  await action(manual,'Delete');
  await cancel();
  await action(manual,'Delete');
  await tap('#backup_confirm');
  await manual.waitFor({state:'detached'});
  assert.equal(await rows.count(),6);
  assert.equal(await before.count(),3);
  assert.equal(await safety.count(),2);
  assert.equal(await generation('Automatic').count(),1);
}
