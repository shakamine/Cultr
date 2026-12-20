// A reading can belong to several histories, and one passage can supply
// several readings. Keep the original event ID separate from the point key.
window.cultrCompareChart = function(host) {
  const day = 86400000;
  const svgNS = 'http://www.w3.org/2000/svg';
  const names = {feed:'Medium change',treat:'Treat',split_group:'Split',seeding:'Seeding',passage:'Passage'};
  const pointKey = e => e.key ?? e.id;
  const count = n => n===0?'0':window.cultrCounts.format(n);
  const reading = e => e[settings.metric];
  const paths = {
    feed:'M12 2s-7 8-7 13a7 7 0 1 0 14 0c0-5-7-13-7-13ZM9 14c0 2 1 3 3 4',
    treat:'M4 13.5 13.5 4a4.6 4.6 0 1 1 6.5 6.5L10.5 20A4.6 4.6 0 1 1 4 13.5ZM8.75 8.75l6.5 6.5',
    split_group:'M12 3v8M5 17v-6h14v6M9 3h6v4H9zM2 17h6v4H2zM16 17h6v4h-6z'
  };
  const dateNumber = label => Date.parse(label.slice(0,10))/day;
  const clamp = (n,max) => Math.max(0,Math.min(n,max));
  let settings, emphasized, width, height, frame;
  let layers = [], popup, opener;
  host.classList.add('cp-plot');
  function svg(parent,tag,attrs={},text) {
    const el = document.createElementNS(svgNS,tag);
    for (const [key,value] of Object.entries(attrs)) el.setAttribute(key,value);
    if (text!=null) el.textContent=text;
    parent.append(el);
    return el;
  }
  function text(parent,tag,value) {
    const el = document.createElement(tag);
    el.textContent=value;
    parent.append(el);
    return el;
  }
  function collect() {
    const {series,events,axis,feed,treat} = settings;
    const density=settings.metric==='density';
    const marks=new Map(), segments=new Map();
    for (const group of series) {
      if (axis==='elapsed' && !group.start_label) continue;
      let previous;
      const records=group.event_ids.map(id=>events.get(id));
      if (settings.metric==='live_cells_ml' && group.suspension_seed) records.unshift(group.suspension_seed);
      if (density) records.push(...group.density);
      for (const e of records) {
        if (!e || (e.kind==='observe' && !Number.isFinite(reading(e))) ||
            (e.kind==='feed' && !feed) || (e.kind==='treat' && !treat)) continue;
        const id=pointKey(e);
        let mark=marks.get(id);
        if (!mark) {
          // Only exact pairs support elapsed hours. For date-only records
          // compare local calendar dates, independent of the browser's zone.
          const dated=e.occurred_at.length===10;
          const elapsed=axis==='elapsed';
          const wholeDay=elapsed && (dated || !group.started_at);
          const position=elapsed ? wholeDay
            ? dateNumber(e.time_label)-dateNumber(group.start_label)
            : (Date.parse(e.occurred_at)-Date.parse(group.started_at))/day
            : Date.parse(e.sort_at || e.occurred_at)/day;
          if (!Number.isFinite(position)) continue;
          mark={e,position,elapsed:elapsed?position:null,groups:[],dated,wholeDay,reading:Number.isFinite(reading(e))};
          marks.set(id,mark);
        }
        mark.groups.push(group);
        if (!mark.reading) continue;
        if (previous) {
          const key=pointKey(previous.e)+'-'+id;
          if (!segments.has(key)) segments.set(key,{from:previous,to:mark,groups:[]});
          segments.get(key).groups.push(group);
        }
        // Density starts with one optional seed. Separate partial passages
        // describe different vessels, so each connects only to that seed.
        if (!density || e.kind==='seeding') previous=mark;
      }
    }
    // Keep date-only points in order with timed events on both charts.
    // Adjust only the position, leaving elapsed labels at calendar precision.
    if (axis==='elapsed' && [...marks.values()].some(p=>p.wholeDay)) {
      const key=p=>p.e.sort_at || p.e.occurred_at;
      const ordered=[...marks.values()].sort((a,b)=>key(a).localeCompare(key(b)));
      const previous=new Map();
      for (const p of ordered) {
        for (const g of p.groups) {
          if (p.wholeDay) p.position=Math.max(previous.get(g.id)??0,p.position);
          previous.set(g.id,p.position);
        }
      }
      const next=new Map();
      for (const p of ordered.reverse()) {
        for (const g of p.groups) {
          if (p.wholeDay) p.position=Math.min(next.get(g.id)??Infinity,p.position);
          next.set(g.id,p.position);
        }
      }
    }
    return {marks:[...marks.values()],segments:[...segments.values()]};
  }

  function scale(marks,span) {
    const calendar=settings.axis==='calendar';
    let first=calendar ? Infinity : 0, last=-Infinity;
    for (const p of marks) {
      first=Math.min(first,p.position);
      last=Math.max(last,p.position);
    }
    if (last===first) {
      if (calendar) first--;
      last++;
    }
    const length=last-first;
    const slots=Math.max(2,Math.min(10,Math.floor(span/(calendar ? 88 : 64))));
    const required=length/slots;
    const power=10**Math.floor(Math.log10(required));
    let step=[1,2,2.5,5,10].map(x=>x*power).find(n=>n>=required);
    let label=n=>String(+n.toPrecision(6)), origin=0, align=n=>n;
    if (calendar) {
      const timeZone=settings.zone;
      const format=options=>new Intl.DateTimeFormat('en-US',{timeZone,...options});
      const years=format({year:'numeric'});
      const crossYear=years.format(first*day)!==years.format(last*day);
      const dates=format({month:'short',day:'numeric',year:crossYear?'numeric':undefined});
      const clock=format({hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
      const minimum=length>=2 || marks.every(p=>p.dated) ? 1 : 1/1440;
      step=[1/1440,5/1440,15/1440,1/24,2/24,4/24,8/24,12/24,1,2,3,5,7,14,28,60,90,180,365]
        .find(n=>n>=Math.max(required,minimum)) || Math.ceil(required/365)*365;
      // Align ticks to lab time rather than the local time of this browser.
      const minutes=n=>{
        const [hh,mm]=clock.format(Math.round(n*day)).split(':').map(Number);
        return hh*60+mm;
      };
      origin=(Math.floor(Math.round(first*day)/60000)-minutes(first))/1440;
      // A step of 24 hours can land on 23:00 or 01:00 across daylight saving.
      // Move each day tick to local midnight without changing the event scale.
      if (step>=1) align=n=>{
        const m=minutes(n);
        return n+(m>720 ? 1440-m : -m)/1440;
      };
      label=n=>{
        const t=Math.round(n*day);
        return step>=1 ? dates.format(t) : dates.format(t)+' · '+clock.format(t);
      };
    } else if (marks.every(p=>p.wholeDay)) {
      step=Math.ceil(step);
    }
    const tick0=origin+Math.ceil((first-origin)/step-1e-7)*step;
    const ticks=[];
    for (let n=tick0; n<=last+step+1e-8; n+=step) {
      const value=align(n);
      if (value<first-1e-8 || value>last+1e-8) continue;
      const s=label(value);
      if (!ticks.length || ticks[ticks.length-1].label!==s) ticks.push({value,label:s});
    }
    if (ticks.length<2) {
      ticks.length=0;
      ticks.push({value:first,label:label(first)},{value:last,label:label(last)});
    }
    return {ticks,ratio:n=>(n-first)/length};
  }

  function describe(p) {
    const {e,groups}=p;
    const time=[e.time_label,p.dated?'Date only':null];
    if (p.elapsed!=null) time.push('Day '+(+p.elapsed.toFixed(3)));
    const shared=groups.length>1 ? 'Shared by '+groups.map(g=>g.display).join(', ') : null;
    if (e.kind==='seeding' || e.kind==='passage') {
      const group=groups[0];
      const label=group.display+(group.passage!=null?' · P'+group.passage:'');
      const origin=e.kind==='seeding' && e.group_label!==group.label?'Seeded as '+e.group_label:null;
      if (e.live_cells_ml!=null) {
        return [label+' · Seeding density · '+count(e.live_cells_ml)+' live cells/mL',
          time.filter(Boolean).join(' · '),e.basis_label,origin,shared].filter(Boolean);
      }
      const phase=e.event_kind==='thaw'?'Seeding · '+e.basis_label:
        e.basis==='target'?'Seeding target':names[e.kind];
      const cells=e.estimated_cells!=null?count(e.estimated_cells)+' estimated cells':count(e.live_cells)+' live cells';
      return [label+' · '+phase+' · '+count(e.density)+' cells/cm²',time.filter(Boolean).join(' · '),
        cells+' · '+e.quantity+' × '+e.area_cm2+' cm²',origin,shared].filter(Boolean);
    }
    const owner=groups.find(g=>g.id===e.group_id)?.display || e.group_label || groups[0].display;
    const total=settings.metric==='total_live_cells';
    const amount=()=>e.live_cells_ml==null ? e.confluence_pct+'%' :
      total ? count(e.total_live_cells)+' live cells' : count(e.live_cells_ml)+' live cells/mL';
    const value=p.reading ? amount()+' · '+(e.value_basis==='measured'?'Measured':'Estimate') : names[e.kind];
    const volume=e.volume_per_vessel_ml==null?null:
      [total?count(e.live_cells_ml)+' live cells/mL':null,e.target_quantity+' × '+e.volume_per_vessel_ml+' mL'].filter(Boolean).join(' · ');
    const scope=e.scope?.replaceAll('_',' ');
    const sampled=e.sampled_quantity!=null ? e.sampled_quantity+(e.target_quantity?' of '+e.target_quantity:'')+' sampled' : null;
    const detail=p.reading ? [scope,sampled].filter(Boolean).join(' · ')
      : e.kind==='feed' ? e.medium : e.treatment;
    return [owner+' · '+value,time.filter(Boolean).join(' · '),volume,detail,shared,e.note].filter(Boolean);
  }
  function closePopup(restore=false) {
    const target=opener;
    opener=null;
    popup?.remove();
    popup=null;
    if (restore) target?.focus({preventScroll:true});
  }
  function showPopup(p,button,choose=false) {
    if (opener && !choose) return;
    closePopup();
    popup=document.createElement('div');
    popup.className=choose ? 'cp-overlap' : 'cp-tooltip';
    popup.setAttribute('role',choose?'group':'tooltip');
    if (choose) {
      opener=button;
      popup.setAttribute('aria-label','Choose a record');
      text(popup,'strong','Choose a record');
      for (const near of p.near) {
        const row=text(popup,'button',near.description.slice(0,2).join(' · '));
        row.type='button';
        row.style.setProperty('--cp-ink',near.groups[0].color);
        row.addEventListener('click',()=>open(pointKey(near.e)));
      }
    } else {
      p.description.forEach((s,i)=>text(popup,i?'div':'strong',s));
      if (p.near.length>1) text(popup,'small',p.near.length+' nearby records · Click to choose');
    }
    host.append(popup);
    const w=popup.offsetWidth,h=popup.offsetHeight;
    popup.style.left=clamp(p.x+(p.x+w+14<=width?14:-w-14),width-w)+'px';
    popup.style.top=clamp(p.y-h/2,height-h)+'px';
    if (choose) popup.querySelector('button').focus({preventScroll:true});
  }
  function open(id) {
    closePopup();
    settings.onOpen(id);
  }
  function dismiss(e) {
    if (popup && !popup.contains(e.target) && !host.contains(e.target)) closePopup();
  }
  function escape(e) {
    if (e.key==='Escape' && popup) {
      e.preventDefault();
      e.stopPropagation();
      closePopup(true);
    }
  }
  function markButton(parent,p) {
    const e=p.e;
    const button=svg(parent,'g',{class:'cp-mark',role:'button',tabindex:0,
      transform:'translate('+p.x+' '+p.y+')','data-event-id':e.id,'data-kind':e.kind,
      'aria-label':p.description.join(' · ')+(p.near.length>1?' · Choose from '+p.near.length+' records':'')});
    svg(button,'circle',{class:'cp-target',r:11});
    if (p.reading) {
      button.classList.add('cp-reading');
      svg(button,'circle',{r:p.groups[0].reference?5:4.5,'stroke-width':2,stroke:'currentColor',
        fill:e.kind==='passage'||e.value_basis==='measured'?'currentColor':'white','data-basis':e.value_basis??e.kind});
    } else {
      svg(button,'circle',{r:10,fill:'white',stroke:'currentColor','stroke-opacity':.32});
      svg(button,'path',{d:paths[e.kind],fill:'none',stroke:'currentColor','stroke-width':2.1,
        'stroke-linecap':'round','stroke-linejoin':'round',transform:'translate(-8 -8) scale(.6667)'});
    }
    const show=()=>showPopup(p,button);
    const hide=()=>{ if (!opener) closePopup(); };
    const activate=()=>p.near.length>1 ? showPopup(p,button,true) : open(pointKey(e));
    button.addEventListener('pointerenter',show);
    button.addEventListener('pointerleave',hide);
    button.addEventListener('focus',show);
    button.addEventListener('blur',hide);
    button.addEventListener('click',activate);
    button.addEventListener('keydown',ev=>{
      if (ev.key==='Enter' || ev.key===' ') { ev.preventDefault();activate(); }
    });
    return button;
  }

  function highlight(id) {
    emphasized=id;
    for (const {el,groups} of layers) {
      const match=id && groups.find(g=>g.id===id);
      el.classList.toggle('cp-dim',!!id && !match);
      el.style.color=(match||groups[0]).color;
    }
  }

  function connectors(segments,marks) {
    const forks=marks.filter(p=>p.groups.length>1 && p.e.kind==='split_group')
      .sort((a,b)=>b.x-a.x);
    if (!forks.length) return segments;
    const outgoing=new Map(), shared=[];
    for (const segment of segments) {
      if (segment.from.groups.length<2) continue;
      if (!outgoing.has(segment.from)) outgoing.set(segment.from,[]);
      outgoing.get(segment.from).push(segment);
    }
    // Work backwards through consecutive splits between readings. Each shared
    // stem can itself be a branch of an earlier split.
    for (const [from,paths] of outgoing) {
      for (const fork of forks) {
        if (paths.length<2 || fork.x<=from.x) break;
        const branches=paths.filter(s=>fork.x<s.to.x && s.groups.some(g=>fork.groups.includes(g)));
        if (branches.length<2) continue;
        const lead=branches[0];
        const stem={from,to:{x:fork.x},end:lead.end || lead.to,groups:branches.flatMap(s=>s.groups)};
        shared.push(stem);
        paths[paths.indexOf(lead)]=stem;
        for (const branch of branches) {
          if (branch!==lead) paths.splice(paths.indexOf(branch),1);
          branch.from=stem.to;
        }
      }
    }
    // Locate the SVG junction on the reference (or first) connector. It has
    // no observation value, marker, tooltip or record ID.
    for (const {from,to,end} of shared.reverse()) {
      to.y=from.y+(end.y-from.y)*(to.x-from.x)/(end.x-from.x);
    }
    return segments.concat(shared);
  }

  function verticalScale(marks) {
    if (settings.metric==='confluence_pct')
      return {label:'Confluence',max:100,format:n=>n+'%'};
    const peak=Math.max(...marks.map(p=>reading(p.e)??0));
    const rough=(peak || 1)/4;
    const power=10**Math.floor(Math.log10(rough));
    const step=[1,1.25,1.5,2,2.5,3,4,5,6,8,10].map(n=>n*power).find(n=>n>=rough);
    if (settings.metric!=='density') return {label:settings.metric==='live_cells_ml'?'Live cells/mL':'Total live cells',max:4*step,format:count};
    const title=marks.some(p=>p.e.estimated_cells!=null)?'Cell density':'Live cell density';
    return {label:title+' (cells/cm²)',max:4*step,format:count};
  }

  function labelPassages(root,marks,segments,left,top,bottom) {
    const labels=[];
    for (const p of marks) {
      if (p.e.kind!=='passage') continue;
      const elapsed=p.elapsed==null?'':' · '+(+p.elapsed.toFixed(2))+' d';
      const label=svg(root,'text',{class:'cp-end-label','aria-hidden':true},p.groups[0].display+elapsed);
      const w=label.getComputedTextLength();
      const x=clamp(p.x-w/2,width-w-4);
      // Try above and below the point. A nearby curve can cross the label
      // even when its endpoint is farther away.
      function crossesLine({from,to},y) {
        if (to.x<x || from.x>x+w || from.x===to.x) return false;
        const at=n=>from.y+(to.y-from.y)*clamp((n-from.x)/(to.x-from.x),1);
        const a=at(x), b=at(x+w);
        return Math.min(a,b)<y+4 && Math.max(a,b)>y-13;
      }
      const y=[p.y-17,p.y+24].find(y=>y>=top-2 && y<=bottom-5 &&
        !marks.some(q=>q.x>x-10 && q.x<x+w+10 && Math.abs(q.y-(y-4))<13) &&
        !segments.some(s=>crossesLine(s,y)) &&
        !labels.some(q=>q.x<x+w+6 && q.x+q.w>x-6 && Math.abs(q.y-y)<16));
      if (y==null || x<left || w>width/3) { label.remove();continue; }
      labels.push({x,y,w});
      label.setAttribute('x',x);
      label.setAttribute('y',y);
      layers.push({el:label,groups:p.groups});
    }
  }

  function draw() {
    width=host.clientWidth;
    height=host.clientHeight;
    closePopup();
    host.replaceChildren();
    layers=[];
    if (!settings || width<100 || height<90) return;
    const {marks,segments}=collect();
    const density=settings.metric==='density';
    const empty=!marks.some(p=>p.reading);
    if (empty) text(host,'div',!settings.series.length && settings.axis==='elapsed' ?
      'Switch to Calendar for groups without a start date.' : density ?
      'No density data. Check the vessel area and cell count.' : settings.metric==='total_live_cells' ?
      'No totals to plot. Check the observation volumes.' : 'No observations to plot.').className='cp-plot-empty';
    if (!marks.length || (empty && density)) return;
    const vertical=verticalScale(marks);
    const values=[0,1,2,3,4].map(i=>vertical.max*i/4);
    const left=Math.max(49,...values.map(v=>vertical.format(v).length*7+15)),right=width-18,top=26;
    const {ratio,ticks}=scale(marks,right-left);
    const x=n=>left+(right-left)*ratio(n);
    const sorted=marks.slice().sort((a,b)=>a.position-b.position);
    // A second or third lane keeps events near the same instant aligned with
    // that instant. Very dense clusters still offer a record chooser.
    const maxLanes=height>=300?3:height>=205?2:1;
    const ends=[];
    for (const p of sorted) {
      p.x=x(p.position);
      if (p.reading) continue;
      const lane=ends.findIndex(end=>end+22<=p.x);
      p.lane=lane>=0 ? lane : Math.min(maxLanes-1,ends.length);
      ends[p.lane]=p.x;
    }
    const bottom=height-(ends.length ? 31+22*ends.length : 27);
    const y=n=>bottom-(bottom-top)*n/vertical.max;
    const root=svg(host,'svg',{width,height,class:'cp-plot-svg',role:'group',
      'aria-label':vertical.label+' by '+(settings.axis==='elapsed'?'elapsed days':'calendar date')});
    const axis=svg(root,'g',{class:'cp-axes','aria-hidden':true});
    svg(axis,'text',{x:4,y:12,class:'cp-y-label'},vertical.label);
    for (const [i,value] of values.entries()) {
      if (bottom-top<112 && i%2) continue;
      svg(axis,'line',{x1:left,x2:right,y1:y(value),y2:y(value),class:value?'cp-grid':'cp-base'});
      svg(axis,'text',{x:left-9,y:y(value)+4,'text-anchor':'end'},vertical.format(value));
    }
    if (ends.length) svg(axis,'text',{x:left-9,y:bottom+21,'text-anchor':'end'},'Events');
    let limit=0;
    for (const tick of ticks) {
      const at=x(tick.value);
      const label=svg(axis,'text',{x:at,y:height-4,'text-anchor':'middle'},tick.label);
      const w=label.getComputedTextLength();
      const a=clamp(at-w/2,width-w);
      if (a<limit) { label.remove();continue; }
      label.setAttribute('x',a+w/2);
      limit=a+w+7;
      svg(axis,'line',{x1:at,x2:at,y1:bottom,y2:bottom+4,class:'cp-base'});
    }
    // A split marks a time and has no reading of its own.
    for (const p of marks) {
      p.y=p.reading?y(reading(p.e)):bottom+17+p.lane*22;
      p.description=describe(p);
      if (p.e.kind==='split_group') {
        const el=svg(root,'line',{x1:p.x,x2:p.x,y1:top,y2:bottom+6,class:'cp-separation'});
        layers.push({el,groups:p.groups});
      }
    }
    const paths=density?segments:connectors(segments,marks);
    for (const {from,to,groups} of paths.reverse()) {
      const el=svg(root,'line',{x1:from.x,y1:from.y,x2:to.x,y2:to.y,class:'cp-segment',
        'stroke-width':groups[0].reference?3:2});
      if (density) el.setAttribute('stroke-dasharray','6 5');
      layers.push({el,groups});
    }
    if (density) labelPassages(root,marks,segments,left,top,bottom);
    // Keep every point at its recorded position. If hit areas overlap, offer
    // a chooser instead of jittering points or making a record inaccessible.
    let start=0;
    for (const p of sorted) {
      while (sorted[start].x<p.x-21) start++;
      p.near=[];
      for (let i=start; i<sorted.length && sorted[i].x<=p.x+21; ++i) {
        const other=sorted[i];
        if (p.reading===other.reading &&
            Math.hypot(p.x-other.x,p.y-other.y)<(p.reading?10:21)) p.near.push(other);
      }
    }
    for (const p of marks) layers.push({el:markButton(root,p),groups:p.groups});
    root.addEventListener('click',ev=>{ if (!ev.target.closest('.cp-mark')) closePopup(); });
    highlight(emphasized);
  }

  const observer=new ResizeObserver(()=>{
    if (width!==host.clientWidth || height!==host.clientHeight) {
      cancelAnimationFrame(frame);
      frame=requestAnimationFrame(draw);
    }
  });
  observer.observe(host);
  document.addEventListener('pointerdown',dismiss);
  document.addEventListener('focusin',dismiss);
  host.addEventListener('keydown',escape);
  return {
    update(next) { settings=next;draw(); },
    highlight,
    destroy() {
      observer.disconnect();
      cancelAnimationFrame(frame);
      document.removeEventListener('pointerdown',dismiss);
      document.removeEventListener('focusin',dismiss);
      host.removeEventListener('keydown',escape);
      closePopup();
      host.replaceChildren();
      host.classList.remove('cp-plot');
    }
  };
};
