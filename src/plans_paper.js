// The preview and printed pages share these nodes. Only the schedule supplies
// values, so a record form's defaults cannot fill an undecided quantity.
window.cultrPlanPaper = function(data,{text,groupName},node,{worksheet,names,notes}) {
  const count=window.cultrCounts.format;
  const plural=window.cultrUnitPlural;
  const blank=(width=4)=>Object.assign(text('span','','pp-blank'),{style:'width:'+width+'em'});
  const bold=value=>text('strong',value);
  const units=(n,unit)=>n+' '+(n===1?unit:plural(unit));
  const field=(caption,...values)=>node('pp-write',text('span',caption),...values);
  const planned=entry=>node('pp-treatment',entry.treatment,entry.ongoing?text('span','Keep active'):'');
  const harvest=(n,unit)=>node('pp-harvest','Harvest ',n?bold(units(n,unit)):blank(3.4),n?'':' '+plural(unit));

  function destination(d,a,index) {
    const vessel=data.vessels.find(v=>v.id===a.vessel_id);
    const unit=a.mode==='live_cells_ml'?'mL':a.mode==='live_cells_cm2'?'cm²':vessel?.unit || 'vessel';
    const label=d?.label?bold(d.label):node('pp-unknown',
      bold(d?.display_label || 'Destination '+(index+1)),blank(worksheet?4:2.5));
    const into=node('pp-vessel',a.quantity?bold(a.quantity):blank(worksheet?3:1.6),' × ',vessel?.name || blank(4));
    const target=node('pp-target',label);
    const block=node('pp-dest',target);
    // Give longer names their own line instead of squeezing out the vessel.
    if (!worksheet && (!d?.label || d.label.length>8)) {
      block.classList.add('pp-wide');
      block.append(into);
    } else target.append(into);
    const ratio=node('pp-ratio','1:',a.dose?bold(a.dose):blank(worksheet?6:2.2));
    if (a.mode==='ratio') block.append(field('Split ratio',ratio));
    else if (a.mode) {
      const cells=a.dose?bold(count(a.dose)):blank(worksheet?12:2.2);
      block.append(worksheet?field('Live cells / '+unit,cells):node('pp-dose',cells,' live cells/'+unit));
    } else if (worksheet) {
      block.append(field('Split ratio',ratio),field('or Live cells / '+unit,blank(10)));
    }
    const conditions=window.cultrPlanConditions(a);
    if (conditions) block.append(node('pp-conditions',conditions));
    if (a.treatment) block.append(planned(a));
    return block;
  }
  function stock(a) {
    const block=node('pp-dest',node('pp-target',bold('Frozen stock')),
      field('Stock label',blank(14)),field('Freeze',a.vials?bold(a.vials):blank(6),'vials'));
    if (!a.wells_per_vial)
      block.append(field('Cells / vial',a.cells_per_vial?bold(count(a.cells_per_vial)):blank(14)));
    if (!a.cells_per_vial)
      block.append(field((a.wells_per_vial?'':'or ')+'Well equiv. / vial',
        a.wells_per_vial ?? blank(2.4),'at',a.confluence_pct ?? blank(2.4),'% confluence'));
    block.append(field('Volume / vial',blank(6),'mL'));
    return block;
  }
  function compact(i,a,unit) {
    const details=node('pp-detail');
    if (i.kind==='task') details.append(i.title);
    else if (i.kind==='treat') {
      if (a.treatment) details.append(planned(a));
      else if (worksheet) details.append(field('Treatment',blank(12)));
    } else if (i.kind==='freeze') {
      if (a.quantity) details.append(harvest(a.quantity,unit));
      if (a.quantity && a.vials) details.append('→');
      if (a.vials) details.append(units(a.vials,'vial'));
      if (a.cells_per_vial) details.append(count(a.cells_per_vial)+' cells/vial');
      if (a.wells_per_vial) details.append(a.wells_per_vial+' well equiv./vial at '+a.confluence_pct+'%');
    } else if (worksheet && ['observe','feed'].includes(i.kind)) {
      details.append(field(i.kind==='observe'?'Reading':'Medium',blank(14)));
    } else if (i.amounts) {
      for (const part of window.cultrAmountParts(i,data)) details.append(text('span',part));
      if (a.seed_method==='density') details.append(blank(worksheet?10:4));
    }
    return details;
  }
  function row(i,offset=0,length=Infinity) {
    const done=i.status==='completed', a=i.amounts || {};
    const check=text('span','',done?'pp-box pp-done':'pp-box');
    check.setAttribute('role','img');
    check.setAttribute('aria-label',done?'Completed':'Pending');
    const unit=data.groups.find(g=>g.id===i.group_id)?.unit || 'vessel';
    const start=['thaw','register_group'].includes(i.kind) && i.destinations?.length;
    const source=node('pp-group',i.group_label || start?bold(groupName(i)):text('span','Unassigned','pp-muted'));
    if (i.group_status==='ended') source.append(text('small','Ended'));
    if (i.needs_review && !done) source.append(text('small','Needs review'));
    const action=node('pp-title',window.cultrPlanIcon(i),
      data.kinds[i.kind],offset?' (continued)':'');
    const line=node('pp-row',offset?text('span',''):check,text('span',i.time || '','pp-time'),action);
    line.dataset.id=i.id;
    line.dataset.kind=i.kind;
    if (i.kind==='passage' || (worksheet && i.kind==='freeze')) {
      const targets=node('pp-targets');
      const n=i.kind==='passage'?a.harvested:a.quantity;
      if (worksheet || n) source.append(harvest(n,unit));
      if (i.kind==='freeze') targets.append(stock(a));
      else {
        const end=Math.min(offset+length,Math.max(1,i.destinations?.length || 0,a.outputs?.length || 0));
        for (let j=offset;j<end;j++)
          targets.append(destination(i.destinations?.[j],a.outputs?.[j] || {},j));
      }
      if (worksheet) {
        line.classList.add('pp-work');
        const from=node('pp-source',source,
          node('pp-options',...['Live','Total','No count'].map(s=>text('span',s))),
          field('Concentration',blank(6),'cells/mL'),field('Viability',blank(5),'%'),
          field('Total suspension',blank(5),'mL'));
        line.append(node('pp-branch',from,targets));
      } else line.append(source,targets);
    } else line.append(source,compact(i,a,unit));
    if (names && i.plan_name) line.append(text('span',i.plan_name,'pp-name'));
    if (notes && i.notes && !offset) line.append(text('span',i.notes,'pp-note'));
    return line;
  }

  // Draw every segment and arrowhead in one path. Measure the actual label
  // centers before scaling, including wrapped names and optional treatment rows.
  function connect(targets) {
    const bounds=targets.getBoundingClientRect();
    const centers=Array.from(targets.querySelectorAll('.pp-target'),target=>{
      const rect=(worksheet?target:target.firstElementChild).getBoundingClientRect();
      return rect.top-bounds.top+rect.height/2;
    });
    const tip=37, x=worksheet?19:14, head=worksheet?6:5;
    const paths=['M'+(worksheet || centers.length>1?1:18)+' '+centers[0]+'H'+tip];
    if (centers.length>1) paths.push('M'+x+' '+centers[0]+'V'+centers.at(-1));
    centers.forEach((y,j)=>{
      if (j) paths.push('M'+x+' '+y+'H'+tip);
      paths.push('M'+(tip-head)+' '+(y-head)+'L'+tip+' '+y+'l-'+head+' '+head);
    });
    const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
    svg.setAttribute('aria-hidden','true');
    svg.setAttribute('viewBox','0 0 40 '+bounds.height);
    svg.setAttribute('preserveAspectRatio','none');
    const path=document.createElementNS(svg.namespaceURI,'path');
    path.setAttribute('d',paths.join(' '));
    svg.append(path);
    targets.append(svg);
  }
  return {row,connect};
};
