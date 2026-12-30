// Both paper formats use the same Plans snapshot. Their controls have no
// Shiny inputs and printing never marks a task or operation complete.
window.cultrPlanPrint = function (root,data,options,api) {
  const {text,button,primary,dateLabel}=api;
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
  const format=select('format',[['checklist','Checklist'],['worksheet','Worksheet']]);
  const keys=[['operation','Operation'],['culture','Culture'],['plan','Plan']];
  const grouping=select('grouping',[['none','None'],...keys]);
  const sort=select('sort',[['time','Time'],...keys]);
  grouping.onchange=()=>{
    if (sort.value===grouping.value) sort.value='time';
    for (const option of sort.options)
      option.hidden=option.disabled=option.value===grouping.value;
  };
  const names=checkbox('names','Plan name');
  const notes=checkbox('notes','Notes',true);
  const completed=checkbox('completed','Completed');
  const today=text('span',dateLabel(data.today),'pp-today');
  const fields=node('pp-fields',field('Print scope',scope),today,dates,planField);
  if (options.matches) fields.append(text('span','Using filters from Plans.','pp-today'));
  const appearance=node('pp-include',text('strong','Include'),names.control,notes.control,completed.control);
  const settings=node('pp-settings',field('Format',format),field('Paper size',paper),fields,
    field('Group within day',grouping),field('Sort by',sort),appearance);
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

  // List supplies the same labels for unnamed plans and duplicate names.
  function planOptions(id) {
    const plans=new Map();
    for (const i of data.items) {
      if (i.status==='canceled' || plans.has(i.plan_id)) continue;
      plans.set(i.plan_id,api.planLabel(i));
    }
    plan.replaceChildren(new Option('Choose a plan…',''));
    for (const [key,label] of plans) plan.add(new Option(label,key));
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
  // Only the filtered copy is sorted. Days stay outermost, with Date open last.
  function arrange(items) {
    const cultures=new Map();
    if (grouping.value==='culture' || sort.value==='culture') {
      for (const s of api.cultureSections(items)) {
        const culture={key:s.key,label:[s.name,s.suffix,s.planned && 'Planned'].filter(Boolean).join(' · ')};
        for (const i of s.entries) cultures.set(i,culture);
      }
    }
    const label={
      operation:i=>data.kinds[i.kind],culture:i=>cultures.get(i).label,plan:api.planLabel
    };
    const key={none:()=>null,operation:i=>i.kind,plan:i=>i.plan_id,culture:i=>cultures.get(i).key};
    const order=new Intl.Collator('en',{numeric:true});
    const by=label[sort.value];
    const compare=(a,b)=>(by && order.compare(by(a),by(b))) ||
      (a.time || '24:00').localeCompare(b.time || '24:00');
    items.sort((a,b)=>Number(!a.day)-Number(!b.day) || (a.day || '').localeCompare(b.day || ''));
    const sections=[];
    for (const [day,entries] of Map.groupBy(items,i=>i.day || null)) {
      const groups=Map.groupBy(entries,key[grouping.value]);
      const grouped=Array.from(groups.values(),rows=>({
        day,total:entries.length,title:label[grouping.value]?.(rows[0]),items:rows.sort(compare)
      }));
      sections.push(...grouped.sort((a,b)=>order.compare(a.title,b.title)));
    }
    return sections;
  }

  const clock=new Intl.DateTimeFormat('en-US',{timeZone:data.zone,year:'numeric',month:'short',day:'numeric',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
  const stamp=()=>clock.format(new Date());
  function page() {
    const list=node('pp-list');
    const logo=document.querySelector('.brand img').cloneNode();
    const head=node('pp-heading',logo,text('strong','Cultr'),
      text('span',format.value==='worksheet'?'Plan worksheet':'Schedule checklist'));
    // Reserve the footer's line height when measuring the first page.
    const footer=node('pp-footer',text('span','','pp-stamp'),text('span','1 / 1','pp-number'));
    const sheet=node('pp-page',head,list,footer);
    sheet.dataset.paper=paper.value;
    sheet.dataset.format=format.value;
    pages.append(node('pp-frame',sheet));
    return list;
  }
  // Measure at physical width before scaling. Long headings can wrap differently
  // on the first page and on a continuation.
  function paginate(sections) {
    pages.style.removeProperty('--pp-scale');
    const worksheet=format.value==='worksheet';
    const {row,connect}=window.cultrPlanPaper(data,api,node,{
      worksheet,names:names.box.checked,notes:!worksheet && notes.box.checked
    });
    let list=page();
    const height=el=>el.getBoundingClientRect().height+parseFloat(getComputedStyle(el).marginTop);
    const limit=height(list)-2;
    const tally=n=>text('small',n+(n===1?' item':' items'));
    function measure({day,total,title,items}) {
      const date=node('pp-day',dateLabel(day),tally(total));
      const heading=title && node('pp-section',text('strong',title),tally(items.length));
      const continued=title && node('pp-section',text('strong',title+' (continued)'));
      const rows=items.map(item=>({item,line:row(item),offset:0}));
      list.replaceChildren(date,...(title?[heading,continued]:[]),...rows.map(r=>r.line));
      const dateHeight=height(date);
      const firstHeight=heading?height(heading):0;
      const repeatHeight=continued?height(continued):0;
      let keepPair=!!heading && items.length>1;
      for (let j=0;j<rows.length;j++) {
        const {item,line,offset}=rows[j];
        const rowLimit=limit-dateHeight-(j?repeatHeight:firstHeight);
        rows[j].height=height(line);
        if (rows[j].height<=rowLimit) continue;
        // Repeat the source for an oversized branch. Keep each destination intact.
        const n=line.querySelectorAll('.pp-dest').length;
        if (n>1) {
          if (j<2) keepPair=false;
          const half=Math.ceil(n/2);
          const parts=[{offset,line:row(item,offset,half),item},
            {offset:offset+half,line:row(item,offset+half,n-half),item}];
          line.replaceWith(...parts.map(part=>part.line));
          rows.splice(j,1,...parts);
          j--;
          continue;
        }
        let size=100;
        while (height(line)>rowLimit && size>30) {
          size-=5;
          line.style.fontSize=size+'%';
        }
        rows[j].height=height(line);
      }
      let openingHeight=firstHeight+rows[0].height;
      if (keepPair && dateHeight+openingHeight+rows[1].height<=limit) openingHeight+=rows[1].height;
      return {day,date,heading,continued,rows,dateHeight,firstHeight,repeatHeight,openingHeight};
    }
    const measured=sections.map(measure);
    list.replaceChildren();
    let used=0, previous;
    for (const {day,date,heading,continued,rows,dateHeight,firstHeight,repeatHeight,openingHeight} of measured) {
      for (const [index,part] of rows.entries()) {
        const needed=index ? part.height : (day===previous?0:dateHeight)+openingHeight;
        if (used && used+needed>limit) {
          list=page();
          used=0;
        }
        const newPage=!used;
        if (newPage || day!==previous) {
          list.append(date.cloneNode(true));
          used+=dateHeight;
        }
        if (heading && (!index || newPage)) {
          list.append(index?continued.cloneNode(true):heading);
          used+=index?repeatHeight:firstHeight;
        }
        list.append(part.line);
        used+=part.height;
        previous=day;
      }
    }
    pages.querySelectorAll('.pp-targets').forEach(connect);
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
    notes.control.hidden=format.value==='worksheet';
    dates.hidden=scope.value!=='range';
    planField.hidden=scope.value!=='plan';
    today.hidden=scope.value!=='today';
    today.textContent=dateLabel(data.today);
    let problem='';
    if (!dates.hidden && (!from.value || !to.value || !from.validity.valid || !to.validity.valid || from.value>to.value))
      problem='Choose a valid date range.';
    if (!planField.hidden && !plan.value) problem=plan.options.length>1?'Choose a plan.':'No plans available.';
    const items=problem?[]:data.items.filter(inScope);
    if (!items.length && !problem && scope.value==='plan' &&
        data.items.some(i=>i.plan_id===plan.value && !i.day && i.status!=='canceled' &&
          (i.status==='pending' || completed.box.checked)))
      problem='Use Select items to print items with no date.';
    pages.replaceChildren();
    empty.hidden=!!items.length;
    print.disabled=zoom.hidden=!items.length;
    if (items.length) paginate(arrange(items));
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
