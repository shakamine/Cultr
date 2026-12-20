// Capture the current view once, at Send. Never copy form values or page text.
function cultrQuestionClient(current) {
  function snapshot() {
    const visible = selector => {
      const node = document.querySelector(selector);
      return node?.getClientRects().length ? node : null;
    };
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
    const group = visible('#details .detail[data-group-id]');
    if (group) return {name:'history',group_id:group.dataset.groupId};
    return {name:document.getElementById('inventory').value};
  }
  function send(action) {
    Shiny.setInputValue('ai_question',action,{priority:'event'});
  }
  Shiny.addCustomMessageHandler('cultr-answer',detail => {
    document.dispatchEvent(new CustomEvent('cultr-answer',{detail}));
  });
  return {
    ask({question,history=[],selection,revision,page=snapshot(),chat_id}) {
      const saved = current();
      send({op:'ask',question,history:history.slice(-5),page,chat_id,
        selection:selection ?? saved.selection,revision:revision ?? saved.revision,
        confirm_external:saved.confirm_external});
      return page;
    },
    confirm(token) { send({op:'confirm',token}); },
    cancel() { send({op:'cancel'}); }
  };
}
