// The slider has an explicit unset state. Its midpoint is not an observation.
$(document).on('shiny:bound shiny:inputchanged', event => {
  const id = event.name || event.target.id;
  if (!['quick_feed', 'confluence_pct', 'performed_day', 'save_record', 'washed'].includes(id)) return;
  const form = document.querySelector('#shiny-modal .record-form');
  const save = document.getElementById('save_record');
  if (!form || !save || form.hasAttribute('data-saved-rows')) return;
  const quick = form.querySelector('.quick-entry');
  if (quick && id === 'performed_day' && event.value)
    quick.querySelector('.quick-day').textContent = event.value;
  if (!quick && !form.querySelector('#washed')) return;
  const feed = !quick || quick.querySelector('#quick_feed').checked;
  const observe = form.querySelector('#confluence_pct').hasAttribute('data-chosen');
  save.disabled = !observe && !feed;
  save.textContent = feed ? (observe ? 'Save observation & feed' : 'Save feed')
                          : (observe ? 'Save observation' : 'Save');
});
