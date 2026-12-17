// A native dialog also opens over a source History without replacing it.
$(function () {
  const el=id=>document.getElementById('export-'+id);
  const dialog=el('dialog');
  const fields=[...dialog.querySelectorAll('[data-export-field]')];
  const storageKey='cultr.export.fields.v1';
  const fieldValues=()=>Object.fromEntries(fields.map(f=>[f.dataset.exportField,f.checked]));
  const selectedFields=()=>fields.filter(f=>f.checked).map(f=>f.parentElement.textContent.trim());
  const summarize=()=>{el('field-summary').textContent=selectedFields().join(' · ') || 'None';};
  try {
    const saved=JSON.parse(localStorage.getItem(storageKey));
    for (const f of fields) {
      const value=saved?.[f.dataset.exportField];
      if (typeof value==='boolean') f.checked=value;
    }
  } catch { /* Storage is optional. */ }
  for (const f of fields) f.addEventListener('change',()=>{
    summarize();
    try { localStorage.setItem(storageKey,JSON.stringify(fieldValues())); } catch { /* Session only. */ }
  });
  const format=()=>dialog.querySelector('[name="export-format"]:checked').value;
  const node=(tag,text,cls)=>{
    const n=document.createElement(tag);
    n.textContent=text;
    if (cls) n.className=cls;
    return n;
  };
  let selected, choices, busy=false, sequence=0;
  function request(action,data={}) {
    const token=String(++sequence);
    Shiny.setInputValue('export_request',{action,token,...data},{priority:'event'});
  }
  function error(message) {
    el('error').textContent=message||'';
    el('error').hidden=!message;
    if (message) el('error').scrollIntoView({block:'nearest'});
  }
  function status() {
    const previous=el('scope').value==='previous';
    el('depth').hidden=!previous;
    const invalid=previous && !el('passages').validity.valid;
    el('next').disabled=busy || !selected.size || invalid;
    el('message').textContent=busy?'Preparing…':!selected.size?'Select at least one group.':
      invalid?'Enter a whole number of passages (1 or more).':'';
  }
  function loading(value) {
    busy=value;
    dialog.setAttribute('aria-busy',String(value));
    el('settings').inert=value;
    status();
  }
  function picker(open) {
    el('picker').hidden=!open;
    el('add').textContent=open?'Done':'Add groups';
    el('add').setAttribute('aria-expanded',String(open));
    if (open) {
      el('search').value='';
      results();
      el('search').focus();
    }
  }
  const identity=g=>[g.cell_line,g.clone,g.passage!=null?'P'+g.passage:'P?',g.status].filter(Boolean).join(' · ');
  function results() {
    const query=el('search').value.trim().toLowerCase();
    const options=el('options');
    const rows=[];
    for (const g of choices.values()) {
      if (query && !g.search.includes(query)) continue;
      const row=node('label','');
      const box=document.createElement('input');
      box.type='checkbox';
      box.value=g.id;
      box.checked=selected.has(g.id);
      box.setAttribute('aria-label','Include '+g.display);
      box.addEventListener('change',()=>{
        if (box.checked) selected.add(g.id);
        else selected.delete(g.id);
        chips();
      });
      row.append(box,node('span',g.display),node('small',identity(g)));
      rows.push(row);
    }
    options.replaceChildren(...(rows.length?rows:[node('p','No matching groups.')]));
    options.scrollTop=0;
  }
  function chips() {
    const container=el('selected');
    const items=[];
    for (const id of selected) {
      const g=choices.get(id);
      const item=node('span','','ex-chip');
      item.title=identity(g);
      const remove=node('button','×');
      remove.type='button';
      remove.setAttribute('aria-label','Remove '+g.display);
      remove.addEventListener('click',()=>{
        selected.delete(id);
        chips();
        if (!el('picker').hidden) results();
        el('add').focus();
      });
      item.append(node('span',g.display),remove);
      items.push(item);
    }
    container.replaceChildren(...items);
    error('');
    status();
  }
  function stage(preview) {
    el('title').textContent=preview?'Export preview':'Export records';
    for (const id of ['settings','cancel','next']) el(id).hidden=preview;
    for (const id of ['preview','back']) el(id).hidden=!preview;
    document.getElementById('export_file').hidden=!preview;
    dialog.querySelector('.ex-content').scrollTop=0;
    el('title').focus({preventScroll:true});
  }
  function displayNames(groups) {
    const seen=new Set(),repeated=new Set();
    for (const g of groups) {
      if (seen.has(g.label)) repeated.add(g.label);
      seen.add(g.label);
    }
    for (const g of groups) g.display=g.label+(repeated.has(g.label)?' · '+g.id.slice(0,8):'');
  }
  const names={register_group:'Registration',observe:'Observation',feed:'Feed',treat:'Treatment',
    passage:'Passage',freeze_passage:'Freeze & Passage',thaw:'Thaw',freeze:'Freeze',
    split_group:'Split',rename:'Rename',regroup:'Regroup',end:'End',harvest_cells:'Harvest cells',
    harvest_supernatant:'Collect supernatant',note:'Note',correct:'Correction'};
  function preview(data) {
    el('group-count').textContent=data.groups.length;
    el('record-count').textContent=data.count;
    el('period').textContent=[...new Set(data.dates)].join(' – ')||'Unknown';
    displayNames(data.groups);
    el('group-list').replaceChildren(...data.groups.map(g=>{
      const row=node('li','');
      row.append(node('span',g.display),node('small',identity(g)));
      return row;
    }));
    el('breakdown').replaceChildren(...data.breakdown.map(({kind,count})=>{
      const row=node('li',names[kind]||kind);
      row.append(node('strong',count));
      return row;
    }));
    el('description').textContent=[format()==='json'?'JSON':'Markdown',...selectedFields()].join(' · ');
    stage(true);
  }

  window.cultrExport=ids=>{
    if (dialog.open) return;
    selected=new Set(ids);
    choices=new Map();
    el('scope').value='current';
    el('passages').value='1';
    el('optional').open=false;
    summarize();
    dialog.querySelector('[value="json"]').checked=true;
    el('selected').replaceChildren();
    picker(false);
    error('');
    stage(false);
    loading(true);
    dialog.showModal();
    request('open');
  };
  document.addEventListener('click',e=>{
    const button=e.target.closest('[data-export-id]');
    if (button) window.cultrExport([button.dataset.exportId]);
  });
  // The underlying Bootstrap modal and Compare also handle focus and Escape.
  dialog.addEventListener('focusin',e=>e.stopPropagation());
  dialog.addEventListener('keydown',e=>{if (e.key==='Escape') e.stopPropagation();});
  for (const id of ['close','cancel']) el(id).addEventListener('click',()=>dialog.close());
  dialog.addEventListener('close',()=>{
    request('discard');
    choices.clear();
    el('options').replaceChildren();
  });
  el('add').addEventListener('click',()=>picker(el('picker').hidden));
  el('search').addEventListener('input',results);
  el('scope').addEventListener('change',status);
  el('passages').addEventListener('input',status);
  el('next').addEventListener('click',()=>{
    if (busy || el('next').disabled) return;
    picker(false);
    loading(true);
    error('');
    const scope=el('scope').value;
    request('preview',{ids:[...selected],scope,format:format(),fields:fieldValues(),
      passages:scope==='previous'?el('passages').valueAsNumber:null});
  });
  el('back').addEventListener('click',()=>{
    request('discard');
    stage(false);
  });
  Shiny.addCustomMessageHandler('cultr-export',data=>{
    if (!dialog.open || data.token!==String(sequence)) return;
    loading(false);
    if (data.error) return error(data.error);
    if (data.choices) {
      displayNames(data.choices);
      for (const g of data.choices) {
        g.search=(g.display+' '+identity(g)).toLowerCase();
        choices.set(g.id,g);
      }
      if ([...selected].some(id=>!choices.has(id))) {
        selected.clear();
        status();
        return error('A group is unavailable. Use Add groups to choose again.');
      }
      chips();
    } else preview(data.preview);
  });
});
