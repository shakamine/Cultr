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
  // Older plans stored only the density unit. An empty draft choice still inherits.
  const amountCulture = a => a?.culture_mode ??
    (a?.mode==='live_cells_ml'?'suspension':a?.mode==='live_cells_cm2'?'adherent':null);
  const {dayNumber,weekday,dayText,weekStart,add:addDays} = window.cultrDates;
  const stamp = row => [dayText(row.day),row.day && row.time].filter(Boolean).join(' ');
  const clock = value => value.trim().replace(/^(\d{1,2})(\d\d)$/,'$1:$2').replace(/^(\d):/,'0$1:');
  const groupKey = item => item.planned_key || (item.planned_id ? 'planned:' + item.planned_id : item.group_id || '');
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
    const {ids=[], plan_id} = options;
    const history=options.mode==='history';
    const mode=history?'new':options.mode;
    const sources = data.items.filter(item => ids.includes(item.id));
    const copying = mode === 'duplicate', editing = mode === 'edit';
    const severalPlans = new Set(sources.map(i => i.plan_id)).size > 1;
    const plan = sources[0] || data.items.find(i => i.plan_id === plan_id);
    const canAdd = !copying && !severalPlans;
    const title = copying ? 'Duplicate schedule' :
      editing ? 'Edit schedule' : plan_id ? 'Add to plan' : history ? 'Reuse in Plans' : 'Add items';
    const heading = el('h2','',title);
    const header = div('pe-header',heading);
    const form = el('form','pe-form');
    const rows = div('pe-rows');
    const draft = [];
    const alwaysTime=document.getElementById('schedule_time_default').checked;
    const showTime=field('show_time',{type:'checkbox',className:'',checked:alwaysTime});
    const times=el('datalist','');
    times.id='pe-time-options';
    for (let i=0;i<96;i++)
      times.append(new Option('',String(Math.floor(i/4)).padStart(2,'0')+':'+String(i%4*15).padStart(2,'0')));
    const more=el('details','pe-more',el('summary','','More options'),el('label','pe-combine',showTime,'Show time fields'));
    more.hidden=alwaysTime;
    showTime.addEventListener('change',()=>draft.forEach(r=>r.syncTime()));
    function collapse(r,collapsed) {
      r.block.classList.toggle('pe-collapsed',collapsed);
      r.heading.setAttribute('aria-expanded',String(!collapsed));
      if (!collapsed) return;
      const days=r.dates?.days() || [];
      const day=days[0] || r.day.value;
      const name=t=>t.label.disabled?t.group.selectedOptions[0]?.textContent:t.label.value.trim();
      const title=r.kind.value==='task'?r.task.value.trim():data.kinds[r.kind.value];
      const to=targets(r).slice(1).map(name).filter(Boolean);
      const date=stamp({day,time:r.time.value})+(days.length>1?' +'+(days.length-1):'');
      r.heading.textContent=[date,name(r.target)||'Unassigned',title || 'Select item',to.join(', ')].filter(Boolean).join(' · ');
      r.heading.title=r.heading.textContent;
    }
    function expand(r,closeOthers=false) {
      if (closeOthers) for (const item of draft) if (item!==r) collapse(item,true);
      collapse(r,false);
      updateActions();
    }
    let newGroups = new Map();
    const destinationLabels = new Map();
    const byId = id => data.groups.find(g => g.id === id);
    const groupText = g => g.label + (g.status === 'ended' ? ' · ended · ' + g.id.slice(0,6) : '');
    let sequence = 0;

    const combine = field('combine',{id:'pe-combine',type:'checkbox',className:''});
    const planName = field('plan_name',{id:'pe-name',value:severalPlans ? '' : plan?.plan_name || ''});
    const nameLabel = labeled('Plan name',planName,'',optional());
    const nameField = div('pe-name',nameLabel);
    const append = select('append_to');
    append.id='pe-append';
    if (!editing) planName.placeholder='Automatic';
    if (mode==='new' && !plan_id) {
      const choices=api.pendingPlans();
      if (choices.length) {
        append.add(new Option('New plan',''));
        for (const p of choices) append.add(new Option(p.label,p.id));
        nameField.prepend(labeled('Plan',append));
        append.addEventListener('change',()=>{
          nameLabel.hidden=planName.disabled=!!append.value;
        });
      }
    }
    const reason = field('reason',{maxLength:2000});
    const preview = div('pe-preview pe-live');
    const workspace = div('pe-workspace',form,preview);
    const add = button('+ Add another','another',()=>{
      const previous = draft.at(-1);
      const outputs=targets(previous).slice(1);
      const chosen = outputs.length>1 ? '' : (outputs[0] || previous.target).reference();
      const added = addRow({}, previous.day.value, chosen);
      expand(added,true);
      added.kind.focus();
    });
    const showPreview = button('Preview','preview',()=>submit(true),mode==='new'?'btn btn-default':'btn btn-primary');
    const save = button(copying ? 'Save copies' : editing ? 'Save changes' : 'Save schedule','save',
      ()=>submit(false),'btn btn-primary');
    const back = button('Back to edit','back',()=>togglePreview(false));
    const actions = div('pe-actions',button('Cancel','cancel',()=>api.close()),back,showPreview,save);
    const editor = div('pe-editor',header,workspace,actions);
    root.append(editor);
    let quick,grid,reuse,eventBlocked=false;

    function updateActions() {
      syncStart?.();
      const needsPreview = copying && !reuse || (editing && draft.length > 1);
      const total = draft.reduce((n,r)=>n+(r.dates?.days().length || 1),0);
      if (mode==='new') save.textContent=total>1 ? 'Save '+total+' items' : 'Save schedule';
      showPreview.hidden = !!reuse || form.hidden || (mode!=='new' && !needsPreview);
      save.hidden = needsPreview && !form.hidden;
      back.hidden = !form.hidden;
      const existing = draft.filter(r=>r.source.id).length;
      draft.forEach((r,i) => {
        r.remove.hidden = draft.length === 1 || (editing && r.source.id && existing === 1);
        if (r.block.classList.contains('pe-collapsed')) collapse(r,true);
        else {
          r.heading.textContent = 'Item ' + (i + 1);
          r.heading.title='Collapse item';
        }
        r.remove.setAttribute('aria-label',r.remove.textContent + ' item ' + (i + 1));
      });
    }
    function targetField(destination,source) {
      const sourceId=source.group_id;
      // A copied item's own output IDs are remapped on save, never reused.
      const originals=copying && destination ? sources.find(i=>i.id===source.id)?.destinations : null;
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
        planned.replaceChildren(...data.planned.filter(g=>!originals?.some(d=>d.planned_id===g.id)).map(g=>new Option(
          (g.label || g.display_label)+(g.pending?' · planned · ':' · no pending items · ')+g.id.slice(0,6),'planned:'+g.id)));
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
        if (ref.startsWith('planned:')) {
          const value={planned_id:ref.slice(8)};
          if (!label.disabled && label.value.trim()) value.planned_label=label.value.trim();
          return value;
        }
        return {group_id:ref || null};
      };
      group.addEventListener('change',()=>{
        if (t.destination) {
          if (t.selection!==group.value && hasFollowUp(null,[t.ref])) {
            group.value=t.selection;
            eventBlocked=true;
            return;
          }
          label.value='';
        }
        syncGroups();
      });
      label.addEventListener('input',()=>syncGroups());
      label.addEventListener('blur',()=>syncGroups(true));
      return t;
    }
    const isStart = kind=>['thaw','register_group'].includes(kind);
    const targets = r => r.kind.value==='passage' ? [r.target,...r.outputs] :
      isStart(r.kind.value) && r.target.group.disabled && r.birth ? [r.target,r.birth] : [r.target];
    const problem=el('div','record-warning pe-warning');
    problem.hidden=true;
    problem.setAttribute('role','status');
    workspace.after(problem);
    function warn(text) {
      problem.hidden=!text;
      problem.textContent=text || '';
    }
    function canRemove(r,outputs=targets(r).slice(1)) {
      return !hasFollowUp(r,outputs.map(t=>t.reference()));
    }
    function hasFollowUp(r,refs) {
      // A saved output can have another start. Check the final edit in syncGroups.
      if (editing) refs=refs.filter(ref=>!ref.startsWith('planned:'));
      const linked=draft.find(row=>row!==r && !isStart(row.kind.value) && refs.includes(row.target.reference()));
      if (!linked) return false;
      warn('Remove or reassign '+data.kinds[linked.kind.value]+' for '+
        linked.target.group.selectedOptions[0].textContent+' · '+dayText(linked.day.value)+' first.');
      return true;
    }
    const normalized = label=>label.trim().toLowerCase();
    const startHint=(kind,day)=>data.kinds[kind]+' · '+(day || 'Date open');
    const destinationLabel=(index,source,day)=>
      'Destination '+(index+1)+' · '+source+' · '+(day || 'Date open');
    // Draft references are identities, not labels. If a defining row is removed,
    // let a remaining reference own its editable name instead of losing it.
    function syncGroups(submitting=false) {
      const active=draft.flatMap(targets).filter(t=>!t.group.disabled);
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
      // A child can precede its parent in the draft. Resolve each chain from
      // the current keys and dates before rebuilding any select options.
      destinationLabels.clear();
      const origins=new Map();
      for (const r of draft) targets(r).slice(1).forEach((t,j)=>{
        if (t.group.value==='new') origins.set(t.key,{r,j});
      });
      function currentLabel(key,seen=new Set()) {
        if (names.get(key)) return names.get(key);
        if (!origins.has(key) || seen.has(key)) return 'Unnamed';
        seen.add(key);
        const {r,j}=origins.get(key);
        const first=r.dates?.days()[0] || r.day.value;
        if (isStart(r.kind.value)) return startHint(r.kind.value,first);
        const ref=r.target.reference();
        const source=ref.startsWith('draft:') ? currentLabel(ref,seen) :
          r.target.group.selectedOptions[0]?.textContent || 'Unassigned';
        return destinationLabel(j,source,first);
      }
      for (const key of origins.keys()) destinationLabels.set(key,currentLabel(key));
      const labels=[...names.values()].map(normalized);
      // A previous proposal reserves its name again if this draft selects
      // its ID. Other completed or canceled proposals remain history.
      const selected=new Set(active.map(t=>t.group.value));
      const reserved=data.planned.filter(g=>g.label && (g.pending || selected.has('planned:'+g.id)));
      for (const t of active) {
        const {group,shared,label,status,plannedLabel}=t;
        const value=group.value;
        shared.replaceChildren();
        for (const [key,name] of names) if (key!==t.key)
          shared.append(new Option((name || destinationLabels.get(key) || 'Unnamed')+' · planned',key));
        shared.hidden=shared.disabled=!shared.childElementCount;
        if (t.legacyId) for (const option of group.options)
          option.disabled=option.hidden=t.keepOrClear && !!option.value && option.value!==t.legacyId;
        group.value=value;
        if (group.selectedIndex<0) group.value=t.destination?'new':'';
        t.selection=group.value;
        t.ref=t.reference();
        const rename=(editing || copying) && t.destination && t.original===value && value.startsWith('planned:') &&
          data.planned.some(g=>'planned:'+g.id===value && !g.label);
        const creating=group.value==='new' || rename;
        label.required=creating && !t.destination;
        label.disabled=plannedLabel.hidden=!creating;
        const name=normalized(label.value);
        const check=creating && (submitting || name.length>=3) && (name || !t.destination);
        let problem='';
        if (check && !name) problem='Enter a label for the new planned group.';
        else if (check && labels.filter(x=>x===name).length>1) problem='This label is already in the draft. Select the group under “New in this plan” or use a different label.';
        else if (check && (data.previous_label_keys.includes(name) || data.groups.some(g=>normalized(g.label)===name)))
          problem='A group in Cultures already uses this label. Enter a different label.';
        else if (check && reserved.some(g=>normalized(g.label)===name)) problem='This label is already in use. Select the group under “Planned groups” or use a different label.';
        label.setCustomValidity(problem);
        label.setAttribute('aria-invalid',String(!!problem));
        status.textContent=problem || (check?'Label available.':'');
        const proposal=data.planned.find(g=>'planned:'+g.id===group.value);
        const missing=group.value.startsWith('planned:') && !proposal;
        const reused=proposal?.label && !proposal.pending &&
          reserved.some(g=>g.id!==proposal.id && normalized(g.label)===normalized(proposal.label));
        const actual=byId(group.value);
        const ended=actual?.status==='ended' && (copying || t.sourceId!==group.value);
        group.setCustomValidity(missing ? 'This planned group is no longer available. Select another group or create a new planned group.' :
          reused ? 'Another planned group uses this label. Choose a different group.' :
          ended ? '“'+actual.label+'” has ended. Choose an active group or leave this item unassigned.' : '');
      }
      // Only edits retain the original entry order. Copies are new rows.
      const items=new Map(data.items.map(i=>[i.id,i]));
      for (const r of draft) {
        const item=rowValue(r,true);
        item.day=r.dates?.days()[0] || item.day;
        if (editing && item.id) {
          item.entry_order=r.source.entry_order;
          items.set(item.id,item);
        } else items.set(r,item);
      }
      // A planned branch can itself be the source of a later Passage.
      const conditions=new Map();
      for (const [ref,item] of api.firstStarts(items.values(),groupKey)) {
        const index=item.destinations.findIndex(d=>groupKey(d)===ref);
        const mode=amountCulture(item.amounts?.outputs?.[index]) ?? item.amounts?.culture_mode;
        const source=item.kind==='passage'?groupKey(item):null;
        conditions.set(ref,{mode,source});
      }
      function sourceMode(ref) {
        const seen=new Set();
        while (conditions.has(ref) && !seen.has(ref)) {
          seen.add(ref);
          const choice=conditions.get(ref);
          if (choice.mode) return choice.mode;
          ref=choice.source;
        }
        return byId(ref)?.culture_mode || 'adherent';
      }
      // A follow-up can be selected after its destination was removed.
      const savedStarts=editing && api.firstStarts(data.items,groupKey);
      for (const r of draft) {
        const seen=new Map();
        r.sourceMode=sourceMode(r.target.reference());
        for (const [index,t] of targets(r).entries()) {
          if (t.group.disabled) continue;
          const ref=t.reference();
          if (editing && !t.destination && savedStarts.has(ref) && !conditions.has(ref))
            t.group.setCustomValidity(t.group.selectedOptions[0].textContent+' has no remaining start. Keep a start or choose another group.');
          if (seen.has(ref)) {
            const other=seen.get(ref) ? 'destination '+seen.get(ref) : 'the source';
            t.group.setCustomValidity('Destination '+index+' uses the same group as '+other+'. Choose a different planned group.');
          } else seen.set(ref,index);
        }
        r.amounts.sync(r,data);
      }
      // Only a shared, existing source identifies "this group" for the schedule.
      const source = byId(draft[0]?.target.group.value);
      form.dataset.groupId = source && draft.every(r=>r.target.group.value===source.id) ? source.id : '';
    }
    function addRow(source, date, groupValue, after=null) {
      const heading = button('',null,()=>{
        if (block.classList.contains('pe-collapsed')) expand(r);
        else collapse(r,true);
      },'pe-row-toggle');
      heading.setAttribute('aria-expanded','true');
      const {kind,control}=kindPicker(data.kinds,source.kind);
      const task = field('title',{value:source.kind==='task' ? source.title : ''});
      // Reuse in Plans turns standalone notes into task titles, even with Copy notes off.
      task.toggleAttribute('data-from-note',after ? after.task.hasAttribute('data-from-note') :
        history && source.kind==='task');
      const taskLabel = labeled('Task',task,'pe-task');
      const updateTask = () => {
        task.required = kind.value === 'task';
        taskLabel.hidden = !task.required;
        task.disabled = !task.required;
      };
      kind.addEventListener('change',updateTask);
      updateTask();

      const target=targetField(false,source);
      const groupField=labeled('Group',target.group,'pe-group');
      const outputs=[];
      const outputList=div('pe-dest-list');
      const addOutput=button('+ Add destination',null,()=>addDestination('new').label.focus(),'pe-add-output');
      const destinations=div('pe-outputs',outputList,addOutput);
      function addDestination(value) {
        const t=targetField(true,source);
        t.original=value;
        t.label.placeholder='Optional';
        const remove=button('Remove',null,()=>{
          if (!canRemove(r,[t])) { eventBlocked=true; return; }
          const index=outputs.indexOf(t);
          r.amounts.removeOutput(index);
          outputs.splice(index,1);
          line.remove();
          addOutput.disabled=false;
          syncGroups();
        },'pe-remove');
        const line=div('pe-destination',labeled('Planned group',t.group),t.plannedLabel,remove);
        t.line=line;
        outputList.append(line);
        outputs.push(t);
        addOutput.disabled=outputs.length>=50;
        syncGroups();
        t.group.value=value || 'new';
        syncGroups();
        return t;
      }
      // Source-only starts from earlier schedules keep their assignment on edits.
      if (editing && isStart(source.kind) && !source.destinations?.length) target.legacyId=groupKey(source);
      let previousKind=kind.value;
      function updateKind() {
        const start=isStart(kind.value);
        target.keepOrClear=start && kind.value===source.kind && !!target.legacyId;
        if (target.keepOrClear && target.group.value!==target.legacyId) target.group.value='';
        target.group.disabled=groupField.hidden=start && !target.keepOrClear;
        if (target.group.disabled) {
          if (!r.birth) {
            const t=r.birth=targetField(true,source);
            t.original=source.outputs?.[0] || (!copying && isStart(source.kind) && source.destinations?.[0] ? groupKey(source.destinations[0]) : 'new');
            t.group.value=t.original || 'new';
            t.label.placeholder='Optional';
            t.line=div('pe-destination pe-birth',labeled('New group',t.group),t.plannedLabel);
            block.insertBefore(t.line,r.amounts.root);
          }
          r.birth.line.hidden=false;
        } else if (r.birth) r.birth.line.hidden=true;
        if (r.birth) r.birth.group.disabled=r.birth.label.disabled=!target.group.disabled;
        if (start) target.label.disabled=target.plannedLabel.hidden=true;
        previousKind=kind.value;
        const passage=kind.value==='passage';
        groupField.firstChild.textContent=passage?'Source group':'Group';
        destinations.hidden=!passage;
        for (const t of outputs) t.group.disabled=t.label.disabled=!passage;
        // Follow-ups read the active section when resolving inherited conditions.
        r.amounts.setKind(r);
        syncGroups();
      }
      kind.addEventListener('change',()=>{
        const previous=previousKind==='passage'?outputs:isStart(previousKind) && r.birth?[r.birth]:[];
        if (previous.length && !(isStart(previousKind) && isStart(kind.value)) && !canRemove(r,previous)) {
          kind.value=previousKind;
          updateTask();
          eventBlocked=true;
          return;
        }
        updateKind();
        // Only a new selection gets a default. An existing passage may have none.
        if (kind.value==='passage' && !outputs.length) addDestination('new');
      });

      const day = field('day',{type:'date',value:date || '',max:'9999-12-31'});
      const time = field('time',{value:source.time || '',placeholder:'HH:MM',maxLength:5,autocomplete:'off'});
      time.setAttribute('list',times.id);
      time.pattern='([01][0-9]|2[0-3]):[0-5][0-9]';
      time.title='Enter HH:MM or choose a time.';
      time.addEventListener('change',()=>{ time.value=clock(time.value); syncGroups(); });
      const timeField=labeled('Time',time,'pe-time');
      const timeToggle=button('+ Time',null,()=>{
        const open=timeField.hidden;
        if (!open) {
          time.value='';
          syncGroups();
        }
        syncTime(open);
        if (open) time.focus();
      },'pe-time-toggle');
      function syncTime(open=showTime.checked || !!time.value) {
        timeField.hidden=!open;
        block.classList.toggle('pe-no-time',!open);
        timeToggle.hidden=showTime.checked;
        timeToggle.textContent=open?'Remove time':'+ Time';
        timeToggle.setAttribute('aria-expanded',String(open));
      }
      const dayName = el('span','pe-weekday');
      const clear = Object.assign(el('button','pe-clear','Clear'),{type:'button'});
      const dateLabel = labeled('Date',day,'pe-day',dayName);
      const updateDay = () => {
        dayName.textContent = day.value ? weekday(day.value) : 'Date open';
        time.disabled = timeToggle.disabled = !day.value;
        clear.hidden = !day.value;
      };
      const notes = Object.assign(el('textarea','form-control'),{name:'notes',maxLength:2000,rows:2,value:source.notes || ''});
      const noteLabel = labeled('Notes',notes,'pe-notes',optional());
      const remove = button(source.id ? 'Omit' : 'Remove', null,()=>{
        if (!canRemove(r,targets(r).slice(1))) { eventBlocked=true; return; }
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
          amounts:r.amounts.value(true),
          days:r.dates.days(),outputs:targets(r).slice(1).map(()=>'new')},
          day.value,target.reference(),r);
        expand(copy,true);
        copy.day.focus();
      },'pe-duplicate'));
      head.append(remove);
      const dateField=div('pe-date',dateLabel,clear);
      const block = div('pe-row',head,control,groupField,
        dateField,div('pe-clock',timeToggle,timeField));
      const r={source,planId:source.plan_id,heading,block,kind,target,outputs,addDestination,day,time,task,notes,remove,updateDay,syncTime,destinations};
      if (mode==='new') {
        r.dates=window.cultrPlanDates({day,clear,updateDay,today:data.today,initialDays:source.days,
          onChange:()=>{ syncGroups(); updateActions(); }});
        dateField.append(div('pe-date-tools',r.dates.toggle,clear));
        block.append(r.dates.root);
      } else {
        const changeDay=()=>{ updateDay(); syncStart(); syncGroups(); };
        day.addEventListener('input',updateDay);
        day.addEventListener('change',changeDay);
        clear.setAttribute('aria-label','Clear date');
        clear.addEventListener('click',()=>{
          day.value='';
          changeDay();
          day.focus();
        });
        updateDay();
      }
      block.append(taskLabel,target.plannedLabel,destinations);
      r.amounts=window.cultrPlanAmounts(source,{el,div,field,select,labeled,optional,amountCulture,rowKey:target.key});
      block.append(r.amounts.root);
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
      if (kind.value==='passage') {
        for (const ref of source.outputs || (source.destinations || []).map(groupKey)) addDestination(ref);
        if (!outputs.length && !source.id && !source.outputs) addDestination('new');
      }
      syncTime();
      updateActions();
      return r;
    }

    function rowValue(r,forDraft=false) {
      const outputs=targets(r).slice(1);
      const birth=isStart(r.kind.value) && outputs[0];
      // Only editing an original outputless start can keep it outputless.
      const keepWithoutOutput=editing && r.source.id && birth && r.kind.value===r.source.kind && !r.source.destinations?.length &&
        birth.group.value==='new' && !birth.label.value.trim() && !draft.some(x=>x.target.group.value===birth.key);
      return {
        id:r.source.id || null,revision:r.source.revision || null,
        plan_id:r.planId || (copying?null:plan?.plan_id || null),
        ...(birth?{}:r.target.value()),
        destinations:keepWithoutOutput ? [] : outputs.map(t=>t.value()),
        amounts:r.amounts.value(forDraft),
        kind:r.kind.value,title:r.kind.value==='task' ? r.task.value.trim() : data.kinds[r.kind.value],
        day:r.day.value || null,time:r.day.value && r.time.value || null,notes:r.notes.value.trim() || null
      };
    }

    function draftItems(live=false) {
      return draft.flatMap((r,index)=>{
        const value=rowValue(r);
        // Keep each date linked to its editable row, including incomplete rows.
        // Display labels and indices never enter a save request.
        if (live) {
          value.itemIndex=index;
          value.title ||= value.kind==='task'?'Task':'Select item';
          if (!r.day.validity.valid) value.day=value.time=null;
          if (value.time) value.time=clock(value.time);
        }
        const days=r.dates?.days();
        if (!days?.length) return [value];
        // Only the first occurrence owns the draft's follow-ups. The other
        // dates must not silently acquire the same unnamed destination.
        return days.map((day,i)=>({...value,day,destinations:value.destinations.map(d=>
          i && d.planned_key && !d.planned_label ? {} : d)}));
      });
    }
    function payload() {
      const request={mode,rows:draftItems(),combine:combine.checked,reason:reason.value.trim()};
      // A grid can replace every copy. The remaining additions form a new plan.
      if (copying && !request.rows.some(row=>row.id)) {
        request.mode='new';
        for (const row of request.rows) row.plan_id=null;
      }
      const name=planName.value.trim() || null;
      if (append.value) request.append_to=append.value;
      else if (!nameField.hidden && (copying || !plan || name !== (plan.plan_name || null))) request.name=name;
      return request;
    }
    const outputLabel = d => d?.planned_label || d?.label ||
      (d?.planned_id && data.planned.find(g=>g.id===d.planned_id)?.label);
    function groupSummary(i) {
      // A start displays its only output as the group, just like the saved card.
      if (isStart(i.kind) && !groupKey(i)) return {name:outputLabel(i.destinations?.[0]) || 'New group'};
      const group = byId(i.group_id);
      const linked=data.planned.find(g=>g.id===i.planned_id);
      const planned = i.planned_label || destinationLabels.get(i.planned_key) || linked?.label || linked?.display_label;
      const name=planned ? planned+' · planned' : group ? groupText(group) : 'Unassigned';
      const outputs=i.destinations?.map((d,j)=>outputLabel(d) || 'Destination '+(j+1)).join(', ');
      return {name,outputs};
    }
    function describe(i) {
      const {name,outputs}=groupSummary(i);
      const detail=div('pe-summary',el('strong','',(i.title || data.kinds[i.kind])+' · '+name),el('span','',stamp(i)));
      if (outputs) detail.append(el('span','','→ '+outputs));
      if (i.amounts) detail.append(el('span','',window.cultrAmountText(i,data)));
      if (i.notes) detail.append(el('span','pe-hint',i.notes));
      return detail;
    }
    function calendarItem(i) {
      const saved=i.status==='pending';
      const {name,outputs}=groupSummary(i);
      const group=outputs ? name+' → '+outputs : name;
      const row=draft[i.itemIndex];
      const label=row?'Item '+(i.itemIndex+1):saved?'Saved':'Draft';
      const open=el(row?'button':'div','pv-open',
        div('pv-meta',el('strong','',label),i.time || ''),
        div('pv-group',group),div('pv-title',window.cultrPlanIcon(i),i.title));
      if (row) {
        open.type='button';
        open.addEventListener('click',()=>{
          expand(row,true);
          row.kind.focus({preventScroll:true});
          row.block.scrollIntoView({block:'nearest'});
        });
      }
      const card=div('pv-item '+(saved?'pe-saved':'pe-draft')+(i.kind==='task'?' pv-task':''),open);
      card.title=[stamp(i),group,i.title,window.cultrAmountText(i,data),i.notes].filter(Boolean).join(' · ');
      return card;
    }
    function calendarPreview(items) {
      // Use only weeks touched by this draft, even if its dates are months apart.
      const weeks=new Set(items.filter(i=>i.day).map(i=>weekStart(i.day)));
      // An edit replaces a pending slot. A duplicate keeps its original slot.
      const replaced=new Set(editing ? items.map(i=>i.id) : []);
      const saved=data.items.filter(i=>i.day && i.status==='pending' && !replaced.has(i.id));
      const days=Map.groupBy([...items,...saved],i=>i.day);
      for (const start of [...weeks].sort()) {
        const calendar=div('pv-calendar panel-box');
        const range=dayText(start)+' – '+dayText(addDays(start,6));
        for (let n=0;n<7;n++) {
          const day=addDays(start,n);
          const box=el('section','pv-day'+(n===0 || n===6?' pv-weekend':''));
          box.dataset.peDay=day;
          box.setAttribute('aria-label',dayText(day));
          if (day===data.today) box.setAttribute('aria-current','date');
          const entries=days.get(day) || [];
          entries.sort((a,b)=>(a.time || '').localeCompare(b.time || '') || a.title.localeCompare(b.title));
          box.append(div('pv-day-head',el('span','pv-num',Number(day.slice(8))),el('span','pv-weekday',weekday(day))),
            div('pv-slots',...entries.map(calendarItem)));
          calendar.append(box);
        }
        preview.append(el('section','pe-week',el('h4','',range),calendar));
      }
      if (days.has(null)) preview.append(el('section','pe-unscheduled',el('h4','','Date open'),
        div('pv-slots',...days.get(null).map(calendarItem))));
    }
    // Resolve edited or copied destinations before displaying their follow-ups,
    // which can appear first. Keep the original rows and save payload unchanged.
    function previewRows(rows) {
      if (mode==='new') return rows;
      const labels=new Map();
      rows.forEach((row,i)=>{
        const original=draft[i].source.destinations;
        row.destinations.forEach((d,j)=>{
          if (!original?.some(o=>o.planned_id===d.planned_id && !o.label)) return;
          const source=byId(row.group_id)?.label || row.planned_label ||
            data.planned.find(g=>g.id===row.planned_id)?.label || 'Unassigned';
          const hint=isStart(row.kind) ? startHint(row.kind,row.day) : destinationLabel(j,source,row.day);
          labels.set(d.planned_id,d.planned_label || labels.get(d.planned_id) || hint);
        });
      });
      return rows.map(row=>labels.has(row.planned_id) ? {...row,planned_label:labels.get(row.planned_id)} : row);
    }
    function renderPreview() {
      if (eventBlocked) {eventBlocked=false;return;}
      const items=draftItems(true);
      warn(api.sourceWarning(items,editing));
      if (grid) return grid.refresh(data);
      if (reuse) return reuse.refresh();
      if (quick) return quick(data);
      if (!form.hidden) {
        preview.replaceChildren(el('h3','','Calendar',el('span','pe-hint',
          items.length+(items.length===1?' draft item':' draft items'))));
        return calendarPreview(previewRows(items));
      }
      const request=payload();
      const count=request.rows.length;
      const name=append.value ? append.selectedOptions[0].textContent :
        nameField.hidden ? (plan_id && plan ? planLabel(plan) : 'Keep original grouping') :
        planName.value.trim() || (editing?'Unnamed plan':'Automatic plan name');
      preview.replaceChildren(el('h3','',name+' · '+count+(count===1?' item':' items')));
      if (mode==='new') return calendarPreview(request.rows);
      if (request.reason) preview.append(el('p','pe-hint',request.reason));
      const after=previewRows(request.rows);
      draft.forEach((r,i)=>{
        const source=div('pe-before');
        if (r.source.id) {
          source.append(el('span','pe-hint',planLabel(r.source)),describe(r.source));
        } else source.textContent='New item';
        preview.append(div('pe-compare',source,el('span','pe-arrow','→'),describe(after[i])));
      });
    }
    function togglePreview(show) {
      form.hidden=show;
      preview.classList.toggle('pe-live',!show);
      heading.textContent=show?'Preview · '+title:title;
      updateActions();
      renderPreview();
      preview.scrollTop=0;
      editor.closest('dialog').scrollTop=0;
      (show?back:showPreview).focus({preventScroll:true});
    }
    function submit(review) {
      syncGroups(true);
      for (const r of draft) {
        r.task.setCustomValidity(r.task.required && !r.task.value.trim() ? 'Enter a task description.' : '');
      }
      if (!draft.length) return;
      if (reuse && save.disabled) return reuse.edit();
      const invalid=draft.filter(r=>r.block.querySelector(':invalid'));
      if (invalid.length && reuse) reuse.edit();
      if (invalid.length && grid) {
        grid.edit(invalid[0]);
        invalid[0].block.querySelector(':invalid').reportValidity();
        return;
      }
      if (invalid.length && form.hidden) togglePreview(false);
      for (const r of invalid) {
        expand(r);
        for (const section of r.block.querySelectorAll('details:has(:invalid)')) section.open=true;
      }
      if (!form.reportValidity()) return;
      if (review) togglePreview(true);
      else api.save(payload());
    }
    form.noValidate=true;
    form.addEventListener('submit',e=>{
      e.preventDefault();
      if (grid) grid.enter(); else submit(!quick && !reuse && !showPreview.hidden);
    });
    // Selects and checkboxes update dependent fields on change. Text updates
    // on input only, so leaving a field to click a card keeps that card in place.
    const useChange='select,[name=start],[type=checkbox],[type=radio]';
    form.addEventListener('input',e=>{
      if (e.target.name==='title') e.target.setCustomValidity('');
      if (!e.target.matches(useChange)) renderPreview();
    });
    form.addEventListener('change',e=>{
      if (e.target.name==='amount_culture_mode') syncGroups();
      if (e.target.matches(useChange)) renderPreview();
    });
    form.addEventListener('click',e=>{
      if (e.target.closest('button')) renderPreview();
    });

    let syncStart;
    if (copying || editing || history) {
      const start=field('start',{type:'date',id:'pe-start',required:true,max:'9999-12-31'});
      const week=el('span','pe-weekday');
      const shift = div('pe-shift',labeled(history?'Plan start':copying?'Day 0':'Move first date to',start,'',week),
        el('span','pe-hint','Shift all dated items together. Times and spacing stay the same.'));
      const draftDays=()=>draft.flatMap(r=>r.dates?.days() || [r.day.value]).filter(Boolean).sort();
      syncStart=()=>{
        const days=draftDays();
        const first=days[0], last=days.at(-1);
        shift.hidden=start.disabled=!first || (editing && draft.length===1) || (history && !reuse && first===last);
        if (first) start.max=addDays('9999-12-31',dayNumber(first)-dayNumber(last));
        start.value=first || '';
        week.textContent=first ? weekday(first) : '';
      };
      start.addEventListener('change',()=>{
        if (!start.validity.valid) { week.textContent=''; return; }
        const offset=dayNumber(start.value)-dayNumber(draftDays()[0]);
        for (const r of draft) {
          if (!r.day.value) continue;
          if (r.dates?.shift) r.dates.shift(offset);
          else {
            r.day.value=addDays(r.day.value,offset);
            r.updateDay();
          }
        }
        syncGroups();
        updateActions();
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
    form.append(nameField,more,times);
    if (editing) form.append(labeled('Reason for changes',reason,'pe-reason',optional()));
    if (history || copying) {
      for (const item of history?options.rows:sources)
        addRow({...item,outputs:item.destinations?.map(()=>'new')},item.day,'');
    } else if (mode==='new' && !options.grid) addRow({},options.day===undefined ? data.today : options.day,options.group_id || '');
    else for (const item of sources) addRow(item,item.day,groupKey(item));
    if (draft.length) expand(draft[0],true);
    function openGrid() {
      grid=window.cultrPlanGrid({editor,heading,actions,workspace,el,div,button,api,copying,combine,
        data,draft,targets,destinationLabels,canRemove,addRow,syncGroups,rowValue,key:groupKey,expand,isStart,warn,submit,
        changed:()=>{ syncGroups(); updateActions(); renderPreview(); }});
    }
    if (options.grid) openGrid();
    if (history || copying) {
      reuse=window.cultrPlanReuse({editor,heading,form,rows,actions,draft,data,el,div,button,
        groupKey,targets,syncGroups,updateActions,rowValue,describe,copying,reference:options.history?.reference,
        finish:useGrid=>{
          reuse=null;
          if (useGrid) openGrid();
          else if (draft.length) expand(draft[0],true);
          renderPreview();
        }});
    }
    if (options.quick) {
      quick=window.cultrPlanQuick(draft[0],{editor,heading,form,save,nameField,more,showTime,el,div,button,
        fromGroup:!!options.group_id,full:()=>{
          quick=null;
          heading.textContent=title;
          editor.closest('dialog').classList.add('plan-wide');
          syncGroups();
          updateActions();
          renderPreview();
        }});
    } else if (!grid && !reuse) draft[0].kind.autofocus=true;
    renderPreview();
    return latest=>{
      const changed=JSON.stringify([data.groups,data.previous_label_keys,data.planned,data.vessels])!==
        JSON.stringify([latest.groups,latest.previous_label_keys,latest.planned,latest.vessels]);
      data=latest;
      if (changed) {
        for (const r of draft) for (const t of targets(r)) t.refreshChoices();
        syncGroups();
      }
      if (!form.hidden || mode==='new') renderPreview();
    };
  };
})();
