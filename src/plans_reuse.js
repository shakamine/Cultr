// Choose the subset before editing. From then on, protect any linked outputs.
window.cultrPlanReuse = ({editor,form,rows,actions,draft,data,el,div,button,groupKey,targets,
  syncGroups,updateActions,rowValue,describe,copying,reference,finish})=>{
  const {add,dayNumber,dayText}=window.cultrDates;
  const start=form.querySelector('#pe-start');
  const all=draft.slice();
  const table=div('pr-list');
  const ambiguous=new Set();
  const save=actions.querySelector('#pe-save');
  const edit=button('Edit details','details',()=>leave(false));
  const grid=button('Edit in grid','grid',()=>leave(true));
  save.before(edit,grid);
  rows.before(table);
  editor.classList.add('pe-reuse');
  let base=copying?data.today:start.value;
  const checks=all.map(r=>{
    const input=Object.assign(el('input',''),{type:'checkbox',checked:true});
    const source=r.source;
    const old=[source.original_label || source.group_label,
      source.destinations?.map(d=>d.label).filter(Boolean).join(', ')].filter(Boolean).join(' → ');
    const left=el('span','pr-original',old || 'Unassigned',
      el('small','',dayText(source.original_day || source.day)));
    const after=div('pr-after');
    const offset=el('strong','');
    const line=el('label','pr-line',input,left,offset,after);
    input.addEventListener('change',()=>apply(start.value || base));
    table.append(line);
    return {r,input,line,after,offset};
  });
  function apply(day0) {
    base=day0;
    const selected=checks.filter(c=>c.input.checked).map(c=>c.r);
    const first=selected.map(r=>r.source.day).filter(Boolean).sort()[0];
    const refs=new Map();
    ambiguous.clear();
    rows.replaceChildren();
    draft.splice(0,draft.length,...selected);
    // Rebuild the references by source ID before syncing the normal controls.
    for (const r of draft) {
      const item=r.source;
      r.target.group.value='';
      if (item.day) {
        r.day.value=add(day0,dayNumber(item.day)-dayNumber(first));
        r.updateDay();
      }
      item.destinations?.forEach((d,j)=>{
        const key=d.planned_id || d.planned_key;
        refs.set(key,refs.has(key)?null:targets(r)[j+1].reference());
      });
      rows.append(r.block);
    }
    syncGroups();
    for (const r of draft) {
      const i=r.source;
      if (r.target.group.disabled) continue;
      const ref=i.planned_id || i.planned_key || i.assigned_from;
      if (refs.get(ref)===null) {
        ambiguous.add(r);
        continue;
      }
      // Omitting a copied start restores the same default as selecting its follow-up alone.
      let fallback=i.planned_key ? (reference ?? i.original_group) : groupKey(i);
      if (fallback && !fallback.startsWith('planned:') && !data.groups.some(g=>g.id===fallback && g.status==='active')) fallback='';
      r.target.group.value=refs.get(ref) || fallback || '';
    }
    syncGroups();
    updateActions();
  }
  function refresh() {
    updateActions();
    edit.disabled=!draft.length;
    grid.disabled=save.disabled=!draft.length || ambiguous.size>0;
    save.textContent='Save '+draft.length;
    for (const c of checks) {
      const item=rowValue(c.r);
      c.line.classList.toggle('pr-skip',!c.input.checked);
      const dayLabel=copying?'Day ':'Day +';
      c.offset.textContent=!c.input.checked?'Omit':item.day?dayLabel+(dayNumber(item.day)-dayNumber(start.value)):'Date open';
      c.after.replaceChildren(c.input.checked?describe(item):item.title);
      if (ambiguous.has(c.r)) c.after.append(el('span','record-warning','Several starts match. Check the group in Edit details.'));
    }
  }
  function leave(useGrid) {
    table.remove();
    edit.remove();
    grid.remove();
    editor.classList.remove('pe-reuse');
    save.disabled=false;
    finish(useGrid);
  }
  apply(base);
  return {refresh,edit:()=>leave(false)};
};
