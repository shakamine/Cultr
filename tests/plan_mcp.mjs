import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

const url=process.argv[2];
await runBrowser(url,'plan-mcp',async ({page,click,tap})=>{
  async function call(name,args) {
    const response=await page.request.post(url+'mcp',{
      headers:{Accept:'application/json, text/event-stream'},
      data:{jsonrpc:'2.0',id:1,method:'tools/call',params:{name,arguments:args}}
    });
    const {result}=await response.json();
    assert.equal(result.isError,false,JSON.stringify(result.structuredContent));
    return result.structuredContent;
  }
  await page.locator('#current_table').waitFor();
  await click('tab_plans');
  const today=page.locator('[data-plan-day][aria-current=date]');
  const day=await today.getAttribute('data-plan-day');
  const title='Review the schedule';
  const row=today.locator('.pv-item').filter({hasText:title});
  const draft=await call('preview_plan_changes',{changes:[{action:'create',kind:'task',title,day}]});
  assert.equal(await row.count(),0);
  const result=await call('commit_operation',{draft_id:draft.draft_id,request_id:'create-visit'});
  await row.waitFor();
  const cancel=await call('preview_plan_changes',{changes:[{action:'cancel',item_id:result.created.ids[0]}]});
  await call('commit_operation',{draft_id:cancel.draft_id,request_id:'cancel-visit'});
  await row.waitFor({state:'detached'});
  console.log('PASS: open Plans refreshes on external schedule changes without a page reload.');

  // Remove a destination before choosing it for the first time on another row.
  const pair=await call('preview_plan_changes',{changes:[
    {action:'create',kind:'passage',day,plan_name:'Branches',destinations:[
      {planned_key:'alpha',planned_label:'Alpha'},{planned_key:'beta',planned_label:'Beta'}]},
    {action:'create',kind:'task',day,title:'Inspect'},
    {action:'create',kind:'thaw',day,plan_key:'other',destinations:[{planned_key:'beta',planned_label:'Beta'}]}
  ]});
  const {created}=await call('commit_operation',{draft_id:pair.draft_id,request_id:'branches'});
  await today.getByText('Inspect').waitFor();
  await tap('[data-plan-view=list]');
  await tap('[data-plan-grouping=plan]');
  const plan=page.locator('.pv-block').filter({hasText:'Branches'});
  await plan.getByRole('button',{name:'Edit',exact:true}).click();
  await tap('.pe-destination .pe-remove');
  await tap('.pe-collapsed .pe-row-toggle');
  const target=page.locator('.pe-row').last().locator('[name=group]');
  await target.selectOption('planned:'+created.groups.alpha);
  await click('pe-preview');
  assert.match(await target.evaluate(e=>e.validationMessage),/Alpha.*start/);
  assert.ok(await page.locator('#pe-save').isHidden());
  await target.selectOption('planned:'+created.groups.beta);
  // Another plan still starts Beta, even if this Passage drops it too.
  await tap('.pe-destination .pe-remove');
  assert.equal(await page.locator('.pe-destination').count(),0);
  await click('pe-preview');
  await click('pe-save');
  await page.locator('#plan_dialog').waitFor({state:'hidden'});
  assert.match(await plan.locator('.pv-open').filter({hasText:'Inspect'}).innerText(),/Beta/);
  console.log('PASS: a new follow-up needs a remaining start for a removed destination.');
});
