// One form edits the drafts on this page. Navigation never writes to SQLite.
// Send one snapshot on Save, including exact readings and the displayed day.
$(document).on('shiny:bound', '.quick-entry #confluence_pct', function () {
  const form = this.closest('.quick-entry');
  const {groups, items, today, explicit} = JSON.parse(form.dataset.quick);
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

  // null follows the performed day. An empty string is a deliberate No link,
  // including operations left unchecked when opening a form from Ask Cultr.
  const automatic = explicit ? '' : null;
  function empty(g,selected) {
    const scheduled = byId.get(g.scheduled);
    const fixed = scheduled?.kind === 'observe' ? scheduled : null;
    return {
      id:g.id, quick_feed:false, washed:false, medium:g.medium || '', note:'',
      performed_by:operator, performed_clock:defaultClock, performed_mode:'day',
      keep_note:false, confluence_pct:null, live_cells_ml:null, viability_pct:null, volume_per_vessel_ml:g.volume,
      feed_link:selected?.feed ?? automatic, observe_link:fixed?.id ?? selected?.observe ?? automatic, more:false
    };
  }
  const drafts = groups.map(g => empty(g,g.selected));
  drafts[start].quick_feed = feed.checked;
  if (feed.checked && byId.get(groups[start].scheduled)?.kind==='feed') drafts[start].feed_link = groups[start].scheduled;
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

  const kinds = ['observe','feed'];
  const review = find('#quick_link_review'), toggle = find('#quick_link_count');
  const inline = kind => find('#quick_'+kind+'_link').parentElement;
  const active = (d,kind) => kind==='observe' ? reading(d) : d.quick_feed;
  const chosen = (d,kind) => d[kind+'_link'] ??
    window.cultrPlanMatch(items,d.id,kind,d.performed_day ?? defaultDay);
  const plans = groups.flatMap((g,i) => kinds.map(kind => ({
    i,kind,g,options:items.filter(item => item.kind===kind && (!item.group || item.group===g.id)),
    title:kind==='observe' ? 'Observation' : 'Feed',
    fixed:kind==='observe' && byId.get(g.scheduled)?.kind===kind
  }))).filter(plan => plan.options.length);
  function picker(area,plan,d,item) {
    const {kind,g,options,fixed,title} = plan;
    const select = area.querySelector('select'), day = d.performed_day ?? defaultDay;
    if (area.dataset.group!==g.id || area.dataset.day!==day) {
      area.dataset.group = g.id;
      area.dataset.day = day;
      select.setAttribute('aria-label','Link '+title.toLowerCase()+' · '+g.label);
      select.hidden = fixed;
      // A separate initial option lets the operator explicitly keep a
      // suggestion or choose No link even when there is no automatic pick.
      const suggested = new Option('Link to plan…','auto');
      suggested.hidden = suggested.disabled = true;
      const due = window.cultrSameDayPlans(options,g.id,kind,day);
      const ordered = [...due,...options.filter(i => !due.includes(i))];
      select.replaceChildren(suggested,new Option('No link',''),...ordered.map(i=>new Option(i.label,i.id)));
      select.oninput = () => {
        const row = drafts[plan.i];
        row[kind+'_link'] = select.value;
        if (select.value) row.performed_day ??= defaultDay;
      };
    }
    const intent = d[kind+'_link'];
    select.options[0].textContent = item?.label || 'Link to plan…';
    select.value = intent ?? 'auto';
    area.dataset.plan = item?.id || '';
    area.title = item?.label || 'Choose a plan item';
    const caption = item ? [active(d,kind) ? 'Linked' : 'Planned',item.time].filter(Boolean).join(' ') :
      intent==='' ? 'No link' : options.filter(i=>i.day===day && i.group===g.id).length>1 ? 'Link time' : 'Link to plan';
    area.firstElementChild.setAttribute('aria-hidden',String(!fixed));
    area.firstElementChild.textContent = caption;
  }
  function setDraftDay(i,day) {
    drafts[i].performed_day = day;
    if (form.draft?.applying) return; // An assisted date applies only to this draft.
    // If review changes another group, refresh an untouched date without
    // pinning the visible draft or marking its date as a manual edit.
    const followsDefault = drafts[pos].performed_day == null && date.value===defaultDay;
    defaultDay = day;
    if (followsDefault && date.value!==day) {
      form.switchingTab = true;
      setPerformedDay(day);
      form.switchingTab = false;
    }
  }
  function reviewRow(plan) {
    const row = document.createElement('div'), label = document.createElement('span');
    const area = inline(plan.kind).cloneNode(false);
    area.append(document.createElement('span'),document.createElement('select'));
    delete area.dataset.group;
    area.hidden = false;
    const detail = document.createElement('small');
    const use = document.createElement('button');
    use.type = 'button';
    use.className = 'group-link';
    use.textContent = 'Use date';
    use.onclick = () => {
      const day = byId.get(chosen(drafts[plan.i],plan.kind)).day;
      if (plan.i===pos) setPerformedDay(day);
      else {
        setDraftDay(plan.i,day);
        form.draft?.touch('performed_day',plan.g.id);
        update();
      }
    };
    row.append(label,area,detail,use);
    review.append(row);
    return {row,label,area,detail,use};
  }
  const secondHint = hint.cloneNode(true);
  secondHint.classList.remove('quick-scheduled');
  hint.before(secondHint);
  function syncPlans() {
    const dates = [], linked = new Set(), reviewDays = new Map();
    let offered = 0;
    for (const kind of kinds) inline(kind).hidden = true;
    for (const plan of plans) {
      const {i,kind,g,title} = plan, d = drafts[i];
      const included = ready(d) && active(d,kind) && (i!==pos || !invalidReading());
      const item = byId.get(chosen(d,kind));
      if (i===pos && !d.keep_note && (kind==='observe' ? !d.quick_feed || reading(d) : d.quick_feed)) {
        const area = inline(kind);
        area.hidden = false;
        picker(area,plan,d,item);
        if (item && (item.id===g.scheduled || item.day && item.day!==date.value))
          dates.push({item,title});
      }
      if (included) {
        offered++;
        if (item) linked.add(item.id);
      }
      if (review.hidden) continue;
      if (plan.view) plan.view.row.hidden = !included;
      if (!included) continue;
      const view = plan.view ??= reviewRow(plan);
      view.label.textContent = g.label+' · '+title+' · '+d.performed_day;
      picker(view.area,plan,d,item);
      view.detail.textContent = item?.label || '';
      view.detail.hidden = !item;
      // Observation and Feed share a performed day within each group.
      view.use.hidden = !item?.day || item.day===d.performed_day || reviewDays.get(i)===item.day;
      if (!view.use.hidden) reviewDays.set(i,item.day);
    }
    for (const [index,el] of [hint,secondHint].entries()) {
      const selected = dates[index];
      el.hidden = !selected;
      if (selected) {
        const {item,title} = selected;
        showPlanDate(el,item,date.value,[title,item.plan,item.short].filter(Boolean).join(' · '));
        if (index===1 && item.day===dates[0].item.day) el.querySelector('button').hidden = true;
      }
    }
    toggle.hidden = !offered;
    if (!offered) review.hidden = true;
    toggle.setAttribute('aria-expanded',String(!review.hidden));
    toggle.textContent = linked.size+' linked';
    refreshPreviousDay();
  }
  toggle.onclick = () => {
    review.hidden = !review.hidden;
    syncPlans();
    if (!review.hidden) review.scrollIntoView({block:'nearest'});
  };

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
      d.feed_link===automatic && (d.observe_link===automatic || d.observe_link===scheduled) &&
      !time.open && date.value === defaultDay &&
      d.performed_by === operator;
    find('.quick-feed-fields').hidden = !d.quick_feed;
    syncPlans();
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
    const entries = drafts.filter(ready).map(d => ({...d,
      observe_link:reading(d) ? chosen(d,'observe') : '', feed_link:d.quick_feed ? chosen(d,'feed') : '',
      observe_opt_out:d.observe_link==='', feed_opt_out:d.feed_link===''
    }));
    if (!entries.length) return;
    // Unassigned items are offered to every group, but can be completed only once.
    const selected = new Map();
    for (const d of entries) {
      for (const kind of kinds) {
        const id = d[kind+'_link'];
        if (!id) continue;
        if (selected.has(id)) {
          problemAt(groups.findIndex(g=>g.id===d.id),'This item is already selected for '+selected.get(id)+'. Choose another item or save without linking.');
          showInvalidField(inline(kind).querySelector('select'),false);
          return;
        }
        selected.set(id,groups.find(g=>g.id===d.id).label);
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
    if (e.type==='change' && e.target.closest('.quick-link')) return;
    if (e.target===date && e.type==='change' && checkCalendarDate(date)) setDraftDay(pos,date.value);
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
