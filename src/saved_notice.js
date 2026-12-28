$(function () {
  // An explicit visit starts a new order. The named return from a group
  // preserves the list position, even after recording an observation.
  let reopen = 0;
  const refreshOrder = () => Shiny.setInputValue('inventory_reopened', ++reopen);
  $('#tab_cultures').on('click', refreshOrder);

  const bar = document.getElementById('save_bar');
  let current, stop;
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
    const plan=window.cultrPlanReceipt(events);
    if (plan) {
      plan.className='group-link';
      plan.textContent='View plan';
      plan.addEventListener('click',()=>dismiss());
      receipt.lastElementChild.before(plan);
    }
    stop=window.cultrFeedback.expire(receipt,plan?10:Number(receipt.dataset.seconds),dismiss);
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
