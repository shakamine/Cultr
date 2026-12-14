// Apply the saved preference in the head, before the first screen is painted.
(() => {
  const key = 'cultr.theme.' + location.pathname;
  const system = window.matchMedia('(prefers-color-scheme: dark)');
  let mode;

  function apply(value) {
    mode = value === 'dark' || value === 'light' ? value : 'auto';
    const dark = mode === 'dark' || (mode === 'auto' && system.matches);
    document.documentElement.dataset.theme = dark ? 'dark' : 'light';
    for (const button of document.querySelectorAll('#theme_choice button')) {
      button.setAttribute('aria-pressed', String(button.dataset.mode === mode));
    }
  }

  try { apply(localStorage.getItem(key)); } catch { apply('auto'); }
  system.addEventListener('change', () => {
    if (mode === 'auto') apply(mode);
  });
  window.addEventListener('storage', event => {
    if (event.key === key || event.key === null) apply(event.newValue);
  });
  document.addEventListener('DOMContentLoaded', () => {
    apply(mode);
    for (const button of document.querySelectorAll('#theme_choice button')) {
      button.addEventListener('click', () => {
        apply(button.dataset.mode);
        try { localStorage.setItem(key, mode); } catch { /* Keep the choice in this tab. */ }
      });
    }
  });
})();
