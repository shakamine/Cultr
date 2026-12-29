// Each operation owns its editable controls. Switching kinds detaches the other
// controls, keeping unfinished entries out of both form validation and payloads.
window.cultrPlanAmounts = (source,{el,div,field,select,labeled,optional,amountCulture,rowKey}) => {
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
      // Cancel and Undo also restore values hidden by a temporary change of mode.
      readers.push((obj,draft)=>{
        if ((draft || !control.disabled) && control.value.trim()) obj[key]=read();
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
        const nonnegative=key.startsWith('seed_live_per_');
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
      let mode,dose,seed,updateCulture;
      if (kind!=='thaw') {
        const culture=picker('culture_mode','Culture',[['',kind==='passage'?'Same as source':'Default (adherent)'],
          ['adherent','Adherent'],['suspension','Suspension']]);
        const volume=number('volume_per_vessel_ml','Volume/vessel (mL)',false);
        culture.value=amountCulture(initial) || '';
        let inherited='adherent';
        updateCulture=sourceMode=>{
          inherited=sourceMode || inherited;
          const suspension=(culture.value || inherited)==='suspension';
          toggle(volume,suspension);
          if (mode) {
            // An upstream edit can affect a folded destination. Keep the original
            // unit and value until the operator resolves the mismatch.
            const incompatible=suspension?'live_cells_cm2':'live_cells_ml';
            culture.setCustomValidity(!culture.value && !suspension && volume.value && mode.value!==incompatible ?
              'The source is Adherent. Choose Suspension to keep '+volume.value+' mL per vessel or Adherent to omit it.' : '');
            for (const option of mode.options)
              option.hidden=option.disabled=option.value===incompatible && !option.selected;
            mode.setCustomValidity(mode.value!==incompatible ? '' :
              (suspension?'Live cells/cm² requires Adherent.':'Live cells/mL requires Suspension.')+
              ' Change Culture or the seeding method.');
          }
        };
        culture.addEventListener('change',()=>updateCulture());
        if (kind==='register_group') {
          const method=picker('seed_method','Initial seeding',[['unit','Per vessel'],['density','Density']]);
          if (!initial.seed_method && (initial.seed_live_per_cm2!=null || initial.seed_live_per_ml!=null)) method.value='density';
          seed=count('seed_live_per_unit','Initial live cells per vessel');
          const cm=count('seed_live_per_cm2','Initial live cells/cm²'), ml=count('seed_live_per_ml','Initial live cells/mL');
          const refresh=updateCulture;
          updateCulture=()=>{
            refresh();
            const density=method.value==='density';
            toggle(seed,!density);
            toggle(cm,density && culture.value!=='suspension');
            toggle(ml,density && culture.value==='suspension');
          };
          method.addEventListener('change',updateCulture);
          // Only an undecided density needs a separate method in the plan.
          readers.push((obj,draft)=>{
            if (draft) return;
            if (obj.seed_method==='unit' || obj.seed_live_per_cm2!=null || obj.seed_live_per_ml!=null)
              delete obj.seed_method;
          });
        }
      }
      if (kind==='passage') {
        mode=picker('mode','Seeding method',[['','Unspecified'],['ratio','1:r split ratio'],['live_cells','Live cells'],['live_cells_cm2','Live cells/cm²'],['live_cells_ml','Live cells/mL']]);
        dose=count('dose','Split ratio (1:r)',()=>mode.value!=='ratio');
        const showDose=()=>{
          toggle(dose,!!mode.value);
          if (mode.value==='ratio') caption(dose,'Split ratio (1:r)');
          if (mode.value==='live_cells_cm2') caption(dose,'Target live cells/cm²');
          if (mode.value==='live_cells_ml') caption(dose,'Target live cells/mL');
          updateUnit();
        };
        mode.addEventListener('change',()=>{
          // Never reinterpret a count as a ratio or vice versa.
          dose.value='';
          dose.setCustomValidity('');
          updateCulture();
          showDose();
        });
        showDose();
        treatment(true);
      }
      vessel.addEventListener('change',updateUnit);
      return (choices,sourceMode)=>{
        updateCulture?.(sourceMode);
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
    function optionalNumber(input,caption,style) {
      const summary=el('summary','',caption);
      const panel=el('details',style,summary,input.parentNode);
      const update=()=>{summary.textContent=caption+(input.value?' · '+input.value:'');};
      panel.open=!!input.value;
      input.addEventListener('input',update);
      grid.append(panel);
      update();
    }
    function vialFields() {
      optionalNumber(number('vials','Vials to freeze'),'Vials to freeze','pe-vials');
      // Each row in the schedule form needs its own radio group.
      const byWells=initial.vial_mode ? initial.vial_mode==='wells' : initial.wells_per_vial!=null;
      const radio=(value,checked)=>field('amount_vial_mode_'+rowKey,{type:'radio',className:'',value,checked});
      const cellMode=radio('cells',!byWells), wellMode=radio('wells',byWells);
      const mode=el('fieldset','pe-vial-mode',el('legend','pe-caption','Contents per vial'),
        el('label','radio-inline',cellMode,'Cell count'),el('label','radio-inline',wellMode,'Well equivalents'));
      grid.append(mode);
      readers.push((obj,draft)=>{ if (draft) obj.vial_mode=wellMode.checked?'wells':'cells'; });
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
      for (const read of readers) read(obj,draft);
      // Grid Undo and Cancel must restore “Same as source” as an inherited choice.
      if (draft) {
        if (['live_cells_ml','live_cells_cm2'].includes(obj.mode)) obj.culture_mode ??= '';
      } else {
        if (obj.mode==='live_cells_cm2') obj.culture_mode='adherent';
        else if (obj.mode==='live_cells_ml' || obj.volume_per_vessel_ml!=null) obj.culture_mode='suspension';
      }
      if (obj.volume==null && (!draft || obj.volume_unit==='mL')) delete obj.volume_unit;
      return nonempty(obj);
    }
    return {grid,number,optionalNumber,picker,vesselFields,vialFields,treatment,value,caption};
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
      content.append(el('strong','pe-to','Passage to'),list);
    } else if (kind==='freeze' || harvest || kind==='end' || kind==='split_group') {
      units=top.number('quantity','Number of vessels');
      if (kind==='freeze') top.vialFields();
      if (harvest) {
        top.number('volume','Collected volume',false);
        top.picker('volume_unit','Unit',[['mL','mL'],['uL','μL']]);
        if (kind==='harvest_supernatant') top.optionalNumber(units,'Vessel count','pe-collect-count');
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
        const title=el('button','pe-dest-toggle');
        title.type='button';
        const refresh=dest.vesselFields(kind);
        const block=div('pe-amount-output',title,dest.grid);
        const focusOutput=()=>outputs.forEach(o=>o.block.classList.toggle('pe-folded',o.block!==block));
        title.addEventListener('click',focusOutput);
        block.addEventListener('invalid',focusOutput,true);
        list.append(block);
        const output={block,title,refresh,value:dest.value};
        // A seeding method change clears the previous dose after the select's input event.
        const refreshTitle=()=>updateTitle(output,outputs.indexOf(output));
        block.addEventListener('input',e=>{if (!e.target.matches('select')) refreshTitle();});
        block.addEventListener('change',refreshTitle);
        outputs.push(output);
        focusOutput();
      }
      outputs.forEach((output,index)=>{
        output.refresh(data.vessels,row.sourceMode);
        if (outputs.length<=1) output.block.classList.remove('pe-folded');
        updateTitle(output,index);
      });
      function updateTitle(output,index) {
        const ref=row.outputs[index]?.value();
        const name=ref?.planned_label || data.planned.find(g=>g.id===ref?.planned_id)?.label;
        const line=row.outputs[index].line;
        if (line.parentNode!==output.block) output.title.after(line);
        const amount=output.value() || {};
        const parts=window.cultrAmountParts({amounts:{outputs:[amount]},destinations:[{label:name || 'Destination '+(index+1)}]},data);
        output.title.textContent=parts[0];
        output.block.classList.toggle('pe-invalid',!!output.block.querySelector(':invalid'));
      }
    }
    function value(draft) {
      const obj=top.value(draft) || {};
      const values=outputs.map(o=>o.value(draft));
      if (values.some(Boolean)) obj.outputs=values;
      return nonempty(obj);
    }
    return {content,sync,value,outputs};
  }

  return {
    root,
    setKind(row) {
      const kind=row.kind.value;
      title.textContent=kind==='treat'?'Planned treatment':'Planned quantities';
      if (!sections.has(kind)) sections.set(kind,section(kind,(kind===source.kind && source.amounts) || {}));
      const next=sections.get(kind);
      if (active!==next) {
        active?.content.remove();
        active=next;
        root.hidden=!active;
        if (active) {
          root.open=true;
          root.append(active.content);
          if (kind==='passage') active.content.append(row.destinations);
        }
      }
    },
    sync:(row,data)=>active?.sync(row,data),
    removeOutput(index) {
      const [output]=active.outputs.splice(index,1);
      output.block.remove();
      if (!active.outputs.some(o=>!o.block.classList.contains('pe-folded')))
        active.outputs.at(-1)?.block.classList.remove('pe-folded');
    },
    value:(draft=false)=>active?.value(draft) || null
  };
};
