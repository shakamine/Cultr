import assert from 'node:assert/strict';
import { runBrowser } from './browser_session.mjs';

await runBrowser(process.argv[2], 'compare', async ({page,openGroup,tap,screenshot}) => {
  await openGroup('C02');
  await tap('#group_compare');
  const compare=page.locator('#compare_page');
  const metric=name=>compare.getByRole('button',{name,exact:true});
  const points=compare.locator('.cp-reading');
  const check=async (name,n)=>{
    await compare.getByRole('button',{name,exact:true,pressed:true}).waitFor();
    await page.waitForFunction(n=>document.querySelectorAll('#compare_page .cp-reading').length===n,n);
    assert.equal(await compare.locator('.cm-chip').count(),2);
    assert.equal(await metric('Cell density').count(),0);
  };
  await check('Live cells/mL',6);
  await screenshot('suspension-concentration');
  await metric('Total live cells').click();
  await check('Total live cells',5);
  await points.filter({visible:true}).first().click();
  const modal=page.locator('#shiny-modal');
  await modal.getByText('Total live cells',{exact:true}).waitFor();
  await modal.getByText('Volume per vessel (mL)',{exact:true}).waitFor();
  await modal.getByRole('button',{name:'Close',exact:true}).last().click();
  await modal.waitFor({state:'detached'});
  await page.setViewportSize({width:375,height:812});
  await metric('Live cells/mL').click();
  await check('Live cells/mL',6);
  await metric('Total live cells').click();
  await check('Total live cells',5);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  await compare.locator('.cm-plot').evaluate(el=>el.scrollIntoView({block:'center'}));
  await screenshot('suspension-total-phone');
});
console.log('PASS: suspension demo comparison, automatic matches, unknown volume, record links and phone layout.');
