window.cultrChatHistory = function () {
  const key = 'cultr.ai.chats.' + location.pathname;
  const preference = 'cultr.ai.history.' + location.pathname;
  let disabledHere = false;

  function enabled() {
    try { return !disabledHere && localStorage.getItem(preference) !== 'false'; }
    catch { return false; }
  }
  function setEnabled(value) {
    try {
      if (value) localStorage.removeItem(preference);
      else localStorage.setItem(preference,'false');
      disabledHere = false;
      return true;
    } catch {
      // Even if the browser cannot save the preference, honor it in this tab.
      disabledHere = true;
      return false;
    }
  }

  // Project both incoming replies and stored data onto the visible conversation.
  // A restored page contributes only its name, record IDs and selection counts.
  const text = value => typeof value === 'string' && !!value.trim();
  const recordId = id => typeof id === 'string' && /^[a-f0-9]{32}$/.test(id);
  const pages = ['cultures','active','ended','history','lineage','compare','plans','frozen','reference','help','backup'];
  function pageContext(page) {
    if (!pages.includes(page?.name)) return {};
    const context = {name:page.name};
    for (const field of ['group_id','event_id','plan_id','item_id','stock_id','cell_line_id','vessel_id']) {
      if (recordId(page[field])) context[field] = page[field];
    }
    for (const field of ['group_ids','plan_ids']) {
      if (!Array.isArray(page[field])) continue;
      context[field] = page[field].filter(recordId).slice(0,8);
      const total = field+'_total';
      if (context[field].length===8 && Number.isSafeInteger(page[total]) && page[total]>8)
        context[total] = page[total];
    }
    return context;
  }
  function exchange(turn) {
    if (!text(turn?.question) || !text(turn.answer) || (turn.type && turn.type !== 'answer')) return;
    const references = Array.isArray(turn.references) ? turn.references
      .filter(ref => recordId(ref?.group_id) && text(ref.label)).slice(0,8)
      .map(({group_id,label}) => ({group_id,label})) : [];
    return {
      question:turn.question, answer:turn.answer, page:pageContext(turn.page), references,
      ...(Number.isSafeInteger(turn.elapsed_ms) && turn.elapsed_ms>=0 ? {elapsed_ms:turn.elapsed_ms} : {}),
      ...(Array.isArray(turn.help_topics) && turn.help_topics.length ?
        {help_topics:turn.help_topics.filter(id=>typeof id==='string' && /^[a-z-]{1,48}$/.test(id)).slice(0,12)} : {}),
      partial:turn.partial === true, message:turn.partial === true && text(turn.message) ? turn.message : null,
      selection:text(turn.selection) ? turn.selection : '', used:text(turn.used) ? turn.used : '',
      fallback:turn.fallback === true
    };
  }
  function conversation(chat) {
    if (!recordId(chat?.id) || !Number.isSafeInteger(chat.updated) || chat.updated < 0 ||
        !Number.isFinite(new Date(chat.updated).getTime()) || !Array.isArray(chat.turns)) return;
    const turns = chat.turns.map(exchange).filter(Boolean);
    if (turns.length) return {id:chat.id,updated:chat.updated,turns};
  }
  function recent(chats) {
    return chats.sort((a,b) => b.updated-a.updated).slice(0,10);
  }
  function read() {
    const raw = localStorage.getItem(key);
    if (!raw) return [];
    let rows;
    try { rows = JSON.parse(raw); } catch { return []; }
    return Array.isArray(rows) ? recent(rows.map(conversation).filter(Boolean)) : [];
  }
  function list() {
    try { return read(); } catch { return []; }
  }
  function save(chat) {
    if (!enabled()) return false;
    const entry = conversation(chat);
    if (!entry) return false;
    try {
      const others = read().filter(row => row.id !== entry.id);
      localStorage.setItem(key,JSON.stringify(recent([entry,...others])));
      return true;
    } catch { return false; }
  }
  function remove(id) {
    try {
      const keep = read().filter(row => row.id !== id);
      if (!keep.length) return clear();
      localStorage.setItem(key,JSON.stringify(keep));
      return true;
    } catch { return false; }
  }
  function clear() {
    try { localStorage.removeItem(key); return true; } catch { return false; }
  }
  return {key,preference,list,save,remove,clear,enabled,setEnabled};
};
