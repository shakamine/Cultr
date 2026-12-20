import assert from 'node:assert/strict';

globalThis.window = {};
globalThis.location = {pathname:'/app/'};
const values = new Map();
globalThis.localStorage = {
  getItem: key => values.get(key) ?? null,
  setItem: (key,value) => values.set(key,value),
  removeItem: key => values.delete(key)
};
await import('../src/ai_history.js');

const id = n => n.toString(16).padStart(32,'0');
const reply = {
  question:'What about both?', answer:'H11 and H13.', partial:true, message:'Further records were not checked.',
  page:{name:'compare',group_id:id(11),group_ids:[id(11),id(13)]},
  references:[{group_id:id(13),label:'H13'}],selection:'quick',used:'Fixture',fallback:true
};
const chat = n => ({id:id(n),updated:n,turns:[reply]});

const store = window.cultrChatHistory();
assert.equal(store.enabled(),true);
assert.deepEqual(store.list(),[]);
assert.ok(store.save({...chat(1),api_key:'secret',turns:[
  {type:'error',question:'secret',answer:'secret'},
  {type:'answer',...reply,tool_calls:['secret'],messages:[{content:'secret'}],token:'secret',
    page:{...reply.page,notes:'secret'},references:[{...reply.references[0],note:'secret'},{label:'secret'}]}
]}));
assert.ok(!values.get(store.key).includes('secret'));
assert.deepEqual(store.list(),[chat(1)]);
const groups = Array.from({length:8},(_,i) => id(i+1));
const page = {name:'plans',group_ids:groups,group_ids_total:11,plan_ids:groups,plan_ids_total:9};
assert.ok(store.save({...chat(2),turns:[{...reply,page,help_topics:['split','<tag>',false,'../file']}]}));
assert.deepEqual(store.list()[0].turns[0].page,page);
assert.deepEqual(store.list()[0].turns[0].help_topics,['split']);
assert.ok(store.remove(id(2)));
assert.ok(!store.save({...chat(2),turns:[{question:'No answer'}]}));
assert.deepEqual(store.list(),[chat(1)]);

for (let n=2;n<=12;n++) assert.ok(store.save(chat(n)));
assert.deepEqual(store.list().map(c=>c.updated),[12,11,10,9,8,7,6,5,4,3]);
const retry = {...chat(3),updated:13,turns:[reply,{...reply,answer:'Second answer'}]};
assert.ok(store.save(retry));
assert.deepEqual(store.list()[0],retry);
assert.equal(store.list().length,10);
assert.ok(store.remove(id(12)));
assert.equal(store.list().length,9);
assert.ok(!store.list().some(c => c.id===id(12)));

// A disabled browser keeps its older conversations for later resumption or deletion.
const otherTab = window.cultrChatHistory();
const prior = values.get(store.key);
assert.ok(store.setEnabled(false));
assert.equal(otherTab.enabled(),false);
assert.equal(otherTab.save(chat(14)),false);
assert.equal(values.get(store.key),prior);
location.pathname = '/second/';
const second = window.cultrChatHistory();
assert.ok(second.enabled());
assert.deepEqual(second.list(),[]);
assert.ok(second.save(chat(14)));
assert.ok(store.clear());
assert.equal(otherTab.enabled(),false);
assert.ok(otherTab.setEnabled(true));
assert.ok(store.enabled());
assert.deepEqual(second.list(),[chat(14)]);
assert.deepEqual(store.list(),[]);

// Corrupt or malformed data cannot add arbitrary fields to the next question.
for (const raw of ['{','null','{}']) {
  values.set(store.key,raw);
  assert.deepEqual(store.list(),[]);
}
values.set(store.key,JSON.stringify([null,{...chat(1),id:'invalid'},{...chat(2),updated:'bad'},
  {...chat(3),turns:[null]},{...chat(4),toolResult:'secret'}]));
assert.deepEqual(store.list(),[chat(4)]);

// A full store keeps earlier conversations. A blocked store stays private.
const previous = values.get(store.key);
localStorage.setItem = () => {throw new Error('quota');};
assert.equal(store.save(chat(5)),false);
assert.equal(values.get(store.key),previous);
assert.equal(store.setEnabled(false),false);
assert.equal(store.enabled(),false);
Object.defineProperty(globalThis,'localStorage',{get(){throw new Error('storage denied');}});
assert.equal(second.enabled(),false);
assert.deepEqual(second.list(),[]);
assert.equal(second.setEnabled(true),false);
assert.equal(second.save(chat(6)),false);
assert.equal(second.remove(id(14)),false);
assert.equal(second.clear(),false);
console.log('PASS: per-app chat history, limits, privacy, deletion, quota and unavailable storage.');
