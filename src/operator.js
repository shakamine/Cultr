$(function () {
  const key = 'cultr.operator.' + location.pathname;
  const dialog = document.getElementById('operator_dialog');
  const field = document.getElementById('operator_value');
  const button = document.getElementById('operator_open');
  let name = '';
  function display(value) {
    name = value.trim().slice(0, 120);
    document.getElementById('operator_label').textContent = name || 'Unknown';
    button.title = 'Edit operator name' + (name ? ' · ' + name : '');
    Shiny.setInputValue('operator_name', name);
  }
  $(document).on('shiny:connected', () => {
    try { display(localStorage.getItem(key) || ''); }
    catch { display(name); }
  });
  window.addEventListener('storage', e => {
    if (e.key === key) display(e.newValue || '');
  });
  button.addEventListener('click', () => {
    field.value = name;
    dialog.showModal();
    field.select();
  });
  document.getElementById('operator_cancel').addEventListener('click', () => dialog.close());
  dialog.querySelector('form').addEventListener('submit', e => {
    e.preventDefault();
    display(field.value);
    try {
      if (name) localStorage.setItem(key, name);
      else localStorage.removeItem(key);
    } catch { /* Use the name in this tab if browser storage is disabled. */ }
    dialog.close();
  });
});
