import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2], 'theme', async ({page,openTab,openGroup,tap,click,screenshot}) => {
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
  await page.emulateMedia({colorScheme:'dark'});
  await page.reload();
  await expectTheme(page,'light','light');
  const tabIcon = await page.locator('head link[rel="icon"]').evaluate(link=>link.href);
  const logos = await page.locator('.brand img').evaluateAll(images=>
    images.map(img=>img.naturalWidth>0 && img.naturalHeight>0 ? img.currentSrc : null));
  assert.deepEqual(logos,[tabIcon,tabIcon],'Main and Help headers load the tab icon');
  const home = async (selector='.mast .brand') => {
    await tap(selector);
    await page.locator('#inventory_title h1').filter({hasText:'Current cultures'}).waitFor();
    assert.equal(await page.locator('#inventory').inputValue(),'active');
    assert.equal(await page.locator('#search').inputValue(),'G01');
    assert.equal(await page.locator('#tab_cultures').getAttribute('aria-current'),'page');
  };
  await page.locator('#search').fill('G01');
  await openGroup('G01');
  await click('group_lineage');
  await page.locator('#lineage_page').waitFor();
  await home('.mast .brand img');
  await openGroup('G01');
  await click('group_compare');
  await page.locator('#compare_page').waitFor();
  await click('tab_plans');
  await page.locator('#plans_view').waitFor();
  await home();
  await page.selectOption('#inventory','frozen');
  await page.locator('#inventory_title h1').filter({hasText:'Frozen stock'}).waitFor();
  await tap('#help_open');
  await home('#help_page .brand');
  await tap('#tab_plans');
  await tap('.display-options > summary');
  await click('backup_open');
  await page.locator('#backup_page').waitFor();
  await home();
  const light = await background(page,'body');
  await choose('Auto');
  await page.reload();
  await expectTheme(page,'auto','dark');
  const dark = await background(page,'body');
  assert.notEqual(dark,light);
  await page.emulateMedia({colorScheme:'light'});
  await expectTheme(page,'auto','light');
  await page.emulateMedia({colorScheme:'dark'});
  await expectTheme(page,'auto','dark');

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
  await page.locator('#current_table [data-culture-id]').first().waitFor();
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
  await other.evaluate(()=>localStorage.removeItem('cultr.theme.' + location.pathname));
  await expectTheme(page,'light','light');
  await page.addInitScript(()=>{
    Object.defineProperty(window,'localStorage',{get() { throw new DOMException('Storage disabled','SecurityError'); }});
  });
  await page.reload();
  await expectTheme(page,'light','light');
  await choose('Dark');
  await expectTheme(page,'dark','dark');
  console.log('PASS: Light default, Auto, manual overrides, reload, shared tabs, disabled storage, phone, form and print colors.');
});
