// Disclosures are local to one list. Source and Thaw keep their own actions.
$(document).on('click', '.stock-heading, .stock-label', function () {
  const expand = this.getAttribute('aria-expanded') !== 'true';
  if (this.classList.contains('stock-heading')) {
    this.closest('tbody').classList.toggle('stock-folded', !expand);
  } else {
    const prior = this.closest('table').querySelector('.stock-label[aria-expanded=true]');
    if (prior) {
      prior.setAttribute('aria-expanded', 'false');
      prior.closest('tr').nextElementSibling.hidden = true;
    }
    this.closest('tr').nextElementSibling.hidden = !expand;
    if (expand) this.closest('tr').nextElementSibling.scrollIntoView({block:'nearest'});
  }
  this.setAttribute('aria-expanded', String(expand));
});

$(document).on('click', '.stock-filters', function () {
  const open = this.getAttribute('aria-expanded') !== 'true';
  this.setAttribute('aria-expanded', String(open));
  document.getElementById(this.getAttribute('aria-controls')).hidden = !open;
});

function clearStockOption(field) {
  if (field.type === 'checkbox') field.checked = false;
  else field.selectedIndex = 0;
  $(field).trigger('change');
}

$(document).on('change shiny:bound', '.stock-options :input', function () {
  const tools = this.closest('.stock-tools');
  const chips = tools.querySelector('.stock-chips');
  chips.replaceChildren();
  for (const field of tools.querySelectorAll('.stock-options select, .stock-options input:checked')) {
    if (field.selectedIndex <= 0) continue;
    const button = document.createElement('button');
    const label = field.type === 'checkbox' ? 'Including exhausted' : field.selectedOptions[0].textContent;
    button.type = 'button';
    button.textContent = label + ' ×';
    button.setAttribute('aria-label', 'Remove ' + label);
    button.onclick = () => {
      clearStockOption(field);
      tools.querySelector('.stock-filters').focus({preventScroll:true});
    };
    chips.append(button);
  }
});
$(document).on('click', '.stock-show-used, .stock-reset', function () {
  const tools = this.closest('#inventory_page, .stock-picker').querySelector('.stock-tools');
  if (this.matches('.stock-show-used')) {
    $(tools).find('input[type=checkbox]').prop('checked',true).trigger('change');
  } else {
    $(tools).find('.culture-search input').val('').trigger('input');
    tools.querySelectorAll('.stock-options select, .stock-options input').forEach(clearStockOption);
  }
  tools.querySelector('.stock-filters').focus({preventScroll:true});
});

// Leave ordinary redraws (especially History → Back) at the previous position.
$(document).on('click', '#groups_prev, #groups_next, #pick_prev, #pick_next', function () {
  const picker = this.closest('.stock-picker');
  if (!picker && $('#inventory').val() !== 'frozen') return;
  const table = picker ? picker.querySelector('#pick_table') : document.getElementById('current_table');
  table.scrollTop = 0;
  table.scrollIntoView({block:'start'});
});

function updateThawBalance(form) {
  const stock = form.querySelector('.thaw-stock');
  if (!stock) return;
  const field = form.querySelector('#vials');
  const balance = stock.querySelector('.stock-projection');
  const n = field.valueAsNumber, left = Number(field.max);
  const valid = Number.isInteger(n) && n > 0 && n <= left;
  balance.classList.toggle('invalid', !valid);
  balance.textContent = !left ? 'No vials left. Choose another lot.'
    : valid ? `Vials remaining  ${left} → ${left-n}`
    : `Enter a whole number from 1 to ${left}.`;
  const shortage = stock.querySelector('.stock-shortage');
  const planned = Number(stock.dataset.planned || 0);
  shortage.hidden = !left || planned <= left;
  if (!shortage.hidden) shortage.textContent = `${planned} planned, ${left} available. Enter the actual count.`;
}

$(document).on('shiny:bound input change', '.record-form #vials', function () {
  updateThawBalance(this.closest('.record-form'));
});

$(function () {
  Shiny.addCustomMessageHandler('cultr-stock-left', ({token,left}) => {
    const form = document.querySelector('.record-form');
    if (form?.dataset.formToken !== token) return;
    const field = form.querySelector('#vials'), limit = form.querySelector('#vials-limit');
    if (Number(field.max) === left) return;
    field.max = left;
    limit.textContent = 'Max ' + left;
    limit.disabled = !left;
    updateThawBalance(form);
  });
});

$(document).on('click', '#pick_back', function () {
  const source = document.getElementById(this.dataset.origin);
  this.closest('#stock_history').remove();
  (source || document.getElementById('pick_search'))?.focus({preventScroll:true});
});

$(document).on('click', '[data-thaw-id], [data-use-external]', function () {
  const plan = this.closest('.stock-picker')?.dataset.planKey;
  Shiny.setInputValue('pick_stock', {
    plan, id:this.dataset.thawId, external:this.hasAttribute('data-use-external')
  }, {priority:'event'});
});
