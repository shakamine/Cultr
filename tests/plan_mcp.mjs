import assert from 'node:assert/strict';
import {runBrowser} from './browser_session.mjs';

const url=process.argv[2];
await runBrowser(url,'plan-mcp',async ({page,click})=>{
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
});
