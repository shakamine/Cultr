// Keep the main and source histories independent. Shiny may replace either
// panel after a save, an order change or a refresh from a second client.
$(function () {
  const filters = new Map();
  const normalize = text => text.trim().replace(/\s+/g, ' ').toLocaleLowerCase();
  // Expanding an entry may add a schedule action. Search the record itself.
  const recordText = row => normalize(Array.from(row.querySelectorAll('.history-event > summary, .history-body'),
    el => el.textContent).join(' '));
  function mount(panel) {
    const key = panel.dataset.historyKey;
    const browsing = filters.get(key) || {};
    filters.set(key,browsing);
    const filter = panel.querySelector('.history-filter');
    const drawer = panel.querySelector('.history-filters');
    const operation = drawer.querySelector('select');
    const search = drawer.querySelector('input');
    const clear = panel.querySelector('.history-clear');
    const showVoided = panel.querySelector('.history-show-voided');
    const list = panel.querySelector('.history-list');
    const jumps = panel.querySelectorAll('[data-history-jump]');
    // Observe the entries too. Expanding a row can introduce overflow
    // without changing the height of the capped scroll area.
    const size = new ResizeObserver(() => {
      const fits = list.scrollHeight <= list.clientHeight + 1;
      for (const button of jumps) button.hidden = fits;
    });
    size.observe(list);
    size.observe(list.querySelector('.history-entries'));
    const plan = window.cultrHistoryPlan(panel, update, {filters:browsing, restore});
    function restore() {
      const {kind,text,open,voided,order,scrollTop} = plan.filters;
      operation.value = Array.from(operation.options).some(o => o.value === kind) ? kind : '';
      search.value = text ?? '';
      drawer.hidden = !open;
      if (showVoided) showVoided.checked = !!voided;
      update();
      list.scrollTop = order === panel.dataset.order ? scrollTop : 0;
    }
    function update() {
      const selectedOnly = plan.reviewedIds();
      panel.classList.toggle('history-selected-only', !!selectedOnly);
      const text = normalize(search.value);
      const kind = operation.value;
      const voided = !!showVoided?.checked;
      Object.assign(plan.filters, {text: search.value, kind, open: !drawer.hidden, voided,
        order: panel.dataset.order, scrollTop: list.scrollTop});
      filter.setAttribute('aria-expanded', String(!drawer.hidden));
      filter.classList.toggle('active', !!(text || kind));
      clear.hidden = !text && !kind;
      let count = 0;
      for (const day of list.querySelectorAll('.history-day')) {
        const before = count;
        for (const row of day.querySelectorAll('.history-item')) {
          row.hidden = selectedOnly ? !selectedOnly.has(row.dataset.eventId)
            : (row.classList.contains('history-voided') && !voided)
            || (!!kind && row.dataset.eventKind !== kind)
            || (!!text && !recordText(row).includes(text));
          if (!row.hidden) count++;
        }
        day.hidden = count === before;
      }
      panel.querySelector('.history-empty').hidden = count !== 0;
      plan.updateCount(!!(text || kind));
    }
    restore();
    list.addEventListener('scroll', () => { plan.filters.scrollTop = list.scrollTop; });
    filter.addEventListener('click', () => {
      drawer.hidden = !drawer.hidden;
      update();
      if (!drawer.hidden) search.focus();
    });
    clear.addEventListener('click', () => {
      search.value = operation.value = '';
      update();
      (drawer.hidden ? filter : search).focus();
    });
    search.addEventListener('input', update);
    operation.addEventListener('change', update);
    showVoided?.addEventListener('change', update);
    for (const button of jumps) button.addEventListener('click', () => {
      const matches = list.querySelectorAll('.history-item:not([hidden])');
      if (!matches.length) return;
      const first = (button.dataset.historyJump === 'oldest') === (panel.dataset.order === 'asc');
      const target = matches[first ? 0 : matches.length - 1].querySelector('.history-event > summary');
      target.focus({preventScroll: true});
      target.scrollIntoView({block: 'nearest'});
    });
  }
  document.addEventListener('click', e => {
    const previous = e.target.closest('[data-previous-id]');
    if (previous) {
      const expand = previous.getAttribute('aria-expanded') !== 'true';
      for (const button of previous.parentElement.querySelectorAll('button')) {
        button.setAttribute('aria-expanded', String(expand && button === previous));
      }
      Shiny.setInputValue(previous.getAttribute('aria-controls') + '_pick',
        expand ? {child:previous.dataset.childId, id:previous.dataset.previousId} : null);
    }
    const changes = e.target.closest('.history-edited');
    if (changes) {
      const block = changes.closest('.history-item').querySelector('.history-changes');
      block.hidden = !block.hidden;
      changes.setAttribute('aria-expanded', String(!block.hidden));
    }
  });
  // Observe Shiny output replacements, including a source dialog opened later.
  new MutationObserver(records => {
    for (const record of records) for (const node of record.addedNodes) {
      if (node.nodeType !== Node.ELEMENT_NODE) continue;
      if (node.matches('.history-browser')) mount(node);
      else for (const panel of node.querySelectorAll('.history-browser')) mount(panel);
    }
  }).observe(document.body, {childList: true, subtree: true});
  document.querySelectorAll('.history-browser').forEach(mount);
});
