// Shiny owns the data. Modal actions retain the revision the user opened.
$(function () {
  const el = id => document.getElementById(id);
  const icon = i => el('plan-icon-'+i.kind)?.content.cloneNode(true) ?? '';
  // Task rows already have checkboxes. Editors and printed plans need a standalone mark.
  window.cultrPlanIcon = i => icon(i.kind==='task'?{kind:'plan'}:i);
  const panel = el('plans_view'), cultures = el('culture_workspace');
  const dialog = el('plan_dialog'), body = el('plan_content'), alert = el('plan_error');
  const notice = el('plan_notice');
  let data, waiting, pendingReply, stopNotice, refreshEditor, printPreview;
  // History uses the same active IDs and lab day as the schedule editor.
  window.cultrPlanTarget = id => {
    const group = data?.groups.find(g => g.id===id && g.status==='active');
    return {today:data?.today,target:group};
  };
  const get = id => data.items.find(i=>i.id===id);
  const amountText=i=>i?.amounts?window.cultrAmountText(i,data):'';
  const dateLabel = window.cultrDates.dayText;
  const when = i => [dateLabel(i.day),i.time].filter(Boolean).join(' ');
  const startLabel = i => ['register_group','thaw'].includes(i.kind) && i.destinations?.[0];
  const destinations = i => !startLabel(i) && i.destinations?.length
    ? ' → '+i.destinations.map((d,j)=>d.label || d.display_label || 'Destination '+(j+1)).join(', ') : '';
  const groupName = i => startLabel(i) ? (i.group_label || startLabel(i).label || 'New group') : (i.planned_id ? 'Planned · ' : '') + (i.group_label || 'Unassigned');
  const group = i => groupName(i) + destinations(i);
  const text = (tag,value,cls='') => {
    const n = document.createElement(tag);
    n.className=cls;
    n.textContent=value;
    return n;
  };
  function timestamp(utc) {
    if (/^\d{4}-\d{2}-\d{2}$/.test(utc)) return dateLabel(utc);
    const date = new Date(utc);
    const day = date.toLocaleDateString('sv-SE',{timeZone:data.zone});
    const time = date.toLocaleTimeString('en-GB',{timeZone:data.zone,hour:'2-digit',minute:'2-digit'});
    return dateLabel(day)+' '+time;
  }
  function button(label, action, cls='btn btn-default') {
    const b = text('button',label,cls);
    b.type='button';
    b.addEventListener('click',action);
    return b;
  }
  const primary = (label,action) => button(label,action,'btn btn-primary');
  function hideNotice() {
    stopNotice?.();
    notice.hidden=true;
  }
  function showNotice(message,failure=false) {
    window.cultrDismissSaved();
    hideNotice();
    notice.classList.toggle('plan-failure',failure);
    notice.replaceChildren(message);
    notice.hidden=false;
  }
  function toast(message,ids,{undo,canceled=false}={}) {
    showNotice(message);
    const view = views.destination(ids,!canceled);
    if (view) {
      // Inspecting the move keeps its original Undo action and deadline.
      view.addEventListener('click',undo?()=>view.remove():hideNotice);
      notice.append(view);
    }
    if (undo) notice.append(button('Undo',undo));
    stopNotice=window.cultrFeedback.expire(notice,undo?12:view || ids.length>1?10:6,hideNotice);
  }
  function error(message) {
    if (!dialog.open) {
      showNotice(message,true);
      notice.append(button('Dismiss',hideNotice));
      return;
    }
    alert.textContent=message;
    alert.hidden=false;
    dialog.scrollTop=0;
  }
  function request(payload,done) {
    if (waiting) return;
    waiting=done;
    dialog.setAttribute('aria-busy','true');
    Shiny.setInputValue('plan_request', payload, {priority:'event'});
  }
  // Complete the one outstanding request against the confirmed snapshot.
  // A rejected write has no new snapshot and is reported immediately.
  function finishRequest(response) {
    if (response.ok && response.version>data?.version) {
      pendingReply=response;
      return;
    }
    pendingReply=null;
    const done=waiting;
    waiting=null;
    dialog.removeAttribute('aria-busy');
    if (response.ok) done?.(response.result);
    else {
      if (data) views.render(data);
      error(response.error);
    }
  }
  Shiny.addCustomMessageHandler('cultr-plan-result',finishRequest);
  function close() {
    refreshEditor=null;
    printPreview?.dispose();
    printPreview=null;
    dialog.close();
    body.replaceChildren();
  }
  dialog.addEventListener('cancel',e=>{
    if (e.defaultPrevented) return;
    e.preventDefault();
    if (dismissMenu(true)) return;
    if (!waiting) close();
  });
  // Browsers retarget backdrop events to the dialog. Require both ends
  // outside its bounds so dragging text or using a scrollbar won't close it.
  let dismissible=false, backdropDown=false;
  function onBackdrop(e) {
    if (e.target!==dialog) return false;
    const box=dialog.getBoundingClientRect();
    return e.clientX<box.left || e.clientX>=box.right || e.clientY<box.top || e.clientY>=box.bottom;
  }
  dialog.addEventListener('pointerdown',e=>{
    backdropDown=dismissible && !waiting && e.isPrimary && e.button===0 && onBackdrop(e);
  });
  dialog.addEventListener('pointercancel',()=>{ backdropDown=false; });
  dialog.addEventListener('click',e=>{
    if (!e.target.closest('#plan_more')) {
      const hidden = dismissMenu(false);
      if (hidden && onBackdrop(e)) { backdropDown=false; return; }
    }
    const dismiss=backdropDown && !waiting && onBackdrop(e);
    backdropDown=false;
    if (dismiss) close();
  });
  function prepare(editor=false) {
    dismissible=backdropDown=false;
    hideNotice();
    refreshEditor=null;
    body.replaceChildren();
    alert.hidden=true;
    dialog.classList.toggle('plan-wide',editor);
    dialog.scrollTop=0;
  }
  function show() {
    if (!dialog.open) dialog.showModal();
    dialog.scrollTop=0;
  }
  function helpButton(topic) {
    const help=el('help_open').cloneNode(true);
    help.removeAttribute('id');
    help.dataset.help=topic;
    return help;
  }
  function openEditor(options) {
    prepare(!options.quick);
    refreshEditor=window.cultrPlanEditor(body,data,options,{
      close,sourceWarning,firstStarts,pendingPlans:views.pendingPlans,
      save:payload=>request({op:'save',...payload},result=>{
        close();
        if (options.history) window.cultrHistoryPlan.saved(options.history);
        toast(result.ids.length===1?'Item saved.':result.ids.length+' items saved.',result.ids);
      })
    });
    body.querySelector('.pe-header').append(helpButton('schedule'));
    show();
  }
  Shiny.addCustomMessageHandler('cultr-plan-from-history',({rows,...history})=>{
    openEditor({mode:'history',rows,history});
  });
  // Going back from a group keeps the open schedule, including Today and its filters.
  let planScroll=0;
  function switchPage(plans,{today=false,restore=false}={}) {
    const changed = panel.hidden===plans;
    if (!plans && !panel.hidden) planScroll=window.scrollY;
    hideNotice();
    panel.hidden=!plans;
    cultures.hidden=plans;
    el(plans?'tab_cultures':'tab_plans').removeAttribute('aria-current');
    el(plans?'tab_plans':'tab_cultures').setAttribute('aria-current','page');
    if (plans && !restore) views.showToday(today);
    if (!plans) $(cultures).trigger('shown');
    window.scrollTo(0,restore?planScroll:0);
    if (changed) {
      window.cultrFeedback.underline(el(plans?'tab_cultures':'tab_plans'),el(plans?'tab_plans':'tab_cultures'));
      window.cultrFeedback.enter(plans?panel:cultures);
      window.cultrDismissSaved();
    }
  }
  // Back links and contextual Help should agree on the visible destination.
  window.cultrWorkspace=()=>{
    if (!el('backup_page').hidden) return {topic:'backup',name:'Backup & restore'};
    if (!panel.hidden) return {topic:'plans',name:'Plans'};
    for (const [topic,name] of Object.entries({reference:'Reference data',lineage:'Lineage',compare:'Compare',history:'History'}))
      if (el(topic+'_page').getClientRects().length) return {topic,name};
    return {topic:'cultures',name:el('inventory_title').querySelector('h1')?.textContent || 'Current cultures'};
  };
  el('tab_plans').addEventListener('click',()=>switchPage(true));
  // Leaving Backup restores its previous tab, which may be Plans.
  window.cultrShowCultures=()=>{
    window.cultrLeaveBackup();
    if (!panel.hidden) switchPage(false);
  };
  window.cultrShowPlans=()=>{
    window.cultrLeaveBackup();
    switchPage(true,{restore:true});
  };
  // Ask Cultr can open a group's History over any workspace.
  document.addEventListener('click',event=>{
    if (event.target.closest('#source_records [data-lineage-id], #source_records [data-compare-id]'))
      window.cultrShowCultures();
  });
  const reference=el('mobile_masters');
  const options=reference.closest('details');
  options.addEventListener('toggle',()=>{
    if (options.open) reference.hidden=!!(el('masters').getClientRects().length || el('reference_page').getClientRects().length);
  });
  el('masters').addEventListener('click',()=>{
    el('reference_close').textContent=window.cultrWorkspace().name;
  });
  reference.addEventListener('click',()=>{
    options.open=false;
    const fromPlans=!panel.hidden;
    window.cultrShowCultures();
    if (fromPlans) {
      el('reference_close').textContent='Plans';
      Shiny.setInputValue('reference_from_plans',true,{priority:'event'});
    } else if (!el('reference_page').getClientRects().length) el('masters').click();
  });
  el('plans_count').addEventListener('click',()=>switchPage(true,{today:true}));
  el('tab_cultures').addEventListener('click',()=>{
    switchPage(false);
    if (!el('inventory_page').getClientRects().length)
      Shiny.setInputValue('group_home',true,{priority:'event'});
  });
  document.querySelector('.mast .brand').addEventListener('click',()=>{
    el('tab_cultures').click();
    if (el('inventory').value!=='active') $(el('inventory')).val('active').trigger('change');
  });
  const ref = i=>({id:i.id,revision:i.revision});
  function saveAction(i,op,values={},message='Schedule updated.') {
    request({op,...ref(i),...values},()=>{
      close();
      if (message) toast(message,values.versions?Object.keys(values.versions):[i.id]);
    });
  }
  const earlier=(a,b)=>a.day && b.day && (a.day<b.day || a.day===b.day && a.time && b.time && a.time<b.time);
  // Match plan_dependencies: dated starts first, date-only before timed on the same day.
  function firstStarts(items,key=d=>d.planned_id) {
    const starts=new Map();
    function precedes(item,first) {
      if (!first) return true;
      const day=item.day || '', firstDay=first.day || '';
      if (day!==firstDay) return !!day && (!firstDay || day<firstDay);
      const time=item.time || '', firstTime=first.time || '';
      if (time!==firstTime) return time<firstTime;
      // New rows follow saved rows and will be inserted in draft order.
      return (item.entry_order ?? Infinity)<(first.entry_order ?? Infinity);
    }
    for (const item of items) {
      if (item.status==='canceled') continue;
      for (const destination of item.destinations || []) {
        const id=key(destination);
        if (precedes(item,starts.get(id))) starts.set(id,item);
      }
    }
    return starts;
  }
  function sourceWarning(edits,editing) {
    const saved=data.items.filter(i=>i.status==='pending' && !(editing && edits.some(e=>e.id===i.id)));
    const items=[...edits,...saved];
    for (const i of items) {
      if (!['passage','end'].includes(i.kind)) continue;
      const group=data.groups.find(g=>g.id===i.group_id);
      const n=i.kind==='passage'?i.amounts?.harvested:i.amounts?.quantity;
      if (!group || !n || n<group.quantity) continue;
      const later=items.find(j=>i.group_id===j.group_id && earlier(i,j) && (edits.includes(i) || edits.includes(j)));
      if (later) return group.label+' · '+data.kinds[i.kind]+' on '+when(i)+' uses all vessels. '+later.title+' is planned for '+when(later)+'.';
    }
    return '';
  }
  function move(id,day) {
    const i=get(id);
    if (sourceWarning([{...i,day}],true)) return changeDate(i,day);
    request({op:'move',...ref(i),day},result=>{
      toast('Moved to '+dateLabel(day),[id],{undo:()=>{
        request({op:'undo',...result},()=>toast('Move undone.',[id]));
      }});
    });
  }
  function complete(i,checked) {
    saveAction(i,'task',{checked},checked?'Task completed.':'Task reopened.');
  }
  function summary(i) {
    const box=text('div','','plan-summary');
    const title=text('strong',i.title);
    title.prepend(icon(i));
    box.append(title,text('span',group(i)+' · '+when(i)));
    if (i.amounts) box.append(text('span',amountText(i)));
    return box;
  }
  function changeCard(i,context,from,to) {
    const card=text('div','','plan-change');
    const head=text('div','','plan-change-head');
    const title=text('strong',i.title+destinations(i));
    title.prepend(icon(i));
    head.append(title,text('span',context,'plan-change-detail'));
    const values=text('dl','','plan-change-values');
    values.append(text('dt','From'),text('dd',from,'plan-before'),
      text('dt','To'),text('dd',to,'plan-after'));
    card.append(head,values);
    return card;
  }
  function section(title,{back,allowBackdrop=false,topic='plans',item}={}) {
    prepare();
    dismissible=allowBackdrop;
    const head=text('div','','plan-head');
    const heading=text('h2',title);
    if (item) heading.prepend(icon(item));
    head.append(heading,button('Close',close,'group-link'),helpButton(topic));
    body.append(head);
    const content=text('div','','plan-body');
    const footer=text('div','','plan-actions');
    if (back) footer.append(button('Back',back));
    body.append(content,footer);
    return {content,footer};
  }
  const backTo = i=>()=>open(get(i.id));
  function choose(label,options) {
    const field=text('label',label,'plan-field');
    const input=text('select','','form-control');
    input.add(new Option('Choose…',''));
    for (const o of options) input.add(new Option(o.label,o.id));
    field.append(input);
    return {field,input};
  }
  function reason() {
    const field=text('label','Reason (optional)','plan-field');
    const input=text('input','','form-control');
    input.maxLength=2000;
    field.append(input);
    return {field,input};
  }
  const revisions=items=>Object.fromEntries(items.map(x=>[x.id,x.revision]));
  function changeDate(i,selected=i.day) {
    const {content,footer}=section('Change date',{back:backTo(i)});
    const {dayText,weekday,add,dayNumber}=window.cultrDates;
    const picker=Object.assign(text('input','','form-control'),{type:'date',value:selected || '',max:'9999-12-31'});
    const line=text('div','','pq-week');
    const preview=text('div','','');
    const apply=primary('Move item',()=>saveAction(i,picker.value?'move':'unschedule',
      picker.value?{day:picker.value}:{},'Date changed.'));
    const hint=text('div','','record-warning');
    const set=day=>{picker.value=day;refresh();};
    const clear=button('Date open',()=>set(''),'pq-link');
    for (let j=0;j<7;j++) {
      const date=add(data.today,j);
      const b=button(j?weekday(date):'Today',()=>set(date),'pq-choice');
      b.append(text('strong',date.slice(8)));
      b.dataset.moveDay=date;
      line.append(b);
    }
    function refresh() {
      const next=picker.value;
      for (const b of line.children) b.setAttribute('aria-pressed',String(b.dataset.moveDay===next));
      clear.setAttribute('aria-pressed',String(!next));
      preview.replaceChildren(changeCard(i,groupName(i),when(i),next?when({...i,day:next}):dayText(null)));
      const moved={...i,day:next};
      const before=firstStarts(data.items);
      const after=firstStarts(data.items.map(x=>x.id===i.id?moved:x));
      const start=after.get(i.planned_id);
      const beforeStart=start && earlier(moved,start);
      const child=data.items.find(x=>{
        if (x.status!=='pending' || x.id===i.id || !x.planned_id) return false;
        const nextStart=after.get(x.planned_id);
        return nextStart && nextStart!==before.get(x.planned_id) && earlier(x,nextStart);
      });
      hint.textContent=beforeStart?'Earliest start · '+when(start):
        child?child.title+' · '+when(child)+' would precede its start. Check Postpone from here.':sourceWarning([moved],true);
      hint.hidden=!hint.textContent;
      apply.disabled=!picker.validity.valid || (i.day || '')===next || !!beforeStart || !!child;
    }
    picker.addEventListener('input',refresh);
    content.append(preview,line,picker,clear,hint);
    footer.append(text('span','This item only','plan-muted'));
    if (i.day) footer.append(button('Postpone from here',()=>postpone(i,picker.value?Math.max(1,dayNumber(picker.value)-dayNumber(i.day)):1)));
    footer.append(apply);
    refresh();
    show();
  }
  function postpone(i,days=1,reasonText='') {
    const {content,footer}=section('Postpone from here',{back:backTo(i),topic:'postpone'});
    const field=text('label','Days to postpone','plan-field');
    const input=Object.assign(text('input','','form-control'),{
      id:'shift_days',type:'number',required:true,min:1,step:1,value:days
    });
    const note=reason();
    note.input.id='shift_reason';
    note.input.value=reasonText;
    field.append(input);
    const scope=i.time ? 'Includes items at this time and later, keeping their local times.' :
      'Includes the entire selected day and all later dates.';
    content.append(summary(i),text('strong',views.planLabel(i)),
      text('div','Only pending, dated items in this plan. '+scope,'plan-muted'),field,note.field);
    footer.append(primary('Preview',()=>{
      if (!input.reportValidity()) return;
      const payload={...ref(i),days:input.valueAsNumber,reason:note.input.value.trim()};
      request({op:'shift_preview',...payload},p=>{
        const review=section('Preview shift',{topic:'postpone',
          back:()=>postpone(get(i.id),p.days,payload.reason)
        });
        const n=p.entries.length;
        const heading=text('div','','plan-change-head');
        heading.append(text('h3',views.planLabel(p)),
          text('div',n+(n===1?' item':' items')+' · +'+p.days+(p.days===1?' day':' days'),'plan-status'));
        review.content.append(heading);
        for (const item of p.conflicts) {
          const start=when({day:item.start,time:item.start_time});
          const label=item.title || data.kinds[item.kind];
          review.content.append(text('div',views.planLabel(item)+' · '+group(item)+' · '+label+
            ' on '+when(item)+' would precede its start on '+start+'. Change the dates first.','record-warning'));
        }
        const warning=sourceWarning(p.entries.map(entry=>({...entry,day:entry.new_day})),true);
        if (warning) review.content.append(text('div',warning,'record-warning'));
        if (payload.reason) review.content.append(text('div',payload.reason,'plan-muted'));
        for (const entry of p.entries) {
          const row=changeCard(entry,groupName(entry),when(entry),when({...entry,day:entry.new_day}));
          row.classList.add('plan-shift-row');
          review.content.append(row);
        }
        const confirm=primary('Confirm shift',()=>{
          request({op:'shift',...payload,versions:revisions(p.entries)},result=>{
            close();
            toast(result.count+(result.count===1?' item':' items')+' postponed · +'+p.days+
              (p.days===1?' day':' days'),p.entries.map(entry=>entry.id));
          });
        });
        confirm.disabled=p.conflicts.length>0;
        review.footer.append(confirm);
        show();
      });
    }));
    input.focus();
  }
  function batchList(rows,showPlan=true) {
    const box=text('div','','plan-batch');
    for (const i of rows) {
      const row=text('div','','plan-batch-row');
      row.append(text('strong',i.title || data.kinds[i.kind]),text('span',group(i)+' · '+when(i)));
      if (showPlan) row.append(text('small',views.planLabel(i),'plan-muted'));
      box.append(row);
    }
    return box;
  }
  function transfer(items) {
    const {content,footer}=section('Move to plan',{topic:'views'});
    const options=views.pendingPlans().filter(p=>items.some(i=>i.plan_id!==p.id));
    const target=choose('Destination plan',[{id:'new',label:'New plan'},...options]);
    const name=text('input','','form-control');
    name.maxLength=120;
    name.placeholder='Automatic';
    const field=text('label','Plan name (optional)','plan-field');
    field.append(name);
    const moving=()=>items.filter(i=>i.plan_id!==target.input.value);
    const apply=primary('Move',()=>{
      const payload=target.input.value==='new'?{name:name.value.trim()}:{target:target.input.value};
      const ids=moving().map(i=>i.id);
      request({op:'batch',action:'transfer',versions:revisions(items),...payload},({count})=>{
        close();
        views.clearSelection();
        toast(count+(count===1?' item moved.':' items moved.'),ids);
      });
    });
    const preview=text('div','');
    function update() {
      field.hidden=target.input.value!=='new';
      const rows=moving();
      preview.replaceChildren(batchList(rows));
      apply.textContent='Move '+rows.length+(rows.length===1?' item':' items');
      apply.disabled=!target.input.value;
    }
    target.input.addEventListener('change',update);
    update();
    content.append(target.field,field,preview);
    footer.append(apply);
    show();
  }
  function batch(action,items,{single,plan,hidden=0,kept=0}={}) {
    const cancel=action==='cancel';
    const verb=cancel?'Cancel':'Restore';
    const payload={action,versions:revisions(items)};
    if (plan) payload.plan_id=items[0].plan_id;
    request({op:'batch_preview',...payload},({related,undo_warning})=>{
      if (single && !dialog.open) return;
      const n=items.length+related.length;
      const count=n+(n===1?' item':' items');
      const note=reason();
      const commit=()=>request({op:'batch',...payload,related:revisions(related),undo_warning,reason:note.input.value},result=>{
        close();
        if (!single) views.clearSelection();
        const ids=Object.keys(result.versions);
        const undo=cancel && !undo_warning && (()=>
          request({op:'batch',action:'restore',versions:result.versions},()=>toast(count+' restored.',ids)));
        toast(count+(cancel?' canceled.':' restored.'),ids,{canceled:cancel,undo});
      });
      if (single && !cancel && !related.length) return commit();
      const title=plan?'Cancel plan':verb+(single?' item':' selected');
      const {content,footer}=section(title,{back:single?backTo(single):null,topic:'views'});
      if (plan) content.append(text('strong',plan));
      if (kept) content.append(text('div',kept+' completed · unchanged','plan-muted'));
      if (hidden) content.append(text('div',hidden+' pending outside the current filters included.','record-warning'));
      content.append(single?summary(single):batchList(items,!plan));
      const apply=primary(n===1?verb+' item':verb+' '+count,commit);
      if (related.length) {
        const include=text('input','');
        include.type='checkbox';
        const label=text('label',cancel?' Include dependent items':' Include required starts','plan-include');
        label.prepend(include);
        content.append(text('strong',cancel?'These items would lose a valid start.':'These starts are also needed.'),
          batchList(related),label);
        apply.disabled=true;
        include.addEventListener('change',()=>{apply.disabled=!include.checked;});
      }
      if (undo_warning) content.append(text('div','Undo unavailable. '+undo_warning,'record-warning'));
      if (cancel) content.append(note.field);
      footer.append(apply);
      show();
    });
  }
  function assign(i) {
    const {content,footer}=section(i.planned_id?'Link planned group':'Assign group',{back:backTo(i),topic:'assignments'});
    const items=i.planned_id ? data.items.filter(x=>x.status==='pending' && x.planned_id===i.planned_id) : [i];
    const versions=revisions(items);
    const groups=data.groups.filter(g=>g.status==='active').map(g=>({id:g.id,label:g.label+' · '+g.id.slice(0,8)}));
    const target=choose('Active group',groups);
    content.append(text('h3','Affected items · '+items.length),...items.map(summary));
    if (!groups.length) return content.append('No active groups. Register a group in Cultures first.');
    content.append(target.field);
    footer.append(primary('Preview',()=>{
      if (!target.input.value) return error('Choose an active group.');
      const group_id=target.input.value;
      const review=section('Preview · Assign group',{back:()=>assign(i),topic:'assignments'});
      const newGroup=target.input.selectedOptions[0].text;
      review.content.append(text('h3','Affected items · '+items.length));
      for (const item of items) {
        const card=changeCard(item,when(item),groupName(item),newGroup);
        if (item.amounts) card.append(text('span',amountText(item),'plan-muted'));
        review.content.append(card);
      }
      review.footer.append(primary('Confirm assignment',()=>saveAction(i,'assign',{group_id,versions})));
    }));
  }
  function link(i) {
    request({op:'candidates',id:i.id},result=>{
      if (!dialog.open) return;
      const {content,footer}=section('Link existing record',{back:backTo(i),topic:'complete'});
      content.append(summary(i));
      if (!result.events.length) return content.append(i.group_id ?
        'No unlinked records match this operation and group. Check the group in Edit.' :
        'No unlinked records match this operation. Check the item type in Edit.');
      const event=choose('Performed record',result.events);
      content.append(event.field);
      footer.append(primary('Confirm link',()=>{
        if (!event.input.value) return error('Choose a performed record to link to this item.');
        saveAction(i,'link',{event_id:event.input.value},'Record linked.');
      }));
    });
  }
  // The reverse of Link existing record. Keep the opened revisions, even if
  // another client refreshes the underlying schedule while choosing an item.
  window.cultrLinkRecord=(slot,items)=>{
    const {linkEvent,record,performed}=slot.dataset;
    const {content,footer}=section('Link to plan',{topic:'complete'});
    content.append(text('strong',record),text('div',performed+' · '+linkEvent.slice(0,8)));
    const picker=choose('Scheduled item',items.map(i=>({
      id:i.id,label:[group(i),when(i),i.kind==='feed'?'Feed':i.title,i.plan_name,
        i.needs_review?'Needs review':'',i.id.slice(0,8)].filter(Boolean).join(' · ')
    })));
    content.append(picker.field);
    const confirm=primary('Confirm link',()=>{
      const item=items.find(i=>i.id===picker.input.value);
      // Receipts refresh in place so the rest of the batch stays available.
      const message=slot.closest('.saved-notice,.saved-batch') ? null : 'Record linked.';
      if (item) saveAction(item,'link',{event_id:linkEvent},message);
    });
    confirm.disabled=true;
    picker.input.addEventListener('change',()=>{confirm.disabled=!picker.input.value;});
    footer.append(button('Cancel',close),confirm);
    show();
  };
  function changes(i) {
    request({op:'log',id:i.id},result=>{
      if (!dialog.open) return;
      const {content}=section('Schedule history',{back:backTo(i),allowBackdrop:true});
      const describe=x=>[when(x),x.plan_name,group(x),x.title || data.kinds[x.kind] || i.title,amountText(x),x.notes,x.status,
        x.needs_review?'Needs review':'',x.event_id?'Record '+x.event_id.slice(0,8):''].filter(Boolean).join(' · ');
      for (const e of result.entries) {
        const entry=text('div','','plan-log');
        entry.append(text('strong',e.action),text('small',timestamp(e.at)));
        if (e.before) entry.append(text('div',describe(e.before),'plan-before'));
        entry.append(text('div',describe(e.after)));
        if (e.reason) entry.append(text('em',e.reason));
        content.append(entry);
      }
    });
  }
  function dismissMenu(restoreFocus) {
    const menu=el('plan_more_panel');
    if (!menu || menu.hidden) return false;
    menu.hidden=true;
    const trigger=el('plan_more');
    trigger.setAttribute('aria-expanded','false');
    if (restoreFocus) trigger.focus();
    return true;
  }
  function moreActions(content,actions) {
    const menu=text('div','','plan-item-menu');
    menu.id='plan_more_panel';
    menu.hidden=true;
    menu.setAttribute('role','group');
    menu.setAttribute('aria-label','More actions');
    menu.append(...actions);
    content.append(menu);
    const trigger=button('⋯',()=>{
      if (dismissMenu(true)) return;
      menu.hidden=false;
      trigger.setAttribute('aria-expanded','true');
      menu.firstElementChild.focus({preventScroll:true});
      menu.scrollIntoView({block:'nearest'});
    });
    trigger.id='plan_more';
    trigger.title='More actions';
    trigger.setAttribute('aria-label','More actions');
    trigger.setAttribute('aria-expanded','false');
    trigger.setAttribute('aria-controls',menu.id);
    return trigger;
  }
  function recordOptions(i) {
    const creation=['register_group','thaw'].includes(i.kind);
    const unassigned=!i.group_id && !i.planned_id;
    const single=i.kind==='split_group' && data.groups.find(g=>g.id===i.group_id)?.quantity===1;
    const canRecord=i.kind!=='task' && !single && !i.planned_id && (creation?unassigned:i.group_status==='active');
    return {creation,unassigned,single,canRecord};
  }
  function record(i) {
    request({op:'record',...ref(i)},close);
  }
  function viewRecord(i) {
    request({op:'view_record',...ref(i)},result=>{
      if (!dialog.open) return;
      const {content,footer}=section('Performed record',{back:backTo(i),allowBackdrop:true,topic:'complete'});
      dialog.classList.toggle('plan-wide',result.wide);
      Shiny.renderContent(content,result.html);
      footer.querySelector('button').focus({preventScroll:true});
    });
  }
  function open(i) {
    if (!i) return;
    const {content,footer}=section(i.title,{allowBackdrop:true,item:i});
    const status = i.status==='pending' && i.overdue ? 'Overdue' : i.status;
    const focus=text('div','','plan-group-line');
    focus.append(text('span',group(i)+' · '+when(i),'plan-focus'));
    if (i.group_id && !panel.hidden) {
      focus.append(button('Group history',()=>{
        close();
        window.cultrShowCultures();
        Shiny.setInputValue('plan_group',i.group_id,{priority:'event'});
      },'group-link plan-group-history'));
    }
    content.append(focus);
    if (i.plan_name) content.append(text('div',i.plan_name,'plan-muted'));
    if (i.amounts) content.append(text('div',amountText(i),'plan-amount-summary'));
    if (i.notes) content.append(text('div',i.notes,'plan-notes'));
    const line=text('div',status[0].toUpperCase()+status.slice(1),'plan-status');
    if (i.performed_at) line.append(' · Performed '+timestamp(i.performed_at));
    else if (i.completed_at) line.append(' · '+timestamp(i.completed_at));
    content.append(line);
    footer.classList.add('plan-item-actions');
    const actions=[];
    let main;
    if (i.status==='pending') {
      if (i.needs_review) {
        content.append(text('div','Needs review · Check the assigned group.','record-warning'));
        if (i.group_id) content.append(button('Keep on source',()=>saveAction(i,'keep')));
      }
      const {creation,unassigned,single,canRecord}=recordOptions(i);
      if (i.kind!=='task' && !canRecord) {
        const hint = single ? 'This group has only one vessel. Choose a group with at least two vessels to split.' :
          creation ? 'Choose Unassigned in Edit to record a new group.' :
          i.planned_id ? 'Link this planned group to an active group when it is available.' :
          'Assign an active group to record this operation.';
        content.append(text('div',hint,'plan-muted'));
      }
      const assignment=i.planned_id?'Link planned group':unassigned?'Assign group':'Change group';
      if (i.kind==='task') main=primary('Complete task',()=>complete(i,true));
      else if (canRecord) main=primary('Record now',()=>record(i));
      else if (i.planned_id || !creation) main=primary(assignment,()=>assign(i));
      else main=primary('Link existing record',()=>link(i));
      footer.append(button('Edit',()=>openEditor({mode:'edit',ids:[i.id]})));
      if (i.kind!=='task' && !i.planned_id && (canRecord || !creation))
        actions.push(button('Link existing record',()=>link(i)));
      if (canRecord && !creation || i.kind==='task') actions.push(button(assignment,()=>assign(i)));
      actions.push(button('Change date',()=>changeDate(i)));
      if (i.day) actions.push(button('Postpone from here',()=>postpone(i)));
    } else if (i.status==='canceled') {
      main=primary('Restore',()=>batch('restore',[i],{single:i}));
    } else if (i.kind==='task') main=primary('Reopen task',()=>complete(i,false));
    else if (i.event_id) main=primary('View record',()=>viewRecord(i));
    footer.append(button('Duplicate',()=>openEditor({mode:'duplicate',ids:[i.id]})));
    actions.push(button('Schedule history',()=>changes(i)));
    if (i.status==='pending') actions.push(button('Cancel item',()=>batch('cancel',[i],{single:i}),'btn plan-cancel-item'));
    footer.append(moreActions(content,actions));
    if (main) footer.append(main);
    show();
  }
  const views=window.cultrPlanViews(panel,{
    amountText,icon,group,startLabel,batch,transfer,
    allPlans:()=>switchPage(true),
    canRecord:i=>!i.needs_review && recordOptions(i).canRecord,
    record,assign:i=>{assign(i);show();},
    observations:items=>request({op:'observations',items:items.map(ref)},close),
    print:options=>{
      prepare(true);
      printPreview=window.cultrPlanPrint(body,data,options,{show,close,text,button,primary,dateLabel,groupName,helpButton});
    },
    newItem:options=>openEditor({mode:'new',...options}),
    edit:ids=>openEditor({mode:'edit',ids}),
    dates:items=>{
      if (items.length===1) return changeDate(items[0]);
      openEditor({mode:'edit',ids:items.map(i=>i.id)});
      el('pe-start').focus();
    },
    duplicate:ids=>openEditor({mode:'duplicate',ids}),
    open:id=>open(get(id)),move,complete
  });
  // Record receipts arrive after the refreshed schedule. Reuse its event
  // links rather than guessing which scheduled action the operator chose.
  window.cultrPlanReceipt=events=>{
    hideNotice();
    if (panel.hidden || !data) return;
    const ids=data.items.filter(i=>i.event_id && events.includes(i.event_id)).map(i=>i.id);
    if (ids.length) return views.destination(ids);
  };
  function refreshNext() {
    const strip=el('details').querySelector('[data-plan-group]');
    if (!strip || !data) return;
    const items=data.items.filter(i=>i.group_id===strip.dataset.planGroup && i.status==='pending' && i.day);
    const next=items.find(i=>!i.overdue) || items.at(-1);
    const slot=strip.querySelector('.plan-upcoming');
    slot.replaceChildren();
    if (!next) return slot.append('No upcoming items');
    const link=button([when(next),next.title+destinations(next),amountText(next)].filter(Boolean).join(' · '),()=>open(next),'group-link');
    link.prepend(icon(next));
    slot.append(text('strong',next.overdue?'Overdue':'Next'),link);
  }
  el('culture_workspace').addEventListener('click',e=>{
    const b=e.target.closest('[data-schedule]');
    if (b?.dataset.schedule && data) openEditor({mode:'new',group_id:b.dataset.schedule,quick:true});
  });
  new MutationObserver(refreshNext).observe(el('group_header'),{childList:true});
  // Plans and the current inventory page can refresh independently.
  function markToday() {
    if (!data) return;
    const due=new Set(data.items.filter(i=>i.day===data.today && i.status==='pending' && i.group_id && !i.needs_review)
      .map(i=>i.group_id+':'+i.kind));
    for (const button of el('current_table').querySelectorAll('[data-quick-action]')) {
      const {groupId,quickAction}=button.dataset;
      button.querySelector('.scheduled-today').hidden=!due.has(groupId+':'+quickAction);
    }
  }
  new MutationObserver(markToday).observe(el('current_table'),{childList:true});
  // Freeze can switch to a Passage with planned values even when Freeze
  // itself has no plan. Capture edits before either action reaches Shiny.
  $(document).on('shiny:bound','#use_planned, #freeze_to_passage',function() {
    const form=this.closest('.record-form');
    if (form.querySelector('#use_planned, #freeze_to_passage')!==this) return;
    const warning=form.querySelector('.plan-copy-warning');
    // Include entries applied through Ask Cultr, which emits jQuery input.
    form.planEdits=new Set();
    $(form).on('input',e=>{
      if (e.target.closest('.plan-transfer')) return;
      const id=e.target.name || e.target.id;
      if (id) form.planEdits.add(id);
      if (warning) warning.hidden=true;
    });
    form.addEventListener('click',e=>{
      if (e.target.closest('#use_planned, #freeze_to_passage'))
        Shiny.setInputValue('plan_edits',{token:form.dataset.formToken,fields:[...form.planEdits]});
    },true);
  });
  function transferSummary() {
    const choice=el('planned_choice');
    if (!choice || !data) return;
    choice.planBar ??= window.cultrPlanBar(choice);
    choice.planBar.refresh(data);
  }
  $(document).on('shiny:bound','#planned_choice',transferSummary);
  $(document).on('shiny:bound change','#performed_day, #start_unknown, #include_freeze',transferSummary);
  function reviewPlan(token,key,caption) {
    if (token!==document.querySelector('.record-form')?.dataset.formToken) return;
    el('planned_choice')?.planBar?.review(key,caption);
  }
  Shiny.addCustomMessageHandler('cultr-clear-plan',token=>reviewPlan(token,'none'));
  $(document).on('change','#plan_link, #plan_observation_link',function(e) {
    if (!e.originalEvent) return;
    const token=document.querySelector('.record-form')?.dataset.formToken;
    const keys=this.closest('[data-plan-keys]').dataset.planKeys.split(' ');
    const key=keys.find(k=>k.startsWith(this.value+':')) || 'none';
    if (this.id==='plan_observation_link')
      return Shiny.setInputValue('plan_observation_link_decision',{token,key});
    reviewPlan(token,key,this.selectedOptions[0].text);
  });
  Shiny.addCustomMessageHandler('cultr-copy-plan',result=>el('planned_choice')?.planBar?.copied(result));
  document.addEventListener('cultr-count-format',()=>{
    if (data) { views.render(data); refreshNext(); transferSummary(); }
  });
  function renderPlans() {
    const {today,earlier}=views.render(data);
    el('plans_count').textContent=today ? today+' today' : earlier+' earlier';
    el('plans_count').hidden=!today && !earlier;
    markToday();
    refreshNext();
  }
  Shiny.addCustomMessageHandler('cultr-plans',snapshot=>{
    data=snapshot;
    window.cultrSavedPlans(data.items);
    transferSummary();
    refreshEditor?.(data);
    printPreview?.update(data);
    renderPlans();
    if (pendingReply) finishRequest(pendingReply);
  });
  Shiny.addCustomMessageHandler('cultr-plan-clock',({today,now})=>{
    if (!data || (data.today===today && data.now===now)) return;
    const newDay=today!==data.today;
    let changed=newDay;
    // Recompute in either direction, including a repeated hour in the lab zone.
    for (const i of data.items) {
      if (i.status!=='pending' || !i.day || (!newDay && (i.day!==today || !i.time))) continue;
      const overdue=i.day<today || (i.day===today && !!i.time && i.time<now);
      if (i.overdue!==overdue) {
        i.overdue=overdue;
        changed=true;
      }
    }
    data={...data,today,now};
    if (newDay) {
      refreshEditor?.(data);
      printPreview?.update(data);
    }
    if (changed) renderPlans();
  });
});
