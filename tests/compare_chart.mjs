import assert from 'node:assert/strict';

// Exercise the real SVG renderer without a browser or a database.
class Element extends EventTarget {
  children=[];
  style={setProperty:(k,v)=>this.style[k]=v};
  classList={add:k=>this[k]=true,remove:k=>delete this[k],toggle:(k,v)=>this[k]=v};
  constructor(tag) { super();this.tag=tag; }
  append(node) { this.children.push(node);node.parent=this; }
  replaceChildren() { this.children=[]; }
  remove() { this.parent.children=this.parent.children.filter(e=>e!==this); }
  setAttribute(k,v) { this[k]=v; }
  getComputedTextLength() { return this.textContent.length*7; }
  querySelector(tag) { return this.children.find(el=>el.tag===tag); }
  focus() {}
  all() { return this.children.flatMap(e=>[e,...e.all()]); }
}
globalThis.window={};
globalThis.document=Object.assign(new EventTarget(),{
  createElementNS:(_,tag)=>new Element(tag),createElement:tag=>new Element(tag)
});
globalThis.ResizeObserver=class { observe() {} disconnect() {} };
globalThis.cancelAnimationFrame=()=>{};
await import('../src/compare_chart.js');
const host=Object.assign(new Element('div'),{clientWidth:850,clientHeight:300});
const chart=window.cultrCompareChart(host);
const nodes=cls=>host.all().filter(n=>n.class===cls || n.className===cls);
const mark=id=>nodes('cp-mark').find(n=>n['data-event-id']===id);
const points=()=>nodes('cp-mark').filter(n=>n['data-kind']==='observe');
const lines=()=>nodes('cp-segment');
const events=new Map();
function record(id,date,kind,pct) {
  const occurred_at='2026-12-0'+date;
  events.set(id,{id,kind,occurred_at,time_label:occurred_at,sort_at:occurred_at+'T00:00:00Z',
    confluence_pct:pct,value_basis:id==='b'?'estimate':'measured',scope:'representative'});
}
record('first',1,'observe',11);
record('common',2,'observe',32);
record('feed',2,'feed');
record('split',3,'split_group');
record('treat',4,'treat');
record('fork',4,'split_group');
record('a',5,'observe',80);
record('b',6,'observe',52);
record('c',7,'observe',41);
const a={id:'A',display:'A',reference:true,color:'teal',start_label:'2026-12-01',
  event_ids:['first','common','feed','split','a']};
const b={...a,id:'B',display:'B',reference:false,color:'blue',
  event_ids:['first','common','feed','split','treat','fork','b']};
const c={...b,id:'C',display:'C',color:'orange',event_ids:[...b.event_ids.slice(0,-1),'c']};
let opened;
const render=(series,options={})=>chart.update({series,events,axis:'elapsed',zone:'UTC',metric:'confluence_pct',
  treat:true,feed:true,onOpen:id=>opened=id,...options});

render([a]);
assert.equal(lines().length,2);
assert.ok(points().every(n=>n['cp-reading']));
assert.ok(!mark('feed')['cp-reading']);
assert.ok(!lines().some(l=>l.x2===nodes('cp-separation')[0].x1));
render([a,b]);
assert.equal(points().length,4);
assert.equal(lines().length,4);
assert.equal(mark('a').children[1].fill,'currentColor');
assert.equal(mark('b').children[1].fill,'white');
const x=nodes('cp-separation')[0].x1;
const stem=lines().find(l=>l.x2===x);
const branches=lines().filter(l=>l.x1===x);
assert.equal(branches.length,2);
assert.ok(branches.every(l=>l.y1===stem.y2));
const continuing=branches.find(l=>l.style.color==='teal');
assert.ok(Math.abs(stem.y2-(stem.y1+(continuing.y2-stem.y1)/3))<1e-8);
assert.ok(branches.some(l=>l.style.color==='blue'));
chart.highlight('B');
assert.equal(stem.style.color,'blue');
assert.equal(mark('common').style.color,'blue');
assert.ok(mark('a')['cp-dim'] && !mark('common')['cp-dim']);
chart.highlight(null);
assert.equal(stem.style.color,'teal');
mark('common').dispatchEvent(new Event('pointerenter'));
assert.ok(nodes('cp-tooltip')[0].children.some(n=>n.textContent.includes('Shared by A, B')));
mark('common').dispatchEvent(new Event('click'));
assert.equal(opened,'common');

render([a,b,c],{axis:'calendar',feed:false,treat:false});
assert.ok(!mark('feed') && !mark('treat'));
assert.equal(points().length,5);
assert.equal(nodes('cp-separation').length,2);
assert.equal(lines().length,6);
for (const guide of nodes('cp-separation')) {
  const incoming=lines().find(l=>l.x2===guide.x1);
  assert.equal(lines().filter(l=>l.x1===guide.x1 && l.y1===incoming.y2).length,2);
}
render([a,{...b,event_ids:['first','common','b']}]);
assert.equal(lines().length,3); // No shared split between readings.
render([a,{...b,event_ids:['first','common','split']}]);
assert.equal(lines().length,2); // No observation after separation on B.
record('b',5,'observe',80);
render([a,b]);
mark('a').dispatchEvent(new Event('click'));
const choices=nodes('cp-overlap')[0].children.filter(n=>n.tag==='button');
assert.equal(choices.length,2);
choices[1].dispatchEvent(new Event('click'));
assert.equal(opened,'b');

