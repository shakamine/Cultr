import assert from 'node:assert/strict';

const markdown = [
  '# Weekly summary',
  'Both groups have **recent** observations. The values are *estimates*.',
  '', '## Latest readings',
  '| Group | Confluence | Observed | Passage | Vessels | Status |',
  '| :--- | ---: | --- | ---: | ---: | --- |',
  '| H11 | 65% | Monday | 3 | 2 | Active |',
  '| H13 | 50% | Tuesday | 4 | 1 | Active |',
  '', '### Notes', '- H11 was observed first.', '- H13 was observed next.',
  '', '#### Timeline', '1. Monday', '2. Tuesday',
  '', '##### Field', 'Use `group_id`.',
  '', '###### Example', '```text', 'H11 < H13', '**literal**', '```',
  '', '<img src="/ask-markdown-html"> <button data-ask-group="fake">History</button>',
  '', '[History](/ask-markdown-link) ![Chart](/ask-markdown-image)'
].join('\n');
const repeat = 'Repeat this text.\n'+markdown;

async function checkMarkdown(panel) {
  const bubble = panel.locator('.ask-turn .ask-bubble');
  assert.equal(await bubble.textContent(),repeat);
  assert.equal(await bubble.locator('*').count(),0);
  const answer = panel.locator('.ask-answer');
  const texts = selector => answer.locator(selector).allTextContents();
  for (const level of [1,2,3,4,5,6])
    assert.equal(await answer.locator('h'+level).count(),1);
  assert.deepEqual(await texts('strong'),['recent']);
  assert.deepEqual(await texts('em'),['estimates']);
  assert.deepEqual(await texts('ul li'),['H11 was observed first.','H13 was observed next.']);
  assert.deepEqual(await texts('ol li'),['Monday','Tuesday']);
  assert.deepEqual(await texts('p code'),['group_id']);
  assert.equal((await answer.locator('pre code').textContent()).trim(),'H11 < H13\n**literal**');
  assert.deepEqual(await texts('.ask-table table thead th'),
    ['Group','Confluence','Observed','Passage','Vessels','Status']);
  assert.deepEqual(await texts('.ask-table table tbody td:nth-child(2)'),['65%','50%']);
  assert.equal(await answer.locator('a,img,button,[href],[src],[data-ask-group]').count(),0);
  assert.ok(await panel.evaluate(el => [el,el.querySelector('#ask_scroll')].every(
    box => box.scrollWidth<=box.clientWidth+1)));
  await answer.evaluate(el=>el.scrollIntoView({block:'start'}));
}

