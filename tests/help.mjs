// The same seeded G01 group is used throughout. Nothing should be saved.
import assert from 'node:assert/strict';

export async function exerciseHelp({page, click, tap, fill, set, until, screenshot, openGroup}) {
  const help = page.locator('#help_page[open]');
  const contents = page.locator('#help_contents');
  const tooltip = page.locator('#cultr_tooltip');
  const chapter = name => contents.locator('button[data-help-go="' + name + '"]');
  async function followLink(name, topic) {
    await help.locator('#help_article [data-help-go="' + topic + '"]').click();
    await checkHelp(name, topic);
  }
  async function checkHelp(name, topic) {
    await help.waitFor();
    assert.equal(await help.getAttribute('data-chapter'),name);
    assert.equal(page.context().pages().length,1);
    if (topic) {
      assert.equal(await help.getAttribute('data-topic'),topic);
      await page.waitForFunction(slug => {
        const heading = document.getElementById('help_topic_' + slug);
        const rect = heading.getBoundingClientRect();
        return heading.contains(document.elementFromPoint(rect.left + rect.width/2, rect.top + rect.height/2));
      },topic);
    }
  }
  async function back() {
    await click('help_back');
    await help.waitFor({state:'hidden'});
  }
  async function noHint(button) {
    await button.hover();
    await page.waitForTimeout(950); // Longer than the 800 ms hover delay.
    assert.ok(await tooltip.isHidden());
    assert.ok(!await button.getAttribute('title'));
  }

  await page.setViewportSize({width:1280,height:860});
  assert.ok(await page.locator('header').getByRole('button',{name:'Help',exact:true}).isVisible());
  await click('help_open');
  await checkHelp('cultures');
  assert.equal(await page.locator('#help_back').innerText(),'Current cultures');
  await chapter('start').click();
  await followLink('cultures','observe');
  await chapter('start').click();
  await followLink('plans','plan-from-history');
  await chapter('ask').click();
  await chapter('ai-server').click();
  await checkHelp('ask','ai-server');
  assert.match(await help.locator('#help_article').innerText(),/CULTR_AI_CONFIG/);
  assert.match(await help.locator('#help_article').innerText(),/CULTR_AI_KEY/);
  await followLink('ask','models');
  assert.match(await help.locator('#help_article').innerText(),/65%/);
  await chapter('export').click();
  await chapter('mcp').click();
  await checkHelp('export','mcp');
  const config = help.locator('pre');
  const url = new URL('/mcp',page.url()).href;
  assert.equal(await config.textContent(),[
    '[mcp_servers.cultr]', 'url = "' + url + '"',
    'enabled_tools = ["list_cultures", "search_records", "get_review_snapshot"]'
  ].join('\n'));
  await screenshot('desktop-help-mcp');
  await config.click();
  assert.equal(await page.evaluate(()=>getSelection().toString()),await config.textContent());
  await help.locator('summary').click();
  assert.equal(await help.locator('code.help-mcp-url').innerText(),url);
  await followLink('history','corrections');
  await back();
  await page.setViewportSize({width:320,height:640});
  await screenshot('small-help-header');
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
  // Simulate a hosted Shiny app without navigating away from the local fixture.
  const original = page.url();
  await page.evaluate(()=>history.replaceState(history.state,'','/users/example/Cultr/?test=1#details'));
  await click('help_open');
  await click('help_menu');
  await chapter('export').click();
  await click('help_menu');
  await chapter('mcp').click();
  await checkHelp('export','mcp');
  assert.equal(await config.locator('.help-mcp-url').textContent(),new URL('/users/example/Cultr/mcp',original).href);
  for (const block of [config, page.locator('#help_article')])
    assert.ok(await block.evaluate(el=>el.scrollWidth<=el.clientWidth+1));
  await screenshot('phone-help-mcp');
  await back();
  await page.evaluate(url=>history.replaceState(history.state,'',url),original);
  await click('new_group');
  const auto = page.locator('#shiny-modal .auto-label');
  await auto.hover();
  await tooltip.waitFor({timeout:2000});
  assert.match(await tooltip.innerText(),/label/i);
  assert.ok(await tooltip.evaluate(el=>{
    const r=el.getBoundingClientRect();
    return r.left>=0 && r.right<=innerWidth && r.top>=0 && r.bottom<=innerHeight;
  }));
  await page.keyboard.press('Escape');
  await tooltip.waitFor({state:'hidden'});
  await tap('#shiny-modal .help-open');
  await checkHelp('cultures','register');
  await click('help_menu');
  await page.keyboard.press('Escape');
  await contents.waitFor({state:'hidden'});
  assert.ok(await help.isVisible());
  await page.keyboard.press('Escape');
  await help.waitFor({state:'hidden'});
  assert.ok(await auto.isVisible());
  await tap('.modal-footer [data-dismiss=modal]');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await page.setViewportSize({width:1280,height:520});
  await set('#search','G01');
  await openGroup('G01');
  await tap('#details [data-history-order]');
  await page.locator('#details [data-history-order="asc"]').waitFor();
  const group = await page.locator('#details .detail').getAttribute('data-group-id');
  const observation = page.locator('#details .history-event').filter({hasText:'60% confluence'});
  await observation.locator('summary').click();
  const entry = observation.locator('.history-meta strong').filter({hasText:'Entry'});
  await entry.hover();
  await page.waitForTimeout(300);
  assert.ok(await tooltip.isHidden());
  await page.mouse.move(1,1);
  await page.waitForTimeout(850);
  assert.ok(await tooltip.isHidden(),'leaving before the delay cancels the hint');
  await entry.hover();
  await tooltip.waitFor({timeout:2000});
  assert.ok((await tooltip.innerText()).trim());
  assert.equal(await page.locator('#cultr_tooltip:visible, [role=tooltip]:visible').count(),1);
  assert.ok(await entry.evaluate(el => !el.closest('[title]:not([title=""])')));
  await screenshot('history-entry-hint');
  await page.mouse.move(1,1);
  await tooltip.waitFor({state:'hidden'});

  // Activate the offscreen masthead without Playwright first scrolling it into view.
  const scroll = await page.evaluate(() => { window.scrollTo(0,document.body.scrollHeight); return scrollY; });
  assert.ok(scroll>0);
  await page.locator('#help_open').evaluate(el => { el.focus({preventScroll:true}); el.click(); });
  await checkHelp('history');
  assert.equal(await page.locator('#help_back').innerText(),'History');
  assert.ok(await contents.isVisible());
  assert.equal(await help.locator('input').count(),0);
  await screenshot('desktop-help-history');
  for (const term of ['scope','entry']) {
    await followLink('glossary',term);
    await chapter('history').click();
  }
  for (const name of ['history','start','cultures','lineage','plans','compare','export','backup','glossary']) {
    await chapter(name).click();
    await checkHelp(name);
  }
  assert.match(await help.innerText(),/Scope \/ quantity/);
  assert.match(await help.innerText(),/\bEntry\b/);
  await screenshot('desktop-help-glossary');
  await back();
  assert.equal(await page.evaluate(() => scrollY),scroll);
  assert.equal(await page.locator('#search').inputValue(),'G01');
  assert.equal(await page.locator('#details .detail').getAttribute('data-group-id'),group);
  assert.ok(await page.locator('#details [data-history-order="asc"]').isVisible());
  assert.ok(await entry.isVisible());

  await click('action_split_group');
  await set('#retained_label','Edited name');
  await tap('#shiny-modal .help-open');
  await checkHelp('cultures','split');
  assert.equal(await help.locator('#help_topic_split').innerText(),'Regroup');
  await back();
  assert.equal(await page.locator('#retained_label').inputValue(),'Edited name');
  await tap('.modal-footer [data-dismiss="modal"]');

  await page.setViewportSize({width:390,height:568});
  await click('action_passage');
  // Scrolling dismisses hints. Finish the phone-sized form's scroll before hovering.
  const volume = page.locator('#volume_ml');
  await volume.scrollIntoViewIfNeeded();
  await volume.hover();
  await tooltip.filter({hasText:'total suspension volume in mL'}).waitFor();
  await set('#harvested','3');
  await tap('.step-next');
  await set('#dest_1_label','First destination');
  await set('#dest_1_quantity','2');
  await set('#dest_1_ratio','8');
  await click('add_output');
  await set('#dest_2_quantity','4');
  // Leave the second required label blank and select a different seeding method.
  await fill('dest_2_mode','live_cells');
  await page.locator('#dest_2_cells').waitFor();
  await tap('.extra-fields:has(#dest_2_location) > summary');
  await set('#dest_2_location','Draft location');
  const passage = page.locator('#shiny-modal .modal-body');
  const position = await passage.evaluate(el => { el.scrollTop = 92; return el.scrollTop; });
  assert.ok(position>0);
  await tap('#shiny-modal .help-open');
  await checkHelp('cultures','passage');
  assert.ok(await contents.isHidden());
  assert.ok(await help.evaluate(el => el.scrollWidth<=el.clientWidth+1 && el.clientWidth<=390));
  await screenshot('phone-help-passage');
  await click('help_menu');
  await contents.waitFor();
  await screenshot('phone-help-contents');
  await chapter('glossary').click();
  await checkHelp('glossary');
  await back();
  assert.equal(await passage.evaluate(el => el.scrollTop),position);
  assert.ok(await page.locator('#dest_2_location').isVisible());
  assert.ok(await page.locator('#dest_2_cells').isVisible());
  for (const [field,value] of Object.entries({harvested:'3',dest_1_label:'First destination',dest_1_quantity:'2',
    dest_1_ratio:'8',dest_2_label:'',dest_2_quantity:'4',dest_2_location:'Draft location'}))
    assert.equal(await page.locator('#'+field).inputValue(),value,field);
  assert.equal(await page.locator('#record-review').count(),0);
  await tap('.modal-footer [data-dismiss=modal]');
  await page.locator('#shiny-modal').waitFor({state:'detached'});

  await page.setViewportSize({width:1280,height:640});
  await click('tab_plans');
  const completed = page.locator('[data-plan-status="completed"]');
  await completed.click();
  await click('help_open');
  await checkHelp('plans');
  await followLink('plans','complete');
  await followLink('cultures','thaw');
  await chapter('start').click();
  await followLink('cultures','reference');
  await back();
  assert.ok(await completed.isVisible() && !await completed.isChecked());
  await until('document.querySelectorAll("[data-plan-day]").length===14','two-week schedule');
  const days = await page.locator('[data-plan-day]').evaluateAll(els => els.map(el => el.dataset.planDay));
  const row = (n,field) => '.pe-row:nth-child(' + n + ') [name="' + field + '"]';
  await tap('[data-plan-new]');
  await set('#pe-name','Review drafts');
  await set(row(1,'kind'),'task');
  await set(row(1,'title'),'Check records');
  await set(row(1,'group'),group);
  await set(row(1,'day'),days[8]);
  await tap('.pe-more > summary');
  await tap('[name=show_time]');
  await set(row(1,'time'),'14:30');
  await click('pe-another');
  await set(row(2,'kind'),'observe');
  await set(row(2,'group'),'new');
  await set(row(2,'planned_label'),'Future G02');
  await set(row(2,'day'),days[10]);
  await click('pe-another');
  await set(row(3,'day'),days[11]);
  assert.match(await page.locator(row(3,'group')+' option:checked').textContent(),/Future G02/);
  const schedule = page.locator('#plan_dialog');
  const editor = schedule.locator('.pe-form');
  const values = () => editor.evaluate(form => [...new FormData(form)]);
  const draft = await values();
  const offset = await editor.evaluate(el => { el.scrollTop = 10; return el.scrollTop; });
  assert.ok(offset>0);
  await tap('#plan_dialog .help-open');
  await checkHelp('plans','schedule');
  await screenshot('desktop-help-new-schedule');
  await chapter('glossary').click();
  await back();
  assert.equal(await editor.evaluate(el => el.scrollTop),offset);
  assert.deepEqual(await values(),draft);
  assert.ok(await page.locator('#plan_error').isHidden());
  await noHint(page.locator('#pe-save'));
  await noHint(page.locator('#pe-cancel'));
  await click('pe-cancel');
  await schedule.waitFor({state:'hidden'});
  assert.equal(await page.locator('[data-plan-item]').count(),0);

  // Compare already shows its own record details, immediately on pointer entry.
  await click('tab_cultures');
  await page.locator('#inventory_page').waitFor();
  await openGroup('G01');
  await click('group_compare');
  await page.locator('#compare_page .cp-mark[data-kind=observe]').hover();
  const detail = page.locator('#compare_page .cp-tooltip');
  assert.ok(await detail.isVisible());
  assert.match(await detail.innerText(),/60%/);
  await page.waitForTimeout(950);
  assert.ok(await detail.isVisible() && await tooltip.isHidden());
  await click('help_open');
  await checkHelp('compare');
  await back();
  await click('compare_export');
  await tap('#export-dialog .help-open');
  await checkHelp('export','download');
  await back();
  await click('export-close');
  await click('group_lineage');
  await page.locator('#lineage_page').waitFor();
  await click('help_open');
  await checkHelp('lineage');
  await back();
  await tap('.display-options > summary');
  await click('backup_open');
  assert.equal(await page.locator('#backup_back').innerText(),'Lineage');
  await click('help_open');
  await checkHelp('backup');
  await followLink('backup','manual');
  await back();
  assert.ok(await page.locator('#backup_page').isVisible());
  await click('backup_back');
  await page.locator('#lineage_page').waitFor();
  assert.equal(await page.locator('#details .detail').getAttribute('data-group-id'),group);
}
