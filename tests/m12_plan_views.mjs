// Run against a disposable, empty local Shiny worker. Project controlled
// snapshots so that midnight, date ranges and equal labels are deterministic.
import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

await runBrowser(process.argv[2],'plan-views',async ({page,tap,click,press,screenshot})=>{
  page.setDefaultTimeout(6000);
  const find=selector=>page.locator(selector);
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  const plans=async()=>{
    await click('tab_plans');
    await find('[data-plan-view=list]').waitFor();
  };
  const groupBy=key=>tap('[data-plan-grouping="'+key+'"]');
  const card=id=>'[data-plan-item="'+id+'"]';
  const open=id=>tap(card(id)+' .pv-open');
  const ids=where=>find(where+' [data-plan-item]').evaluateAll(nodes=>nodes.map(n=>n.dataset.planItem));
  const more=()=>press('.plan-actions','More actions');
  const today='2026-12-06', past='2026-11-03';
  const base={today,now:'13:00',zone:'America/New_York',
    kinds:{task:'Task',feed:'Medium change',passage:'Passage',thaw:'Thaw',register_group:'Register group'},
    groups:[{id:'a',label:'Same',status:'active',quantity:4},{id:'b',label:'Same',status:'ended',quantity:0}],
    planned:[{id:'c',label:'Branch'}],vessels:[]};
  const item=(id,opts={})=>({id,day:today,kind:'feed',title:id,plan_id:'p',plan_name:'One',
    group_id:'a',group_label:'Same',group_status:'active',status:'pending',revision:1,...opts});
  const none={group_id:null,group_label:null,group_status:null,plan_id:'other',plan_name:null};
  const rows=[
    item('early',{day:past,overdue:true}),
    item('done',{day:past,status:'completed'}),
    item('canceled',{day:past,status:'canceled'}),
    item('timed',{time:'08:00',overdue:true}),
    item('later',{day:'2027-03-01',kind:'passage',destinations:[{planned_id:'c',label:'Branch'},
      {planned_id:'anon',label:'',display_label:'Destination 2'}]}),
    item('no-day',{day:null}),
    item('ended',{group_id:'b',group_status:'ended'}),
    item('planned',{...none,planned_id:'c',group_label:'Branch'}),
    item('unassigned',none),
    item('external',{...none,kind:'thaw'}),
    item('creation',{...none,kind:'register_group'}),
    item('task',{...none,kind:'task'}),
    item('finished',{...none,kind:'task',status:'completed'})
  ];
  const render=items=>page.evaluate(snapshot=>Shiny.shinyapp.dispatchMessage(
    JSON.stringify({custom:{'cultr-plans':snapshot}})),{...base,items});
  async function fits(width) {
    await page.setViewportSize({width,height:680});
    assert.ok(await page.evaluate(()=>{
      const n=document.querySelector('dialog[open]') || document.getElementById('plans_view');
      return n.scrollWidth<=n.clientWidth+1 && document.documentElement.scrollWidth<=innerWidth+1;
    }),'Fits '+width+' px');
  }
  await plans();
  assert.equal(await find('[data-plan-grouping]').count(),0);
  await tap('[data-plan-view=list]');
  for (const group of ['plan','date']) {
    await groupBy(group);
    await page.reload();
    await plans();
    assert.equal(await find('[data-plan-grouping][aria-pressed=true]').getAttribute('data-plan-grouping'),group);
  }
  await render(rows);
  const visible=await ids('#plans_view');
  assert.equal(new Set(visible).size,rows.length-2);
  assert.equal(visible[0],'early');
  assert.equal(visible.at(-1),'no-day');
  assert.equal(await find(card('timed')+' .pv-late').count(),1);
  assert.match(await find('.pv-block:has('+card('timed')+') h3').innerText(),/Today/);
  assert.match(await find(card('later')).innerText(),/Same → Branch, Destination 2/);
  assert.equal(await find('.pv-past').innerText(),'Past items (1)');
  await tap('[data-plan-status=canceled]');
  assert.equal(await find('.pv-past').innerText(),'Past items (2)');
  await tap('[data-plan-select]');
  await find('[data-plan-range=from]').fill(past);
  await find('[data-plan-range=to]').fill(past);
  await press('.pv-bulk','Select range');
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await tap('.pv-past');
  await press('.pv-bulk','Select range');
  assert.equal(await find('.pv-count').innerText(),'3 selected');
  await groupBy('plan');
  const progress=find('.pv-block:has('+card('early')+') .pv-progress');
  const measured=await progress.innerText();
  await tap('.pv-past');
  assert.equal(await progress.innerText(),measured);
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await groupBy('culture');
  const section=key=>'[data-plan-culture="'+key+'"]';
  assert.equal(await find('[data-plan-culture]').count(),4);
  assert.deepEqual(await ids(section('group:a')),['early','timed','later','no-day']);
  assert.deepEqual(await ids(section('group:b')),['ended']);
  assert.match(await find(section('planned:c')+' h3').innerText(),/Planned/);
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await tap('[data-plan-view=calendar]');
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  assert.equal(await find('[data-plan-status=canceled]').isChecked(),true);
  await tap('[data-plan-view=list]');
  await tap('[data-plan-select]');
  await fits(320);
  await fits(840);
  await fits(1366);
  await screenshot('plan-list-culture');
  for (const [id,primary] of Object.entries({timed:'Record now',ended:'Change group',planned:'Link planned group',
    unassigned:'Assign group',external:'Record now',creation:'Record now',task:'Complete task',finished:'Reopen task'})) {
    await open(id);
    const footer=await find('.plan-actions button').allInnerTexts();
    assert.deepEqual(footer,id==='finished'?['Duplicate','⋯',primary]:['Edit','Duplicate','⋯',primary]);
    await more();
    const actions=await find('#plan_more_panel button').allInnerTexts();
    assert.ok(actions.includes('Schedule history') && !actions.includes(primary));
    if (id==='finished') assert.deepEqual(actions,['Schedule history']);
    else assert.equal(actions.at(-1),'Cancel item');
    if (id==='timed') assert.deepEqual(actions,['Link existing record','Change group','Postpone from here','Schedule history','Cancel item']);
    if (id==='planned') {
      await fits(320);
      await screenshot('plan-menu-phone');
    }
    await page.keyboard.press('Escape');
    assert.equal(await find('#plan_more_panel').isVisible(),false);
    assert.ok(await find('#plan_dialog').isVisible());
    await press('.plan-head','Close');
  }
  await tap('.pv-past');
  await open('canceled');
  assert.deepEqual(await find('.plan-actions button').allInnerTexts(),['Duplicate','⋯','Restore']);
  await press('.plan-head','Close');
  await tap('.pv-past');
  await render(rows.map(i=>i.id==='done'?{...i,status:'pending',overdue:true}:i));
  assert.ok(await find(card('done')).isVisible());
  await tap('[data-plan-status=canceled]');
  assert.equal(await find('.pv-past').count(),0);

  // Today falls on Sunday, below the fold in the stacked phone calendar.
  await page.setViewportSize({width:320,height:480});
  await tap('[data-plan-view=calendar]');
  await press('.pv-pager','Next week');
  await press('.pv-pager','Today');
  const current=find('.pv-day[aria-current=date]');
  assert.equal(await current.getAttribute('data-plan-day'),today);
  assert.ok(await current.locator('.pv-day-head').evaluate(n=>{
    const box=n.getBoundingClientRect();
    return box.top>=0 && box.bottom<=innerHeight;
  }),'Today brings the date heading into view');
  assert.deepEqual(errors,[]);
  console.log('PASS: Calendar and List, grouping, past status changes, selections, responsive actions and keyboard dismissal.');
});
