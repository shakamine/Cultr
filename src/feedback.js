window.cultrFeedback = (() => {
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  function enter(el, duration=260, travel=0) {
    if (!el || reduced.matches) return;
    const start = {opacity:.55};
    if (travel) start.transform = 'translateX('+travel+'px)';
    el.animate([start, {opacity:1,transform:'none'}],{duration,easing:'ease-out'});
  }
  function underline(from,to) {
    if (reduced.matches || !from || !to?.offsetWidth || from===to) return;
    const delta = from.getBoundingClientRect().left-to.getBoundingClientRect().left;
    const scale = from.offsetWidth/to.offsetWidth;
    to.animate([{transform:'translateX('+delta+'px) scaleX('+scale+')'},{transform:'none'}],
      {duration:300,easing:'ease-out',pseudoElement:'::after'});
  }
  const marks = new WeakMap();
  function mark(el, kind='target') {
    if (!el || !el.getClientRects().length || (kind==='target' && el.dataset.cue==='saved')) return;
    clearTimeout(marks.get(el));
    const duration = {target:1280, destination:1000, step:250}[kind] ?? 1500;
    el.style.setProperty('--cue-duration',duration+'ms');
    el.dataset.cue = kind;
    marks.set(el,setTimeout(()=>{
      delete el.dataset.cue;
      el.style.removeProperty('--cue-duration');
    },duration));
  }
  // Each receipt owns its timer. Hover, keyboard review and expanded details
  // all pause the same countdown.
  function expire(el,seconds,dismiss) {
    const events = new AbortController();
    let timer, started, remaining=seconds*1000;
    function update() {
      if (timer) {
        clearTimeout(timer);
        remaining-=performance.now()-started;
        timer=null;
      }
      if (el.matches(':hover,:focus-within') || el.querySelector('details[open]')) return;
      started=performance.now();
      timer=setTimeout(dismiss,remaining);
    }
    for (const type of ['mouseenter','mouseleave','focusin','focusout','toggle'])
      el.addEventListener(type,update,{capture:true,signal:events.signal});
    update();
    return ()=>{clearTimeout(timer);events.abort();};
  }
  return {mark,expire,enter,underline};
})();

// Only submitted record requests start a wait. A click can fail local validation.
$(function () {
  let active;
  function finish(result={}) {
    if (!active) return;
    const {form, button, first, second} = active;
    clearTimeout(first);
    clearTimeout(second);
    button.removeAttribute('data-wait');
    button.removeAttribute('aria-busy');
    button.removeAttribute('aria-label');
    button.inert = false;
    active = null;
    if (form.isConnected) form.finishQuick?.(result);
  }
  $(document).on('shiny:inputchanged', event => {
    if (!event.value || !['quick_save','save_record','quick_commit','commit'].includes(event.name)) return;
    const form = document.querySelector('#shiny-modal .record-form');
    const id = event.name === 'quick_save' ? 'save_record' : event.name;
    const button = document.getElementById(id);
    if (!button || !form) return;
    const token = form.dataset.formToken;
    if (active?.token === token) return event.preventDefault();
    finish();
    button.inert = true;
    button.setAttribute('aria-busy','true');
    function label(text) {
      button.dataset.wait = text;
      button.setAttribute('aria-label', text);
    }
    active = {token,form,button, first:setTimeout(()=>label('Saving…'),250),
      second:setTimeout(()=>label('Still saving…'),3000)};
  });
  Shiny.addCustomMessageHandler('cultr-save-finished', result => {
    if (active?.token === result.token) finish(result);
  });
  // Let recovery see the pending request first. Release the quick-entry lock
  // so the operator can still inspect and copy drafts in the other tabs.
  $(document).on('shiny:disconnected',()=>queueMicrotask(finish));
});