// Use the same controls a reader sees, including the History link on a phone.
export async function exerciseChat(page,log,screenshot,local,remote) {
  const click = name => page.click('#ask_' + name);
  const panel = page.locator('#ask_panel');
  const answers = panel.locator('.ask-answer');
  const saved = panel.locator('[data-ask-chat]');
  const chats = () => page.evaluate(() => localStorage.getItem('cultr.ai.chats.'+location.pathname));
  const model = () => page.inputValue('#ask_model');
  const ask = async text => {
    await page.fill('#ask_prompt',text);
    await click('send');
    await answers.first().waitFor();
  };
  const selectGroup = async label => {
    const card = page.locator('#current_table [data-culture-id]').filter({hasText:label});
    const id = await card.getAttribute('data-culture-id');
    await card.click();
    await page.locator(`#details .detail[data-group-id="${id}"]`).waitFor();
    return id;
  };
  const question = 'When was this group last observed?';
  const id = await selectGroup('H11');
  await click('open');
  const recording = panel.getByRole('img',{name:'Server logging on'});
  const banner = panel.getByRole('note',{name:'Server logging'});
  const tip = page.locator('#cultr_tooltip');
  await recording.waitFor();
  await banner.waitFor();
  const loggingText = await recording.getAttribute('aria-description');
  assert.match(loggingText,/to help improve AI responses/i);
  assert.match(loggingText,/questions, replies and search arguments/);
  assert.ok((await banner.innerText()).includes(loggingText));
  await page.setViewportSize({width:320,height:700});
  assert.ok(await panel.locator('header').evaluate(h=>h.scrollWidth<=h.clientWidth+1));
  assert.ok(await banner.evaluate(b=>b.scrollWidth<=b.clientWidth+1));
  await screenshot('chat-logging-phone');
  await page.setViewportSize({width:1280,height:720});
  await page.focus('#ask_new');
  await page.keyboard.press('Shift+Tab');
  await tip.waitFor();
  assert.equal(await tip.innerText(),loggingText);
  await page.keyboard.press('Escape');
  await screenshot('chat-logging-desktop');
  await banner.getByRole('button',{name:'Dismiss'}).click();
  assert.ok(await banner.isHidden());
  await recording.hover();
  await tip.waitFor();
  assert.equal(await tip.innerText(),loggingText);
  await screenshot('chat-logging-tooltip');
  await page.keyboard.press('Escape');
  assert.ok(await tip.isHidden() && await panel.isVisible());
  await page.selectOption('#ask_model',local);
  await panel.locator('.help-open').click();
  await page.locator('#help_page[open][data-chapter="ask"]').waitFor();
  await page.click('#help_back');
  await screenshot('chat-welcome');
  await ask(question);
  assert.match(await answers.first().innerText(),/H11 was last observed .*65%/);
  const chatHistory = panel.getByRole('button',{name:'Chat history',exact:true});
  const groupHistory = panel.getByRole('button',{name:'H11',exact:true});
  assert.equal(await panel.locator('[data-ask-group]').count(),1);
  assert.equal(await groupHistory.getAttribute('data-ask-group'),id);
  assert.ok(await chatHistory.locator('svg[aria-hidden="true"]').isVisible());
  assert.ok(await groupHistory.locator('svg[aria-hidden="true"]').isVisible());
  assert.ok((await panel.boundingBox()).x>0);
  await screenshot('chat-desktop');
  await page.setViewportSize({width:375,height:667});
  await screenshot('chat-phone-single');
  await page.setViewportSize({width:1280,height:720});
  await page.click('.display-options > summary');
  await page.click('#theme_choice [data-mode="dark"]');
  await page.click('.display-options > summary');
  await screenshot('chat-dark');
  await page.click('.display-options > summary');
  await page.click('#theme_choice [data-mode="light"]');
  await page.click('.display-options > summary');
  await click('expand');
  await page.locator('#ask_panel.is-full').waitFor();
  await screenshot('chat-full');
  await click('expand');
  await page.locator('#ask_panel:not(.is-full)').waitFor();
  await click('close');

  // Trying another model reuses the original question and group, even after
  // navigating to H13. Approval for a profile cannot authorize a direct model.
  await page.click('#back_to_cultures');
  await selectGroup('H13');
  await click('open');
  assert.ok(await banner.isHidden() && await recording.isVisible());
  const start = (await log('/requests')).length;
  await click('alternate');
  await page.selectOption('#ask_other',remote);
  await click('try');
  await page.locator('#ask_confirm').waitFor();
  assert.equal((await log('/requests')).length,start);
  await screenshot('chat-confirm');
  await click('confirm');
  await answers.nth(1).waitFor();
  assert.match(await answers.nth(1).innerText(),/latest observation for H11 .*65%/);
  await click('retry');
  await answers.nth(2).waitFor();
  assert.equal(await answers.nth(2).innerText(),await answers.nth(1).innerText());
  assert.deepEqual((await log('/requests')).slice(start),Array(4).fill('good'));
  assert.equal(await model(),local);
  assert.match(await answers.first().innerText(),/H11 was last observed/);
  assert.doesNotMatch(await chats(),/last_confluence_pct|last_observed_at|tool_calls/);

  const openHistory = async () => {
    await panel.locator(`[data-ask-group="${id}"]`).last().click();
    await page.locator(`#source_records [data-history-id="${id}"]`).waitFor();
    assert.ok(await panel.isVisible());
  };
  const closeHistory = async () => {
    await page.locator('#shiny-modal').getByRole('button',{name:'Close',exact:true}).last().click();
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  };
  // A full-screen chat yields space to History. The H11 reference takes
  // precedence over the selected H13, even for a draft started before clicking.
  await click('expand');
  await page.fill('#ask_prompt',question);
  await openHistory();
  const record = await page.locator('#source_records').boundingBox();
  assert.ok(record.x+record.width <= (await panel.boundingBox()).x);
  assert.equal(await page.inputValue('#ask_prompt'),question);
  await page.click('#ask_prompt');
  assert.equal(await page.evaluate(()=>document.activeElement.id),'ask_prompt');
  await click('send');
  await answers.nth(3).waitFor();
  assert.match(await answers.nth(3).innerText(),/H11 was last observed .*65%/);
  await screenshot('chat-history-desktop');
  await closeHistory();

  await page.setViewportSize({width:375,height:667});
  assert.ok(await panel.evaluate(el => el.scrollWidth<=el.clientWidth+1 && el.offsetWidth===innerWidth));
  await page.waitForFunction(()=>document.getElementById('ask_retry').getBoundingClientRect().bottom <=
    document.getElementById('ask_composer').getBoundingClientRect().top);
  await screenshot('chat-phone');
  await page.fill('#ask_prompt','A follow-up');
  await openHistory();
  const phoneRecord = await page.locator('#source_records').boundingBox();
  assert.ok(phoneRecord.y < (await panel.boundingBox()).y);
  await screenshot('chat-history-link');
  await click('return');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  assert.equal(await page.inputValue('#ask_prompt'),'A follow-up');
  await openHistory();
  await closeHistory();
  await click('close');

  // A History action must leave Backup even if Backup would return to Plans.
  for (const [tab,view,attr] of [['cultures','lineage','data-selected-id'],['plans','compare','data-series']]) {
    if (tab==='plans') await page.setViewportSize({width:1280,height:720});
    await page.click('#tab_'+tab);
    // Returning from a group restores keyboard focus before opening Options.
    if (tab==='cultures') await page.locator('#inventory_page :focus').waitFor();
    await page.click('.display-options > summary');
    await page.click('#backup_open');
    await page.locator('#backup_page').waitFor();
    await click('open');
    await openHistory();
    if (tab==='plans') {
      await page.fill('#ask_prompt','Which page is open?');
      await click('send');
      await answers.filter({hasText:/^history$/}).waitFor();
    }
    await page.click(`#source_records [data-${view}-id="${id}"]`);
    await page.locator(`#${view}_page [${attr}="${id}"]`).waitFor();
    assert.ok(await page.locator('#backup_page').isHidden());
    assert.equal(await page.locator('.workspace-nav [aria-current=page]').getAttribute('id'),'tab_cultures');
    await click('close');
    await page.click('#back_to_cultures');
    await page.locator('#inventory_page').waitFor();
  }
  await page.setViewportSize({width:375,height:667});
  await click('open');
  await answers.nth(2).waitFor();
  await click('new');
  assert.equal(await answers.count(),0);
  const truncated = 'Show the full list.';
  const warning = panel.locator('.ask-warning').filter({hasText:'output limit'});
  await ask(truncated);
  await warning.waitFor();
  assert.equal(await panel.getAttribute('data-unsaved'),null);
  await page.reload();
  await page.locator('#inventory_title h1').waitFor();
  await click('open');
  await banner.getByRole('button',{name:'Never show again'}).click();
  assert.ok(await banner.isHidden() && await recording.isVisible());
  await click('history');
  await saved.nth(1).waitFor();
  await screenshot('chat-saved-phone');
  await saved.filter({hasText:truncated}).click();
  await warning.waitFor();
  await click('history');
  await saved.filter({hasText:question}).click();
  await answers.nth(2).waitFor();
  assert.equal(await model(),local);

  // Turning off history preserves older chats, but a private exchange must
  // never enter browser storage, even after history is enabled again.
  await click('history');
  const original = await chats();
  await page.uncheck('#ask_remember');
  await panel.getByText(/Server logging stays on/).waitFor();
  await click('back');
  await ask('Private question');
  assert.equal(await answers.first().innerText(),'Private reply');
  await click('close');
  assert.notEqual(await panel.getAttribute('data-unsaved'),null);
  await click('open');
  assert.equal(await answers.first().innerText(),'Private reply');
  assert.equal(await chats(),original);
  await page.reload();
  await page.locator('#inventory_title h1').waitFor();
  await click('open');
  assert.doesNotMatch(await panel.innerText(),/Private reply/);
  assert.ok(await banner.isHidden() && await recording.isVisible());
  await click('history');
  assert.equal(await page.isChecked('#ask_remember'),false);
  await page.check('#ask_remember');
  assert.equal(await chats(),original);
  page.once('dialog',d=>d.accept());
  await panel.locator('[data-ask-delete]').first().click();
  assert.equal(await saved.count(),1);
  page.once('dialog',d=>d.accept());
  await click('delete_all');
  assert.equal(await saved.count(),0);
  assert.equal(JSON.parse(await chats() || '[]').length,0);

  // The fixture repeats the prompt verbatim. Only the reply should be formatted,
  // including when the browser rebuilds the chat from the original text.
  const requests = [];
  const inspect = req => { if (req.url().includes('/ask-markdown-')) requests.push(req.url()); };
  page.on('request',inspect);
  await page.setViewportSize({width:1280,height:720});
  await click('new');
  await ask(repeat);
  assert.equal(JSON.parse(await chats())[0].turns[0].answer,markdown);
  await checkMarkdown(panel);
  await screenshot('chat-markdown');
  await page.setViewportSize({width:375,height:667});
  await page.reload();
  await page.locator('#inventory_title h1').waitFor();
  await click('open');
  await click('history');
  await saved.click();
  await checkMarkdown(panel);
  assert.ok(await panel.locator('.ask-table').evaluate(el =>
    el.scrollWidth>el.clientWidth && ['auto','scroll'].includes(getComputedStyle(el).overflowX)));
  await screenshot('chat-markdown-phone');
  page.off('request',inspect);
  assert.deepEqual(requests,[]);
  await click('new');
  await page.selectOption('#ask_model',local);
  await ask('How do I rename a group?');
  const topic = panel.locator('.ask-links .help-open[data-help="split"]');
  assert.equal(await topic.innerText(),'Regroup');
  await screenshot('chat-help-phone');
  await topic.click();
  await page.locator('#help_page[open][data-topic="split"]').waitFor();
  await page.click('#help_back');
  await click('history');
  await saved.filter({hasText:'How do I rename'}).click();
  await topic.waitFor();
  assert.doesNotMatch(await chats(),/Earlier names stay reserved/);
  await click('close');
  await page.setViewportSize({width:320,height:640});
  assert.ok(await page.locator('.mast-inner').evaluate(el=>el.getBoundingClientRect().right<=innerWidth &&
    el.querySelector('#help_open').getBoundingClientRect().right<=innerWidth));
  await page.setViewportSize({width:1280,height:720});
  console.log('PASS: visible chat, Markdown, model retry, History navigation, phone layout, private mode and chat deletion.');
}
