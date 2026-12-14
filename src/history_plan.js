// Record IDs, rather than row positions, keep a selection intact when the
// order is reversed. Discard records withdrawn by another session.
(() => {
  const selections = new Map();
  const key = (id,source) => (source ? 'source:' : 'main:') + id;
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
  window.cultrHistoryPlan = panel => {
    const group = panel.dataset.historyId;
    const source = !!panel.closest('#source_records');
    const id = key(group,source);
    const start = panel.querySelector('.history-plan-toggle');
    const count = panel.querySelector('.history-selection-count');
    const create = panel.querySelector('.history-create-schedule');
    const boxes = Array.from(panel.querySelectorAll('.history-select'));
    start.disabled = !boxes.length;
    function refresh() {
      const selected = selections.get(id);
      panel.classList.toggle('history-planning', !!selected);
      start.setAttribute('aria-pressed', String(!!selected));
      const eligible = boxes.filter(box => selected?.has(box.value));
      if (selected) selections.set(id,new Set(eligible.map(box => box.value)));
      for (const box of boxes) box.checked = !!selected?.has(box.value);
      create.disabled = !eligible.length;
      count.textContent = eligible.length + ' selected';
    }
    start.addEventListener('click', () => {
      selections.set(id,new Set());
      refresh();
      panel.querySelector('.history-plan-close').focus({preventScroll:true});
    });
    panel.querySelector('.history-plan-close').addEventListener('click', () => {
      selections.delete(id);
      refresh();
      start.focus({preventScroll:true});
    });
    panel.addEventListener('change',event => {
      const box = event.target;
      if (!box.matches('.history-select')) return;
      const selected = selections.get(id);
      if (box.checked) selected.add(box.value);
      else selected.delete(box.value);
      refresh();
    });
    create.addEventListener('click', () => {
      const ids = Array.from(selections.get(id));
      if (ids.length) Shiny.setInputValue('history_plan_pick',{group_id:group,source,ids},{priority:'event'});
    });
    refresh();
  };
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
