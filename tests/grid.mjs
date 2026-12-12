// Run on the private synthetic G01 fixture via tests/browser.mjs.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exerciseGrid({send, session, click, fill, until, evaluate, save}) {
  const el = selector => 'document.querySelector(' + JSON.stringify(selector) + ')';
  const visible = selector => '!!' + el(selector) + '?.getClientRects().length';
  const cards = '#current_table .culture-grid .culture-card';
  const pressed = mode => visible('#culture_view button[data-view=' + mode + '][aria-pressed=true]');
  const detail = el('#details .detail') + '?.dataset.groupId';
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
  }

  await until(pressed('list') + ' && ' + visible('#current_table tbody tr') + ' && ' + detail,'default list');
  const g01 = await evaluate(detail);
  await tap('.more-actions > summary');
  await until(visible('#action_split_group'),'expanded More actions');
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
  await click('clear-search');
  await until(ids + '.length===4','all cultures after clearing registration search');
  const newest = await evaluate(ids);
  const g03 = newest[2];
  assert.equal(new Set(newest).size,4);
  assert.deepEqual(newest,[g02,g01,g03,g04]);
  await view('grid');
  await until(selected(g04) + ' && ' + ordered(newest),'selection and order carried into grid');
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
  await tap(cards + ' [data-lineage-id="' + g02 + '"]');
  await until(visible('#lineage_view [data-lineage-group="' + g02 + '"][aria-current=true]'),'Lineage from card');
  await click('lineage_close');
  await until(pressed('grid') + ' && ' + selected(g02) + ' && ' + ordered([g02]),'return to filtered grid');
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
}
