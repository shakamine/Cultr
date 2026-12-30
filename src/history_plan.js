// Record IDs, rather than row positions, keep a selection intact when the
// order is reversed. Discard records withdrawn by another session.
(() => {
  const selections = new Map();
  // Reusing one candidate for two different Compare references is two drafts.
  const key = (id,source,reference) => (source ? 'source:'+(reference || '')+':' : 'main:') + id;
  const {dayNumber,add,dayText,weekday} = window.cultrDates;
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
  window.cultrHistoryPlan = (panel, updateHistory, browse) => {
    const group = panel.dataset.historyId;
    const dialog = panel.closest('#source_records');
    const source = !!dialog;
    const id = key(group,source,panel.dataset.reuseTarget);
    const start = panel.querySelector('.history-plan-toggle');
    const close = panel.querySelector('.history-plan-close');
    const count = panel.querySelector('.history-selection-count');
    const review = panel.querySelector('.history-show-selected');
    const selectMatches = panel.querySelector('.history-select-matches');
    const create = panel.querySelector('.history-create-schedule');
    const planHeading = panel.querySelector('.history-columns span:nth-child(2)');
    const shortcut = panel.querySelector('.history-plan-shortcut');
    const assignment = shortcut.querySelector('.history-plan-target');
    const changeTarget = shortcut.querySelector('.history-plan-change');
    const day = shortcut.querySelector('input[type=date]');
    const dayName = shortcut.querySelector('.history-plan-weekday');
    const steps = shortcut.querySelectorAll('[data-day-step]');
    const copy = Object.fromEntries(['amounts','time','notes'].map(name =>
      [name,shortcut.querySelector('[id$="-copy-'+name+'"]')]));
    const boxes = Array.from(panel.querySelectorAll('.history-select'));
    let filtered = false;
    start.disabled = !boxes.length;
    // The clock always opens in browse mode. Keep the current mode on the
    // dialog so that changing sort order does not reset it or lose picks.
    function begin() {
      const selected = selections.get(id) || {ids:new Set(),dialogs:new WeakSet()};
      selections.set(id,selected);
      if (dialog) dialog.dataset.reuse = 'true';
      return selected;
    }
    let plan = panel.dataset.reuseTarget ?
      (dialog.dataset.reuse && boxes.length ? begin() : null) : selections.get(id);
    function syncMode() {
      panel.classList.toggle('history-planning', !!plan);
      start.setAttribute('aria-pressed', String(!!plan));
      if (dialog) {
        const title = dialog.closest('.modal-content').querySelector('.modal-title');
        title.querySelector('span').textContent = plan ? 'Reuse in Plans' : 'Group history';
        title.querySelector('.help-open').dataset.help = plan ? 'plan-from-history' : 'history';
      }
      // Reopening the clock restores picks only when Reuse starts. Drop
      // withdrawn records then, but keep picks hidden by History filters.
      if (plan) {
        plan.ids = new Set(boxes.filter(box => plan.ids.has(box.value)).map(box => box.value));
        if (!plan.ids.size) {
          plan.review = false;
          // A dialog can show several generations. Start each group's empty
          // draft from History once, then keep its filter on sort and Back.
          if (!plan.filters || (dialog && !plan.dialogs.has(dialog)))
            plan.filters = {...browse.filters};
        }
        if (dialog) plan.dialogs.add(dialog);
      }
      for (const box of boxes) box.checked = !!plan?.ids.has(box.value);
      const year = plan && window.cultrPlanTarget().today?.slice(0,4);
      for (const time of panel.querySelectorAll('.history-date > time')) {
        const date = time.dateTime;
        time.textContent = dayText(date).slice(date.slice(0,4)===year ? 5 : 0);
      }
    }
    // A hidden record still anchors the draft. Registration can have an
    // earlier effective date than other rows on the same recording day.
    function updateDates(selected,today) {
      const dates = selected.map(box=>dayNumber(box.dataset.reuseDay || box.closest('.history-day').dataset.day));
      const first = Math.min(...dates);
      day.max = selected.length ? add('9999-12-31',first-Math.max(...dates)) : '9999-12-31';
      const valid = day.validity.valid;
      dayName.textContent = valid ? weekday(day.value) : '—';
      for (const step of steps)
        step.disabled = !valid || day.value===(step.dataset.dayStep==='1' ? day.max : day.min);
      create.disabled = !selected.length || !valid;
      for (const badge of panel.querySelectorAll('.history-projected')) badge.remove();
      if (!valid) return;
      selected.forEach((box,i)=>{
        const row = box.closest('.history-item');
        if (row.hidden) return;
        const section = row.closest('.history-day');
        const registration = section.querySelector('.history-select[data-reuse-day]');
        const mixed = registration && registration.dataset.reuseDay!==section.dataset.day &&
          section.querySelectorAll('.history-item').length>1;
        const parent = mixed ? row : section.querySelector('.history-date');
        if (parent.querySelector('.history-projected')) return;
        const offset = dates[i]-first;
        const date = add(day.value,offset);
        const projected = document.createElement('span');
        projected.className = 'history-projected';
        const badge = document.createElement('span');
        badge.className = 'history-reuse-offset';
        badge.textContent = 'Day +'+offset;
        const time = document.createElement('time');
        time.dateTime = date;
        time.textContent = date.slice(0,4)===today?.slice(0,4) ? dayText(date).slice(5) : dayText(date);
        projected.append(badge,time);
        if (mixed) row.prepend(projected);
        else parent.append(projected);
      });
    }
    function updateShortcut(selected) {
      const owners = new Set(selected.map(box=>box.closest('.history-item').dataset.eventGroup));
      const direct = owners.size===1 && !selected.some(box=>box.hasAttribute('data-branch'));
      const {target,today} = window.cultrPlanTarget(direct ? panel.dataset.reuseTarget || [...owners][0] : null);
      shortcut.hidden = false;
      assignment.hidden = !target;
      planHeading.textContent = target ? target.label+' plan' : 'Plan';
      if (target) {
        shortcut.dataset.target = target.id;
        assignment.querySelector('strong').textContent = target.label +
          (panel.dataset.reuseTarget ? ' · '+target.id.slice(0,8) : '');
      }
      plan.options ??= {start:today,amounts:true,time:false,notes:false};
      if (day.value!==plan.options.start) day.value = plan.options.start;
      for (const [key,input] of Object.entries(copy)) input.checked = plan.options[key];
      updateDates(selected,today);
    }
    shortcut.addEventListener('input',event => {
      if (event.target===day) {
        plan.options.start = day.value;
        updateCount();
      }
      for (const [key,input] of Object.entries(copy)) plan.options[key] = input.checked;
    });
    for (const step of steps) step.addEventListener('click',()=>{
      plan.options.start = add(day.value,Number(step.dataset.dayStep));
      updateCount();
    });
    const matches = () => boxes.filter(box=>!box.closest('.history-item').hidden);
    function updateCount(hasFilter=filtered) {
      filtered = hasFilter;
      if (!plan) {
        shortcut.hidden = true;
        for (const badge of panel.querySelectorAll('.history-projected')) badge.remove();
        return;
      }
      const selected = boxes.filter(box=>box.checked);
      const hidden = selected.filter(box=>box.closest('.history-item').hidden).length;
      const summary = plan.ids.size + ' selected' + (hidden ? ' · ' + hidden + ' hidden' : '');
      if (count.textContent !== summary) count.textContent = summary;
      create.textContent = selected.length ? 'Preview ('+selected.length+')' : 'Preview';
      const found = filtered && !plan.review ? matches() : [];
      selectMatches.hidden = found.length<2;
      selectMatches.disabled = found.every(box=>box.checked);
      selectMatches.textContent = 'Select matches ('+found.length+')';
      review.hidden = !plan.ids.size;
      review.textContent = plan.review ? 'Back to history' : 'Show selected';
      updateShortcut(selected);
    }
    selectMatches.addEventListener('click', () => {
      for (const box of matches()) plan.ids.add(box.value);
      syncMode();
      updateCount();
    });
    start.addEventListener('click', () => {
      plan = begin();
      if (!dialog) plan.windowTop = window.scrollY;
      syncMode();
      browse.restore();
      if (!dialog) window.scrollTo(0,0);
      close.focus({preventScroll:true});
    });
    close.addEventListener('click', () => {
      const windowTop = plan?.windowTop;
      selections.delete(id);
      if (dialog) delete dialog.dataset.reuse;
      plan = null;
      syncMode();
      browse.restore();
      if (windowTop != null && panel.getClientRects().length) window.scrollTo(0,windowTop);
      start.focus({preventScroll:true});
    });
    review.addEventListener('click', () => {
      plan.review = !plan.review;
      updateHistory();
    });
    // Native summary activation (Enter or Space) still controls details.
    // A pointer on the row selects it, except for the disclosure arrow.
    panel.addEventListener('click',event => {
      if (!plan || !event.detail || event.target.closest('.history-chevron')) return;
      const summary = event.target.closest('.history-event > summary');
      if (!summary) return;
      const box = summary.closest('.history-item').querySelector('.history-select');
      if (!box) return;
      event.preventDefault();
      box.click();
    });
    panel.addEventListener('change',event => {
      const box = event.target;
      if (!box.matches('.history-select')) return;
      if (box.checked) plan.ids.add(box.value);
      else plan.ids.delete(box.value);
      if (!plan.review) return updateCount();
      if (!plan.ids.size) plan.review = false;
      updateHistory();
      (plan.review ? review : close).focus();
    });
    function open(change) {
      const ids = Array.from(plan.ids);
      if (!ids.length) return;
      const pick = {group_id:group,source,ids,options:plan.options};
      if (!day.reportValidity()) return;
      if (!change && !assignment.hidden) pick.target = shortcut.dataset.target;
      Shiny.setInputValue('history_plan_pick',pick,{priority:'event'});
    }
    create.addEventListener('click', () => open(false));
    changeTarget.addEventListener('click', () => open(true));
    syncMode();
    return {
      get filters() { return plan?.filters ?? browse.filters; },
      reviewedIds: () => plan?.review ? plan.ids : null,
      updateCount
    };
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
