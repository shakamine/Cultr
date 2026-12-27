// Run against the existing synthetic G01 fixture via tests/browser.mjs.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

export async function exerciseLineage({page, click, fill, set, until, evaluate, save, tap, screenshot, openGroup}) {
  const el = s => 'document.querySelector(' + JSON.stringify(s) + ')';
  const visible = s => '!!' + el(s) + '?.getClientRects().length';
  const lanes = '#lineage_view [data-lineage-group]';
  const lane = id => '#lineage_view [data-lineage-group="' + id + '"]';
  const selected = id => visible(lane(id) + '[aria-current=true]');
  const detailId = el('#details .detail') + '?.dataset.groupId';
  const opener = id => '[data-lineage-id="' + id + '"]';
  const edit = kind => '.lineage-summary [data-lineage-kind="' + kind + '"] [data-correct-id]';
  async function viewport(width, height) {
    await page.setViewportSize({width,height});
    await until('document.documentElement.clientWidth === ' + width, 'viewport resize');
  }
  async function checkFit(name) {
    await until(visible('#group_history') + ' && !document.querySelector("#lineage_view.recalculating")',
      'Lineage controls and chart ready');
    if (process.env.CULTR_SCREENSHOTS) {
      await until('!document.querySelector(".shiny-notification")', 'save notifications cleared');
    }
    // Let ResizeObserver finish positioning the chart before testing its bounds.
    await page.evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
    const overflow = await page.evaluate(() => {
      const doc = document.documentElement;
      const actions = document.querySelectorAll('#lineage_page button, #lineage_page label, #group_lineage, #group_history, #group_compare');
      return doc.scrollWidth > doc.clientWidth + 1 || Array.from(actions).some(action => {
        if (action.closest('.tree-viewport')) return false;
        const r = action.getBoundingClientRect();
        return r.width && (r.left < -1 || r.right > doc.clientWidth + 1);
      });
    });
    assert.equal(overflow, false, name + ' controls fit the viewport');
    await screenshot(name);
  }
  const fixture = JSON.parse(readFileSync(new URL('./fixtures/culture.json', import.meta.url)));
  async function performAfterObservation(days) {
    const at = new Date(Date.parse(fixture.observation.occurred_at) + days * 86400000);
    const slot = at.toISOString().replace('.000Z','Z');
    await set('#performed_day input',slot.slice(0,10));
    if (await page.locator('#performed_day .previous-day').isVisible()) {
      const day = await page.locator('#performed_day input').boundingBox();
      const time = await page.locator('#performed_mode > summary').boundingBox();
      assert.ok(Math.abs(day.y-time.y)<5,'the time toggle stays beside the date, above the calendar');
    }
    await tap('#performed_mode > summary');
    await set('#performed_slot',slot);
    return slot;
  }
  async function checkEvents(observe, feed) {
    const event = kind => visible('#lineage_view [data-lineage-event="' + kind + '"]');
    await until(event('observe') + '===' + observe + ' && ' + event('feed') + '===' + feed,
      'Lineage markers for observation=' + observe + ' and medium change=' + feed);
    assert.equal(await page.locator('#lineage_observe').isChecked(),observe);
    assert.equal(await page.locator('#lineage_feed').isChecked(),feed);
  }
  const groupIds = () => page.locator(lanes).evaluateAll(rows => rows.map(b => b.dataset.lineageGroup));
  async function checkMode(mode, id, scope, observe, feed) {
    const tree = visible('#lineage_view .lineage-tree');
    const timeline = visible('#lineage_view .lineage-plot');
    await until((mode === 'tree' ? tree + ' && !' + timeline : timeline + ' && !' + tree) + ' && ' + selected(id),
      mode + ' showing the selected group in ' + scope);
    assert.equal(await page.locator('#lineage_mode input:checked').inputValue(),mode);
    assert.equal(await page.locator('#lineage_scope input:checked').inputValue(),scope);
    assert.equal(await page.locator(lanes+'[aria-current=true]').count(),1);
    const marker = mode === 'tree' ? '.tree-operation' : '.lineage-life';
    assert.equal(await page.locator(lanes+' '+marker+' .operation-icon').count(),(await groupIds()).length);
    await checkEvents(observe, feed);
  }
  async function switchMode(mode, ...state) {
    const before = await groupIds();
    await tap('#lineage_mode label:has(input[value=' + mode + '])');
    await checkMode(mode, ...state);
    assert.deepEqual((await groupIds()).sort(), before.sort(), 'same groups after switching to ' + mode);
  }
  await viewport(1366,768);
  await fill('search','G0');
  await openGroup('G01');
  await until(visible('#details .history-head'), 'initial history');
  const root = await evaluate(detailId);
  await click('feed');
  const media = page.locator('.recent-media button');
  await media.first().waitFor();
  assert.deepEqual(await media.allTextContents(),['Example medium']);
  await fill('medium','Fixture change');
  const feedSlot = await performAfterObservation(1);
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await page.locator('#details [data-event-kind=feed] .history-headline').filter({hasText:'Fixture change'}).waitFor();
  await click('action_split_group');
  await click('add_output');
  await fill('dest_1_label','G02');
  await fill('dest_1_quantity','2');
  await click('add_output');
  await fill('dest_2_label','G03');
  await performAfterObservation(3);
  await save();
  await until(el('#details h2') + '?.textContent==="G02"', 'first split child');
  const parent = await evaluate(detailId);
  await click('action_passage');
  await set('#harvested','2');
  await tap('[data-reuse-label]');
  await page.locator('#dest_1_label_status').filter({hasText:'can be reused'}).waitFor();
  await fill('dest_1_ratio','10');
  await performAfterObservation(5);
  await save();
  await tap('.saved-notice [data-saved-view]');
  await until(el('#details h2') + '?.textContent==="G02" && ' + detailId + '!==' + JSON.stringify(parent)
    + ' && ' + visible('#group_lineage'), 'new G02 with a distinct ID');
  const child = await evaluate(detailId);
  await tap('#group_lineage' + opener(child));
  await until(visible('#lineage_page') + ' && !' + visible('#inventory_page') + ' && ' + selected(child),
    'Lineage tab for the selected group');
  await checkMode('timeline', child, 'ancestors', false, true);
  assert.deepEqual(await groupIds(),[root,parent,child]);
  const ongoing = page.locator(lane(child)+' .lineage-life.ongoing');
  assert.ok(await ongoing.evaluate(bar => {
    const tail = getComputedStyle(bar,'::after');
    return tail.borderRightWidth==='0px' && tail.maskImage!=='none' &&
      bar.getBoundingClientRect().x + parseFloat(tail.left) + parseFloat(tail.width) <= innerWidth;
  }), 'active group continues beyond the time axis without an end cap');
  // Two dishes from G02 are a single source in both views.
  assert.equal(await page.locator('.lineage-link.passage').count(),1);
  assert.equal(await page.locator('.lineage-key .pool').count(),0);
  await switchMode('tree', child, 'ancestors', false, true);
  assert.equal((await page.locator(lane(child)+' .tree-operation').innerText()).trim(),'Passage');
  assert.equal(await page.locator('.lineage-tree path.passage').count(),1);
  assert.equal(await page.locator('.lineage-tree path.split').evaluate(e=>getComputedStyle(e).strokeDasharray),'none');
  await click('lineage_feed'); await checkEvents(false,false);
  await switchMode('timeline', child, 'ancestors', false, false);
  assert.equal(await page.locator('.lineage-link.split').evaluate(e=>getComputedStyle(e,'::before').borderLeftStyle),'solid');
  await click('lineage_observe'); await checkEvents(true,false);
  await switchMode('tree', child, 'ancestors', true, false);
  await click('lineage_feed'); await checkEvents(true,true);
  await click('lineage_observe'); await checkEvents(false,true);
  await switchMode('timeline', child, 'ancestors', false, true);
  await click('lineage_observe'); await checkEvents(true,true);
  await checkFit('desktop-lineage');
  await tap('#lineage_scope label:has(input[value=family])');
  await until(`document.querySelectorAll('${lanes}').length===4 && ` + selected(child),'sibling visible in Family');
  assert.equal(await page.locator('.lineage-stem.split').count(),1);
  assert.equal(await page.locator('.lineage-link.arm.split').count(),2);
  assert.equal(await page.locator('.lineage-link.arm.split.is-ancestor').count(),1);
  assert.ok(await page.locator('.lineage-stem.split,.lineage-link.arm.split').evaluateAll(rows=>
    rows.every(e=>getComputedStyle(e).borderTopStyle==='solid')));
  assert.equal(await page.locator('.lineage-key .split').evaluate(e=>getComputedStyle(e,'::before').borderTopStyle),'solid');
  await checkFit('desktop-lineage-branches');
  await switchMode('tree', child, 'family', true, true);
  assert.equal(await page.locator('.tree-group.is-ancestor').count(),2);
  assert.equal(await page.locator('.lineage-tree path.is-ancestor').count(),2);
  const labelBox = await page.locator(lane(child)+' .tree-operation').boundingBox();
  assert.ok(labelBox.y+labelBox.height < (await page.locator(lane(child)).boundingBox()).y);
  await checkFit('desktop-lineage-tree');
  // The two G02 records have different owners. Editing a linked transfer
  // must not expose the passage number of the identically named parent.
  assert.equal(await page.locator(edit('passage')).first().textContent(), 'Edit linked record');
  await tap(edit('passage'));
  await until(el('#shiny-modal .modal-title') + '?.innerText.includes("Edit Passage · G02")', 'edit the linked Passage');
  assert.equal(await page.locator('#edit_passage').count(),0);
  await fill('note','Checked in Lineage');
  await click('save_record');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await checkMode('tree', child, 'family', true, true);
  await viewport(390,844);
  await checkFit('phone-lineage-tree');
  await tap(lane(root));
  await until(selected(root),'root selected in Family');
  await switchMode('timeline', root, 'family', true, true);
  await tap(edit('feed'));
  await media.first().waitFor();
  await page.locator('#performed_clock').waitFor();
  assert.equal(await page.locator('#performed_slot').inputValue(),feedSlot);
  assert.deepEqual(await media.allTextContents(),['Fixture change','Example medium']);
  await media.last().click();
  assert.equal(await page.locator('#edit_medium').inputValue(),'Example medium');
  await fill('edit_medium','Revised fixture');
  await click('save_record');
  await click('commit');
  await page.locator('#shiny-modal').waitFor({state:'detached'});
  await until(el('.lineage-summary .feed') + '?.textContent.includes("Revised fixture")',
    'edited medium visible in the focused group');
  await checkMode('timeline', root, 'family', true, true);
  await tap('#previous_group');
  await until(selected(child),'previous selection restored');
  await checkFit('phone-lineage');
  await tap('#lineage_scope label:has(input[value=ancestors])');
  await until(`document.querySelectorAll('${lanes}').length===3 && ` + selected(child),'sibling hidden in Ancestors');
  await checkEvents(true,true);

  // Only the child named G02 is active. Its identically named parent has ended.
  await tap(lane(parent));
  await until(selected(parent),'earlier G02 selected');
  await switchMode('tree', parent, 'ancestors', true, true);
  await tap('.lineage-summary [data-passage-group]');
  await until(el('#shiny-modal .modal-title') + '?.textContent.includes(' +
    JSON.stringify(parent.slice(0,8)) + ')', 'passage correction for the focused ended group');
  await fill('edit_passage','7');
  await save();
  await until(el('.lineage-number') + '?.textContent.includes("P7")','edited passage in the summary');
  await checkMode('tree', parent, 'ancestors', true, true);
  await tap('#group_history');
  const sourceLink = '#group_lineage' + opener(parent);
  await until(visible(sourceLink) + ' && ' + visible('#history_page') + ' && !' + visible('#lineage_page'),
    'History of the ended G02');
  assert.equal(await evaluate(detailId),parent);
  assert.ok(await page.locator('#shiny-modal').isHidden());
  await until(el('#details .history-browser') + '?.textContent.includes("Checked in Lineage") && ' +
    el('#details .history-edited') + ' !== null', 'correction audit accessible through History');
  await tap(sourceLink);
  await until(selected(parent) + ' && !' + visible('#shiny-modal'),'same parent from source History');
  await checkMode('tree', parent, 'ancestors', true, true);
  await tap('#previous_group');
  await until(selected(child),'previous group retained across History');
  await switchMode('timeline', child, 'ancestors', true, true);
  await tap('#back_to_cultures');
  await until(visible('#inventory_page') + ' && !' + visible('#lineage_page'),'return to filtered inventory');
  assert.equal(await page.locator('#search').inputValue(),'G0');
  await openGroup('G02');
  await tap('#group_lineage' + opener(child));
  await until(selected(child),'active G02 from History');
  await checkEvents(false,true);
  await tap('#group_history');
  await until(visible('#details .history-head') + ' && !' + visible('#shiny-modal'),
    'same active G02 back in History');
  assert.equal(await evaluate(detailId),child);
  await tap('#back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await fill('inventory','ended');
  await tap('#current_table ' + opener(parent));
  await until(selected(parent),'Lineage from ended cultures');
  await tap('#group_history');
  await until(visible('#details .history-head') + ' && !' + visible('#shiny-modal'),
    'ended G02 in its own History');
  assert.equal(await evaluate(detailId),parent);

  // Selecting a far branch should scroll only the chart, including after
  // switching away and back. G01 still has four of its seven dishes.
  await tap('#back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  assert.equal(await page.locator('#inventory').inputValue(),'ended');
  await fill('inventory','active');
  await fill('search','G01');
  await openGroup('G01');
  await until(detailId + '===' + JSON.stringify(root), 'original group');
  // Give both new branches a known passage so they can be pooled later.
  await tap('#details [data-passage-group]');
  await fill('edit_passage','3');
  await save();
  await page.locator('#details [data-passage-group]').filter({hasText:'P3'}).waitFor();
  await click('action_split_group');
  await click('add_output');
  await fill('dest_1_label','G04');
  await fill('dest_1_quantity','3');
  await click('add_output');
  await fill('dest_2_label','G05');
  await performAfterObservation(6);
  await save();
  await until(el('#details h2') + '?.textContent==="G04"', 'new branch');
  // The two-destination receipt otherwise covers the narrow tree for 30s.
  await tap('.saved-notice .dismiss-saved');
  const branch = await evaluate(detailId);
  await tap('#group_lineage' + opener(branch));
  await checkMode('timeline', branch, 'ancestors', false, true);
  await tap('#lineage_scope label:has(input[value=family])');
  await until(`document.querySelectorAll('${lanes}').length===6`, 'wider family');
  await viewport(320,640);
  await switchMode('tree', branch, 'family', false, true);
  const far = await page.locator(lanes).evaluateAll(rows => rows.sort((a,b) =>
    b.getBoundingClientRect().left-a.getBoundingClientRect().left)[0].dataset.lineageGroup);
  await tap(lane(far));
  await until(selected(far),'rightmost branch');
  await switchMode('timeline', far, 'family', false, true);
  await switchMode('tree', far, 'family', false, true);
  await checkFit('small-phone-lineage-tree');
  assert.ok(await page.locator('.tree-viewport').evaluate(viewport => {
    const frame = viewport.getBoundingClientRect();
    const node = viewport.querySelector('[aria-current=true]').getBoundingClientRect();
    return viewport.scrollLeft > 0 && node.left >= frame.left && node.right <= frame.right;
  }), 'rightmost selected group in view after switching back');

  // The pooled passage and the thaw from its stock share both sources.
  await viewport(1366,768);
  await tap('#back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await fill('search','G04');
  await openGroup('G04');
  await until(detailId + '===' + JSON.stringify(branch), 'first source');
  // The two earlier freezes merge on a phone. The joint stock has its own
  // branch, so its marker and the Thaw link must stay distinct at both sizes.
  await click('action_freeze');
  await fill('label','Earlier stock');
  const earlier = await performAfterObservation(7);
  await save();
  await tap('.saved-notice .dismiss-saved');
  const span = Date.now()-Date.parse(fixture.group.started_on);
  const laterDay = fraction => new Date(Date.parse(earlier)+span*fraction).toISOString().slice(0,10);
  await click('action_freeze');
  await fill('label','Nearby stock');
  await set('#performed_day input',laterDay(.05));
  await save();
  await tap('.saved-notice .dismiss-saved');
  await click('action_passage');
  await tap('#collection_section .extra-fields:has(#extra_parents) > summary');
  await page.locator('#extra_parents').evaluate(select => {
    const picker = select.selectize;
    picker.addItem(Object.values(picker.options).find(o => o.label === 'G05').value);
  });
  await page.locator('#pool_counts input').waitFor();
  await fill('dest_1_label','Seeded');
  await fill('dest_1_ratio','5');
  await page.locator('#include_freeze').check();
  await fill('label','Joint stock');
  // Using the same date without a time makes Freeze and Thaw coincide.
  const day = laterDay(.1);
  await set('#performed_day input',day);
  await save();
  await tap('#back_to_cultures');
  await page.locator('#inventory_page').waitFor();
  await fill('inventory','frozen');
  await page.locator('#current_table tr').filter({hasText:'Joint stock'}).locator('[data-thaw-id]').click();
  await fill('label','From stock');
  await set('#performed_day input',day);
  await save();
  await tap('.saved-notice [data-saved-view]');
  await until(el('#details h2') + '?.textContent==="From stock"', 'thawed group');
  const thaw = await evaluate(detailId);
  await tap('#group_lineage' + opener(thaw));
  await checkMode('timeline', thaw, 'ancestors', false, true);
  assert.equal(await page.locator('.lineage-key .pool').count(),0);
  await tap('#lineage_scope label:has(input[value=family])');
  await page.locator('.lineage-key .pool').waitFor();
  for (const [mode,width] of [['timeline',390],['timeline',1366],['tree',1366]]) {
    await viewport(width, width===390 ? 844 : 768);
    if (mode==='tree') await switchMode(mode, thaw, 'family', false, true);
    if (width===390) await page.locator(lane(thaw)).scrollIntoViewIfNeeded();
    await checkFit((width===390 ? 'phone' : 'desktop')+'-lineage-stock-'+mode);
    assert.equal(await page.locator('.lineage-point.freeze.merged').count(),width===390 ? 1 : 0);
    assert.equal(await page.locator('.lineage-key .thaw').evaluate(e=>getComputedStyle(e,'::before').borderTopStyle),'dotted');
    const links = await page.locator('#lineage_view [data-parent-id]').evaluateAll((rows,id) => {
      const key = kind => getComputedStyle(document.querySelector('.lineage-key .'+kind)).color;
      const color = row => row.matches('path') ? getComputedStyle(row).stroke : getComputedStyle(row).color;
      const pool = rows.filter(row => row.classList.contains('pool'));
      const thaws = rows.filter(row => row.dataset.childId===id);
      return pool.length===2 && thaws.length===2 && pool.every(row => color(row)===key('pool')) &&
        thaws.every(row => {
          const group = document.querySelector('[data-lineage-group="'+row.dataset.parentId+'"]');
          const stock = group.querySelector('[data-stock-id="'+row.dataset.stockId+'"]');
          const point = stock.classList.contains('merged') ? group.querySelector('.freeze[data-count]') : stock;
          if (!point?.title.includes('Joint stock') || color(row)!==key('thaw')) return false;
          if (!point.classList.contains('stock-branch') || getComputedStyle(point,'::before').borderTopStyle!=='dotted') return false;
          if (row.matches('path') && getComputedStyle(row).strokeDasharray==='none') return false;
          const box = point.getBoundingClientRect();
          const x = box.x+box.width/2, y = box.y+box.height/2;
          if (row.matches('path')) {
            const start = row.getPointAtLength(0).matrixTransform(row.getScreenCTM());
            return Math.abs(start.x-x)<1 && Math.abs(start.y-y)<1;
          }
          const child = document.querySelector('[data-lineage-group="'+id+'"] .lineage-life').getBoundingClientRect();
          const link = row.getBoundingClientRect();
          const drop = getComputedStyle(row,'::before'), down = getComputedStyle(row,'::after');
          const across = row.querySelector('span').getBoundingClientRect();
          const bend = across.y+across.height/2;
          // With the same Freeze and Thaw date, stay clear of the intermediate
          // Passage icon and only turn back below it.
          const transfer = pool.find(p=>p.dataset.parentId===row.dataset.parentId);
          const icon = document.querySelector('[data-lineage-group="'+transfer.dataset.childId+'"] .lineage-life .operation-icon');
          const passage = icon.getBoundingClientRect();
          if (x<=passage.right || across.top<=passage.bottom || across.bottom>=child.top) return false;
          return drop.borderLeftStyle==='dotted' && down.borderRightStyle==='dotted' &&
            getComputedStyle(row.querySelector('span')).borderTopStyle==='dotted' &&
            Math.abs(link.x+parseFloat(drop.left)+1-x)<1 && Math.abs(link.y-y)<1 &&
            across.top>box.bottom && Math.abs(link.y+parseFloat(drop.height)-bend)<1 &&
            Math.abs(across.left-Math.min(x,child.x))<1 && Math.abs(across.right-Math.max(x,child.x))<1 &&
            Math.abs(link.right-child.x)<1 && Math.abs(link.y+parseFloat(down.top)-bend)<1 &&
            Math.abs(bend+parseFloat(down.height)-child.y-child.height/2)<1;
        });
    }, thaw);
    assert.ok(links, mode+' keeps pooled passage links and starts both thaw links at the stock markers');
  }
  await click('lineage_feed'); await checkEvents(false,false);
  await click('lineage_since_thaw');
  await until(`document.querySelectorAll('${lanes}').length===1 && ` + selected(thaw),'only this thaw');
  assert.match(await page.locator('.lineage-summary').innerText(),/Frozen stock · Joint stock/);
  await switchMode('timeline',thaw,'family',false,false);
  assert.equal(await page.locator('#lineage_since_thaw').isChecked(),true);
  await click('lineage_since_thaw');
  await page.locator('.lineage-key .pool').waitFor();
  assert.equal(await page.locator('.lineage-link.thaw.is-ancestor').count(),2);
  assert.equal(await page.locator('.lineage-link.pool.is-ancestor').count(),0);
}
