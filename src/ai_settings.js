$(function () {
  const el = name => document.getElementById('ai_' + name);
  const dialog = el('settings_dialog'), open = el('settings_open');
  const key = 'cultr.ai.selection.' + location.pathname;
  const confirmKey = 'cultr.ai.confirm_external.' + location.pathname;
  const confirmExternal = el('confirm_external');
  const find = (items,id) => items.find(item => item.id === id);
  const connection = model => find(settings.connections,model.connection);
  const modelAllowed = model => connection(model)?.allowed_models?.includes(model.model) ?? true;
  const selection = () => el('selection').value || settings.default;
  const fallbackUntil = new Map();
  const testResults = new Map();
  let settings, pending, token, listRow, retryTimer;
  let preferred = null, dirty = false, stale = false;
  window.CultrAsk = cultrQuestionClient(() => ({
    selection: el('selection').value, revision: settings?.revision,
    // Only skip if both the checkbox and the stored preference agree.
    confirm_external: confirmExternal.checked || readConfirmation()
  }));

  function readConfirmation() {
    try { return localStorage.getItem(confirmKey) !== 'false'; }
    catch { return true; }
  }
  confirmExternal.checked = readConfirmation();
  confirmExternal.addEventListener('change',() => {
    try { localStorage.setItem(confirmKey,String(confirmExternal.checked)); }
    catch {
      confirmExternal.checked = true;
      message('Could not save this preference. External questions still require confirmation.',true);
    }
  });
  window.addEventListener('storage',event => {
    if (event.key === confirmKey || event.key === null) confirmExternal.checked = readConfirmation();
  });

  function message(text, error=false) {
    el('message').textContent = text;
    el('message').classList.toggle('is-error',error);
  }
  function controls() {
    const busy = !!pending, confirming = !!token;
    dialog.toggleAttribute('data-unsaved',dirty);
    el('body').hidden = !settings;
    el('shared').disabled = busy;
    confirmExternal.disabled = busy;
    el('selection').disabled = busy || dirty || stale;
    el('test').disabled = !settings || el('selection').disabled || !usable(selection());
    el('search').disabled = el('retry').disabled = el('test').disabled;
    el('changed').hidden = !stale;
    el('discard').hidden = busy || (!dirty && !stale && !!settings);
    el('discard').textContent = stale || !settings ? 'Reload settings' : 'Discard changes';
    el('save').disabled = busy || !dirty || stale;
    el('save').hidden = confirming || stale;
    el('cancel').hidden = !['list','test'].includes(pending?.op);
    el('confirm').hidden = !confirming;
    el('confirm').disabled = stale;
    el('message').classList.toggle('ai-warning',confirming);
    chat.sync();
  }
  function send(action,text) {
    token = null;
    pending = action;
    message(text);
    controls();
    Shiny.setInputValue('ai_action',action,{priority:'event'});
  }
  function fill(select,items,value,empty) {
    select.replaceChildren();
    if (empty !== undefined) select.add(new Option(empty,''));
    for (const item of items) {
      const option = new Option(item.label,item.id);
      if (item.disabled) option.disabled = true;
      select.add(option);
    }
    select.value = value;
    if (select.selectedIndex < 0) select.selectedIndex = 0;
  }

  // Browser choices and test destinations always come from the saved settings.
  function targets(id) {
    const profile = find(settings.profiles,id);
    const ids = profile ? [profile.primary,profile.fallback].filter(Boolean) : [id];
    return ids.map(mid => find(settings.models,mid));
  }
  function usable(id) {
    const models = targets(id);
    return models.length > 0 && models.every(m => m && connection(m) && modelAllowed(m));
  }
  function renderChoices() {
    const select = el('selection'), profile = find(settings.profiles,settings.default);
    function choice(id,label) {
      const option = new Option(label,id);
      option.disabled = !usable(id);
      if (option.disabled) option.text += ' · Unavailable';
      else {
        const [primary,fallback] = targets(id);
        if (connection(primary).external) option.text += ' · External';
        else if (fallback && connection(fallback).external) option.text += ' · External fallback';
      }
      return option;
    }
    const empty = profile ? choice(profile.id,'Shared default · '+profile.label) :
      new Option('Choose a profile or model','');
    empty.value = '';
    if (!profile) empty.disabled = true;
    select.replaceChildren(empty);
    for (const [label,items] of [['Profiles',settings.profiles],['Manual models',settings.models]]) {
      const group = document.createElement('optgroup');
      group.label = label;
      for (const {id,label} of items) group.append(choice(id,label));
      if (items.length) select.append(group);
    }
    try { preferred = localStorage.getItem(key); } catch { /* Keep the choice in this tab. */ }
    // An empty string is an explicit choice to follow the shared default.
    const quick = settings.profiles.find(p => p.label.toLowerCase() === 'quick' && usable(p.id));
    select.value = preferred ?? quick?.id ?? '';
    if (select.selectedIndex < 0) select.value = '';
    renderRoute();
  }
  // The server decides where a request goes. This timer just hides the shortcut.
  function showRetry() {
    clearTimeout(retryTimer);
    const ms = (fallbackUntil.get(selection()) || 0) - Date.now();
    el('retry').hidden = ms <= 0;
    if (ms > 0) retryTimer = setTimeout(showRetry,ms);
  }
  function rememberFallback(reply) {
    // Repeated calls report whole minutes. Keep the original deadline.
    if (!reply.remaining) fallbackUntil.delete(reply.selection);
    else if ((fallbackUntil.get(reply.selection) || 0) <= Date.now())
      fallbackUntil.set(reply.selection,Date.now() + reply.remaining * 60000);
  }
  document.addEventListener('cultr-answer',({detail})=>{
    if (detail.type!=='answer' || !settings) return;
    rememberFallback(detail);
    showRetry();
  });
  function renderRoute() {
    const id = selection(), route = el('route');
    route.replaceChildren();
    el('test_hint').hidden = !usable(id);
    if (usable(id)) {
      targets(id).forEach((model,i) => {
        const server = connection(model), line = document.createElement('div');
        const kind = document.createElement('strong');
        kind.textContent = server.external ? 'External' : 'Local';
        if (server.external) kind.className = 'ai-external';
        line.append(i ? 'Fallback · ' : 'Primary · ',model.label,
          model.effort ? ' · '+model.effort+' effort' : '', ' · ',server.label,' ',kind);
        route.append(line);
      });
    } else if (id) route.textContent = 'This choice needs a configured model and connection.';
    else if (!settings.models.length) route.textContent = 'Add a model below to get started.';
    else route.textContent = 'Choose a configured profile or select a model directly.';
    showRetry();
    message('');
    for (const result of testResults.get(id) || []) {
      const line = document.createElement('div');
      line.textContent = (result.search ? 'Search · ' : 'Text · ') + result.message;
      line.classList.toggle('is-error',!result.ok);
      el('message').append(line);
    }
    controls();
  }
  el('selection').addEventListener('change',() => {
    preferred = el('selection').value;
    try { localStorage.setItem(key,preferred); } catch { /* Storage unavailable. */ }
    renderRoute();
  });

  // Keep the unsaved edits in the form. Stable IDs preserve references on rename.
  function models() {
    return Array.from(el('models').children,row => ({
      id:row.dataset.id, label:row.querySelector('.ai-label').value.trim(),
      connection:row.querySelector('.ai-connection').value, model:row.querySelector('.ai-model-id').value.trim(),
      effort:row.querySelector('.ai-effort').value
    }));
  }
  function profiles() {
    return Array.from(el('profiles').children,row => ({
      id:row.dataset.id, label:row.querySelector('.ai-label').value.trim(),
      primary:row.querySelector('.ai-primary').value, fallback:row.querySelector('.ai-fallback').value
    }));
  }
  function refreshProfiles(current=profiles(),defaultId=el('default').value) {
    // Keep references to the same row while its model ID is being typed.
    const options = models().map(m => {
      const server = connection(m);
      const disabled = !server || !modelAllowed(m);
      const prefix = disabled ? 'Unavailable · ' : server.external ? 'External · ' : '';
      return {id:m.id,label:prefix + (m.label || 'Unnamed model'),disabled};
    });
    const defaults = [];
    current.forEach((p,i) => {
      const row = el('profiles').children[i];
      const primary = row.querySelector('.ai-primary'), fallback = row.querySelector('.ai-fallback');
      fill(primary,options,p.primary,'Not set');
      fill(fallback,options.filter(m => m.id !== primary.value),p.fallback,'None');
      fallback.disabled = !primary.value;
      if (fallback.disabled) fallback.value = '';
      if (primary.value) defaults.push({id:p.id,label:p.label || 'Unnamed profile'});
    });
    fill(el('default'),defaults,defaultId,'None');
  }
  function edited() {
    dirty = true;
    refreshProfiles();
    message(stale ? '' : 'Save changes before testing.');
    controls();
  }
  function addRow(kind,item) {
    const row = el(kind + '_template').content.firstElementChild.cloneNode(true);
    row.dataset.id = item.id;
    const name = row.querySelector('.ai-label');
    const identify = () => row.setAttribute('aria-label',kind + ' ' + name.value);
    name.value = item.label;
    name.addEventListener('change',identify);
    identify();
    row.querySelector('.ai-remove').addEventListener('click',() => {
      const linked = profiles().filter(p => p.primary === item.id || p.fallback === item.id);
      const wasDefault = el('default').value === item.id;
      row.remove();
      edited();
      if (linked.length) message('Check the cleared model choices in ' + linked.map(p => p.label).join(', ') + '.');
      if (wasDefault) message('The shared default was cleared.');
      el('add_' + kind).focus();
    });
    if (kind === 'model') {
      const select = row.querySelector('.ai-connection'), list = row.querySelector('.ai-list');
      const picker = row.querySelector('.ai-picker'), field = row.querySelector('.ai-model-id');
      const servers = settings.connections.map(c => ({id:c.id,label:(c.external ? 'External · ' : 'Local · ') + c.label}));
      fill(select,servers,item.connection || servers[0]?.id,item.connection && !connection(item) ? 'Unavailable' : undefined);
      field.value = item.model || '';
      row.querySelector('.ai-effort').value = item.effort || '';
      list.disabled = !select.value;
      select.addEventListener('change',() => {
        list.disabled = !select.value;
        picker.hidden = true;
      });
      list.addEventListener('click',() => {
        listRow = row;
        picker.hidden = true;
        send({op:'list',connection:select.value},'Listing models…');
      });
      picker.addEventListener('change',() => {
        if (!picker.value) return;
        field.value = picker.value;
        picker.hidden = true;
        edited();
        field.focus();
      });
    }
    el(kind + 's').append(row);
    return row;
  }
  for (const kind of ['model','profile']) {
    el('add_' + kind).addEventListener('click',() => {
      const bytes = crypto.getRandomValues(new Uint8Array(16));
      const id = Array.from(bytes,n => n.toString(16).padStart(2,'0')).join('');
      const row = addRow(kind,{id,label:''});
      edited();
      row.querySelector('.ai-label').focus();
    });
  }
  el('shared').addEventListener('input',edited);
  function render(data) {
    if (settings?.revision !== data.revision) {
      testResults.clear();
      fallbackUntil.clear();
    }
    settings = data;
    dirty = stale = false;
    el('models').replaceChildren();
    el('profiles').replaceChildren();
    for (const item of settings.models) addRow('model',item);
    for (const item of settings.profiles) addRow('profile',item);
    refreshProfiles(settings.profiles,settings.default);
    el('minutes').value = settings.minutes;
    el('timeout').value = settings.timeout_seconds;
    renderChoices();
    el('body').scrollTop = 0;
  }
  el('save').addEventListener('click',() => {
    for (const field of el('shared').querySelectorAll('input,select')) {
      if (!field.reportValidity()) return;
    }
    send({op:'save',revision:settings.revision,models:models(),profiles:profiles(),
      default:el('default').value,minutes:el('minutes').valueAsNumber,
      timeout_seconds:el('timeout').valueAsNumber},'Saving…');
  });
  function load() {
    send({op:'load'},'Loading settings…');
  }
  el('discard').addEventListener('click',() => {
    if (stale || !settings) load();
    else render(settings);
  });
  open.addEventListener('click',() => {
    open.closest('details').open = false;
    dialog.showModal();
    if (!pending && !dirty) load();
  });
  el('close').addEventListener('click',() => dialog.close());
  dialog.addEventListener('close',() => {
    const target = document.getElementById('ask_panel').hidden ?
      open.closest('details').querySelector('summary') : document.getElementById('ask_settings');
    target.focus({preventScroll:true});
  });
  function test(search,retry=false) {
    if (retry) fallbackUntil.delete(selection());
    showRetry();
    send({op:'test',selection:selection(),revision:settings.revision,retry,search},'Testing…');
  }
  el('test').addEventListener('click',() => test(false));
  el('search').addEventListener('click',() => test(true));
  el('retry').addEventListener('click',() => {
    const last = testResults.get(selection())?.at(-1);
    test(last?.search ?? false,true);
  });
  el('confirm').addEventListener('click',() => send({...pending,confirm:token},'Testing…'));
  el('cancel').addEventListener('click',() => send({op:'cancel'},'Canceling…'));

  // Both views use the same saved catalog and browser selection.
  const chat = cultrChat(window.CultrAsk,{
    source:el('selection'), settings:()=>settings, busy:()=>!!pending, stale:()=>stale,
    refresh:()=>{ if (!pending && !dirty) load(); },
    open:()=>open.click()
  });
  Shiny.addCustomMessageHandler('cultr-ai',reply => {
    if (reply.type === 'changed') {
      if ((dialog.open || chat.visible()) && !pending && !dirty) return load();
      stale = true;
      if (!pending) message('');
      controls();
      return;
    }
    if (pending?.op === 'cancel' && !['canceled','error'].includes(reply.type)) return;
    if (reply.type === 'confirm') {
      token = reply.token;
      message(reply.message);
      controls();
      el('cancel').focus();
      return;
    }
    pending = token = null;
    controls();
    switch (reply.type) {
      case 'settings':
      case 'saved':
        render(reply.settings);
        if (reply.type === 'saved') message('Shared settings saved.');
        break;
      case 'models': {
        const picker = listRow.querySelector('.ai-picker');
        const options = reply.models.map(id => ({id,label:id}));
        fill(picker,options,'','Choose a listed model ID');
        picker.hidden = !options.length;
        message(options.length ? 'Choose a model ID or enter one manually.' : 'No models listed. Enter the model ID manually.');
        if (options.length) picker.focus();
        break;
      }
      case 'result': {
        // Keep one result per test for this selection, with the latest last for Retry.
        const previous = testResults.get(reply.selection) || [];
        testResults.set(reply.selection,[...previous.filter(r => r.search !== reply.search),reply]);
        rememberFallback(reply);
        renderRoute();
        break;
      }
      case 'canceled':
        message('Canceled.');
        break;
      case 'error':
        message(reply.message,true);
        break;
    }
  });
});
