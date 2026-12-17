$(function () {
  // An explicit visit starts a new order. The named return from a group
  // preserves the list position, even after recording an observation.
  let reopen = 0;
  const refreshOrder = () => Shiny.setInputValue('inventory_reopened', ++reopen);
  $('#tab_cultures').on('click', refreshOrder);

  $(document).on('click', '#review_batch, .saved-notice button, .saved-batch [data-saved-edit]', function () {
    if (!this.closest('.saved-batch') && document.querySelector('#shiny-modal, dialog[open]')) return;
    if (this.id === 'review_batch') {
      Shiny.setInputValue('review_batch', true, {priority:'event'});
    } else if (this.classList.contains('dismiss-saved')) {
      Shiny.setInputValue('dismiss_saved', true, {priority:'event'});
    } else if (this.dataset.savedEdit) {
      Shiny.setInputValue('pick_correction', {id:this.dataset.savedEdit, saved:true}, {priority:'event'});
    } else if (this.dataset.savedView) {
      window.cultrShowCultures();
      Shiny.setInputValue('saved_culture', this.dataset.savedView, {priority:'event'});
    }
  });
});
