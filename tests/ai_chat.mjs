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
  // Resizing dismisses tooltips. Let the browser deliver that event before Tab.
  await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(resolve)));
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
  const duration = panel.locator('.ask-duration');
  const firstTime = await duration.first().innerText();
  assert.match(firstTime,/· <?\d+\.\d s/);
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
  assert.equal(await page.textContent('#ask_elapsed'),'');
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
  assert.equal(await duration.count(),await answers.count());
  assert.equal(await duration.first().innerText(),firstTime);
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
  // Register group hides its date controls when the form first opens.
  await page.click('#new_group');
  await page.locator('#start_unknown:checked').waitFor();
  await page.click('#ask_form');
  await panel.getByRole('button',{name:'Back to form'}).click();
  await page.locator('#shiny-modal').getByRole('button',{name:'Cancel',exact:true}).click();
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await page.setViewportSize({width:1280,height:720});
  console.log('PASS: visible chat, Markdown, model retry, History navigation, phone layout, private mode and chat deletion.');
  await selectGroup('H11');
  await exerciseFormChat(page,screenshot,local,remote,selectGroup);
}

async function openReview(page) {
  await page.click('#ask_review summary');
  // The native details toggle renders the fields after the click.
  await page.locator('#ask_values dt').first().waitFor();
}

