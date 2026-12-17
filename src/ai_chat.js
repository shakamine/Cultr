function cultrChat(client,models) {
  const el = name => document.getElementById('ask_'+name);
  const panel = el('panel'), prompt = el('prompt'), model = el('model');
  const store = window.cultrChatHistory();
  const compact = matchMedia('(max-width: 1023px)');
  const visible = () => !panel.hidden;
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
  const last = () => failed || chat.turns.at(-1);
  const selected = () => model.value || catalog?.default;
  const choices = () => Array.from(models.source.options).filter(o=>o.value && !o.disabled);
  const notice = text => { el('notice').textContent = text; };
  const bottom = () => { el('scroll').scrollTop = el('scroll').scrollHeight; };

  function layout() {
    const full = visible() && (compact.matches || panel.classList.contains('is-full'));
    for (const section of document.querySelectorAll('.mast,main.workspace')) section.inert = full;
    document.body.classList.toggle('ask-full',full);
    el('open').setAttribute('aria-expanded',String(visible()));
    const label = panel.classList.contains('is-full') ? 'Restore side panel' : 'Full screen';
    el('expand').title = label;
    el('expand').setAttribute('aria-label',label);
  }
  function close() {
    panel.hidden = true;
    layout();
    el('open').focus({preventScroll:true});
  }
  el('close').onclick = close;
  el('open').onclick = () => {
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
    layout();
    if (visible()) bottom();
  });
  el('expand').onclick = () => {
    panel.classList.toggle('is-full');
    layout();
    bottom();
  };
  panel.addEventListener('keydown',event => {
    if (event.key==='Escape' && !event.isComposing) {
      event.stopPropagation();
      if (!el('library').hidden) library(false);
      else if (!el('switch').hidden) alternate(false);
      else close();
    }
  });

  // Options owns the browser preference. An alternate only overrides one send.
  function controls() {
    const ready = !!catalog && !models.stale() && !models.busy();
    const busy = !!pending;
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
    el('privacy').textContent = saving ? '' : 'History off';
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

  // Model output is plain text. Only references returned by Cultr can open a record.
  function turnView(turn) {
    const box = node('article','ask-turn','');
    box.append(node('div','ask-bubble',turn.question),
      node('div','ask-author',turn.used+(turn.fallback?' · Fallback':'')),
      node('div','ask-answer',turn.answer));
    if (turn.partial) box.append(node('p','ask-warning',turn.message));
    if (turn.references?.length) {
      const links = node('div','ask-links','History');
      for (const ref of turn.references) {
        const same = turn.references.filter(r=>r.label===ref.label).length>1;
        const link = button(same ? ref.label+' · '+ref.group_id.slice(0,8) : ref.label,()=>{
          if (document.getElementById('shiny-modal')) return;
          close();
          Shiny.setInputValue('ai_history_id',ref.group_id,{priority:'event'});
        });
        link.dataset.askGroup = ref.group_id;
        link.title = 'Open History for '+ref.label;
        links.append(link);
      }
      box.append(links);
    }
    return box;
  }
  function work(message,error=false) {
    el('work').hidden = !message;
    el('question').textContent = pending?.question || failed?.question || '';
    el('progress').textContent = message;
    el('progress').classList.toggle('is-error',error);
    controls();
    bottom();
  }
  function ask(repeat,selection) {
    if (pending) return;
    const question = repeat ? last().question : prompt.value.trim();
    if (!question) return;
    let count = chat.turns.length;
    // Trying a different model should not include the answer being compared.
    if (repeat) while (count && chat.turns[count-1].question===question) count--;
    pending = {question,selection,save:saving,page:repeat ? last().page : undefined};
    failed = null;
    alternate(false);
    if (!repeat) prompt.value = '';
    notice('');
    work('Checking the logbook…');
    pending.page = client.ask({...pending,history:repeat ? chat.turns.slice(0,count) : chat.turns});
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
    work('Checking the logbook…');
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
      el('destination').textContent = result.message;
      work('Waiting for your permission.');
      if (visible()) el('decline').focus({preventScroll:true});
      return;
    }
    const request = pending;
    pending = null;
    if (result.type!=='answer') {
      failed = request;
      work(result.message || 'Canceled.',result.type==='error');
      return;
    }
    chat.turns.push(result);
    chat.updated = Date.now();
    const shouldSave = request.save && saving;
    const saved = shouldSave && store.save(chat);
    // An automatic reconnect must not discard the only copy of this chat.
    panel.toggleAttribute('data-unsaved',!saved);
    if (shouldSave && !saved)
      notice('This chat could not be saved in this browser.');
    el('turns').append(turnView(result));
    work('');
    if (visible() && !compact.matches && panel.contains(document.activeElement)) prompt.focus({preventScroll:true});
  });

  function reset(next=fresh()) {
    chat = next;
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
      'New chats stay in this tab. Turning history back on starts a new chat. Saved chats are kept.';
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
