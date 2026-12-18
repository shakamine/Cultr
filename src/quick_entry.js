// One form edits the drafts on this page. Navigation never writes to SQLite.
// Send one snapshot on Save, including exact readings and the displayed day.
$(document).on('shiny:bound', '.quick-entry #confluence_pct', function () {
  const form = this.closest('.quick-entry');
  const {groups, items, token, today} = JSON.parse(form.dataset.quick);
  const modal = form.closest('.modal-content');
  const find = selector => modal.querySelector(selector);
  const save = find('#save_record'), reset = find('#quick_reset');
  const prev = find('#quick_prev'), next = find('#quick_next');
  const date = find('#performed_day input'), time = find('#performed_mode');
  const slider = this, feed = find('#quick_feed'), details = find('.quick-details');
  const number = find('.confluence-number'), sampled = find('#sampled_quantity');
  const live = find('#live_cells_ml'), volume = find('#volume_per_vessel_ml'), viability = find('#viability_pct');
  const counts = window.cultrCounts;
  const byId = new Map(items.map(item => [item.id,item]));
  const discard = find('.quick-discard'), cancel = find('#quick_cancel');
  const start = groups.findIndex(g => g.id === form.dataset.start);
  const defaultClock = find('#performed_clock').value;
  const operator = find('#performed_by').value;
  let pos = start, defaultDay = today, switching = false, saving = false;

  function empty(g) {
    const scheduled = byId.get(g.scheduled);
    const fixed = scheduled?.kind === 'observe' ? scheduled : null;
    return {
      id:g.id, quick_feed:false, washed:false, medium:g.medium || '', note:'',
      performed_by:operator, performed_clock:defaultClock, performed_mode:'day',
      scope:'representative', value_basis:'estimate', sampled_quantity:fixed?.count ?? null,
      manualCount:false, confluence_pct:null, live_cells_ml:null, viability_pct:null, volume_per_vessel_ml:g.volume,
      feed_link:'', observe_link:fixed?.id || '', more:false
    };
  }
  const drafts = groups.map(empty);
  drafts[start].quick_feed = feed.checked;
  if (feed.checked && groups[start].scheduled) drafts[start].feed_link = groups[start].scheduled;
  // Feed is ready to save on open, even before the user edits anything.
  const initialFeed = feed.checked ? {...drafts[start], performed_day:today} : null;
  const reading = d => d.confluence_pct != null || d.live_cells_ml != null;
  const readingText = (pct,live) => live == null ? pct+'%' : counts.format(live)+' live cells/mL';
  const missingLive = d => d.viability_pct != null && d.live_cells_ml == null;
  const badCount = d => missingLive(d) ||
    (d.live_cells_ml != null && (!Number.isFinite(d.live_cells_ml) || d.live_cells_ml<0));
  const ready = d => !badCount(d) && (reading(d) || d.quick_feed);
  const incomplete = d => badCount(d) || (!ready(d) && (d.note.trim() !== '' || (d.manualCount && d.sampled_quantity != null)));
  const changed = d => ready(d) || incomplete(d);
  const tabs = groups.map((g,i) => {
    if (!prev) return;
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = g.label;
    const count = items.filter(item => item.group === g.id && item.day === today).length;
    if (count) {
      const badge = document.createElement('small');
      badge.textContent = count+' today';
      button.append(' ',badge);
    }
    button.append(document.createElement('span'),document.createElement('time'));
    button.onclick = () => move(i);
    find('.quick-tabs').append(button);
    return button;
  });

  // The link is the single source of planned quantities. Browsing a draft
  // never re-applies a planned count over an actual count entered by hand.
  function linkObservation(d,id) {
    if (id === d.observe_link) return;
    d.observe_link = id;
    const count = byId.get(id)?.count;
    if (count != null || !d.manualCount) {
      d.manualCount = false;
      d.sampled_quantity = count ?? null;
      sampled.value = d.sampled_quantity ?? '';
    }
  }
  function observedCount(d,planned) {
    const actual = d.sampled_quantity;
    const difference = planned && planned!==actual ? ' · Planned '+planned : '';
    return 'Observed '+(actual??'—')+difference;
  }
  sampled.oninput = () => {drafts[pos].manualCount = true;};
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
      if (observe) linkObservation(d,id);
      else d.feed_link = id;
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
      const amount = i => i.count ? i.count+' '+(i.count===1 ? g.unit : g.units) : '';
      const option = i => new Option([i.label,amount(i)].filter(Boolean).join(' · '),i.id);
      const extra = options.filter(i => !due.includes(i));
      other.replaceChildren(new Option('Other dates or unassigned…',''),...extra.map(option));
      const single = due.length===1 && !due[0].count;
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
          const id = sameTime.some(j => j!==i && j.plan===i.plan) ? i.id.slice(0,8) : '';
          return tile(i.id,title,[amount(i),plan,id].filter(Boolean).join(' · '));
        });
        choices.replaceChildren(tile('','No link'),...buttons);
      }
    }
    function sync() {
      const d = drafts[pos], id = d[key];
      const match = due.some(i => i.id === id);
      const hidden = fixed || (observe ? d.quick_feed && !reading(d) : !d.quick_feed);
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
      const qty = byId.get(id)?.count;
      const result = observe && (qty || d.sampled_quantity!=null || due.some(i=>i.count)) ?
        observedCount(d,qty) : '';
      header.hidden = !showOutside && !check.parentElement.hidden && !result;
      header.querySelector('strong').textContent = showOutside ? byId.get(id).label :
        (date.value===today?'Today':date.value)+' · '+(observe?'Observation':'Feed');
      header.querySelector('small').textContent = result;
    }
    return {prepare,sync,other,selected:d => active(d) && d[key]};
  });

  function configurePlans() {
    const g = groups[pos], day = date.value;
    const scheduled = byId.get(g.scheduled);
    const hint = find('.quick-scheduled');
    hint.hidden = !scheduled;
    if (scheduled) {
      hint.querySelector('span').textContent = 'Planned · '+scheduled.label;
      const use = hint.querySelector('button');
      use.hidden = !scheduled.day || scheduled.day === day;
      use.dataset.performedDay = scheduled.day || '';
    }
    const matches = items.filter(i => !i.group || i.group === g.id);
    for (const link of links) link.prepare(matches,scheduled,day);
  }
  const textKeys = ['medium','note','performed_by','performed_clock','scope','value_basis'];
  function capture() {
    const d = drafts[pos];
    d.quick_feed = feed.checked;
    d.washed = find('#washed').checked;
    d.confluence_pct = !slider.disabled && slider.hasAttribute('data-chosen') ? Number(slider.dataset.chosen) : null;
    d.live_cells_ml = live.disabled ? null : counts.parse(live);
    d.viability_pct = viability.disabled || viability.value === '' ? null : viability.valueAsNumber;
    d.volume_per_vessel_ml = volume.disabled || volume.value === '' ? null : volume.valueAsNumber;
    d.sampled_quantity = sampled.value === '' ? null : sampled.valueAsNumber;
    d.performed_mode = time.open ? 'pick' : 'day';
    d.more = details.open;
    for (const key of textKeys) d[key] = find('#'+key).value;
    // Merely visiting a blank panel must not pin it to an earlier default.
    if (changed(d) || time.open) d.performed_day ??= defaultDay;
    return d;
  }
  function update() {
    if (switching || saving) return;
    const d = capture();
    const count = drafts.filter(ready).length;
    const problem = drafts.findIndex(incomplete);
    const scheduled = groups[pos].scheduled;
    reset.disabled = !changed(d) && d.volume_per_vessel_ml===groups[pos].volume &&
      !viability.validity.badInput && !volume.validity.badInput &&
      !d.manualCount && !d.feed_link && (!d.observe_link || d.observe_link===scheduled) &&
      !time.open && date.value === defaultDay &&
      d.performed_by === operator && d.scope === 'representative' && d.value_basis === 'estimate';
    find('.quick-feed-fields').hidden = !d.quick_feed;
    const feedOnly = d.quick_feed && !reading(d);
    find('.quick-observation').hidden = feedOnly;
    sampled.disabled = feedOnly;
    const fixed = byId.get(scheduled);
    if (fixed?.kind==='feed') {
      find('.quick-scheduled').hidden = !d.quick_feed || d.feed_link!==fixed.id;
    } else if (fixed?.kind==='observe') {
      const actual = fixed.count || d.sampled_quantity!=null ? ' · '+observedCount(d,fixed.count) : '';
      find('.quick-scheduled').hidden = feedOnly;
      find('.quick-scheduled span').textContent = 'Planned · '+fixed.label+actual;
    }
    for (const link of links) link.sync();
    if (prev) {
      const mixed = new Set(drafts.filter(ready).map(row => row.performed_day)).size>1;
      drafts.forEach((row,i) => {
        const tab = tabs[i];
        tab.setAttribute('aria-current',String(i===pos));
        tab.classList.toggle('has-entry',ready(row));
        const value = reading(row) && !badCount(row) ? readingText(row.confluence_pct,row.live_cells_ml) : '';
        tab.querySelector('span').textContent = incomplete(row) ? 'Check' :
          [value,row.quick_feed ? 'Feed' : ''].filter(Boolean).join(' + ') || '—';
        tab.querySelector('time').textContent = mixed && ready(row) ? row.performed_day.slice(5).replace('-','/') : '';
      });
      const check = drafts.filter(incomplete).length;
      find('.quick-summary').textContent = count+' ready · '+
        (check ? check+' to check · ' : '')+(groups.length-count-check)+' blank';
    }
    save.disabled = !count && problem<0;
    save.textContent = problem>=0 ? 'Check '+groups[problem].label :
      count>1 ? 'Save '+count+' groups' :
      count && ready(d) ? (d.quick_feed ? (reading(d) ? 'Save observation & feed' : 'Save feed') : 'Save observation') :
      count ? 'Save 1 group' : 'Save';
  }

  function show(i) {
    switching = true;
    pos = i;
    const g = groups[i], d = drafts[i];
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
    find('#washed').checked = d.washed;
    for (const key of textKeys) find('#'+key).value = d[key];
    showMediaForLine(form,g.line);
    $(find('#performed_clock')).trigger('change');
    sampled.max = g.quantity;
    sampled.value = d.sampled_quantity ?? '';
    find('#sampled_quantity-limit').textContent = 'Max '+g.quantity;
    find('.confluence-field').hidden = slider.disabled = number.disabled = g.suspension;
    find('.suspension-reading').hidden = live.disabled = viability.disabled = volume.disabled = !g.suspension;
    live.value = d.live_cells_ml == null ? '' : counts.formatInput(d.live_cells_ml);
    viability.value = d.viability_pct ?? '';
    volume.value = d.volume_per_vessel_ml ?? '';
    live.setCustomValidity('');
    $(slider).trigger('quickvalue',[d.confluence_pct]);
    configurePlans();
    find('#record-error')?.remove();
    form.querySelector('.record-error-field')?.classList.remove('record-error-field');
    switching = false;
    update();
    if (prev) tabs[i].scrollIntoView({block:'nearest',inline:'center'});
    modal.querySelector('.modal-body').scrollTop = 0;
  }
  function move(i) {
    if (saving || pos===i) return;
    if (!checkCalendarDate(date)) {showInvalidField(date);return;}
    // Native number controls lose malformed input when copied into a draft.
    for (const field of [number,live,volume,viability,sampled]) {
      if (!field.disabled && (field.validity.badInput || (field!==sampled && !field.validity.valid))) {
        showInvalidField(field);return;
      }
    }
    capture();
    show(i);
  }
  if (prev) {
    prev.onclick = () => move(pos-1);
    next.onclick = () => move(pos+1);
    for (const field of [number,live]) field.addEventListener('keydown',e => {
      if (e.key!=='Enter' || e.isComposing) return;
      e.preventDefault();
      if (!field.reportValidity()) return;
      if (next.disabled) {field.blur();return;}
      const target = pos+1;
      move(target);
      if (pos===target) {
        const input = groups[pos].suspension ? live : number;
        input.focus({preventScroll:true});
        input.select();
      }
    });
  }
  reset.onclick = () => {
    drafts[pos] = empty(groups[pos]);
    show(pos);
  };
  function confirmDiscard(confirm) {
    discard.hidden = !confirm;
    save.hidden = cancel.hidden = confirm;
  }
  function needsDiscard(d,i) {
    if (i===pos && viability.validity.badInput) return true;
    if (!changed(d)) return false;
    if (!initialFeed || i!==start) return true;
    // The draft retains the last valid day while a date is being typed.
    if (i===pos && (date.value!==d.performed_day || number.validity.badInput || volume.validity.badInput)) return true;
    return Object.keys(initialFeed).some(key => key!=='more' && d[key]!==initialFeed[key]);
  }
  cancel.addEventListener('click',event => {
    capture();
    if (drafts.some(needsDiscard)) {
      event.stopPropagation();
      confirmDiscard(true);
    }
  });
  find('#quick_keep').onclick = () => confirmDiscard(false);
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
  form.addEventListener('quick-error',event => {
    saving = false;
    modal.inert = false;
    const {id,message,field} = event.detail;
    problemAt(groups.findIndex(g => g.id===id),message,field);
    update();
  });
  save.onclick = () => {
    if (saving) return;
    capture();
    const bad = drafts.findIndex(incomplete);
    if (bad>=0) {
      if (missingLive(drafts[bad])) return problemAt(bad,'Enter live cells/mL or clear viability.','live_cells_ml');
      const metric = groups[bad].suspension ? 'live cells/mL' : 'confluence';
      return problemAt(bad,'Enter '+metric+' or select Feed, or reset this group.',
        groups[bad].suspension ? 'live_cells_ml' : 'confluence_pct');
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
    Shiny.setInputValue('quick_save',{token,entries},{priority:'event'});
  };
  $(form).on('change input toggle',function (e) {
    if (switching || saving) return;
    // Plan checkboxes and selects already refreshed on the bubbling input event.
    if (e.type==='change' && e.target.closest('.quick-link,.quick-other')) return;
    if (e.target===date && e.type==='change' && checkCalendarDate(date)) {
      const d = drafts[pos];
      const previous = d.performed_day ?? defaultDay;
      d.performed_day = defaultDay = date.value;
      if (date.value !== previous) {
        if (d.observe_link !== groups[pos].scheduled) linkObservation(d,'');
        if (d.feed_link !== groups[pos].scheduled) d.feed_link = '';
        configurePlans();
      }
    }
    update();
  });
  $(form).on('click','.confluence-clear,.confluence-slider',update);
  $(slider).on('keydown',e => {
    if (e.key === 'Enter' || e.key === ' ') update();
  });
  show(start);
});

$(function () {
  Shiny.addCustomMessageHandler('quick-error',message => {
    const form = document.querySelector('.quick-entry');
    if (form && JSON.parse(form.dataset.quick).token === message.token)
      form.dispatchEvent(new CustomEvent('quick-error',{detail:message}));
  });
});
