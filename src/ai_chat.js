function cultrChat(client,models) {
  const el = name => document.getElementById('ask_'+name);
  const panel = el('panel'), prompt = el('prompt'), model = el('model');
  const store = window.cultrChatHistory();
  const compact = matchMedia('(max-width: 1023px)');
  const visible = () => !panel.hidden;
  const docked = () => panel.classList.contains('is-docked');
  const history = () => document.getElementById('source_records')?.closest('#shiny-modal');
  const plan = document.getElementById('plan_dialog'), planContent = document.getElementById('plan_content');
  const home = panel.parentElement;
  const formButton = el('open').cloneNode(true);
  formButton.id = 'ask_form';
  let form;
  const node = (tag,cls,text) => {
    const item = document.createElement(tag);
    item.className = cls;
    item.textContent = text;
    return item;
  };
  const button = (text,action) => {
    const item = node('button','',text);
    item.type = 'button';
    item.addEventListener('click',action);
    return item;
  };
  function fresh() {
    const bytes = crypto.getRandomValues(new Uint8Array(16));
    const id = Array.from(bytes,n=>n.toString(16).padStart(2,'0')).join('');
    return {id,turns:[]};
  }
  let chat = fresh(), saving = store.enabled(), pending, failed, catalog;
  const attachment = cultrFormAttachment(()=>!!pending);
  const last = () => failed || chat.turns.at(-1);
  const selected = () => model.value || catalog?.default;
  const choices = () => Array.from(models.source.options).filter(o=>o.value && !o.disabled);
  const notice = text => { el('notice').textContent = text; };
  const bottom = () => { el('scroll').scrollTop = el('scroll').scrollHeight; };
  const records = recordActions({button,node,notice,close,bottom,compact});

  const logBanner = el('log_banner');
  if (logBanner) {
    const key = 'cultr.ai.hideLogBanner.' + location.pathname;
    try { logBanner.hidden = localStorage.getItem(key) === 'true'; }
    catch { /* Show the notice when browser storage is unavailable. */ }
    const dismiss = () => {
      logBanner.hidden = true;
      if (!compact.matches) prompt.focus({preventScroll:true});
    };
    el('log_dismiss').onclick = dismiss;
    el('log_never').onclick = () => {
      dismiss();
      try { localStorage.setItem(key,'true'); }
      catch { notice('Could not save this preference. The banner will return on reload.'); }
    };
  }

  function layout() {
    const full = visible() && !docked() && (compact.matches || panel.classList.contains('is-full'));
    for (const section of document.querySelectorAll('.mast,main.workspace')) section.inert = full && form!==plan;
    if (form) (form===plan ? planContent : form).inert = full;
    document.body.classList.toggle('ask-full',full);
    el('open').setAttribute('aria-expanded',String(visible()));
    formButton.setAttribute('aria-expanded',String(visible()));
    const back = form && full ? 'Back to form' : 'Close Ask Cultr';
    el('close').title = back;
    el('close').setAttribute('aria-label',back);
    const label = panel.classList.contains('is-full') ? 'Restore side panel' : 'Full screen';
    el('expand').title = label;
    el('expand').setAttribute('aria-label',label);
  }
  function placeButton() {
    attachment.connect(form);
    const heading = form?.querySelector('.modal-title, .pe-header, .plan-head');
    if (heading) heading.insertBefore(formButton,heading.querySelector(':scope > .help-open'));
    else formButton.remove();
  }
  // Keep the same conversation and draft nodes. A native modal makes all
  // elements outside it inert, so the schedule dialog must host the panel.
  function setForm(dialog) {
    form = dialog;
    if (form && form!==plan) watchRecord(form.querySelector('.record-form'));
    // Record now can show the record form before the plan dialog closes.
    const host = form===plan ? plan : home;
    if (panel.parentElement !== host) host.append(panel);
    placeButton();
    if (form && docked()) {
      undock();
      if (compact.matches) panel.hidden = true;
    }
    if (form && form!==plan && !history()) {
      panel.classList.remove('is-full');
      if (compact.matches) panel.hidden = true;
    }
    panel.classList.toggle('with-form',!!form);
    for (const link of panel.querySelectorAll('[data-ask-group]')) link.disabled = !!form;
    layout();
  }
  // Preview replaces the header inside the same modal. Shiny conditional
  // panels also emit bubbling shown/hide events, but keep the same draft.
  const preview = new MutationObserver(placeButton);
  $(document).on('shown.bs.modal hide.bs.modal','#shiny-modal',function(event) {
    if (event.target!==this) return;
    if (event.type==='hide' && form!==this) return;
    preview.disconnect();
    setForm(event.type==='shown' && !history() ? this : null);
    if (form) preview.observe(this.querySelector('.modal-content'),{childList:true});
  });
  // Plan actions replace the header without reopening the native dialog.
  new MutationObserver(()=>{
    if (plan.open) setForm(plan);
  }).observe(planContent,{childList:true});
  plan.addEventListener('close',()=>{
    if (!plan.open && form===plan) setForm(null);
  });
  // Keep the selected reference in view when the thread becomes shorter.
  // Restore the original position unless the reader scrolled in the meantime.
  let dockScroll;
  function openHistory(link,id) {
    if (plan.open || (document.getElementById('shiny-modal') && !history())) return;
    if (!docked()) {
      const scroll = el('scroll'), before = scroll.scrollTop;
      const wasFull = panel.classList.contains('is-full');
      panel.classList.remove('is-full');
      panel.classList.add('is-docked');
      layout();
      if (compact.matches || wasFull) link.scrollIntoView({block:'nearest'});
      if (compact.matches) dockScroll = {before,after:scroll.scrollTop};
    }
    Shiny.setInputValue('ai_history_id',id,{priority:'event'});
  }
  function undock() {
    const scroll = el('scroll'), restore = dockScroll && dockScroll.after===scroll.scrollTop;
    panel.classList.remove('is-docked');
    if (restore) scroll.scrollTop = dockScroll.before;
    dockScroll = null;
  }
  function close() {
    undock();
    if (form) panel.classList.remove('is-full');
    panel.hidden = true;
    layout();
    (formButton.isConnected ? formButton : history() || el('open')).focus({preventScroll:true});
  }
  el('close').onclick = close;
  formButton.onclick = el('open').onclick = () => {
    if (compact.matches && docked()) return el('return').click();
    if (visible()) return close();
    panel.hidden = false;
    layout();
    models.refresh();
    sync();
    if (pending || failed) bottom();
    el('close').focus({preventScroll:true});
    if (!compact.matches && !el('thread').hidden && !pending) prompt.focus({preventScroll:true});
  };
  compact.addEventListener('change',()=>{
    dockScroll = null;
    if (!history()) undock();
    layout();
    if (visible() && el('welcome').hidden) bottom();
  });
  el('return').onclick = el('expand').onclick = () => {
    history()?.querySelector('[data-dismiss="modal"]').click();
    undock();
    if (!compact.matches) panel.classList.toggle('is-full');
    layout();
    if (compact.matches) el('close').focus({preventScroll:true});
    else bottom();
  };
  // Bootstrap otherwise pulls focus back to the form on every keystroke.
  $(panel).add('#ai_settings_dialog').on('focusin',event=>{
    if (form || (docked() && history())) event.stopPropagation();
  });
  function escapeChat() {
    if (!el('library').hidden) library(false);
    else if (!el('switch').hidden) alternate(false);
    else close();
  }
  panel.addEventListener('keydown',event => {
    if (event.key==='Escape' && !event.isComposing) {
      event.preventDefault();
      event.stopPropagation();
      escapeChat();
    }
  });
  // A native cancel may target the dialog when focus falls back to the
  // dialog or body. Only let Escape dismiss a plan being edited directly.
  plan.addEventListener('cancel',event=>{
    if (event.target!==plan || form!==plan || !visible()) return;
    if (!planContent.inert && planContent.contains(document.activeElement)) return;
    event.preventDefault();
    escapeChat();
  },{capture:true});

  // Options owns the browser preference. An alternate only overrides one send.
  function controls() {
    const ready = !!catalog && !models.stale() && !models.busy();
    const busy = !!pending;
    attachment.updateVisibility();
    const options = choices();
    const valid = id => options.some(o=>o.value===id);
    model.disabled = busy || !ready || !options.length;
    el('send').disabled = model.disabled || !valid(selected()) || !prompt.value.trim();
    el('send').hidden = busy;
    el('stop').hidden = !busy || !!pending.token;
    el('stop').disabled = el('decline').disabled = el('confirm').disabled = !!pending?.canceling;
    el('consent').hidden = !pending?.token;
    el('history').disabled = el('new').disabled = el('settings').disabled = busy;
    el('actions').hidden = busy || !last();
    el('retry').disabled = !ready || !valid(last()?.selection);
    el('alternate').hidden = !options.some(o=>o.value!==last()?.selection);
    el('alternate').disabled = !ready;
    el('try').disabled = !ready || !valid(el('other').value);
    el('welcome').hidden = !!last() || busy;
    el('privacy').textContent = saving ? '' : (el('recording') ? 'Browser history off' : 'History off');
  }
  function sync() {
    if (!visible()) return;
    if (models.settings()!==catalog) {
      catalog = models.settings();
      model.replaceChildren(...Array.from(models.source.children,n=>n.cloneNode(true)));
      alternate(false);
    }
    model.value = models.source.value;
    if (!models.busy()) {
      const issue = models.stale() ? 'Models changed. Reload settings.' :
        !catalog ? 'Could not load settings.' : !choices().length ? 'Add a model to start.' : '';
      notice(issue);
      if (issue) el('notice').append(button('AI settings',models.open));
    }
    controls();
  }
  model.onchange = () => {
    models.source.value = model.value;
    models.source.dispatchEvent(new Event('change'));
  };
  el('settings').onclick = models.open;
  function alternate(show) {
    el('switch').hidden = !show;
    el('alternate').setAttribute('aria-expanded',String(show));
    if (!show) return;
    const others = choices().filter(option=>option.value!==last().selection);
    el('other').replaceChildren(...others.map(o=>new Option(o.text,o.value)));
    controls();
    bottom();
    el('other').focus();
  }
  el('alternate').onclick = () => alternate(el('switch').hidden);

  // Only verified references outside the formatted reply can open a record.
  function turnView(turn) {
    const box = node('article','ask-turn','');
    const author = node('div','ask-author',turn.used+(turn.fallback?' · Fallback':''));
    if (Number.isFinite(turn.elapsed_ms)) {
      const time = turn.elapsed_ms<100 ? '<0.1' : (turn.elapsed_ms/1000).toFixed(1);
      author.append(node('span','ask-duration',' · '+time+' s'));
    }
    box.append(node('div','ask-bubble',turn.question),author,cultrAnswer(turn.answer));
    if (turn.partial) box.append(node('p','ask-warning',turn.message));
    if (turn.references?.length) {
      const links = node('div','ask-links','History');
      for (const ref of turn.references) {
        const same = turn.references.filter(r=>r.label===ref.label).length>1;
        const label = same ? ref.label+' · '+ref.group_id.slice(0,8) : ref.label;
        const link = button(label,()=>openHistory(link,ref.group_id));
        link.prepend(el('group_icon').content.firstElementChild.cloneNode(true));
        link.dataset.askGroup = ref.group_id;
        link.disabled = !!form;
        link.title = 'Open History for '+ref.label;
        links.append(link);
      }
      links.append(node('span','ask-history-hint','Close the form to open History.'));
      box.append(links);
    }
    if (turn.help_topics?.length) {
      const links = node('div','ask-links','Help');
      const topics = Array.from(document.querySelectorAll('#help_contents .help-topics [data-help-go]'));
      for (const id of turn.help_topics) {
        const topic = topics.find(b=>b.dataset.helpGo===id);
        if (!topic) continue;
        const link = node('button','help-open',topic.textContent);
        link.type = 'button';
        link.dataset.help = id;
        links.append(link);
      }
      if (links.childElementCount) box.append(links);
    }
    return box;
  }
  let timer;
  function work(message,error=false) {
    clearInterval(timer);
    const elapsed = el('elapsed');
    elapsed.textContent = '';
    if (pending && !pending.token) {
      const start = performance.now();
      const tick = () => { elapsed.textContent = ' · '+Math.floor((performance.now()-start)/1000)+' s'; };
      tick();
      timer = setInterval(tick,1000);
    }
    const focused = panel.querySelector(':focus');
    el('work').hidden = !message;
    el('question').textContent = pending?.question || failed?.question || '';
    el('progress').textContent = message;
    el('progress').classList.toggle('is-error',error);
    controls();
    // Send, Stop and approval buttons disappear as a request progresses.
    // Preserve focus in chat without interrupting someone typing in the form.
    if (focused && (focused.disabled || !focused.getClientRects().length))
      panel.focus({preventScroll:true});
    bottom();
  }
  $(document).on('shiny:disconnected',()=>clearInterval(timer));
  function ask(repeat,selection) {
    if (pending) return;
    const question = repeat ? last().question : prompt.value.trim();
    if (!question) return;
    const unsaved_form = repeat ? undefined : attachment.take();
    let count = chat.turns.length;
    // Trying a different model should not include the answer being compared.
    if (repeat) while (count && chat.turns[count-1].question===question) count--;
    records.clear();
    const record = form?.querySelector('.record-form');
    const origin = repeat ? null : {page:JSON.stringify(client.currentPage()),form,
      group:record?.dataset.groupId,resets:record?.draft?.resets};
    pending = {question,selection,save:saving,origin,page:repeat ? last().page : undefined,
      formTitle:unsaved_form?.title};
    failed = null;
    alternate(false);
    if (!repeat) prompt.value = '';
    notice('');
    work('Checking…');
    pending.page = client.ask({...pending,unsaved_form,chat_id:el('recording') ? chat.id : undefined,
      history:repeat ? chat.turns.slice(0,count) : chat.turns});
  }
  el('send').onclick = () => ask(false,selected());
  el('retry').onclick = () => ask(true,last().selection);
  el('try').onclick = () => ask(true,el('other').value);
  prompt.oninput = controls;
  prompt.onkeydown = event => {
    if (event.key==='Enter' && !event.shiftKey && !event.isComposing && !compact.matches) {
      event.preventDefault();
      if (!el('send').disabled) el('send').click();
    }
  };
  for (const example of panel.querySelectorAll('.ask-example')) {
    example.onclick = () => {
      prompt.value = example.querySelector('span').textContent;
      controls();
      prompt.focus();
    };
  }
  el('confirm').onclick = () => {
    client.confirm(pending.token);
    pending.token = null;
    work('Checking…');
  };
  el('stop').onclick = el('decline').onclick = () => {
    pending.canceling = true;
    controls();
    client.cancel();
  };
  document.addEventListener('cultr-answer',({detail:result})=>{
    if (!pending || (pending.canceling && !['canceled','error'].includes(result.type))) return;
    if (result.type==='confirm') {
      pending.token = result.token;
      el('destination').textContent = result.message +
        (pending.formTitle ? ' This question includes the “'+pending.formTitle+'” form.' : '');
      work('Waiting for your permission.');
      if (visible() && panel.contains(document.activeElement)) el('decline').focus({preventScroll:true});
      return;
    }
    const request = pending;
    pending = null;
    if (result.type!=='answer') {
      failed = request;
      work(result.message || 'Canceled.',result.type==='error');
      return;
    }
    const {proposal,...reply} = result;
    chat.turns.push(reply);
    chat.updated = Date.now();
    const shouldSave = request.save && saving;
    const saved = shouldSave && store.save(chat);
    // An automatic reconnect must not discard the only copy of this chat.
    panel.toggleAttribute('data-unsaved',!saved);
    if (shouldSave && !saved)
      notice('This chat could not be saved in this browser.');
    const turn = turnView(result);
    el('turns').append(turn);
    work('');
    if (proposal) {
      const start = request.origin;
      const record = form?.querySelector('.record-form');
      const automatic = visible() && el('library').hidden && start && start.form===form &&
        start.group===record?.dataset.groupId && start.resets===record?.draft?.resets &&
        start.page===JSON.stringify(client.currentPage());
      records.show(turn,proposal,automatic);
    }
    if (visible() && !compact.matches && panel.contains(document.activeElement)) prompt.focus({preventScroll:true});
  });

  function reset(next=fresh()) {
    records.clear();
    chat = next;
    attachment.resetReview();
    panel.removeAttribute('data-unsaved');
    failed = null;
    prompt.value = '';
    alternate(false);
    el('turns').replaceChildren(...chat.turns.map(turnView));
    work('');
  }
  function remove(id) {
    if (!confirm(id ? 'Delete this chat from this browser?' : 'Delete all saved chats from this browser?')) return;
    if (!(id ? store.remove(id) : store.clear())) {
      el('policy').textContent = 'Could not delete chats. Check browser storage.';
      return;
    }
    if (chat.id===id || (!id && saving)) reset();
    library(true);
  }
  function library(show) {
    el('library').hidden = !show;
    el('thread').hidden = show;
    el('history').setAttribute('aria-expanded',String(show));
    if (!show) return;
    el('remember').checked = saving;
    el('policy').textContent = saving ? 'Up to 10 chats. Turning off history starts a new chat.' :
      'This browser won’t save new chats. Turning history back on starts a new chat. Saved chats are kept.';
    const chats = store.list();
    el('delete_all').hidden = !chats.length;
    const rows = el('saved');
    rows.replaceChildren();
    if (!saving) return;
    if (!chats.length) rows.append(node('p','','No saved chats yet.'));
    for (const entry of chats) {
      const row = node('div','ask-row','');
      const select = button(entry.turns[0].question,()=>{
        library(false);
        reset(entry);
      });
      select.dataset.askChat = entry.id;
      select.append(node('small','',new Date(entry.updated).toLocaleString(undefined,
        {dateStyle:'medium',timeStyle:'short'})));
      const del = button('Delete',()=>remove(entry.id));
      del.dataset.askDelete = entry.id;
      row.append(select,del);
      rows.append(row);
    }
  }
  el('new').onclick = () => { library(false); reset(); prompt.focus(); };
  el('history').onclick = () => library(el('library').hidden);
  el('back').onclick = () => library(false);
  el('delete_all').onclick = () => remove();
  function changePrivacy() {
    saving = store.enabled();
    if (pending) {
      client.cancel();
      pending = null;
    }
    // Never carry a private exchange into a newly saved conversation.
    reset();
    if (!el('library').hidden) library(true);
  }
  el('remember').onchange = () => {
    const changed = store.setEnabled(el('remember').checked);
    changePrivacy();
    if (!changed) el('policy').textContent = 'History is off. This browser could not save that preference.';
  };
  window.addEventListener('storage',event=>{
    if (event.key===store.preference || event.key===null) changePrivacy();
    if (event.key===store.key) {
      if (saving && chat.updated && !store.list().some(c=>c.id===chat.id)) changePrivacy();
      else if (!el('library').hidden) library(true);
    }
  });
  return {sync,visible};
}
