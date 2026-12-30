// A display preference only. Shiny and the ledger receive ordinary numbers.
$(function () {
  const key = 'cultr.cellFormat';
  const format = document.getElementById('cell_format');
  const scientific = new Intl.NumberFormat('en-US', {
    notation:'scientific', minimumFractionDigits:1, maximumFractionDigits:2
  });
  const grouped = new Intl.NumberFormat('en-US', {maximumFractionDigits:2});
  const compact = new Intl.NumberFormat('en-US', {notation:'compact', maximumFractionDigits:2});
  function formatCount(n) {
    // Keep small positive densities distinguishable from a measured zero.
    if (n === 0 || n >= 0.005) {
      if (format.value === 'grouped') return grouped.format(n);
      if (format.value === 'compact')
        return n >= 1e6 ? grouped.format(n / 1e6) + 'M' : compact.format(n);
    }
    const text = scientific.format(n);
    return format.value === 'power' ? text.replace('E', ' x 10^') : text;
  }

  // Editable fields are parsed back into records and plans. Keep every digit
  // when changing their notation, including on blur.
  const decimal = new Intl.NumberFormat('en-US', {maximumSignificantDigits: 17, useGrouping: true});
  function formatInput(n) {
    if (format.value === 'grouped') return decimal.format(n);
    if (format.value === 'compact') {
      // Shift the decimal point in the text so editing a formatted count
      // never rounds away digits or introduces a floating-point tail.
      const text = decimal.format(n);
      const [whole, fraction = ''] = text.split('.');
      const groups = whole.split(',');
      if (groups.length === 1) return text;
      const millions = groups.length > 2;
      const tail = (groups.splice(millions ? -2 : -1).join('') + fraction).replace(/0+$/, '');
      return groups.join(',') + (tail ? '.' + tail : '') + (millions ? 'M' : 'K');
    }
    const [digits, power] = n.toExponential().split('e');
    return (digits.includes('.') ? digits : digits + '.0') +
      (format.value === 'power' ? ' x 10^' : 'E') + Number(power);
  }
  function parseCount(el, allowSuffix = true) {
    const text = el.value.trim();
    if (!text) return null;
    const short = allowSuffix && /^([+-]?[\d,.]+)\s*([km])$/i.exec(text);
    const normalized = short ? short[1] + (short[2].toUpperCase() === 'K' ? 'e3' : 'e6')
      : text.replace(/\s*[x×]\s*10\s*\^\s*/i, 'e');
    if (!/^[+-]?(?:(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(normalized)) return text;
    const n = Number(normalized.replaceAll(',', ''));
    return Number.isFinite(n) ? n : text;
  }
  window.cultrCounts={format:formatCount,formatInput,parse:parseCount};
  $(document).on('input change', '#live_cells_ml,#edit_live_cells_ml', function () {
    const value = parseCount(this);
    let error = '';
    if (value == null && this.id === 'edit_live_cells_ml') error = 'Enter live cells/mL.';
    if (value != null && (!Number.isFinite(value) || value < 0))
      error = 'Enter a nonnegative count, such as 250,000 or 250K.';
    this.setCustomValidity(error);
  });
  function display(el) {
    if (el.matches('input.cell-count')) {
      const n = parseCount(el);
      if (typeof n === 'number') el.value = formatInput(n);
    } else {
      // Use the editor's precision so nearby before/after values stay distinct.
      const value = Number(el.dataset.count);
      el.textContent = el.closest('.edit-diff') ? formatInput(value) : formatCount(value);
    }
  }
  function refresh(value) {
    format.value = ['power', 'grouped', 'compact'].includes(value) ? value : 'scientific';
    document.querySelectorAll('.cell-count').forEach(display);
    document.dispatchEvent(new Event('cultr-count-format'));
  }
  try { refresh(localStorage.getItem(key)); } catch { refresh(); }
  format.addEventListener('change', () => {
    refresh(format.value);
    try { localStorage.setItem(key, format.value); } catch { /* Session only. */ }
  });
  const icons = document.getElementById('inline_icons');
  const iconsKey = 'cultr.inlineIcons';
  function showIcons(enabled) {
    icons.checked = enabled;
    document.documentElement.classList.toggle('hide-inline-icons', !enabled);
  }
  try { showIcons(localStorage.getItem(iconsKey) !== 'false'); } catch { showIcons(true); }
  icons.addEventListener('change', () => {
    showIcons(icons.checked);
    try { localStorage.setItem(iconsKey, String(icons.checked)); } catch { /* Session only. */ }
  });
  // Defaults apply when a form opens. Existing drafts keep their own toggles.
  const defaults = document.querySelectorAll('.option-menu input[data-preference]');
  window.addEventListener('storage', e => {
    if (e.key === key) refresh(e.newValue);
    if (e.key === iconsKey) showIcons(e.newValue !== 'false');
    for (const pref of defaults) {
      if (e.key === pref.dataset.preference || e.key === null) pref.checked = e.newValue === 'true';
    }
  });
  for (const pref of defaults) {
    const name = pref.dataset.preference;
    try { pref.checked = localStorage.getItem(name) === 'true'; } catch {}
    pref.addEventListener('change', () => {
      try { localStorage.setItem(name, String(pref.checked)); } catch { /* Session only. */ }
    });
  }
  // More actions is replaced whenever Shiny renders a different group.
  const menus = '.display-options[open], .more-actions[open]';
  document.addEventListener('click', e => {
    for (const menu of document.querySelectorAll(menus)) {
      if (!menu.contains(e.target)) menu.open = false;
    }
  }, true);
  document.addEventListener('keydown', e => {
    if (e.key !== 'Escape') return;
    const menu = e.target.closest?.(menus);
    if (!menu) return;
    menu.open = false;
    menu.querySelector('summary').focus();
  });
  document.addEventListener('focusout', e => {
    const menu = e.target.closest?.(menus);
    if (menu && e.relatedTarget && !menu.contains(e.relatedTarget)) menu.open = false;
  });
  new MutationObserver(records => {
    for (const record of records) for (const node of record.addedNodes) {
      if (node.nodeType !== Node.ELEMENT_NODE) continue;
      if (node.matches('span.cell-count')) display(node);
      node.querySelectorAll('span.cell-count').forEach(display);
    }
  }).observe(document.body, {childList:true, subtree:true});
  const counts = new Shiny.InputBinding();
  counts.find = scope => $(scope).find('input.cell-count');
  counts.initialize = display;
  counts.getValue = parseCount;
  counts.receiveMessage = (el,data) => {
    if (data.value==null) return;
    el.value=formatInput(Number(data.value));
    $(el).trigger('change');
  };
  counts.subscribe = (el, callback) => {
    display(el);
    $(el).on('input.counts change.counts', e => {
      if (e.type === 'change') display(el);
      callback(false);
    }).on('blur.counts', () => display(el));
  };
  counts.unsubscribe = el => $(el).off('.counts');
  Shiny.inputBindings.register(counts, 'cultr.cellCount', 30);
});

// Passage, Freeze and Thaw share this reading. Leave concentration on the
// text keyboard for entries like 1.2E6 or 250K. Let focus scroll natively.
$(document).on('shiny:bound', '#concentration', function () {
  const form = this.closest('.record-form');
  const fields = [this, form.querySelector('#viability_pct'), form.querySelector('#volume_ml')];
  fields.forEach((field, i) => {
    const next = fields[i + 1];
    field.enterKeyHint = next ? 'next' : 'done';
    if (field.type === 'number') field.inputMode = 'decimal';
    field.addEventListener('keydown', event => {
      if (event.key !== 'Enter' || event.isComposing) return;
      event.preventDefault();
      if (event.repeat) return;
      if (next) next.focus();
      else field.blur();
    });
  });
});

// Let the browser paste plain text. The datepicker's paste handler would
// replace an invalid date before the user can see or correct the error.
const calendarField = '.shiny-date-input input';
function checkCalendarDate(field) {
  const picked = $(field).bsDatepicker('getFormattedDate');
  field.setCustomValidity(field.value && field.value !== picked ? 'Enter a valid date (YYYY-MM-DD).' : '');
  return field.validity.valid;
}
function setPerformedDay(day) {
  const field = $('#performed_day input');
  field.bsDatepicker('update',day).trigger('change');
}
$(document).on('click','[data-performed-day]',function () {
  const unknown = document.getElementById('start_unknown');
  if (unknown?.checked) unknown.click();
  setPerformedDay(this.dataset.performedDay);
});
function refreshPreviousDay() {
  const previous = document.querySelector('#performed_day .previous-day');
  if (!previous) return;
  const day = previous.dataset.performedDay;
  const planned = document.querySelectorAll('.record-plan-date:not([hidden]) button:not([hidden])');
  previous.hidden = day === document.querySelector('#performed_day input').value ||
    [...planned].some(button => button.dataset.performedDay === day);
}
$(document).on('shiny:bound change','#performed_day',refreshPreviousDay);

function showPlanDate(hint,item,day,detail='') {
  const use = hint.querySelector('button');
  use.hidden = !item.day || item.day===day;
  use.dataset.performedDay = item.day || '';
  let heading = 'Planned';
  if (!item.day) heading = 'Date open';
  else if (item.day!==day) heading = ['Planned',window.cultrDates.dayText(item.day),item.time].filter(Boolean).join(' ');
  else if (item.time) heading = 'Planned for '+item.time;
  hint.querySelector('strong').textContent = heading;
  hint.querySelector('span > span').textContent = detail;
}
document.addEventListener('paste', event => {
  if (event.target.matches(calendarField)) event.stopPropagation();
}, true);
$(document).on('input change', calendarField, function () {
  this.setCustomValidity('');
});
document.addEventListener('change', event => {
  // Pasting and autofill do not necessarily produce a keyup. Sync the picker
  // before Shiny reads it, without rewriting the displayed text.
  if (event.target.matches(calendarField)) $(event.target).bsDatepicker('update');
}, true);

function revealPassageTab(field) {
  const section = field.closest('.passage-columns > section');
  if (section && !section.getClientRects().length)
    document.querySelector(`.passage-steps [aria-controls="${section.id}"]`)?.click();
  const tab = field.closest('.tab-pane:not(.active)');
  if (tab) document.querySelector(`#destination_tabs a[href="#${tab.id}"]`)?.click();
}

function showInvalidField(field,native=true) {
  revealPassageTab(field);
  for (let details = field.closest('details'); details; details = details.parentElement.closest('details'))
    details.open = true;
  field.focus();
  if (native) field.reportValidity();
  else field.scrollIntoView({block:'nearest'});
}

// The submitted rows follow the remaining tabs in order. Their input IDs
// can have gaps when a destination has been removed.
function recordErrorField(form, {field, destination, source}) {
  const find = id => form.querySelector('#' + CSS.escape(id));
  const rows = form.querySelectorAll('.destination, .split-row');
  if (destination && rows.length) {
    const row = rows[destination - 1];
    if (!row) return;
    if (field === 'dose') {
      const mode = row.querySelector('input[type=radio]:checked')?.value;
      field = {live_cells:'cells',live_cells_ml:'density',live_cells_cm2:'area'}[mode] || 'ratio';
    }
    return row.querySelector(`[id$="_${CSS.escape(field)}"]`);
  }
  if (source && (field === 'harvested' || field === 'quantity')) return find('harvest_' + source);
  if (['occurred_at','culture_start','started_at','started_on','replacement_at'].includes(field))
    return form.querySelector('#performed_mode[open] #performed_clock') || form.querySelector('#performed_day input');
  if (field === 'name') return find('line_name') || find('vessel_name');
  const aliases = {
    additional_pooled_sources:'extra_parents', confluence_pct:'replacement_pct',
    replacement_passage:'edit_passage', label:'edit_group_label',
    treatment:'edit_initial_treatment', vessel_id:'edit_vessel', cell_line_id:'edit_line',
    freeze:'include_freeze', quantity:'harvested'
  };
  const control = find(field) || find('edit_' + field) || (aliases[field] && find(aliases[field]));
  if (control?.selectize) return control.selectize.$control_input[0];
  return control?.matches('input,select,textarea') ? control : control?.querySelector('input');
}

function showRecordError(form,error) {
  if (!form) return;
  form.querySelector('.record-error-field')?.classList.remove('record-error-field');
  if (!error.field) return;
  const field = recordErrorField(form,error);
  if (!field) return;
  field.classList.add('record-error-field');
  showInvalidField(field,false);
  const message = form.closest('.modal-content').querySelector('#record-error');
  const container = field.closest('.shiny-input-container, .form-group, .quick-note, .quick-other');
  if (message && container && field.getClientRects().length) {
    container.append(message);
    message.scrollIntoView({block:'nearest'});
  }
}
$(function () {
  Shiny.addCustomMessageHandler('cultr-record-error', error =>
    showRecordError(document.querySelector('#shiny-modal .record-form'),error));
  $(document).on('input change', '.record-error-field', function () {
    this.classList.remove('record-error-field');
    this.closest('.record-form')?.querySelector('#record-error')?.remove();
  });
});

// Check before the Shiny action button fires. A partial number such as "2e"
// otherwise reaches R as the same null value as an intentional deletion.
document.addEventListener('click', event => {
  const button = event.target.closest('#save_record, #preview, #use_planned, #replace_planned, #history_plan_open, #freeze_to_passage, #archive_select, #duplicate_output');
  if (!button) return;
  const fields = button.id === 'duplicate_output' ? '.tab-pane.active .destination input[type="number"]'
    : `${calendarField}, input[type="number"], #live_cells_ml, #edit_live_cells_ml`;
  for (const field of button.closest('.modal-content').querySelectorAll(fields)) {
    // Inactive Shiny conditions do not contribute to the record. Collapsed
    // details and inactive destination tabs still contain values to save.
    const inactive = $(field).parents('[data-display-if]').is((_, panel) => getComputedStyle(panel).display === 'none');
    if (field.disabled || inactive) continue;
    if (field.matches(calendarField)) {
      checkCalendarDate(field);
    } else if (field.type === 'number' && !field.matches('.confluence-number') && !field.validity.badInput) {
      // Activating a button need not blur the field. Flush Shiny's pending
      // number update before the action reads the previous value.
      if (field === document.activeElement) $(field).trigger('change');
      continue;
    }
    if (field.validity.valid) continue;
    event.preventDefault();
    event.stopPropagation();
    showInvalidField(field);
    return;
  }
}, true);

// The text field is the value to save. Rebuilding the preset list for a
// different date must not replace a typed minute with a quarter hour.
$(document).on('shiny:bound change', '#performed_slot', function (event) {
  const clock = this.parentElement.querySelector('#performed_clock');
  if (event.originalEvent && this.selectedIndex >= 0) {
    $(clock).val(this.selectedOptions[0].text).trigger('change');
    return;
  }
  const labels = Array.from(this.options, option => option.text);
  const repeated = labels.some(label => label.length > 5);
  // Repeated hours use a zone suffix. Allow a keyboard with letters on that day.
  if (!repeated && clock.inputMode === 'text' && /^\d\d:\d\d \S+$/.test(clock.value)) {
    $(clock).val(clock.value.slice(0,5)).trigger('change');
  }
  clock.inputMode = repeated ? 'text' : 'numeric';
  this.selectedIndex = labels.indexOf(clock.value);
});
$(document).on('change', '#performed_clock', function () {
  const value = this.value.trim().replace(/^(\d{1,2}):?(\d{2})$/, (_, h, m) => h.padStart(2,'0') + ':' + m);
  if (this.value !== value) $(this).val(value).trigger('change');
  const slots = this.parentElement.querySelector('#performed_slot');
  slots.selectedIndex = Array.from(slots.options).findIndex(option => option.text === value);
});

// Only the presentation changes. The inventory, filter, sort and page stay bound.
$(function () {
  const key = 'cultr.cultureView';
  const grouping = document.getElementById('group_by_lineage');
  const activeOption = document.querySelector('#inventory option[value=active]');
  const narrow = matchMedia('(max-width: 394px)');
  function fitInventoryName() { activeOption.label = narrow.matches ? 'Active' : activeOption.text; }
  narrow.addEventListener('change', fitInventoryName);
  fitInventoryName();
  const groupKey = 'cultr.groupByLineage';
  let preferred = 'grid';
  try {
    grouping.checked = localStorage.getItem(groupKey) !== 'false';
    const saved = localStorage.getItem(key);
    if (saved==='list' || saved==='compact') preferred=saved;
  } catch { /* Use the defaults when browser storage is unavailable. */ }
  const view = new Shiny.InputBinding();
  function choose(el) {
    const mode = preferred==='compact' && !grouping.checked ? 'grid' : preferred;
    for (const button of el.querySelectorAll('[data-view]')) {
      button.hidden = button.dataset.view==='compact' && !grouping.checked;
      button.setAttribute('aria-pressed', button.dataset.view === mode);
    }
  }
  view.find = scope => $(scope).find('#culture_view');
  view.initialize = choose;
  view.getValue = el => el.querySelector('[aria-pressed=true]').dataset.view;
  view.subscribe = (el, callback) => {
    $(el).on('click.cultureView', '[data-view]', function () {
      const mode = this.dataset.view;
      if (mode === view.getValue(el)) return;
      rememberSelection();
      preferred=mode;
      choose(el);
      try { localStorage.setItem(key, mode); } catch { /* Session only. */ }
      callback(false);
    });
    $(grouping).on('change.cultureView',()=>{
      rememberSelection();
      try { localStorage.setItem(groupKey, String(grouping.checked)); } catch { /* Session only. */ }
      choose(el);
      callback(false);
    });
  };
  view.unsubscribe = el => $([el,grouping]).off('.cultureView');
  Shiny.inputBindings.register(view, 'cultr.cultureView');

  const inventory = document.getElementById('current_table');
  // One menu outside the scrolling table serves both layouts. Keep the
  // originating button until dismissal so the action always carries its ID.
  const menu = document.getElementById('card_menu');
  let trigger;
  function closeMenu() {
    if (!trigger) return;
    trigger.setAttribute('aria-expanded','false');
    trigger = null;
    menu.hidden = true;
  }
  function placeMenu() {
    if (!trigger) return;
    const rect = trigger.getBoundingClientRect();
    const panel = inventory.getBoundingClientRect();
    const {clientWidth,clientHeight} = document.documentElement;
    if (rect.bottom < Math.max(0,panel.top) || rect.top > Math.min(clientHeight,panel.bottom))
      return closeMenu();
    const left = Math.min(rect.right,clientWidth - 8) - menu.offsetWidth;
    // On a small screen let the menu scroll instead of covering its button.
    const below = clientHeight - rect.bottom;
    menu.style.maxHeight = Math.max(rect.top,below) - 12 + 'px';
    menu.style.left = Math.max(8,left) + 'px';
    menu.style.top = (below >= rect.top ? rect.bottom + 4 : rect.top - menu.offsetHeight - 4) + 'px';
  }
  function openMenu(button) {
    if (trigger === button) return closeMenu();
    closeMenu();
    trigger = button;
    button.setAttribute('aria-expanded','true');
    menu.querySelector('strong').textContent = button.dataset.label;
    menu.querySelector('[data-schedule]').dataset.schedule = button.dataset.groupId;
    menu.querySelector('[data-action=end_treatment]').hidden = !button.dataset.ongoing;
    menu.hidden = false;
    menu.scrollTop = 0;
    placeMenu();
    menu.querySelector('button').focus({preventScroll:true});
  }
  function dismissOutside(event) {
    if (trigger && !trigger.contains(event.target) && !menu.contains(event.target)) closeMenu();
  }
  document.addEventListener('click',dismissOutside,true);
  document.addEventListener('focusin',dismissOutside);
  document.addEventListener('keydown',event => {
    if (trigger && event.key === 'Escape') {
      trigger.focus({preventScroll:true});
      closeMenu();
    }
  });
  inventory.addEventListener('scroll',placeMenu);
  window.addEventListener('scroll',placeMenu);
  window.addEventListener('resize',closeMenu);
  function quickAction(id,kind) {
    Shiny.setInputValue('quick_action', {id,kind}, {priority:'event'});
  }
  menu.addEventListener('click',event => {
    const option = event.target.closest('button');
    if (!trigger || !option) return;
    if (option.dataset.action) quickAction(trigger.dataset.groupId,option.dataset.action);
    else trigger.focus({preventScroll:true});
    closeMenu();
  });
  inventory.addEventListener('click', event => {
    const button = event.target.closest('button') || event.target.closest('.culture-card')?.querySelector('[data-culture-id]');
    if (button?.dataset.inventoryOrigin) {
      // A heading near the bottom can narrow the list to just a few rows.
      if (button.matches('[aria-pressed=true]')) rememberSelection();
      else inventory.scrollTop = 0;
      Shiny.setInputValue('inventory_origin', button.dataset.inventoryOrigin, {priority:'event'});
    } else if (button?.classList.contains('card-more')) {
      openMenu(button);
    } else if (button?.dataset.quickAction) {
      quickAction(button.dataset.groupId,button.dataset.quickAction);
    } else if (button?.dataset.cultureId) {
      Shiny.setInputValue('pick_group', button.dataset.cultureId, {priority:'event'});
    }
  });

  // Anchor only user-initiated layout changes. Refreshing or searching should
  // never pull an off-screen selection into view.
  let anchor;
  function rememberSelection() {
    anchor = null;
    const selected = inventory.querySelector('.chosen:has([data-culture-id])');
    if (!selected) return;
    const box = inventory.getBoundingClientRect(), row = selected.getBoundingClientRect();
    const top = box.top + (inventory.querySelector('thead')?.offsetHeight || 0);
    if (row.bottom > Math.max(0,top) && row.top < Math.min(innerHeight,box.bottom))
      anchor = {id:selected.querySelector('[data-culture-id]').dataset.cultureId, offset:row.top-box.top};
  }
  $(document).on('click','#clear_origin',rememberSelection);
  $('#culture_sort,#ended_sort').on('change',()=>{ anchor=null; inventory.scrollTop=0; });
  $('#search,#inventory').on('input change',()=>{ anchor=null; });
  new MutationObserver(() => {
    closeMenu();
    if (!anchor || !inventory.childElementCount) return;
    const {id,offset} = anchor;
    anchor = null;
    const selected = inventory.querySelector('.chosen');
    if (selected?.querySelector('[data-culture-id]')?.dataset.cultureId !== id) return;
    const box = inventory.getBoundingClientRect(), row = selected.getBoundingClientRect();
    const header = inventory.querySelector('thead')?.offsetHeight || 0;
    const target = Math.max(header,Math.min(offset,box.height-row.height));
    inventory.scrollTop += row.top - box.top - target;
    // A short inventory can scroll with the page instead of the panel.
    if (inventory.scrollHeight<=inventory.clientHeight && row.bottom>innerHeight)
      window.scrollBy(0,row.bottom-innerHeight);
    window.cultrFeedback.mark(selected);
  }).observe(inventory, {childList: true});
});

// The planner and record forms use the same labels, including vials.
window.cultrUnitPlural = unit => unit === 'dish' ? 'dishes' : (unit || 'vessel') + 's';

// Keep labels in each vessel picker scoped to that destination or form.
function displayVesselUnit(select) {
  const scope = select.closest('.vessel-scope');
  const unit = select.selectedOptions[0]?.dataset.unit || (select.id === 'unit' && select.value);
  if (!scope || !unit) return;
  for (const el of scope.querySelectorAll('.unit-singular')) el.textContent = unit;
  for (const el of scope.querySelectorAll('.unit-plural')) el.textContent = window.cultrUnitPlural(unit);
}
$(document).on('change shiny:bound', 'select.vessel-picker, .vessel-scope select#unit', function () {
  displayVesselUnit(this);
});

// Keep each tab independent. Vessel names and units can be shared by
// different reference entries, so only the selected ID can inherit volume.
$(document).on('change shiny:bound', '.destination select.vessel-picker', function (event) {
  const settings = this.closest('.destination').querySelector('.culture-settings');
  const suggestion = settings?.querySelector('.use-source-volume');
  if (!suggestion) return;
  const same = this.value === settings.dataset.sourceVessel;
  const wasSource = suggestion.hidden;
  suggestion.hidden = same;
  // Only crossing the source-vessel boundary changes the automatic default.
  if (event.type !== 'change' || same === wasSource ||
      !settings.querySelector('input[type=checkbox]').checked) return;
  const volume = settings.querySelector('input[type=number]');
  // A plan can change the vessel without specifying a volume. Keep an
  // operator's choice, including an explicit blank or the source suggestion.
  if (!event.originalEvent && this.closest('.record-form')?.planEdits?.has(volume.id)) return;
  if (same && !volume.value) $(volume).val(settings.dataset.sourceVolume).trigger('change');
  if (!same && volume.valueAsNumber === Number(settings.dataset.sourceVolume))
    $(volume).val('').trigger('change');
});
$(document).on('change', '.culture-settings input[type=checkbox]', function () {
  if (this.checked) {
    const row = this.closest('.destination');
    if (row?.querySelector('input[value=live_cells_cm2]:checked')) row.querySelector('input[value=ratio]').click();
    return;
  }
  $(this.closest('.culture-settings').querySelector('input[type=number]')).val('').trigger('change');
  const row = this.closest('.destination');
  if (row?.querySelector('input[value=live_cells_ml]:checked')) row.querySelector('input[value=ratio]').click();
});
$(document).on('change', '.destination input[value=live_cells_ml]', function () {
  const settings = this.closest('.destination').querySelector('.culture-settings');
  if (this.checked && !settings.querySelector('input[type=number]').value) settings.closest('details').open = true;
});

// Compact screens show one side of the passage form at a time. Both sides
// remain mounted so crossing between them preserves all Shiny input values.
// Start before the native toggle or the quick form's input handler. Keep the
// summary in place and expose at most the first newly available field.
function foldSection(section) {
  clearTimeout(section.foldTimer);
  const body = section.closest('.modal-body');
  const top = body.scrollTop, focus = document.activeElement;
  section.classList.add('folding');
  section.foldTimer = setTimeout(()=>{
    if (!section.classList.contains('folding')) return;
    section.classList.remove('folding');
    // A manual scroll, a field change or opening Help takes precedence.
    if (section.hidden || section.open===false || body.scrollTop!==top || document.activeElement!==focus) return;
    const field = Array.from(section.querySelectorAll('input,select,textarea')).find(el=>el.getClientRects().length);
    if (!field) return;
    const overflow = field.getBoundingClientRect().bottom - body.getBoundingClientRect().bottom;
    if (overflow>0) body.scrollTop+=overflow+6;
  },matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 300);
}
$(document).on('click','.record-form .optional-time > summary, .record-form .extra-fields > summary',function () {
  foldSection(this.parentElement);
});
$(document).on('click', '[data-passage-step]', function () {
  const modal = this.closest('.modal-content');
  const sheet = modal.querySelector('.passage-sheet');
  const stage = this.dataset.passageStep;
  sheet.dataset.stage = stage;
  for (const button of sheet.querySelectorAll('[data-passage-step]')) {
    button.setAttribute('aria-pressed', String(button.dataset.passageStep === stage));
  }
  modal.querySelector('.modal-body').scrollTop = 0;
  window.cultrFeedback.mark(sheet.querySelector('[aria-pressed="true"][data-passage-step]'),'step');
  if (this.classList.contains('step-next')) sheet.querySelector('[aria-pressed="true"]').focus();
});

function nameDestinationTabs() {
  const tabs = document.getElementById('destination_tabs');
  if (!tabs) return;
  tabs.querySelectorAll('a[data-value]').forEach((link, index) => {
    const label = document.getElementById('dest_' + link.dataset.value + '_label');
    link.textContent = label?.closest('.destination')?.dataset.currentLabel ||
      label?.value.trim() || 'Destination ' + (index + 1);
    link.title = link.textContent;
  });
}
$(document).on('input change shiny:bound', '.destination input[id$="_label"]', nameDestinationTabs);
$(document).on('shown.bs.tab', '#destination_tabs a', nameDestinationTabs);

// Shiny also sets the filter when a newly registered group is selected.
$(document).on('input change shiny:bound', '.culture-search input', function () {
  this.classList.toggle('has-filter', this.value.trim().length > 0);
});
$(document).on('click', '.search-clear', function () {
  $(this).closest('.culture-search').find('input').val('').trigger('input').focus();
});
$(document).on('click', '#inventory_more', function () {
  const open = this.getAttribute('aria-expanded') !== 'true';
  this.setAttribute('aria-expanded', open);
  if (open) $('#inventory_options .culture-search input:visible').focus();
});
$(document).on('click', '[data-remove-split]', function () {
  Shiny.setInputValue('remove_split', Number(this.dataset.removeSplit), {priority:'event'});
});

// Accepting a suggestion is an operator edit. Notify native input listeners
// as well as Shiny, just as typing into the field would.
$(document).on('click', '.quantity-max, .use-source-volume, .recent-media button, .treatment-suggestions button', function () {
  const field = document.getElementById(this.getAttribute('aria-controls'));
  if (this.matches('.quantity-max')) field.value = field.max;
  else if (this.matches('.use-source-volume')) field.value = this.closest('.culture-settings').dataset.sourceVolume;
  else field.value = this.textContent;
  field.dispatchEvent(new Event('input',{bubbles:true}));
  $(field).trigger('change');
});

// Keep the balance local so it follows partial input and row removal immediately.
// The service checks the inventory again when previewing and saving.
function regroupBalance(editor) {
  const original = editor.querySelector('#retained_label');
  const total = Number(editor.dataset.quantity);
  const quantities = [...editor.querySelectorAll('input[type=number]')].map(field => field.valueAsNumber);
  const valid = quantities.every(n => Number.isInteger(n) && n > 0);
  const left = valid ? total - quantities.reduce((sum,n) => sum+n,0) : NaN;
  const renamed = original && original.value.trim() !== original.defaultValue;
  const single = left === 0 && quantities.length === 1;
  const link = editor.closest('.record-form')?.querySelector('.plan-on-save');
  if (link && !editor.dataset.scheduled)
    link.parentElement.hidden = single || (renamed && !quantities.length);
  const ends = left === 0 && !single;
  const units = total === 1 ? editor.dataset.unit : window.cultrUnitPlural(editor.dataset.unit);
  if (original) {
    original.readOnly = left === 0;
    editor.querySelector('#restore_label').hidden = !(original.readOnly && renamed);
    editor.querySelector('#retained_quantity').textContent = !valid || left < 0 ? '—' : ends ? '0 Ends' : left;
  }

  let error = '';
  if (!valid) error = 'Enter a positive whole number for each group.';
  else if (left < 0) error = 'Exceeds available quantity by ' + (-left) + '.';
  else if (!left && renamed) error = 'Restore the original label or leave at least one vessel in that group.';
  else if (!left && editor.querySelector('.recorded-rename')) error = 'Leave at least one vessel in the renamed group.';
  else if (single && !original) error = 'Add another group or leave some in the source.';
  else if (editor.dataset.scheduled && (single || !quantities.length))
    error = 'This plan requires a split. To rename the group, open Regroup from More actions.';
  const balance = editor.querySelector('#split_balance');
  balance.classList.toggle('balance-error', !!error);
  // Only the history editor lacks a row showing the remaining quantity.
  let notice = error;
  if (!notice && single) notice = 'Rename · All ' + total + ' ' + units + ' stay together.';
  else if (!notice && (ends || !original))
    notice = left + ' of ' + total + ' ' + units + (left === 1 ? ' remains' : ' remain') + (ends ? ' · source group ends' : '');
  balance.textContent = notice;
  const invalidLabel = [...editor.querySelectorAll('.group-label-field input')].some(field =>
    !field.value.trim() || field.getAttribute('aria-invalid') === 'true');
  const unchanged = original && !renamed && !quantities.length;
  for (const button of editor.closest('.modal-content').querySelectorAll('#save_record, #preview'))
    button.disabled = !!(error || invalidLabel || unchanged);
}
$(document).on('shiny:bound', '.split-editor #add_output, .split-editor #retained_label', function () {
  const editor = this.closest('.split-editor');
  if (this.id === 'add_output' && editor.querySelector('#retained_label')) return;
  new MutationObserver(() => regroupBalance(editor))
    .observe(editor.querySelector('#split_destinations'), {childList:true});
  regroupBalance(editor);
});
$(document).on('click', '#restore_label', function () {
  const input = document.getElementById('retained_label');
  $(input).val(input.defaultValue).trigger('input').trigger('change');
});

function rankedMedia(choices, line, value) {
  const typed = [...value].length >= 5 ? [...value.toLowerCase()] : null;
  const seen = new Set();
  const ranked = [];
  for (const name of [...(choices[line] || []), ...choices.default]) {
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    let prefix = 0;
    if (typed) {
      for (const char of key) {
        if (char !== typed[prefix]) break;
        prefix++;
      }
    }
    ranked.push({name, prefix});
    if (!typed && ranked.length===3) break;
  }
  // A stable sort preserves the preferred line and entry order for ties.
  if (typed) ranked.sort((a,b) => b.prefix - a.prefix);
  return ranked.slice(0,3).map(item => item.name);
}

// Only replace the suggestions. A typed medium belongs to the current draft.
function showMediaForLine(form, line) {
  const panel = form?.querySelector('[data-media-by-line]');
  if (!panel) return;
  if (line !== undefined) panel.dataset.line = line;
  const input = panel.closest('.medium-field').querySelector('input');
  const names = rankedMedia(JSON.parse(panel.dataset.mediaByLine), panel.dataset.line, input.value);
  panel.querySelectorAll('button').forEach((button,i) => { button.textContent = names[i]; });
}
$(document).on('input shiny:bound', '.medium-field input', function () {
  showMediaForLine(this.closest('.medium-field'));
});
$(document).on('shiny:bound change', '#cell_line_id, #edit_line', function () {
  showMediaForLine(this.closest('.record-form'), this.value);
});
// Edits have fixed parents. New records follow the current pool without changing typed values.
function suggestInitialTreatments(input) {
  const sources = JSON.parse(input.closest('#seeding_section').dataset.sourceTreatments);
  const pool = document.getElementById('extra_parents');
  const ids = pool ? ['main', ...($(pool).val() || [])] : Object.keys(sources);
  const names = new Set(ids.map(id => sources[id]).filter(Boolean));
  const panel = input.closest('.destination').querySelector('.treatment-suggestions');
  panel.replaceChildren(...Array.from(names, name => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = name;
    button.setAttribute('aria-controls', input.id);
    return button;
  }));
}
const initialTreatment = '.destination input[id$="_treatment"]';
$(document).on('change', '#extra_parents', function () {
  document.querySelectorAll(initialTreatment).forEach(suggestInitialTreatments);
  $('.carry-treatments').trigger('poolchange');
});
$(document).on('input change shiny:bound', initialTreatment, function (event) {
  if (event.type === 'shiny:bound') suggestInitialTreatments(this);
  if (this.value.trim() && event.type !== 'input') this.closest('details').open = true;
  const keep = this.closest('.destination').querySelector('.keep-active input');
  keep.disabled = !this.value.trim();
  if (keep.disabled && keep.checked) $(keep).prop('checked',false).trigger('change');
});

$(document).on('shiny:bound', '.group-label-field input', function () {
  Shiny.setInputValue('label_context', this.closest('.group-label-field').dataset.sourceLabel || 'Group',
    {priority:'event'});
});
$(document).on('click', '.label-suggestions button', function () {
  const input = this.closest('.group-label-field').querySelector('input');
  // Flush Shiny's deferred text binding even for one-character labels.
  $(input).val(this.dataset.label).trigger('input').trigger('change').focus();
});
$(document).on('input', '.group-label-field input', function () {
  document.getElementById(this.id + '_status').textContent = '';
  this.removeAttribute('aria-invalid');
  const suggestion = this.closest('.group-label-field').querySelector('.auto-label');
  if (suggestion) suggestion.disabled = suggestion.dataset.forLabel !== this.value.trim();
});
$(document).on('input change', '.split-editor input', function () {
  regroupBalance(this.closest('.split-editor'));
});

$(function () {
  // One switch per original start. A pooled group can share a start with another source.
  const carry = new Shiny.InputBinding();
  carry.find = scope => $(scope).find('.carry-treatments');
  carry.getValue = el => JSON.parse(el.dataset.ends);
  carry.subscribe = function(el,callback) {
    const sources = JSON.parse(el.closest('#seeding_section').dataset.carry);
    const ends = new Set(this.getValue(el));
    function refresh() {
      const active = new Map();
      for (const id of ['main', ...($('#extra_parents').val() || [])]) {
        for (const start of sources[id] || []) active.set(start.id,start);
      }
      for (const id of ends) if (!active.has(id)) ends.delete(id);
      el.replaceChildren();
      el.hidden = !active.size;
      if (active.size) {
        const title = document.createElement('strong');
        title.textContent = 'From source';
        el.append(title);
      }
      const starts = [...active.values()];
      for (const t of starts) {
        const repeated = starts.some(other => other !== t && other.name === t.name && other.started === t.started);
        const detail = repeated ? [t.started,t.origin,t.id.slice(0,8)].join(' · ') : t.started;
        const row = document.createElement('div'), label = document.createElement('span');
        const started = document.createElement('small'), toggle = document.createElement('button');
        label.textContent = t.name;
        started.textContent = 'Started ' + detail;
        label.append(started);
        toggle.type = 'button';
        toggle.className = 'group-link';
        function update() {
          row.classList.toggle('ending',ends.has(t.id));
          toggle.textContent = ends.has(t.id) ? 'Undo' : 'End treatment';
          toggle.setAttribute('aria-label',toggle.textContent + ' · ' + t.name + ' · ' + detail);
        }
        toggle.onclick = () => {
          if (!ends.delete(t.id)) ends.add(t.id);
          update();
          sync();
        };
        update();
        row.append(label,toggle);
        el.append(row);
      }
      sync();
    }
    function sync() {
      const value = JSON.stringify([...ends].sort());
      if (value !== el.dataset.ends) {
        el.dataset.ends = value;
        $(el).trigger('change');
        callback(false);
      }
    }
    $(el).on('poolchange.cultr',refresh);
    refresh();
  };
  carry.unsubscribe = el => $(el).off('.cultr');
  Shiny.inputBindings.register(carry,'cultr.carry');

  // Closed optional fields keep their draft without contributing to the record.
  const disclosure = new Shiny.InputBinding();
  disclosure.find = scope => $(scope).find('details.optional-time, #rename_remaining');
  disclosure.getValue = el => el.id === 'rename_remaining' ? el.open : (el.open ? 'pick' : 'day');
  disclosure.subscribe = (el,callback) => $(el).on('toggle.cultr',()=>callback(false));
  disclosure.unsubscribe = el => $(el).off('.cultr');
  Shiny.inputBindings.register(disclosure, 'cultr.disclosure');

  // A range has a midpoint even when unset and snaps to steps of five.
  // Keep the explicit value independent of its thumb position.
  const slider = new Shiny.InputBinding();
  slider.find = scope => $(scope).find('.confluence-slider');
  slider.getValue = el => el.dataset.chosen === undefined ? null : Number(el.dataset.chosen);
  slider.subscribe = function (el, callback) {
    const box = el.closest('.confluence-field');
    const clear = box.querySelector('.confluence-clear');
    const number = box.querySelector('.confluence-number');
    let tap;
    function choose(value,typing=false) {
      // A number field can fire change on blur after the slider's pointerdown.
      if (!typing) tap = null;
      if (value == null) delete el.dataset.chosen;
      else el.dataset.chosen = String(value);
      el.value = value ?? el.defaultValue;
      if (!typing) number.value = value ?? '';
      if (number.defaultValue !== '')
        box.classList.toggle('edit-changed', number.valueAsNumber !== Number(number.defaultValue));
      if (clear) clear.disabled = value == null && !number.validity.badInput;
      el.setAttribute('aria-valuetext',value == null ? 'Unset' : value+'%');
      callback(false);
    }
    $(number).on('focus.cultr', () => number.select())
      .on('input.cultr change.cultr', () => choose(number.value === '' ? null : number.valueAsNumber,true));
    $(el).on('quickvalue.cultr', (_,value) => choose(value))
      .on('input.cultr change.cultr', () => choose(el.value))
      // The thumb may already be at the rounded or clamped value. A direct
      // tap accepts that step, including for a blank field, but not partial text.
      .on('pointerdown.cultr', ({originalEvent:e}) => {
        const needsInput = !number.validity.badInput && number.valueAsNumber !== el.valueAsNumber;
        tap = e.isPrimary && e.button === 0 && !el.disabled && needsInput ? e : null;
      }).on('pointermove.cultr pointercancel.cultr', ({originalEvent:e}) => {
        if (tap && (e.type === 'pointercancel' || Math.hypot(e.clientX-tap.clientX,e.clientY-tap.clientY) > 8))
          tap = null;
      }).on('pointerup.cultr', ({originalEvent:e}) => {
        if (tap && tap.pointerId === e.pointerId) el.dispatchEvent(new Event('input',{bubbles:true}));
        tap = null;
      }).on('keydown.cultr', event => {
        if (event.key === 'Enter' || event.key === ' ') {
          event.preventDefault();
          $(el).trigger('input');
        }
      });
    $(clear).on('click.cultr', () => {
      // Clearing disables this button before delegated click handlers run.
      // Let the form see the same input event as deleting a typed reading.
      number.value = '';
      number.dispatchEvent(new Event('input', {bubbles:true}));
      el.focus();
    });
  };
  slider.unsubscribe = el => {
    $(el).off('.cultr');
    $(el).closest('.confluence-field').find('.confluence-clear, .confluence-number').off('.cultr');
  };
  Shiny.inputBindings.register(slider, 'cultr.confluence');
  // Preview hides the editor instead of replacing it. Remember its own scroll
  // offset before it loses its dimensions, independent of the preview scroll.
  $(document).on('shiny:inputchanged',event=>{
    if (!['preview','save_record','quick_save'].includes(event.name)) return;
    const body = document.querySelector('#shiny-modal .record-form')?.closest('.modal-body');
    if (body) body.dataset.editTop=body.scrollTop;
  });
  Shiny.addCustomMessageHandler('cultr-focus', id => {
    const button = document.getElementById(id);
    const body = button?.closest('.modal-content')?.querySelector('.modal-body');
    if (body?.dataset.editTop) body.scrollTop=Number(body.dataset.editTop);
    button?.focus({preventScroll:true});
  });
  Shiny.addCustomMessageHandler('cultr-destination',({index,focus})=>{
    const field = document.getElementById('dest_'+index+'_label');
    if (!field?.getClientRects().length) return;
    const tab = document.querySelector('#destination_tabs a[data-value="'+index+'"]');
    window.cultrFeedback.mark(tab,'destination');
    window.cultrFeedback.mark(field,'destination');
    if (focus) field.focus({preventScroll:true});
    field.scrollIntoView({block:'nearest'});
  });
  Shiny.addCustomMessageHandler('cultr-labels', checks => {
    for (const check of checks) {
      const input = document.getElementById(check.id);
      const status = document.getElementById(check.id + '_status');
      if (!status || input.value.trim() !== check.label) continue;
      status.textContent = check.message;
      input.setAttribute('aria-invalid', String(check.conflict));
      const area = input.closest('.group-label-field').querySelector('.label-suggestions');
      if (!area) continue;
      const buttons = [];
      function suggestion(label, keep) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = keep ? 'group-link reuse-label' : 'group-link auto-label';
        button.dataset.label = label;
        if (!keep) button.dataset.forLabel = check.label;
        if (keep) button.dataset.reuseLabel = label;
        if (input.closest('.split-editor, #rename_remaining')) {
          button.textContent = 'Auto';
          button.setAttribute('aria-label', 'Auto · ' + label);
        } else button.textContent = label + (keep ? ' · Keep label' : ' · New label');
        buttons.push(button);
      }
      for (const label of check.keep) suggestion(label, true);
      if (check.suggestion) suggestion(check.suggestion, false);
      area.replaceChildren(...buttons);
    }
    const editor = document.querySelector('.split-editor');
    if (editor) regroupBalance(editor);
  });
});
$(document).on('shiny:bound', '#edit_record', function () {
  if (document.querySelector('#record-review .important-omission')) this.focus();
  else document.getElementById('review-title')?.focus();
});
