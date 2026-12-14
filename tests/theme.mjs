import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'theme', async ({page,openTab,tap,click,screenshot}) => {
  const menu = page.locator('.display-options');
  const choose = async name => {
    if (!await menu.evaluate(el=>el.open)) await tap('.display-options > summary');
    await menu.getByRole('button',{name,exact:true}).click();
  };
  const expectTheme = async (tab,mode,scheme) => {
    await tab.waitForFunction(([mode,scheme])=>{
      const choice = document.querySelectorAll('#theme_choice [aria-pressed=true]');
      return choice.length===1 && choice[0].dataset.mode===mode &&
        getComputedStyle(document.documentElement).colorScheme===scheme;
    }, [mode,scheme]);
  };
  const background = (tab,selector) => tab.locator(selector).first().evaluate(el=>getComputedStyle(el).backgroundColor);
  await page.emulateMedia({colorScheme:'light'});
  await expectTheme(page,'auto','light');
  const light = await background(page,'body');
  await page.emulateMedia({colorScheme:'dark'});
  await expectTheme(page,'auto','dark');
  const dark = await background(page,'body');
  assert.notEqual(dark,light);

  await choose('Light');
  await expectTheme(page,'light','light');
  await page.reload();
  await expectTheme(page,'light','light');
  const other = (await openTab()).page;
  await other.emulateMedia({colorScheme:'light'});
  await expectTheme(other,'light','light');
  await choose('Dark');
  await expectTheme(other,'dark','dark');
  await page.emulateMedia({colorScheme:'light'});
  await page.reload();
  await expectTheme(page,'dark','dark');
  assert.equal(await background(page,'body'),dark);
  await page.locator('#details .history-head').waitFor();
  await page.setViewportSize({width:320,height:568});
  await tap('.display-options > summary');
  const box = await menu.locator('.option-menu').boundingBox();
  assert.ok(box.x>=0 && box.x+box.width<=320 && box.y+box.height<=568);
  await screenshot('theme-options');
  await choose('Auto');
  await expectTheme(other,'auto','light');
  await page.emulateMedia({colorScheme:'dark'});
  await expectTheme(page,'auto','dark');
  await page.keyboard.press('Escape');
  await click('new_group');
  const input = '#shiny-modal .selectize-input';
  await tap(input);
  assert.equal(await background(page,input),dark);
  await page.emulateMedia({media:'print'});
  assert.equal(await page.evaluate(()=>getComputedStyle(document.documentElement).colorScheme),'light');
  await page.emulateMedia({media:'screen'});
  await expectTheme(page,'auto','dark');
  console.log('PASS: automatic theme, manual overrides, reload, shared tabs, phone, form and print colors.');
});
