// A sleeping browser may wake after the Shiny session has already ended.
// Let normal reconnection finish first. Never replay inputs or poll a live tab.
(() => {
  const key = 'cultr.reloaded.' + location.pathname;
  let disconnected = false, checking = false, timer;
  const overlay = () => document.getElementById('shiny-disconnected-overlay');
  const ready = () => disconnected && !document.hidden && navigator.onLine && overlay() &&
    !document.getElementById('shiny-reconnect-text');
  // Selected items can belong to another calendar week or group's History.
  const unfinished = () => document.querySelector('#shiny-modal, dialog[open], #backup_page:not([hidden])') ||
    window.cultrPlanViews.hasSelection() || window.cultrHistoryPlan.hasSelection();
  function explain(message) {
    const banner = document.getElementById('connection-notice') || document.createElement('div');
    banner.id = 'connection-notice';
    banner.setAttribute('role','alert');
    banner.textContent = message;
    const dialogs = document.querySelectorAll('dialog[open]');
    (dialogs[dialogs.length-1] || document.body).prepend(banner);
  }
  async function recover() {
    if (!ready() || checking) return;
    if (unfinished()) {
      explain('Disconnected. Keep a copy of any unsaved work before reloading. Check History or Plans before saving again.');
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
    if (disconnected && !document.hidden) timer = setTimeout(recover,1500);
  }
  $(document).on('shiny:connected',() => {
    disconnected = false;
    clearTimeout(timer);
    document.getElementById('connection-notice')?.remove();
  }).on('shiny:disconnected',() => {
    disconnected = !!document.querySelector('#current_table > *');
    wake();
  });
  document.addEventListener('visibilitychange',wake);
  window.addEventListener('focus',wake);
  window.addEventListener('online',wake);
})();
