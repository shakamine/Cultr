$(function () {
  // Adjacent readings can share a pixel on long timelines. Keep the full
  // records in the selected group's list and count overlapping marks.
  const view = document.getElementById('lineage_view');
  function fitMarkers() {
    const width = view.querySelector('.lineage-track')?.clientWidth;
    if (!width) return;
    for (const track of view.querySelectorAll('.lineage-track')) {
      const previous = new Map();
      const freezes = new Map();
      for (const point of track.querySelectorAll('.lineage-point')) {
        const kind = point.dataset.lineageEvent;
        const x = parseFloat(point.style.left) * width / 100;
        const prior = previous.get(kind);
        point.title = point.querySelector('.sr-only').textContent;
        point.classList.remove('compact', 'merged');
        delete point.dataset.count;
        if (prior && x - prior.x < 21) {
          point.classList.add('merged');
          prior.point.dataset.count = String(++prior.count);
          prior.point.title += '\n' + point.title;
        } else {
          if (prior && x - prior.x < 92) {
            prior.point.classList.add('compact');
            point.classList.add('compact');
          }
          previous.set(kind, {x, point, count: 1});
        }
        if (kind === 'freeze') freezes.set(point.dataset.stockId, previous.get(kind).point.style.left);
      }
      // Merged stocks share the visible marker on this parent only. The
      // right edge stays at the child's entry time as the chart resizes.
      if (freezes.size) {
        const id = track.closest('[data-lineage-group]').dataset.lineageGroup;
        for (const link of view.querySelectorAll('.lineage-link.thaw[data-parent-id="' + id + '"]')) {
          link.style.left = freezes.get(link.dataset.stockId);
        }
      }
    }
  }
  function fitView() {
    const viewport = view.querySelector('.tree-viewport');
    if (!viewport) return fitMarkers();
    const group = viewport.querySelector('[aria-current=true]');
    if (!group || !viewport.clientWidth) return;
    // Scroll the diagram only. Keep the mode and scope controls in place.
    viewport.scrollLeft = group.offsetLeft - viewport.clientWidth / 2;
    viewport.scrollTop = group.offsetTop + (group.offsetHeight - viewport.clientHeight) / 2;
  }
  new ResizeObserver(fitView).observe(view);
  new MutationObserver(fitView).observe(view, {childList: true});

  document.addEventListener('click', event => {
    const button = event.target.closest('[data-lineage-id]');
    if (button) Shiny.setInputValue('open_lineage', {
      id: button.dataset.lineageId, source: !!button.closest('#source_records')
    }, {priority: 'event'});
    const compare = event.target.closest('[data-compare-id]');
    if (compare) Shiny.setInputValue('open_compare', {
      id: compare.dataset.compareId, source: !!compare.closest('#source_records')
    }, {priority: 'event'});
    const row = event.target.closest('[data-lineage-group]');
    if (row) Shiny.setInputValue('lineage_pick', row.dataset.lineageGroup, {priority: 'event'});
  });

  // Wait for the requested group, since a formerly hidden Shiny output
  // can still contain the previous group's markup during the page change.
  let pending;
  Shiny.addCustomMessageHandler('cultr-lineage-nav', ({to, id, back}) => {
    document.getElementById('lineage_back').disabled = !back;
    cancelAnimationFrame(pending);
    const target = {
      inventory: '#inventory_page h1',
      reference: '#reference_page h1',
      history: '#details [data-group-id="' + id + '"] .history-head [data-lineage-id]',
      lineage: '#lineage_page h1',
      compare: '#compare_page h1',
      row: '#lineage_view [data-lineage-group="' + id + '"][aria-current=true]'
    }[to];
    let frames = 120;
    function focusTarget() {
      const el = document.querySelector(target);
      if (el?.getClientRects().length) {
        if (el.tagName === 'H1') el.tabIndex = -1;
        el.focus({preventScroll: true});
        if (to === 'row' || to === 'history') el.scrollIntoView({block: 'nearest'});
        else window.scrollTo(0, 0);
      } else if (--frames > 0) pending = requestAnimationFrame(focusTarget);
    }
    pending = requestAnimationFrame(focusTarget);
  });
});