async function exerciseFormChat(page,screenshot,local,remote,selectGroup) {
  const chat = page.locator('#ask_panel');
  const modal = page.locator('#shiny-modal');
  const label = page.locator('#retained_label');
  const question = page.locator('#ask_prompt');
  const draft = 'unsent-form-value';
  const ask = async text => {
    const replies = chat.locator('.ask-answer');
    const next = replies.nth(await replies.count());
    await question.fill(text);
    await page.click('#ask_send');
    await next.waitFor();
    return next.innerText();
  };
  const alongside = async selector => {
    const rect = await page.locator(selector).boundingBox();
    assert.ok(rect.x>=0 && rect.x+rect.width<=(await chat.boundingBox()).x+1,selector);
  };
  await page.click('.more-actions > summary');
  await page.click('#action_split_group');
  const hasEdits = () => modal.locator('.record-form').evaluate(f=>f.hasUnsavedEntries());
  await label.waitFor();
  assert.equal(await hasEdits(),false);
  await page.fill('#note','private-form-note');
  assert.equal(await hasEdits(),true);
  await label.fill(draft);
  await page.locator('#performed_by').evaluate(input=>{ input.value='private-operator'; });
  await modal.locator('#ask_form').click();
  await alongside('.modal-dialog');
  const include = chat.locator('#ask_include'), extras = chat.locator('#ask_sensitive');
  const fields = chat.locator('#ask_values');
  assert.ok(await include.isChecked());
  await openReview(page);
  await fields.getByText(draft).waitFor();
  assert.doesNotMatch(await fields.innerText(),/private-/);
  await label.fill('H11 revised');
  await fields.getByText('H11 revised').waitFor();
  await label.fill(draft);
  await fields.getByText(draft).waitFor();
  await screenshot('form-review');
  assert.equal(await ask('What fields are attached?'),'Regroup only.');
  await openReview(page);
  await extras.check();
  assert.match(await fields.innerText(),/private-form-note/);
  assert.equal(await ask('What fields are attached?'),'Regroup with extras.');
  assert.ok(!await extras.isChecked());
  const retry = chat.locator('.ask-answer').nth(await chat.locator('.ask-answer').count());
  await page.click('#ask_retry');
  assert.equal(await retry.innerText(),'No form.');
  await include.uncheck();
  assert.equal(await ask('What fields are attached?'),'No form.');
  await include.check();
  assert.equal(await ask('What else do I need to enter?'),'Review the proposed group label before saving.');
  assert.match(await ask('When was this group last observed?'),/H11 was last observed/);
  const link = chat.locator('[data-ask-group]').last();
  assert.ok(await link.isDisabled());
  await question.fill('Unsent question');
  await label.click();
  assert.equal(await label.inputValue(),draft);
  await screenshot('form-chat');
  await chat.locator('[data-help="split"]').last().click();
  await page.locator('#help_page[open][data-topic="split"]').waitFor();
  assert.ok(await page.isDisabled('#help_page .brand'));
  await page.click('#help_back');
  // A record Preview writes a durable draft. Keep this read-only check on the form.
  await page.click('#ask_expand');
  assert.ok(await modal.evaluate(el=>el.inert));
  await question.press('Escape');
  assert.ok(await chat.isHidden());
  assert.ok(!await modal.evaluate(el=>el.inert));
  await page.setViewportSize({width:375,height:667});
  await screenshot('form-phone');
  await page.click('#ask_form');
  assert.equal(await question.inputValue(),'Unsent question');
  assert.equal((await chat.boundingBox()).width,375);
  await screenshot('form-chat-phone');
  await chat.getByRole('button',{name:'Back to form'}).click();
  assert.equal(await label.inputValue(),draft);
  await page.setViewportSize({width:1280,height:720});

  // Changing forms during external approval cannot replace the pending attachment.
  await page.click('#ask_form');
  await page.selectOption('#ask_model',remote);
  await question.fill('What fields are attached?');
  await page.click('#ask_send');
  await chat.locator('#ask_confirm').waitFor();
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});
  await page.click('#details .more-actions > summary');
  await page.click('#action_end');
  await modal.locator('#quantity').fill('1');
  assert.ok(await chat.locator('#ask_share').isHidden());
  assert.match(await chat.locator('#ask_destination').innerText(),/Regroup.*H11/);
  const confirmed = chat.locator('.ask-answer').nth(await chat.locator('.ask-answer').count());
  await page.click('#ask_confirm');
  assert.equal(await confirmed.innerText(),'Regroup only.');
  await page.selectOption('#ask_model',local);
  await openReview(page);
  const quantity = fields.locator('dt:has-text("Number of dishes") + dd');
  assert.equal(await quantity.innerText(),'1');
  await modal.locator('#quantity-limit').click();
  assert.equal(await quantity.innerText(),'2');
  assert.equal(await ask('What fields are attached?'),'End with 2 dishes.');
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});
  assert.ok(await link.isEnabled());
  await page.click('#details [data-schedule]');
  await page.click('#pe-advanced');
  const plan = page.locator('#plan_dialog');
  await plan.locator('#pe-name').fill(draft);
  await plan.locator('[name=kind]').selectOption('task');
  await plan.locator('[name=title]').fill('Unfinished task');
  await alongside('#plan_dialog');
  assert.ok(await plan.locator('.pe-live').isHidden());
  assert.equal(await ask('Which page is open?'),'history');
  // Send disappears while the question is pending. Neither that focus change
  // nor selecting reply text should let Escape discard the underlying draft.
  for (const target of ['send','reply','dialog']) {
    if (target==='reply') await chat.locator('.ask-answer').last().dblclick();
    if (target==='dialog') await plan.focus();
    await page.keyboard.press('Escape');
    await chat.waitFor({state:'hidden'});
    assert.equal(await plan.locator('#pe-name').inputValue(),draft);
    assert.equal(await plan.locator('[name=title]').inputValue(),'Unfinished task');
    await plan.locator('#ask_form').click();
  }
  await screenshot('schedule-chat');
  await plan.locator('[name=kind]').selectOption('observe');
  await plan.locator('[name=group]').selectOption({label:'H13'});
  await include.uncheck();
  assert.match(await ask('When was this group last observed?'),/H11 was last observed .*65%/);
  await include.check();
  assert.match(await ask('When was this group last observed?'),/H13 was last observed .*59%/);
  await plan.locator('[name=group]').selectOption('new');
  await plan.locator('[name=planned_label]').fill('New draft');
  await openReview(page);
  assert.match(await plan.locator('.pe-label-status').innerText(),/Label available/);
  await fields.getByText('Item 1 · Planned group label',{exact:true}).waitFor();
  await plan.locator('[name=notes]').fill('private-form-note');
  await page.click('#pe-preview');
  assert.equal(await ask('What fields are attached?'),'Schedule only.');
  await plan.locator('#pe-back').click();
  assert.ok(await chat.isVisible());
  await page.setViewportSize({width:1680,height:900});
  await plan.locator('.pe-live').waitFor();
  await alongside('#plan_dialog');
  // Escape must return to the draft even when the dialog itself has focus.
  await page.click('#ask_expand');
  await page.click('#ask_title');
  await page.keyboard.press('Escape');
  await chat.waitFor({state:'hidden'});
  assert.equal(await plan.locator('#pe-name').inputValue(),draft);
  await plan.locator('#ask_form').click();
  await page.setViewportSize({width:375,height:667});
  await page.click('#ask_title');
  await page.keyboard.press('Escape');
  await chat.waitFor({state:'hidden'});
  assert.equal(await page.inputValue('#pe-name'),draft);
  await screenshot('schedule-phone');
  await plan.locator('#ask_form').click();
  await openReview(page);
  await fields.getByText(draft).waitFor();
  await screenshot('schedule-phone-review');
  await page.click('#ask_close');
  assert.ok(await plan.isVisible());
  await page.click('#pe-cancel');
  await plan.waitFor({state:'hidden'});
  await page.setViewportSize({width:1280,height:720});
  await page.click('#ask_open');
  await chat.waitFor();
  assert.ok(await page.isHidden('#ask_share'));
  assert.doesNotMatch(await page.evaluate(()=>JSON.stringify(localStorage)),/private-form-note|unsent-form-value|private-operator/);
  await page.click('#ask_close');
  await checkRecordFields(page,ask);
  await checkConditionalFields(page,ask,local,remote);
  await checkDestinations(page,ask);
  await page.click('#back_to_cultures');

  // A regular record can also open on top of a page with no selected group.
  await page.locator('#current_table .culture-card').filter({hasText:'H13'}).locator('[data-quick-action=passage]').click();
  await modal.locator('#ask_form').click();
  assert.match(await ask('When was this group last observed?'),/H13 was last observed .*59%/);
  await page.click('#ask_close');
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});

  await selectGroup('H13');
  await checkScheduleGroup(page,ask);
  await page.click('#back_to_cultures');

  // Reused notes and their duplicates need opt-in, even when Copy notes is off.
  await selectGroup('U01');
  await page.click('#details .history-plan-toggle');
  await page.check('#details [data-event-kind=note] .history-select');
  await page.click('#details .history-create-schedule');
  await plan.locator('#pe-details').click();
  await plan.locator('.pe-duplicate').click();
  await plan.locator('#pe-another').click();
  await plan.locator('[name=kind]').last().selectOption('task');
  await plan.locator('[name=title]').last().fill('Ordinary task');
  await plan.locator('#ask_form').click();
  await openReview(page);
  assert.doesNotMatch(await fields.innerText(),/Images filed/);
  assert.equal(await ask('What fields are attached?'),'Ordinary task only.');
  await openReview(page);
  await extras.check();
  assert.equal(await fields.getByText('Images filed under U01.').count(),2);
  assert.equal(await ask('What fields are attached?'),'Both note titles and ordinary task.');
  await page.click('#ask_close');
  await plan.locator('#pe-cancel').click();
  await plan.waitFor({state:'hidden'});
  await page.click('#details .history-plan-close');

  // Record now switches from a native dialog to a Shiny modal.
  await page.click('#tab_plans');
  await page.locator('#plans_view .pv-open').filter({hasText:'H13'}).first().click();
  for (const action of ['Postpone from here','Change group','Link existing record','Cancel item']) {
    await plan.locator('#plan_more').click();
    await plan.getByRole('button',{name:action,exact:true}).click();
    const back = plan.getByRole('button',{name:'Back',exact:true});
    await back.waitFor();
    await plan.locator('#ask_form').click();
    await chat.waitFor();
    assert.ok(await chat.locator('#ask_share').isHidden());
    await page.click('#ask_close');
    await back.click();
  }
  await plan.getByRole('button',{name:'Record now'}).click();
  await modal.locator('#ask_form').click();
  await alongside('.modal-dialog');
  assert.equal(await ask('Which page is open?'),'plans');
  await page.click('#ask_close');
  await page.setViewportSize({width:375,height:667});
  await modal.locator('#ask_form').click();
  await openReview(page);
  assert.match(await chat.locator('#ask_form_title').innerText(),/Observe.*H13/);
  await chat.getByRole('button',{name:'Back to form'}).click();
  assert.ok(!await modal.evaluate(el=>el.inert));
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});
  await page.setViewportSize({width:1280,height:720});
  await page.click('#tab_cultures');
  await page.locator('#inventory_page').waitFor();
  console.log('PASS: form approval, Max, schedule drafts, plan actions, reused notes and Record now on desktop and phone.');
}

