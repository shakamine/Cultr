// Keep labels in each vessel picker scoped to that destination or form.
function displayVesselUnit(select) {
  const scope = select.closest('.vessel-scope');
  const unit = select.selectedOptions[0]?.dataset.unit || (select.id === 'unit' && select.value);
  if (!scope || !unit) return;
  const plurals = {dish: 'dishes', well: 'wells', flask: 'flasks'};
  for (const el of scope.querySelectorAll('.unit-singular')) el.textContent = unit;
  for (const el of scope.querySelectorAll('.unit-plural')) el.textContent = plurals[unit] || 'vessels';
}
$(document).on('change shiny:bound', 'select.vessel-picker, .vessel-scope select#unit', function () {
  displayVesselUnit(this);
});

// Compact screens show one side of the passage form at a time. Both sides
// remain mounted so crossing between them preserves all Shiny input values.
$(document).on('click', '[data-passage-step]', function () {
  const modal = this.closest('.modal-content');
  const sheet = modal.querySelector('.passage-sheet');
  const stage = this.dataset.passageStep;
  sheet.dataset.stage = stage;
  for (const button of sheet.querySelectorAll('[data-passage-step]')) {
    button.setAttribute('aria-pressed', String(button.dataset.passageStep === stage));
  }
  modal.querySelector('.modal-body').scrollTop = 0;
  if (this.classList.contains('step-next')) sheet.querySelector('[aria-pressed="true"]').focus();
});

function nameDestinationTabs() {
  const tabs = document.getElementById('destination_tabs');
  if (!tabs) return;
  const noun = tabs.closest('.split-editor') ? 'Group' : 'Destination';
  tabs.querySelectorAll('a[data-value]').forEach((link, index) => {
    const label = document.getElementById('dest_' + link.dataset.value + '_label');
    link.textContent = label?.value.trim() || noun + ' ' + (index + 1);
    link.title = link.textContent;
  });
}
$(document).on('input shiny:bound', '.destination input[id$="_label"]', nameDestinationTabs);
$(document).on('shown.bs.tab', '#destination_tabs a', nameDestinationTabs);

$(document).on('click', '#clear-search', function () {
  $('#search').val('').trigger('input').focus();
});
$(document).on('click', '[data-reuse-label]', function () {
  $('#dest_1_label').val(this.dataset.reuseLabel).trigger('input').focus();
});

// A fresh observation needs an explicit choice, even if the operator selects the midpoint.
$(function () {
  const slider = new Shiny.InputBinding();
  slider.find = scope => $(scope).find('.confluence-slider');
  slider.getValue = el => el.dataset.chosen ? el.valueAsNumber : null;
  slider.subscribe = function (el, callback) {
    const choose = () => {
      el.dataset.chosen = 'true';
      const label = el.value + '%';
      el.parentElement.querySelector('output').textContent = label;
      el.setAttribute('aria-valuetext', label);
      callback(false);
    };
    $(el).on('input.cultr change.cultr click.cultr', choose).on('keydown.cultr', event => {
      if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); choose(); }
    });
  };
  slider.unsubscribe = el => $(el).off('.cultr');
  Shiny.inputBindings.register(slider, 'cultr.confluence');
  Shiny.addCustomMessageHandler('cultr-focus', id => document.getElementById(id)?.focus());
});
$(document).on('shiny:bound', '#edit_record', () => document.getElementById('review-title')?.focus());
