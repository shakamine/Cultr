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
  // when changing their notation, including on blur and preset updates.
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
  function display(el) {
    if (el.matches('input.cell-count')) {
      const n = parseCount(el);
      if (typeof n === 'number') el.value = formatInput(n);
    } else {
      el.textContent = formatCount(Number(el.dataset.count));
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
  window.addEventListener('storage', e => {
    if (e.key === key) refresh(e.newValue);
    if (e.key === iconsKey) showIcons(e.newValue !== 'false');
  });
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
$(document).on('shiny:bound change','#performed_day',function () {
  const shortcut = this.querySelector('.previous-day');
  if (shortcut) shortcut.hidden = shortcut.dataset.performedDay === this.querySelector('input').value;
});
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

function showInvalidField(field,native=true) {
  const section = field.closest('.passage-columns > section');
  if (section && !section.getClientRects().length)
    document.querySelector(`.passage-steps [aria-controls="${section.id}"]`)?.click();
  const tab = field.closest('.tab-pane:not(.active)');
  if (tab) document.querySelector(`#destination_tabs a[href="#${tab.id}"]`)?.click();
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
    if (field === 'dose') field = row.querySelector('input[type=radio]:checked')?.value === 'live_cells' ? 'cells' : 'ratio';
    return row.querySelector(`[id$="_${CSS.escape(field)}"]`);
  }
  if (source && (field === 'harvested' || field === 'quantity')) return find('harvest_' + source);
  if (['occurred_at','culture_start','started_at','started_on','replacement_at'].includes(field))
    return form.querySelector('#performed_mode[open] #performed_clock') || form.querySelector('#performed_day input');
  if (field === 'name') return find('preset_name') || find('line_name') || find('vessel_name');
  const aliases = {
    consumed_ml:'consumed_ul', additional_pooled_sources:'extra_parents', confluence_pct:'replacement_pct',
    replacement_passage:'edit_passage', label:'edit_group_label', seed_live_per_unit:'edit_initial',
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
}
$(function () {
  Shiny.addCustomMessageHandler('cultr-record-error', error =>
    showRecordError(document.querySelector('#shiny-modal .record-form'),error));
  $(document).on('input change', '.record-error-field', function () {
    this.classList.remove('record-error-field');
  });
});

// Check before the Shiny action button fires. A partial number such as "2e"
// otherwise reaches R as the same null value as an intentional deletion.
document.addEventListener('click', event => {
  const button = event.target.closest('#save_record, #preview, #history_plan_open, #save_preset, #freeze_to_passage, #archive_select, #duplicate_output');
  if (!button) return;
  const fields = button.id === 'save_preset' ? '#consumed_ul, #uncorrected_dilution'
    : button.id === 'duplicate_output' ? '.tab-pane.active .destination input[type="number"]'
    : `${calendarField}, input[type="number"]`;
  for (const field of button.closest('.modal-content').querySelectorAll(fields)) {
    // Inactive Shiny conditions do not contribute to the record. Collapsed
    // details and inactive destination tabs still contain values to save.
    const inactive = $(field).parents('[data-display-if]').is((_, panel) => getComputedStyle(panel).display === 'none');
    if (field.disabled || inactive) continue;
    if (field.matches(calendarField)) {
      checkCalendarDate(field);
    } else if (!field.matches('.confluence-slider') && !field.validity.badInput) {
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
  const view = new Shiny.InputBinding();
  function choose(el, mode) {
    for (const button of el.querySelectorAll('[data-view]')) {
      button.setAttribute('aria-pressed', button.dataset.view === mode);
    }
  }
  view.find = scope => $(scope).find('#culture_view');
  view.initialize = el => {
    try { if (localStorage.getItem(key) === 'list') choose(el, 'list'); }
    catch { /* Keep the default grid. */ }
  };
  view.getValue = el => el.querySelector('[aria-pressed=true]').dataset.view;
  view.subscribe = (el, callback) => {
    $(el).on('click.cultureView', '[data-view]', function () {
      const mode = this.dataset.view;
      if (mode === view.getValue(el)) return;
      choose(el, mode);
      try { localStorage.setItem(key, mode); } catch { /* Session only. */ }
      callback(false);
    });
  };
  view.unsubscribe = el => $(el).off('.cultureView');
  Shiny.inputBindings.register(view, 'cultr.cultureView');

  // Keep a selection further down the page in sight after changing layouts.
  // Scroll only the inventory, and leave routine time updates alone.
  const inventory = document.getElementById('current_table');
  const details = document.getElementById('details');
  let requestedGroup;
  // Only a deliberate phone selection moves focus. Background updates and
  // the initial automatic selection must leave the reader in place.
  function showSelection() {
    if (!requestedGroup || details.querySelector('.detail')?.dataset.groupId !== requestedGroup) return;
    requestedGroup = null;
    details.querySelector('h2').focus({preventScroll:true});
    details.scrollIntoView({block:'start'});
  }
  new MutationObserver(showSelection).observe(details, {childList:true});
  inventory.addEventListener('click', event => {
    const button = event.target.closest('button') || event.target.closest('.culture-card')?.querySelector('[data-culture-id]');
    if (button?.dataset.quickAction) {
      requestedGroup = null;
      Shiny.setInputValue('quick_action', {
        id:button.dataset.groupId, kind:button.dataset.quickAction
      }, {priority:'event'});
      return;
    }
    const id = button?.dataset.cultureId;
    if (!id) return;
    requestedGroup = matchMedia('(max-width: 720px)').matches ? id : null;
    Shiny.setInputValue('pick_group', id, {priority:'event'});
    showSelection();
  });
  details.addEventListener('click', event => {
    if (!event.target.closest('#back_to_cultures')) return;
    inventory.querySelector('.chosen [data-culture-id]')?.focus({preventScroll:true});
    inventory.closest('.panel-box').scrollIntoView({block:'start'});
  });

  let previous;
  new MutationObserver(() => {
    const grid = inventory.querySelector('.culture-grid');
    const layout = grid ? 'grid' : 'list';
    const selected = inventory.querySelector('.chosen');
    if (previous && previous !== layout && selected) {
      const box = inventory.getBoundingClientRect();
      const row = selected.getBoundingClientRect();
      const header = inventory.querySelector('thead')?.offsetHeight || 0;
      if (row.top < box.top + header || row.bottom > box.bottom) {
        inventory.scrollTop += row.top - box.top - Math.max(header, (box.height - row.height) / 2);
      }
    }
    previous = layout;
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

// Compact screens show one side of the passage form at a time. Both sides
// remain mounted so crossing between them preserves all Shiny input values.
$(document).on('click', '[data-passage-step]', function () {
  const modal = this.closest('.modal-content');
  const sheet = modal.querySelector('.passage-sheet');
  const stage = this.dataset.passageStep;
  sheet.dataset.stage = stage;
  for (const button of sheet.querySelectorAll('[data-passage-step]')) {
    button.setAttribute('aria-pressed', String(button.dataset.passageStep === stage));
  }
  modal.querySelector('.modal-body').scrollTop = 0;
  if (this.classList.contains('step-next')) sheet.querySelector('[aria-pressed="true"]').focus();
});

function nameDestinationTabs() {
  const tabs = document.getElementById('destination_tabs');
  if (!tabs) return;
  tabs.querySelectorAll('a[data-value]').forEach((link, index) => {
    const label = document.getElementById('dest_' + link.dataset.value + '_label');
    link.textContent = label?.value.trim() || 'Destination ' + (index + 1);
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
// Move the same bound control so switching the counter never rounds or
// overwrites an edited value.
$(document).on('shiny:bound change', '#count_mode', function () {
  const counted = this.querySelector('input:checked')?.value;
  const target = document.getElementById(counted ? 'counted_volume' : 'uncounted_volume');
  const field = document.getElementById('volume_ml')?.closest('.shiny-input-container');
  if (target && field && field.parentElement !== target) target.append(field);
});
$(document).on('click', '[data-remove-split]', function () {
  Shiny.setInputValue('remove_split', Number(this.dataset.removeSplit), {priority:'event'});
});

$(document).on('click', '.quantity-max', function () {
  const field = document.getElementById(this.getAttribute('aria-controls'));
  $(field).val(field.max).trigger('input').trigger('change');
});

// Keep one vessel in the source for a single destination. Otherwise each
// destination needs at least one, including a row still being filled out.
$(document).on('input change shiny:bound shiny:unbound', '#split_destinations input[type=number]', function () {
  const rows = this.closest('#split_destinations');
  const fields = [...rows.querySelectorAll('input[type=number].shiny-bound-input')];
  const original = Number(rows.dataset.quantity);
  const total = Math.min(Number(rows.dataset.available ?? original), original - (fields.length === 1 ? 1 : 0));
  const reserved = fields.map(el => Math.min(total, Math.max(1, Math.ceil(el.valueAsNumber) || 1)));
  const used = reserved.reduce((sum, n) => sum + n, 0);
  fields.forEach((field, i) => {
    const maximum = Math.max(0, total - used + reserved[i]);
    const button = document.getElementById(field.id + '-limit');
    field.max = maximum;
    button.textContent = 'Max ' + maximum;
    button.disabled = maximum === 0;
  });
});

$(document).on('click', '.recent-media button', function () {
  const input = document.getElementById(this.getAttribute('aria-controls'));
  $(input).val(this.textContent).trigger('input').trigger('change');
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

$(function () {
  // Only an open clock contributes a time to the record.
  const mode = new Shiny.InputBinding();
  mode.find = scope => $(scope).find('details.optional-time');
  mode.getValue = el => el.open ? 'pick' : 'day';
  mode.subscribe = (el,callback) => $(el).on('toggle.cultr',()=>callback(false));
  mode.unsubscribe = el => $(el).off('.cultr');
  Shiny.inputBindings.register(mode, 'cultr.optionalTime');

  // A range has a midpoint even when unset and snaps to steps of five.
  // Keep the explicit value independent of its thumb position.
  const slider = new Shiny.InputBinding();
  slider.find = scope => $(scope).find('.confluence-slider');
  slider.getValue = el => el.dataset.chosen === undefined ? null : Number(el.dataset.chosen);
  slider.subscribe = function (el, callback) {
    const clear = el.parentElement.querySelector('.confluence-clear');
    const toggle = el.parentElement.querySelector('.confluence-toggle');
    const output = el.parentElement.querySelector('output');
    const prompt = output.textContent;
    const reflect = () => {
      const value = el.dataset.chosen;
      output.textContent = el.type === 'number' ? '(%)' : value === undefined ? prompt : value + '%';
      if (clear) clear.disabled = value === undefined && !el.validity.badInput;
      if (el.type === 'range') el.setAttribute('aria-valuetext', value === undefined ? prompt : value + '%');
      else el.removeAttribute('aria-valuetext');
    };
    const choose = () => {
      if (el.value === '') delete el.dataset.chosen;
      else el.dataset.chosen = el.value;
      reflect();
      callback(false);
    };
    // Restore the exact reading even if the range thumb snaps to a step.
    $(el).on('quickvalue.cultr', (_,value) => {
      if (value == null) delete el.dataset.chosen;
      else el.dataset.chosen = String(value);
      el.value = value ?? (el.type === 'range' ? el.defaultValue : '');
      reflect();
      callback(false);
    }).on('input.cultr change.cultr', choose).on('click.cultr', event => {
      // A click forwarded by the label only focuses the slider.
      if (el.type === 'range' && event.detail) choose();
    }).on('keydown.cultr', event => {
      if (el.type === 'range' && (event.key === 'Enter' || event.key === ' ')) {
        event.preventDefault();
        choose();
      }
    });
    $(toggle).on('click.cultr', () => {
      const manual = el.type === 'range';
      if (!manual && (el.value || el.validity.badInput) && !el.reportValidity()) return;
      el.type = manual ? 'number' : 'range';
      if (manual) el.placeholder = '0–100';
      else el.removeAttribute('placeholder');
      el.step = manual ? 'any' : '5';
      el.required = manual && !clear;
      el.classList.toggle('form-control',manual);
      el.value = el.dataset.chosen ?? el.dataset.recorded ?? (manual ? '' : el.defaultValue);
      toggle.textContent = manual ? 'Use slider' : 'Enter number';
      reflect();
      el.focus();
      if (manual) el.select();
    });
    $(clear).on('click.cultr', () => {
      delete el.dataset.chosen;
      el.value = el.type === 'range' ? el.defaultValue : '';
      reflect();
      el.focus();
      callback(false);
    });
  };
  slider.unsubscribe = el => {
    $(el).off('.cultr');
    $(el.parentElement).find('.confluence-clear, .confluence-toggle').off('.cultr');
  };
  Shiny.inputBindings.register(slider, 'cultr.confluence');
  Shiny.addCustomMessageHandler('cultr-focus', id => document.getElementById(id)?.focus());
  Shiny.addCustomMessageHandler('cultr-labels', checks => {
    for (const check of checks) {
      const input = document.getElementById(check.id);
      const status = document.getElementById(check.id + '_status');
      if (!status || input.value.trim() !== check.label) continue;
      status.textContent = check.message;
      input.setAttribute('aria-invalid', String(check.conflict));
      const area = input.closest('.group-label-field').querySelector('.label-suggestions');
      const buttons = [];
      function suggestion(label, keep) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = keep ? 'group-link reuse-label' : 'group-link auto-label';
        button.dataset.label = label;
        if (!keep) button.dataset.forLabel = check.label;
        if (keep) button.dataset.reuseLabel = label;
        button.textContent = label + (keep ? ' · Keep' : ' · New');
        buttons.push(button);
      }
      for (const label of check.keep) suggestion(label, true);
      if (check.suggestion) suggestion(check.suggestion, false);
      area.replaceChildren(...buttons);
    }
  });
});
$(document).on('shiny:bound', '#edit_record', function () {
  if (document.querySelector('#record-review .important-omission')) this.focus();
  else document.getElementById('review-title')?.focus();
});
