// Compare keeps transient UI state in this tab. Only display and match settings
// are shared between visits. All labels and notes come through textContent.
$(function () {
  const page = document.getElementById('compare_page');
  const work = document.getElementById('cm-work');
  const defaults = () => ({
    checked: Object.fromEntries(matchFields.map(k => [k, true])),
    passage: 5, initial: 50, axis: 'elapsed', treat: true, feed: true, sort: 'match'
  });
  const fields = {
    passage:'Passage', vessel:'Vessel', medium:'Medium', treatment:'Treatment',
    initial:'Initial quantity', start_type:'Start type'
  };
  const matchFields = Object.keys(fields);
  const sorts = {match:'Closest match', newest:'Newest start', oldest:'Oldest start',
    observations:'Most observations', name:'Group name'};
  const store = 'cultr.compare.v1';
  function load() {
    const s = defaults();
    try {
      const saved = JSON.parse(localStorage.getItem(store));
      if (!saved) return s;
      for (const k of matchFields) {
        if (typeof saved.checked?.[k]==='boolean') s.checked[k]=saved.checked[k];
      }
      for (const k of ['passage','initial']) {
        if (Number.isFinite(saved[k]) && saved[k]>=0) s[k] = saved[k];
      }
      for (const k of ['treat','feed']) if (typeof saved[k]==='boolean') s[k] = saved[k];
      if (Object.hasOwn(sorts,saved.sort)) s.sort = saved.sort;
      if (saved.axis==='calendar') s.axis = saved.axis;
    } catch { /* The current tab remains usable without local storage. */ }
    return s;
  }
  let settings = load();
  function save() {
    try { localStorage.setItem(store, JSON.stringify(settings)); } catch { /* Session only. */ }
  }
  const sessions = new Map();
  let session, ref, groups, events, zone, pinned, panel;
  document.getElementById('compare_export').addEventListener('click',()=>{
    if (ref) window.cultrExport([ref.id,...session.selected.keys()]);
  });
  const el = (tag, cls, text) => {
    const n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text!=null) n.textContent = text;
    return n;
  };
  function button(label, fn, cls='cm-btn') {
    const b = el('button',cls,label);
    b.type='button';
    b.addEventListener('click',fn);
    return b;
  }
  function input(type,label) {
    const n=el('input');
    n.type=type;
    n.setAttribute('aria-label',label);
    return n;
  }
  function select(label,choices,fn) {
    const n=el('select','cm-control');
    n.setAttribute('aria-label',label);
    Object.entries(choices).forEach(([value,name])=>n.add(new Option(name,value)));
    n.addEventListener('change',()=>fn(n.value));
    return n;
  }
  function labeled(name,control) {
    const label=el('label','cm-label',name);
    label.append(control);
    return label;
  }
  function toggle(key,name) {
    const check=input('checkbox',name);
    check.addEventListener('change',()=>{
      settings[key]=check.checked;
      save();
      renderChart();
    });
    const label=el('label','cm-check');
    label.append(check,name);
    return label;
  }
  const plot=el('section','panel-box cm-plot');
  const plotTools=el('div','cm-plot-tools');
  const metric=el('div','cm-metric');
  metric.setAttribute('role','group');
  metric.setAttribute('aria-label','Chart metric');
  const metrics={confluence_pct:'Confluence',density:'Cell density',live_cells_ml:'Live cells/mL',total_live_cells:'Total live cells'};
  const defaultMetric=()=>ref.culture_mode==='suspension'?'live_cells_ml':'confluence_pct';
  function setMetric(value) {
    session.metric=value;
    countReadings();
    renderChart();
    renderTable(false);
  }
  function hasReading(id) {
    const e=events.get(id);
    const field=session.metric==='density'?'confluence_pct':session.metric;
    return e?.kind==='observe' && Number.isFinite(e[field]);
  }
  function countReadings() {
    for (const g of groups.values()) g.observations=g.event_ids.filter(hasReading).length;
  }
  function setupMetrics() {
    const available=new Set(ref.culture_mode==='suspension' ?
      ['live_cells_ml','total_live_cells'] : ['confluence_pct','density']);
    // Earlier readings keep their own units after a mode correction.
    for (const id of ref.event_ids) {
      const e=events.get(id);
      if (e?.live_cells_ml!=null) { available.add('live_cells_ml'); available.add('total_live_cells'); }
      if (e?.confluence_pct!=null) available.add('confluence_pct');
    }
    if (!available.has(session.metric) || session.mode!==ref.culture_mode) session.metric=defaultMetric();
    session.mode=ref.culture_mode;
    metric.replaceChildren(...Array.from(available,k=>{
      const b=button(metrics[k],()=>setMetric(k));
      b.dataset.metric=k;
      return b;
    }));
    countReadings();
  }
  const axis=el('div','cm-axis');
  axis.setAttribute('role','group');
  axis.setAttribute('aria-label','Time axis');
  const setAxis=value=>{settings.axis=value;save();renderChart();};
  const elapsed=button('Elapsed days',()=>setAxis('elapsed'));
  const calendar=button('Calendar',()=>setAxis('calendar'));
  axis.append(elapsed,calendar);
  function setOpacity(value) {
    session.opacity=value;
    opacity.value=value;
    plot.style.setProperty('--line-opacity',value);
  }
  const opacity=select('Line opacity',{1:'100%',0.75:'75%',0.5:'50%',0.25:'25%'},setOpacity);
  const opacityLabel=el('label','cm-opacity','Opacity');
  opacityLabel.append(opacity);
  const treats=toggle('treat','Treat'), feeds=toggle('feed','Feed');
  const markers=el('div','cm-markers');
  markers.append(treats,feeds);
  const expand=button('',()=>{session.expanded=!session.expanded;layout();},'cm-btn cm-expand');
  const key=el('div','cm-key');
  const plotActions=el('div','cm-plot-actions');
  plotActions.append(key,expand);
  plotTools.append(metric,axis,opacityLabel,markers,plotActions);
  const chartHost=el('div','cm-chart');
  const legend=el('div','cm-legend');
  const message=el('div','cm-message');
  message.setAttribute('role','status');
  plot.append(plotTools,chartHost,message,legend);
  const candidates=el('section','panel-box cm-candidates');
  candidates.setAttribute('aria-label','Comparison candidates');
  work.append(plot,candidates);
  const chart=window.cultrCompareChart(chartHost);

  const tools=el('div','cm-tools');
  const collapse=button('',()=>{session.collapsed=!session.collapsed; layout();},'cm-collapse');
  const total=el('span','cm-total');
  total.setAttribute('aria-live','polite');
  const search=input('search','Search comparison candidates');
  search.className='cm-control cm-search';
  search.placeholder='Search candidates';
  search.addEventListener('input',()=>{session.search=search.value; renderTable();});
  const filters=button('Filters',()=>showPanel('filters'));
  const matchOptions=button('Match fields',()=>showPanel('match'));
  const sort=select('Sort candidates',sorts,value=>{settings.sort=value;save();renderTable();});
  const options=el('div','cm-tools-right');
  options.append(search,filters,matchOptions,sort);
  tools.append(collapse,total,options);
  const settingsPanel=el('div','cm-settings');
  const tableScroll=el('div','cm-scroll');
  tableScroll.tabIndex=0;
  tableScroll.setAttribute('role','region');
  tableScroll.setAttribute('aria-label','Scrollable group comparison');
  const table=el('table','cm-table');
  table.setAttribute('aria-label','Candidate matches');
  const header=table.createTHead().insertRow();
  for (const name of ['Group','Match','Started','Passage','Vessel','Medium','Treatment','Initial quantity','Obs.']) {
    const th=el('th','',name);
    th.scope='col';
    if (name==='Obs.') th.title='Observation count';
    header.append(th);
  }
  const body=table.createTBody();
  // Keep the baseline in view, unless a long row would obscure the candidates.
  const pinReference=new ResizeObserver(()=>{
    if (!tableScroll.clientHeight || !body.rows.length) return;
    const heading=table.tHead.offsetHeight;
    const baseline=body.rows[0].offsetHeight;
    const fits=heading+baseline<=tableScroll.clientHeight-90;
    table.style.setProperty('--heading-height',heading+'px');
    table.classList.toggle('cm-fixed-reference',fits);
    tableScroll.style.scrollPaddingTop=(heading+(fits?baseline:0))+'px';
  });
  pinReference.observe(tableScroll);
  pinReference.observe(table.tHead);
  const empty=el('div','cm-empty');
  tableScroll.append(table,empty);
  const hint=el('div','cm-hint');
  hint.append(el('span','cm-different-key','Different from reference'),
    button('Reset to defaults',()=>{
      session.metric=defaultMetric();
      countReadings();
      setOpacity('1');
      settings=defaults(); save(); renderChart(); renderTable(); renderPanel();
    },'group-link'));
  candidates.append(tools,settingsPanel,tableScroll,hint);

  function layout() {
    page.classList.toggle('cm-expanded',session.expanded);
    expand.title=expand.textContent=session.expanded?'Restore chart':'Expand chart';
    expand.setAttribute('aria-label',expand.title);
    expand.setAttribute('aria-pressed',String(session.expanded));
    candidates.hidden=session.expanded;
    collapse.textContent='Comparison candidates';
    collapse.setAttribute('aria-expanded',String(!session.collapsed));
    options.hidden=tableScroll.hidden=hint.hidden=session.collapsed;
    if (session.collapsed) panel=null;
    renderPanel();
  }
  document.addEventListener('keydown',e=>{
    if (e.key!=='Escape' || !ref || !page.getClientRects().length || document.querySelector('#shiny-modal')) return;
    if (panel) showPanel(panel);
    else if (session.expanded) {session.expanded=false;layout();expand.focus();}
  });

  function showPanel(name) {
    panel=panel===name ? null : name;
    renderPanel();
  }
  function renderPanel() {
    settingsPanel.replaceChildren();
    settingsPanel.hidden=!panel;
    filters.setAttribute('aria-expanded',String(panel==='filters'));
    matchOptions.setAttribute('aria-expanded',String(panel==='match'));
    if (!panel) return;
    if (panel==='filters') {
      const addFilter=(k,name,choices)=>{
        const pick=select(name,{all:'All',...choices},value=>{
          if (value==='all') delete session.filters[k];
          else session.filters[k]=value;
          renderTable();
        });
        pick.value=session.filters[k] ?? 'all';
        settingsPanel.append(labeled(name,pick));
      };
      addFilter('status','Status',{active:'Active',ended:'Ended'});
      addFilter('observations','Observations',{any:'Has observations',none:'No observations'});
      for (const [k,name] of Object.entries(fields)) {
        addFilter(k,name,{same:'Match',different:'Different',unknown:'Unknown',
          ...(k==='initial'?{incompatible:'Not comparable'}:{})});
      }
      settingsPanel.append(button('Clear filters',()=>{
        session.search=search.value='';
        session.filters={};
        renderTable();renderPanel();
      },'group-link'));
    } else {
      const checks=el('div','cm-match-fields');
      checks.setAttribute('role','group');
      checks.setAttribute('aria-label','Match fields');
      for (const k of matchFields) {
        const check=input('checkbox',fields[k]);
        check.checked=settings.checked[k];
        check.addEventListener('change',()=>{
          settings.checked[k]=check.checked;
          save();renderTable();
        });
        const label=el('label','cm-check');
        label.append(check,fields[k]);
        checks.append(label);
      }
      settingsPanel.append(checks);
      for (const k of ['passage','initial']) {
        const name=k==='passage'?'Passage ±':'Initial quantity ± (%)';
        const tolerance=input('number',name);
        tolerance.min='0';
        tolerance.step=k==='passage'?'1':'any';
        tolerance.className='cm-control';
        tolerance.value=settings[k];
        tolerance.addEventListener('change',()=>{
          if (tolerance.value==='' || !tolerance.validity.valid) {
            tolerance.value=settings[k];return;
          }
          settings[k]=tolerance.valueAsNumber;
          save();renderTable();
        });
        settingsPanel.append(labeled(name,tolerance));
      }
      settingsPanel.append(button('Reset match settings',()=>{
        const {checked,passage,initial}=defaults();
        Object.assign(settings,{checked,passage,initial});
        save();renderTable();renderPanel();
      },'group-link'));
    }
  }

  function initial(g) {
    return g.initial==null ? null : window.cultrCounts.format(g.initial)+' / '+g.unit;
  }
  function present(g,k) {
    if (k==='initial') return initial(g);
    if (k==='passage' && g.passage!=null) return 'P'+g.passage;
    return g[k];
  }
  const collator=new Intl.Collator('en',{numeric:true,sensitivity:'base'});
  function compareRows(a,b,order=settings.sort) {
    const byDate=(dir=1)=>!a.start_label || !b.start_label?
      Number(!a.start_label)-Number(!b.start_label):dir*a.start_label.localeCompare(b.start_label);
    const byName=()=>collator.compare(a.display,b.display);
    switch (order) {
      case 'newest': return byDate(-1) || byName();
      case 'oldest': return byDate() || byName();
      case 'name': return byName();
      case 'observations': return b.observations-a.observations || byName();
      default: return b.match.earned-a.match.earned || byDate(-1) || byName();
    }
  }
  function matches(g,needle) {
    if (needle && ![g.display,g.start_label,g.status,...Object.keys(fields).map(k=>present(g,k))]
      .some(v=>v!=null && String(v).toLowerCase().includes(needle))) return false;
    return Object.entries(session.filters).every(([key,value])=>{
      if (key==='status') return g.status===value;
      if (key==='observations') return value==='any'?g.observations>0:g.observations===0;
      if (value==='unknown') return g[key]==null;
      return g.match.fields[key]===value;
    });
  }

  function rowFor(g) {
    const tr=el('tr');
    tr.dataset.group=g.id;
    const label=el('label','cm-row-label');
    const meta=el('span','cm-name');
    meta.append(el('strong','',g.display),el('small','cm-status '+g.status,
      g.status==='active'?'Active':'Ended'));
    const left=el('th');
    left.scope='row';
    if (g.reference) {
      tr.className='cm-reference';
      const mark=el('span','cm-ref-mark','◆');
      mark.setAttribute('aria-hidden','true');
      label.append(mark);
    } else {
      const check=input('checkbox','Compare '+g.display);
      check.checked=session.selected.has(g.id);
      check.addEventListener('change',()=>choose(g,check.checked));
      label.append(check);
    }
    label.append(meta);
    const group=el('div','cm-group');
    group.append(label);
    if (!g.reference) {
      const reuse=button('',()=>Shiny.setInputValue('compare_reuse',g.id,{priority:'event'}),'cm-reuse');
      reuse.title='Reuse in Plans · '+g.display;
      reuse.setAttribute('aria-label',reuse.title);
      reuse.dataset.reuseGroup=g.id;
      reuse.append(window.cultrPlanIcon({kind:'plan'}));
      group.append(reuse);
    }
    left.append(group);
    tr.append(left);
    const rating=tr.insertCell();
    if (g.reference) rating.append(el('strong','cm-ref','Reference'));
    else {
      const {score,earned,possible}=g.match;
      const meter=el('span','cm-rating',score==null?'—':score+'%');
      meter.title=earned+' of '+possible+' eligible fields match';
      if (score!=null) meter.style.setProperty('--match',score+'%');
      rating.append(meter);
    }
    function mark(node,k) {
      if (g.reference) return;
      const state=g.match.fields[k];
      if (state==='different'||state==='incompatible') node.classList.add('cm-diff');
      const names={same:'Match',different:'Different',unknown:'Unknown',unrated:'Reference unknown',incompatible:'Not comparable'};
      node.title=fields[k]+' · '+names[state]+' · Reference: '+(present(ref,k)??'Unknown');
      if (state==='incompatible') node.append(el('small','cm-incompatible','Not comparable'));
    }
    const date=tr.insertCell();
    date.className='cm-start';
    date.textContent=g.start_label?.slice(0,10) || 'Unknown';
    if (g.start_label) date.title=g.start_label;
    const origin=el('small','',g.start_type || 'Unknown');
    mark(origin,'start_type');
    date.append(origin);
    for (const k of ['passage','vessel','medium','treatment','initial']) {
      const cell=tr.insertCell();
      const value=present(g,k);
      cell.textContent=value??'Unknown';
      if (value==null) cell.className='cm-unknown';
      if (k==='initial' && value!=null) cell.append(el('small','',g.basis_label));
      mark(cell,k);
    }
    const readings=tr.insertCell();
    if (session.metric==='density') {
      const seed=g.density.some(p=>p.kind==='seeding');
      const end=g.density.some(p=>p.kind==='passage');
      readings.textContent=seed && end?'Both':seed?'Seeding':end?'Passage':'—';
    } else readings.textContent=g.observations;
    return tr;
  }
  function matchingGroups() {
    const needle=session.search.trim().toLowerCase();
    const results=[];
    for (const g of groups.values()) {
      if (g.reference) continue;
      g.match=window.cultrCompareMatch(ref,g,settings);
      if (matches(g,needle)) results.push(g);
    }
    return results;
  }
  function renderTable(reset=true,results=matchingGroups()) {
    header.lastElementChild.textContent=session.metric==='density'?'Density':'Obs.';
    header.lastElementChild.title=session.metric==='density'?'Available density points':'Observations with '+metrics[session.metric];
    results.sort(compareRows);
    sort.value=settings.sort;
    const count=Object.keys(session.filters).length;
    filters.textContent='Filters'+(count?' ('+count+')':'');
    filters.classList.toggle('cm-filtered',!!count);
    search.classList.toggle('cm-filtered',!!session.search.trim());
    total.textContent=results.length===groups.size-1?String(results.length):results.length+' of '+(groups.size-1);
    if (body.rows.length) pinReference.unobserve(body.rows[0]);
    body.replaceChildren(rowFor(ref),...results.map(rowFor));
    pinReference.observe(body.rows[0]);
    empty.hidden=results.length>0;
    if (!results.length) {
      empty.textContent=groups.size===1?'No other groups for this cell line and clone.':'No candidates match the current filters.';
      if (groups.size>1) empty.append(button('Clear filters',()=>{
        session.search=search.value=''; session.filters={};
        renderPanel(); renderTable();
      },'group-link'));
    }
    if (reset) tableScroll.scrollTop=0;
    paintRows();
  }
  // Only replace the chart and legend on selection. Keep table scroll and focus.
  body.addEventListener('click',e=>{
    if (e.target.closest('button,label,input')) return;
    e.target.closest('tr')?.querySelector('input')?.click();
  });
  function paintRows() {
    for (const tr of body.rows) {
      const g=groups.get(tr.dataset.group);
      const selected=session.selected.has(g.id);
      tr.classList.toggle('cm-chosen',selected);
      const check=tr.querySelector('input');
      if (check) check.checked=selected;
      if (selected || g.reference) tr.style.setProperty('--series',g.color);
    }
  }
  // Keep the SVG, legend and candidate rows in sync when the theme changes.
  const palette=['teal','blue','orange','purple','pink','cyan','gold','green'].map(name=>'var(--series-'+name+')');
  function choose(g,checked) {
    if (checked) {
      const used=new Set(session.selected.values());
      const color=palette.slice(1).find(c=>!used.has(c)) ||
        'hsl('+((++session.next*137.508)%360)+' 60% var(--series-lightness))';
      session.selected.set(g.id,color);
    } else {
      session.selected.delete(g.id);
      if (pinned===g.id) pinned=null;
    }
    renderChart();paintRows();
  }

  const hasStart=g=>!!(g.started_at||g.started_on);
  const hasSeed=g=>session.metric==='live_cells_ml' && !!g.suspension_seed;
  const hasPoints=g=>session.metric==='density' ? g.density.length>0 : g.observations>0 || hasSeed(g);
  // A Split can share every reading with an earlier group. Only suggest
  // candidates that add a visible point, using the closest match ordering
  // even when the operator prefers a different table sort.
  function selectRecentMatches(results) {
    const seen=new Set(ref.event_ids);
    for (const g of results.sort((a,b)=>compareRows(a,b,'match'))) {
      if (settings.axis==='elapsed' && hasStart(ref) && !hasStart(g)) continue;
      if (!g.event_ids.some(id=>!seen.has(id) && hasReading(id))) continue;
      session.selected.set(g.id,palette[session.selected.size+1]);
      for (const id of g.event_ids) seen.add(id);
      if (session.selected.size===3) break;
    }
  }
  function emphasize(id) {
    // Keep visible curves readable when the pinned group needs Calendar.
    const visible=!id || ((!hasStart(ref) || settings.axis==='calendar' || hasStart(groups.get(id))) &&
      hasPoints(groups.get(id)));
    chart.highlight(visible?id:null);
    for (const item of legend.querySelectorAll('[data-series]')) {
      item.classList.toggle('cm-dim',!!id && item.dataset.series!==id);
      item.querySelector('button').setAttribute('aria-pressed',String(pinned===item.dataset.series));
    }
  }
  function legendEntry(g) {
    const item=el('span','cm-chip');
    item.dataset.series=g.id;
    item.style.setProperty('--series',g.color);
    const pin=button(g.display,()=>{
      pinned=pinned===g.id?null:g.id;
      emphasize(pinned);
    },'cm-pin');
    const count=session.metric==='density'?g.density.length:g.observations;
    pin.title=(g.reference?'Reference · ':'')+g.display+' · '+count+
      (session.metric==='density'?' density point':' observation')+(count===1?'':'s')+
      (hasSeed(g)?' + seeding density':'')+' · Click to pin or release';
    pin.setAttribute('aria-label','Highlight '+g.display);
    if (g.reference) item.classList.add('cm-primary');
    pin.addEventListener('pointerenter',e=>{if(e.pointerType!=='touch') emphasize(g.id);});
    pin.addEventListener('pointerleave',()=>emphasize(pinned));
    pin.addEventListener('focus',()=>{if(pin.matches(':focus-visible')) emphasize(g.id);});
    pin.addEventListener('blur',()=>emphasize(pinned));
    item.append(pin);
    if (!g.reference) {
      const remove=button('×',()=>choose(g,false),'cm-remove');
      remove.setAttribute('aria-label','Remove '+g.display);
      item.append(remove);
    }
    return item;
  }
  function renderChart() {
    const series=[ref];
    ref.color=palette[0];
    for (const [id,color] of session.selected) {
      const group=groups.get(id);
      group.color=color;
      series.push(group);
    }
    const axis=hasStart(ref)?settings.axis:'calendar';
    const density=session.metric==='density';
    plot.setAttribute('aria-label',session.metric==='confluence_pct'?'Observed confluence':metrics[session.metric]);
    for (const b of metric.children) b.setAttribute('aria-pressed',String(session.metric===b.dataset.metric));
    elapsed.disabled=!hasStart(ref);
    elapsed.setAttribute('aria-pressed',String(axis==='elapsed'));
    calendar.setAttribute('aria-pressed',String(axis==='calendar'));
    treats.querySelector('input').checked=settings.treat;
    feeds.querySelector('input').checked=settings.feed;
    const included=axis==='calendar'?series:series.filter(hasStart);
    if (density) key.replaceChildren(el('span','cm-seed','Seeding'),el('span','cm-passage','Passage'));
    else {
      const seeded=included.some(hasSeed);
      const estimates=seeded && included.some(g=>g.event_ids.some(id=>hasReading(id) && events.get(id).value_basis!=='measured'));
      key.replaceChildren(el('span','cm-measured','Measured'),
        el('span','cm-estimate',seeded?(estimates?'Seeding / estimate':'Seeding density'):'Estimate'));
    }
    const hidden=axis==='calendar'?[]:series.filter(g=>!hasStart(g));
    message.replaceChildren();
    if (!hasStart(ref)) message.textContent='Calendar view · The reference has no recorded start.';
    else if (hidden.length) {
      message.textContent='Start unknown · '+hidden.map(g=>g.display).join(', ')+'.';
      message.append(button('Show on calendar',()=>setAxis('calendar'),'group-link'));
    }
    const missing=included.filter(g=>!hasPoints(g));
    if (missing.length && missing.length<included.length) {
      const reason=density?'No density data':'No matching observations';
      message.append(el('div','',reason+' · '+missing.map(g=>g.display).join(', ')));
    }
    message.hidden=!message.childNodes.length;
    const offset=legend.scrollLeft;
    legend.replaceChildren(...series.map(legendEntry));
    if (session.selected.size) legend.append(button('Clear all',()=>{
      session.selected.clear();pinned=null;renderChart();paintRows();
    },'group-link'));
    legend.scrollLeft=offset;
    chart.update({series:included,events,axis,zone,metric:session.metric,treat:settings.treat,feed:settings.feed,
      onOpen:id=>Shiny.setInputValue('compare_record',id,{priority:'event'})});
    emphasize(pinned);
  }

  document.addEventListener('cultr-count-format',()=>{
    if (!ref) return;
    renderTable(false);
    if (session.metric!=='confluence_pct') renderChart();
  });
  Shiny.addCustomMessageHandler('cultr-compare',snapshot=>{
    const changed=ref?.id!==snapshot.reference;
    zone=snapshot.zone;
    groups=new Map(snapshot.groups.map(g=>[g.id,g]));
    events=new Map(snapshot.events.map(e=>[e.id,e]));
    ref=groups.get(snapshot.reference);
    const names=new Set(), duplicate=new Set();
    for (const g of groups.values()) {
      if (names.has(g.label)) duplicate.add(g.label);
      names.add(g.label);
    }
    for (const g of groups.values()) {
      g.reference=g.id===ref.id;
      g.display=g.label+(duplicate.has(g.label)?' · '+g.id.slice(0,8):'');
    }
    for (const e of events.values()) e.group_label=groups.get(e.group_id)?.display || e.group_label;
    const firstVisit=!sessions.has(ref.id);
    if (firstVisit) sessions.set(ref.id,{
      selected:new Map(),opacity:'1',next:0,search:'',filters:{},expanded:false,collapsed:false
    });
    session=sessions.get(ref.id);
    setupMetrics();
    setOpacity(session.opacity);
    for (const id of session.selected.keys()) if (!groups.has(id)) session.selected.delete(id);
    if (changed || !groups.has(pinned)) pinned=null;
    if (changed) panel=null;
    document.getElementById('cm-name').textContent=ref.display;
    document.getElementById('cm-identity').textContent=[
      [ref.cell_line,ref.clone].filter(Boolean).join(' / '),
      'P'+(ref.passage??'?'),ref.status==='ended'?ref.vessel:ref.quantity+' × '+ref.vessel,
      ref.status==='ended'?'Ended':null
    ].filter(Boolean).join(' · ');
    search.value=session.search;
    layout();
    const results=matchingGroups();
    if (firstVisit) selectRecentMatches(results);
    renderChart();
    renderTable(changed,results);
  });
});
