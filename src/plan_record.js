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
