// Templates only seed a new editor draft. Saving the draft is a separate action.
window.cultrTemplates = function ({section,show,close,request,toast,error,openEditor,button,primary,
  text,summary,revisions,dateLabel,choose,snapshot}) {
  const count = rows=>rows.length+(rows.length===1?' item':' items');
  const group = key=>key?'Group '+key:'Unassigned';
  const normalize = value=>value.trim().toLowerCase();
  function field(caption,props) {
    const label=text('label',caption,'plan-field');
    const input=Object.assign(text('input','','form-control'),{required:true,maxLength:120},props);
    label.append(input);
    return {label,input};
  }
  function save(items) {
    const {content,footer}=section('Save as template');
    const single=items.every(i=>i.plan_id===items[0].plan_id);
    const name=field('Template name',{id:'template_name',value:single?items[0].plan_name || '':''});
    content.append(name.label,text('strong',count(items)),
      text('div','Keeps the spacing, times, notes and group relationships. Choose new dates and groups when you use it.','plan-muted'));
    for (const item of items) {
      const box=summary(item);
      if (item.notes) box.append(text('span',item.notes,'plan-muted'));
      content.append(box);
    }
    footer.append(primary('Save template',()=>{
      if (!name.input.reportValidity()) return;
      request({op:'template_save',name:name.input.value.trim(),versions:revisions(items)},()=>{
        close();
        toast('Template saved.',button('View templates',library));
      });
    }));
    show();
    name.input.select();
  }
  function library() {
    const {content}=section('Templates',{allowBackdrop:true});
    const list=snapshot().templates;
    if (!list.length) content.append(text('strong','No templates yet'),
      text('div','Choose items with Select items or open By plan, then choose Save as template.','plan-muted'));
    for (const t of list) {
      const card=text('div','','plan-summary pt-card');
      const actions=text('div','','plan-tools');
      actions.append(primary('Use template',()=>setup(t)),button('Archive',()=>archive(t),'group-link'));
      card.append(text('strong',t.name),text('span',count(t.rows)+' · '+t.roles.length+
        (t.roles.length===1?' group':' groups'),'plan-muted'),actions);
      content.append(card);
    }
    show();
  }
  function archive(t) {
    const {content,footer}=section('Archive template?',{back:library});
    content.append(text('strong',t.name),text('div','This removes the template from the list. Existing schedules stay unchanged.'));
    footer.append(primary('Archive template',()=>request({op:'template_archive',id:t.id},()=>{
      close();
      toast('Template archived.');
    })));
  }
  function setup(template) {
    const data=snapshot();
    const {content,footer}=section('Use template',{back:library});
    content.append(text('strong',template.name));
    const start=field('First date',{id:'template_start',type:'date',value:data.today,max:'9999-12-31'});
    const dated=template.rows.some(row=>row.offset!=null);
    if (dated) content.append(start.label);
    const fields=new Map();
    for (const role of template.roles) {
      const key=role.key;
      const options=[{id:'new',label:'+ New planned group…'},
        ...data.planned.map(g=>({id:'planned:'+g.id,label:g.label+' · planned · '+g.id.slice(0,6)}))];
      if (!role.destination) options.push(...data.groups.filter(g=>g.status==='active'));
      const picker=choose(group(key)+(role.destination?' · destination':''),options);
      const input=picker.input;
      input.required=true;
      input.dataset.role=key;
      if (role.destination) input.value='new';
      const name=field('Planned group label',{id:'template_label_'+key});
      const status=text('span','','pe-label-status');
      status.setAttribute('role','status');
      name.label.append(status);
      const row=text('div','','pt-role');
      row.append(picker.field,name.label);
      content.append(row);
      fields.set(key,{input,name,status});
      input.addEventListener('change',()=>validate());
      name.input.addEventListener('input',()=>validate());
    }
    function validate(submitting=false) {
      const latest=snapshot();
      const labels=[...fields.values()].filter(f=>f.input.value==='new').map(f=>normalize(f.name.input.value));
      for (const {input,name,status} of fields.values()) {
        const value=input.value, creating=value==='new';
        name.label.hidden=name.input.disabled=!creating;
        const missing=value.startsWith('planned:') ? !latest.planned.some(g=>'planned:'+g.id===value) :
          value && !creating && !latest.groups.some(g=>g.id===value && g.status==='active');
        input.setCustomValidity(missing?'This group changed. Reopen Templates.':'');
        const label=normalize(name.input.value);
        let problem='';
        if (creating && (submitting || label.length>=3)) {
          if (!label) problem='Enter a group label.';
          else if (labels.filter(x=>x===label).length>1) problem='Already entered here.';
          else if (latest.groups.some(g=>normalize(g.label)===label)) problem='This label is already in Cultures.';
          else if (latest.planned.some(g=>normalize(g.label)===label)) problem='Already planned. Select the existing group.';
        }
        name.input.setCustomValidity(problem);
        name.input.setAttribute('aria-invalid',String(!!problem));
        status.textContent=problem;
      }
    }
    validate();
    const preview=text('div','','pt-preview');
    content.append(preview);
    function refresh() {
      const days=[];
      preview.replaceChildren();
      start.input.setCustomValidity('');
      for (const row of template.rows) {
        let day=null;
        if (row.offset!=null && start.input.value) {
          const date=new Date(start.input.value+'T00:00:00Z');
          date.setUTCDate(date.getUTCDate()+row.offset);
          if (date.getUTCFullYear()<=9999) day=date.toISOString().slice(0,10);
          else start.input.setCustomValidity('Choose an earlier start date.');
        }
        days.push(day);
        const line=text('div','','pt-item');
        const destinations=row.destinations.length?' → '+row.destinations.map(group).join(', '):'';
        line.append(text('strong',row.title || data.kinds[row.kind]),text('span',group(row.role)+destinations),
          text('span',[dateLabel(day),row.time].filter(Boolean).join(' '),'plan-muted'));
        if (row.amounts) line.append(text('span',window.cultrAmountText({...row,
          destinations:row.destinations.map(key=>({label:group(key)}))},data),'pt-amounts'));
        preview.append(line);
      }
      return days;
    }
    start.input.addEventListener('input',refresh);
    refresh();
    footer.append(primary('Review items',()=>{
      const days=refresh();
      if (dated && !start.input.reportValidity()) return;
      validate(true);
      const mapped=new Map();
      for (const [key,{input,name}] of fields) {
        if (!input.reportValidity() || !name.input.reportValidity()) return;
        mapped.set(key,{value:input.value,label:name.input.value.trim()});
      }
      if (!snapshot().templates.some(t=>t.id===template.id)) return error('Template was archived. Reopen Templates.');
      openEditor({mode:'new',template,mapped,days});
    }));
    show();
  }
  return {library,save};
};
