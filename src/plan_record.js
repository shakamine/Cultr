// Quick entry supplies a pending-only snapshot. Other views use the full schedule.
window.cultrSameDayPlans = (items,group,kind,day) => {
  if (!group || !day) return [];
  return items.filter(i => (i.group_id ?? i.group)===group && i.kind===kind && i.day===day &&
    !i.planned_id && !i.needs_review && !i.review && (!i.status || i.status==='pending'));
};
window.cultrPlanMatch = (...args) => {
  const matches=window.cultrSameDayPlans(...args);
  return matches.length===1 ? matches[0].id : '';
};

// A form owns its choices, including an explicit decision to save unlinked.
// Keep the revision from when it opened, even if Plans refreshes underneath.
window.cultrPlanBar = choice => {
  const bar=choice.closest('.plan-transfer'), form=bar.closest('.record-form');
  const {formToken:token,groupId}=form.dataset;
  const find=s=>bar.querySelector(s);
  const link=find('.plan-on-save'), copy=find('#use_planned'), warning=find('.plan-copy-warning');
  const copyable=copy?.dataset.keys.split(' ');
  const summary=find('.plan-transfer-summary'), useDay=find('.plan-use-date');
  const copyFrom=form.querySelector('.plan-copy-from');
  const options=Array.from(choice.options || [choice]).filter(o=>o.value);
  const keyFor=id=>options.find(o=>o.value.startsWith(id+':'))?.value || '';
  const freezes=bar.dataset.freezeKeys?.split(' ') || [];
  const freeze=form.querySelector('#include_freeze');
  const hint=form.querySelector('.plan-date-hint');
  // The editor offers values to copy. Preview may link a different item
  // (another pooled group or unassigned work) without changing those values.
  let selected=choice.value, other, optOut=!!form.dataset.noPlan;
  let fixed=!!bar.dataset.scheduled || optOut;
  let day, includeFreeze, data;
  const suspended=(key,kind)=>includeFreeze===false && (kind==='freeze' || freezes.includes(key));
  const visiblePreview=()=>suspended(other?.key,other?.kind) ? null : other;
  choice.setAttribute('aria-label','Plan item');
  function pending(key) {
    if (!key) return;
    const [id,revision]=key.split(':');
    return data.items.find(i=>i.id===id && i.revision===Number(revision) && i.status==='pending');
  }
  function showDate(item) {
    if (useDay) {
      useDay.hidden=!item?.day || item.day===day;
      useDay.dataset.performedDay=item?.day || '';
    } else if (hint?.classList.contains('record-plan-date')) {
      hint.hidden=!item || (item.day===day && !item.time);
      if (item) showPlanDate(hint,item,day);
      refreshPreviousDay();
    } else if (hint) {
      hint.hidden=!item?.day;
      if (!item?.day) return;
      const use=hint.querySelector('button');
      hint.querySelector('.plan-scheduled-day').textContent=[window.cultrDates.dayText(item.day),item.time].filter(Boolean).join(' ');
      hint.querySelector('.plan-performed-day').textContent=day || 'Unknown';
      use.dataset.performedDay=item.day;
      use.hidden=day===item.day;
    }
  }
  function refresh(snapshot) {
    data=snapshot;
    const performed=form.querySelector('#start_unknown:checked') ? '' : form.querySelector('#performed_day input')?.value;
    if (day!==performed || includeFreeze!==freeze?.checked) {
      day=performed;
      includeFreeze=freeze?.checked;
      // Only a switch from Freeze gives its matches priority over Passage.
      let matches=includeFreeze && freezes.length ? window.cultrSameDayPlans(data.items,groupId,'freeze',day) : [];
      if (!matches.length) matches=window.cultrSameDayPlans(data.items,groupId,bar.dataset.operation,day);
      if (!fixed) selected=matches.length===1 ? keyFor(matches[0].id) : '';
      if (choice.options) {
        for (const o of options) o.hidden=o.disabled=suspended(o.value);
        const due=options.filter(o=>matches.some(i=>o.value.startsWith(i.id+':')));
        choice.append(...due,...options.filter(o=>!due.includes(o)));
      }
      warning.hidden=true;
    }
    // Suspend an explicit Freeze while unchecked. Keep Passage available
    // and restore the Freeze only if the user has not made a new choice.
    const active=suspended(selected) ? '' : selected;
    if (choice.options) choice.value=active;
    const preview=visiblePreview();
    const available=options.some(o=>!suspended(o.value));
    bar.hidden=!available && !preview;
    const key=available ? choice.value : '';
    const item=pending(key);
    link.checked=!optOut && !!(preview || active);
    link.disabled=!preview && (!key || (!item && !link.checked));
    link.nextElementSibling.textContent=preview && available ? 'Link on save · '+preview.caption : 'Link on save';
    if (copy) copy.hidden=!item || !copyable.includes(key);
    if (!available) summary.textContent=preview?.caption || '';
    else if (!key) summary.textContent='';
    else if (!item) summary.textContent='Schedule changed. Reopen the record.';
    else summary.textContent=item.kind==='passage' ? window.cultrPassageFlow(item,data) : window.cultrAmountText(item,data);
    const target=preview ? pending(preview.key) : item;
    showDate(target);
    const stock=form.querySelector('.thaw-stock');
    if (stock) {
      stock.dataset.planned=link.checked ? target?.amounts?.vials || '' : '';
      updateThawBalance(form);
    }
    copyFrom.hidden=!copyFrom.dataset.key || copyFrom.dataset.key===(preview?.key || key);
    Shiny.setInputValue('record_plan',{token,choice:key,automatic:!fixed,opt_out:optOut,
      key:link.checked && !preview ? key : null,other:link.checked ? preview?.key : null});
  }
  function manualChoice() {
    fixed=true;
    warning.hidden=true;
    refresh(data);
  }
  function review(key,caption) {
    optOut=key==='none';
    if (!optOut) selected=options.some(o=>o.value===key) ? key : '';
    other=!optOut && !selected ? {key,caption,kind:pending(key)?.kind} : null;
    manualChoice();
  }
  choice.addEventListener('change',()=>{
    other=null;
    selected=choice.value;
    manualChoice();
  });
  link.onchange=()=>{
    optOut=!link.checked;
    // The checkbox applies to the item on screen, superseding a hidden Freeze.
    other=visiblePreview();
    if (!other) selected=choice.value;
    manualChoice();
  };
  find('.plan-keep').onclick=()=>{warning.hidden=true;};
  function copied(result) {
    if (result.token!==token) return;
    warning.hidden=result.applied || result.key!==choice.value;
    if (result.applied) {
      copyFrom.dataset.key=result.key;
      copyFrom.textContent=result.caption;
      refresh(data);
    }
  }
  return {refresh,review,copied};
};

