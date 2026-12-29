import assert from 'node:assert/strict';

globalThis.window = {};
await import('../src/plan_record.js');
const day='2026-12-29';
const item={id:'a',day,group_id:'original',kind:'observe',status:'pending'};
const match=(items,group='original',date=day)=>window.cultrPlanMatch(items,group,'observe',date);
const other={...item,id:'b',day:'2026-12-28'};
assert.equal(match([other,item]),'a');
assert.equal(match([item,other],'original',other.day),'b');
assert.equal(match([item,{...item,id:'later',time:'15:00'}]),'');
assert.equal(match([item],null),'');
assert.equal(match([item],'original',null),'');
for (const excluded of [
  {day:null},{group_id:null},{group_id:'reused'},{kind:'feed'},{planned_id:'future'},
  {needs_review:true},{status:'completed'},{status:'canceled'}
]) {
  assert.equal(match([{...item,...excluded}]),'');
}
const quick={id:'c',kind:'observe',day,group:'original'};
assert.equal(match([quick]),'c');
assert.equal(match([{...quick,review:true}]),'');
console.log('PASS: exact group, operation and lab date, pending and unambiguous only.');