// One shared start, two partial passages on A and one on B. Split markers
// should not invent density readings or join one passage to the next.
window.cultrCounts={format:String};
function reading(kind,id,date,density) {
  const occurred_at='2026-12-0'+date;
  return {id,kind,key:kind+':'+id,occurred_at,time_label:occurred_at,density,
    live_cells:density*10,area_cm2:10,quantity:1};
}
const seed=reading('seeding','seed',1,0);
const early=reading('passage','early',4,220);
const late=reading('passage','late',6,350);
const sibling=reading('passage','other',7,310);
render([{...a,density:[seed,early,late]},{...b,density:[seed,sibling]}],{metric:'density'});
assert.equal(points().length,0);
assert.equal(nodes('cp-mark').filter(n=>n['data-kind']==='seeding').length,1);
assert.equal(lines().length,3);
assert.equal(mark('seed').children[1].fill,'white');
assert.equal(mark('late').children[1].fill,'currentColor');
assert.ok(lines().every(l=>l.x1===lines()[0].x1 && l.y1===lines()[0].y1 &&
  l.y2>=26 && l.y2<l.y1 && l['stroke-dasharray']));
assert.match(mark('seed')['aria-label'],/0 cells\/cm².*Shared by A, B/);
mark('late').dispatchEvent(new Event('click'));
assert.equal(opened,late.key);
render([{...a,density:[early,late]}],{metric:'density'});
assert.equal(lines().length,0);
render([{...a,density:[seed]}],{metric:'density'});
assert.ok(!mark('seed').transform.includes('NaN'));
const thaw={...seed,event_kind:'thaw',basis:'thaw_measured',basis_label:'Measured at thaw'};
render([{...a,density:[thaw]}],{metric:'density'});
assert.match(mark('seed')['aria-label'],/Measured at thaw.*0 cells\/cm².*0 live cells/);
const estimate={...thaw,basis:'vial_label',basis_label:'Vial label (estimate)',
  density:15,estimated_cells:150,live_cells:null};
render([{...a,density:[estimate]}],{metric:'density'});
mark('seed').dispatchEvent(new Event('pointerenter'));
const tooltip=nodes('cp-tooltip')[0].children.map(n=>n.textContent).join(' ');
assert.match(tooltip,/Vial label \(estimate\).*15 cells\/cm².*150 estimated cells/);
assert.doesNotMatch(tooltip+' '+nodes('cp-y-label')[0].textContent,/live/i);
render([{...a,density:[]}],{metric:'density'});
assert.equal(nodes('cp-plot-empty').length,1);
// Three concentration readings, two known totals and a historical percentage.
for (const [date,id,live,volume] of [[2,'zero',0,2],[3,'missing',10,null],[4,'known',20,2]]) {
  record(id,date,'observe');
  Object.assign(events.get(id),{live_cells_ml:live,volume_per_vessel_ml:volume,
    target_quantity:3,total_live_cells:volume==null?null:live*volume*3});
}
const mixed={...a,event_ids:['first','zero','missing','known']};
render([mixed],{metric:'live_cells_ml'});
assert.equal(points().length,3);
assert.match(mark('missing')['aria-label'],/10 live cells\/mL/);
// Keep the Day 0 seed and the real observation at the same location selectable.
const seeded={...mixed,start_label:'2026-12-02',suspension_seed:{
  ...reading('seeding','start',2),live_cells_ml:0,basis_label:'Target'}};
render([seeded],{metric:'live_cells_ml'});
assert.equal(points().length,3);
assert.equal(lines().length,3);
assert.equal(mark('start').children[1].fill,'white');
assert.equal(mark('zero').children[1].fill,'currentColor');
assert.match(mark('start')['aria-label'],/Seeding density.*0 live cells\/mL.*Day 0.*Choose from 2/);
mark('zero').dispatchEvent(new Event('click'));
assert.equal(nodes('cp-overlap')[0].children.length,3);
render([seeded],{metric:'total_live_cells'});
assert.equal(mark('start'),undefined);
assert.equal(points().length,2);
assert.equal(mark('missing'),undefined);
assert.match(mark('zero')['aria-label'],/0 live cells/);
assert.match(mark('known')['aria-label'],/120 live cells/);
render([mixed]);
assert.equal(points().length,1);
assert.match(mark('first')['aria-label'],/11%/);
chart.destroy();
assert.equal(host.children.length,0);
console.log('PASS: shared SVG connectors, nested splits, density endpoints, record markers and controls.');