async function checkScheduleGroup(page,ask) {
  const plan = page.locator('#plan_dialog');
  const latest = 'When was this group last observed?';
  await page.click('#details .history-plan-toggle');
  await page.click('#ask_open');
  assert.match(await ask(latest),/H13 was last observed .*59%/);
  await page.click('#ask_close');
  await page.locator('#details [data-event-kind=observe]').filter({hasText:'24%'}).first().locator('.history-select').check();
  await page.click('#details .history-create-schedule');
  await plan.locator('#ask_form').click();
  await openReview(page);
  assert.equal(await page.locator('#ask_values dt:has-text("Item 1 · Group") + dd').innerText(),'H11');
  assert.match(await ask(latest),/H11 was last observed .*65%/);
  await plan.locator('#pe-details').click();
  await plan.locator('.pe-duplicate').click();
  assert.match(await ask(latest),/H11 was last observed .*65%/);
  const group = plan.locator('[name=group]').last();
  await group.selectOption({label:'H13'});
  assert.equal(await ask(latest),'Which group do you mean?');
  await group.selectOption('');
  assert.equal(await ask(latest),'Which group do you mean?');

  await group.selectOption({label:'H11'});
  await plan.locator('[name=kind]').last().selectOption('freeze');
  await plan.locator('.pe-row-header .pe-remove').first().click();
  await openReview(page);
  const mode = page.locator('#ask_values dt:has-text("Item 1 · Contents per vial") + dd');
  assert.equal(await mode.innerText(),'Cell count');
  await plan.locator('.pe-vial-mode input[value=wells]').check();
  assert.equal(await mode.innerText(),'Well equivalents');
  assert.equal(await ask('What fields are attached?'),'Freeze by well equivalents.');
  await plan.locator('#pe-preview').click();
  assert.match(await ask(latest),/H11 was last observed .*65%/);
  await page.click('#ask_close');
  await plan.locator('#pe-cancel').click();
  await plan.waitFor({state:'hidden'});
  await page.click('#details .history-plan-close');
  console.log('PASS: schedule group changes, ambiguous sources, Freeze fields after removal and Preview.');
}

