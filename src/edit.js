// Track the values as the controls bind, including dates and dynamically added rows.
$(function () {
  const values = new WeakMap();
  const value = el => el.type === 'radio' || el.type === 'checkbox' ? el.checked : el.value;
  function updateActions(form) {
    const saved = form.querySelectorAll('.destination:not(.added-destination),.split-row:not(.added-destination)');
    const structural = form.querySelector('.added-destination, .edit-changed :is(#edit_quantity,#edit_vials,#edit_passage,#harvested,[id^="harvest_"],[id$="_quantity"])');
    const mode = form.querySelector('.thaw-edit #performed_mode');
    const thawDate = mode && (mode.matches('.edit-changed') || form.querySelector('#performed_day.edit-changed') ||
      (mode.open && mode.querySelector('.edit-changed #performed_clock')));
    const culture = form.querySelector('.culture-settings .edit-changed, .carry-treatments.edit-changed');
    form.classList.toggle('edit-preview', saved.length < Number(form.dataset.savedRows) || !!structural || !!thawDate || !!culture);
  }
  $(document).on('shiny:bound', '.record-form[data-saved-rows] .carry-treatments', function () {
    const initial = this.dataset.ends;
    $(this).on('change', () => {
      this.classList.toggle('edit-changed', this.dataset.ends !== initial);
      updateActions(this.closest('.record-form'));
    });
  });
  $(document).on('shiny:bound', '.thaw-edit details.optional-time', function () {
    const initial = this.open;
    this.addEventListener('toggle', () => {
      this.classList.toggle('edit-changed', this.open !== initial);
      updateActions(this.closest('.record-form'));
    });
  });
  $(document).on('shiny:bound', '.record-form :input, .record-form .shiny-date-input, .record-form .shiny-input-radiogroup', function () {
    if (!this.closest('[data-saved-rows]')) return;
    // Confluence compares the exact numeric reading in its shared input binding.
    if (this.matches('.confluence-slider')) return;
    const elements = this.matches('input,select,textarea') ? [this] : this.querySelectorAll('input');
    for (const el of elements) if (!values.has(el)) values.set(el, value(el));
    if (this.id !== 'editor_name') return;
    const form = this.closest('.record-form');
    const list = form.querySelector('.destination-editor');
    if (list) new MutationObserver(() => updateActions(form)).observe(list,{childList:true,subtree:true});
    updateActions(form);
  });
  $(document).on('input change', '.record-form :input', function () {
    const form = this.closest('.record-form');
    if (!form.querySelector('#editor_name') || !values.has(this)) return;
    const field = this.closest('.form-group') || this;
    const changed = [...field.querySelectorAll('input,select,textarea')].some(el =>
      values.has(el) && value(el) !== values.get(el));
    field.classList.toggle('edit-changed',changed);
    updateActions(form);
  });
});
