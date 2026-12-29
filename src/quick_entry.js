// One form edits the drafts on this page. Navigation never writes to SQLite.
// Send one snapshot on Save, including exact readings and the displayed day.
$(document).on('shiny:bound', '.quick-entry #confluence_pct', function () {
  const form = this.closest('.quick-entry');
  const {groups, items, today} = JSON.parse(form.dataset.quick);
  const modal = form.closest('.modal-content');
  const find = selector => modal.querySelector(selector);
  const save = find('#save_record'), reset = find('#quick_reset');
  const prev = find('#quick_prev'), next = find('#quick_next');
  const date = find('#performed_day input'), time = find('#performed_mode');
  const hint = find('.quick-scheduled');
  const slider = this, feed = find('#quick_feed'), details = find('.quick-details');
  feed.addEventListener('input',()=>foldSection(find('.quick-feed-fields')));
  const number = find('.confluence-number'), keepNote = find('#keep_note');
  const refreshGuide = bindAreaGuide(form,number);
  const live = find('#live_cells_ml'), volume = find('#volume_per_vessel_ml'), viability = find('#viability_pct');
  const counts = window.cultrCounts;
  const byId = new Map(items.map(item => [item.id,item]));
  const discard = find('.quick-discard'), cancel = find('#quick_cancel');
  const start = groups.findIndex(g => g.id === form.dataset.start);
  const defaultClock = find('#performed_clock').value;
  const operator = find('#performed_by').value;
  let pos = start, defaultDay = today, saving = false;

  function empty(g,selected) {
    const scheduled = byId.get(g.scheduled);
    const fixed = scheduled?.kind === 'observe' ? scheduled : null;
    return {
      id:g.id, quick_feed:false, washed:false, medium:g.medium || '', note:'',
      performed_by:operator, performed_clock:defaultClock, performed_mode:'day',
      keep_note:false, confluence_pct:null, live_cells_ml:null, viability_pct:null, volume_per_vessel_ml:g.volume,
      feed_link:selected?.feed || '', observe_link:fixed?.id || selected?.observe || '', more:false
    };
  }
  const drafts = groups.map(g => empty(g,g.selected));
  drafts[start].quick_feed = feed.checked;
  if (feed.checked && groups[start].scheduled) drafts[start].feed_link = groups[start].scheduled;
  // Feed is ready to save on open, even before the user edits anything.
  const baseline = d => ({...d,performed_day:today});
  const initial = drafts.map(baseline);
  const reading = d => d.confluence_pct != null || d.live_cells_ml != null;
  const readingText = (pct,live) => live == null ? pct+'%' : counts.format(live)+' live cells/mL';
  const missingLive = d => d.viability_pct != null && d.live_cells_ml == null;
  const badCount = d => missingLive(d) ||
    (d.live_cells_ml != null && (!Number.isFinite(d.live_cells_ml) || d.live_cells_ml<0));
  const ready = d => !badCount(d) && (reading(d) || d.quick_feed || d.keep_note);
  const incomplete = d => badCount(d) || (!ready(d) && d.note.trim() !== '');
  const changed = d => ready(d) || incomplete(d);
  const tabs = form.querySelectorAll('.quick-tabs button');
  tabs.forEach((button,i) => {
    const g = groups[i];
    const count = items.filter(item => item.group === g.id && item.day === today).length;
    if (count) {
      const badge = document.createElement('small');
      badge.textContent = count+' today';
      button.append(' ',badge);
    }
    button.append(document.createElement('span'),document.createElement('time'));
    button.onclick = () => move(i);
  });

  const links = ['observe','feed'].map(kind => {
    const area = find('.quick-link[data-kind='+kind+']');
    const other = find('#quick_'+kind+'_link');
    const check = area.querySelector('input'), select = area.querySelector('select');
    const choices = area.querySelector('.quick-choices'), header = area.querySelector('.quick-link-head');
    const observe = kind === 'observe', key = kind+'_link';
    const active = observe ? reading : d => d.quick_feed;
    let due = [], fixed = false;
    function choose(id) {
      const d = drafts[pos];
      d[key] = id;
      if (id) d.performed_day ??= defaultDay;
    }
    check.oninput = () => choose(check.checked ? due[0].id : '');
    select.oninput = other.oninput = event => choose(event.target.value);
    function tile(id,label,detail) {
      const button = document.createElement('button');
      button.type = 'button';
      button.dataset.plan = id;
      button.textContent = label;
      if (detail) {
        const small = document.createElement('small');
        small.textContent = detail;
        button.append(small);
      }
      button.onclick = () => {
        choose(id);
        update();
      };
      return button;
    }
    function prepare(matches,scheduled,day) {
      const g = groups[pos];
      fixed = observe && scheduled?.kind === kind;
      const options = matches.filter(i => i.kind === kind);
      due = options.filter(i => i.group === g.id && i.day === day);
      const action = observe ? 'Observation' : 'Feed';
      const option = i => new Option(i.label,i.id);
      const extra = options.filter(i => !due.includes(i));
      other.replaceChildren(new Option('Other dates or unassigned…',''),...extra.map(option));
      const single = due.length===1;
      check.parentElement.hidden = !single;
      check.nextElementSibling.textContent = 'Complete '+(day===today?'today’s ':'')+action.toLowerCase()+' · '+g.label;
      const useTiles = observe && due.length>0 && !single && due.length<=3;
      select.hidden = !due.length || single || useTiles;
      choices.hidden = !useTiles;
      select.replaceChildren(new Option('No link',''),...due.map(option));
      if (useTiles) {
        const buttons = due.map(i => {
          const sameTime = due.filter(j => j.time===i.time);
          const title = i.time || 'Any time';
          const plan = sameTime.length>1 ? i.plan || '' : '';
          return tile(i.id,title,[plan,i.short].filter(Boolean).join(' · '));
        });
        choices.replaceChildren(tile('','No link'),...buttons);
      }
    }
    function sync() {
      const d = drafts[pos], id = d[key];
      const match = due.some(i => i.id === id);
      const hidden = d.keep_note || fixed || (observe ? d.quick_feed && !reading(d) : !d.quick_feed);
      const outside = id && !match;
      const showOutside = outside && id!==groups[pos].scheduled;
      area.hidden = hidden || (!due.length && !showOutside);
      other.parentElement.hidden = hidden || other.options.length<=1;
      other.value = outside ? id : '';
      other.options[0].textContent = outside ? 'No link' : 'Other dates or unassigned…';
      check.checked = match;
      if (!select.hidden) {
        if (!outside && select.options.length>due.length+1) select.remove(due.length+1);
        if (outside && select.value!==id) select.options[due.length+1] = new Option(other.selectedOptions[0].text,id);
        select.value = id;
      }
      for (const b of choices.children) b.setAttribute('aria-pressed',String(b.dataset.plan===id));
      header.hidden = !showOutside && !check.parentElement.hidden;
      header.textContent = showOutside ? byId.get(id).label :
        (date.value===today?'Today':date.value)+' · '+(observe?'Observation':'Feed');
    }
    return {prepare,sync,other,selected:d => active(d) && d[key]};
  });

  function refreshScheduledDate() {
    const scheduled = byId.get(groups[pos].scheduled);
    if (scheduled) {
      const kind = scheduled.kind==='observe' ? 'Observation' : 'Feed';
      showPlanDate(hint,scheduled,date.value,[kind,scheduled.plan,scheduled.short].filter(Boolean).join(' · '));
    }
  }
  function configurePlans() {
    const g = groups[pos], day = date.value;
    const scheduled = byId.get(g.scheduled);
    const matches = items.filter(i => !i.group || i.group === g.id);
    for (const link of links) link.prepare(matches,scheduled,day);
  }
  const textKeys = ['medium','note','performed_by','performed_clock'];
  const invalidReading = () => [number,live,viability,volume].find(field => !field.disabled && !field.validity.valid);
  function capture() {
    const d = drafts[pos];
    d.quick_feed = feed.checked;
    d.washed = find('#washed').checked;
    d.confluence_pct = !slider.disabled && slider.hasAttribute('data-chosen') ? Number(slider.dataset.chosen) : null;
    d.live_cells_ml = live.disabled ? null : counts.parse(live);
    d.viability_pct = viability.disabled || viability.value === '' ? null : viability.valueAsNumber;
    d.volume_per_vessel_ml = volume.disabled || volume.value === '' ? null : volume.valueAsNumber;
    d.performed_mode = time.open ? 'pick' : 'day';
    d.more = details.open;
    for (const key of textKeys) d[key] = find('#'+key).value;
    const partialVolume = d.volume_per_vessel_ml != null && d.volume_per_vessel_ml!==groups[pos].volume;
    const noteOnly = d.note.trim() && !d.quick_feed && !reading(d) && !badCount(d) && !partialVolume && !invalidReading();
    find('.quick-note').hidden = !noteOnly;
    if (!noteOnly) keepNote.checked = false;
    d.keep_note = keepNote.checked;
    // Merely visiting a blank panel must not pin it to an earlier default.
    if (changed(d) || time.open) d.performed_day ??= defaultDay;
    return d;
  }
  function update() {
    if (form.switchingTab || saving) return;
    const d = capture();
    refreshGuide();
    const count = drafts.filter(ready).length;
    const problem = drafts.findIndex(incomplete);
    const scheduled = groups[pos].scheduled;
    reset.disabled = !changed(d) && d.volume_per_vessel_ml===groups[pos].volume &&
      !viability.validity.badInput && !volume.validity.badInput &&
      !d.feed_link && (!d.observe_link || d.observe_link===scheduled) &&
      !time.open && date.value === defaultDay &&
      d.performed_by === operator;
    find('.quick-feed-fields').hidden = !d.quick_feed;
    const feedOnly = d.quick_feed && !reading(d);
    const fixed = byId.get(scheduled);
    hint.hidden = !fixed || (fixed.kind==='feed' ? !d.quick_feed || d.feed_link!==fixed.id : feedOnly || d.keep_note);
    refreshPreviousDay();
    for (const link of links) link.sync();
    if (prev) {
      const mixed = new Set(drafts.filter(ready).map(row => row.performed_day)).size>1;
      drafts.forEach((row,i) => {
        const tab = tabs[i];
        tab.setAttribute('aria-current',String(i===pos));
        tab.classList.toggle('has-entry',ready(row));
        const value = reading(row) && !badCount(row) ? readingText(row.confluence_pct,row.live_cells_ml) : '';
        tab.querySelector('span').textContent = incomplete(row) ? 'Check' :
          [value,row.quick_feed ? 'Feed' : '',row.keep_note ? 'Note' : ''].filter(Boolean).join(' + ') || '—';
        tab.querySelector('time').textContent = mixed && ready(row) ? row.performed_day.slice(5).replace('-','/') : '';
      });
      const check = drafts.filter(incomplete).length;
      find('.quick-summary').textContent = count+' ready · '+
        (check ? check+' to check · ' : '')+(groups.length-count-check)+' blank';
    }
    save.disabled = !count && problem<0;
    save.textContent = problem>=0 ? 'Check '+groups[problem].label :
      form.draft?.assisted ? 'Preview' :
      count>1 ? 'Save '+count+' groups' :
      d.keep_note ? 'Save note' :
      count && ready(d) ? (d.quick_feed ? (reading(d) ? 'Save observation & feed' : 'Save feed') : 'Save observation') :
      count ? 'Save 1 group' : 'Save';
  }

  function show(i) {
    form.switchingTab = true;
    form.querySelectorAll('.folding').forEach(el=>el.classList.remove('folding'));
    pos = i;
    const g = groups[i], d = drafts[i];
    form.dataset.groupId = g.id;
    find('.quick-nav strong').textContent = g.label;
    find('.quick-context').textContent = g.context;
    find('.quick-previous').textContent = g.previous ?
      'Last · '+readingText(g.lastPct,g.lastLive)+' · '+g.previous : 'No previous observation';
    find('.quick-feed small').textContent = g.lastFeed;
    if (prev) {
      prev.disabled = i===0;
      next.disabled = i===groups.length-1;
      find('.quick-nav small').textContent = (i+1)+' / '+groups.length;
    }
    const day = d.performed_day ?? defaultDay;
    if (date.value !== day) setPerformedDay(day);
    time.open = d.performed_mode === 'pick';
    details.open = d.more;
    feed.checked = d.quick_feed;
    keepNote.checked = d.keep_note;
    find('#washed').checked = d.washed;
    for (const key of textKeys) find('#'+key).value = d[key];
    showMediaForLine(form,g.line);
    $(find('#performed_clock')).trigger('change');
    find('.confluence-field').hidden = slider.disabled = number.disabled = g.suspension;
    find('.suspension-reading').hidden = live.disabled = viability.disabled = volume.disabled = !g.suspension;
    live.value = d.live_cells_ml == null ? '' : counts.formatInput(d.live_cells_ml);
    viability.value = d.viability_pct ?? '';
    volume.value = d.volume_per_vessel_ml ?? '';
    live.setCustomValidity('');
    $(slider).trigger('quickvalue',[d.confluence_pct]);
    refreshScheduledDate();
    configurePlans();
    find('#record-error')?.remove();
    form.querySelector('.record-error-field')?.classList.remove('record-error-field');
    form.switchingTab = false;
    form.draft?.switchTab();
    update();
    if (prev) tabs[i].scrollIntoView({block:'nearest',inline:'center'});
    modal.querySelector('.modal-body').scrollTop = 0;
  }
  function move(i) {
    if (saving || pos===i) return;
    if (!checkCalendarDate(date)) {showInvalidField(date);return;}
    // Native number controls lose malformed input when copied into a draft.
    const field = invalidReading();
    if (field) {showInvalidField(field);return;}
    capture();
    show(i);
    if (prev) window.cultrFeedback.mark(tabs[i],'step');
  }
  function focusReading() {
    const input = groups[pos].suspension ? live : number;
    input.focus({preventScroll:true});
    input.select();
  }
  if (prev) {
    prev.onclick = () => move(pos-1);
    next.onclick = () => move(pos+1);
  }
  for (const field of [number,live,viability]) field.addEventListener('keydown',e => {
    if (e.key!=='Enter' || e.isComposing) return;
    e.preventDefault();
    if (e.repeat || !field.reportValidity()) return;
    if (!next || next.disabled) {field.blur();return;}
    const target = pos+1;
    move(target);
    if (pos===target) focusReading();
  });
  reset.onclick = () => {
    form.draft?.reset();
    drafts[pos] = empty(groups[pos]);
    initial[pos] = baseline(drafts[pos]);
    show(pos);
  };
  function needsDiscard(d,i) {
    const before = initial[i];
    if (i===pos && (invalidReading() || date.value!==(d.performed_day ?? defaultDay))) return true;
    return Object.keys(before).some(key => key!=='more' && (key==='performed_day'
      ? (d[key] ?? today)!==before[key] : d[key]!==before[key]));
  }
  form.hasUnsavedEntries = () => {
    capture();
    return drafts.some(needsDiscard);
  };
  cancel.addEventListener('click',event => {
    if (form.hasUnsavedEntries()) {
      event.stopPropagation();
      discard.hidden = false;
    }
  });
  find('#quick_keep').onclick = () => { discard.hidden = true; };
  function problemAt(i,message,field) {
    if (i>=0 && i!==pos) show(i);
    find('#record-error')?.remove();
    const error = document.createElement('div');
    error.id = 'record-error';
    error.className = 'alert shiny-notification shiny-notification-error';
    error.setAttribute('role','alert');
    const close = document.createElement('button');
    close.type = 'button';
    close.className = 'close';
    close.setAttribute('aria-label','Dismiss error');
    close.textContent = '×';
    close.onclick = () => error.remove();
    error.append(close,message);
    find('.modal-footer').before(error);
    if (field) showRecordError(form,{field});
  }
  form.refreshQuick = update;
  form.hasQuickGroup = id => groups.some(g=>g.id===id);
  form.selectQuickGroup = id => {
    const index = groups.findIndex(g=>g.id===id);
    if (index>=0) move(index);
  };
  form.finishQuick = ({id,message,field}) => {
    saving = false;
    modal.inert = false;
    if (message) problemAt(groups.findIndex(g => g.id===id),message,field);
    update();
  };
  save.onclick = () => {
    if (saving) return;
    capture();
    const bad = drafts.findIndex(incomplete);
    if (bad>=0) {
      if (missingLive(drafts[bad])) return problemAt(bad,'Enter live cells/mL or clear viability.','live_cells_ml');
      if (bad!==pos) show(bad);
      if (find('.quick-note').hidden) return problemAt(bad,'Check the reading or reset this group.','live_cells_ml');
      return problemAt(bad,'Choose Keep as note, enter a reading or select Feed.','keep_note');
    }
    const entries = drafts.filter(ready);
    if (!entries.length) return;
    // Unassigned items are offered to every group, but can be completed only once.
    const selected = new Map();
    for (const [i,d] of drafts.entries()) {
      for (const link of links) {
        const id = link.selected(d);
        if (!id) continue;
        if (selected.has(id)) {
          problemAt(i,'This item is already selected for '+selected.get(id)+'. Choose another item or save without linking.');
          showInvalidField(link.other,false);
          return;
        }
        selected.set(id,groups[i].label);
      }
    }
    saving = true;
    modal.inert = true;
    save.disabled = true;
    Shiny.setInputValue('quick_save',{token:form.dataset.formToken,entries},{priority:'event'});
  };
  $(form).on('change input toggle',function (e) {
    if (form.switchingTab || saving) return;
    if (e.type==='input') find('#record-error')?.remove();
    // Plan checkboxes and selects already refreshed on the bubbling input event.
    if (e.type==='change' && e.target.closest('.quick-link,.quick-other')) return;
    // Keep Use date available even while the typed day is incomplete.
    if (e.target===date) refreshScheduledDate();
    if (e.target===date && e.type==='change' && checkCalendarDate(date)) {
      const d = drafts[pos];
      const previous = d.performed_day ?? defaultDay;
      d.performed_day = date.value;
      // A suggested date only edits this entry. Keep the operator's links,
      // including ones that now appear under Other dates.
      if (!form.draft?.applying) {
        defaultDay = date.value;
        if (date.value !== previous) for (const kind of ['observe','feed']) {
          const key = kind+'_link', group = groups[pos];
          if (d[key]!==group.scheduled && d[key]!==group.selected?.[kind]) d[key] = '';
        }
      }
      if (date.value !== previous) configurePlans();
    }
    update();
  });
  $(form).on('click','.confluence-slider',update);
  show(start);
  if (!form.hasAttribute('data-focus-reading')) return;
  // Record now can mount the form while the native plan dialog still owns focus.
  function focusInitialReading() {
    if (pos===start && !changed(drafts[start]) && document.activeElement===form.closest('#shiny-modal') &&
        matchMedia('(min-width:721px) and (pointer:fine)').matches) focusReading();
  }
  const plan = document.querySelector('#plan_dialog[open]');
  if (plan) plan.addEventListener('close',focusInitialReading,{once:true});
  else focusInitialReading();
});
