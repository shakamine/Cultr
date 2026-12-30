// Read only the editable controls in one Cultr form. The review and the
// outgoing question use the same projection, never serialized form HTML.
function cultrFormAttachment(isBusy) {
  const el = name => document.getElementById('ask_'+name);
  const share = el('share'), include = el('include'), sensitive = el('sensitive');
  const review = el('review'), values = el('values');
  let source, owner;

  function caption(node) {
    if (!node) return '';
    // The editor keeps the field name before any weekday or optional hint.
    const name = node.querySelector(':scope > .pe-caption');
    if (name) return name.firstChild.textContent.trim();
    const copy = node.cloneNode(true);
    copy.querySelectorAll('button,input,select,textarea,svg').forEach(n=>n.remove());
    const prefix = copy.querySelector('.freeze-prefix');
    if (prefix && !source.querySelector('#include_freeze:checked')) prefix.remove();
    copy.querySelector('.edit-group')?.prepend(' · ');
    return copy.textContent.replace(/\s+/g,' ').trim();
  }
  function active(field) {
    // Closed conditions and inactive destinations differ. A destination
    // tab, collapsed schedule item or More options section still has values.
    if (field.disabled || field.closest('.selectize-control, .plan-transfer, .quick-link, .quick-other, details.optional-time:not([open]), #rename_remaining:not([open])')) return false;
    for (let n=field; n!==source; n=n.parentElement) {
      if (n.hidden || (n.hasAttribute('data-display-if') && getComputedStyle(n).display==='none')) return false;
    }
    return true;
  }
  function snapshot() {
    const schedule = source.matches('.pe-form');
    const title = schedule ? source.closest('.pe-editor').querySelector('.pe-header h2') :
      source.querySelector('#review-title') || source.closest('.modal-content').querySelector(':scope > .modal-header .modal-title');
    const subject = source.querySelector('.quick-nav strong, .thaw-stock strong');
    const name = [caption(title),subject?.textContent].filter(Boolean).join(' · ');
    const result = {title:name.slice(0,200),fields:[],partial:name.length>200};
    const rows = Array.from(source.querySelectorAll('.pe-row'));
    let budget = 4000;
    for (const field of source.querySelectorAll('input, select, textarea, #retained_quantity')) {
      const date = field.closest('.shiny-date-input');
      const key = schedule ? field.name : date?.id || field.id || field.name;
      if (!key || !active(field) || ['performed_slot','show_time','start'].includes(key)) continue;
      if (!sensitive.checked && (field.matches('textarea, [data-from-note]') ||
          /(^|_)(notes?|reason|performed_by|editor_name|operator_name|void_editor)$/.test(key))) continue;
      let label = field.labels?.[0] || date?.querySelector('label') || source.querySelector('#'+CSS.escape(key+'-label'));
      let value = field.value.trim();
      switch (field.type) {
        case 'radio':
          if (!field.checked) continue;
          value = caption(label) || value;
          label = field.closest('.shiny-input-radiogroup')?.querySelector('.control-label') ||
            field.closest('fieldset')?.querySelector(':scope > legend');
          break;
        case 'checkbox': value = field.checked ? 'Yes' : 'No'; break;
        case 'select-one': case 'select-multiple':
          value = Array.from(field.selectedOptions).filter(o=>o.value).map(o=>o.textContent.trim()).join(', ');
          break;
        case 'range':
          if (!field.matches('.confluence-slider')) continue;
          value = field.closest('.confluence-field').querySelector('.confluence-number').value;
          if (value) value += '%';
          break;
        case 'number': case 'text': case 'date': case 'time': case 'textarea': case 'output': break;
        default: continue;
      }
      const row = field.closest('.pe-row');
      if (row && key==='day') {
        const dates = Array.from(row.querySelectorAll('[data-pe-remove]'),b=>b.dataset.peRemove);
        if (dates.length>1) value = dates.join(', ');
      }
      // Internal IDs can have gaps after removal. Number destinations in display order within each item.
      let prefix = row ? 'Item '+(rows.indexOf(row)+1)+' · ' : '';
      const selector = '.destination, .split-row, .pe-amount-output';
      const dest = field.closest(selector);
      if (dest) {
        const destinations = Array.from((row || source).querySelectorAll(selector));
        prefix += 'Destination '+(destinations.indexOf(dest)+1)+' · ';
      }
      const text = prefix+(caption(label) || field.getAttribute('aria-label') || key.replaceAll('_',' '));
      const length = text.length+value.length;
      if (result.fields.length>=48 || length>budget || text.length>200 || value.length>2000) {
        result.partial = true;
        continue;
      }
      budget -= length;
      result.fields.push({label:text,value});
    }
    return result;
  }
  function render() {
    if (!source || !review.open) return;
    const draft = snapshot();
    el('form_title').textContent = draft.title;
    el('limit').hidden = !draft.partial;
    values.replaceChildren();
    for (const {label,value} of draft.fields) {
      const term = document.createElement('dt'), description = document.createElement('dd');
      term.textContent = label;
      description.textContent = value || '—';
      values.append(term,description);
    }
  }
  const changes = new MutationObserver(render);
  function resetReview() {
    review.open = false;
    sensitive.checked = false;
    review.querySelector('summary').textContent = 'Review fields';
    values.replaceChildren();
    el('form_title').textContent = '';
  }
  include.onchange = () => {
    review.hidden = !include.checked;
    resetReview();
  };
  sensitive.onchange = () => {
    review.querySelector('summary').textContent = sensitive.checked ? 'Extras included' : 'Review fields';
    render();
  };
  review.ontoggle = () => {
    changes.disconnect();
    if (!review.open || !source) return;
    render();
    changes.observe(source,{subtree:true,childList:true,attributeFilter:['hidden','style','open','disabled','data-chosen']});
  };
  // Quick entry reuses its inputs when the operator selects another group.
  const groupChange = new MutationObserver(resetReview);
  function updateVisibility() {
    share.hidden = !source || isBusy();
  }
  function connect(dialog) {
    // Void has its own inputs and discards the hidden correction underneath.
    const next = dialog?.querySelector('#record-review:has(#confirm_void), .record-form, .pe-form');
    if (source===next) return;
    changes.disconnect();
    groupChange.disconnect();
    $(source).off('input change',render);
    source = next;
    updateVisibility();
    // Switching from Freeze to Freeze & Passage replaces the modal while
    // carrying the same draft. Keep its opt-out, but never carry extras.
    if (next && owner!==dialog && !next.hasAttribute('data-continues-draft')) include.checked = true;
    owner = next ? dialog : null;
    review.hidden = !include.checked;
    resetReview();
    // Max and other helpers use jQuery triggers. These handlers also receive native events.
    $(source).on('input change',render);
    const group = source?.querySelector('.quick-nav strong');
    if (group) groupChange.observe(group,{childList:true});
  }
  return {
    connect,
    resetReview,
    updateVisibility,
    take() {
      if (!source?.isConnected || !include.checked) return;
      const draft = snapshot();
      resetReview();
      return draft;
    }
  };
}