// Format the stored entries for the schedule, printout and record form. Never
// fill in an omitted value from a record form's initial values.
window.cultrPlannedTreatment = a=>a?.treatment ? a.treatment+(a.ongoing?' (Keep active)':'') : '';
window.cultrPlanConditions = a=>[
  {adherent:'Adherent',suspension:'Suspension'}[a.culture_mode],
  a.volume_per_vessel_ml!=null?a.volume_per_vessel_ml+' mL/vessel':''
].filter(Boolean).join(' · ');
window.cultrAmountParts = (item,data,passageFlow=false)=>{
  const a=item.amounts || {};
  const vessel=id=>data.vessels.find(v=>v.id===id);
  const source=data.groups.find(g=>g.id===item.group_id);
  const count=window.cultrCounts.format;
  const units=(n,unit='vessel')=>n+' '+(n===1?unit:window.cultrUnitPlural(unit));
  const target=(q,unit)=>{
    const v=vessel(q.vessel_id);
    if (v) return q.quantity?q.quantity+' × '+v.name:v.name;
    return q.quantity?units(q.quantity,unit):'';
  };
  const parts=[];
  if (a.treatment) parts.push(window.cultrPlannedTreatment(a));
  if (a.harvested && !passageFlow) parts.push('Harvest '+units(a.harvested,source?.unit));
  if (a.quantity || a.vessel_id) {
    const prefix=item.kind==='split_group'?'First group ':item.kind==='freeze'?'Harvest ':'';
    parts.push(prefix+target(a,source?.unit));
  }
  if (a.vials) parts.push(units(a.vials,'vial'));
  if (a.cells_per_vial) parts.push(count(a.cells_per_vial)+' cells/vial');
  if (a.wells_per_vial) parts.push(a.wells_per_vial+' well equivalents/vial at '+a.confluence_pct+'% confluence');
  if (a.seed_live_per_ml!=null) parts.push(count(a.seed_live_per_ml)+' live cells/mL');
  if (a.seed_live_per_cm2!=null) parts.push(count(a.seed_live_per_cm2)+' live cells/cm²');
  const conditions=window.cultrPlanConditions(a);
  if (conditions) parts.push(conditions);
  if (a.seed_method==='density') parts.push('Live cells/'+(a.culture_mode==='suspension'?'mL':'cm²'));
  if (a.seed_live_per_unit!=null)
    parts.push(count(a.seed_live_per_unit)+' live cells/'+(vessel(a.vessel_id)?.unit || 'vessel'));
  if (a.volume!=null) parts.push(a.volume+' '+(a.volume_unit==='uL'?'μL':'mL'));
  const outputs=a.outputs || [];
  const size=passageFlow ? Math.max(outputs.length,item.destinations?.length || 0) : outputs.length;
  for (let j=0; j<size; j++) {
    if (!outputs[j] && !passageFlow) continue;
    const q=outputs[j] || {};
    const dest=item.destinations?.[j];
    const name=dest?.label || dest?.planned_label || dest?.display_label || data.planned.find(g=>g.id===dest?.planned_id)?.label;
    const unit=vessel(q.vessel_id)?.unit || 'vessel';
    let label=name || 'Destination '+(j+1);
    if (passageFlow && q.quantity) label+=' × '+q.quantity;
    const values=[passageFlow?vessel(q.vessel_id)?.name:target(q),window.cultrPlanConditions(q)];
    if (q.treatment) values.push(window.cultrPlannedTreatment(q));
    if (q.mode==='ratio') values.push(q.dose==null?'Split ratio':'1:'+q.dose);
    if (q.mode?.startsWith('live_cells')) {
      const per=q.mode==='live_cells_ml'?'mL':q.mode==='live_cells_cm2'?'cm²':unit;
      values.push(q.dose==null?'Live cells/'+per:count(q.dose)+' live cells/'+per);
    }
    parts.push([label,...values].filter(Boolean).join(' · '));
  }
  return parts;
};
window.cultrAmountText = (item,data)=>window.cultrAmountParts(item,data).join(' · ');
window.cultrPassageFlow = (item,data)=>{
  const harvested=item.amounts?.harvested;
  const from=(item.group_label || 'Source')+(harvested?' × '+harvested:'');
  const destinations=window.cultrAmountParts(item,data,true);
  return destinations.length?from+' → '+destinations.join(' + '):from;
};
