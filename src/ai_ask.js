// Only the page identifiers are retained for retries. Form fields are per question.
function cultrQuestionClient(current) {
  const visible = selector => {
    const node = document.querySelector(selector);
    return node?.getClientRects().length ? node : null;
  };
  function currentPage() {
    if (visible('#help_page')) return {name:'help'};
    // A group opened from an answer takes precedence over the page underneath.
    const history = visible('#shiny-modal [data-history-id]');
    if (history) return {name:'history',group_id:history.dataset.historyId};
    if (visible('#backup_page')) return {name:'backup'};
    const plans = visible('#plans_view');
    if (plans) return {name:'plans',plan_ids:plans.dataset.planIds?.split(' ').filter(Boolean),
      group_ids:plans.dataset.groupIds?.split(' ').filter(Boolean)};
    if (visible('#reference_page')) return {name:'reference'};
    if (visible('#lineage_page')) return {name:'lineage',
      group_id:visible('#lineage_view [data-selected-id]')?.dataset.selectedId};
    if (visible('#compare_page')) {
      const ids = Array.from(document.querySelectorAll('#compare_page [data-series]'),n=>n.dataset.series);
      return {name:'compare',group_id:ids[0],group_ids:ids};
    }
    const group = visible('#history_page [data-history-id]');
    if (group) return {name:'history',group_id:group.dataset.historyId};
    return {name:document.getElementById('inventory').value};
  }
  function snapshot(attachment) {
    let page = currentPage();
    // Never fall back to History or the Plans filters for an ambiguous schedule.
    const schedule = attachment && visible('#plan_dialog')?.querySelector('.pe-form');
    if (schedule) page = {name:page.name};
    // Preview and Void can hide the controls without changing the owner.
    const form = schedule || visible('#shiny-modal')?.querySelector('.record-form');
    const group = form?.dataset.groupId;
    if (group) {
      // These views can open History from chat but have no group of their own.
      if (['frozen','backup','reference'].includes(page.name)) return {name:'history',group_id:group};
      page.group_id = group;
    }
    return page;
  }
  function send(action) {
    Shiny.setInputValue('ai_question',action,{priority:'event'});
  }
  Shiny.addCustomMessageHandler('cultr-answer',detail => {
    document.dispatchEvent(new CustomEvent('cultr-answer',{detail}));
  });
  return {
    currentPage,
    ask({question,history=[],selection,revision,chat_id,unsaved_form,page=snapshot(unsaved_form)}) {
      const saved = current();
      send({op:'ask',question,history:history.slice(-5),page,chat_id,unsaved_form,
        selection:selection ?? saved.selection,revision:revision ?? saved.revision,
        confirm_external:saved.confirm_external});
      return page;
    },
    confirm(token) { send({op:'confirm',token}); },
    cancel() { send({op:'cancel'}); }
  };
}
