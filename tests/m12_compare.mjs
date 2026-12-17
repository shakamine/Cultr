// A disposable G01 fixture opens Compare. Controlled snapshots supply
// deterministic score ties, missing values and filter results.
import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'compare',async ({page,tap,screenshot,openGroup})=>{
  page.setDefaultTimeout(7500);
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  const compare=page.locator('#compare_page');
  const panel=compare.locator('.cm-settings');
  const names=['Passage','Vessel','Medium','Treatment','Initial quantity','Start type'];
  const openFields=()=>compare.getByRole('button',{name:'Match fields'}).click();
  const field=name=>panel.getByRole('checkbox',{name,exact:true});
  const reset=()=>panel.getByRole('button',{name:'Reset match settings'}).click();
  const data=()=>page.evaluate(()=>JSON.parse(localStorage.getItem('cultr.compare.v1')));
  const rows=compare.locator('tbody tr:not(.cm-reference)');
  const order=()=>rows.evaluateAll(nodes=>nodes.map(n=>n.dataset.group));
  const score=id=>compare.locator('tr[data-group="'+id+'"] .cm-rating');
  const sort=compare.getByLabel('Sort candidates');
  const baseline={passage:10,initial:100,unit:'dish',basis:'recorded',status:'active',quantity:1,
    treatment:'Entry',vessel:'Example',medium:'Blue',start_type:'Registration',
    start_label:'2026-01-02',started_on:'2026-01-02',observations:0,event_ids:[]};
  const group=(id,values)=>({...baseline,id,label:id,...values});
  const snapshot={reference:'Reference',zone:'America/New_York',events:[],groups:[
    group('Reference',{}),group('Beta',{passage:20,initial:300}),
    group('Delta',{treatment:null}),group('Ended',{status:'ended'})]};
  const publish=data=>page.evaluate(value=>Shiny.shinyapp.dispatchMessage(JSON.stringify({
    custom:{'cultr-compare':value}})),data);
  async function load() {
    await openGroup('G01');
    await tap('#group_compare');
    await compare.locator('#cm-name').filter({hasText:'G01'}).waitFor();
    await publish(snapshot);
    await score('Beta').waitFor();
    await openFields();
  }
  await load();
  assert.deepEqual(await panel.locator('.cm-check').allTextContents(),names);
  assert.equal(await panel.locator('input:checked').count(),6);
  assert.equal(await score('Beta').innerText(),'67%');
  assert.equal(await score('Beta').getAttribute('title'),'4 of 6 eligible fields match');
  assert.equal(await score('Delta').innerText(),'83%');
  assert.deepEqual(await order(),['Ended','Delta','Beta']);
  const selected=compare.getByRole('checkbox',{name:'Compare Beta'});
  await selected.check();
  await compare.getByRole('button',{name:'Filters'}).click();
  await panel.getByLabel('Status').selectOption('active');
  await openFields();
  await field('Passage').uncheck();
  await field('Initial quantity').uncheck();
  assert.deepEqual(await order(),['Beta','Delta']);
  assert.equal(await score('Beta').innerText(),'100%');
  assert.equal(await compare.locator('tr[data-group=Beta] .cm-diff').count(),2);
  assert.ok(await selected.isChecked());
  await sort.selectOption('name');
  for (const name of names) await field(name).uncheck();
  assert.equal(await score('Beta').innerText(),'—');
  assert.ok(await selected.isChecked());
  await reset();
  assert.equal(await panel.locator('input:checked').count(),6);
  assert.equal(await sort.inputValue(),'name');
  assert.deepEqual(await order(),['Beta','Delta']);
  assert.equal(await score('Beta').innerText(),'67%');
  assert.ok(await selected.isChecked());
  await screenshot('compare-match-fields');

  const saved={checked:{passage:false},passage:2,initial:12.5,
    sort:'oldest',axis:'calendar',feed:false,treat:true};
  await page.evaluate(value=>localStorage.setItem('cultr.compare.v1',JSON.stringify(value)),saved);
  await page.reload();
  await load();
  assert.ok(!await field('Passage').isChecked());
  assert.equal(await panel.locator('input:checked').count(),5);
  const current=await data();
  for (const key of ['passage','initial','sort','axis','feed','treat'])
    assert.equal(current[key],saved[key]);
  assert.equal(await score('Delta').innerText(),'80%');
  await page.setViewportSize({width:320,height:700});
  await panel.scrollIntoViewIfNeeded();
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=320));
  await screenshot('compare-match-fields-phone');
  await reset();
  assert.equal(await panel.getByLabel('Passage ±').inputValue(),'5');
  assert.equal(await panel.getByLabel('Initial quantity ± (%)').inputValue(),'50');
  assert.equal(await panel.locator('input:checked').count(),6);
  assert.equal(await sort.inputValue(),'oldest');
  await field('Medium').uncheck();
  await page.reload();
  await load();
  assert.ok(!await field('Medium').isChecked());

  // Newly opened references use the closest candidates, independent of the
  // saved table sort. Distinct readings matter more than sibling labels.
  const reading=(id,day,extra={})=>group(id,{started_on:day,start_label:day,
    observations:1,event_ids:[id],...extra});
  const groups=[reading('Focus','2026-01-06'),reading('First','2026-01-03'),
    reading('Second','2026-01-04',{status:'ended'}),reading('Third','2026-01-05'),
    reading('Fourth','2026-01-06',{passage:30}),group('Empty',{}),
    reading('Sibling','2026-01-06',{event_ids:['Focus']}),
    reading('Related','2026-01-02',{event_ids:['Third']})];
  const readings=groups.slice(0,5).map((g,i)=>({id:g.id,group_id:g.id,kind:'observe',
    occurred_at:g.started_on,time_label:g.start_label,confluence_pct:i*20,value_basis:'estimate'}));
  const next={reference:'Focus',zone:snapshot.zone,events:readings,groups};
  const chips=()=>compare.locator('.cm-chip').evaluateAll(items=>items.map(i=>i.dataset.series));
  await publish(next);
  await score('First').waitFor();
  assert.deepEqual(await chips(),['Focus','Third','Second','First']);
  assert.equal(await compare.locator('.cm-reference .cm-reuse').count(),0);
  assert.equal(await rows.locator('.cm-reuse').count(),groups.length-1);
  await compare.getByRole('button',{name:'Remove First'}).click();
  await compare.getByRole('checkbox',{name:'Compare Fourth'}).check();
  await publish(next);
  assert.deepEqual(await chips(),['Focus','Third','Second','Fourth']);
  await compare.getByRole('button',{name:'Clear all'}).click();
  await publish(next);
  assert.deepEqual(await chips(),['Focus']);
  assert.deepEqual(errors,[]);
  console.log('PASS: automatic matches, six match fields, scoring order, filters, selection, saved preferences and reset.');
});
