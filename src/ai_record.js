// Check the real controls, including hidden destinations and withheld notes.
// This snapshot stays on the form and is independent of the AI attachment.
function watchRecord(form) {
  watchDraft(form);
  if (!form || form.hasUnsavedEntries) return;
  if (!form.dataset.recordKind) return; // Quick entry owns its tabs. Other dialogs stay open.
  function snapshot() {
    return JSON.stringify(Array.from(form.querySelectorAll(
      'input,textarea,select,details.optional-time,#rename_remaining,.carry-treatments'
    ), el => {
      if (el.matches('details')) return el.open;
      if (el.matches('.carry-treatments')) return el.dataset.ends;
      if (el.matches('.confluence-slider')) return el.dataset.chosen;
      if (el.matches('[type=radio],[type=checkbox]')) return el.checked;
      if (el.matches('select[multiple]')) return Array.from(el.selectedOptions,o=>o.value);
      return [el.id,el.value,el.validity?.badInput];
    }));
  }
  // Shiny finishes populating dates and operator defaults after showing a modal.
  let initial = snapshot(), interacted = false;
  for (const event of ['pointerdown','keydown','beforeinput','input','change'])
    form.addEventListener(event,()=>{interacted=true;},{capture:true,once:true});
  requestAnimationFrame(() => {
    if (!interacted && !form.draft?.assisted) initial = snapshot();
  });
  form.hasUnsavedEntries = () => form.dataset.continuesDraft==='true' || initial!==snapshot();
}

