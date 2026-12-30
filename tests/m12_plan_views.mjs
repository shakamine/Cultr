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
  const pick=key=>find('[data-plan-pick="'+key+'"]');
  const headingPick=id=>find('.pv-block:has('+card(id)+') h3 input');
  const selectionCount=async text=>assert.equal(await find('.pv-count').innerText(),text);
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
  const notes='Review <file> before saving.\n'+'Check the previous entry. '.repeat(12)+'Keep this final line.';
  const rows=[
    item('early',{day:past,overdue:true}),
    item('done',{day:past,status:'completed'}),
    item('canceled',{day:past,status:'canceled'}),
    item('timed',{time:'08:00',overdue:true,notes}),
    item('later',{day:'2027-03-01',kind:'passage',destinations:[{planned_id:'c',label:'Branch'},
      {planned_id:'anon',label:'',display_label:'Destination 2'}]}),
    item('no-day',{day:null}),
    item('ended',{group_id:'b',group_status:'ended'}),
    item('planned',{...none,planned_id:'c',group_label:'Branch'}),
    item('unassigned',none),
    item('external',{...none,kind:'thaw'}),
    item('creation',{...none,kind:'register_group'}),
    item('task',{...none,kind:'task',notes:'Bring notebook'}),
    item('finished',{...none,kind:'task',status:'completed'})
  ];
  const render=(items,groups=base.groups)=>page.evaluate(snapshot=>Shiny.shinyapp.dispatchMessage(
    JSON.stringify({custom:{'cultr-plans':snapshot}})),{...base,items,groups});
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
  // Ignore the worker's real minute ticks while projecting the fixture's clock.
  await page.evaluate(()=>{
    $(document).on('shiny:message',event=>{
      const clock=event.message.custom?.['cultr-plan-clock'];
      if (clock && !clock.fixture) event.preventDefault();
    });
  });
  const tick=(today,now)=>page.evaluate(clock=>Shiny.shinyapp.dispatchMessage(
    JSON.stringify({custom:{'cultr-plan-clock':clock}})),{today,now,fixture:true});
  const count=find('#plans_count'), earlier=find('[data-plan-earlier]');
  const due=[item('review-passage',{kind:'passage',title:'Passage',needs_review:true,time:'10:00'}),
    item('feed',{title:'Medium change',time:'08:00',overdue:true,notes}),
    item('work',{kind:'task',time:'09:00'})];
  const excluded=rows.filter(i=>['done','canceled','no-day','later','finished'].includes(i.id));
  await render(excluded);
  assert.ok(await count.isHidden());
  await render([...excluded,...due,item('prior',{day:past,overdue:true})]);
  await tick(today,'08:00');
  assert.equal(await count.innerText(),'3 today');
  await click('plans_count');
  assert.deepEqual(await ids('.pv-today'),['feed','work','review-passage']);
  assert.equal((await find(card('feed')+' .pv-title').innerText()).trim(),'Feed');
  assert.equal(await find('.pv-past-time').count(),0);
  await tick(today,'08:01');
  assert.equal(await find('.pv-past-time svg').count(),1);
  assert.equal(await earlier.getAttribute('aria-expanded'),'false');
  const theme=async mode=>{
    await tap('.display-options > summary');
    await tap('#theme_choice [data-mode='+mode+']');
    await page.keyboard.press('Escape');
  };
  await theme('dark');
  await fits(1280);
  await screenshot('plans-today-dark');
  await fits(320);
  await screenshot('plans-today-dark-phone');
  assert.ok(await find(card('feed')+' .pv-plan-name').isHidden());
  assert.ok(await find(card('feed')+' .pv-notes').evaluate(n=>n.scrollWidth>n.clientWidth &&
    n.clientHeight<parseFloat(getComputedStyle(n).lineHeight)*1.5));
  await open('feed');
  assert.equal(await find('#plan_dialog .plan-muted').innerText(),'One');
  assert.equal(await find('#plan_dialog .plan-notes').textContent(),notes);
  await press('.plan-head','Close');
  assert.equal(await find('.pv-review').innerText(),'Needs review');
  assert.equal(await find(card('review-passage')+' [data-plan-record]').count(),0);
  await tap('[data-plan-review]');
  await find('#plan_dialog .record-warning').filter({hasText:'Needs review'}).waitFor();
  await press('.plan-head','Close');
  await tick('2026-12-07','00:00');
  assert.equal(await count.innerText(),'4 earlier');
  assert.equal(await earlier.getAttribute('aria-expanded'),'true');
  assert.deepEqual(await ids('.pv-earlier'),['prior','feed','work','review-passage']);
  assert.equal(await find('.pv-earlier .pv-block').count(),2);
  await earlier.click();
  await tick('2026-12-07','00:01');
  assert.equal(await earlier.getAttribute('aria-expanded'),'false');
  await click('tab_cultures');
  await click('plans_count');
  assert.equal(await earlier.getAttribute('aria-expanded'),'true');
  await fits(1280);
  await theme('light');
  await plans();
  // Reusing a label must not make a pending item for the ended group look current.
  const ended={group_id:'b',group_status:'ended'};
  await render([item('old',{...ended,needs_review:true,notes}),item('current'),
    item('kept',ended),item('review',{needs_review:true})]);
  await tap('[data-plan-print=today]');
  await tap('#pp-notes');
  const labels=['Same · Ended · Needs review','Same','Same · Ended','Same · Needs review'];
  const groupLabels=selector=>find(selector).evaluateAll(groups=>groups.map(g=>
    [...g.children].map(n=>n.textContent).join(' · ')));
  assert.deepEqual(await groupLabels('.pp-pages .pp-group'),labels);
  assert.equal(await find('.pp-pages .pp-note').count(),0);
  await page.evaluate(()=>window.dispatchEvent(new Event('beforeprint')));
  assert.deepEqual(await groupLabels('.pp-output .pp-group'),labels);
  await page.evaluate(()=>window.dispatchEvent(new Event('afterprint')));
  await click('pp-close');
  // Two different cultures have the same label. Each order below lists item
  // IDs, with time resolving ties within the requested grouping and sort.
  const alpha={plan_name:'Alpha',plan_id:'alpha'};
  await render([item('x',{kind:'task',time:'11:00'}),item('y',{...ended,...alpha,kind:'task',time:'09:00'}),
    item('z',{...ended,time:'08:00'}),item('w',alpha)]);
  await tap('[data-plan-print=today]');
  const printed=()=>find('.pp-pages .pp-row').evaluateAll(nodes=>nodes.map(n=>n.dataset.id));
  const order={
    none:{time:'zyxw',operation:'zwyx',culture:'xwzy',plan:'ywzx'},
    operation:{time:'zwyx',culture:'wzxy',plan:'wzyx'},
    culture:{time:'xwzy',operation:'wxzy',plan:'wxyz'},
    plan:{time:'ywzx',operation:'wyzx',culture:'wyxz'}
  };
  for (const [group,choices] of Object.entries(order)) {
    if (group!=='none') await find('#pp-sort').selectOption(group);
    await find('#pp-grouping').selectOption(group);
    assert.equal(await find('#pp-sort').inputValue(),'time');
    assert.deepEqual(await find('#pp-sort option:enabled').evaluateAll(o=>o.map(n=>n.value)),Object.keys(choices));
    for (const [by,expected] of Object.entries(choices)) {
      await find('#pp-sort').selectOption(by);
      assert.deepEqual(await printed(),[...expected],group+' / '+by);
    }
  }
  await find('#pp-format').selectOption('worksheet');
  assert.deepEqual(await printed(),[...'wyxz']);
  await click('pp-close');

  // Measure the actual capacity with both headings so the page boundary
  // stays deterministic across fonts. Vary only the Plan membership.
  const batch=n=>Array.from({length:32},(_,j)=>item('r'+j,
    j<n ? {plan_name:'Baseline'} : {plan_id:'pilot',plan_name:'Pilot'}));
  await render(batch(2));
  await tap('[data-plan-print=today]');
  await find('#pp-grouping').selectOption('plan');
  const sheets=find('.pp-pages .pp-page');
  const firstRows=sheets.first().locator('.pp-row');
  const capacity=await firstRows.count();
  assert.ok(capacity>4 && capacity<31);
  await render(batch(capacity-1));
  assert.equal(await firstRows.count(),capacity-1);
  assert.equal(await sheets.nth(1).locator('.pp-section strong').first().innerText(),'Pilot');
  await render(batch(capacity-2));
  assert.equal(await firstRows.count(),capacity);
  assert.equal(await sheets.nth(1).locator('.pp-section strong').first().innerText(),'Pilot (continued)');
  assert.equal(new Set(await printed()).size,32);

  const branch=(id,n)=>item(id,{plan_name:'Long project title '.repeat(6),kind:'passage',
    destinations:Array.from({length:n},(_,j)=>({label:id+'-'+j}))});
  // The short first Pilot task can fill the last slot when the second needs several sheets.
  await render([...batch(capacity-1).slice(0,capacity),
    {...branch('H20',31),plan_id:'pilot',plan_name:'Pilot'}]);
  assert.equal(await firstRows.count(),capacity);
  assert.equal(await firstRows.last().getAttribute('data-id'),'r'+(capacity-1));
  assert.ok(await sheets.locator('[data-id="H20"]').count()>1);
  assert.equal(await sheets.nth(1).locator('.pp-section strong').first().innerText(),'Pilot (continued)');
  await find('#pp-format').selectOption('worksheet');
  await render([branch('H11',6),branch('H12',6)]);
  assert.equal(await sheets.count(),2);
  assert.deepEqual(await printed(),['H11','H12']);
  await render([branch('H21',31)]);
  assert.ok(await sheets.count()>1);
  assert.equal(await find('.pp-pages .pp-box').count(),1);
  assert.deepEqual(await find('.pp-target strong:first-child').allTextContents(),
    Array.from({length:31},(_,j)=>'H21-'+j));
  assert.ok(await sheets.evaluateAll(pages=>pages.every(p=>{
    const rows=p.querySelector('.pp-list');
    return rows.scrollHeight<=rows.clientHeight+1 && rows.lastElementChild.matches('.pp-row') &&
      rows.querySelector('.pp-day small').textContent==='1 item';
  })));
  await click('pp-close');
  await render([...rows,item('review',{needs_review:true})]);
  await tap('[data-plan-filters]');
  const flag=name=>find('.pv-attention').getByText(name).click();
  await flag('Needs review');
  assert.deepEqual(await ids('.pv-list'),['review']);
  assert.equal(await page.evaluate(()=>document.activeElement.dataset.planFilter),'pending:Needs review');
  await flag('Overdue');
  assert.deepEqual((await ids('.pv-list')).sort(),['early','review','timed']);
  await press('#plans_view','Clear filters');
  await tap('[data-plan-filters]');
  await render(rows);
  // Keep the same scan line for operations and tasks, with and without badges.
  await fits(1920);
  const listWidth=(await find('#plans_view').boundingBox()).width;
  assert.ok(listWidth>1200,'Use the full desktop workspace');
  const columns=()=>find('.pv-list .pv-open').evaluateAll(buttons=>buttons.map(b=>
    ['.pv-time','.pv-group','.pv-content'].map(s=>b.querySelector(s).getBoundingClientRect().x)));
  async function checkColumns() {
    const positions=await columns();
    assert.ok(positions.every(row=>row.every((x,i)=>Math.abs(x-positions[0][i])<1)));
    assert.ok(positions[0][2]-positions[0][0]<listWidth/3,'Keep related fields close on a wide screen');
    return positions[0];
  }
  const dateColumns=await checkColumns();
  const row=find(card('timed'));
  const preview=row.locator('.pv-notes');
  async function checkNotes() {
    assert.ok(await preview.evaluate(el=>{
      const css=getComputedStyle(el);
      return css.textOverflow==='ellipsis' && css.whiteSpace==='nowrap' && el.clientWidth>0 &&
        el.scrollWidth>el.clientWidth && el.clientHeight<parseFloat(css.lineHeight)*1.5;
    }),'Long notes fit on one line and show an ellipsis');
    assert.ok((await row.locator('.pv-open').getAttribute('title')).includes(notes));
  }
  await checkNotes();
  assert.equal(await find('.pv-list .pv-notes').count(),2);
  assert.equal(await find(card('task')+' .pv-notes').innerText(),'Bring notebook');
  const title=await row.locator('.pv-content').boundingBox();
  const plan=await row.locator('.pv-plan-name').boundingBox();
  const noteBox=await preview.boundingBox();
  assert.ok(plan.x-title.x-title.width>30 && Math.abs(plan.y-title.y)<3);
  assert.ok(noteBox.x>plan.x+plan.width && Math.abs(noteBox.y-plan.y)<3);
  assert.ok(Math.abs((await find(card('task')+' .pv-notes').boundingBox()).x-noteBox.x)<1);
  await screenshot('plan-list-date-wide');
  // A longer task sets the shared title width, even on a different day.
  await render(rows.map(i=>i.id==='task'?{...i,day:'2026-12-09',title:'Check the weekly review with the team'}:i));
  assert.ok((await row.locator('.pv-plan-name').boundingBox()).x>plan.x);
  await render(rows);
  // The full-width row must leave the task checkbox independently clickable.
  const checkbox=find(card('task')+' [data-plan-task]');
  await checkbox.click({trial:true});
  await checkbox.press('Tab');
  assert.ok(await find(card('task')+' .pv-open:focus').isVisible());
  await page.keyboard.press('Enter');
  await press('.plan-head','Close');
  const visible=await ids('#plans_view');
  assert.equal(new Set(visible).size,rows.length-2);
  assert.equal(visible[0],'early');
  assert.equal(visible.at(-1),'no-day');
  assert.equal(await find(card('timed')+' .pv-late').count(),1);
  assert.match(await find('.pv-block:has('+card('timed')+') h3').innerText(),/Today/);
  assert.match(await find(card('later')).innerText(),/Same → Branch, Destination 2/);
  assert.equal(await find(card('unassigned')+' .pv-group').innerText(),'Unassigned');
  assert.ok(await find(card('later')+' .pv-title .operation-icon').isVisible());
  assert.equal(await find(card('task')+' .operation-icon').count(),0);
  assert.equal(await find('.pv-past').innerText(),'Past items (1)');
  await tap('[data-plan-status=canceled]');
  assert.equal(await find('.pv-past').innerText(),'Past items (2)');
  await tap('[data-plan-select]');
  assert.deepEqual(await checkColumns(),dateColumns);
  await pick('all').press('Space');
  await selectionCount('11 selected');
  assert.ok(await pick('all').evaluate(b=>b===document.activeElement && b.checked));
  await headingPick('no-day').click();
  await selectionCount('10 selected');
  assert.ok(await pick('all').evaluate(b=>b.indeterminate));
  await press('.pv-bulk','Clear');
  await tap('[data-plan-range-toggle]');
  await find('[data-plan-range=from]').fill(past);
  await find('[data-plan-range=to]').fill(past);
  await press('.pv-bulk','Select range');
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await tap('.pv-past');
  assert.ok(await headingPick('early').isChecked());
  assert.ok(!await headingPick('done').isChecked());
  await headingPick('canceled').press('Space');
  await selectionCount('3 selected');
  await headingPick('done').press('Space');
  await selectionCount('1 selected');
  await press('.pv-bulk','Select range');
  assert.equal(await find('.pv-count').innerText(),'3 selected');
  await groupBy('plan');
  const planColumns=await checkColumns();
  assert.ok(planColumns[1]>dateColumns[1]);
  assert.equal(await find('.pv-list .pv-plan-name').count(),0);
  await checkNotes();
  const progress=find('.pv-block:has('+card('early')+') .pv-progress');
  const measured=await progress.innerText();
  assert.ok(await headingPick('early').evaluate(b=>b.indeterminate));
  await headingPick('early').click();
  assert.ok(await headingPick('early').isChecked());
  assert.ok(!await headingPick('planned').isChecked());
  await headingPick('early').click();
  await selectionCount('0 selected');
  await press('.pv-bulk','Select range');
  await tap('.pv-past');
  assert.equal(await progress.innerText(),measured);
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await groupBy('culture');
  assert.deepEqual(await checkColumns(),planColumns);
  const section=key=>'[data-plan-culture="'+key+'"]';
  assert.equal(await find('[data-plan-culture]').count(),4);
  assert.deepEqual(await ids(section('group:a')),['early','timed','later','no-day']);
  assert.deepEqual(await ids(section('group:b')),['ended']);
  await headingPick('ended').click();
  assert.ok(await headingPick('ended').isChecked());
  assert.ok(await headingPick('early').evaluate(b=>b.indeterminate));
  await headingPick('ended').click();
  assert.match(await find(section('planned:c')+' h3').innerText(),/Planned/);
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await tap('[data-plan-view=calendar]');
  assert.ok(Math.abs((await find('#plans_view').boundingBox()).width-listWidth)<1);
  assert.equal(await find('#plans_view .pv-notes').count(),0);
  assert.equal(await find(card('unassigned')+' .pv-meta').count(),0);
  assert.equal(await find(card('planned')+' .pv-group').innerText(),'Planned · Branch');
  assert.ok(await find(card('creation')+' .pv-title .operation-icon').isVisible());
  assert.equal(await find('.pv-count').innerText(),'1 selected · 1 outside dates');
  assert.equal(await find('[data-plan-status=canceled]').isChecked(),true);
  await tap('[data-plan-view=list]');
  await tap('[data-plan-select]');
  const long='Example'.repeat(12);
  await render([...rows,item('long',{group_label:long,plan_name:long,title:long,notes,overdue:true,needs_review:true})]);
  for (const width of [320,840,918,919,930,950,1024,1366]) {
    await fits(width);
    await checkNotes();
    assert.ok(await find('.pv-list, .pv-list .pv-open').evaluateAll(nodes=>
      nodes.every(n=>n.scrollWidth<=n.clientWidth+1)),'Lists and buttons fit at '+width+' px');
  }
  await render(rows);
  await fits(320);
  const mobileTitle=await row.locator('.pv-content').boundingBox();
  assert.ok((await preview.boundingBox()).y>=mobileTitle.y+mobileTitle.height);
  await screenshot('plan-list-culture-phone');
  await fits(840);
  await fits(1366);
  await screenshot('plan-list-culture');
  for (const [id,primary] of Object.entries({timed:'Record now',ended:'Change group',planned:'Link planned group',
    unassigned:'Assign group',external:'Record now',creation:'Record now',task:'Complete task',finished:'Reopen task'})) {
    await open(id);
    if (id==='timed') assert.equal(await find('#plan_dialog .plan-notes').textContent(),notes);
    if (id==='unassigned') assert.match(await find('.plan-focus').innerText(),/^Unassigned · /);
    assert.equal(await find('.plan-head .operation-icon').isVisible(),!['task','finished'].includes(id));
    const footer=await find('.plan-actions button').allInnerTexts();
    assert.deepEqual(footer,id==='finished'?['Duplicate','⋯',primary]:['Edit','Duplicate','⋯',primary]);
    await more();
    const actions=await find('#plan_more_panel button').allInnerTexts();
    assert.ok(actions.includes('Schedule history') && !actions.includes(primary));
    if (id==='finished') assert.deepEqual(actions,['Schedule history']);
    else assert.equal(actions.at(-1),'Cancel item');
    if (id==='timed') assert.deepEqual(actions,['Link existing record','Change group','Change date','Postpone from here','Schedule history','Cancel item']);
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

  // Sunday starts the current week even on a phone in a different time zone.
  await page.setViewportSize({width:320,height:480});
  await tap('[data-plan-view=calendar]');
  await press('.pv-pager','Next week');
  await press('.pv-pager','Today');
  const current=find('.pv-day[aria-current=date]');
  assert.equal(await current.getAttribute('data-plan-day'),today);
  assert.equal(await find('.pv-day').first().getAttribute('data-plan-day'),today);
  assert.equal(await find('.pv-day').first().getAttribute('aria-label'),'2026-12-06 Sun');
  assert.deepEqual(await find('.pv-weekend .pv-weekday').allTextContents(),['Sun','Sat','Sun','Sat']);
  assert.ok(await current.locator('.pv-day-head').evaluate(n=>{
    const box=n.getBoundingClientRect();
    return box.top>=0 && box.bottom<=innerHeight;
  }),'Today brings the date heading into view');

  // Week navigation keeps explicit picks. The period excludes Date open and
  // the separate list of earlier items, even while that list is expanded.
  await render([item('one'),item('two'),item('end',{day:'2026-12-19'}),
    item('next',{day:'2026-12-20'}),item('open',{day:null}),item('outside',{day:past,overdue:true})]);
  await tap('[data-plan-weeks="2"]');
  await tap('[data-plan-select]');
  assert.equal(await find('.pv-date-range,.pv-day-head .pv-plus').count(),0);
  assert.equal(await find('.pv-day-head input').count(),2);
  await open('one');
  assert.ok(await pick(today).evaluate(b=>b.indeterminate));
  await pick(today).click();
  assert.ok(await pick(today).isChecked());
  assert.ok(await pick('period').evaluate(b=>b.indeterminate));
  await headingPick('open').click();
  await tap('.pv-outside summary');
  await pick('period').click();
  await selectionCount('4 selected');
  assert.equal(await find(card('outside')+' .pv-open').getAttribute('aria-pressed'),'false');
  for (const mode of ['dark','light']) {
    await theme(mode);
    for (const width of [1440,768,390,320]) {
      await fits(width);
      const actions=find('.pv-heading .actions .btn-primary');
      assert.ok(await find('[data-plan-grid] svg').isVisible());
      const buttons=await actions.evaluateAll(nodes=>nodes.map(n=>n.getBoundingClientRect().top));
      assert.equal(buttons.length,2);
      assert.equal(buttons[0],buttons[1], 'Entry buttons share a row at '+width);
      await screenshot('plan-select-'+mode+'-'+width);
    }
  }
  await press('.pv-pager','Next week');
  await selectionCount('4 selected · 2 outside dates');
  await pick('period').click();
  await selectionCount('5 selected · 2 outside dates');
  await pick('period').click();
  await selectionCount('3 selected · 2 outside dates');
  await press('.pv-pager','Today');
  await tap('[data-plan-weeks="4"]');
  await pick('period').click();
  await selectionCount('5 selected');
  await pick(today).click();
  await selectionCount('3 selected');
  await tap('[data-plan-weeks="2"]');
  await selectionCount('3 selected · 1 outside dates');
  await tap('[data-plan-range-toggle]');
  await find('[data-plan-range=from]').fill(past);
  await find('[data-plan-range=to]').fill(today);
  await press('.pv-bulk','Select range');
  await selectionCount('6 selected · 2 outside dates');
  await press('.pv-bulk','Clear');
  await selectionCount('0 selected');
  await tap('[data-plan-select]');
  assert.equal(await find('button.pv-day-head').count(),14);

  await render([item('passage',{...none,kind:'passage',destinations:[{label:''}]})]);
  assert.equal(await find(card('passage')+' .pv-group').innerText(),'Unassigned → Destination 1');

  // Same names, different IDs. Changing one set must leave all choices in the other.
  const groups=[...base.groups,{...base.groups[0],id:'d'},{...base.groups[0],id:'e',label:'Empty'}];
  const schedules=[...rows,item('second',{plan_id:'q',group_id:'d'}),item('third',{plan_id:'q'}),
    item('fourth',{group_id:'d'}),item('solo',{plan_id:'solo',plan_name:null})];
  const filter=key=>'[data-plan-filter="'+key+'"]';
  const picker='[data-plan-filters]';
  const todayIds=async()=>(await ids('.pv-day[aria-current=date]')).sort();
  await render(schedules,groups);
  await tap(picker);
  assert.equal(await find('[data-plan-filter^="group:"]').count(),3);
  assert.deepEqual(await find('.pv-choices').last().locator('label').allTextContents(),['Empty','Same · a','Same · d']);
  const titles=await find('.pv-choices').first().locator('label').allTextContents();
  assert.ok(titles.includes('One · p') && titles.includes('One · q') && titles.includes('Same · solo'));
  assert.ok(titles.some(name=>name.includes('6 items')));
  const search=find('[data-plan-search=plan]');
  await search.fill('ONE');
  assert.equal(await find('[data-plan-filter^="plan:"]').count(),2);
  await tap(filter('plan:p'));
  assert.equal(await search.inputValue(),'ONE');
  await tap(filter('group:a'));
  assert.deepEqual(await todayIds(),['timed']);
  assert.ok(await find(card('no-day')).isVisible());
  assert.deepEqual(await ids('.pv-outside'),['early']);
  await tap(filter('plan:q'));
  assert.deepEqual(await todayIds(),['third','timed']);
  await tap(filter('group:d'));
  assert.deepEqual(await todayIds(),['fourth','second','third','timed']);
  await fits(320);
  await page.evaluate(()=>window.scrollTo(0,0));
  await screenshot('plan-filters-phone');
  await fits(840);
  await fits(1366);
  await screenshot('plan-filters');
  await page.keyboard.press('Escape');
  assert.equal(await find(picker).getAttribute('aria-expanded'),'false');
  assert.match(await find('.pv-applied').innerText(),/One · q/);
  await tap('[data-plan-select]');
  await tap('[data-plan-range-toggle]');
  await press('.pv-bulk','Select range');
  assert.equal(await find('.pv-count').innerText(),'4 selected');
  await tap('[data-plan-view=list]');
  await groupBy('plan');
  await tap(picker);
  await tap(filter('group:d'));
  assert.equal(await find('.pv-count').innerText(),'2 selected');
  assert.equal(await find('.pv-past').innerText(),'Past items (1)');
  assert.equal(await find('.pv-block:has('+card('timed')+') .pv-progress').innerText(),'1 of 7 completed');
  await tap(filter('plan:q'));
  assert.equal(await find('.pv-count').innerText(),'1 selected');
  await tap('[data-plan-print=selected]');
  assert.deepEqual(await printed(),['timed']);
  await click('pp-close');
  await tap('[data-plan-select]');
  await tap('[data-plan-print=today]');
  assert.deepEqual(await printed(),['timed']);
  await render([...schedules,item('new'),item('hidden',{group_id:'d'})],groups);
  assert.deepEqual(await printed(),['timed','new']);
  await click('pp-close');
  await tap('.pv-list-head .pv-more summary');
  await tap('[data-plan-print=plan]');
  assert.deepEqual(await printed(),['early','timed','new','later']);
  await click('pp-close');
  await tap(filter('group:e'));
  await tap(filter('group:a'));
  assert.match(await find('.pv-empty').innerText(),/No items match/);
  assert.ok(await find('[data-plan-select]').isDisabled());
  await fits(320);
  await page.evaluate(()=>window.scrollTo(0,0));
  await screenshot('plan-list-filters-phone');
  await tap('[data-plan-view=calendar]');
  assert.equal(await find('.pv-day').count(),14);
  assert.match(await find('.pv-empty').innerText(),/No items match/);
  await press('.pv-applied','Clear filters');
  assert.ok(await find(card('ended')).isVisible());
  assert.equal(await find('[data-plan-status=canceled]').isChecked(),false);
  await tap(filter('group:d'));
  await render(schedules,groups.map(g=>g.id==='d'?{...g,status:'ended'}:g));
  assert.equal(await find(filter('group:d')).count(),0);
  assert.equal(await find('.pv-applied').count(),0);
  assert.ok(await find(card('task')).isVisible());
  await tap(picker);
  await tap(picker);
  await page.keyboard.press('Escape');
  assert.equal(await find('#pv-filter-panel').isVisible(),false);
  // Project both delivery orders without writing the synthetic IDs to the worker.
  await page.evaluate(()=>$(document).on('shiny:inputchanged',event=>{
    if (event.name==='plan_request') event.preventDefault();
  }));
  const dispatch=custom=>page.evaluate(value=>Shiny.shinyapp.dispatchMessage(JSON.stringify({custom:value})),custom);
  const reply=version=>dispatch({'cultr-plan-result':{ok:true,version,result:{}}});
  const snapshot=(version,status)=>dispatch({'cultr-plans':{...base,version,
    items:[item('delivery',{kind:'task',revision:version,status})]}});
  await page.setViewportSize({width:1280,height:850});
  await snapshot(1,'pending');
  await find('[data-plan-status=completed]').uncheck();
  const check='[data-plan-task=delivery]';
  await tap(check);
  await reply(2);
  assert.equal(await find('[data-cue=plan]').count(),0);
  await snapshot(2,'completed');
  assert.ok(await find(check).isHidden());
  await press('#plan_notice','View');
  assert.ok(await find(check).isChecked());
  assert.ok(await find(card('delivery')+'[data-cue=plan]').isVisible());
  await tap(check);
  await snapshot(3,'pending');
  assert.equal(await find('[data-cue=plan]').count(),0);
  await reply(3);
  assert.ok(await find(card('delivery')+'[data-cue=plan]').isVisible());
  await tap(check);
  await dispatch({'cultr-plan-result':{ok:false,error:'Reopen the item.'}});
  assert.equal(await find('[data-cue=plan]').count(),0);
  assert.ok(!await find(check).isChecked());
  await press('#plan_notice','Dismiss');
  assert.deepEqual(errors,[]);
  console.log('PASS: Calendar and List, aligned columns, clipped notes, grouping, filters, selections, print scope and keyboard actions.');
});
