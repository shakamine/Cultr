// Run on the private synthetic G01 fixture via tests/browser.mjs.
import assert from 'node:assert/strict';

export async function exerciseGrid({page, click, fill, set, change, until, evaluate, save, tap, screenshot, openGroup}) {
  const el = selector => 'document.querySelector(' + JSON.stringify(selector) + ')';
  const visible = selector => '!!' + el(selector) + '?.getClientRects().length';
  const cards = '#current_table .culture-grid .culture-card';
  const pressed = mode => visible('#culture_view button[data-view=' + mode + '][aria-pressed=true]');
  const detail = el('#details .detail') + '?.dataset.groupId';
  const heading = el('#details .detail-head') + '.innerText';
  const ids = `Array.from(document.querySelectorAll('#current_table [data-culture-id]'), b=>b.dataset.cultureId)`;
  const ordered = expected => ids + '.join() === ' + JSON.stringify(expected.join());
  const selected = id => visible('#current_table .chosen [data-culture-id="' + id + '"]');
  async function back() {
    await tap('#back_to_cultures');
    await page.locator('#current_table').waitFor();
  }
  async function view(mode) {
    await tap('#culture_view button[data-view=' + mode + ']');
    await until(pressed(mode) + ' && ' + visible(mode === 'grid' ? cards : '#current_table tbody tr'),
      'active ' + mode + ' view');
    assert.equal(await page.locator('#culture_view [aria-pressed=true]').count(),1);
  }
  async function checkCardMenu(label,actions,ongoing=true) {
    const more = page.getByRole('button',{name:'More actions for '+label,exact:true});
    const menu = page.locator('#card_menu');
    const modal = page.locator('#shiny-modal');
    await more.click();
    await menu.waitFor();
    assert.equal(await menu.locator('strong').textContent(),label);
    assert.ok(await menu.locator('.card-menu-head [data-schedule]').isVisible());
    assert.equal(await menu.getByRole('button',{name:'End treatment'}).isVisible(),ongoing);
    assert.ok(await menu.evaluate(el=>{
      const r=el.getBoundingClientRect();
      const button=document.querySelector('.card-more[aria-expanded=true]').getBoundingClientRect();
      return r.left>=0 && r.top>=0 && r.right<=innerWidth && r.bottom<=innerHeight &&
        (r.bottom<=button.top || r.top>=button.bottom) && el.scrollWidth<=el.clientWidth+1;
    }),'menu fits the viewport');
    await screenshot('more-actions-'+label);
    await page.keyboard.press('Escape');
    assert.ok(await menu.isHidden());
    assert.ok(await more.evaluate(el=>el===document.activeElement));
    await more.click();
    await page.mouse.click(3,3);
    assert.ok(await menu.isHidden());
    await more.click();
    await menu.getByRole('button',{name:'Schedule',exact:true}).click();
    const editor = page.locator('#plan_dialog[open]');
    assert.equal(await editor.locator('.pe-row [name=group]').inputValue(),await more.getAttribute('data-group-id'));
    assert.ok(await menu.isHidden());
    await editor.getByRole('button',{name:'Cancel',exact:true}).click();
    await editor.waitFor({state:'detached'});
    assert.ok(await more.evaluate(el=>el===document.activeElement));
    for (const name of actions) {
      await more.click();
      await menu.getByRole('button',{name,exact:true}).click();
      await modal.locator('.modal-title').filter({hasText:name+' · '+label}).waitFor();
      assert.ok(await menu.isHidden());
      assert.ok(await page.locator('#inventory_page').isVisible());
      await modal.getByRole('button',{name:'Cancel',exact:true}).click();
      await modal.waitFor({state:'detached'});
    }
  }
  async function checkLayout(width,height,name) {
    await page.setViewportSize({width,height});
    await until('window.innerWidth===' + width,'viewport width ' + width);
    await evaluate('window.scrollTo(0,0)');
    await tap('.display-options > summary');
    await until(visible('#cell_format'),'open cell count settings');
    // Hit-test the select as well as checking geometry. An overlapping toolbar
    // or clipped popover can leave a control in the DOM but unusable.
    const layout = await page.locator(cards).evaluateAll(tiles => {
      const format = document.getElementById('cell_format');
      const rect = format.getBoundingClientRect();
      const panel = document.querySelector('#current_table');
      const button = document.querySelector('.display-options > summary').getBoundingClientRect();
      const usable = [rect.left+5,rect.right-5].every(x =>
        [rect.top+5,rect.bottom-5].every(y => document.elementFromPoint(x,y) === format));
      return {
        usable: usable && rect.top>=button.bottom && rect.width>=160 && rect.height>0,
        fits: panel.scrollHeight <= panel.clientHeight+1 &&
          document.documentElement.scrollWidth <= document.documentElement.clientWidth+1 &&
          tiles.every(tile => tile.scrollWidth <= tile.clientWidth+1 &&
            tile.getBoundingClientRect().left >= -1 && tile.getBoundingClientRect().right <= innerWidth+1),
        columns: new Set(tiles.map(tile => Math.round(tile.getBoundingClientRect().left))).size
      };
    });
    assert.ok(layout.usable, name + ' Options select is unobstructed');
    assert.ok(layout.fits, name + ' grid fits the viewport');
    if (width>1000) assert.ok(layout.columns>1,'desktop grid has multiple columns');
    await fill('cell_format','grouped');
    assert.equal(await page.locator('#cell_format').inputValue(),'grouped');
    if (width===798) await screenshot('grid-options');
    await page.locator('#cell_format').press('Escape');
    await until('!' + el('.display-options') + '.open','closed Options');
    assert.equal(await evaluate('document.activeElement === ' + el('.display-options > summary')),true);
    if (process.env.CULTR_SCREENSHOTS) {
      await until('!document.querySelector(".shiny-notification")','save notifications cleared');
      await screenshot(name);
    }
    await openGroup('G03');
    assert.ok(await page.locator('#inventory_page').isHidden());
    assert.equal(await page.locator('#group_rail').isVisible(),width>=1024);
    assert.match(await page.locator('#observe').innerText(),/60%\s*Confluence/);
    await page.locator('#group_history[aria-current=page]').waitFor();
    const borders = await page.locator('.group-header :is(#feed, #action_passage, #action_note, .more-actions > summary)')
      .evaluateAll(buttons => buttons.map(button => getComputedStyle(button).borderTop));
    assert.equal(borders.length,4);
    assert.ok(borders.every(border => border === borders[0] && border.startsWith('1px solid rgb(')),
      name + ' all four group actions have matching visible borders');
    if (width===390 || width===1366) await screenshot(name+'-details');
    await tap('.more-actions > summary');
    await until(visible('#action_end'),'last menu item visible');
    const clipped = await page.locator('.culture-actions .btn').evaluateAll(buttons => buttons.flatMap(b=>{
      const r=b.getBoundingClientRect();
      return r.left>=0 && r.right<=innerWidth && b.scrollWidth<=b.clientWidth+1 ? [] :
        [{label:b.innerText,left:r.left,right:r.right,width:b.clientWidth,content:b.scrollWidth}];
    }));
    assert.deepEqual(clipped,[],name+' action labels and menu fit');
    if (width===320 || width===1366) await screenshot(name+'-actions');
    // The sticky History date must stay behind the expanded menu.
    await page.locator('#action_end').click({trial:true});
    await tap('.more-actions > summary');
    await back();
  }

  await until(pressed('grid') + ' && ' + visible(cards),'default grid');
  assert.ok(await page.locator('#group_page').isHidden());
  const g01 = await openGroup('G01');
  const historyIcon = page.locator('#details .history-kind .operation-icon').first();
  const tabIcons = page.locator('#tab_cultures .operation-icon:visible, #tab_plans .operation-icon:visible');
  assert.equal(await tabIcons.count(),2);
  assert.ok(await historyIcon.isVisible());
  assert.ok(await page.locator('#inline_icons').isChecked());
  await tap('.display-options > summary');
  await click('inline_icons');
  assert.equal(await tabIcons.count(),0);
  assert.ok(!await historyIcon.isVisible());
  await tap('.display-options > summary');
  await back();
  await view('list');
  await page.reload();
  await until(pressed('list') + ' && ' + visible('#current_table tbody tr'),'saved list preference');
  assert.equal(await openGroup('G01'),g01);
  assert.ok(!await page.locator('#inline_icons').isChecked());
  assert.ok(!await historyIcon.isVisible());
  assert.ok(await page.locator('#action_passage svg').isVisible(),'action buttons keep their icons');
  await tap('.display-options > summary');
  await click('inline_icons');
  await tap('.display-options > summary');
  assert.ok(await historyIcon.isVisible());
  assert.equal(await tabIcons.count(),2);
  const searchFill = 'getComputedStyle(document.getElementById("search")).backgroundColor';
  const idleFill = await evaluate(searchFill);
  const highlighted = searchFill + '!==' + JSON.stringify(idleFill);
  assert.match(await evaluate(heading),/P\?/);
  // Use the same local day as the fixture's observation. A feed without
  // a medium still moves Last feed. Only ongoing treatments stay visible.
  const conditions = [
    {kind:'feed', button:'feed', field:'medium', value:'', at:'2026-12-03T16:15:00Z'},
    {kind:'treat', button:'action_treat', field:'treatment', value:'Fixture alpha', at:'2026-12-03T17:45:00Z'},
    {kind:'treat', button:'action_treat', field:'treatment', value:'Fixture beta', at:'2026-12-03T18:15:00Z'}
  ];
  const recorded=[];
  const saveDirect = async () => {
    await click('save_record');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  };
  const headlines=`Array.from(document.querySelectorAll('#details .history-item'))
    .filter(row=>row.querySelector('.history-kind').textContent.trim()==='Treat')
    .map(row=>row.querySelector('.history-headline').textContent.trim())`;
  for (const c of conditions) {
    await click(c.button);
    if (c.kind==='treat') await page.locator('#ongoing').check();
    await fill(c.field,c.value);
    await set('#performed_day input','2026-12-03');
    await tap('#performed_mode > summary');
    await set('#performed_slot',c.at);
    await saveDirect();
    if (c.kind==='treat') {
      recorded.push(c.value+' · Started');
      await until(headlines+'.length==='+recorded.length,'independent treatment entries');
      assert.deepEqual(await evaluate(headlines),recorded,'one treatment per history headline');
    }
    await page.locator('#group_header time[datetime="'+c.at+'"]').waitFor();
  }
  const ages = await page.locator('#group_header .treatment-age').allInnerTexts();
  assert.equal(ages.length,2);
  assert.match(ages[0],/^Active · \d+ days?$|^Starts /);
  await tap('.more-actions > summary');
  await until(visible('#action_split_group'),'expanded More actions');
  for (const [id,label] of Object.entries({
    observe:'Observe',feed:'Feed',action_passage:'Passage',action_split_group:'Regroup',action_treat:'Treat',
    action_freeze:'Freeze',action_harvest_cells:'Harvest cells',action_harvest_supernatant:'Collect supernatant',
    action_note:'Note',action_end:'End'
  })) {
    const selector=id==='observe' ? '#observe .observation-link' : '.culture-actions #'+id;
    assert.equal((await page.locator(selector).innerText()).trim(),label);
    assert.ok(await page.locator(selector+' svg[aria-hidden=true]').isVisible(),label+' has a decorative icon');
  }
  // Hit the menu padding rather than activating the button at its centre.
  await page.locator('.more-actions > .actions').click({position:{x:4,y:4}});
  assert.equal(await evaluate(el('.more-actions')+'.open'),true);
  await tap('#details h2');
  assert.equal(await evaluate(el('.more-actions')+'.open'),false);
  await tap('.more-actions > summary');
  await page.locator('#action_split_group').press('Escape');
  assert.equal(await evaluate(el('.more-actions')+'.open'),false);
  assert.equal(await evaluate('document.activeElement === '+el('.more-actions > summary')),true);
  await click('action_split_group');
  // Keep the split between the December 3 and December 28 fixture records.
  await set('#performed_day input','2026-12-04');
  await click('add_output');
  await fill('dest_1_label','G02');
  await click('add_output');
  await fill('dest_2_label','G03');
  await save();
  await until(el('#details h2') + '?.textContent==="G02"','first split group');
  assert.equal(await page.inputValue('#search'),'');
  await page.waitForFunction(()=>document.querySelectorAll('#group_rail [data-rail-id]').length===3);
  const g02 = await evaluate(detail);
  await click('observe');
  await fill('confluence_pct','75');
  await saveDirect();
  await back();
  await until(el('#current_table') + '.innerText.includes("75%")','new observation in inventory');
  await click('new_group');
  await fill('label','G04');
  await fill('passage','8');
  await fill('quantity','2');
  await fill('location','Example incubator · shelf 2');
  await saveDirect();
  await until(el('#details h2') + '?.textContent==="G04"','registered group');
  const g04 = await evaluate(detail);
  assert.match(await evaluate(heading),/\bP8\b/);
  assert.match(await evaluate(heading),/2 × Example 10 cm dish/);
  await back();
  await until(ids + '.length===4','all cultures after registration');
  assert.ok(!await evaluate(highlighted),'registration leaves the search empty');
  const current = await evaluate(ids);
  const g03 = current[2];
  assert.equal(new Set(current).size,4);
  assert.deepEqual(current,[g01,g02,g03,g04]);
  await view('grid');
  await until(selected(g04) + ' && ' + ordered(current),'selection and order carried into grid');
  assert.equal(await evaluate(visible(cards+'.chosen .card-condition time')),false);
  assert.equal(await page.locator(cards+' .card-observation').count(),4);
  assert.equal(await page.locator(cards+' .card-actions [data-quick-action=feed] + [data-quick-action=passage] + .card-more').count(),4);
  await checkCardMenu('G01',['Regroup','Treat','End treatment','Freeze','Harvest cells','Collect supernatant','End']);
  assert.doesNotMatch(await page.locator('#current_table').innerText(),/representative|Time since start|Fixture alpha/i);
  assert.ok(await page.locator(cards+'.chosen [data-quick-action=observe]').isEnabled(),
    'a first observation is available without a prior record');
  for (const id of [g01,g02,g03]) {
    const card=cards+':has([data-culture-id="'+id+'"])';
    const feed=page.locator(card+' [data-condition=feed]');
    const treatment=page.locator(card+' [data-condition=treat]');
    assert.match(await feed.innerText(),/Last feed/);
    assert.equal(await feed.locator('time').getAttribute('datetime'),conditions[0].at);
    assert.match(await treatment.innerText(),/Fixture beta\s*\+1/);
    assert.equal(await treatment.locator('time').getAttribute('datetime'),conditions[2].at);
    assert.equal(await treatment.locator('.treatment-age').innerText(),ages[0]);
  }
  const badge=page.locator('#current_table .treatment-more').first();
  await badge.hover();
  await page.locator('#cultr_tooltip').filter({hasText:'Fixture alpha'}).waitFor();
  assert.ok((await page.locator('#cultr_tooltip').innerText()).includes(ages[1]));
  assert.equal(await openGroup('G03'),g03);
  await back();
  await until(selected(g03),'select a different card');
  await until(el(cards + '.chosen') + '.innerText.includes("60%")','inherited observation on card');
  await fill('culture_sort','last_observation_asc');
  const oldest = [g01,g03,g02,g04];
  await until(ordered(oldest) + ' && ' + selected(g03),'grid sorts without losing selection');
  await view('list');
  await until(ordered(oldest) + ' && ' + selected(g03),'list keeps sort and selection');
  assert.equal(await page.locator('#current_table .chosen .treatment-age').innerText(),ages[0]);
  await page.locator('#current_table .chosen .treatment-more').click();
  await page.locator('#cultr_tooltip').filter({hasText:'Fixture alpha'}).waitFor();
  assert.equal(await page.locator('#current_table [data-quick-action=observe]').count(),4);
  assert.equal(await page.locator('#current_table td[data-column="Last feed"]').count(),4);
  await checkCardMenu('G03',['Collect supernatant']);
  await view('grid');
  await until(selected(g03),'return to same card');
  await checkLayout(1366,768,'desktop-grid');
  await checkLayout(798,684,'tablet-grid');
  await checkLayout(390,844,'phone-grid');
  await checkLayout(320,640,'small-phone-grid');
  await checkCardMenu('G04',['Note'],false);
  // Use a real pointer in the body of the last card, outside its label.
  await page.locator(cards).last().locator('.card-facts').click({position:{x:15,y:6}});
  await until(detail+'==='+JSON.stringify(g04)+' && '+visible('#action_note'),'click the card body');
  await until('document.querySelector("#action_note").getBoundingClientRect().bottom <= innerHeight','phone record buttons');
  await tap('#group_lineage');
  await until('document.activeElement.id==="group_lineage" && document.activeElement.getBoundingClientRect().bottom < innerHeight / 2',
    'phone keeps the new tab in focus with room for its content');
  await back();
  await until('document.activeElement.dataset.cultureId === '+JSON.stringify(g04),'back to selected card');
  // With four cards the page itself scrolls. Return to the toolbar, leaving
  // G04 off screen. Switching layouts must not jump back down to it.
  await evaluate('window.scrollTo(0,0)');
  for (const mode of ['list','grid']) {
    await view(mode);
    await until(selected(g04),'same selected group after '+mode);
    if (mode === 'list') {
      assert.equal(await page.locator('#current_table').evaluate(el=>el.scrollTop),0);
      await checkCardMenu('G02',['Regroup','End']);
      const panel = page.locator('#current_table');
      const pick = async id => {
        const button = panel.locator('[data-culture-id="'+id+'"]');
        await button.scrollIntoViewIfNeeded();
        const top = await panel.evaluate(el=>el.scrollTop);
        assert.ok(top > 0);
        await button.click();
        await until(detail+'==='+JSON.stringify(id),'picked scrolled row');
        await back();
        assert.equal(await panel.evaluate(el=>el.scrollTop),top);
      };
      await pick(g02);
      await pick(g04);
    } else {
      await until(visible(cards+'.chosen[data-cue=target]'),'accent the previously visible row');
    }
  }
  assert.ok(await page.locator('#search').isHidden());
  await click('inventory_more');
  await set('#search','G02');
  await until(ordered([g02]),'filter cards');
  assert.ok(await evaluate(highlighted),'highlight a typed filter');
  await openGroup('G02');
  await click('group_lineage');
  await until(visible('#lineage_view [data-lineage-group="' + g02 + '"][aria-current=true]'),'Lineage from selected group');
  await back();
  await until(pressed('grid') + ' && ' + selected(g02) + ' && ' + ordered([g02]),'return to filtered grid');
  assert.ok(await evaluate(highlighted),'retain the highlight after leaving Lineage');
  await fill('search','   ');
  await until(ordered(oldest) + ' && !(' + highlighted + ')','ignore a whitespace-only filter');
  await click('clear-search');
  await until(ordered(oldest) + ' && ' + selected(g02),'restore all cards and selection');
  for (const [inventory,title] of [['ended','Ended cultures'],['frozen','Frozen stock']]) {
    await fill('inventory',inventory);
    await until(el('#inventory_title h1') + '.textContent===' + JSON.stringify(title) +
      ' && ' + visible('#current_table .empty') + ' && !' + visible('#culture_view') + ' && !' + visible(cards),
      'no active culture view controls in ' + inventory);
  }
  await fill('inventory','active');
  await until(pressed('grid') + ' && ' + ordered(oldest),'grid preference survives inventory changes');
  await page.reload();
  await until(pressed('grid') + ' && ' + visible(cards),'grid preference after reload');
  assert.equal(await page.locator('#cell_format').inputValue(),'grouped');

  // Date-only treatments stay on the lab calendar date, even when the
  // browser uses a different time zone. Correct the same event in place.
  assert.equal(await evaluate('Intl.DateTimeFormat().resolvedOptions().timeZone'),'Asia/Tokyo');
  await openGroup('G01');
  await click('action_treat');
  await page.locator('#ongoing').check();
  await fill('treatment','Date fixture');
  const timeToggle = page.locator('#performed_mode > summary');
  const clock = page.locator('#performed_clock');
  assert.equal(await timeToggle.innerText(),'+ Time');
  assert.ok(await clock.isHidden());
  await set('#performed_day input','2026-12-28');
  await saveDirect();
  const datedItem = `Array.from(document.querySelectorAll('#details .history-item'))
    .find(row => row.querySelector('.history-headline').textContent.trim()==='Date fixture · Started')`;
  const recordedTime = datedItem + `?.querySelector('.history-time').textContent.trim().replace(/\\s+/g,' ')`;
  await until(recordedTime + '==="2026-12-28"','date-only treatment history');
  const latest = el(cards + '.chosen [data-condition=treat] time');
  await back();
  await until(latest + '?.dateTime==="2026-12-28"','date-only card');
  const editTime = async () => {
    await openGroup('G01');
    await tap('#details .history-item:has(.history-headline:text-is("Date fixture · Started")) [data-correct-id]');
    await timeToggle.waitFor();
    assert.equal(await page.locator('#performed_day input').inputValue(),'2026-12-28');
  };
  await editTime();
  assert.equal(await timeToggle.innerText(),'+ Time');
  assert.ok(await clock.isHidden());
  await timeToggle.click();
  await change('#performed_clock','938');
  assert.equal(await clock.inputValue(),'09:38');
  await saveDirect();
  await until(recordedTime + '==="2026-12-28 09:38"','corrected clock time');
  await back();
  await until(latest + '?.title==="2026-12-28 09:38"','corrected card clock');
  await editTime();
  assert.equal(await timeToggle.innerText(),'Remove time');
  await clock.waitFor();
  assert.equal(await clock.inputValue(),'09:38');
  await timeToggle.click();
  await clock.waitFor({state:'hidden'});
  await saveDirect();
  await until(recordedTime + '==="2026-12-28"','removed time without losing the date');
  await back();
  await until(latest + '?.dateTime==="2026-12-28"','removed time from card');

  // The previous History selection is G01. Record from a different row.
  await view('list');
  await page.getByRole('button',{name:'More actions for G02'}).click();
  await page.locator('#card_menu').getByRole('button',{name:'Note',exact:true}).click();
  await fill('note','From the G02 inventory menu');
  await saveDirect();
  assert.ok(await page.locator('#inventory_page').isVisible());
  await openGroup('G02');
  await page.locator('#details .history-item').filter({hasText:'From the G02 inventory menu'}).waitFor();
}
