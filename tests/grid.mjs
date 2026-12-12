// Run on the private synthetic G01 fixture via tests/browser.mjs.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

export async function exerciseGrid({send, session, click, fill, until, evaluate, save}) {
  const el = selector => 'document.querySelector(' + JSON.stringify(selector) + ')';
  const visible = selector => '!!' + el(selector) + '?.getClientRects().length';
  const cards = '#current_table .culture-grid .culture-card';
  const pressed = mode => visible('#culture_view button[data-view=' + mode + '][aria-pressed=true]');
  const detail = el('#details .detail') + '?.dataset.groupId';
  const heading = el('#details .detail-head') + '.innerText';
  const ids = `Array.from(document.querySelectorAll('#current_table [data-culture-id]'), b=>b.dataset.cultureId)`;
  const ordered = expected => ids + '.join() === ' + JSON.stringify(expected.join());
  const selected = id => detail + '===' + JSON.stringify(id) + ' && ' +
    visible(cards + '.chosen [data-culture-id="' + id + '"]');
  async function tap(selector) {
    await until(visible(selector), 'visible ' + selector);
    await evaluate(el(selector) + '.click()');
  }
  async function view(mode) {
    await tap('#culture_view button[data-view=' + mode + ']');
    await until(pressed(mode) + ' && ' + visible(mode === 'grid' ? cards : '#current_table tbody tr'),
      'active ' + mode + ' view');
    assert.equal(await evaluate('document.querySelectorAll("#culture_view [aria-pressed=true]").length'),1);
  }
  async function checkLayout(width,height,name) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<721},session);
    await until('window.innerWidth===' + width,'viewport width ' + width);
    await evaluate('window.scrollTo(0,0)');
    await tap('.display-options > summary');
    await until(visible('#cell_format'),'open cell count settings');
    // Hit-test the select as well as checking geometry. An overlapping toolbar
    // or clipped popover can leave a control in the DOM but unusable.
    const layout = await evaluate(`(() => {
      const format = document.getElementById('cell_format');
      const rect = format.getBoundingClientRect();
      const button = document.querySelector('.display-options > summary').getBoundingClientRect();
      const tiles = Array.from(document.querySelectorAll('${cards}'));
      const usable = [rect.left+5,rect.right-5].every(x =>
        [rect.top+5,rect.bottom-5].every(y => document.elementFromPoint(x,y) === format));
      return {
        usable: usable && rect.top>=button.bottom && rect.width>=160 && rect.height>0,
        fits: document.documentElement.scrollWidth <= document.documentElement.clientWidth+1 &&
          tiles.every(tile => tile.scrollWidth <= tile.clientWidth+1 &&
            tile.getBoundingClientRect().left >= -1 && tile.getBoundingClientRect().right <= innerWidth+1),
        columns: new Set(tiles.map(tile => Math.round(tile.getBoundingClientRect().left))).size
      };
    })()`);
    assert.ok(layout.usable, name + ' Options select is unobstructed');
    assert.ok(layout.fits, name + ' grid fits the viewport');
    if (width>1000) assert.ok(layout.columns>1,'desktop grid has multiple columns');
    await fill('cell_format','grouped');
    assert.equal(await evaluate(el('#cell_format') + '.value'),'grouped');
    if (process.env.CULTR_SCREENSHOTS && width===798) {
      const image = await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,'grid-options.png'),Buffer.from(image.data,'base64'));
    }
    await evaluate(el('#cell_format') + '.focus()');
    await send('Input.dispatchKeyEvent',{type:'keyDown',key:'Escape',code:'Escape',windowsVirtualKeyCode:27},session);
    await send('Input.dispatchKeyEvent',{type:'keyUp',key:'Escape',code:'Escape',windowsVirtualKeyCode:27},session);
    await until('!' + el('.display-options') + '.open','closed Options');
    assert.equal(await evaluate('document.activeElement === ' + el('.display-options > summary')),true);
    if (process.env.CULTR_SCREENSHOTS) {
      await until('!document.querySelector(".shiny-notification")','save notifications cleared');
      const image = await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,name + '.png'),Buffer.from(image.data,'base64'));
    }
    await evaluate(el('#details')+'.scrollIntoView({block:"start"})');
    await tap('.more-actions > summary');
    await until(visible('#action_end'),'last menu item visible');
    assert.ok(await evaluate(`Array.from(document.querySelectorAll('.culture-actions .btn')).every(b=>{
      const r=b.getBoundingClientRect();
      return r.left>=0 && r.right<=innerWidth && b.scrollWidth<=b.clientWidth+1;
    })`),name+' action labels and menu fit');
    if (process.env.CULTR_SCREENSHOTS && (width===320 || width===1366)) {
      const image=await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,name+'-actions.png'),Buffer.from(image.data,'base64'));
    }
    await tap('.more-actions > summary');
  }

  await until(pressed('list') + ' && ' + visible('#current_table tbody tr') + ' && ' + detail,'default list');
  const searchFill = 'getComputedStyle(document.getElementById("search")).backgroundColor';
  const idleFill = await evaluate(searchFill);
  const highlighted = searchFill + '!==' + JSON.stringify(idleFill);
  const g01 = await evaluate(detail);
  assert.match(await evaluate(heading),/P\?/);
  // Use the same local day as the fixture's observation. Read the labels from
  // the picker so the test never assumes the browser's own time zone.
  const conditions = [
    {kind:'feed', button:'feed', field:'medium', value:'Fixture medium', at:'2026-12-03T16:15:00Z'},
    {kind:'treat', button:'action_treat', field:'treatment', value:'Fixture alpha', at:'2026-12-03T17:45:00Z'},
    {kind:'treat', button:'action_treat', field:'treatment', value:'Fixture beta', at:'2026-12-03T18:15:00Z'}
  ];
  const recorded=[];
  const headlines=`Array.from(document.querySelectorAll('#details .history-item'))
    .filter(row=>row.querySelector('.history-kind').textContent.trim()==='Treat')
    .map(row=>row.querySelector('.history-headline').textContent.trim())`;
  for (const c of conditions) {
    await click(c.button);
    await fill(c.field,c.value);
    await fill('performed_mode','pick');
    await evaluate(`void $('#performed_day input').bsDatepicker('setUTCDate',new Date(Date.UTC(2026,11,3))).trigger('change')`);
    const option=el('#performed_slot option[value="'+c.at+'"]');
    await until('!!'+option,'performed time for '+c.kind);
    c.clock=await evaluate(option+'.textContent');
    await fill('performed_slot',c.at);
    if (c.kind==='treat') {
      await delay(350);
      await click('preview');
      await until(visible('#commit'),'treatment preview');
      const preview=await evaluate(el('#record-review')+'.innerText');
      assert.ok(preview.includes(c.value));
      assert.doesNotMatch(preview,/Untreated|→/);
      for (const previous of recorded) assert.ok(!preview.includes(previous));
      await click('commit');
      await until('!'+el('#shiny-modal'),'saved treatment');
      recorded.push(c.value);
      await until(headlines+'.length==='+recorded.length,'independent treatment entries');
      assert.deepEqual(await evaluate(headlines),recorded,'one treatment per history headline');
    } else await save();
    await until(el('#current_table')+'.innerText.includes('+JSON.stringify(c.value)+')','saved '+c.kind);
  }
  await tap('.more-actions > summary');
  await until(visible('#action_split_group'),'expanded More actions');
  for (const [id,label] of Object.entries({
    observe:'Observe',feed:'Feed',action_passage:'Passage',action_split_group:'Split',action_treat:'Treat',
    action_freeze:'Freeze',action_harvest_cells:'Harvest cells',action_harvest_supernatant:'Collect supernatant',
    action_end:'End or dispose'
  })) {
    const selector='.culture-actions #'+id;
    assert.equal(await evaluate(el(selector)+'.innerText.trim()'),label);
    assert.ok(await evaluate(visible(selector+' svg[aria-hidden=true]')),label+' has a decorative icon');
  }
  await tap('.more-actions > .actions');
  assert.equal(await evaluate(el('.more-actions')+'.open'),true);
  await tap('#inventory_title');
  assert.equal(await evaluate(el('.more-actions')+'.open'),false);
  await tap('.more-actions > summary');
  await evaluate(el('#action_split_group')+'.focus()');
  await send('Input.dispatchKeyEvent',{type:'keyDown',key:'Escape',code:'Escape',windowsVirtualKeyCode:27},session);
  await send('Input.dispatchKeyEvent',{type:'keyUp',key:'Escape',code:'Escape',windowsVirtualKeyCode:27},session);
  assert.equal(await evaluate(el('.more-actions')+'.open'),false);
  assert.equal(await evaluate('document.activeElement === '+el('.more-actions > summary')),true);
  await click('action_split_group');
  await fill('dest_1_label','G02');
  await click('add_output');
  await fill('dest_2_label','G03');
  await save();
  await until(el('#details h2') + '?.textContent==="G02"','first split group');
  const g02 = await evaluate(detail);
  await click('observe');
  await fill('confluence_pct','75');
  await save();
  await until(el('#current_table') + '.innerText.includes("75%")','new observation in inventory');
  await click('new_group');
  await fill('label','G04');
  await fill('passage','8');
  await fill('quantity','2');
  await fill('location','Example incubator · shelf 2');
  await save();
  await until(el('#details h2') + '?.textContent==="G04"','registered group');
  const g04 = await evaluate(detail);
  assert.match(await evaluate(heading),/\bP8\b/);
  assert.match(await evaluate(heading),/2 × Example 10 cm dish/);
  await until(highlighted,'highlight the filter applied by registration');
  await click('clear-search');
  await until(ids + '.length===4','all cultures after clearing registration search');
  assert.ok(!await evaluate(highlighted),'clearing the filter removes the highlight');
  const newest = await evaluate(ids);
  const g03 = newest[2];
  assert.equal(new Set(newest).size,4);
  assert.deepEqual(newest,[g02,g01,g03,g04]);
  await view('grid');
  await until(selected(g04) + ' && ' + ordered(newest),'selection and order carried into grid');
  assert.equal(await evaluate(visible(cards+'.chosen .card-conditions time')),false);
  // G02 has a newer observation. Use the original G01 observation as a
  // locale-aware reference for the short date on the inherited records.
  const original=cards+':has([data-culture-id="'+g01+'"])';
  const stamp=await evaluate(el(original+' .card-observation time')+'.textContent');
  assert.match(stamp,/\d\d:\d\d$/);
  for (const id of [g01,g02,g03]) {
    const card=cards+':has([data-culture-id="'+id+'"])';
    for (const kind of ['feed','treat']) {
      const selector=card+' .card-conditions [data-condition="'+kind+'"]';
      const lines=await evaluate(`Array.from(document.querySelectorAll('${selector}'),
        row=>({label:row.innerText,time:row.querySelector('time')?.innerText.trim()}))`);
      const expected=conditions.filter(c=>c.kind===kind).reverse();
      assert.equal(lines.length,expected.length,kind+' count on '+id);
      expected.forEach((c,i)=>{
        assert.ok(lines[i].label.includes(c.value),kind+' newest first on '+id);
        assert.equal(lines[i].time,stamp.replace(/\d\d:\d\d$/,c.clock));
        assert.doesNotMatch(lines[i].time,/2026|\d\d:\d\d:\d\d/);
      });
    }
  }
  await tap(cards + ' [data-culture-id="' + g03 + '"]');
  await until(selected(g03),'select a different card');
  await until(el(cards + '.chosen') + '.innerText.includes("60%")','inherited observation on card');
  await fill('culture_sort','last_observation_asc');
  const oldest = [g01,g03,g02,g04];
  await until(ordered(oldest) + ' && ' + selected(g03),'grid sorts without losing selection');
  await view('list');
  await until(ordered(oldest) + ' && ' + detail + '===' + JSON.stringify(g03),'list keeps sort and selection');
  await view('grid');
  await until(selected(g03),'return to same card');
  await checkLayout(1366,768,'desktop-grid');
  await checkLayout(798,684,'tablet-grid');
  await checkLayout(390,844,'phone-grid');
  await checkLayout(320,640,'small-phone-grid');
  // Use a real pointer in the body of the last card, outside its label.
  const point = await evaluate(`(() => {
    const facts = document.querySelector('${cards}:last-child .card-facts');
    facts.scrollIntoView({block:'center'});
    const box = facts.getBoundingClientRect();
    return {x:box.left+15, y:box.top+6};
  })()`);
  for (const type of ['mousePressed','mouseReleased']) {
    await send('Input.dispatchMouseEvent',{type,...point,button:'left',clickCount:1},session);
  }
  await until(selected(g04),'click the card body');
  for (const mode of ['list','grid']) {
    await view(mode);
    await until(`(() => {
      const panel = document.querySelector('#current_table > .table-scroll') || document.getElementById('current_table');
      const row = panel.querySelector('.chosen [data-culture-id="${g04}"]')?.getBoundingClientRect();
      const viewport = panel.getBoundingClientRect();
      return row && row.top >= viewport.top && row.bottom <= viewport.bottom;
    })()`, 'selected label within ' + mode + ' scroll area');
  }
  await fill('search','G02');
  await until(ordered([g02]) + ' && ' + selected(g02),'filter cards');
  assert.ok(await evaluate(highlighted),'highlight a typed filter');
  await tap(cards + ' [data-lineage-id="' + g02 + '"]');
  await until(visible('#lineage_view [data-lineage-group="' + g02 + '"][aria-current=true]'),'Lineage from card');
  await click('lineage_close');
  await until(pressed('grid') + ' && ' + selected(g02) + ' && ' + ordered([g02]),'return to filtered grid');
  assert.ok(await evaluate(highlighted),'retain the highlight after leaving Lineage');
  await fill('search','   ');
  await until(ordered(oldest) + ' && !(' + highlighted + ')','ignore a whitespace-only filter');
  await click('clear-search');
  await until(ordered(oldest) + ' && ' + selected(g02),'restore all cards and selection');
  for (const [inventory,title] of [['ended','Ended cultures'],['frozen','Frozen stock']]) {
    await fill('inventory',inventory);
    await until(el('#inventory_title') + '.textContent===' + JSON.stringify(title) +
      ' && ' + visible('#current_table .empty') + ' && !' + visible('#culture_view') + ' && !' + visible(cards),
      'no active culture view controls in ' + inventory);
  }
  await fill('inventory','active');
  await until(pressed('grid') + ' && ' + ordered(oldest),'grid preference survives inventory changes');
  const before = await evaluate('performance.timeOrigin');
  await send('Page.reload',{},session);
  await until('performance.timeOrigin!==' + before + ' && ' + pressed('grid') + ' && ' + visible(cards),
    'grid preference after reload');
  assert.equal(await evaluate(el('#cell_format') + '.value'),'grouped');

  // Date-only treatments stay on the lab calendar date, even when the
  // browser uses a different time zone. Correct the same event in place.
  await send('Emulation.setTimezoneOverride',{timezoneId:'Asia/Tokyo'},session);
  await click('action_treat');
  await fill('treatment','Date fixture');
  await fill('performed_mode','day');
  await until(visible('#performed_day input'),'date-only picker');
  await evaluate(`void $('#performed_day input').bsDatepicker('setUTCDate',new Date(Date.UTC(2026,11,28))).trigger('change')`);
  await save();
  const datedItem = `Array.from(document.querySelectorAll('#details .history-item'))
    .find(row => row.querySelector('.history-headline').textContent.trim()==='Date fixture')`;
  const recordedTime = datedItem + `?.querySelector('.history-time').textContent`;
  await until(recordedTime + '==="2026-12-28"','date-only treatment history');
  const latest = el(cards + '.chosen [data-condition=treat] time');
  await until(latest + '?.textContent==="Dec 28"','date-only card');
  const editTime = async () => {
    await evaluate(datedItem + `.querySelector('[data-correct-id]').click()`);
    await fill('field','occurred_at');
    await until(visible('#performed_mode'),'correction precision');
  };
  await editTime();
  assert.equal(await evaluate(el('#performed_mode')+'.value'),'day');
  await fill('performed_mode','pick');
  await fill('performed_clock','938');
  await save();
  await until(recordedTime + '==="2026-12-28 09:38"','corrected clock time');
  await until(latest + '?.textContent==="Dec 28, 09:38"','corrected card clock');
  await editTime();
  assert.equal(await evaluate(el('#performed_clock')+'.value'),'09:38');
  await fill('performed_mode','day');
  await save();
  await until(recordedTime + '==="2026-12-28"','removed time without losing the date');
}