async function checkConditionalFields(page,ask,local,remote) {
  const modal = page.locator('#shiny-modal');
  const include = page.locator('#ask_include');
  await page.click('#action_passage');
  await modal.locator('#dest_1_label').fill('unsent-form-value');
  await modal.locator('#ask_form').click();
  // External questions were approved earlier in this session.
  await page.selectOption('#ask_model',remote);
  await include.uncheck();
  await modal.locator('#dest_1_mode input[value=live_cells]').check();
  await modal.locator('#dest_1_cells').waitFor();
  assert.ok(!await include.isChecked());
  assert.equal(await ask('What fields are attached?'),'No form.');
  await modal.locator('#include_freeze').check();
  await modal.locator('#include_freeze').uncheck();
  await page.click('#ask_close');
  await modal.locator('#ask_form').click();
  assert.ok(!await include.isChecked());
  assert.equal(await ask('What fields are attached?'),'No form.');
  await page.click('#ask_close');
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});

  // A new record starts with Include form on. Switching the same draft
  // into a new modal must preserve the operator's subsequent opt-out.
  await page.click('#details .more-actions > summary');
  await page.click('#action_freeze');
  await modal.locator('#label').fill('unsent-form-value');
  await modal.locator('#ask_form').click();
  assert.ok(await include.isChecked());
  await include.uncheck();
  await page.fill('#ask_prompt','What fields are attached?');
  await page.click('#freeze_to_passage');
  await modal.locator('#include_freeze:checked').waitFor();
  assert.equal(await modal.locator('#label').inputValue(),'unsent-form-value');
  assert.equal(await page.inputValue('#ask_prompt'),'What fields are attached?');
  assert.equal(await page.inputValue('#ask_model'),remote);
  assert.ok(!await include.isChecked());
  assert.equal(await ask('What fields are attached?'),'No form.');
  await page.selectOption('#ask_model',local);
  await page.click('#ask_close');
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});
  console.log('PASS: external opt-out survives conditional fields, reopening chat and switching the same draft.');
}

