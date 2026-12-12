// Exercise the user-facing editor, preview and Chrome print engine on a fresh fixture.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

export async function exercisePlanPrint({send,session,click,fill,until,evaluate}) {
  const el=s=>'document.querySelector('+JSON.stringify(s)+')';
  const all=s=>'Array.from(document.querySelectorAll('+JSON.stringify(s)+'))';
  const row=(n,key)=>'.pe-row:nth-child('+n+') [name="'+key+'"]';
  const card=title=>'.pv-open[title*="'+title+'"]';
  const closed='!'+el('#plan_dialog')+'.open';
  const pages=all('#plan_dialog .pp-page');
  const rows=all('#plan_dialog .pp-row');
  const contents=()=>evaluate(pages+'.map(p=>p.innerText).join(" ")');
  const value=s=>evaluate(el(s)+'.value');
  const disabled=el('#pp-print')+'.disabled';

  async function tap(s) {
    await until(el(s)+'?.getClientRects().length',s);
    await evaluate(el(s)+'.click()');
  }
  async function set(s,v) {
    await until(el(s)+'?.getClientRects().length',s);
    await evaluate('(()=>{const f='+el(s)+';f.value='+JSON.stringify(v)+
      ';for(const type of ["input","change"]) f.dispatchEvent(new Event(type,{bubbles:true}))})()');
    assert.equal(await value(s),v,s);
  }
  async function layout(width,height) {
    await send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<721},session);
    await until('window.innerWidth==='+width+' && [document.documentElement,'+el('#plan_dialog')+
      '].every(n=>n.scrollWidth<=n.clientWidth+1)','print layout at '+width);
    if (process.env.CULTR_SCREENSHOTS) {
      const shot=await send('Page.captureScreenshot',{format:'png'},session);
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,'plan-print-'+width+'.png'),Buffer.from(shot.data,'base64'));
    }
  }
  async function pdf(paper,w,h) {
    await set('#pp-paper',paper);
    await until(pages+'.length>1 && '+pages+'.every(p=>p.querySelector(".pp-row") && p.querySelector(".pp-footer")?.innerText.trim())',
      'multiple populated preview pages with footers');
    const count=await evaluate(pages+'.length');
    assert.ok(await evaluate(pages+'.every((p,i,all)=>{'+
      'const list=p.querySelector(".pp-list");'+
      'return list.scrollHeight<=list.clientHeight+1 && list.firstElementChild.matches(".pp-day") && '+
      'list.lastElementChild.matches(".pp-row") && p.querySelector(".pp-stamp").textContent.includes("UTC") && '+
      'p.querySelector(".pp-number").textContent===(i+1)+" / "+all.length;})'),paper+' page contents');
    const {data}=await send('Page.printToPDF',{preferCSSPageSize:true,printBackground:true},session);
    const bytes=Buffer.from(data,'base64');
    if (process.env.CULTR_SCREENSHOTS)
      writeFileSync(join(process.env.CULTR_SCREENSHOTS,'plan-print-'+paper+'.pdf'),bytes);
    // Chromium emits plain-text page dictionaries even when the content streams are compressed.
    const raw=bytes.toString('latin1');
    assert.equal(raw.match(/\/Type\s*\/Page\b/g)?.length,count,paper+' page count');
    const boxes=Array.from(raw.matchAll(/\/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]/g));
    assert.ok(boxes.length && boxes.every(([,x,y])=>Math.abs(x-w)<2 && Math.abs(y-h)<2),paper+' PDF dimensions');
    await until('!document.querySelector(".pp-output,body.pp-printing")','restore preview after printing');
  }

  await until(el('[data-plan-day][aria-current=date]')+' && '+el('#details [data-schedule]'),'calendar and group');
  const dates=await evaluate(all('[data-plan-day]')+'.map(n=>n.dataset.planDay)');
  const today=await evaluate(el('[data-plan-day][aria-current=date]')+'.dataset.planDay');
  const index=dates.indexOf(today), gap=dates[index+1], later=dates[index+2], last=dates[index+4];
  const name='Print checks', title='Morning <b>review</b>', notes='Memo <i>text</i> & file ID';
  async function task(n,title,day=today,time='') {
    if (n===1) {
      await tap('#details [data-schedule]');
      await fill('pe-name',name);
    } else await click('pe-another');
    await set(row(n,'kind'),'task');
    await set(row(n,'title'),title);
    await set(row(n,'day'),day);
    if (time) await set(row(n,'time'),time);
  }
  await task(1,'Any time review');
  await task(2,title,today,'09:15');
  await set(row(2,'notes'),notes);
  await task(3,'Already done',today,'13:00');
  await task(4,'Canceled task');
  await click('pe-another');
  await set(row(5,'kind'),'passage');
  await set(row(5,'time'),'16:30');
  await tap('.pe-row:nth-child(5) .pe-add-output');
  await set(row(5,'destination_label'),'Future G02');
  await task(6,'Later review',later);
  await task(7,'Undated','');
  await set(row(7,'group'),'');
  await click('pe-save');
  await until(closed+' && '+all('[data-plan-item]')+'.length===7','first plan');

  // Same name, different plan ID. Long rows exercise pagination on a single date.
  await task(1,'Separate plan',today,'12:00');
  await task(2,'Long entry',last);
  await set(row(2,'notes'),'Reference number and reviewer notes. '.repeat(22));
  for (let n=0;n<11;n++) await tap('.pe-row:last-child .pe-duplicate');
  await click('pe-save');
  await until(closed+' && '+all('[data-plan-item]')+'.length===20','second plan');
  await click('tab_plans');
  await tap('[data-plan-view=agenda]');
  const id=title=>evaluate(el(card(title))+'.dataset.planOpen');
  const morning=await id('Morning'), other=await id('Separate plan'), passage=await id('Passage');
  const any=await id('Any time review'), done=await id('Already done'), next=await id('Later review');
  const undated=await id('Undated');
  await tap('[data-plan-task="'+done+'"]');
  await until('!!'+el('.pv-completed'),'completed item');
  await tap('[data-plan-status=canceled]');
  await tap(card('Canceled task'));
  const cancel=all('.plan-actions button')+'.find(b=>b.textContent==="Cancel item")';
  await evaluate(cancel+'.click()');
  await evaluate(cancel+'.click()');
  await until(closed+' && !!'+el('.pv-canceled'),'canceled item visible in Plans');
  const itemState=()=>evaluate(all('.pv-item')+'.map(n=>[n.dataset.planItem,n.querySelector(".pv-open").title,'+
    'n.classList.contains("pv-completed"),n.classList.contains("pv-canceled")])');
  const initial=await itemState();
  // Put the browser on a different date from the configured schedule zone.
  for (const timezoneId of ['Pacific/Kiritimati','Pacific/Pago_Pago']) {
    await send('Emulation.setTimezoneOverride',{timezoneId},session);
    if (await evaluate('new Date().toLocaleDateString("sv-SE")')!==today) break;
  }
  assert.notEqual(await evaluate('new Date().toLocaleDateString("sv-SE")'),today);
  const ids=async expected=>{
    await until(rows+'.length==='+expected.length,'preview item count '+expected.length);
    assert.deepEqual(await evaluate(rows+'.map(r=>r.dataset.id)'),expected);
  };
  await tap('[data-plan-print=today]');
  await ids([morning,other,passage,any]);
  assert.equal(await value('#pp-scope'),'today');
  assert.equal(await value('#pp-paper'),'Letter');
  assert.deepEqual(await evaluate('["pp-names","pp-notes","pp-completed"].map(id=>document.getElementById(id).checked)'),
    [false,true,false]);
  const text=await contents();
  for (const term of [title,notes,'09:15','G01','Future G02','Passage']) assert.ok(text.includes(term),term);
  assert.ok(!text.includes(name));
  assert.equal(await evaluate(disabled),false);
  await layout(320,720);
  await layout(1366,900);
  await tap('#pp-completed');
  await ids([morning,other,done,passage,any]);
  assert.equal(await evaluate(all('#plan_dialog .pp-done')+'.length'),1);
  await tap('#pp-names');
  await tap('#pp-notes');
  await until(pages+'.some(p=>p.innerText.includes("Print checks")) && '+pages+'.every(p=>!p.innerText.includes("Memo"))',
    'print detail toggles');
  await click('pp-close');

  // An empty day and an inverted range cannot be printed. Day headings skip gaps.
  await tap('[data-plan-print=today]');
  await set('#pp-scope','range');
  await set('#pp-from',gap);
  await set('#pp-to',gap);
  await until(disabled,'no matching items');
  await set('#pp-from',later);
  await until(disabled,'inverted range');
  await set('#pp-from',today);
  await set('#pp-to',later);
  await ids([morning,other,passage,any,next]);
  assert.equal(await evaluate(all('#plan_dialog .pp-day')+'.length'),2);
  assert.equal(await evaluate(pages+'.length'),1);
  await set('#pp-to',last);
  await until(rows+'.length===17','extended date range');
  assert.equal(await evaluate('new Set('+rows+'.map(r=>r.dataset.id)).size'),17);
  await pdf('Letter',612,792);
  await pdf('A4',595,842);
  await click('pp-close');

  // Invoking Print on a plan with a duplicate name still targets one plan only.
  await tap('[data-plan-view=plan]');
  await tap('.pv-block:has([data-plan-item="'+morning+'"]) [data-plan-print=plan]');
  await ids([morning,passage,any,next]);
  assert.equal(await value('#pp-scope'),'plan');
  assert.ok(await value('#pp-plan'));
  await click('pp-close');
  await tap('[data-plan-view=agenda]');
  await tap('[data-plan-select]');
  await tap(card('Canceled task'));
  assert.ok(await evaluate(el('[data-plan-print=selected]')+'.disabled'));
  await tap(card('Undated'));
  await tap('[data-plan-view=calendar]');
  for (const title of ['Later review','Morning','Already done']) await tap(card(title));
  await tap('[data-plan-print=selected]');
  await ids([morning,next,undated]);
  assert.equal(await value('#pp-scope'),'selected');
  await tap('#pp-completed');
  await ids([morning,done,next,undated]);
  await click('pp-close');
  await tap('[data-plan-view=agenda]');
  assert.equal(await evaluate(all('.pv-selected')+'.length'),5);
  await tap('[data-plan-select]');
  assert.deepEqual(await itemState(),initial);
}
