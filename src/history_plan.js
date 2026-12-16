// Record IDs, rather than row positions, keep a selection intact when the
// order is reversed. Discard records withdrawn by another session.
(() => {
  const selections = new Map();
  const key = (id,source) => (source ? 'source:' : 'main:') + id;
  const {dayNumber,add,dayText} = window.cultrDates;
  // The same lab dates drive the day headings and the dates in the draft.
  // Use UTC midnight for arithmetic across daylight-saving changes.
  $(document).on('input change changeDate','#history_plan_start input',function() {
    const start = this.value;
    const valid = /^\d{4}-\d{2}-\d{2}$/.test(start) && Number.isFinite(dayNumber(start)) &&
      add(start,0)===start;
    for (const item of document.querySelectorAll('.history-offsets li')) {
      const time = item.querySelector('time');
      const date = valid ? add(start,Number(item.dataset.offset)) : '';
      time.dateTime = date;
      time.textContent = date ? dayText(date) : '—';
    }
  });
  // Only the displayed position changes when sibling destinations are added.
  // Preserve the selected option, including an operator's explicit override.
  document.addEventListener('change',event=>{
    const branch=event.target.closest('.history-plan-branch');
    if (!branch) return;
    const target=document.getElementById('history_target_'+branch.dataset.child);
    const option=target?.querySelector('option[value^="draft:"]');
    const position=event.target.checked ? branch.dataset.position : 1;
    if (option) option.textContent=option.textContent.replace(/^Destination \d+/, 'Destination '+position);
  });
  window.cultrHistoryPlan = (panel, updateHistory) => {
    const group = panel.dataset.historyId;
    const source = !!panel.closest('#source_records');
    const id = key(group,source);
    const start = panel.querySelector('.history-plan-toggle');
    const close = panel.querySelector('.history-plan-close');
    const count = panel.querySelector('.history-selection-count');
    const review = panel.querySelector('.history-show-selected');
    const create = panel.querySelector('.history-create-schedule');
    const boxes = Array.from(panel.querySelectorAll('.history-select'));
    start.disabled = !boxes.length;
    let plan = selections.get(id);
    if (panel.dataset.reuseTarget && boxes.length && !plan) {
      plan = {ids:new Set(),review:false};
      selections.set(id,plan);
    }
    if (plan) {
      plan.ids = new Set(boxes.filter(box => plan.ids.has(box.value)).map(box => box.value));
      if (!plan.ids.size) plan.review = false;
    }
    function syncMode() {
      panel.classList.toggle('history-planning', !!plan);
      start.setAttribute('aria-pressed', String(!!plan));
      for (const box of boxes) box.checked = !!plan?.ids.has(box.value);
    }
    // A filter can hide the first selection, but never moves Day 0.
    function updateHeadings() {
      const dates = boxes.filter(box=>box.checked)
        .map(box=>dayNumber(box.closest('.history-day').dataset.day));
      const first = dates.length ? Math.min(...dates) : null;
      for (const time of panel.querySelectorAll('.history-date time')) {
        const day = dayNumber(time.dateTime);
        if (first!==null && day>=first) {
          time.title ||= time.textContent;
          time.textContent = 'Day '+(day-first);
        } else if (time.title) {
          time.textContent = time.title;
          time.removeAttribute('title');
        }
      }
    }
    function updateCount() {
      if (!plan) return;
      const hidden = panel.querySelectorAll('.history-item[hidden] > .history-select:checked').length;
      const summary = plan.ids.size + ' selected' + (hidden ? ' · ' + hidden + ' hidden' : '');
      if (count.textContent !== summary) count.textContent = summary;
      create.disabled = !plan.ids.size;
      review.hidden = !plan.ids.size;
      review.textContent = plan.review ? 'Back to history' : 'Show selected';
    }
    start.addEventListener('click', () => {
      plan = {ids:new Set(), review:false};
      selections.set(id,plan);
      syncMode();
      updateCount();
      close.focus({preventScroll:true});
    });
    close.addEventListener('click', () => {
      selections.delete(id);
      plan = null;
      syncMode();
      updateHeadings();
      updateHistory();
      start.focus({preventScroll:true});
    });
    review.addEventListener('click', () => {
      plan.review = !plan.review;
      updateHistory();
    });
    panel.addEventListener('change',event => {
      const box = event.target;
      if (!box.matches('.history-select')) return;
      if (box.checked) plan.ids.add(box.value);
      else plan.ids.delete(box.value);
      updateHeadings();
      if (!plan.review) return updateCount();
      if (!plan.ids.size) plan.review = false;
      updateHistory();
      (plan.review ? review : close).focus();
    });
    create.addEventListener('click', () => {
      const ids = Array.from(plan.ids);
      if (ids.length) Shiny.setInputValue('history_plan_pick',{group_id:group,source,ids},{priority:'event'});
    });
    syncMode();
    if (plan?.ids.size) updateHeadings();
    return {reviewedIds: () => plan?.review ? plan.ids : null, updateCount};
  };
  window.cultrHistoryPlan.hasSelection = () => [...selections.values()].some(plan => plan.ids.size > 0);
  $(function () {
    Shiny.addCustomMessageHandler('cultr-history-planned',({id,source}) => {
      selections.delete(key(id,source));
      for (const panel of document.querySelectorAll('.history-browser')) {
        if (panel.dataset.historyId===id && !!panel.closest('#source_records')===source)
          panel.querySelector('.history-plan-close').click();
      }
    });
  });
})();
