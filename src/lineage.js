$(function () {
  // Adjacent readings can share a pixel on long timelines. Keep the full
  // records in the selected group's list and count overlapping marks.
  const view = document.getElementById('lineage_view');
  // Read formatted counts from the accessible labels. Collapse whitespace
  // around inline tags without changing user-entered medium or stock names.
  function markerTitle(point) {
    const observation = point.dataset.lineageEvent === 'observe';
    return Array.from(point.querySelectorAll('.sr-only'), ({textContent}) =>
      observation ? textContent.trim().replace(/\s+/g, ' ') : textContent).join('\n');
  }
  function fitMarkers(chart) {
    for (const mark of chart.querySelectorAll('.tree-mark')) mark.title = markerTitle(mark);
    const width = chart.querySelector('.lineage-track')?.clientWidth;
    if (!width) return;
    for (const track of chart.querySelectorAll('.lineage-track')) {
      const previous = new Map();
      const freezes = new Map();
      for (const point of track.querySelectorAll('.lineage-point')) {
        const kind = point.dataset.lineageEvent;
        const prior = previous.get(kind);
        point.title = markerTitle(point);
        point.classList.remove('compact', 'merged');
        delete point.dataset.count;
        // The displayed stock can sit to the right of its transfer time.
        const x = kind === 'freeze' ? point.offsetLeft : parseFloat(point.style.left) * width / 100;
        if (prior && Math.abs(x - prior.x) < 21) {
          point.classList.add('merged');
          prior.point.dataset.count = String(++prior.count);
          prior.point.title += '\n' + point.title;
        } else {
          const label = point.querySelector('.lineage-value');
          const span = label ? label.offsetWidth + 16 : 0;
          const left = span > width - x;
          point.classList.toggle('near-end',left);
          if (left && span > x) point.classList.add('compact');
          if (prior && x - prior.x < prior.right + (left ? span : 8)) {
            prior.point.classList.add('compact');
            point.classList.add('compact');
          }
          previous.set(kind, {x, point, count: 1, right:left ? 8 : span});
        }
        if (kind === 'freeze') freezes.set(point.dataset.stockId, previous.get(kind).point);
      }
      // Merged stocks share the visible marker on this parent only. The
      // right edge stays at the child's entry time as the chart resizes.
      if (freezes.size) {
        const lane = track.closest('.lineage-lane').dataset;
        const id = lane.lineageGroup || lane.endedId;
        for (const link of chart.querySelectorAll('.lineage-link.thaw[data-parent-id="' + id + '"]')) {
          const point = freezes.get(link.dataset.stockId);
          if (!point) continue;
          link.style.left = point.style.left;
          const branch = point.classList.contains('stock-branch');
          link.classList.toggle('from-branch', branch);
          // Clear the Passage icon (23px across) when the two dates line up.
          link.classList.toggle('near-passage', branch && link.clientWidth < 14);
        }
      }
    }
  }
  function fitView() {
    fitMarkers(view);
    const viewport = view.querySelector('.tree-viewport');
    if (!viewport) return;
    const group = viewport.querySelector('[aria-current=true]');
    if (!group || !viewport.clientWidth) return;
    // Scroll the diagram only. Keep the mode and scope controls in place.
    viewport.scrollLeft = group.offsetLeft - viewport.clientWidth / 2;
    viewport.scrollTop = group.offsetTop + (group.offsetHeight - viewport.clientHeight) / 2;
  }
  new ResizeObserver(fitView).observe(view);
  new MutationObserver(fitView).observe(view, {childList: true});
  document.addEventListener('cultr-count-format', () => fitMarkers(view));

  const inventory = document.getElementById('inventory_page');
  const table = document.getElementById('current_table');
  const fitEnded = () => { if (table.querySelector('.ended-timeline')) fitMarkers(table); };
  new ResizeObserver(fitEnded).observe(table);
  new MutationObserver(fitEnded).observe(table,{childList:true});
  const rail = document.getElementById('group_rail');
  const send = (name,value) => Shiny.setInputValue(name,value,{priority:'event'});
  let listTop = 0, tableTop = 0, railTop = 0;
  // Capture while the list still has dimensions. The window may already
  // have lost its scroll position by the time the server replies.
  inventory.addEventListener('click', () => {
    listTop = window.scrollY;
    tableTop = table.scrollTop;
    railTop = 0;
  }, true);
  rail.addEventListener('scroll', e => {railTop = e.target.scrollTop;}, true);
  document.addEventListener('click', event => {
    const button = event.target.closest('button');
    if (!button) return;
    const d = button.dataset;
    if (button.id === 'back_to_cultures') send('group_return',true);
    else if (button.id === 'previous_group') send('previous_group',true);
    else if (d.groupTab) send('group_tab',d.groupTab);
    else if (d.railId) send('rail_pick',d.railId);
    else if (d.lineageGroup) send('lineage_pick',d.lineageGroup);
    else if (d.lineageId || d.compareId) {
      send(d.lineageId ? 'open_lineage' : 'open_compare', {
        id:d.lineageId || d.compareId, source:!!button.closest('#source_records')
      });
    }
  });

  // Shiny replaces the rail on a change of selection or record update.
  new MutationObserver(() => {
    const rows = rail.querySelector('.rail-rows');
    if (!rows) return;
    rows.scrollTop = railTop;
    const selected = rows.querySelector('[aria-current]');
    if (selected) {
      const rect = selected.getBoundingClientRect(), box = rows.getBoundingClientRect();
      if (rect.top < box.top || rect.bottom > box.bottom)
        rows.scrollTop += rect.top - box.top - (box.height - rect.height) / 2;
    }
  }).observe(rail,{childList:true});

  let pending, lastTab;
  const feedback = window.cultrFeedback;
  Shiny.addCustomMessageHandler('cultr-lineage-nav', ({to,id,tab}) => {
    cancelAnimationFrame(pending);
    if (to === 'plans') {
      lastTab=null;
      return window.cultrShowPlans();
    }
    const target = tab ? '#group_' + to + '[aria-current]' : {
      inventory:'#inventory_page h1',
      reference:'#reference_page h1',
      row:'#lineage_view [data-lineage-group="' + id + '"][aria-current=true]'
    }[to] || '#group_header [data-group-id="' + id + '"] h2';
    // Hidden Shiny outputs can arrive after the tabs. Scrolling before
    // their first render leaves most of the new panel below the fold.
    const content = to==='history' ? '#group_records [data-history-id="'+id+'"]' :
      tab && {lineage:'#lineage_view .lineage-summary',compare:'#cm-work .cm-chart'}[to];
    let frames = 120;
    function focusTarget() {
      // Returning to a group with picks restores Reuse instead of the group header.
      const panel = content && document.querySelector(content);
      const reuse = to==='history' && panel?.classList.contains('history-planning');
      const el = reuse ? panel.querySelector('.history-plan-close') : document.querySelector(target);
      if (!el?.getClientRects().length || (content && !panel?.getClientRects().length)) {
        if (--frames > 0) pending = requestAnimationFrame(focusTarget);
        return;
      }
      if (reuse) {
        lastTab=to;
        window.scrollTo(0,0);
        el.focus({preventScroll:true});
        return;
      }
      if (to === 'inventory') {
        table.scrollTop = tableTop;
        window.scrollTo(0,listTop);
        const chosen = table.querySelector('.chosen [data-culture-id]');
        if (chosen) chosen.focus({preventScroll:true});
        if (lastTab) {
          feedback.enter(inventory,340,-20);
          feedback.mark(chosen?.closest('article,tr'));
        }
        lastTab=null;
        if (chosen) return;
      } else if (to === 'row') el.scrollIntoView({block:'nearest'});
      else if (tab) {
        // Leave the selected tab and its content in view on a short screen.
        if (el.getBoundingClientRect().bottom > innerHeight / 2)
          el.closest('nav').scrollIntoView({block:'start'});
      }
      else window.scrollTo(0,0);
      if (el.tagName === 'H1') el.tabIndex = -1;
      el.focus({preventScroll:true});
      if (tab && lastTab!==to) {
        feedback.underline(document.getElementById('group_'+lastTab),el);
        feedback.enter(document.getElementById(to+'_page'));
      } else if (!tab && id && to!=='row') {
        const details = document.getElementById('details');
        if (lastTab) {
          feedback.enter(details,280);
          feedback.mark(el.closest('.detail'));
        } else feedback.enter(details,340,20);
      }
      if (to!=='row') lastTab=id ? to : null;
    }
    pending = requestAnimationFrame(focusTarget);
  });
});
