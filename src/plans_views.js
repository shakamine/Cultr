// Calendar and List project the same server snapshot.
// Only layout choices persist locally. In particular, there is no cached ledger.
window.cultrPlanViews = function (root, api) {
  const views = {calendar:'Calendar', list:'List'};
  const groups = {date:'Date', plan:'Plan', culture:'Culture'};
  let view = 'calendar', grouping = 'date', weeks = 2, showPast = false, pastCount = 0;
  try {
    const saved = localStorage.getItem('cultr.planView');
    const savedGroup = localStorage.getItem('cultr.planGrouping');
    if (Object.hasOwn(groups,savedGroup)) grouping = savedGroup;
    if (Object.hasOwn(views,saved)) view = saved;
    if (localStorage.getItem('cultr.planWeeks') === '4') weeks = 4;
  } catch { /* Browser storage is optional. */ }
  function remember() {
    try {
      localStorage.setItem('cultr.planView', view);
      localStorage.setItem('cultr.planGrouping', grouping);
      localStorage.setItem('cultr.planWeeks', String(weeks));
    } catch { /* Session only. */ }
  }

  const {asDate,add,weekStart,weekday,dayText} = window.cultrDates;
  const range = new Intl.DateTimeFormat('en-US',{month:'short',day:'numeric',year:'numeric',timeZone:'UTC'});

  const compare = (a,b) => Number(!a.day)-Number(!b.day) ||
    (a.day || '').localeCompare(b.day || '') || (a.time || '').localeCompare(b.time || '') ||
    a.title.localeCompare(b.title);
  const dayKey = item => item.day ?? null;
  const planKey = item => item.plan_id ?? null;

  let data, allItems, items, start, dragged, selecting = false, showRange = false, from, to, todayOnly = false;
  let todayRows, earlierRows, showEarlier;
  const showStatus = {completed:true, canceled:false};
  const selected = new Set();
  window.cultrPlanViews.hasSelection = () => selected.size > 0;
  let filtersOpen = false, planRows;
  const plans = {key:'plan', title:'Plans', ids:new Set(), search:''};
  const activeGroups = {key:'group', title:'Active groups', ids:new Set(), search:''};
  const filters = [plans,activeGroups];
  const attention = new Set();
  const flagsByName = {'Overdue':i=>i.overdue,'Needs review':i=>i.needs_review,'Date open':i=>!i.day};
  const isPending = i => i.status === 'pending';
  const isEarlier = i => i.day && i.day<data.today;
  const isPast = i => isEarlier(i) && !isPending(i);
  const end = () => add(start, weeks*7 - 1);
  const inRange = (day,first,last) => !!day && day>=first && day<=last;
  function itemLabels(i,title=i.title) {
    const group = i.group_label || i.destinations?.length ? api.group(i) : '';
    return {group, label:[group,title].filter(Boolean).join(' · ')};
  }
  function node(tag,cls,...children) {
    const el = document.createElement(tag);
    if (cls) el.className = cls;
    el.append(...children.flat().filter(c => c != null && c !== false));
    return el;
  }
  const div = (cls,...children) => node('div',cls,...children);
  const span = (cls,...children) => node('span',cls,...children);
  function button(text, action, cls='btn btn-default', name) {
    const b = node('button',cls,text);
    b.type = 'button';
    b.addEventListener('click',action);
    if (name) {
      b.setAttribute('aria-label',name);
      b.title = name;
    }
    return b;
  }
  function switcher(name,options,current,key,change) {
    const holder = div('pv-toggle');
    holder.setAttribute('role','group');
    holder.setAttribute('aria-label',name);
    for (const [value,text] of Object.entries(options)) {
      const b = button(text,()=>{ change(value); remember(); paint(); },'pv-option');
      b.dataset[key] = value;
      b.setAttribute('aria-pressed',String(value===String(current)));
      holder.append(b);
    }
    return holder;
  }

  // Build both pickers from the whole snapshot so one choice never hides
  // another. Labels can change or repeat. Only IDs determine membership.
  function setChoices(filter,choices) {
    const key = name=>name.trim().toLowerCase();
    const names = Map.groupBy(choices,([,name])=>key(name));
    choices.sort(([a,x],[b,y])=>x.localeCompare(y) || a.localeCompare(b));
    filter.choices = new Map(choices.map(([id,name])=>[
      id,names.get(key(name)).length>1 ? name+' · '+id.slice(0,8) : name
    ]));
    for (const id of filter.ids) if (!filter.choices.has(id)) filter.ids.delete(id);
  }
  function updateChoices() {
    planRows = Map.groupBy(allItems,planKey);
    setChoices(plans,Array.from(planRows,([id,rows])=>{
      const first = rows[0];
      const name = first.plan_name || (rows.length===1 ? itemLabels(first).label : dayText(first.day)+' · '+rows.length+' items');
      return [id,name];
    }));
    setChoices(activeGroups,data.groups.filter(g=>g.status==='active').map(g=>[g.id,g.label]));
  }
  const filterCount = ()=>plans.ids.size+activeGroups.ids.size+attention.size;
  const pendingPlans=()=>Array.from(plans.choices,([id,label])=>({id,label}))
    .filter(p=>planRows.get(p.id).some(isPending));
  const itemFilter = (planIds,groupIds,flags)=>i=>
    (!planIds.size || planIds.has(i.plan_id)) && (!groupIds.size || groupIds.has(i.group_id)) &&
    (!flags.size || (isPending(i) && Array.from(flags).some(name=>flagsByName[name](i))));
  const matchesFilters = itemFilter(plans.ids,activeGroups.ids,attention);
  function clearFilters() {
    attention.clear();
    for (const filter of filters) {
      filter.ids.clear();
      filter.search = '';
    }
  }
  function toggleFilters() {
    filtersOpen = !filtersOpen;
    for (const filter of filters) filter.search = '';
    paint();
    root.querySelector('[data-plan-filters]').focus({preventScroll:true});
  }
  function dismissFilters(e) {
    // The first Escape clears a nonempty search field in the browser.
    if (filtersOpen && e.key==='Escape' && (e.target.type!=='search' || !e.target.value)) toggleFilters();
  }
  function filterButton() {
    const n = filterCount();
    const toggle = button(n?'Filters ('+n+')':'Filters',toggleFilters,
      'btn pv-filter-button '+(n?'btn-primary':'btn-default'));
    toggle.dataset.planFilters = '';
    toggle.addEventListener('keydown',dismissFilters);
    toggle.setAttribute('aria-expanded',String(filtersOpen));
    toggle.setAttribute('aria-controls','pv-filter-panel');
    return toggle;
  }
  function filterChoice(key,selectedIds,id,name) {
    const check=node('input');
    check.type='checkbox';
    check.checked=selectedIds.has(id);
    check.dataset.planFilter=key+':'+id;
    check.addEventListener('change',()=>{
      if (check.checked) selectedIds.add(id);
      else selectedIds.delete(id);
      paint();
    });
    return node('label','',check,name);
  }
  function picker(filter) {
    const search = node('input','form-control');
    search.type = 'search';
    search.dataset.planSearch = filter.key;
    search.placeholder = 'Search '+filter.title.toLowerCase();
    search.value = filter.search;
    const list = div('pv-choices');
    list.setAttribute('role','group');
    list.setAttribute('aria-label',filter.title);
    function showChoices() {
      filter.search = search.value;
      const query = search.value.trim().toLowerCase();
      list.replaceChildren();
      list.scrollTop = 0;
      for (const [id,name] of filter.choices) {
        if (!name.toLowerCase().includes(query)) continue;
        list.append(filterChoice(filter.key,filter.ids,id,name));
      }
      if (!list.childElementCount) list.append(query?'No matches.':'No '+filter.title.toLowerCase()+'.');
    }
    search.addEventListener('input',showChoices);
    showChoices();
    return div('pv-picker',node('label','',filter.title,search),list);
  }
  function filterPanel() {
    const panel = div('pv-pickers panel-box');
    panel.id = 'pv-filter-panel';
    panel.hidden = !filtersOpen;
    if (filtersOpen) {
      panel.append(...filters.map(picker));
      const focus=div('pv-filters pv-attention',span('','Pending'));
      for (const name of Object.keys(flagsByName)) focus.append(filterChoice('pending',attention,name,name));
      panel.append(focus);
      panel.addEventListener('keydown',dismissFilters);
    }
    if (!filterCount()) return panel;
    const summary = div('pv-applied');
    if (attention.size) summary.append(span('',Array.from(attention).join(' or ')));
    for (const filter of filters) {
      if (!filter.ids.size) continue;
      const names = Array.from(filter.ids,id=>filter.choices.get(id)).join(', ');
      const text = span('',node('strong','',filter.title+' · '),names);
      text.title = names;
      summary.append(text);
    }
    summary.append(button('Clear filters',()=>{
      clearFilters();
      paint();
      root.querySelector('[data-plan-filters]').focus({preventScroll:true});
    },'pv-link'));
    return div('pv-filter-panel',panel,summary);
  }

  // A hidden item must not be copied or edited via a range or a stale selection.
  function filterItems() {
    const allowed = allItems.filter(i=>matchesFilters(i) && (isPending(i) || showStatus[i.status]));
    pastCount = allowed.filter(isPast).length;
    items = view==='list' && !showPast ? allowed.filter(i=>!isPast(i)) : allowed;
    const ids = new Set(items.map(i=>i.id));
    for (const id of selected) if (!ids.has(id)) selected.delete(id);
    if (!allowed.length) selecting = false;
  }
  function statusFilters() {
    const filters = div('pv-filters');
    filters.setAttribute('role','group');
    filters.setAttribute('aria-label','Show items by status');
    for (const [status,title] of Object.entries({completed:'Completed',canceled:'Canceled'})) {
      const check = node('input');
      check.type = 'checkbox';
      check.dataset.planStatus = status;
      check.checked = showStatus[status];
      check.addEventListener('change',()=>{
        showStatus[status] = check.checked;
        paint();
      });
      filters.append(node('label','',check,title));
    }
    return filters;
  }
  function printButton(scope,planId) {
    const label = scope==='selected' ? 'Print selected' : scope==='plan' ? 'Print plan' : 'Print';
    const open = ()=>api.print({scope,ids:[...selected],planId,
      matches:filterCount() ? itemFilter(new Set(plans.ids),new Set(activeGroups.ids),new Set(attention)) : null});
    const b = button(label,open,scope==='today'?'pv-link':'btn btn-default',label);
    b.setAttribute('aria-haspopup','dialog');
    if (planId) b.dataset.planPrintId=planId;
    b.dataset.planPrint=scope;
    if (scope==='today') {
      const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
      svg.setAttribute('viewBox','0 0 24 24');
      svg.setAttribute('aria-hidden','true');
      const path=document.createElementNS(svg.namespaceURI,'path');
      path.setAttribute('d','M6 8V3h12v5M6 17H3V8h18v9h-3M6 14h12v7H6zM17 11h1');
      svg.append(path);
      b.classList.add('pv-print');
      b.replaceChildren(svg,span('',label));
    }
    return b;
  }
  function toolbar() {
    const select = button(selecting?'Done selecting':'Select items',()=>{
      selecting = !selecting;
      selected.clear();
      showRange = false;
      from = start;
      to = end();
      paint();
    });
    select.dataset.planSelect = '';
    select.setAttribute('aria-pressed',String(selecting));
    select.disabled = !items.length && !selecting;
    const create = button([api.icon({kind:'plan'}),'Add items'],()=>api.newItem({day:data.today}),'btn btn-primary','Add items');
    create.dataset.planNew = '';
    const grid=button([api.icon({kind:'grid_entry'}),'Grid entry'],()=>api.newItem({grid:true}),'btn btn-primary');
    grid.dataset.planGrid='';
    const tools = div('pv-tools',printButton('today'));
    return div('toolbar pv-heading', node('h1','','Plans'),
      switcher('Plans view',views,view,'planView',value=>{view=value;}),
      statusFilters(),tools,div('actions',select,grid,create));
  }

  function more(label,actions) {
    const trigger=node('summary','btn btn-default','⋯');
    trigger.setAttribute('aria-label',label);
    trigger.title=label;
    const menu=node('details','pv-more',trigger,div('plan-item-menu',actions));
    function dismiss() {
      menu.open=false;
      trigger.focus({preventScroll:true});
    }
    // Give the dialog a visible return target before the action calls showModal().
    menu.addEventListener('click',e=>{if (e.target.closest('button')) dismiss();},{capture:true});
    menu.addEventListener('keydown',e=>{if (e.key==='Escape') dismiss();});
    return menu;
  }
  document.addEventListener('click',e=>{
    for (const menu of root.querySelectorAll('.pv-more[open]')) if (!menu.contains(e.target)) menu.open=false;
  });

  function setSelection(rows,checked) {
    for (const i of rows) {
      if (checked) selected.add(i.id);
      else selected.delete(i.id);
    }
    paint();
  }
  function pick(rows,key,caption,name) {
    const count=rows.filter(i=>selected.has(i.id)).length;
    const box=node('input');
    box.type='checkbox';
    box.dataset.planPick=key;
    box.disabled=!rows.length;
    box.checked=count>0 && count===rows.length;
    box.indeterminate=count>0 && count<rows.length;
    if (name) box.setAttribute('aria-label',name);
    box.addEventListener('change',()=>setSelection(rows,box.checked));
    return node('label','pv-pick',box,caption);
  }
  // An explicit date range can reach beyond the calendar's visible weeks.
  function selectionBar() {
    const last=end();
    const inPeriod=i=>inRange(i.day,start,last);
    const all=view==='calendar' ? pick(items.filter(inPeriod),'period','Select '+weeks+' weeks')
                                : pick(items,'all','Select all');
    const rangeToggle=button('Date range',()=>{showRange=!showRange;paint();},'pv-link');
    rangeToggle.dataset.planRangeToggle='';
    rangeToggle.setAttribute('aria-expanded',String(showRange));
    function field(text,key,value,change) {
      const input = node('input','form-control');
      input.type = 'date';
      input.required = true;
      input.value = value;
      input.dataset.planRange = key;
      input.addEventListener('input',()=>{ change(input.value); });
      return node('label','',text,input);
    }
    const a = field('From','from',from,v=>{from=v;});
    const b = field('Through','to',to,v=>{to=v;});
    const error = span('pv-error');
    error.setAttribute('role','alert');
    const addRange = button('Select range',()=>{
      if (!from || !to || from>to) {
        error.textContent = 'Choose a valid date range.';
        return;
      }
      const match = items.filter(i=>inRange(i.day,from,to));
      if (!match.length) {
        error.textContent = 'No items on these dates.';
        return;
      }
      setSelection(match,true);
    });
    addRange.dataset.planRange='apply';
    const opts = items.filter(i=>selected.has(i.id));
    const edit = button('Edit selected',()=>api.edit(opts.map(i=>i.id)));
    const duplicate = button('Duplicate',()=>api.duplicate(opts.map(i=>i.id)),'btn btn-primary');
    const print = printButton('selected');
    print.disabled = !opts.some(i=>i.status!=='canceled');
    const clear = button('Clear',()=>{selected.clear();paint();},'pv-link');
    const includesClosed = opts.some(i=>!isPending(i));
    const pending=opts.filter(isPending);
    const canceled=opts.filter(i=>i.status==='canceled');
    const restore=canceled.length && button('Restore selected',()=>api.batch('restore',canceled));
    const extra=[];
    if (pending.some(i=>i.day) || pending.length===1)
      extra.push(button(pending.length===1?'Change date':'Change dates',()=>api.dates(pending)));
    if (pending.length) extra.push(button('Move to plan',()=>api.transfer(pending)));
    if (pending.length) extra.push(button('Cancel selected',()=>api.batch('cancel',pending,
      {kept:opts.length-pending.length-canceled.length}),'btn plan-cancel-item'));
    if (restore && pending.length) extra.unshift(restore);
    edit.disabled = !opts.length || includesClosed;
    duplicate.disabled = clear.disabled = !opts.length;
    const outside=view==='calendar' && opts.filter(i=>i.day && !inPeriod(i)).length;
    const count = span('pv-count',opts.length+' selected'+(outside?' · '+outside+' outside dates':''));
    count.setAttribute('role','status');
    return div('pv-bulk panel-box',
      all,rangeToggle,showRange && div('pv-date-range',a,b,addRange),
      div('actions',count,clear,restore && !pending.length?restore:edit,print,duplicate,
        extra.length?more('Selection actions',extra):null),
      error,includesClosed && span('pv-hint','Only pending items can be edited together.'));
  }

  function flags(i) {
    const labels = [];
    if (i.needs_review && isPending(i)) labels.push(span('pv-review','Needs review'));
    if (!todayOnly && i.overdue && isPending(i)) labels.push(span('pv-late','Overdue'));
    if (i.status==='canceled') labels.push(span('pv-closed','Canceled'));
    if (i.status==='completed') labels.push(span('pv-closed','Completed'));
    return labels.length ? span('pv-flags',labels) : null;
  }

  function taskBox(i,label) {
    const check = node('input');
    check.type = 'checkbox';
    check.dataset.planTask = i.id;
    check.checked = i.status === 'completed';
    check.setAttribute('aria-label',(check.checked?'Reopen ':'Complete ')+label);
    check.addEventListener('change',()=>{
      const value = check.checked;
      check.checked = !value; // Wait for a successful save to update the check.
      api.complete(i,value);
    });
    return node('label','pv-check',check);
  }
  function todayAction(i,label) {
    function action(title,run) {
      const name = [title,label,i.time,i.plan_name].filter(Boolean).join(' ');
      const b = button(title,run,'btn btn-default pv-today-action',name);
      b.dataset['plan'+title] = i.id;
      return b;
    }
    if (api.canRecord(i)) return action('Record',()=>api.record(i));
    if (!i.needs_review && !i.group_id) return action(i.planned_id?'Link':'Assign',()=>api.assign(i));
    return action('Review',()=>api.open(i.id));
  }
  function item(i, compact=false) {
    const task = i.kind === 'task';
    const status = isPending(i);
    const selectable = selecting && !todayOnly;
    const operation = todayOnly && i.kind==='feed' ? 'Feed' : i.title;
    const {group,label} = itemLabels(i,operation);
    const entry = div('pv-item pv-'+i.status + (task?' pv-task':''));
    entry.dataset.planItem = i.id;
    if (selectable) entry.classList.toggle('pv-selected',selected.has(i.id));
    else if (task && i.status!=='canceled') entry.append(taskBox(i,label));
    const open = button([],()=>{
      if (!selectable) return api.open(i.id);
      setSelection([i],!selected.has(i.id));
    },'pv-open');
    open.dataset.planOpen = i.id;
    if (selectable) open.setAttribute('aria-pressed',String(selected.has(i.id)));
    const amounts=api.amountText(i);
    open.title = [label,dayText(i.day),i.time,i.plan_name,amounts,i.notes].filter(Boolean).join(' · ');
    const title = span('pv-title',api.icon(i),operation);
    if (compact) {
      if (i.time || group) open.append(span('pv-meta',i.time,group && span('pv-group',group)));
      open.append(title);
    } else {
      const timing = !todayOnly && ((view==='list' && grouping!=='date') || (view==='calendar' && i.day)) ?
        [dayText(i.day),i.time].filter(Boolean).join(' · ') :
        (i.time || (i.day?'Any time':''));
      const content = span('pv-content',title);
      if (amounts) content.append(span('pv-plan-label',amounts));
      const time = span('pv-time',timing);
      if (todayOnly && i.time && i.overdue) {
        time.classList.add('pv-past-time');
        time.prepend(api.icon({kind:'clock'}),span('sr-only','Overdue '));
      }
      open.append(time,span('pv-group',group || 'Unassigned'),content);
      if ((todayOnly || view!=='list' || grouping!=='plan') && i.plan_name) open.append(span('pv-plan-label pv-plan-name',i.plan_name));
      if ((todayOnly || view==='list') && i.notes) open.append(span('pv-notes',i.notes));
    }
    const tags = flags(i);
    if (tags) open.append(tags);
    entry.append(open);
    if (todayOnly && !task) entry.append(todayAction(i,label));
    if (!todayOnly && view==='calendar' && status && !selecting) {
      entry.draggable = true;
      entry.addEventListener('dragstart',e=>{
        if (e.target.closest('.pv-check')) { e.preventDefault(); return; }
        dragged = i;
        e.dataTransfer.effectAllowed = 'move';
        e.dataTransfer.setData('text/plain', i.id);
        entry.classList.add('pv-dragging');
      });
      entry.addEventListener('dragend',()=>{
        entry.classList.remove('pv-dragging');
        finishDrop();
      });
    }
    return entry;
  }

  function finishDrop() {
    dragged = null;
    root.querySelectorAll('.pv-target').forEach(n=>n.classList.remove('pv-target'));
  }
  function dropZone(el, day) {
    el.addEventListener('dragover',e=>{
      if (!dragged || day===dragged.day) return;
      e.preventDefault();
      e.dataTransfer.dropEffect = 'move';
      el.classList.add('pv-target');
    });
    el.addEventListener('dragleave',e=>{
      if (!el.contains(e.relatedTarget)) el.classList.remove('pv-target');
    });
    el.addEventListener('drop',e=>{
      e.preventDefault();
      const source = dragged;
      finishDrop();
      if (source && day!==source.day) api.move(source.id, day);
    });
    return el;
  }

  function calendar() {
    const days = Map.groupBy(items,dayKey);
    const shift = n=>{start=add(start,n);paint();};
    const calendar = div('pv-calendar panel-box');
    calendar.dataset.weeks = weeks;
    const title = node('h2','',range.formatRange(asDate(start),asDate(end())));
    title.setAttribute('aria-live','polite');
    const move = div('pv-pager',
      button('‹',()=>shift(-7),'btn btn-default','Previous week'),
      button('Today',()=>{
        start=weekStart(data.today);
        paint();
        root.querySelector('.pv-day[aria-current=date] .pv-day-head').scrollIntoView({block:'center'});
      }),
      button('›',()=>shift(7),'btn btn-default','Next week'));
    Array.from(move.children).forEach((b,n)=>{ b.dataset.planNav = n; });
    const controls = div('pv-calendar-controls',filterButton(),
      switcher('Calendar span',{2:'2 weeks',4:'4 weeks'},weeks,'planWeeks',w=>{weeks=Number(w);}));
    const result = div('pv-section',div('pv-navigation',move,title,controls),filterPanel());
    for (let j=0;j<7*weeks;j++) {
      const day = add(start,j);
      const entries = days.get(day) || [];
      const box = node('section','pv-day'+(j%7===0 || j%7===6?' pv-weekend':''));
      box.dataset.planDay = day;
      box.setAttribute('aria-label',dayText(day));
      if (day===data.today) box.setAttribute('aria-current','date');
      const date=[span('pv-num',Number(day.slice(8))),span('pv-weekday',weekday(day))];
      const header = selecting ?
        (entries.length ? pick(entries,day,date,'Select '+dayText(day)) : div('',date)) :
        button([...date,span('pv-plus','+')],()=>api.newItem({day,quick:true}),'','Schedule on '+dayText(day));
      header.classList.add('pv-day-head');
      box.append(header,div('pv-slots',entries.map(i=>item(i,true))));
      calendar.append(dropZone(box,day));
    }
    const last = end();
    if (filterCount() && !items.some(i=>inRange(i.day,start,last)))
      result.append(items.length ? div('pv-empty','No matching items on these dates.') : emptyMessage());
    result.append(calendar);
    if (!filterCount() && !items.length) result.append(emptyMessage());
    const other = items.filter(i=>i.day && !inRange(i.day,start,last) &&
      isPending(i) && (i.needs_review || i.overdue));
    if (other.length) {
      const outside = node('details','pv-outside',
        node('summary','', 'Overdue or needs review outside these dates ('+other.length+')'),
        div('pv-list panel-box',other.map(i=>item(i))));
      outside.open = !!root.querySelector('.pv-outside[open]');
      result.append(outside);
    }
    if (days.has(null)) result.append(itemList('Date open',days.get(null)));
    return result;
  }

  function itemList(title,entries,buttons) {
    // Use the exact section, including separate Past and Overdue rows on the same date.
    const heading=selecting && !todayOnly ?
      pick(entries,'section:'+entries[0].id,span('',title)) : title;
    const header = div('pv-list-head',node('h3','',heading),buttons);
    return node('section','pv-block',header,div('pv-list panel-box',entries.map(i=>item(i))));
  }
  function observationStart(entries) {
    const observations=entries.filter(i=>isPending(i) && i.kind==='observe' && api.canRecord(i));
    const groups=Map.groupBy(observations,i=>i.group_id);
    if (groups.size<2) return null;
    const queue=Array.from(groups.values(),items=>items[0]);
    const start=button('Record observations ('+queue.length+')',()=>api.observations(queue),'btn btn-primary');
    start.dataset.planObservations=queue[0].day;
    const labels=queue.map(i=>i.group_label+' '+(i.time || 'Any time'));
    return div('pv-today-start',start,span('',labels.join(' · '),
      observations.length>queue.length?' · Only the first observation per group is included.':''));
  }
  function dateSections(rows) {
    return Array.from(Map.groupBy(rows,dayKey),([day,entries])=>{
      const title = (day===data.today?'Today · ':'')+dayText(day);
      const plus = button([api.icon({kind:'plan'}),'Schedule'],()=>api.newItem({day,quick:true}),'pv-link','Schedule on '+dayText(day));
      const batch = !selecting && day && day<data.today && observationStart(entries);
      return itemList(title,entries,[plus,batch]);
    });
  }
  function byDate() {
    const result = div('pv-section pv-rows',dateSections(items.filter(isPast)));
    const overdue = items.filter(i=>isPending(i) && isEarlier(i));
    if (overdue.length)
      result.append(node('h2','pv-overdue','Overdue'),...dateSections(overdue));
    result.append(...dateSections(items.filter(i=>!isEarlier(i))));
    return result;
  }
  function byPlan() {
    return div('pv-section pv-rows',Array.from(Map.groupBy(items,planKey),([id,entries])=>{
      // Hiding completed rows must not make a plan appear less complete.
      const full = planRows.get(id);
      const active = full.filter(i=>i.status!=='canceled');
      const pending = entries.filter(isPending);
      const remaining=full.filter(isPending);
      const done = active.filter(i=>i.status==='completed').length;
      const progress = active.length ? done+' of '+active.length+' completed' : 'Canceled';
      const title = plans.choices.get(id);
      const tools = div('actions',
        button('+ Add item',()=>api.newItem({plan_id:id,day:data.today}),'pv-link'),
        pending.length>0 && button('Edit',()=>api.edit(pending.map(i=>i.id))),
        more('Plan actions',[
          button(entries.length===full.length?'Duplicate':'Duplicate visible',()=>api.duplicate(entries.map(i=>i.id))),
          printButton('plan',id),
          remaining.length>0 && !selecting && button('Cancel plan',()=>api.batch('cancel',remaining,
            {plan:title,hidden:remaining.length-pending.length,kept:done}),'btn plan-cancel-item')]));
      return itemList([title,span('pv-progress',progress)],entries,tools);
    }));
  }

  function cultureSections(rows) {
    const cultures = Map.groupBy(rows,i=>{
      const planned=i.planned_id || api.startLabel(i)?.planned_id;
      return i.group_id ? 'group:'+i.group_id : planned ? 'planned:'+planned : '';
    });
    const sections = Array.from(cultures,([key,entries])=>({
      key,entries,name:entries[0].group_label || api.startLabel(entries[0])?.display_label || 'Unassigned'
    }));
    const labels = Map.groupBy(sections,s=>s.name.trim().toLowerCase());
    for (const s of sections) {
      if (s.key && labels.get(s.name.trim().toLowerCase()).length>1) s.suffix=s.key.split(':')[1].slice(0,8);
      s.planned=s.key.startsWith('planned:');
    }
    return sections;
  }
  function byCulture() {
    const sections=cultureSections(items);
    sections.sort((a,b)=>Number(!a.key)-Number(!b.key) || a.name.localeCompare(b.name) || a.key.localeCompare(b.key));
    return div('pv-section pv-rows',sections.map(({key,name,suffix,planned,entries})=>{
      const title = [name,suffix && span('pv-progress',suffix),planned && span('pv-planned','Planned')];
      const section = itemList(title,entries);
      section.dataset.planCulture = key || 'unassigned';
      return section;
    }));
  }
  function list() {
    const result = div('pv-section',
      div('pv-grouping',span('','Group by'),switcher('Group by',groups,grouping,'planGrouping',g=>{grouping=g;}),
        filterButton()),filterPanel());
    if (pastCount) {
      const past = button('Past items ('+pastCount+')',()=>{showPast=!showPast;paint();},'pv-link pv-past');
      past.dataset.planPast = '';
      past.setAttribute('aria-expanded',String(showPast));
      result.append(past);
    }
    if (items.length) result.append(({date:byDate,plan:byPlan,culture:byCulture})[grouping]());
    else if (!pastCount) result.append(emptyMessage());
    return result;
  }

  function emptyMessage() {
    return div(view==='calendar'?'pv-empty':'pv-empty panel-box',
      filterCount() ? 'No items match the selected filters and statuses.' :
      allItems.length ? 'All items are hidden. Change the status filters to see them.' :
      view==='calendar' ? 'Choose a day or select Add items to start a plan.' :
      'No plans yet. Select Add items to get started.');
  }
  // Keep the previous Calendar or List filters and selections for the return.
  function todayList() {
    const head=div('toolbar pv-today-head',node('h1','','Today'),
      span('pv-today-date',dayText(data.today)+' · '+todayRows.length+' pending'),
      button('Back to Plans',api.allPlans,'pv-link'));
    const result=div('pv-today',head);
    if (todayRows.length) {
      const batch=observationStart(todayRows);
      if (batch) result.append(batch);
      result.append(div('pv-list panel-box',todayRows.map(i=>item(i))));
    } else result.append(div('pv-empty panel-box','No pending items for today.'));
    if (earlierRows.length) {
      showEarlier ??= !todayRows.length;
      const toggle=button('Earlier ('+earlierRows.length+')',()=>{showEarlier=!showEarlier;paint();},'pv-link pv-past');
      toggle.dataset.planEarlier='';
      toggle.setAttribute('aria-expanded',String(showEarlier));
      const earlier=div('pv-section pv-earlier',toggle);
      if (showEarlier) for (const [day,entries] of Map.groupBy(earlierRows,dayKey))
        earlier.append(itemList(dayText(day),entries,observationStart(entries)));
      result.append(earlier);
    }
    return result;
  }
  function paint() {
    if (!data) return;
    const focused = document.activeElement;
    const key = root.contains(focused) ? Object.keys(focused.dataset).find(k=>k.startsWith('plan')) : null;
    const scroll = Array.from(root.querySelectorAll('.pv-choices'),list=>list.scrollTop);
    filterItems();
    // Keep the applied IDs available even after the filter menu closes.
    root.dataset.planIds = todayOnly ? '' : [...plans.ids].join(' ');
    root.dataset.groupIds = todayOnly ? '' : [...activeGroups.ids].join(' ');
    const fragment = document.createDocumentFragment();
    if (todayOnly) fragment.append(todayList());
    else {
      fragment.append(toolbar());
      if (selecting) fragment.append(selectionBar());
      fragment.append(view==='calendar' ? calendar() : list());
    }
    root.replaceChildren(fragment);
    root.querySelectorAll('.pv-choices').forEach((list,n)=>{list.scrollTop=scroll[n] || 0;});
    if (key) {
      const match = Array.from(root.querySelectorAll('button,input')).find(b=>b.dataset[key]===focused.dataset[key]);
      if (match) match.focus({preventScroll:true});
    }
  }
  // An explicit View may reveal a filtered item. A save alone never navigates.
  function reveal(id) {
    const item=allItems.find(i=>i.id===id);
    if (!item) return;
    if (root.hidden || todayOnly) api.allPlans();
    if (view==='calendar' && item.day && !inRange(item.day,start,end())) start=weekStart(item.day);
    if (view==='list' && isPast(item)) showPast=true;
    if (!isPending(item)) showStatus[item.status]=true;
    if (plans.ids.size && !plans.ids.has(item.plan_id)) plans.ids.clear();
    if (activeGroups.ids.size && !activeGroups.ids.has(item.group_id)) activeGroups.ids.clear();
    if (!matchesFilters(item)) attention.clear();
    paint();
    const target=root.querySelector('[data-plan-open="'+id+'"]');
    target?.focus({preventScroll:true});
    target?.scrollIntoView({block:'center'});
    window.cultrFeedback.mark(target?.closest('.pv-item'),'plan');
  }
  function destination(ids,offerView=true) {
    const unseen=new Set(ids);
    for (const entry of root.querySelectorAll('[data-plan-item]')) {
      const id=entry.dataset.planItem;
      if (!unseen.has(id)) continue;
      const box=entry.getBoundingClientRect();
      if (box.bottom<=0 || box.top>=innerHeight || !box.height) continue;
      window.cultrFeedback.mark(entry,'plan');
      unseen.delete(id);
    }
    if (!offerView || !unseen.size) return;
    const first=allItems.find(i=>unseen.has(i.id));
    if (first) return button(root.hidden?'View plans':'View',()=>reveal(first.id));
  }
  return {
    pendingPlans,destination,cultureSections,
    planLabel:i=>plans.choices.get(i.plan_id) || i.plan_name || 'Unnamed plan',
    clearSelection() {
      selecting=false;
      selected.clear();
      paint();
    },
    showToday(value) {
      if (!value && !todayOnly) return;
      todayOnly=value;
      showEarlier=undefined;
      paint();
    },
    render(snapshot) {
      if (!start || (data && data.today!==snapshot.today && start===weekStart(data.today))) start=weekStart(snapshot.today);
      if (data?.today!==snapshot.today) showEarlier=undefined;
      data = snapshot;
      allItems = data.items.slice().sort(compare);
      // The header and Today share the full pending list, independent of filters.
      todayRows = allItems.filter(i=>isPending(i) && i.day===data.today);
      earlierRows = allItems.filter(i=>isPending(i) && isEarlier(i));
      updateChoices();
      finishDrop();
      paint();
      return {today:todayRows.length,earlier:earlierRows.length};
    }
  };
};
