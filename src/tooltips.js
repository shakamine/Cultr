// Delegate to the live controls. Shiny and Plans both replace parts of the page.
(() => {
  const performed = 'When the work took place. A date alone is enough if the time is unknown.';
  const confluence = 'Percentage of the culture surface covered by cells, from 0 to 100.';
  const plannedLabel = 'Name a future group for this schedule. It stays out of Cultures until recorded.';
  const passage = 'Passage number for this group. An unknown number is different from zero.';
  const hints = {
    operator_value: 'Optional default for this browser. Clear the name to show Unknown.',
    editor_name: 'The person making this edit. The original performer is kept separately.',
    schedule_time_default: 'Show an optional time field on every schedule item in this browser.',
    area_guide_default: 'Open the confluence guide by default in Observe / Feed on this browser.',
    action_note: 'Add a dated note to this group without changing any quantities.',
    action_split_group: 'Split or rename this group',
    retained_label: 'Edit this label to rename the original group. Its quantity updates as you add groups.',
    show_time: 'Show time fields throughout this draft. Clear an entered time to remove it.',
    history_plan_start: 'Place the earliest selected date here and keep gaps between the other days.',
    history_plan_amounts: 'Include recorded quantities and treatment names, including Keep active.',
    history_plan_time: 'Use the local performed time where it was recorded.',
    history_plan_notes: 'Copy attached notes. Standalone notes always become tasks.',
    cell_format: 'Change how counts appear in this browser. Stored numbers stay the same.',
    inline_icons: 'Show icons in Preview, History, Lineage and Plans.',
    ongoing: 'Show this treatment until you record End treatment.',
    inventory: 'Switch between active groups, frozen vials and groups that have ended.',
    search: 'Filter this inventory by group label, cell line, clone or location.',
    culture_sort: 'Choose the order of groups in both the list and grid.',
    ended_sort: 'Order ended cultures by end date, last observation, time since start or group label.',
    group_by_lineage: 'Group active cultures by the most recent Thaw or registration.',
    ended_view: 'See the full list or trace transfers between groups that ended in a calendar window.',
    ended_month: 'Choose the last month. Only months with matching ended cultures appear.',
    ended_span: 'Include the selected month alone or the previous month as well.',
    reference_open: 'Add or edit the cell lines and vessels shared by culture records.',
    new_group: 'Add an existing culture and its starting details to the active inventory.',
    external_thaw: 'Create a group from vials outside Cultr’s frozen stock.',
    observe: 'Record confluence or live cells/mL and which vessels the reading represents.',
    feed: 'Record a medium change for the group.',
    action_passage: 'Record the vessels collected and the new groups seeded from them.',
    action_treat: 'Add a treatment to the group’s history.',
    action_freeze: 'Move the recorded quantity out of active culture and add frozen vials.',
    action_harvest_cells: 'Record a sample and subtract the harvested vessels from active culture.',
    action_harvest_supernatant: 'Record a sample while keeping the vessels in active culture.',
    action_end: 'Remove some or all vessels from active culture. Their history remains available.',
    preview: 'Review the proposed changes and warnings before saving the record.',
    line_name: 'Name used to select this cell line in culture records.',
    clone: 'Optional identifier for a distinct clone of this cell line.',
    source: 'Where the cell line came from, such as a supplier or lab.',
    vessel_name: 'Name shown in vessel lists and on culture records.',
    unit: 'Choose what counts as one vessel. Each plate counts as one unit.',
    area_cm2: 'Documented growth area of one unit. Cultr uses it to show live cells per cm².',
    area_source: 'Where the area value came from, such as a product data sheet.',
    label: 'Enter the label that identifies this group in Cultures.',
    cell_line_id: 'Select a cell line and clone from Reference data.',
    vessel_id: 'Choose a vessel from Reference data. It sets the unit used for quantities.',
    quantity: 'Enter the whole number of vessels covered by this record.',
    passage,
    seed_live_per_ml: 'Initial live cells per mL of culture medium.',
    seed_live_per_cm2: 'Initial live cells per square centimetre.',
    seed_live_per_unit: 'Initial live cell count for one vessel. Counts can use K for thousands or M for millions.',
    medium: 'Enter the medium associated with this record.',
    treatment: 'Enter the treatment description to show in the group’s history.',
    location: 'Where to find this group in the lab.',
    performed_mode: performed,
    performed_day: performed,
    performed_clock: 'Enter the time in the lab’s time zone using a 24-hour clock.',
    performed_by: 'Optional name of the person who carried out this work or edit.',
    note: 'Optional context to keep with this record.',
    confluence_pct: confluence,
    culture_mode: 'Use live cells/mL for new observations. Existing readings keep their original units.',
    volume_per_vessel_ml: 'Optional medium volume per vessel at this reading. The group default stays unchanged.',
    live_cells_ml: 'Live cells per mL. Use K for thousands or M for millions. Enter 0 for a measured zero.',
    harvested: 'Number of vessels from this group included in the suspension.',
    destination_passage: 'Enter the reported passage number for the new groups if the source number is unknown.',
    count_mode: 'Choose whether the reading counts live cells or all cells, or leave it uncounted.',
    concentration: 'Enter the final concentration in cells per mL for the selected count type.',
    viability_pct: 'Percentage of counted cells that were live. Needed to calculate live cells from a Total reading.',
    volume_ml: 'Optional total suspension volume in mL. Used to calculate totals from a concentration and volumes from split ratios.',
    extra_parents: 'Select other source groups that contributed to the same suspension.',
    add_output: 'Add a new group on a separate tab and keep the entries on this tab.',
    remove_output: 'Remove only the current tab and its entries from this draft.',
    mode: 'Choose a split ratio, a target per vessel or a target per mL for a suspension culture.',
    ratio: 'Enter the denominator. A value of 4 represents one quarter of an average source vessel per destination vessel.',
    cells: 'Target number of live cells for each vessel in this destination.',
    density: 'Target live cells per mL in the destination. Volume per vessel determines the corresponding cell count.',
    vials: 'Enter the number of frozen vials involved in this record.',
    storage_location: 'Freezer, box or position used to find the frozen stock.',
    vial_mode: 'Enter a cell count or well equivalents with confluence. Leave the fields blank if unknown.',
    cells_per_vial: 'Cell count for one vial, independent of the number of vials in the lot.',
    wells_per_vial: 'Number of wells represented by the contents of one vial. Fractions are allowed.',
    external_source: 'Label, lot or origin of vials that came from outside Cultr.',
    volume_unit: 'Choose the unit used for the collected sample volume.',
    reason: 'Optional explanation saved with this change.',
    edit_sample_label: 'Optional label to identify the collected sample.',
    edit_stock_label: 'Name used for this lot in Frozen stock.',
    edit_passage: 'Review the change to this group and its descendants before saving.',
    replacement_pct: confluence,
    planned_choice: 'Choose a plan item. Link on save and Copy values work independently.',
    plan_link: 'Saving can complete one matching item and link it to this record.',

    lineage_mode: 'View events over time or trace connections between groups in the family tree.',
    lineage_scope: 'Ancestors follows the paths to this group. Family adds related branches and descendants.',
    lineage_since_thaw: 'Start each branch at its latest Thaw or registration. Leave earlier stock sources out of the chart.',
    lineage_observe: 'Show or hide observation markers in this view.',
    lineage_feed: 'Show or hide medium change markers in this view.',
    previous_group: 'Return to the previous group in this view.',
    group_history: 'Open records for the selected group.',
    group_compare: 'Compare growth with the selected group as the reference.',
    group_lineage: 'Trace the source groups of this culture.',
    compare_export: 'Start an export with the reference and all selected comparison groups.',
    'export-scope': 'Choose how far back to follow source groups from the current episode.',
    'export-passages': 'Number of previous passages to include along each source path.',
    'export-search': 'Find active or ended groups to include in this file.',
    'export-next': 'Check the included groups, records and date range before downloading.',

    tab_plans: 'View the schedule. The badge counts pending items due today in the lab’s time zone.',
    kind: 'Choose a culture operation or a task you can complete without a culture record.',
    title: 'Describe the task to show on the schedule and checklist.',
    group: 'Choose an active or planned group, or leave the item unassigned.',
    planned_label: plannedLabel,
    destination_label: plannedLabel,
    destination: 'Choose the planned group that follow-up items can refer to after passage.',
    day: 'Choose a date in the lab’s time zone or leave the date open.',
    time: 'Optional time on the selected date in the lab’s time zone.',
    notes: 'Keep instructions or context with the scheduled item.',
    'pe-name': 'Leave blank on a new plan to name it automatically. Renaming affects the whole plan.',
    'pe-append': 'Add these items to an existing plan with pending work.',
    'pe-start': 'Move all dated items together, keeping their times and spacing.',
    'pe-combine': 'Group these copies into a single new plan.',
    'pe-another': 'Add another item to this plan using the previous date.',
    shift_days: 'Number of calendar days to move the affected items forward.',
    shift_reason: 'Optional explanation kept in the affected items’ schedule history.',
    'pp-scope': 'Choose which scheduled items to print. Canceled items are always excluded.',
    'pp-format': 'Choose a compact checklist or a worksheet with room for handwritten values.',
    'pp-grouping': 'Divide each day into sections by operation, culture or plan.',
    'pp-sort': 'Order items within each day or section. Dates stay in order.',
    'pp-completed': 'Include completed items and mark them as done.',

    backup_open: 'Manage automatic backups, save a copy or compare a backup with current data.',
    backup_enabled: 'Check for changes and make eligible backups when Cultr opens.',
    backup_interval: 'Minimum time after a successful backup before another automatic copy is due.',
    backup_unit: 'Measure the automatic backup interval in days or weeks.',
    backup_keep: 'How many automatic backups to retain. Manual and Before restore copies are kept separately.',
    backup_note: 'Optional text to identify this copy in Backup history.',
    backup_now: 'Create a manual backup kept until you delete it.',
    backup_upload: 'Choose a Cultr database file to verify and compare before restoring.'
  };

  // Repeated actions and headings without IDs. Only look up UI captions, never record text.
  const captions = {
    'Scope / quantity': 'What the record covers, such as affected vessels or a field corrected.',
    Entry: 'The input channel (Shiny or MCP), the performer if supplied and the time the record was saved.',
    Passage: passage,
    'Time since start': 'Time since the culture started. Date-only starts use calendar days.',
    'Last observation': 'Most recent reading, including observations inherited from a source group.',
    'Vials left': 'Vials still available out of the number originally frozen.',
    Successor: 'A new group that received vessels from the source during a split.',
    'Still in culture': 'How many vessels remain active in the source after this operation.',
    'Requested dose': 'Split ratio or target live cell count entered for one destination vessel.',
    'Volume to seed': 'Calculated volume per destination vessel when the record has enough information.',
    'Live cells/cm²': 'Live cells per unit of documented growth area.',
    'Live cells/mL': 'Live cell concentration in the suspension.',
    'Pool additional groups': hints.extra_parents,
    'Comparison candidates': 'Show or hide groups of the same cell line and clone as the reference.',
    'Match fields': 'Choose the equally weighted fields used to rank similar groups.',
    Match: 'Percentage of eligible fields that match the reference.',
    'Initial quantity': 'Live cells per vessel at the start. Comparisons require the same unit and basis.',
    'Elapsed days': 'Align points by time since each group started.',
    'Clear all': 'Remove comparison groups and keep the reference.',
    'Reset match settings': 'Select all six fields and restore the default tolerances.',
    'Reset to defaults': 'Restore default match, chart and sorting preferences for this browser.',
    'Select items': 'Choose items across dates and plans to edit, copy or print.',
    'Select range': 'Add matching items from the first date through the last, even outside the visible weeks.',
    'Duplicate item': 'Copy this item and its dates into another editable row.',
    Duplicate: 'Make independent copies, leaving the original schedule unchanged.',
    Omit: 'Exclude this item from this operation. The original stays in its plan.',
    'Record now': 'Open the record form for this item. Saving an observation completes the item automatically.',
    'Link existing record': 'Complete this item using a matching record already in History.',
    'Link planned group': 'Assign pending items for this planned group to an active culture.',
    'Keep on source': 'Keep this item assigned to its original group and clear Needs review.',
    'Postpone from here': 'Preview a date shift for this and later pending items in the same plan.',
    'Schedule history': 'See when this item changed and compare its previous and current details.',
    'Next eligible backup': 'The next time a visit can trigger an automatic backup if data has changed.',
    'Storage used for backups': 'Total size of the copies listed in Backup history. The current database is excluded.',
    'Before restore': 'Copy of the previous database saved just before a restore. Kept until deleted.'
  };

  const bySelector = [
    ['.auto-label', 'Suggest an available label by increasing the final number or adding -1.'],
    ['.reuse-label', 'Give one destination the original label when the source ends or its remaining vessels take a new label.'],
    ['#rename_remaining > summary', 'Rename the vessels left in the original group. One destination can then keep its previous label.'],
    ['[data-culture-id]', 'Open this group’s actions and history.'],
    ['[data-source-id]', 'Open this group’s history without changing your inventory selection.'],
    ['[data-previous-id]', 'Show the previous generation through the passage or freeze.'],
    ['[data-read-stock]', 'View the frozen stock and remaining vials.'],
    ['#stock_search, #pick_search', 'Combine words from a label, cell line, clone, source, location, passage or freeze date.'],
    ['#stock_order, #pick_order', 'Sort lots within each cell line and clone.'],
    ['.stock-label', 'Show the full label and recorded details for this lot.'],
    ['[data-thaw-id]', 'Select this lot. Vials are deducted only when you save.'],
    ['[data-use-external]', 'Record external vials without changing frozen stock.'],
    ['[data-reference-id]', 'Review changes to the shared reference and its linked groups.'],
    ['.history-plan-toggle', 'Select actual records to build a new schedule.'],
    ['.history-select-matches', 'Add all eligible matches, including records below the fold. Keep earlier selections.'],
    ['.history-create-schedule', 'Prepare an editable draft. No items are scheduled until you save.'],
    ['.history-plan-change', 'Assign these items to another group or leave them unassigned.'],
    ['.history-plan-shortcut input[type=date]', hints.history_plan_start],
    ['.history-plan-shortcut [id$="-copy-amounts"]', hints.history_plan_amounts],
    ['.history-plan-shortcut [id$="-copy-time"]', hints.history_plan_time],
    ['.history-plan-shortcut [id$="-copy-notes"]', hints.history_plan_notes],
    ['[data-history-jump="oldest"]', 'Jump to the earliest matching record.'],
    ['[data-history-jump="latest"]', 'Jump to the most recent matching record.'],
    ['.history-show-voided', 'Include voided records as read-only entries.'],
    ['#export-optional > summary', 'Choose which extra fields the download includes.'],
    ['[data-correct-id]', 'Correct the original record. Linked views will show the updated value.'],
    ['[data-passage-group]', hints.edit_passage],
    ['.history-time', performed],
    ['.history-origin', 'This earlier record belongs to the source group before a split.'],
    ['.history-number', passage],
    ['[data-quick-action="observe"]', 'Record a new observation. You can also add a feed.'],
    ['[data-quick-action="feed"]', 'Record a feed, with an optional observation.'],
    ['[data-quick-action="passage"]', 'Record a passage for this group.'],
    ['#quick_reset', 'Clear this group’s draft only.'],
    ['#quick_prev, #quick_next', 'Switch groups without saving.'],
    ['#plans_count', 'Open pending items for today and earlier dates.'],
    ['[data-condition="treat"]', 'Latest ongoing treatment. See the group details for all ongoing treatments.'],
    ['[data-condition="feed"]', 'Days since the last feed or the passage that started this group.'],
    ['.export-open', 'Choose groups, history and fields to download as JSON or Markdown.'],
    ['[data-export-field="corrections"]', 'Include the history of corrections alongside current values.'],
    ['[data-export-field="plans"]', 'Include schedule items linked to the exported records.'],
    ['[name="export-format"][value="json"]', 'Structured data for software to read.'],
    ['[name="export-format"][value="markdown"]', 'A text report with headings for reading and sharing.'],
    ['#theme_choice [data-mode="auto"]', 'Follow the light or dark setting on this device.'],
    ['.cm-reference .cm-row-label, .cm-ref', 'The reference group stays on the chart and sets the basis for match scores.'],
    ['.cm-row-label input', 'Add or remove this group from the comparison chart.'],
    ['.cm-observation', 'Filled circles show recorded observations.'],
    ['.cm-seed', 'Open circles show the initial density. Hover over a point to check for a target.'],
    ['.cm-passage', 'Filled circles show the density from the vessels counted at passage.'],
    ['.cm-metric [data-metric="density"]', 'Compare live cells per cm² at seeding and passage.'],
    ['.cm-metric [data-metric="total_live_cells"]', 'Uses the volume and group size recorded at each observation.'],
    ['.cm-remove', 'Remove this group from the chart. Its records stay in Cultures.'],
    ['.cm-axis button:last-child', 'Place points on their recorded calendar dates.'],
    ['.cm-check input', 'Show or hide these events below the plot.'],
    ['.cm-search', 'Narrow the candidate list while keeping the groups already on the chart.'],
    ['.cm-tools-right button:first-of-type', 'Filter candidates by status, observations or the fields that match the reference.'],
    ['.cm-match-fields input', 'Include this field in the score when its reference value is known.'],
    ['.cm-settings select', 'Narrow the candidate list without removing groups from the chart.'],
    ['.cm-settings [aria-label="Passage ±"]', 'Largest passage difference that still counts as a match.'],
    ['.cm-settings [aria-label="Initial quantity ± (%)"]', 'Allowed difference as a percentage of the reference’s initial quantity.'],
    ['[data-schedule]', 'Schedule an item for this group.'],
    ['[data-plan-status]', 'Show or hide items with this status. Hidden items leave the selection.'],
    ['[data-plan-task]', 'Complete or reopen this task without creating a culture record.'],
    ['.pe-add-output', 'Add another planned group to receive follow-up items after passage.'],
    ['.pe-dates-toggle', 'Choose several dates to create an independent item for each day.'],
    ['[data-pe-remove]', 'Remove this date from the draft and keep the other dates.'],
    ['.pe-amounts > summary', 'Optional entries for Copy values. Scheduling leaves inventory unchanged.'],
    ['#backup_history button:nth-child(2)', 'Check this backup and compare it with the current database before restoring.'],
    ['#backup_history button:last-child', 'Review deletion of this backup. Current records stay unchanged.']
  ];

  function describe(control) {
    if (control.id === 'ask_recording') return control.getAttribute('aria-description');
    if (control.id === 'retained_label' && control.closest('#rename_remaining'))
      return 'Leave blank to keep the original label. Closing this section also skips the rename.';
    if (control.id === 'add_output' && control.closest('.split-editor'))
      return 'Move some vessels into a new group.';
    if (control.matches('.quantity-max')) {
      return control.closest('.record-form[data-saved-rows]')
        ? 'Use the inventory limit. Later records may require a lower quantity.'
        : 'Use the maximum available quantity.';
    }
    if (control.closest('.pe-vial-mode')) return hints.vial_mode;
    if (control.id === 'pick_void') return control.getAttribute('aria-description') ||
      'Check the effects of voiding this record before confirming.';
    const key = (control.id || control.name || control.closest('.shiny-date-input')?.id || '')
      .replace(/-selectized$/, '').replace(/^(dest_\d+_|amount_)/, '');
    if (control.id === 'label') {
      const form = control.closest('.record-form');
      if (!control.closest('.group-label-field'))
        return form?.querySelector('#vials') ? hints.edit_stock_label : hints.edit_sample_label;
    }
    if (key === 'volume' || (key.endsWith('volume_ml') && control.closest('.record-form')?.querySelector('#volume_unit, #edit_volume_unit')))
      return 'Amount collected in the selected unit. Leave blank if unknown.';
    if (control.closest('.culture-settings') && key.endsWith('volume_per_vessel_ml'))
      return 'Default medium volume per vessel. Observe starts with this volume until you record a reading.';
    if (key === 'edit_viability_pct' || (key === 'viability_pct' && control.closest('.suspension-reading')))
      return 'Optional percentage of live cells, from 0 to 100. The live cells/mL reading stays unchanged.';
    if (key === 'dose') {
      const mode = control.closest('.pe-amount-fields').querySelector('[name=amount_mode]').value;
      return mode === 'ratio' ? hints.ratio : mode === 'live_cells_cm2' ? hints.seed_live_per_cm2 : mode === 'live_cells_ml' ? hints.density : hints.cells;
    }
    if (key.startsWith('harvest_')) return hints.harvested;
    if (key.startsWith('plan_assign_')) return 'Choose the new group for pending follow-ups or keep the planned assignment.';
    if (key.startsWith('plan_route_')) return 'Decide what happens to this pending item when the record is saved.';
    if (/^edit_(source|destination)_quantities_/.test(key)) return hints.quantity;
    const hint = hints[key] || hints[key.replace(/^edit_/, '')];
    if (hint) return hint;
    for (const [selector, text] of bySelector) if (control.matches(selector)) return text;
    if (control.matches('th[scope=col], .history-meta strong, .backup-stats dt, .backup-kind, .extra-fields summary, #plans_view button, #plan_dialog button, #cm-work button'))
      return captions[control.textContent.trim()];
  }

  // Use one anchor for each composite control, including its icon and caption.
  function find(target) {
    if (target.dataset.treatments)
      return {anchor:target,control:target,text:target.dataset.treatments};
    if (target.closest('#help_page, .help-open, [title]:not([title=""]), .cm-chart, .selectize-dropdown')) return;
    const anchor = target.closest('.selectize-input, label') || target.closest(
      'input, textarea, select, button, summary, #ask_recording, th[scope=col], .history-meta strong, .history-time, .history-origin, .history-number, [data-condition], .cm-ref, .cm-key span, .backup-stats dt, .backup-kind');
    if (!anchor) return;
    const control = anchor.control || (anchor.htmlFor && document.getElementById(anchor.htmlFor)) ||
      (anchor.matches('.selectize-input') && anchor.querySelector('input')) || anchor;
    if (control.title) return;
    const text = describe(control);
    if (text) return {anchor, control, text};
  }

  const tip = document.createElement('div');
  tip.id = 'cultr_tooltip';
  tip.setAttribute('role', 'tooltip');
  let active, timer, keyboard = true;
  function available() {
    return active?.anchor.getClientRects().length && active.control.isConnected &&
      !document.querySelector('#help_page[open], .cp-tooltip, .cp-overlap') && !active.control.title;
  }
  const observer = new MutationObserver(() => {
    if (!tip.isConnected || !available()) hide();
  });
  function hide() {
    clearTimeout(timer);
    if (active && timer === null) {
      observer.disconnect();
      tip.remove();
      const field = active.control;
      const others = (field.getAttribute('aria-describedby') || '').split(/\s+/).filter(id => id && id !== tip.id);
      if (others.length) field.setAttribute('aria-describedby', others.join(' '));
      else field.removeAttribute('aria-describedby');
    }
    active = null;
  }
  function show() {
    if (!available()) return hide();
    timer = null;
    const {anchor, control, text} = active;
    tip.textContent = text;
    // Native modal dialogs live in the browser's top layer, above the body.
    (anchor.closest('dialog, #shiny-modal') || document.body).append(tip);
    const rect = anchor.getBoundingClientRect(), gap = 8;
    const {clientWidth, clientHeight} = document.documentElement;
    const left = rect.left + (rect.width - tip.offsetWidth) / 2;
    const below = rect.bottom + gap;
    const bottom = clientHeight - tip.offsetHeight - gap;
    const top = below <= bottom ? below : rect.top - tip.offsetHeight - gap;
    tip.style.left = Math.max(gap, Math.min(left, clientWidth - tip.offsetWidth - gap)) + 'px';
    tip.style.top = Math.max(gap, Math.min(top, bottom)) + 'px';
    control.setAttribute('aria-describedby', [control.getAttribute('aria-describedby'), tip.id].filter(Boolean).join(' '));
    observer.observe(document.body, {subtree:true, childList:true, attributeFilter:['hidden','open','title']});
  }
  function delay() {
    clearTimeout(timer);
    timer = setTimeout(show, 800);
  }
  function start(target) {
    const next = find(target);
    if (next && active?.anchor === next.anchor) return;
    hide();
    if (next) {
      active = next;
      delay();
    }
  }
  document.addEventListener('pointerover', e => {
    if (e.pointerType !== 'touch' && !e.buttons) start(e.target);
  });
  document.addEventListener('pointermove', e => {
    if (timer && active?.anchor.contains(e.target) && e.pointerType !== 'touch') delay();
  });
  document.addEventListener('pointerout', e => {
    if (active && !active.anchor.contains(e.relatedTarget)) hide();
  });
  document.addEventListener('pointerdown', () => { keyboard = false; hide(); }, true);
  document.addEventListener('keydown', e => {
    keyboard = true;
    if (e.key === 'Escape' && tip.isConnected) {
      e.preventDefault();
      e.stopPropagation();
    }
    hide();
  }, true);
  document.addEventListener('focusin', e => { if (keyboard && e.target.matches(':focus-visible')) start(e.target); });
  // A disabled Void has no Shiny action. Tapping it reveals the same reason
  // that is available on hover or keyboard focus.
  document.addEventListener('click', e => {
    if (e.target.dataset.treatments) {
      active = find(e.target);
      show();
      return;
    }
    const button = e.target.closest('#pick_void[aria-disabled="true"]');
    if (!button) return;
    const reason = document.getElementById('void_blocked');
    reason.hidden = !reason.hidden;
    button.setAttribute('aria-expanded', String(!reason.hidden));
  });
  for (const event of ['focusout','click','input','scroll','visibilitychange'])
    document.addEventListener(event, hide, true);
  window.addEventListener('resize', hide);
  window.addEventListener('blur', hide);
})();
