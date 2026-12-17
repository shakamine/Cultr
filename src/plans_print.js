// The checklist is a projection of the Plans snapshot. Its controls have no
// Shiny inputs and printing never marks a task or operation complete.
window.cultrPlanPrint = function (root,data,options,api) {
  const {text,button,primary,dateLabel,group}=api;
  const selected=new Set(options.ids);
  // Honor the plan and group choices that were active when preview opened.
  // Date and completion choices belong to the print controls.
  const filtered=snapshot=>options.matches ?
    {...snapshot,items:snapshot.items.filter(options.matches)} : snapshot;
  data=filtered(data);
  const node=(cls,...children)=>{
    const box=text('div','',cls);
    box.append(...children);
    return box;
  };
  function select(id,choices) {
    const input=text('select','','form-control');
    input.id='pp-'+id;
    for (const [value,label] of choices) input.add(new Option(label,value));
    return input;
  }
  function field(label,input) {
    const el=text('label',label,'plan-field');
    el.append(input);
    return el;
  }
  const dateInput=id=>Object.assign(document.createElement('input'),{
    type:'date',id:'pp-'+id,className:'form-control',value:data.today,max:'9999-12-31'
  });
  function checkbox(id,label,checked=false) {
    const box=Object.assign(document.createElement('input'),{type:'checkbox',id:'pp-'+id,checked});
    const control=text('label','','pp-check');
    control.append(box,label);
    return {box,control};
  }
  const scope=select('scope',[['today','Today'],['range','Date range'],['plan','One plan']]);
  if (selected.size) scope.add(new Option('Selected items','selected'));
  scope.value=options.scope;
  const from=dateInput('from'), to=dateInput('to');
  const dates=node('pp-dates',field('From',from),field('Through',to));
  const plan=select('plan',[]);
  const planField=field('Plan',plan);
  const paper=select('paper',[['Letter','Letter'],['A4','A4']]);
  const names=checkbox('names','Plan name');
  const notes=checkbox('notes','Notes',true);
  const completed=checkbox('completed','Completed');
  const today=text('span',dateLabel(data.today),'pp-today');
  const fields=node('pp-fields',field('Print scope',scope),today,dates,planField);
  if (options.matches) fields.append(text('span','Using filters from Plans.','pp-today'));
  const appearance=node('pp-include',text('strong','Include'),names.control,notes.control,completed.control);
  const settings=node('pp-settings',fields,field('Paper size',paper),appearance);
  const pages=node('pp-pages');
  const empty=text('div','','pp-empty');
  const viewport=node('pp-viewport',empty,pages);
  const count=text('div','','pp-count');
  count.setAttribute('role','status');
  const print=primary('Print',()=>window.print());
  print.id='pp-print';
  const close=button('Close',api.close,'group-link');
  close.id='pp-close';
  const zoom=button('Actual size',()=>{
    const actual=viewport.classList.toggle('pp-actual');
    zoom.textContent=actual?'Fit width':'Actual size';
    fit();
  },'group-link');
  const head=node('plan-head',text('h2','Print preview'),close,api.helpButton('print'));
  const actions=node('pp-actions',count,zoom,print);
  const main=node('pp-main',settings,viewport);
  root.append(node('pp-dialog',head,main,actions));
  api.show();

  // IDs, including those of unnamed plans, determine membership. A short
  // suffix distinguishes plans that would otherwise look identical.
  function planOptions(id) {
    const plans=new Map();
    for (const i of data.items) {
      if (i.status==='canceled' || plans.has(i.plan_id)) continue;
      plans.set(i.plan_id,i.plan_name || dateLabel(i.day)+' · '+i.title);
    }
    const labels=new Set(), repeated=new Set();
    for (const label of plans.values()) {
      if (labels.has(label)) repeated.add(label);
      labels.add(label);
    }
    plan.replaceChildren(new Option('Choose a plan…',''));
    for (const [key,label] of plans) {
      const title=repeated.has(label) ? label+' · '+key.slice(0,6) : label;
      plan.add(new Option(title,key));
    }
    plan.value=plans.has(id)?id:'';
  }
  const inScope=i=>{
    if (i.status==='canceled' || (i.status==='completed' && !completed.box.checked)) return false;
    if (scope.value==='selected') return selected.has(i.id);
    if (!i.day) return false;
    if (scope.value==='plan') return i.plan_id===plan.value;
    if (scope.value==='range') return i.day>=from.value && i.day<=to.value;
    return i.day===data.today;
  };
  const compare=(a,b)=>Number(!a.day)-Number(!b.day) ||
    (a.day || '').localeCompare(b.day || '') || Number(!a.time)-Number(!b.time) ||
    (a.time || '').localeCompare(b.time || '');

  function row(i) {
    const done=i.status==='completed';
    const check=text('span','',done?'pp-box pp-done':'pp-box');
    check.setAttribute('role','img');
    check.setAttribute('aria-label',done?'Completed':'Pending');
    const assigned=text('span',group(i),'pp-group');
    if (i.group_status==='ended') assigned.append(text('strong',' · Ended'));
    if (i.needs_review && i.status==='pending') assigned.append(text('strong',' · Needs review'));
    const title=node('pp-title',text('strong',i.title));
    if (names.box.checked && i.plan_name) title.append(text('span',i.plan_name,'pp-name'));
    const line=node('pp-row',check,text('span',i.time || '','pp-time'),assigned,title);
    line.dataset.id=i.id;
    if (i.amounts) line.append(text('span',window.cultrAmountText(i,data),'pp-note'));
    if (notes.box.checked && i.notes) line.append(text('span',i.notes,'pp-note'));
    return line;
  }
  const clock=new Intl.DateTimeFormat('en-US',{timeZone:data.zone,year:'numeric',month:'short',day:'numeric',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
  const stamp=()=>clock.format(new Date());
  function page() {
    const list=node('pp-list');
    const head=node('pp-heading',text('strong','Cultr'),text('span','Schedule checklist'));
    const footer=node('pp-footer',text('span','','pp-stamp'),text('span','','pp-number'));
    const sheet=node('pp-page',head,list,footer);
    sheet.dataset.paper=paper.value;
    pages.append(node('pp-frame',sheet));
    return list;
  }
  // Measure at full physical width before scaling the screen preview. Reserve
  // room for a date with its first item and repeat it after a page break.
  function paginate(items) {
    pages.style.removeProperty('--pp-scale');
    let list=page();
    const height=el=>el.getBoundingClientRect().height;
    const heading=day=>text('div',dateLabel(day),'pp-day');
    const sample=heading(items[0].day);
    const rows=items.map(row);
    list.append(sample,...rows);
    const limit=height(list)-2, headerHeight=height(sample);
    const heights=rows.map(height);
    const rowLimit=limit-headerHeight;
    rows.forEach((line,index)=>{
      if (heights[index]<=rowLimit) return;
      // A single item can include many long destination names. Let them
      // use the full row before reducing the type size of just this item.
      line.classList.add('pp-long');
      let size=100;
      while (height(line)>rowLimit && size>30) {
        size-=5;
        line.style.fontSize=size+'%';
      }
      heights[index]=height(line);
    });
    list.replaceChildren();
    let used=0, previous;
    rows.forEach((line,index)=>{
      const day=items[index].day;
      if (used && used+heights[index]+(day!==previous?headerHeight:0)>limit) {
        list=page();
        used=0;
      }
      if (!used || day!==previous) {
        list.append(heading(day));
        used+=headerHeight;
      }
      list.append(line);
      used+=heights[index];
      previous=day;
    });
    const total=pages.childElementCount, time=stamp();
    Array.from(pages.children).forEach((frame,index)=>{
      frame.querySelector('.pp-stamp').textContent=time;
      frame.querySelector('.pp-number').textContent=(index+1)+' / '+total;
    });
    fit();
  }
  function fit() {
    const sheet=pages.querySelector('.pp-page');
    if (!sheet) return;
    const width=sheet.offsetWidth, height=sheet.offsetHeight;
    const scale=viewport.classList.contains('pp-actual')?1:Math.min(1,pages.clientWidth/width);
    pages.style.setProperty('--pp-scale',scale);
    pages.style.setProperty('--pp-width',width*scale+'px');
    pages.style.setProperty('--pp-height',height*scale+'px');
  }
  function render() {
    dates.hidden=scope.value!=='range';
    planField.hidden=scope.value!=='plan';
    today.hidden=scope.value!=='today';
    today.textContent=dateLabel(data.today);
    let problem='';
    if (!dates.hidden && (!from.value || !to.value || !from.validity.valid || !to.validity.valid || from.value>to.value))
      problem='Choose a valid date range.';
    if (!planField.hidden && !plan.value) problem=plan.options.length>1?'Choose a plan.':'No plans available.';
    const items=problem?[]:data.items.filter(inScope).sort(compare);
    if (!items.length && !problem && scope.value==='plan' &&
        data.items.some(i=>i.plan_id===plan.value && !i.day && i.status!=='canceled' &&
          (i.status==='pending' || completed.box.checked)))
      problem='Use Select items to print unscheduled items.';
    pages.replaceChildren();
    empty.hidden=!!items.length;
    print.disabled=zoom.hidden=!items.length;
    if (items.length) paginate(items);
    else empty.textContent=problem || (completed.box.checked?'No matching items.':'No pending items. Try another scope or include completed items.');
    const n=pages.childElementCount;
    count.textContent=items.length+(items.length===1?' item':' items')+' · '+n+(n===1?' page':' pages');
    viewport.scrollTo(0,0);
  }

  // Print a top-level copy. A native modal is in the top layer and can
  // otherwise clip everything after its first screenful. Ctrl+P uses this too.
  const output=node('pp-output');
  const pageStyle=document.createElement('style');
  pageStyle.media='print';
  function beforePrint() {
    const time=stamp();
    for (const el of pages.querySelectorAll('.pp-stamp')) el.textContent=time;
    pageStyle.textContent='@page { size: '+(paper.value==='A4'?'A4':'Letter')+' portrait; margin: 0; }';
    output.replaceChildren(...Array.from(pages.children,frame=>frame.firstElementChild.cloneNode(true)));
    document.head.append(pageStyle);
    document.body.append(output);
    document.body.classList.add('pp-printing');
  }
  function afterPrint() {
    document.body.classList.remove('pp-printing');
    pageStyle.remove();
    output.remove();
    output.replaceChildren();
  }
  window.addEventListener('beforeprint',beforePrint);
  window.addEventListener('afterprint',afterPrint);
  document.addEventListener('cultr-count-format',render);
  settings.addEventListener('change',render);
  planOptions(options.planId);
  render();
  const resize=new ResizeObserver(fit);
  resize.observe(pages);
  return {
    update(latest) {
      latest=filtered(latest);
      if (latest.today===data.today && JSON.stringify(latest.items)===JSON.stringify(data.items)) return;
      data=latest;
      planOptions(plan.value);
      render();
    },
    dispose() {
      resize.disconnect();
      window.removeEventListener('beforeprint',beforePrint);
      window.removeEventListener('afterprint',afterPrint);
      document.removeEventListener('cultr-count-format',render);
      afterPrint();
    }
  };
};
