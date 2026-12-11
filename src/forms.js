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
