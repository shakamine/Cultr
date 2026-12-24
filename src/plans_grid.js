// The grid locates items. The editor owns their controls, IDs, validation and save.
window.cultrPlanGrid = ({editor,heading,actions,workspace,el,div,button,api,copying,combine,data,draft,targets,
  destinationLabels,canRemove,addRow,syncGroups,rowValue,expand,isStart,warn,submit,changed})=>{
  const {add,dayText,weekday}=window.cultrDates;
  const icon=kind=>window.cultrPlanIcon({kind});
  const label=k=>({observe:'Observe',feed:'Feed'})[k] || data.kinds[k];
  const key=i=>i.planned_key || (i.planned_id?'planned:'+i.planned_id:i.group_id || '');
  const savedKey=i=>isStart(i.kind) && i.destinations?.length?key(i.destinations[0]):key(i);
  const rowKey=r=>isStart(r.kind.value)?r.birth.reference():r.target.reference();
  const day=r=>r.day.value || null;
  const outputs=r=>targets(r).slice(1);
  let first=data.today,kind='observe',current,previous,review=false,scroll=[0,0];
  const stack=[];
  const tools=div('pg-tools'),range=el('strong',''),viewport=div('pg-viewport'),info=div('pg-info');
  const main=div('pg-main',tools,info,viewport);
  workspace.before(main);
  const more=el('details','pg-more',el('summary','btn btn-default','More ▾'));
  const menu=div('pg-menu');
  more.append(menu);
  editor.addEventListener('click',e=>{if (!more.contains(e.target)) more.open=false;});
  editor.addEventListener('keydown',e=>{
    if (e.key==='Escape' && (more.open || current)) {
      e.preventDefault();
      if (more.open) more.open=false; else cancel();
    }
  });
  function select(k) {
    more.open=false;
    if (isStart(k)) return create(k,first,'');
    kind=k;
    paint();
  }
  const action=k=>{
    const b=button(label(k),null,()=>select(k),'pg-action');
    b.dataset.action=k;
    b.prepend(icon(k));
    return b;
  };
  const common=['observe','feed','passage','treat','freeze','task'];
  tools.append(...common.map(action),more);
  menu.append(el('strong','','Group actions'),...['split_group','harvest_cells','harvest_supernatant','end'].map(action),
    el('strong','','New group'),action('thaw'),action('register_group'));
  function shift(n) {
    first=n?add(first,n):data.today;
    viewport.scrollLeft=0;
    paint();
  }
  const nav=div('pg-range',button('‹',null,()=>shift(-7)),button('Today',null,()=>shift(0)),
    button('›',null,()=>shift(7)),range,el('span','pg-key','Saved'),el('span','pg-key pg-new','Draft'));
  main.insertBefore(nav,info);
  const undo=button('Undo',null,()=>restore(stack.pop()));
  const toggle=button('Review',null,()=>{review=!review;paint();});
  const save=button('Save',null,saveDraft,'btn btn-primary');
  const done=button('Done',null,finish,'btn btn-primary');
  const discard=button('Cancel',null,()=>current?cancel():api.close());
  const remove=button('Remove',null,()=>drop(current));
  actions.replaceChildren(discard,remove,undo,toggle,save,done);
  editor.classList.add('pe-grid');
  // Undo snapshots contain values and draft references only, never saved work.
  const snapshot=()=>draft.map(r=>({...rowValue(r,true),source:r.source}));
  function restore(items) {
    for (const r of draft.splice(0)) r.block.remove();
    const mapped=new Map();
    const refs=items.map(({source:original,...i})=>{
      const source={...original,...i,outputs:i.destinations.map(d=>d.planned_id?key(d):'new')};
      const r=addRow(source,i.day,'');
      i.destinations.forEach((d,j)=>{
        const t=outputs(r)[j];
        if (d.planned_key) mapped.set(d.planned_key,t.key);
        t.label.value=d.planned_label || '';
      });
      return [r,key(i)];
    });
    syncGroups();
    for (const [r,id] of refs) r.target.group.value=mapped.get(id) || id;
    closeRow();
  }
  function closeRow() {
    current=null;
    for (const r of draft) r.block.classList.remove('pg-current');
    changed();
    viewport.scrollTo(...scroll);
  }
  function cancel() {restore(previous);}
  function drop(r) {
    if (!canRemove(r)) return;
    if (!current) scroll=[viewport.scrollLeft,viewport.scrollTop];
    stack.push(current?previous:snapshot());
    draft.splice(draft.indexOf(r),1);
    r.block.remove();
    closeRow();
  }
  function finish() {
    syncGroups(true);
    if (current.task.required && !current.task.value.trim()) current.task.setCustomValidity('Enter a task description.');
    const bad=current.block.querySelector(':invalid');
    if (bad) {
      for (const section of current.block.querySelectorAll('details:has(:invalid)')) section.open=true;
      bad.reportValidity();
      return;
    }
    stack.push(previous);
    closeRow();
  }
  function edit(r,items=snapshot()) {
    previous=items;
    scroll=[viewport.scrollLeft,viewport.scrollTop];
    current=r;
    r.block.classList.add('pg-current');
    expand(r,true);
    paint();
    r.block.querySelector('input:not([disabled])')?.focus({preventScroll:true});
  }
  function create(k,date,id,force=false) {
    warn('');
    const same=draft.filter(r=>rowKey(r)===id && day(r)===date && r.kind.value===k);
    const simple=k==='observe'||k==='feed';
    if (!force && simple && same.length===1 && !same[0].source.id && !same[0].notes.value && !same[0].time.value) return drop(same[0]);
    const saved=data.items.some(i=>i.status==='pending' && savedKey(i)===id && i.day===date && i.kind===k);
    if (!force && (same.length || saved)) {
      info.replaceChildren('Already planned · '+label(k)+' · '+dayText(date),
        button('Add another',null,()=>create(k,date,id,true),'pq-link'));
      return;
    }
    const before=snapshot();
    const r=addRow({kind:k,title:'',plan_id:null},date,id);
    if (simple) {stack.push(before);changed();}
    else edit(r,before);
  }
  function entries() {
    const rows=new Map();
    const put=(id,title,extra={})=>rows.set(id,{id,title,...extra});
    for (const g of data.groups) if (g.status==='active') put(g.id,g.label,{unit:g.unit,quantity:g.quantity});
    for (const g of data.planned) if (g.pending || draft.some(r=>r.target.group.value==='planned:'+g.id))
      put('planned:'+g.id,g.label || g.display_label,{planned:true,shortId:g.id.slice(0,6)});
    for (const [id,i] of api.firstStarts(data.items)) {
      const group=rows.get('planned:'+id);
      if (!group) continue;
      group.start=i.day;
      group.planName=i.plan_name;
      if (i.kind==='passage') {
        group.parent=key(i);
        const d=i.destinations.find(d=>d.planned_id===id);
        if (!d.label) group.branch=d.display_label;
      }
    }
    put('','Unassigned');
    // An unnamed parent has an ID but no label in the saved item's summary.
    // Follow the saved links before adding draft rows, regardless of date order.
    function path(group,seen=new Set()) {
      if (!group.branch || !rows.has(group.parent) || seen.has(group.id)) return group.title;
      seen.add(group.id);
      return group.branch+' · '+path(rows.get(group.parent),seen);
    }
    const counts=new Map();
    for (const group of rows.values()) {
      if (group.branch && group.parent.startsWith('planned:'))
        group.title=path(group)+' · '+(group.start || 'Unscheduled');
      counts.set(group.title,(counts.get(group.title) || 0)+1);
    }
    for (const group of rows.values()) if (group.planned && counts.get(group.title)>1)
      group.title=[group.title,group.planName,group.shortId].filter(Boolean).join(' · ');
    for (const r of draft) {
      const destinations=outputs(r);
      if (!destinations.length) continue;
      const item=rowValue(r);
      const parent=isStart(item.kind)?null:key(item);
      destinations.forEach((t,j)=>{
        const id=t.reference();
        const a=item.amounts?.outputs?.[j] || item.amounts;
        const name=t.label.value.trim() || rows.get(id)?.title || (parent==null?label(item.kind):'Destination '+(j+1));
        put(id,name,{target:t,parent,planned:true,producer:r,quantity:a?.quantity,unit:data.vessels.find(v=>v.id===a?.vessel_id)?.unit});
      });
    }
    return rows;
  }
  // Only independent additions need a choice. A draft output follows its
  // producer automatically when the server creates the separate copies.
  function separatePlans() {
    const plans=new Map();
    if (copying && !combine.checked) for (const {source} of draft)
      if (source.id) plans.set(source.plan_id,(source.plan_name || 'Unnamed plan')+' · '+source.plan_id.slice(0,6));
    return plans;
  }
  const needsPlan=(r,plans)=>plans.size>0 && (plans.size>1 || r.planId) && !r.source.id &&
    (isStart(r.kind.value) || !r.target.reference().startsWith('draft:'));
  function saveDraft() {
    const plans=separatePlans();
    if (draft.some(r=>needsPlan(r,plans) && !plans.has(r.planId))) {
      review=true;
      paint();
      viewport.querySelector('select:invalid').reportValidity();
      return;
    }
    submit(false);
  }
  function paint() {
    if (!draft.length) review=false;
    const groups=entries();
    const groupTitle=r=>destinationLabels.get(rowKey(r)) || groups.get(rowKey(r))?.title;
    workspace.hidden=!!(!current && !review);
    main.hidden=!!current;
    editor.classList.toggle('pg-edit',!!current);
    if (current && !isStart(current.kind.value)) {
      const target=groupTitle(current) || current.target.group.selectedOptions[0]?.textContent || 'Unassigned';
      current.block.setAttribute('data-grid-group',target);
    }
    editor.classList.toggle('pg-review',review && !current);
    heading.textContent=current?label(current.kind.value):review?'Review schedule':'Schedule in grid';
    done.hidden=!current;
    remove.hidden=!current || !previous?.some(i=>i.source===current.source);
    save.hidden=undo.hidden=toggle.hidden=!!current;
    toggle.textContent=review?'Back to grid':'Review';
    save.textContent='Save '+draft.length;
    save.disabled=toggle.disabled=!draft.length;
    undo.disabled=!stack.length;
    if (current) return;
    tools.hidden=nav.hidden=review;
    const dates=Array.from({length:7},(_,j)=>add(first,j));
    range.textContent=first+' – '+dates.at(-1);
    for (const b of tools.querySelectorAll('[data-action]')) b.setAttribute('aria-pressed',String(b.dataset.action===kind));
    more.firstChild.textContent=(common.includes(kind)?'More':label(kind))+' ▾';
    info.replaceChildren();
    const x=viewport.scrollLeft,y=viewport.scrollTop;
    viewport.replaceChildren();
    if (review) {
      const plans=separatePlans();
      draft.forEach(r=>{
        const item=rowValue(r);
        const caption=[dayText(item.day),item.time,item.title,groupTitle(r),
          isStart(item.kind)?'':outputs(r).map(t=>groups.get(t.reference())?.title).join(', '),
          window.cultrAmountText(item,data),item.notes].filter(Boolean).join(' · ');
        viewport.append(button(caption,null,()=>edit(r),'pg-record'));
        if (needsPlan(r,plans)) {
          const choice=el('select','form-control pg-plan');
          choice.required=true;
          choice.setAttribute('aria-label','Plan for '+caption);
          const missing=r.planId && !plans.has(r.planId);
          choice.add(new Option(missing?'Plan removed · choose again':'Choose a plan…',''));
          choice.options[0].disabled=true;
          for (const [id,name] of plans) choice.add(new Option(name,id));
          choice.value=plans.has(r.planId)?r.planId:'';
          choice.addEventListener('change',()=>{
            stack.push(snapshot());
            r.planId=choice.value;
            undo.disabled=false;
          });
          viewport.append(choice);
        }
      });
      return;
    }
    const table=el('table','pg-table'),body=el('tbody','');
    const head=el('tr','',el('th','','Group'));
    for (const d of dates) head.append(el('th','',d===data.today?'Today':weekday(d),el('strong','',d.slice(8))));
    head.append(el('th','','Unscheduled'));
    table.append(el('thead','',head),body);
    const seen=new Set();
    function line(g,depth=0) {
      if (seen.has(g.id)) return;
      seen.add(g.id);
      const title=(depth?'↳ '.repeat(Math.min(3,depth)):'')+g.title;
      const name=g.producer?button(title,null,()=>{
        edit(g.producer);
        g.target.line.closest('.pe-amount-output')?.querySelector('.pe-dest-toggle').click();
      },'pg-output'):el('span','',title);
      const group=el('th','',name);
      const meta=[g.quantity && (g.quantity+' '+(g.quantity===1?g.unit || 'vessel':window.cultrUnitPlural(g.unit))),
        g.producer?dayText(day(g.producer)):g.planned?'Planned':''].filter(Boolean);
      if (meta.length) group.append(el('small','',meta.join(' · ')));
      const tr=el('tr','',group);
      tr.dataset.group=g.id;
      for (const d of [...dates,null]) {
        const cell=el('td','');
        const b=button('',null,()=>create(kind,d,g.id),'pg-add');
        b.title=label(kind)+' · '+g.title+' · '+dayText(d);
        b.setAttribute('aria-label',b.title);
        b.dataset.day=d || '';
        b.append(icon(kind));
        const start=g.producer?day(g.producer):g.start;
        b.disabled=!!(start && d && d<start);
        const marks=div('pg-marks');
        for (const i of data.items) if (i.status==='pending' && i.day===d && savedKey(i)===g.id) {
          const mark=el('span','pg-key',icon(i.kind));
          mark.title=i.title;
          marks.append(mark);
        }
        for (const r of draft) if (day(r)===d && rowKey(r)===g.id) {
          const mark=button('',null,()=>edit(r),'pg-key pg-new');
          mark.title=label(r.kind.value)+' · '+g.title;
          mark.setAttribute('aria-label','Edit '+mark.title);
          mark.append(icon(r.kind.value));
          marks.append(mark);
        }
        cell.append(b,marks);
        tr.append(cell);
      }
      body.append(tr);
      for (const child of groups.values()) if (child.parent===g.id) line(child,depth+1);
    }
    for (const g of groups.values()) if (g.parent==null) line(g);
    for (const g of groups.values()) line(g);
    viewport.append(table);
    viewport.scrollTo(x,y);
  }
  return {refresh(latest){data=latest;paint();},edit,enter:()=>current?finish():saveDraft()};
};
