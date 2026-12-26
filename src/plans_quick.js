// Shortcuts operate on the editor's original fields and use its validation and save path.
window.cultrPlanQuick = (r,{editor,heading,form,save,nameField,more,showTime,el,div,button,fromGroup,full})=>{
  const {add,dayText,weekday}=window.cultrDates;
  const {block,kind,target,day,time}=r;
  const icon=kind=>window.cultrPlanIcon({kind});
  const group=target.group;
  const actions=div('pq-actions'), choices=div('pq-choices');
  const dates=div('pq-week'), message=div('pq-message');
  const change=(input,value,event='change')=>{
    input.value=value;
    input.dispatchEvent(new Event(event,{bubbles:true}));
  };
  const pick=(name,k,fn)=>{
    const b=button(name,null,fn,'pq-choice');
    b.prepend(icon(k));
    b.dataset.quickKind=k;
    return b;
  };
  const observe=pick('Observe','observe',()=>change(kind,'observe'));
  const feed=pick('Feed','feed',()=>change(kind,'feed'));
  const passage=pick('Passage','passage',()=>change(kind,'passage'));
  const extras=div('pq-extras');
  const extra=button('More ▾',null,()=>{extras.hidden=!extras.hidden;},'pq-choice');
  extras.hidden=true;
  const advanced=button('Full editor','advanced',()=>{
    editor.classList.remove('pe-quick');
    top.remove();
    block.querySelector('.pe-date').classList.remove('pq-native');
    details.remove();
    advanced.remove();
    message.remove();
    nameButton.remove();
    nameField.hidden=more.hidden=false;
    save.disabled=false;
    r.syncTime();
    full();
    kind.focus();
  },'pq-link');
  actions.append(observe,feed,passage,extra);
  const dateButton=button('Date open',null,()=>change(day,'','input'),'pq-link');
  const dateLabel=button('',null,()=>{
    // Keep a visible native field for browsers without a scriptable picker.
    const native=day.closest('.pe-date');
    native.classList.add('pq-native');
    if (day.showPicker) day.showPicker();
    else day.focus();
  },'pq-link');
  const dateLine=div('pq-date',el('strong','','Date'),dateLabel,dateButton);
  const top=div('pq-top',actions,extras,fromGroup?dateLine:el('strong','','Group'),fromGroup?dates:choices);
  block.prepend(top);
  heading.after(advanced);
  const details=button('Details',null,()=>{
    const open=editor.classList.toggle('pq-details');
    details.setAttribute('aria-expanded',String(open));
    r.syncTime(open || !!time.value);
    if (open) details.scrollIntoView({block:'nearest'});
  },'pq-link pq-details-button');
  time.addEventListener('invalid',()=>{
    if (details.isConnected && !editor.classList.contains('pq-details')) details.click();
  });
  const planPicker=nameField.querySelector('select');
  const nameButton=button(planPicker?'Choose or name plan':'+ Plan name',null,()=>{
    nameField.hidden=false;
    nameButton.hidden=true;
    (planPicker || nameField.querySelector('input')).focus();
  },'pq-link pq-name');
  nameField.before(nameButton);
  more.hidden=nameField.hidden=true;
  block.querySelector('.pe-clock').before(details);
  block.append(message);
  message.setAttribute('role','status');
  editor.classList.add('pe-quick');
  editor.classList.toggle('pq-details',showTime.checked);
  details.setAttribute('aria-expanded',String(showTime.checked));
  let assigned=fromGroup;
  group.addEventListener('change',()=>{assigned=true});
  const mark=(button,on)=>button.setAttribute('aria-pressed',String(on));
  return data=>{
    const expanded=editor.classList.contains('pq-details');
    const plan=planPicker?.value?planPicker.selectedOptions[0].textContent:nameField.querySelector('input').value.trim() && 'Plan name';
    details.textContent=expanded?'Details':['Details',day.value && time.value,r.notes.value.trim() && 'Notes',plan].filter(Boolean).join(' · ');
    const g=data.groups.find(x=>x.id===group.value);
    heading.textContent='New plan · '+(fromGroup?g?.label || 'Unassigned':dayText(day.value));
    mark(observe,kind.value==='observe');
    mark(feed,kind.value==='feed');
    mark(passage,kind.value==='passage');
    const other=kind.value && !['observe','feed','passage'].includes(kind.value);
    mark(extra,!!other);
    extra.replaceChildren(...(other?[icon(kind.value),data.kinds[kind.value]+' ▾']:['More ▾']));
    if (!extras.childElementCount) for (const [key,title] of Object.entries(data.kinds)) {
      if (['observe','feed','passage'].includes(key)) continue;
      extras.append(pick(title,key,()=>{
        if (!kind.querySelector('option[value="'+key+'"]')) kind.add(new Option(title,key));
        extras.hidden=true;
        change(kind,key);
      }));
    }
    if (r.amounts.root && !r.amounts.root.hidden) r.amounts.root.open=true;
    const start=['register_group','thaw'].includes(kind.value);
    if(!fromGroup) {
      choices.hidden=top.querySelector('strong').hidden=start;
    }
    if(start) heading.textContent='New plan · '+dayText(day.value);
    const pending=data.items.filter(i=>i.status==='pending' && !i.planned_id && !['register_group','thaw'].includes(i.kind));
    const plannedAt=(id,date)=>pending.filter(i=>(i.group_id || '')===id && (i.day || '')===(date || ''));
    const badges=(b,id,date,selected)=>{
      const entries=plannedAt(id,date);
      const marks=div('pq-marks');
      for(const item of entries.slice(0,2)) marks.append(icon(item.kind));
      if(selected && kind.value) marks.append(el('span','pq-draft',icon(kind.value)));
      b.title=entries.map(i=>i.title).join(', ');
      b.append(marks);
      mark(b,selected);
    };
    if (fromGroup){
      dateLabel.textContent=day.value?dayText(day.value):'Choose date';
      mark(dateButton,!day.value);
      dates.replaceChildren();
      for(let j=0;j<7;j++){
        const date=add(data.today,j);
        const b=button(j?weekday(date):'Today',null,()=>change(day,date,'input'),'pq-choice');
        b.dataset.quickDay=date;
        b.append(el('strong','',Number(date.slice(8))));
        badges(b,group.value,date,day.value===date);
        dates.append(b);
      }
    }else{
      choices.replaceChildren();
      for(const item of [...data.groups.filter(x=>x.status==='active'),{id:'',label:'Unassigned'}]){
        const b=button(item.label,null,()=>change(group,item.id),'pq-choice');
        b.dataset.quickGroup=item.id;
        badges(b,item.id,day.value,assigned && group.value===item.id);
        choices.append(b);
      }
    }
    const matches=start || !assigned?[]:plannedAt(group.value,day.value);
    const duplicate=matches.some(i=>i.kind===kind.value &&
      (i.kind!=='task' || i.title.trim().toLowerCase()===r.task.value.trim().toLowerCase()));
    message.textContent=matches.length?'Already planned · '+matches.map(i=>i.title).join(', ')+(duplicate?'. Save adds another item.':''):'';
    message.classList.toggle('pq-warning',duplicate);
    save.disabled=!kind.value||(!assigned && !start);
    save.textContent='Save';
  };
};
