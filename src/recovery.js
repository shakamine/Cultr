// A sleeping browser may wake after the Shiny session has already ended.
// Let normal reconnection finish first. Never replay inputs or poll a live tab.
(() => {
  const key = 'cultr.reloaded.' + location.pathname;
  let disconnected = false, checking = false, timer, uncertain = false;
  const overlay = () => document.getElementById('shiny-disconnected-overlay');
  const retrying = () => document.getElementById('shiny-reconnect-text');
  const retries = new MutationObserver(() => {
    if (!retrying()) wake();
  });
  function ready() {
    if (!disconnected || document.hidden || !navigator.onLine || !overlay()) return false;
    if (!retrying()) return true;
    // Shiny can remove its retry notice without firing another disconnect.
    retries.observe(document.body,{childList:true,subtree:true});
    return false;
  }
  // Closed panels and selections on other pages can still contain drafts.
  const unfinished = () => document.querySelector(
    '#shiny-modal, dialog[open], [data-unsaved], #backup_page:not([hidden]), #ask_work:not([hidden])'
  ) || ['ask_prompt','backup_note'].some(id => document.getElementById(id)?.value.trim()) ||
    window.cultrPlanViews.hasSelection() || window.cultrHistoryPlan.hasSelection();
  function explain(message) {
    const banner = document.getElementById('connection-notice') || document.createElement('div');
    banner.id = 'connection-notice';
    const text = document.createElement('span');
    text.setAttribute('role','alert');
    text.textContent = message;
    // On phones the notice covers the controls for reopening closed drafts.
    const dismiss = document.createElement('button');
    dismiss.type = 'button';
    dismiss.setAttribute('aria-label','Dismiss connection notice');
    dismiss.textContent = '×';
    dismiss.onclick = () => banner.remove();
    banner.replaceChildren(text,dismiss);
    const dialogs = document.querySelectorAll('dialog[open]');
    (dialogs[dialogs.length-1] || document.body).prepend(banner);
  }
  async function recover() {
    if (!ready() || checking) return;
    if (uncertain || unfinished()) {
      explain(uncertain
        ? 'Disconnected. Save result unknown. Keep a copy of your entries. Check History or Plans before saving again.'
        : 'Disconnected. Keep a copy of any unsaved work before reloading. Check History or Plans before saving again.');
      return;
    }
    checking = true;
    try {
      // Stop a failing server from putting the browser in a reload loop.
      if (Date.now() - Number(sessionStorage.getItem(key)) < 60000) {
        explain('Disconnected again. Reload when the connection is stable.');
        return;
      }
      const response = await fetch('cultr-assets/cultr.png', {
        cache:'no-store', mode:'same-origin', redirect:'error', signal:AbortSignal.timeout(5000)
      });
      if (!response.ok || !response.headers.get('content-type')?.startsWith('image/')) return;
      if (!ready() || unfinished()) return;
      sessionStorage.setItem(key,String(Date.now()));
      location.reload();
    } catch {
      // A later focus, visibility or online event can retry the check.
      if (ready()) explain('Disconnected. Reload when the connection is available.');
    } finally {
      checking = false;
    }
  }
  function wake() {
    clearTimeout(timer);
    retries.disconnect();
    if (disconnected && !document.hidden) timer = setTimeout(recover,1500);
  }
  $(document).on('shiny:connected',() => {
    disconnected = false;
    uncertain = false;
    wake();
    document.getElementById('connection-notice')?.remove();
  }).on('shiny:disconnected',() => {
    uncertain = !!document.querySelector('.modal-footer [aria-busy=true], #plan_dialog[aria-busy=true]');
    disconnected = !!document.querySelector('#current_table > *');
    wake();
  });
  document.addEventListener('visibilitychange',wake);
  window.addEventListener('focus',wake);
  window.addEventListener('online',wake);
})();
