// Record IDs, rather than row positions, keep a selection intact when the
// order is reversed. Discard records withdrawn by another session.
(() => {
  const selections = new Map();
  // Reusing one candidate for two different Compare references is two drafts.
  const key = (id,source,reference) => (source ? 'source:'+(reference || '')+':' : 'main:') + id;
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
    const id = key(group,source,panel.dataset.reuseTarget);
    const start = panel.querySelector('.history-plan-toggle');
    const close = panel.querySelector('.history-plan-close');
    const count = panel.querySelector('.history-selection-count');
    const review = panel.querySelector('.history-show-selected');
    const selectMatches = panel.querySelector('.history-select-matches');
    const create = panel.querySelector('.history-create-schedule');
    const shortcut = panel.querySelector('.history-plan-shortcut');
    const changeTarget = shortcut.querySelector('.history-plan-change');
    const day = shortcut.querySelector('input[type=date]');
    const copy = Object.fromEntries(['amounts','time','notes'].map(name =>
      [name,shortcut.querySelector('[id$="-copy-'+name+'"]')]));
    const boxes = Array.from(panel.querySelectorAll('.history-select'));
    let filtered = false;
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
        .map(box=>dayNumber(box.dataset.reuseDay || box.closest('.history-day').dataset.day));
      const first = dates.length ? Math.min(...dates) : null;
      for (const badge of panel.querySelectorAll('.history-reuse-offset')) badge.remove();
      for (const time of panel.querySelectorAll('.history-date time')) {
        const section=time.closest('.history-day');
        const start=section.querySelector('.history-select[data-reuse-day]:checked');
        const backdated=start && start.dataset.reuseDay!==time.dateTime;
        // One recording date can cover several planned days. Keep the calendar
        // heading in that case and label the selected records individually.
        const mixed=backdated && section.querySelectorAll('.history-item').length>1;
        if (mixed) for (const box of section.querySelectorAll('.history-select:checked')) {
          const badge=document.createElement('span');
          badge.className='history-reuse-offset';
          badge.textContent='Day '+(dayNumber(box.dataset.reuseDay || time.dateTime)-first)+' · ';
          box.closest('.history-item').querySelector('.history-headline').prepend(badge);
        }
        const day=dayNumber(backdated?start.dataset.reuseDay:time.dateTime);
        if (!mixed && first!==null && day>=first) {
          time.title ||= time.textContent;
          time.textContent = 'Day '+(day-first);
        } else if (time.title) {
          time.textContent = time.title;
          time.removeAttribute('title');
        }
      }
    }
    function updateShortcut(selected) {
      const owners = new Set(selected.map(box=>box.closest('.history-item').dataset.eventGroup));
      const target = owners.size===1 && !selected.some(box=>box.hasAttribute('data-branch')) &&
        window.cultrPlanTarget(panel.dataset.reuseTarget || [...owners][0]);
      shortcut.hidden = !target;
      create.textContent = target ? 'Open new schedule' : 'Create schedule';
      if (!target) return;
      shortcut.dataset.target = target.id;
      shortcut.querySelector('.history-plan-target strong').textContent = target.label +
        (panel.dataset.reuseTarget ? ' · '+target.id.slice(0,8) : '');
      plan.options ??= {start:target.today,amounts:true,time:false,notes:false};
      day.value = plan.options.start ?? '';
      for (const [key,input] of Object.entries(copy)) input.checked = plan.options[key];
    }
    shortcut.addEventListener('input',() => {
      if (!plan?.options) return;
      plan.options.start = day.value || null;
      for (const [key,input] of Object.entries(copy)) plan.options[key] = input.checked;
    });
    const matches = () => boxes.filter(box=>!box.closest('.history-item').hidden);
    function updateCount(hasFilter=filtered) {
      filtered = hasFilter;
      if (!plan) {
        shortcut.hidden = true;
        return;
      }
      const selected = boxes.filter(box=>box.checked);
      const hidden = selected.filter(box=>box.closest('.history-item').hidden).length;
      const summary = plan.ids.size + ' selected' + (hidden ? ' · ' + hidden + ' hidden' : '');
      if (count.textContent !== summary) count.textContent = summary;
      const found = filtered && !plan.review ? matches() : [];
      selectMatches.hidden = found.length<2;
      selectMatches.disabled = found.every(box=>box.checked);
      selectMatches.textContent = 'Select matches ('+found.length+')';
      create.disabled = !plan.ids.size;
      review.hidden = !plan.ids.size;
      review.textContent = plan.review ? 'Back to history' : 'Show selected';
      updateShortcut(selected);
    }
    selectMatches.addEventListener('click', () => {
      for (const box of matches()) plan.ids.add(box.value);
      syncMode();
      updateHeadings();
      updateCount();
    });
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
    function open(change) {
      const ids = Array.from(plan.ids);
      if (!ids.length) return;
      const pick = {group_id:group,source,ids,options:plan.options};
      if (!shortcut.hidden) {
        if (!day.reportValidity()) return;
        if (!change) pick.target = shortcut.dataset.target;
      }
      Shiny.setInputValue('history_plan_pick',pick,{priority:'event'});
    }
    create.addEventListener('click', () => open(false));
    changeTarget.addEventListener('click', () => open(true));
    syncMode();
    if (plan?.ids.size) updateHeadings();
    return {reviewedIds: () => plan?.review ? plan.ids : null, updateCount};
  };
  window.cultrHistoryPlan.hasSelection = () => [...selections.values()].some(plan => plan.ids.size > 0);
  // Canceling a draft leaves the checked records available for another try.
  window.cultrHistoryPlan.saved = ({id,source,reference}) => {
    const saved = key(id,source,reference);
    selections.delete(saved);
    for (const panel of document.querySelectorAll('.history-browser')) {
      if (key(panel.dataset.historyId,!!panel.closest('#source_records'),panel.dataset.reuseTarget)===saved)
        panel.querySelector('.history-plan-close').click();
    }
  };
})();