async function checkRecordFields(page,ask) {
  const modal = page.locator('#shiny-modal');
  const fields = page.locator('#ask_values');
  await page.click('#details .more-actions > summary');
  await page.click('#action_treat');
  await modal.locator('#ask_form').click();
  await openReview(page);
  await modal.locator('.confluence-number').fill('62');
  await fields.getByText('62%').waitFor();
  await modal.locator('#confluence_pct').press('Enter');
  await fields.getByText('60%').waitFor();
  await page.click('#ask_close');
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});

  // H11 stays open underneath the active H13 draft.
  await page.click('#feed');
  await modal.locator('.quick-tabs button').filter({hasText:'H13'}).click();
  await page.click('.quick-details > summary');
  await page.fill('#note','private-form-note');
  await modal.locator('#ask_form').click();
  assert.match(await ask('When was this group last observed?'),/H13 was last observed .*59%/);
  await openReview(page);
  assert.doesNotMatch(await fields.innerText(),/Keep as note|private-form-note/);
  assert.equal(await ask('What fields are attached?'),'No note fields.');
  await openReview(page);
  await page.check('#ask_sensitive');
  const keep = fields.locator('dt:has-text("Keep as note") + dd');
  assert.equal(await keep.innerText(),'No');
  await modal.locator('#keep_note').check();
  assert.equal(await keep.innerText(),'Yes');
  assert.equal(await ask('What fields are attached?'),'Standalone note.');
  await page.click('#ask_close');
  await page.click('#quick_cancel');
  await modal.getByRole('button',{name:'Discard',exact:true}).click();
  await modal.waitFor({state:'detached'});
  console.log('PASS: keyboard slider review, active group lookup and opt-in standalone notes.');
}

async function checkDestinations(page,ask) {
  const modal = page.locator('#shiny-modal');
  await page.click('#action_passage');
  for (const [id,amount] of [[2,'3'],[3,'5']]) {
    await page.click('#add_output');
    await page.fill('#dest_'+id+'_quantity',amount);
  }
  await page.click('#destination_tabs a[data-value="1"]');
  await page.click('#remove_output');
  await modal.locator('#dest_1_label').waitFor({state:'detached'});
  await modal.locator('#ask_form').click();
  assert.ok(await page.isChecked('#ask_include'),'A new form starts with its own attachment setting.');
  await openReview(page);
  const labels = page.locator('#ask_values dt').filter({hasText:'Number of dishes'});
  assert.deepEqual(await labels.allTextContents(),['Destination 1 · Number of dishes','Destination 2 · Number of dishes']);
  assert.equal(await ask('What fields are attached?'),'Two destinations.');
  await page.click('#ask_close');
  await modal.getByRole('button',{name:'Cancel',exact:true}).click();
  await modal.waitFor({state:'detached'});

  await page.click('#details [data-schedule]');

  await page.click('#pe-advanced');
  const plan = page.locator('#plan_dialog');
  await plan.locator('[name=kind]').selectOption('passage');
  await plan.locator('.pe-add-output').click();
  for (const [i,label] of ['Alpha','Beta'].entries()) {
    const row = plan.locator('.pe-amount-output').nth(i);
    await row.locator('[name=destination_label]').fill(label);
    await row.locator('[name=amount_quantity]').fill(i===0?'2':'4');
  }
  await plan.locator('#ask_form').click();
  assert.equal(await ask('What fields are attached?'),'Two planned destinations.');
  await page.click('#ask_close');
  await page.keyboard.press('Escape');
  await plan.waitFor({state:'hidden'});
  console.log('PASS: destination order after removal and distinct planned labels and quantities.');
}
