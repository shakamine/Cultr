import assert from 'node:assert/strict';
import { text } from 'node:stream/consumers';

export async function exerciseExport({page, click, fill, save, tap, screenshot, openGroup}) {
  // Give the reference a shared observation and an unselected sibling.
  await openGroup('G01');
  const details = page.locator('#details .detail');
  const source = await details.getAttribute('data-group-id');
  await click('action_split_group');
  await click('add_output');
  await fill('dest_1_label','G02');
  await click('add_output');
  await fill('dest_2_label','G03');
  await fill('note','Private fixture note');
  await fill('performed_by','Fixture operator');
  await save();
  const selected = details.locator('h2').filter({hasText:/^G02$/});
  await selected.waitFor();
  const reference = await details.getAttribute('data-group-id');
  const history = page.locator('#details .history-list');
  const original = await history.textContent();
  const ids = await history.locator('[data-correct-id]').evaluateAll(rows=>rows.map(r=>r.dataset.correctId).sort());
  const days = (await history.locator('.history-time').allInnerTexts()).map(t=>t.slice(0,10)).sort();
  assert.equal(ids.length,3);

  const dialog = page.locator('#export-dialog');
  const scope = dialog.locator('#export-scope');
  const passages = dialog.locator('#export-passages');
  const preview = dialog.locator('#export-preview');
  const button = name => dialog.getByRole('button',{name,exact:true});
  const checkbox = name => dialog.getByRole('checkbox',{name,exact:true});
  const format = name => dialog.getByRole('radio',{name,exact:true});
  const fields = ['Notes','Treatment details','Correction history','Performed by','Storage location','Linked plans'];
  const optional=dialog.locator('#export-optional');
  const toggle=()=>optional.locator('summary').click();
  const summary=dialog.locator('#export-field-summary');
  const summaryText=flags=>fields.filter((_,i)=>flags[i]).join(' · ') || 'None';
  const defaults = [true,true,false,false,false,false];
  const changed = defaults.map(value=>!value);
  async function checkFields(expected) {
    assert.equal(await summary.innerText(),summaryText(expected));
    if (!await optional.evaluate(n=>n.open)) await toggle();
    for (const [i,name] of fields.entries()) assert.equal(await checkbox(name).isChecked(),expected[i],name);
    await toggle();
    assert.equal(await summary.innerText(),summaryText(expected));
  }
  async function open(selector,names) {
    await tap(selector);
    await dialog.getByRole('heading',{name:'Export records'}).waitFor();
    const chips = dialog.locator('#export-selected').getByRole('button');
    for (const name of names) await button('Remove '+name).waitFor();
    assert.equal(await chips.count(),names.length);
    assert.equal(await scope.inputValue(),'current');
    assert.ok(await format('JSON').isChecked());
    assert.ok(await summary.isVisible());
    assert.ok(!await optional.evaluate(n=>n.open));
    assert.ok(await scope.isVisible() && await format('Markdown').isVisible());
  }
  async function close(name) {
    await button(name).click();
    await dialog.waitFor({state:'hidden'});
  }
  async function fit(name) {
    assert.ok(await dialog.evaluate(d=>window.innerWidth===320 &&
      [document.documentElement,d,d.querySelector('.ex-content')].every(el=>el.scrollWidth<=el.clientWidth+1)),name);
    await screenshot(name);
  }
  async function review() {
    await button('Preview').click();
    await dialog.getByRole('heading',{name:'Export preview'}).waitFor();
    assert.equal(await preview.locator('#export-group-count').innerText(),'2');
    assert.equal(await preview.locator('#export-record-count').innerText(),'3');
    const period = await preview.locator('#export-period').innerText();
    assert.ok(period.includes(days[0]) && period.includes(days.at(-1)),period);
    assert.deepEqual((await preview.locator('#export-group-list li span').allTextContents()).sort(),['G01','G02']);
    assert.doesNotMatch(await preview.innerText(),/G03|Visual estimate|Private fixture note|Fixture operator/);
    const counts = await preview.locator('#export-breakdown li').allTextContents();
    assert.deepEqual(counts.map(row=>row.replace(/\s/g,'')).sort(),['Observation1','Registration1','Split1']);
  }
  async function download(extension) {
    const [file] = await Promise.all([page.waitForEvent('download'),dialog.locator('#export_file').click()]);
    assert.ok(file.suggestedFilename().endsWith(extension),file.suggestedFilename());
    return text(await file.createReadStream());
  }

  const fromHistory = '#details .history-head [data-export-id]';
  await open(fromHistory,['G02']);
  await checkFields(defaults);
  await button('Add groups').click();
  await dialog.getByRole('searchbox',{name:'Find groups'}).fill('G01');
  await checkbox('Include G01').click();
  await button('Remove G02').click();
  await button('Remove G01').click();
  assert.ok(await button('Preview').isDisabled());
  await close('Cancel');

  // Export the parent, then restore the original reference with Previous.
  await tap('#details [data-source-id]');
  await details.locator('h2').filter({hasText:/^G01$/}).waitFor();
  await open(fromHistory,['G01']);
  await close('Cancel');
  await click('previous_group');
  await selected.waitFor();
  assert.equal(await details.getAttribute('data-group-id'),reference);

  await open(fromHistory,['G02']);
  await scope.selectOption('ancestors');
  await toggle();
  for (const name of fields) await checkbox(name).uncheck();
  assert.equal(await summary.innerText(),'None');
  await toggle();
  assert.equal(await summary.innerText(),'None');
  await toggle();
  for (const name of fields) await checkbox(name).check();
  await toggle();
  await page.setViewportSize({width:320,height:568});
  assert.equal(await summary.innerText(),fields.join(' · '));
  assert.ok(await summary.evaluate(el=>el.scrollHeight<=el.clientHeight+1 && el.clientHeight>30));
  await fit('export-all-fields-phone');
  await page.setViewportSize({width:1280,height:800});
  await toggle();
  for (const [i,name] of fields.entries()) await checkbox(name).setChecked(changed[i]);
  await review();
  await button('Back').click();
  assert.equal(await scope.inputValue(),'ancestors');
  await checkFields(changed);
  await toggle();
  await close('Cancel');

  // Removing a filtered group in the export dialog must not change Compare.
  await tap('#group_compare');
  const compare = page.locator('#compare_page');
  const candidate = compare.getByRole('checkbox',{name:'Compare G01'});
  const search = compare.getByRole('searchbox');
  const filters = compare.getByRole('button',{name:'Filters',exact:true});
  await candidate.check();
  await filters.click();
  await compare.getByLabel('Status',{exact:true}).selectOption('ended');
  await compare.locator('.cm-empty').waitFor();
  await open('#compare_export',['G01','G02']);
  await button('Remove G01').click();
  await close('Cancel');
  await compare.locator('.cm-settings').getByRole('button',{name:'Clear filters'}).click();
  assert.ok(await candidate.isChecked());
  await filters.click();

  // Search now shows only the unselected sibling.
  await search.fill('G03');
  await compare.getByRole('checkbox',{name:'Compare G03'}).waitFor();
  assert.equal(await candidate.count(),0);
  await page.setViewportSize({width:320,height:568});
  await open('#compare_export',['G01','G02']);
  await checkFields(changed);
  await scope.selectOption('previous');
  for (const value of ['','0','1.5']) {
    await passages.fill(value);
    assert.ok(await button('Preview').isDisabled(),'Invalid passage count '+value);
    assert.match(await dialog.locator('#export-message').innerText(),/whole number of passages.*1/);
  }
  await passages.fill('2');
  assert.equal(await dialog.locator('#export-message').innerText(),'');
  await fit('export-settings-phone');
  await review();
  await fit('export-preview-phone');
  const raw = await download('.json');
  const snapshot = JSON.parse(raw);
  assert.ok(snapshot.format_version && Number.isFinite(Date.parse(snapshot.exported_at)) && snapshot.guide);
  assert.equal(snapshot.time_zone,process.env.CULTR_TZ || 'America/New_York');
  const {selection,records} = snapshot;
  assert.equal(selection.scope,'previous');
  assert.equal(selection.passages,2);
  assert.deepEqual(selection.fields,{notes:false,treatment:false,corrections:true,operator:true,storage:true,plans:true});
  assert.deepEqual(selection.group_ids.sort(),[source,reference].sort());
  assert.deepEqual(snapshot.groups.map(g=>g.id).sort(),selection.group_ids);
  assert.deepEqual(snapshot.links.map(l=>[l.parent_id,l.child_id]),[[source,reference]]);
  assert.deepEqual(records.map(r=>r.id).sort(),ids);
  const reading = records.find(r=>r.kind==='observe');
  assert.equal(reading.group_id,source);
  assert.deepEqual(reading.applies_to.sort(),selection.group_ids);
  assert.equal(reading.confluence_pct,60);
  assert.equal(reading.value_basis,'estimate');
  assert.equal(reading.scope,'representative');
  assert.equal(records.find(r=>r.kind==='split_group').performed_by,'Fixture operator');
  assert.doesNotMatch(raw,/Private fixture note|Visual estimate/);

  await button('Back').click();
  assert.equal(await passages.inputValue(),'2');
  await format('Markdown').check();
  await review();
  const markdown = await download('.md');
  assert.match(markdown,/^# Cultr export/);
  assert.match(markdown,/\*\*Confluence pct\*\* 60\b/);
  for (const term of [...ids,'G01','G02','Fixture operator']) assert.ok(markdown.includes(term),term);
  assert.doesNotMatch(markdown,/Private fixture note|Visual estimate/);
  await close('Close');
  assert.equal(await search.inputValue(),'G03');
  await search.clear();
  assert.ok(await candidate.isChecked());

  // Re-read the source data and browser preferences in a fresh Shiny session.
  await page.reload();
  await tap('#current_table [data-culture-id="'+reference+'"]');
  await selected.waitFor();
  assert.equal(await history.textContent(),original);
  await open(fromHistory,['G02']);
  await checkFields(changed);
  await close('Cancel');
}
