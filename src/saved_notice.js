$(function () {
  // The Cultures tab is client-side. A return from a subpage also shows
  // the inventory, without necessarily passing through the tab.
  let reopen = 0;
  const refreshOrder = () => Shiny.setInputValue('inventory_reopened', ++reopen);
  $('#tab_cultures').on('click', refreshOrder);
  $('#inventory_page').on('shown', function (event) {
    if (event.target === this) refreshOrder();
  });

  $(document).on('click', '#review_batch, .saved-notice button, .saved-batch [data-saved-edit]', function () {
    if (!this.closest('.saved-batch') && document.querySelector('#shiny-modal, dialog[open]')) return;
    if (this.id === 'review_batch') {
      Shiny.setInputValue('review_batch', true, {priority:'event'});
    } else if (this.classList.contains('dismiss-saved')) {
      Shiny.setInputValue('dismiss_saved', true, {priority:'event'});
    } else if (this.dataset.savedEdit) {
      Shiny.setInputValue('pick_correction', {id:this.dataset.savedEdit, saved:true}, {priority:'event'});
    } else if (this.dataset.savedView) {
      if (!$('#inventory_page').is(':visible')) document.querySelector('.mast .brand').click();
      Shiny.setInputValue('saved_culture', this.dataset.savedView, {priority:'event'});
    }
  });
});
