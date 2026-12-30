// Exercise the user-facing editor, preview and Chromium print engine on a fresh fixture.
import assert from 'node:assert/strict';
import {join} from 'node:path';

export async function exercisePlanPrint({page,click,fill,tap,press,set,screenshot,openGroup}) {
  const row = (n,key) => '.pe-row:nth-child('+n+') [name="'+key+'"]';
  const card = title => '.pv-open[title*="'+title+'"]';
  const value = selector => page.locator(selector).inputValue();
  const closed = () => page.locator('#plan_dialog[open]').waitFor({state:'detached'});
  const pages = page.locator('#plan_dialog .pp-page');
  const rows = page.locator('#plan_dialog .pp-row');
  const contents = async () => (await pages.allInnerTexts()).join(' ');
  const waitCount = (selector,n) => page.waitForFunction(
    ([s,count]) => document.querySelectorAll(s).length===count,[selector,n]);

  async function layout(width,height) {
    await page.setViewportSize({width,height});
    await page.waitForFunction(w => window.innerWidth===w &&
      [document.documentElement,document.querySelector('#plan_dialog')].every(n=>n.scrollWidth<=n.clientWidth+1),width);
    await screenshot('plan-print-'+width);
  }
  async function pdf(paper,w,h) {
    await set('#pp-paper',paper);
    await pages.nth(1).waitFor();
    const count = await pages.count();
    assert.ok(await pages.evaluateAll(sheets => sheets.every((sheet,i)=>{
      const list = sheet.querySelector('.pp-list');
      return sheet.querySelector('.pp-row') && sheet.querySelector('.pp-footer')?.innerText.trim() &&
        list.scrollHeight<=list.clientHeight+1 && list.firstElementChild.matches('.pp-day') &&
        list.lastElementChild.matches('.pp-row') && /\d\d:\d\d$/.test(sheet.querySelector('.pp-stamp').textContent) &&
        sheet.querySelector('.pp-number').textContent===(i+1)+' / '+sheets.length;
    })),paper+' page contents');
    const directory = process.env.CULTR_SCREENSHOTS;
    const format = await value('#pp-format');
    const bytes = await page.pdf({preferCSSPageSize:true,printBackground:true,
      path:directory ? join(directory,'plan-print-'+format+'-'+paper+'-'+(await value('#pp-grouping'))+'.pdf') : undefined});
    // Chromium emits plain-text page dictionaries even when the content streams are compressed.
    const raw = bytes.toString('latin1');
    assert.equal(raw.match(/\/Type\s*\/Page\b/g)?.length,count,paper+' page count');
    const boxes = Array.from(raw.matchAll(/\/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]/g));
    assert.ok(boxes.length && boxes.every(([,x,y])=>Math.abs(x-w)<2 && Math.abs(y-h)<2),paper+' PDF dimensions');
    await page.waitForFunction(()=>!document.querySelector('.pp-output, body.pp-printing'));
  }

  const current = page.locator('[data-plan-day][aria-current=date]');
  const today = await current.getAttribute('data-plan-day');
  const dates = await page.locator('[data-plan-day]').evaluateAll(days=>days.map(n=>n.dataset.planDay));
  const index=dates.indexOf(today), gap=dates[index+1], later=dates[index+2], last=dates[index+4];
  const name='Print checks', title='Morning <b>review</b>', notes='Memo <i>text</i> & file ID';
  async function task(n,title,day=today,time='') {
    if (n===1) {
      await tap('#details [data-schedule]');
      await page.click('#pe-advanced');
      await fill('pe-name',name);
      await tap('.pe-more summary');
      await tap('[name=show_time]');
    } else await click('pe-another');
    await set(row(n,'kind'),'task');
    await set(row(n,'title'),title);
    await set(row(n,'day'),day);
    if (time) await set(row(n,'time'),time);
  }
  async function savePlan(total) {
    await click('pe-save');
    await closed();
    await waitCount('[data-plan-item]',total);
  }
  await openGroup('G01');
  await task(1,'Any time review');
  await task(2,title,today,'09:15');
  await set(row(2,'notes'),notes);
  await task(3,'Already done',today,'13:00');
  await task(4,'Canceled task');
  await click('pe-another');
  await set(row(5,'kind'),'passage');
  await set(row(5,'time'),'16:30');
  await set(row(5,'destination_label'),'Future G02');
  await tap('.pe-row:nth-child(5) .pe-add-output');
  await tap('.pe-row:nth-child(5) .pe-add-output');
  await task(6,'Later review',later);
  await task(7,'Undated','');
  await set(row(7,'group'),'');
  await savePlan(7);

  // Same name, different plan ID. Long rows exercise pagination on a single date.
  await task(1,'Separate plan',today,'12:00');
  await task(2,'Long entry',last);
  await set(row(2,'notes'),'Reference number and reviewer notes. '.repeat(22));
  for (let n=0;n<11;n++) await tap('.pe-row:last-child .pe-duplicate');
  await savePlan(20);
  await click('tab_plans');
  await tap('[data-plan-view=list]');
  const id = title => page.locator(card(title)).getAttribute('data-plan-open');
  const morning=await id('Morning'), other=await id('Separate plan'), passage=await id('Passage');
  const any=await id('Any time review'), done=await id('Already done'), next=await id('Later review');
  const undated=await id('Undated');
  await tap('[data-plan-task="'+done+'"]');
  await page.locator('.pv-completed').waitFor();
  await tap('[data-plan-status=canceled]');
  await tap(card('Canceled task'));
  await press('.plan-actions','More actions');
  await press('#plan_more_panel','Cancel item');
  await press('.plan-actions','Cancel item');
  await closed();
  await page.locator('.pv-canceled').waitFor();
  const itemState = () => page.locator('.pv-item').evaluateAll(items=>items.map(n=>[
    n.dataset.planItem,n.querySelector('.pv-open').title,
    n.classList.contains('pv-completed'),n.classList.contains('pv-canceled')]));
  const initial = await itemState();
  // The browser context uses a different calendar date from the schedule zone.
  assert.notEqual(await page.evaluate(()=>new Date().toLocaleDateString('sv-SE')),today);
  const rowIds = () => rows.evaluateAll(items=>items.map(r=>r.dataset.id));
  async function ids(expected) {
    await waitCount('#plan_dialog .pp-row',expected.length);
    assert.deepEqual(await rowIds(),expected);
  }
  await tap('[data-plan-print=today]');
  await ids([morning,other,passage,any]);
  assert.equal(await value('#pp-scope'),'today');
  assert.equal(await value('#pp-format'),'checklist');
  assert.equal(await value('#pp-paper'),'Letter');
  assert.deepEqual(await page.evaluate(()=>['pp-names','pp-notes','pp-completed'].map(id=>document.getElementById(id).checked)),
    [false,true,false]);
  const text = await contents();
  for (const term of [title,notes,'09:15','G01','Future G02','Passage']) assert.ok(text.includes(term),term);
  assert.ok(!text.includes(name));
  const unnamed = rows.locator('.pp-unknown:has(.pp-blank) strong');
  assert.deepEqual(await unnamed.allTextContents(),['Destination 2','Destination 3']);
  await set('#pp-format','worksheet');
  await ids([morning,other,passage,any]);
  assert.deepEqual(await unnamed.allTextContents(),['Destination 2','Destination 3']);
  assert.equal(await page.locator('#pp-notes').isVisible(),false);
  assert.ok(!(await contents()).includes(notes));
  assert.ok((await contents()).includes('Concentration'));
  await set('#pp-format','checklist');
  assert.ok((await contents()).includes(notes));
  assert.equal(await page.locator('#pp-print').isDisabled(),false);
  await layout(320,720);
  await layout(1366,900);
  await tap('#pp-completed');
  await ids([morning,other,done,passage,any]);
  assert.equal(await page.locator('#plan_dialog .pp-done').count(),1);
  await tap('#pp-names');
  await tap('#pp-notes');
  const detailed = await contents();
  assert.ok(detailed.includes(name) && !detailed.includes('Memo'));
  await click('pp-close');

  // An empty day and an inverted range cannot be printed. Day headings skip gaps.
  await tap('[data-plan-print=today]');
  await set('#pp-scope','range');
  await set('#pp-from',gap);
  await set('#pp-to',gap);
  await page.locator('#pp-print:disabled').waitFor();
  await set('#pp-from',later);
  await page.locator('#pp-print:disabled').waitFor();
  await set('#pp-from',today);
  await set('#pp-to',later);
  await ids([morning,other,passage,any,next]);
  assert.equal(await page.locator('#plan_dialog .pp-day').count(),2);
  assert.equal(await pages.count(),1);
  await set('#pp-to',last);
  await waitCount('#plan_dialog .pp-row',17);
  assert.equal(new Set(await rowIds()).size,17);
  await pdf('Letter',612,792);
  await pdf('A4',595,842);
  await set('#pp-grouping','plan');
  await set('#pp-sort','culture');
  const groups=pages.first().locator('.pp-section strong');
  assert.notEqual(await groups.first().textContent(),await groups.nth(1).textContent());
  assert.ok((await groups.first().innerText()).includes(name));
  await screenshot('plan-print-grouped');
  await pdf('Letter',612,792);
  await pdf('A4',595,842);
  await set('#pp-format','worksheet');
  await set('#pp-grouping','operation');
  await pdf('A4',595,842);
  await pdf('Letter',612,792);
  await set('#pp-grouping','none');
  await set('#pp-sort','time');
  await pdf('A4',595,842);
  await pdf('Letter',612,792);
  await click('pp-close');

  // Invoking Print on a plan with a duplicate name still targets one plan only.
  await tap('[data-plan-grouping=plan]');
  const block='.pv-block:has([data-plan-item="'+morning+'"])';
  await tap(block+' .pv-more summary');
  await tap(block+' [data-plan-print=plan]');
  await ids([morning,passage,any,next]);
  assert.equal(await value('#pp-scope'),'plan');
  assert.ok(await value('#pp-plan'));
  await click('pp-close');
  await tap('[data-plan-grouping=date]');
  await tap('[data-plan-select]');
  await tap(card('Canceled task'));
  assert.ok(await page.locator('[data-plan-print=selected]').isDisabled());
  await tap(card('Undated'));
  await tap('[data-plan-view=calendar]');
  for (const title of ['Later review','Morning','Already done']) await tap(card(title));
  await tap('[data-plan-print=selected]');
  await ids([morning,next,undated]);
  assert.equal(await rows.last().locator('.pp-group').innerText(),'Unassigned');
  assert.equal(await value('#pp-scope'),'selected');
  await tap('#pp-completed');
  await ids([morning,done,next,undated]);
  await set('#pp-grouping','culture');
  await ids([morning,done,next,undated]);
  assert.equal(await pages.locator('.pp-section strong').last().innerText(),'Unassigned');
  assert.match(await pages.locator('.pp-day').last().innerText(),/Date open/);
  await click('pp-close');
  await tap('[data-plan-view=list]');
  assert.equal(await page.locator('.pv-selected').count(),5);
  await tap('[data-plan-select]');
  assert.deepEqual(await itemState(),initial);
}
