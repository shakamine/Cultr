// The preview contains all eligible rows, including other inventory pages.
// Send only checked IDs. The server rechecks names and reservations on save.
$(function () {
  const rows = () => Array.from(document.querySelectorAll('#archive_panel tbody tr'));
  const checkbox = row => row.querySelector('input');
  const selected = () => rows().filter(row => checkbox(row).checked);
  function summarize() {
    const checked = selected();
    const counts = new Map();
    let released = 0;
    for (const {dataset} of checked) {
      for (const {label, needed} of JSON.parse(dataset.reservations)) {
        const n = (counts.get(label) || 0) + 1;
        counts.set(label, n);
        if (n === needed) released++;
      }
    }
    const hidden = checked.filter(row => row.hidden).length;
    const groups = checked.length === 1 ? '1 group' : checked.length + ' groups';
    const labels = released === 1 ? '1 label' : released + ' labels';
    document.getElementById('archive_summary').textContent =
      groups + ' selected' + (hidden ? ' (' + hidden + ' hidden)' : '') + ' · ' + labels + ' available for reuse';
    document.getElementById('archive_clear').hidden = !checked.length;
    const submit = document.getElementById('archive_submit');
    submit.disabled = !checked.length;
    submit.textContent = checked.length ? 'Archive ' + groups : 'Archive';
  }
  $(document).on('input', '#archive_filter', function () {
    const term = this.value.toLowerCase().trim();
    for (const row of rows()) {
      row.hidden = ![row.cells[0],row.cells[1]].some(cell => cell.textContent.toLowerCase().includes(term));
    }
    const empty = rows().every(row => row.hidden);
    document.getElementById('archive_empty').hidden = !empty;
    document.getElementById('archive_select').disabled = empty;
    summarize();
  });
  $(document).on('change', '#archive_panel input[type=checkbox]', summarize);
  $(document).on('click', '#archive_select', () => {
    const cutoff = document.querySelector('#archive_cutoff input').value;
    for (const row of rows()) {
      if (!row.hidden) checkbox(row).checked = row.dataset.ended <= cutoff;
    }
    summarize();
  });
  $(document).on('click', '#archive_clear', () => {
    for (const row of selected()) checkbox(row).checked = false;
    summarize();
  });
  $(document).on('click', '#archive_submit', () => {
    Shiny.setInputValue('archive_ids', selected().map(row => checkbox(row).value), {priority:'event'});
  });
});
