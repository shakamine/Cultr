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
  const planned = find('#planned_choice'), transfer = find('.plan-transfer');
  const discard = find('.quick-discard'), cancel = find('#quick_cancel');
  const start = groups.findIndex(g => g.id === form.dataset.start);
  const defaultClock = find('#performed_clock').value;
  const operator = find('#performed_by').value;
  let pos = start, defaultDay = today, switching = false, saving = false;

  function empty(g) {
    return {
      id:g.id, quick_feed:false, washed:false, medium:g.medium || '', note:'',
      performed_by:operator, performed_clock:defaultClock, performed_mode:'day',
      scope:'representative', value_basis:'estimate', sampled_quantity:null,
      confluence_pct:null, feed_link:'', observe_link:'', more:false
    };
  }
  const drafts = groups.map(empty);
  drafts[start].quick_feed = feed.checked;
  if (feed.checked && groups[start].scheduled) drafts[start].feed_link = groups[start].scheduled;
  const reading = d => d.confluence_pct != null;
  const ready = d => reading(d) || d.quick_feed;
  const incomplete = d => !ready(d) && (d.note.trim() !== '' || d.sampled_quantity != null);
  const changed = d => ready(d) || incomplete(d);
  const tabs = groups.map((g,i) => {
    if (!prev) return;
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = g.label;
    button.append(document.createElement('span'));
    button.onclick = () => move(i);
    find('.quick-tabs').append(button);
    return button;
  });

  // Only exact group/day matches appear up front. Other dates and
  // unassigned items are available without interrupting an ordinary save.
  const links = ['observe','feed'].map(kind => {
    const area = find('.quick-link[data-kind='+kind+']');
    const other = find('#quick_'+kind+'_link');
    const check = area.querySelector('input'), select = area.querySelector('select');
    const key = kind+'_link';
    let due = [], options = [], fixed = false;
    const active = kind === 'observe' ? reading : d => d.quick_feed;
    const picker = () => due.length > 1 ? select : other;
    check.oninput = () => { drafts[pos][key] = check.checked ? due[0].id : ''; };
    select.oninput = other.oninput = event => { drafts[pos][key] = event.target.value; };
    function prepare(matches,scheduled,day) {
      const g = groups[pos], d = drafts[pos];
      fixed = kind === 'observe' && scheduled?.kind === kind;
      options = matches.filter(i => i.kind === kind);
      due = options.filter(i => i.group === g.id && i.day === day);
      const action = kind === 'observe' ? 'observation' : 'feed';
      const prefix = day === today ? 'today’s ' : '';
      area.querySelector('span').textContent = 'Complete '+prefix+action+' · '+g.label;
      // List all options once when there is more than one match.
      const ordered = [...due,...options.filter(i => !due.includes(i))];
      picker().replaceChildren(new Option('Save without linking',''),
        ...ordered.map(i => new Option(i.label,i.id)));
      if (fixed) d[key] = scheduled.id;
    }
    function sync() {
      const d = drafts[pos], id = d[key];
      const enabled = active(d);
      const match = due.some(i => i.id === id);
      area.hidden = fixed || !due.length || (kind === 'feed' && !enabled);
      check.parentElement.hidden = due.length !== 1;
      check.checked = match;
      check.disabled = select.disabled = !enabled;
      select.hidden = due.length <= 1;
      select.value = id;
      other.value = id;
      other.parentElement.hidden = fixed || !enabled || due.length > 1 || options.length === due.length;
    }
    return {prepare,sync,picker,selected:d => active(d) && d[key]};
  });

  function configurePlans() {
    const g = groups[pos], d = drafts[pos], day = date.value;
    const scheduled = items.find(i => i.id === g.scheduled);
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
    const amounts = matches.filter(i => i.group === g.id && i.count &&
      (!scheduled || i.id === scheduled.id));
    amounts.sort((a,b) => Number(b.day === day)-Number(a.day === day));
    planned.replaceChildren(...amounts.map(i => new Option(i.label+' · '+i.count+' observed',i.id)));
    if (d.observe_link && amounts.some(i => i.id === d.observe_link)) planned.value = d.observe_link;
  }
  find('#use_planned').onclick = () => {
    const item = items.find(i => i.id === planned.value);
    if (!item) return;
    find('#sampled_quantity').value = item.count;
    drafts[pos].observe_link = item.id;
    if (item.day !== date.value) details.open = true;
    update();
    infoText('Planned quantity copied · '+item.count+' observed');
  };
  const textKeys = ['medium','note','performed_by','performed_clock','scope','value_basis'];
  function capture() {
    const d = drafts[pos];
    d.quick_feed = feed.checked;
    d.washed = find('#washed').checked;
    d.confluence_pct = slider.hasAttribute('data-chosen') ? Number(slider.dataset.chosen) : null;
    d.sampled_quantity = find('#sampled_quantity').value === '' ? null : Number(find('#sampled_quantity').value);
    d.performed_mode = time.open ? 'pick' : 'day';
    d.more = details.open;
    for (const key of textKeys) d[key] = find('#'+key).value;
    // Merely visiting a blank panel must not pin it to an earlier default.
    if (changed(d) || time.open) d.performed_day ??= defaultDay;
    return d;
  }
  function infoText(text) {
    const area = find('.quick-feedback');
    area.textContent = text;
    area.hidden = !text;
  }
  function update() {
    if (switching || saving) return;
    const d = capture();
    const count = drafts.filter(ready).length;
    const problem = drafts.findIndex(incomplete);
    reset.disabled = !changed(d) && !time.open && date.value === defaultDay &&
      d.performed_by === operator && d.scope === 'representative' && d.value_basis === 'estimate';
    find('.quick-feed-fields').hidden = !d.quick_feed;
    const feedOnly = d.quick_feed && !reading(d);
    find('.quick-observation').hidden = feedOnly;
    find('#sampled_quantity').disabled = feedOnly;
    transfer.hidden = !planned.options.length || feedOnly;
    for (const link of links) link.sync();
    if (prev) {
      drafts.forEach((row,i) => {
        const tab = tabs[i];
        tab.setAttribute('aria-current',String(i===pos));
        tab.classList.toggle('has-entry',ready(row));
        tab.lastElementChild.textContent = incomplete(row) ? 'Check' :
          [reading(row) ? row.confluence_pct+'%' : '',row.quick_feed ? 'Feed' : ''].filter(Boolean).join(' + ') || '—';
      });
      const check = drafts.filter(incomplete).length;
      find('.quick-summary-head small').textContent = count+' ready · '+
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
    find('.quick-context span').textContent = g.context;
    find('.quick-reading small').textContent = g.previous;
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
    $(find('#performed_clock')).trigger('change');
    const sampled = find('#sampled_quantity');
    sampled.max = g.quantity;
    sampled.value = d.sampled_quantity ?? '';
    find('#sampled_quantity-limit').textContent = 'Max '+g.quantity;
    $(slider).trigger('quickvalue',[d.confluence_pct]);
    configurePlans();
    infoText('');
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
    for (const field of [slider,find('#sampled_quantity')]) {
      if (!field.disabled && field.validity.badInput) {showInvalidField(field);return;}
    }
    capture();
    show(i);
  }
  if (prev) {
    prev.onclick = () => move(pos-1);
    next.onclick = () => move(pos+1);
  }
  reset.onclick = () => {
    drafts[pos] = empty(groups[pos]);
    show(pos);
  };
  function confirmDiscard(confirm) {
    discard.hidden = !confirm;
    save.hidden = cancel.hidden = confirm;
  }
  cancel.addEventListener('click',event => {
    capture();
    if (drafts.some(changed)) {
      event.stopPropagation();
      confirmDiscard(true);
    }
  });
  find('#quick_keep').onclick = () => confirmDiscard(false);
  function problemAt(i,message,field) {
    if (i>=0 && i!==pos) show(i);
    infoText('');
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
    if (bad>=0) return problemAt(bad,'Enter confluence or select Feed, or reset this group.','confluence_pct');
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
          showInvalidField(link.picker(),false);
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
    if (e.target===date && e.type==='change' && checkCalendarDate(date)) {
      const d = drafts[pos];
      const previous = d.performed_day ?? defaultDay;
      d.performed_day = defaultDay = date.value;
      if (date.value !== previous) {
        if (d.observe_link !== groups[pos].scheduled) d.observe_link = '';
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
