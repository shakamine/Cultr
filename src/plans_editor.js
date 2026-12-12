// The editor owns an isolated draft. Nothing is written until the final save.
(() => {
  function el(tag, cls, ...children) {
    const node = document.createElement(tag);
    node.className = cls;
    node.append(...children);
    return node;
  }
  const div = (cls, ...children) => el('div', cls, ...children);
  const button = (label, id, onClick, cls='btn btn-default') => {
    const b = el('button', cls, label);
    b.type = 'button';
    if (id) b.id = 'pe-' + id;
    b.addEventListener('click', onClick);
    return b;
  };
  const field = (name, props={}) =>
    Object.assign(el('input','form-control'), {name, type:'text', maxLength:120}, props);
  const select = name => Object.assign(el('select','form-control'), {name});
  const labeled = (text, input, cls='', extra='') =>
    el('label', 'pe-field ' + cls, el('span','pe-caption',text,extra),input);
  const optional = () => el('span','pe-hint','Optional');
  // UTC here is only a calendar day index. Avoid converting through the browser zone.
  const dayNumber = day => Date.parse(day + 'T00:00:00Z') / 86400000;
  const isoDay = n => new Date(n * 86400000).toISOString().slice(0,10);
  const weekday = day => ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'][new Date(day+'T00:00:00Z').getUTCDay()];
  const stamp = row => row.day ? [weekday(row.day),row.day,row.time].filter(Boolean).join(' ') : 'Unscheduled';
  const groupKey = item => item.planned_id ? 'planned:' + item.planned_id : item.group_id || '';
  const planLabel = item => item.plan_name || 'Unnamed plan · ' + item.plan_id.slice(0,6);

  // These are display shortcuts only. The selected kind still identifies the
  // exact operation when matching a schedule to an actual record.
  const quickKinds = ['task','observe','feed','passage','freeze'];
  function kindPicker(kinds, initial) {
    const kind=select('kind');
    kind.required=true;
    const all=Object.keys(kinds);
    const toggle=button('',null,()=>{
      expanded=!expanded;
      populate(kind.value);
      kind.focus();
    },'pe-kind-toggle');
    let expanded=false;
    function populate(value) {
      kind.replaceChildren(new Option('Select item',''));
      const extra=all.filter(code=>!quickKinds.includes(code));
      for (const code of quickKinds) if (kinds[code]) kind.add(new Option(kinds[code],code));
      if (expanded) {
        const other=Object.assign(el('optgroup',''),{label:'Other operations'});
        for (const code of extra) other.append(new Option(kinds[code],code));
        kind.append(other);
      } else if (extra.includes(value)) {
        // An existing item may have a type outside the shortcuts.
        kind.add(new Option(kinds[value],value));
      }
      kind.value=value;
      toggle.textContent=expanded ? 'Show fewer' : 'Show all '+all.length;
      toggle.hidden=!extra.length;
      toggle.setAttribute('aria-expanded',String(expanded));
    }
    populate(initial || '');
    return {kind,control:div('pe-kind',labeled('Item',kind),toggle)};
  }

  window.cultrPlanEditor = (root, data, options, api) => {
    const {mode, ids=[], plan_id, template} = options;
    const sources = data.items.filter(item => ids.includes(item.id));
    const copying = mode === 'duplicate', editing = mode === 'edit';
    const severalPlans = new Set(sources.map(i => i.plan_id)).size > 1;
    const plan = sources[0] || data.items.find(i => i.plan_id === plan_id);
    const canAdd = !copying && !severalPlans;
    const title = template ? 'Review · '+template.name : copying ? 'Duplicate schedule' :
      editing ? 'Edit schedule' : plan_id ? 'Add to plan' : 'New schedule';
    const heading = el('h2','',title);
    const header = div('pe-header',heading, el('span','pe-hint',data.zone));
    const form = el('form','pe-form');
    const rows = div('pe-rows');
    const draft = [];
    let newGroups = new Map();
    const byId = id => data.groups.find(g => g.id === id);
    const groupText = g => g.label + (g.status === 'ended' ? ' · ended · ' + g.id.slice(0,6) : '');
    let sequence = 0;

    const combine = field('combine',{id:'pe-combine',type:'checkbox',className:''});
    const planName = field('plan_name',{id:'pe-name',value:severalPlans ? '' : plan?.plan_name || ''});
    const nameField = labeled('Plan name',planName,'pe-name',optional());
    const reason = field('reason',{maxLength:2000});
    const preview = div('pe-preview');
    preview.hidden = true;
    const add = button('+ Add another','another',()=>{
      const previous = draft.at(-1);
      const outputs=targets(previous).slice(1);
      const chosen = outputs.length>1 ? '' : (outputs[0] || previous.target).reference();
      const added = addRow({}, previous.day.value, chosen);
      added.kind.focus();
    });
    const showPreview = button('Preview','preview',()=>submit(true),'btn btn-primary');
    const save = button(copying ? 'Save copies' : editing ? 'Save changes' : 'Save schedule','save',
      ()=>submit(false),'btn btn-primary');
    const back = button('Back to edit','back',()=>togglePreview(false));
    const actions = div('pe-actions',button('Cancel','cancel',()=>api.close()),back,showPreview,save);
    const editor = div('pe-editor',header,form,preview,actions);
    root.append(editor);

    function updateActions() {
      const needsPreview = copying || (editing && draft.length > 1);
      const total = draft.reduce((n,r)=>n+(r.dates?.days().length || 1),0);
      if (mode==='new') save.textContent=total>1 ? 'Save '+total+' items' : 'Save schedule';
      showPreview.hidden = !needsPreview || !preview.hidden;
      save.hidden = !showPreview.hidden;
      back.hidden = preview.hidden;
      const existing = draft.filter(r=>r.source.id).length;
      draft.forEach((r,i) => {
        r.remove.hidden = draft.length === 1 || (editing && r.source.id && existing === 1);
        r.heading.textContent = 'Item ' + (i + 1);
        r.remove.setAttribute('aria-label',r.remove.textContent + ' item ' + (i + 1));
      });
    }
    function targetField(destination,sourceId) {
      const group = select(destination ? 'destination' : 'group');
      if (!destination) group.add(new Option('Unassigned',''));
      group.add(new Option('+ New planned group…','new'));
      const shared = Object.assign(el('optgroup',''),{label:'New in this plan'});
      const planned=Object.assign(el('optgroup',''),{label:'Planned groups'});
      const actual=Object.assign(el('optgroup',''),{label:'Cultures'});
      group.append(shared,planned);
      if (!destination) group.append(actual);
      function refreshChoices() {
        const selected=group.value;
        planned.replaceChildren(...data.planned.map(g=>new Option(g.label+' · planned · '+g.id.slice(0,6),'planned:'+g.id)));
        if (!destination) actual.replaceChildren(...data.groups.filter(g=>
          g.status==='active' || g.id===sourceId || g.id===selected).map(g=>new Option(groupText(g),g.id)));
        // Keep a draft's selected ID visible if another tab changed its last reference.
        if (selected.startsWith('planned:') && !data.planned.some(g=>'planned:'+g.id===selected))
          planned.append(new Option('No longer planned · choose again',selected));
        planned.hidden=!planned.childElementCount;
        actual.hidden=!actual.childElementCount;
        group.value=selected;
      }
      refreshChoices();
      const label = field(destination?'destination_label':'planned_label');
      const plannedLabel = labeled('Planned group label',label,'pe-new');
      const status = el('span','pe-label-status');
      status.setAttribute('role','status');
      plannedLabel.append(status);
      const t = {group,shared,label,plannedLabel,status,destination,refreshChoices,sourceId,key:'draft:'+(++sequence)};
      t.reference = ()=>group.value==='new' ? t.key : group.value;
      t.value = ()=>{
        const ref = t.reference();
        if (ref.startsWith('draft:')) return {planned_label:newGroups.get(ref),planned_key:ref};
        if (ref.startsWith('planned:')) return {planned_id:ref.slice(8)};
        return {group_id:ref || null};
      };
      group.addEventListener('change',()=>syncGroups());
      label.addEventListener('input',()=>syncGroups());
      label.addEventListener('blur',()=>syncGroups(true));
      return t;
    }
    const targets = r => r.kind.value==='passage' ? [r.target,...r.outputs] : [r.target];
    const normalized = label=>label.trim().toLowerCase();
    // Draft references are identities, not labels. If a defining row is removed,
    // let a remaining reference own its editable name instead of losing it.
    function syncGroups(submitting=false) {
      const active=draft.flatMap(targets);
      const names=new Map();
      for (const t of active) if (t.group.value==='new') names.set(t.key,t.label.value.trim());
      for (const t of active) {
        const ref=t.group.value;
        if (ref.startsWith('draft:') && !names.has(ref)) {
          const old=draft.flatMap(r=>[r.target,...r.outputs]).find(o=>o.key===ref);
          if (old) old.key='draft:'+(++sequence);
          t.key=ref;
          t.group.value='new';
          t.label.value=newGroups.get(ref) || '';
          names.set(ref,t.label.value);
        }
      }
      newGroups=names;
      const labels=[...names.values()].map(normalized);
      for (const t of active) {
        const {group,shared,label,status,plannedLabel}=t;
        const value=group.value;
        shared.replaceChildren();
        for (const [key,name] of names) if (key!==t.key)
          shared.append(new Option((name || 'Unnamed')+' · planned',key));
        shared.hidden=shared.disabled=!shared.childElementCount;
        group.value=value;
        if (group.selectedIndex<0) group.value=t.destination?'new':'';
        const creating=group.value==='new';
        label.required=creating;
        label.disabled=plannedLabel.hidden=!creating;
        const name=normalized(label.value);
        const check=creating && (submitting || name.length>=3);
        let problem='';
        if (check && !name) problem='Enter a group label.';
        else if (check && labels.filter(x=>x===name).length>1) problem='Already entered here. Select it under New in this plan.';
        else if (check && data.groups.some(g=>normalized(g.label)===name)) problem='This label is already in Cultures.';
        else if (check && data.planned.some(g=>normalized(g.label)===name)) problem='Already planned. Select the existing planned group.';
        label.setCustomValidity(problem);
        label.setAttribute('aria-invalid',String(!!problem));
        status.textContent=problem || (check?'Label available.':'');
        const missing=group.value.startsWith('planned:') && !data.planned.some(g=>'planned:'+g.id===group.value);
        const ended=byId(group.value)?.status==='ended' && (copying || t.sourceId!==group.value);
        group.setCustomValidity(missing ? 'This planned group changed. Choose another group.' :
          ended ? 'The group has ended. Choose another group or leave this item unassigned.' : '');
      }
      for (const r of draft) {
        const seen=new Set();
        for (const t of targets(r)) {
          const ref=t.reference();
          if (seen.has(ref)) t.group.setCustomValidity('Choose distinct source and destination groups.');
          seen.add(ref);
        }
        r.amounts?.sync(r,data);
      }
    }
    function addRow(source, date, groupValue, after=null) {
      const heading = el('strong','');
      const {kind,control}=kindPicker(data.kinds,source.kind);
      const task = field('title',{value:source.kind==='task' ? source.title : ''});
      const taskLabel = labeled('Task',task,'pe-task');
      const updateTask = () => {
        task.required = kind.value === 'task';
        taskLabel.hidden = !task.required;
        task.disabled = !task.required;
      };
      kind.addEventListener('change',updateTask);
      updateTask();

      const target=targetField(false,source.group_id);
      const groupField=labeled('Group',target.group,'pe-group');
      const outputs=[];
      const outputList=div('pe-dest-list');
      const addOutput=button('+ Add destination',null,()=>addDestination('new').label.focus(),'pe-add-output');
      const destinations=div('pe-outputs',div('pe-row-header',el('strong','','After passage'),
        optional(),addOutput),outputList);
      function addDestination(value) {
        const t=targetField(true);
        const remove=button('Remove',null,()=>{
          const index=outputs.indexOf(t);
          r.amounts?.removeOutput(index);
          outputs.splice(index,1);
          line.remove();
          addOutput.disabled=false;
          syncGroups();
        },'pe-remove');
        const line=div('pe-destination',labeled('Destination',t.group),t.plannedLabel,remove);
        outputList.append(line);
        outputs.push(t);
        addOutput.disabled=outputs.length>=50;
        syncGroups();
        t.group.value=value;
        syncGroups();
        return t;
      }
      function updateKind() {
        const passage=kind.value==='passage';
        groupField.firstChild.textContent=passage?'Source group':'Group';
        destinations.hidden=!passage;
        for (const t of outputs) t.group.disabled=t.label.disabled=!passage;
        syncGroups();
      }
      kind.addEventListener('change',updateKind);

      const day = field('day',{type:'date',value:date || '',max:'9999-12-31'});
      const time = field('time',{type:'time',value:source.time || ''});
      const dayName = el('span','pe-weekday');
      const clear = button('Clear',null,()=>{ day.value=''; updateDay(); day.focus(); },'pe-clear');
      clear.setAttribute('aria-label','Clear date');
      const dateLabel = labeled('Date',day,'pe-day',dayName);
      const updateDay = () => {
        dayName.textContent = day.value ? weekday(day.value) : 'Unscheduled';
        time.disabled = !day.value;
        clear.hidden = !day.value;
      };
      day.addEventListener('input',updateDay);
      day.addEventListener('change',updateDay);
      updateDay();
      const notes = field('notes',{maxLength:2000,value:source.notes || ''});
      const noteLabel = labeled('Notes',notes,'pe-notes',optional());
      const remove = button(source.id ? 'Omit' : 'Remove', null,()=>{
        draft.splice(draft.indexOf(r),1);
        block.remove();
        syncGroups();
        updateActions();
      },'pe-remove');
      const head = div('pe-row-header',heading);
      if (source.id) head.append(el('span','pe-hint',
        (severalPlans ? planLabel(source)+' · ' : '') + (copying?'From ':'') + stamp(source)));
      if (mode==='new') head.append(button('Duplicate item',null,()=>{
        const copy=addRow({kind:kind.value,title:task.value,notes:notes.value,time:time.value,
          amounts:r.amounts?.value(true),
          days:r.dates.days(),outputs:targets(r).slice(1).map(t=>t.reference())},
          day.value,target.reference(),r);
        copy.day.focus();
      },'pe-duplicate'));
      head.append(remove);
      const dateField=div('pe-date',dateLabel,clear);
      const block = div('pe-row',head,control,groupField,
        dateField,labeled('Time',time,'pe-time'));
      const r={source,heading,block,kind,target,outputs,addDestination,day,time,task,notes,remove,updateDay};
      if (mode==='new') {
        r.dates=window.cultrPlanDates({day,clear,updateDay,today:data.today,initialDays:source.days,onChange:updateActions});
        dateField.append(div('pe-date-tools',r.dates.toggle,clear));
        block.append(r.dates.root);
      }
      block.append(taskLabel,target.plannedLabel,destinations);
      if (data.vessels && window.cultrPlanAmounts) {
        r.amounts=window.cultrPlanAmounts(source,{el,div,field,select,labeled,optional});
        block.append(r.amounts.root);
      }
      block.append(noteLabel);
      if (after) {
        draft.splice(draft.indexOf(after)+1,0,r);
        after.block.after(block);
      } else {
        draft.push(r);
        rows.append(block);
      }
      syncGroups();
      target.group.value = groupValue;
      if (target.group.selectedIndex < 0) target.group.value = '';
      updateKind();
      for (const ref of source.outputs || (source.destinations || []).map(groupKey)) addDestination(ref);
      updateActions();
      return r;
    }

    function rowValue(r) {
      return {
        id:r.source.id || null,revision:r.source.revision || null,
        plan_id:r.source.plan_id || plan?.plan_id || null,...r.target.value(),
        destinations:targets(r).slice(1).map(t=>t.value()),
        amounts:r.amounts?.value(),
        kind:r.kind.value,title:r.kind.value==='task' ? r.task.value.trim() : data.kinds[r.kind.value],
        day:r.day.value || null,time:r.day.value && r.time.value || null,notes:r.notes.value.trim() || null
      };
    }

    function payload() {
      const rows=draft.flatMap(r=>{
        const value=rowValue(r);
        const days=r.dates?.days();
        return days?.length ? days.map(day=>({...value,day})) : [value];
      });
      const request={mode,rows,combine:combine.checked,reason:reason.value.trim()};
      if (template) request.template_id=template.id;
      const name=planName.value.trim() || null;
      if (!nameField.hidden && (copying || !plan || name !== (plan.plan_name || null))) request.name=name;
      return request;
    }
    function describe(i) {
      const group = byId(i.group_id);
      const planned = i.planned_label || data.planned.find(g=>g.id===i.planned_id)?.label;
      const target = planned ? planned+' · planned' : group ? groupText(group) : 'Unassigned';
      const detail=div('pe-summary',el('strong','',i.title+' · '+target),el('span','',stamp(i)));
      if (i.destinations?.length) detail.append(el('span','','→ '+i.destinations.map(d=>
        d.label || d.planned_label || data.planned.find(g=>g.id===d.planned_id)?.label).join(', ')));
      if (i.amounts) detail.append(el('span','',window.cultrAmountText(i,data)));
      if (i.notes) detail.append(el('span','pe-hint',i.notes));
      return detail;
    }
    function togglePreview(show) {
      form.hidden=show;
      preview.hidden=!show;
      heading.textContent=show?'Preview · '+title:title;
      updateActions();
      if (show) {
        const request=payload();
        const name = nameField.hidden ? 'Keep original grouping' : request.name || planName.value || 'Unnamed plan';
        preview.replaceChildren(el('h3','',name+' · '+draft.length+(draft.length===1?' item':' items')));
        if (request.reason) preview.append(el('p','pe-hint',request.reason));
        draft.forEach((r,i)=>{
          const source=div('pe-before');
          if (r.source.id) {
            source.append(el('span','pe-hint',planLabel(r.source)),describe(r.source));
          } else source.textContent='New item';
          preview.append(div('pe-compare',source,el('span','pe-arrow','→'),describe(request.rows[i])));
        });
      }
      editor.closest('dialog').scrollTop=0;
      (show?back:showPreview).focus({preventScroll:true});
    }
    function submit(review) {
      syncGroups(true);
      for (const r of draft) {
        r.task.setCustomValidity(r.task.required && !r.task.value.trim() ? 'Enter a value.' : '');
      }
      if (!form.reportValidity()) return;
      if (review) togglePreview(true);
      else api.save(payload());
    }
    form.addEventListener('submit',e=>{
      e.preventDefault();
      submit(!showPreview.hidden);
    });
    form.addEventListener('input',e=>{ if (e.target.name==='title') e.target.setCustomValidity(''); });

    const dated=sources.map(i=>i.day).filter(Boolean).sort();
    if ((copying || sources.length>1) && dated.length) {
      const start=field('start',{type:'date',id:'pe-start',value:dated[0],required:true,max:'9999-12-31'});
      const week=el('span','pe-weekday',weekday(start.value));
      const shift = div('pe-shift',labeled(copying?'First date for copies':'Move first date to',start,'',week),
        el('span','pe-hint','Shift all dated items together. Times and spacing stay the same.'));
      start.addEventListener('change',()=>{
        week.textContent=start.value ? weekday(start.value) : '';
        if (!start.value) return;
        const offset=dayNumber(start.value)-dayNumber(dated[0]);
        for (const r of draft) {
          if (r.source.day) {
            r.day.value=isoDay(dayNumber(r.source.day)+offset);
            r.updateDay();
          }
        }
      });
      form.append(shift);
    }
    if (copying && severalPlans) {
      form.append(el('label','pe-combine',combine,'Combine into one plan'),
        el('span','pe-hint','Leave unchecked to keep original grouping.'));
      combine.addEventListener('change',()=>{ nameField.hidden=!combine.checked; });
    }
    nameField.hidden=severalPlans || Boolean(plan_id && !sources.length);
    if (mode==='new' && plan_id && plan) form.append(el('h3','',planLabel(plan)));
    form.append(rows);
    if (canAdd) form.append(add);
    form.append(nameField);
    if (editing) form.append(labeled('Reason for changes',reason,'pe-reason',optional()));
    if (template) {
      // The first occurrence owns the editable name. Later occurrences point
      // to that draft key, including destinations defined after their first use.
      const refs=new Map();
      function assign(target,key) {
        if (!key) return;
        const selection=options.mapped.get(key);
        target.group.value=refs.get(key) || selection.value;
        if (target.group.value==='new') {
          target.label.value=selection.label;
          refs.set(key,target.key);
        }
        syncGroups();
      }
      template.rows.forEach((item,index)=>{
        const row=addRow({kind:item.kind,title:item.title,time:item.time,notes:item.notes,amounts:item.amounts},options.days[index],'');
        assign(row.target,item.role);
        for (const key of item.destinations) assign(row.addDestination('new'),key);
      });
    }
    else if (mode==='new') addRow({},options.day===undefined ? data.today : options.day,options.group_id || '');
    else for (const item of sources) addRow(item,item.day,groupKey(item));
    draft[0].kind.autofocus=true;
    return latest=>{
      const changed=JSON.stringify([data.groups,data.planned,data.vessels])!==
        JSON.stringify([latest.groups,latest.planned,latest.vessels]);
      data=latest;
      if (!changed) return;
      for (const r of draft) for (const t of [r.target,...r.outputs]) t.refreshChoices();
      syncGroups();
    };
  };
})();
