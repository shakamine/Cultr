// Local only. The optional attachment can omit a note or the entire form.
function watchDraft(form) {
  if (!form?.dataset.formToken || form.draft) return;
  const tabs = new Map();
  const group = () => form.dataset.groupId;
  function tab(key=group()) {
    if (!tabs.has(key)) tabs.set(key,{touched:new Set(),filled:new Set()});
    return tabs.get(key);
  }
  const find = id => form.querySelector(id==='performed_day' ? '#performed_day input' : '#'+CSS.escape(id));
  const mark = (id,active) => {
    const el = find(id);
    (el?.closest('.confluence-field') || el)?.classList.toggle('ai-filled',active);
  };
  const state = form.draft = {
    applying:false,
    resets:0,
    get assisted() {return [...tabs.values()].some(t=>t.assisted);},
    touch(id,key=group()) {
      const draft = tab(key);
      draft.touched.add(id);
      draft.filled.delete(id);
      if (key===group()) mark(id,false);
    },
    switchTab() {
      form.querySelectorAll('.ai-filled').forEach(el=>el.classList.remove('ai-filled'));
      tab().filled.forEach(id=>mark(id,true));
    },
    reset() {
      state.resets++;
      if (tab().assisted) report(true);
      tabs.delete(group());
    },
    passageTabs() {
      return Object.fromEntries([...form.querySelectorAll('.destination input[id$="_label"]')].map(el=>{
        const prefix = el.id.replace(/label$/,'');
        const suspension = find(prefix+'culture_mode').checked;
        const locked = suspension && tab().touched.has(prefix+'volume_per_vessel_ml');
        return [el.id.split('_')[1],{label:el.value,suspension,
          locked_vessel:locked ? find(prefix+'vessel_id').value : undefined}];
      }));
    },
    fill
  };
  function report(reset=false) {
    Shiny.setInputValue('ask_applied',{token:form.dataset.formToken,group:group(),reset},{priority:'event'});
  }
  function touch(el) {
    if (state.applying || form.switchingTab) return;
    const id = el.closest('.confluence-field')?.querySelector('.confluence-slider').id ||
      (el.closest('#performed_day') ? 'performed_day' : el.type==='radio' ? el.name : el.id);
    if (id) state.touch(id);
  }
  $(form).on('change input shiny:updateinput',e=>{
      // The datepicker emits change while Shiny is setting the initial day.
      if (e.type==='change' && e.target.closest('#performed_day:not(.shiny-bound-input)')) return;
      touch(e.target);
    })
    .on('click','.confluence-slider,#performed_mode summary',function() {
      touch(this.closest('#performed_mode') ? find('performed_clock') : this);
    });

  function read(el) {
    if (el.matches('.confluence-slider')) {
      // A saved reading has an exact number even before the thumb moves.
      const number = el.closest('.confluence-field').querySelector('.confluence-number');
      return number.value==='' ? null : number.valueAsNumber;
    }
    if (el.matches('.shiny-input-radiogroup')) return el.querySelector(':checked')?.value;
    if (el.type==='checkbox') return el.checked;
    if (el.matches('input.cell-count')) return cultrCounts.parse(el);
    if (el.type==='number' && el.value) return el.valueAsNumber;
    if (el.id==='performed_clock' && !find('performed_mode').open) return '';
    return el.value;
  }
  function write({id,value,el}) {
    if (id==='performed_day') setPerformedDay(value);
    else if (el.matches('.confluence-slider')) $(el).trigger('quickvalue',[value]);
    else {
      if (id==='performed_clock') find('performed_mode').open = true;
      if (el.matches('.shiny-input-radiogroup')) {
        el = el.querySelector('input[value="'+CSS.escape(value)+'"]');
        el.checked = true;
      } else if (el.type==='checkbox') el.checked = value;
      else el.value = el.matches('input.cell-count') ? cultrCounts.formatInput(value) : value;
      $(el).trigger('input').trigger('change');
    }
    if (id==='note' && el.closest('details')) el.closest('details').open = true;
    tab().filled.add(id);
    mark(id,true);
  }
  function fill(message,notice) {
    const content = form.closest('.modal-content');
    const valid = () => form.isConnected && form.dataset.formToken===message.token &&
      group()===message.group && !content.querySelector('#record-review');
    const stale = () => notice('The form changed. Check the values and ask again.');
    if (!valid()) return stale();
    function decide(title,options,labels=[]) {
      const panel = document.createElement('section');
      panel.className = 'ask-overwrite';
      const heading = document.createElement('strong');
      heading.textContent = title;
      panel.append(heading,...labels);
      const footer = content.querySelector('.modal-footer');
      const reset = content.querySelector('#quick_reset');
      for (const [label,action,primary] of options) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = primary ? 'btn btn-primary' : 'btn btn-default';
        b.textContent = label;
        b.onclick = () => {
          form.inert = footer.inert = false;
          if (reset) reset.inert = false;
          panel.remove();
          action?.();
        };
        panel.append(b);
      }
      form.inert = footer.inert = true;
      if (reset) reset.inert = true;
      form.before(panel);
      panel.scrollIntoView({block:'nearest'});
    }
    // An uncounted Passage hides both fields and omits them from Preview.
    if (message.kind==='passage' && !message.values.count_mode && !read(find('count_mode'))) {
      const {concentration,viability_pct,...rest} = message.values;
      if (concentration!=null || viability_pct!=null) {
        const details = ['Counter reading',concentration!=null && cultrCounts.formatInput(concentration)+' cells/mL',
          viability_pct!=null && 'Viability '+viability_pct+'%'].filter(Boolean);
        const resume = values => () => fill({...message,values},notice);
        return decide(details.join(' · '),[
          ['Live',resume({count_mode:'live',...message.values})],
          ['Total',resume({count_mode:'total',...message.values})],
          ['Skip count',resume(rest)]
        ]);
      }
    }
    const changes = [];
    for (const [id,value] of Object.entries(message.values)) {
      const el = find(id);
      if (!el || el.disabled) return notice('Check the fields for this record. No values entered.');
      const before = read(el);
      if (before===value) continue;
      const saved = (form.dataset.recordKind==='edit' || el.closest('[data-copied]') || form.dataset.continuesDraft)
        && before!=null && before!=='';
      const conflict = saved || tab().touched.has(id) || tab().filled.has(id) || el.validity?.badInput;
      changes.push({id,el,before,value,conflict});
    }
    const apply = rows => {
      if (!valid() || rows.some(r=>find(r.id)!==r.el || read(r.el)!==r.before)) return stale();
      if (!rows.length) return;
      state.applying = true;
      try {
        tab().assisted = true;
        report();
        for (const row of rows) write(row);
        if (form.refreshQuick) form.refreshQuick();
        else {
          const save = content.querySelector('#save_record');
          if (content.querySelector('#preview') && form.dataset.recordKind!=='edit') save.hidden = true;
          else save.textContent = 'Preview';
        }
      } finally { state.applying = false; }
    };
    // A different method can hide a manually entered amount. Treat the
    // method and its new amount as one choice, including the destination.
    for (const row of changes) {
      const dest = row.el.closest('.destination');
      if (dest) {
        const prefix = row.id.match(/^dest_\d+_/)[0];
        row.destination = find(prefix+'label').value || message.values[prefix+'label'] || 'Destination '+prefix.split('_')[1];
      }
      if (row.id==='count_mode' || /^dest_\d+_mode$/.test(row.id)) {
        const scope = dest || form.querySelector('#collection_section');
        const amounts = dest ? '[id$="_cells"],[id$="_ratio"],[id$="_density"],[id$="_area"]' : '#concentration,#viability_pct';
        const related = changes.filter(r=>scope.contains(r.el) && r.el.matches(amounts));
        if ([...scope.querySelectorAll(amounts)].some(el=>el.value) || related.some(r=>r.conflict)) row.conflict = true;
        if (row.conflict) for (const r of related) r.parent = row;
      }
    }
    // A reading or Feed changes a standalone note into part of that record.
    const keep = find('keep_note');
    if (keep?.checked) {
      const related = changes.filter(r=>!['performed_day','performed_clock','note'].includes(r.id));
      if (related.length) {
        const row = {id:'keep_note',el:keep,before:true,value:false,conflict:true};
        for (const r of related) r.parent = row;
        changes.unshift(row);
      }
    }
    apply(changes.filter(r=>!r.conflict && !r.parent));
    const conflicts = changes.filter(r=>r.conflict && !r.parent);
    if (!conflicts.length) return;
    const labels = conflicts.map(row=>{
      const label = document.createElement('label');
      const check = row.check = document.createElement('input');
      check.type = 'checkbox';
      check.checked = true;
      const text = document.createElement('span');
      const describe = r => {
        const name = r.id==='keep_note' ? 'Keep as note' :
          r.el.closest('.shiny-input-container,.confluence-field')?.querySelector('.control-label')?.textContent ||
          r.id.replaceAll('_',' ');
        const show = v => r.el.querySelector('option[value="'+CSS.escape(String(v))+'"]')?.textContent ||
          (v==null || v==='' ? '(empty)' : typeof v==='boolean' ? (v?'Yes':'No') : String(v));
        return name.trim().replace(/\s+/g,' ')+' · '+show(r.before)+' → '+show(r.value);
      };
      text.textContent = (row.destination ? row.destination+' · ' : '') +
        [row,...changes.filter(r=>r.parent===row)].map(describe).join('\n');
      label.append(check,text);
      return label;
    });
    decide('Replace existing values?',[
      ['Keep existing'],
      ['Apply selected',()=>apply(changes.filter(r=>(r.parent || r).check?.checked)),true]
    ],labels);
  }
}
