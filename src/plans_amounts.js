// Each operation owns its editable controls. Switching kinds detaches the other
// controls, keeping unfinished entries out of both form validation and payloads.
window.cultrPlanAmounts = (source,{el,div,field,select,labeled,optional,rowKey}) => {
  const title=el('span','');
  const root=el('details','pe-amounts',el('summary','',title,optional()));
  root.open=!!source.amounts;
  root.addEventListener('invalid',event=>{ root.open=event.target.closest('details').open=true; },true);
  const sections=new Map();
  let active;
  const plural=window.cultrUnitPlural;
  const nonempty=obj=>Object.keys(obj).length?obj:null;

  function fields(initial={}) {
    const grid=div('pe-amount-fields');
    const readers=[];
    let vessel, vessels;
    function add(key,caption,control,read) {
      const label=labeled(caption,control);
      grid.append(label);
      readers.push(obj=>{
        if (!control.disabled && control.value.trim()) obj[key]=read();
      });
      return control;
    }
    function picker(key,caption,choices) {
      const input=select('amount_'+key);
      for (const [value,title] of choices) input.add(new Option(title,value));
      if (initial[key]) input.value=initial[key];
      return add(key,caption,input,()=>input.value);
    }
    function number(key,caption,integer=true) {
      const input=field('amount_'+key,{type:'number',value:initial[key] ?? '',
        min:integer?1:0,step:integer?1:'any',max:integer?1000000:''});
      const percent=key==='confluence_pct';
      if (percent) input.max=100;
      function validate() {
        const v=input.validity;
        const invalid=v.badInput || v.rangeOverflow || v.rangeUnderflow || v.stepMismatch ||
          (!integer && !percent && input.valueAsNumber===0);
        const label=input.parentElement.firstChild.textContent;
        input.setCustomValidity(!invalid ? '' : integer ? label+' must be a whole number from 1 to 1,000,000.' :
          percent ? 'Enter confluence as a percentage from 0 to 100.' : label+' must be greater than zero.');
      }
      input.addEventListener('input',validate);
      input.addEventListener('invalid',validate);
      return add(key,caption,input,()=>input.valueAsNumber);
    }
    function count(key,caption,isCount=()=>true) {
      const input=field('amount_'+key,{inputMode:'text'});
      const read=()=>window.cultrCounts.parse(input,isCount());
      function validate() {
        const n=read();
        const nonnegative=key==='seed_live_per_unit';
        const ok=n==null || (typeof n==='number' && (nonnegative?n>=0:n>0));
        const label=input.parentElement.firstChild.textContent;
        input.setCustomValidity(ok ? '' : !isCount() ? 'Enter a positive number for the split ratio. For 1:3, enter 3.' :
          label+(nonnegative?' must be zero or greater.':' must be greater than zero.'));
      }
      input.addEventListener('input',validate);
      input.addEventListener('invalid',validate);
      const display=()=>{
        const n=read();
        if (isCount() && typeof n==='number') input.value=window.cultrCounts.formatInput(n);
      };
      input.addEventListener('change',display);
      input.addEventListener('blur',display);
      const n=initial[key];
      if (n!=null) input.value=isCount() && typeof n==='number'?window.cultrCounts.formatInput(n):n;
      add(key,caption,input,read);
      validate();
      return input;
    }
    const caption=(input,title)=>{ input.parentNode.firstChild.textContent=title; };
    function treatment(initialOnly=false) {
      const name=field('amount_treatment',{value:initial.treatment || ''});
      const keep=field('amount_ongoing',{type:'checkbox',className:'',checked:!!initial.ongoing});
      const controls=div('pe-treatment',labeled(initialOnly?'Initial treatment':'Treatment',name),
        el('label','',keep,'Keep active'));
      if (initialOnly) {
        const panel=el('details','pe-initial',el('summary','','Initial treatment'),controls);
        panel.open=!!initial.treatment;
        grid.append(panel);
      } else grid.append(controls);
      function sync() {
        keep.disabled=!name.value.trim();
        if (keep.disabled) keep.checked=false;
      }
      name.addEventListener('input',sync);
      sync();
      readers.push(obj=>{
        if (name.value.trim()) obj.treatment=name.value.trim();
        if (keep.checked) obj.ongoing=true;
      });
    }
    function vesselFields(kind) {
      vessel=picker('vessel_id','Vessel',[['','Unspecified']]);
      const quantity=number('quantity','Number of vessels');
      const updateUnit=()=>{
        const unit=vessels?.find(v=>v.id===vessel.value)?.unit;
        caption(quantity,'Number of '+plural(unit));
        if (seed) caption(seed,'Initial live cells per '+(unit || 'vessel'));
        if (dose && mode.value==='live_cells') caption(dose,'Live cells per '+(unit || 'vessel'));
      };
      let mode,dose,seed;
      if (kind==='register_group') seed=count('seed_live_per_unit','Initial live cells per vessel');
      if (kind==='passage') {
        mode=picker('mode','Seeding method',[['','Unspecified'],['ratio','1:r split ratio'],['live_cells','Live cells'],['live_cells_ml','Live cells/mL']]);
        dose=count('dose','Split ratio (1:r)',()=>mode.value!=='ratio');
        const showDose=()=>{
          toggle(dose,!!mode.value);
          if (mode.value==='ratio') caption(dose,'Split ratio (1:r)');
          if (mode.value==='live_cells_ml') caption(dose,'Target live cells/mL');
          updateUnit();
        };
        mode.addEventListener('change',()=>{
          // Never reinterpret a count as a ratio or vice versa.
          dose.value='';
          dose.setCustomValidity('');
          showDose();
        });
        showDose();
        treatment(true);
      }
      vessel.addEventListener('change',updateUnit);
      return choices=>{
        if (vessels===choices) return;
        const selected=vessels?vessel.value:initial.vessel_id || '';
        vessels=choices;
        vessel.replaceChildren(new Option('Unspecified',''),...choices.map(v=>new Option(v.name,v.id)));
        if (selected && !choices.some(v=>v.id===selected)) vessel.add(new Option('Unavailable vessel',selected));
        vessel.value=selected;
        updateUnit();
      };
    }
    function toggle(input,visible) {
      input.disabled=input.parentNode.hidden=!visible;
    }
    function vialFields() {
      number('vials','Vials frozen');
      // Each row in the schedule form needs its own radio group.
      const byWells=initial.vial_mode==='wells' || initial.wells_per_vial!=null;
      const radio=(value,checked)=>field('amount_vial_mode_'+rowKey,{type:'radio',className:'',value,checked});
      const cellMode=radio('cells',!byWells), wellMode=radio('wells',byWells);
      const mode=el('fieldset','pe-vial-mode',el('legend','pe-caption','Contents per vial'),
        el('label','radio-inline',cellMode,'Cell count'),el('label','radio-inline',wellMode,'Well equivalents'));
      grid.append(mode);
      readers.push(obj=>{ if (wellMode.checked) obj.vial_mode='wells'; });
      const cells=count('cells_per_vial','Cells per vial');
      const wells=number('wells_per_vial','Well equivalents per vial',false);
      const pct=number('confluence_pct','Confluence (%)',false);
      pct.placeholder='0–100';
      const update=()=>{
        toggle(cells,cellMode.checked);
        toggle(wells,wellMode.checked);
        toggle(pct,wellMode.checked);
        wells.required=wellMode.checked && !!pct.value;
        pct.required=wellMode.checked && !!wells.value;
      };
      mode.addEventListener('change',update);
      wells.addEventListener('input',update);
      pct.addEventListener('input',update);
      update();
    }
    function value(draft=false) {
      const obj={};
      for (const read of readers) read(obj);
      // Preserve an unfinished choice in a draft duplicate only.
      if (!draft) delete obj.vial_mode;
      if (obj.volume==null && (!draft || obj.volume_unit==='mL')) delete obj.volume_unit;
      return nonempty(obj);
    }
    return {grid,number,picker,vesselFields,vialFields,treatment,value,caption};
  }

  function section(kind,initial) {
    const top=fields(initial);
    const content=div('pe-amount-body',top.grid);
    let units,refresh;
    const outputs=[],list=div('pe-amount-outputs');
    const remaining=[...(initial.outputs || [])];
    const harvest=kind==='harvest_cells' || kind==='harvest_supernatant';
    if (kind==='treat') top.treatment();
    else if (kind==='register_group' || kind==='thaw') {
      if (kind==='thaw') top.number('vials','Vials thawed');
      refresh=top.vesselFields(kind);
    } else if (kind==='passage') {
      units=top.number('harvested','Harvested vessels');
      content.append(list);
    } else if (kind==='freeze' || harvest || kind==='end' || kind==='split_group') {
      units=top.number('quantity','Number of vessels');
      if (kind==='freeze') top.vialFields();
      if (harvest) {
        top.number('volume','Collected volume',false);
        top.picker('volume_unit','Unit',[['mL','mL'],['uL','μL']]);
      }
    } else return null;

    function sync(row,data) {
      if (units) {
        const unit=data.groups.find(g=>g.id===row.target.group.value)?.unit;
        const action={passage:'Harvested',freeze:'Harvested',split_group:'First group ·'};
        top.caption(units,(action[kind] || 'Number of')+' '+plural(unit));
      }
      refresh?.(data.vessels);
      if (kind!=='passage') return;
      const length=row.outputs.length;
      while (outputs.length<length) {
        const dest=fields(remaining.shift() || {});
        const title=el('strong','');
        const refresh=dest.vesselFields(kind);
        const block=div('pe-amount-output',title,dest.grid);
        list.append(block);
        outputs.push({block,title,refresh,value:dest.value});
      }
      outputs.forEach((output,index)=>{
        const ref=row.outputs[index]?.value();
        const name=ref?.planned_label || data.planned.find(g=>g.id===ref?.planned_id)?.label;
        const line=row.outputs[index].line;
        if (line.parentNode!==output.block) output.title.after(line);
        output.title.textContent='Destination '+(index+1)+(name?' · '+name:'');
        output.refresh(data.vessels);
      });
    }
    function value(draft) {
      const obj=top.value(draft) || {};
      const values=outputs.map(o=>o.value());
      if (values.some(Boolean)) obj.outputs=values;
      return nonempty(obj);
    }
    return {content,sync,value,outputs};
  }

  return {
    root,
    sync(row,data) {
      const kind=row.kind.value;
      title.textContent=kind==='treat'?'Planned treatment':'Planned quantities';
      if (!sections.has(kind)) sections.set(kind,section(kind,(kind===source.kind && source.amounts) || {}));
      const next=sections.get(kind);
      if (active!==next) {
        active?.content.remove();
        active=next;
        root.hidden=!active;
        if (active) {
          root.open=!!(kind===source.kind && source.amounts) ||
            ['passage','freeze','thaw','split_group','harvest_cells','treat'].includes(kind);
          root.append(active.content);
          if (kind==='passage') active.content.append(row.destinations);
        }
      }
      active?.sync(row,data);
    },
    removeOutput(index) {
      const [output]=active.outputs.splice(index,1);
      output.block.remove();
    },
    value:(draft=false)=>active?.value(draft) || null
  };
};
