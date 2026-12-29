$(function () {
  // An explicit visit starts a new order. The named return from a group
  // preserves the list position, even after recording an observation.
  let reopen = 0;
  const refreshOrder = () => Shiny.setInputValue('inventory_reopened', ++reopen);
  $('#tab_cultures').on('click', refreshOrder);

  const bar = document.getElementById('save_bar');
  let current, stop;
  let plans=[];
  const count=(n,word)=>n+' '+word+(n===1?'':'s');
  function startTimer(receipt) {
    stop=window.cultrFeedback.expire(receipt,Number(receipt.dataset.seconds),dismiss);
  }

  // Match by performed event, never by a label or the filtered Plans view.
  // The server checks the chosen item and event again in the link transaction.
  function recordPlan(slot) {
    const {linkEvent,kinds,sources,performed,optOut}=slot.dataset;
    const inDetails=!slot.parentElement.matches('.saved-notice');
    const completed=plans.find(i=>i.event_id===linkEvent && i.status==='completed');
    slot.hidden=true;
    slot.replaceChildren();
    if (completed) {
      if (inDetails) {
        const title=completed.kind==='feed'?'Feed':completed.title;
        slot.textContent=['Completed',title,completed.plan_name,completed.day || 'Date open',completed.time].filter(Boolean).join(' · ');
        slot.hidden=false;
      }
      return {completed};
    }
    const groups=sources.split(' '), types=kinds.split(' ');
    const choices=plans.filter(i=>i.status==='pending' && !i.planned_id && types.includes(i.kind)
      && (!i.group_id || groups.includes(i.group_id)));
    if (!choices.length) return {};
    const day=performed.slice(0,10);
    const same=groups.flatMap(group=>types.flatMap(kind=>window.cultrSameDayPlans(choices,group,kind,day)));
    const open=()=>{
      window.cultrLinkRecord(slot,[...same,...choices.filter(i=>!same.includes(i))]);
      const receipt=slot.closest('.saved-notice');
      if (!receipt) return;
      stop();
      document.getElementById('plan_dialog').addEventListener('close',()=>{
        if (receipt.isConnected) startTimer(receipt);
      },{once:true});
    };
    if (inDetails) {
      const button=document.createElement('button');
      button.type='button';
      button.className='group-link';
      button.textContent='Link to plan';
      button.onclick=open;
      slot.append(button);
      slot.hidden=false;
    }
    return {slot,open,suggest:!optOut && same.length>0};
  }

  function review(root) {
    const links=Array.from(root.querySelectorAll('.saved-plan'),recordPlan);
    const completed=links.filter(link=>link.completed).length;
    const suggestions=links.filter(link=>link.suggest);
    const totals=root.querySelector('.saved-totals');
    const groups=Number(totals.dataset.groups), records=Number(totals.dataset.records);
    const prompt=root.querySelector('.saved-suggestion');
    totals.textContent=completed || suggestions.length ? [
      (!prompt || groups===1) && count(groups,'group'),count(records,'record'),
      count(completed,'plan item')+' completed'
    ].filter(Boolean).join(' · ') : '';
    if (!prompt) return;
    prompt.hidden=!suggestions.length;
    if (!suggestions.length) return;
    root.dataset.seconds='10';
    prompt.textContent='Link to plan'+(suggestions.length>1?' · '+count(suggestions.length,'record'):'');
    prompt.onclick=()=>{
      if (suggestions.length===1) return suggestions[0].open();
      root.querySelector('details').open=true;
      suggestions[0].slot.querySelector('button').focus();
    };
  }
  window.cultrSavedPlans=items=>{
    plans=items;
    document.querySelectorAll('.saved-notice,.saved-batch').forEach(review);
    document.querySelectorAll('.history-event[open] .saved-plan').forEach(recordPlan);
  };
  $(document).on('shown.bs.modal','#shiny-modal',function(){
    const batch=this.querySelector('.saved-batch');
    if (batch) review(batch);
  });
  document.addEventListener('toggle',e=>{
    if (!e.target.matches('.history-event')) return;
    const slot=e.target.querySelector('.saved-plan');
    if (slot && e.target.open) recordPlan(slot);
  },true);
  function dismiss(notify=true) {
    if (!current) return;
    stop();
    bar.replaceChildren();
    if (notify) Shiny.setInputValue('dismiss_saved',current,{priority:'event'});
    current=null;
  }
  Shiny.addCustomMessageHandler('cultr-dismiss',id=>{if (current===id) dismiss(false);});
  Shiny.addCustomMessageHandler('cultr-saved',({id,html,groups,events})=>{
    dismiss(false);
    current=id;
    // The server renders escaped Shiny tags for this receipt.
    bar.innerHTML=html;
    const receipt=bar.firstElementChild;
    review(receipt);
    const plan=window.cultrPlanReceipt(events);
    if (plan) {
      plan.className='group-link';
      plan.textContent='View plan';
      plan.addEventListener('click',()=>dismiss());
      receipt.lastElementChild.before(plan);
    }
    startTimer(receipt);
    for (const name of document.querySelectorAll('#current_table [data-culture-id]')) {
      if (groups.includes(name.dataset.cultureId))
        window.cultrFeedback.mark(name.closest('article,tr'),'saved');
    }
  });
  window.cultrDismissSaved=()=>dismiss();
  $(document).on('click','#backup_open,#masters,#mobile_masters',()=>dismiss());

  $(document).on('click', '#review_batch, .saved-notice button, .saved-batch [data-saved-edit]', function () {
    if (!this.closest('.saved-batch') && document.querySelector('#shiny-modal, dialog[open]')) return;
    if (this.id === 'review_batch') {
      Shiny.setInputValue('review_batch', true, {priority:'event'});
    } else if (this.classList.contains('dismiss-saved')) {
      dismiss();
    } else if (this.dataset.savedEdit) {
      Shiny.setInputValue('pick_correction', {id:this.dataset.savedEdit, saved:true}, {priority:'event'});
    } else if (this.dataset.savedView) {
      // The server still needs the receipt to validate this child ID.
      dismiss(false);
      window.cultrShowCultures();
      Shiny.setInputValue('saved_culture', this.dataset.savedView, {priority:'event'});
    }
  });
});