// Only the latest live response gets controls. Stored replies stay text.
function recordActions({button,node,notice,close,bottom,compact}) {
  let box, opening;
  const current = () => document.querySelector('#shiny-modal .record-form');
  function clear() {
    box?.remove();
    box = null;
  }
  function finish() {
    if (!opening) return;
    if (opening.content) opening.content.inert = false;
    opening = null;
    if (box) box.inert = false;
  }
  Shiny.addCustomMessageHandler('ask-record-error',message=>{
    finish();
    notice(message);
  });
  Shiny.addCustomMessageHandler('ask-fill',message=>{
    finish();
    clear();
    const form = current();
    if (!form || form.dataset.formToken!==message.token) return notice('The form changed. Ask again.');
    watchRecord(form);
    if (compact.matches) close();
    form.selectQuickGroup?.(message.group);
    form.draft.fill(message,notice);
  });
  Shiny.addCustomMessageHandler('ask-record-refresh',proposal=>{
    finish();
    if (box) show(box.parentElement,proposal,false);
    notice('Records or plans changed. Review the choices again.');
  });
  $(document).on('shown.bs.modal','#shiny-modal',function(e) {
    if (e.target===this && opening) {
      const form=current();
      if (opening.skipLink && form && !form.matches('.quick-entry')) {
        form.dataset.noPlan='true';
        form.querySelector('#planned_choice')?.planBar?.review('none');
        if (form.dataset.recordKind==='treat')
          Shiny.setInputValue('plan_observation_link_decision',{token:form.dataset.formToken,key:'none'});
      }
      finish();
      clear();
    }
  });
  function show(turn,proposal,automatic) {
    clear();
    const {plans} = proposal;
    box = node('div','ask-record','');
    turn.append(box);
    const actions = node('div','ask-links','');
    const confirm = node('div','ask-links','');
    box.append(actions,confirm);
    function resetConfirmation() {
      confirm.replaceChildren();
      actions.hidden = false;
    }
    function sameForm(form,choice) {
      if (!form) return false;
      if (form.matches('.quick-entry'))
        return ['observe','feed'].includes(choice.kind) &&
          (form.dataset.groupId===choice.group || (proposal.fill && form.hasQuickGroup?.(choice.group)));
      return choice.kind===form.dataset.recordKind && choice.key===(form.dataset.recordId || 'new');
    }
    function open(choice,links=[],discard=null) {
      if (opening) return;
      const modal = document.getElementById('shiny-modal'), form = current();
      const content = form?.closest('.modal-content');
      if (document.querySelector('dialog[open],#record-review') ||
          (modal && !form && !modal.querySelector('#source_records')) ||
          content?.inert || content?.querySelector('.ask-overwrite,.quick-discard:not([hidden])') ||
          (form && !form.hasUnsavedEntries)) {
        notice('Finish the current dialog first.');
        return;
      }
      const reuse = sameForm(form,choice);
      let tabs;
      if (reuse && proposal.fill && choice.kind==='passage') {
        if (form.querySelector('#extra_parents')?.value || form.querySelector('#include_freeze:checked,#rename_remaining[open]') ||
            form.dataset.continuesDraft) return notice('Finish this combined operation manually.');
        tabs = form.draft.passageTabs();
      }
      if (reuse && !proposal.fill) {
        if (choice.destination_id && form.querySelector('#destination_tabs')) {
          // A single Passage has one event ID but several independently editable tabs.
          const row = form.querySelector(`[data-destination-id="${CSS.escape(choice.destination_id)}"]`);
          if (!row) return notice('This destination is no longer in the open form.');
          notice('');
          if (compact.matches || modal.inert) close();
          revealPassageTab(row);
          form.querySelector('#destination_tabs .active a')?.scrollIntoView({block:'nearest',inline:'nearest'});
          return;
        }
        notice(plans.length ? 'Already open. Check links in the current form.' : 'This form is already open.');
        if (compact.matches) close();
        return;
      }
      if (!reuse && form && discard!==form && form.hasUnsavedEntries()) {
        actions.hidden = true;
        confirm.replaceChildren(node('strong','','Discard unsaved entries?'),
          button('Keep editing',()=>{resetConfirmation(); close();}),
          button('Discard & open',()=>open(choice,links,form)));
        bottom();
        return;
      }
      // If the lookup fails, let the operator choose again without retaining discard consent.
      if (discard) resetConfirmation();
      notice('');
      opening = {content,skipLink:!reuse && plans.length>0 && !links.length};
      box.inert = true;
      if (content) content.inert = true;
      Shiny.setInputValue('ask_record',{token:proposal.token,key:choice.key,links,tabs,
        reuse:reuse ? form.dataset.formToken : null},{priority:'event'});
    }
    function choose(choice) {
      if (!plans.length || sameForm(current(),choice)) return open(choice);
      actions.replaceChildren(node('strong','','Link a scheduled item?'));
      if (proposal.choices.length>1 || choice.stock) actions.prepend(node('span','',choice.label));
      const more = node('details','ask-record-other','');
      more.append(node('summary','','Other scheduled items'));
      const picks = new Map();
      const link = button('Link & open',()=>open(choice,[...picks.values()].map(el=>el.value)));
      link.className = 'btn btn-primary';
      const near = plans.filter(i=>i.near);
      for (const item of plans) {
        const label = node('label','ask-record-item','');
        const input = document.createElement('input');
        input.type = 'checkbox';
        input.value = item.id;
        const same = near.filter(i=>i.kind===item.kind);
        const due = same.filter(i=>i.due);
        input.checked = item.near && (same.length===1 || (item.due && due.length===1));
        if (input.checked) picks.set(item.kind,input);
        input.onchange = ()=>{
          const old = picks.get(item.kind);
          if (old) old.checked = false;
          if (input.checked) picks.set(item.kind,input);
          else picks.delete(item.kind);
          link.disabled = !picks.size;
        };
        label.append(input,node('span','',item.label));
        (item.near ? actions : more).append(label);
      }
      if (more.childElementCount>1) actions.append(more);
      link.disabled = !picks.size;
      actions.append(link,button('Open without linking',()=>open(choice)));
      if (proposal.choices.length>1) actions.append(button('Back',targets));
      bottom();
    }
    function targets() {
      actions.replaceChildren();
      const more = node('details','ask-record-other','');
      more.append(node('summary','','More choices'));
      const labels = proposal.choices.map(c=>c.label);
      for (const [index,choice] of proposal.choices.entries()) {
        const prefix = choice.kind==='edit' ? 'Edit' : proposal.question ? 'Open form' : 'Open';
        const repeated = labels.indexOf(choice.label)!==labels.lastIndexOf(choice.label);
        const text = choice.label + (repeated ? ' · '+choice.key.slice(0,8) : '');
        (index<5 ? actions : more).append(button(prefix+' · '+text,()=>choose(choice)));
      }
      if (more.childElementCount>1) actions.append(more);
    }
    const first = proposal.choices[0];
    if (proposal.choices.length===1 && plans.length && !sameForm(current(),first)) choose(first);
    else targets();
    if (automatic && (proposal.auto || (proposal.update && sameForm(current(),first)))) open(first);
    bottom();
  }
  return {clear,show};
}
