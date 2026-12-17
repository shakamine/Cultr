// Calendar dates are lab-local days. Use UTC arithmetic so the browser's
// offset and daylight-saving transitions never change the selected day.
(() => {
  const asDate = iso => new Date(iso + 'T00:00:00Z');
  const dayNumber = day => asDate(day).getTime() / 86400000;
  const isoDay = d => d.toISOString().slice(0,10);
  const format = options => new Intl.DateTimeFormat('en-US',{timeZone:'UTC',...options});
  const monthName = format({month:'long',year:'numeric'});
  const dayNames = ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'];
  const weekday = day => dayNames[asDate(day).getUTCDay()];
  const dayText = day => day ? day+' '+weekday(day) : 'Unscheduled';
  function add(day, days) {
    const value = asDate(day);
    value.setUTCDate(value.getUTCDate()+days);
    return isoDay(value);
  }
  const weekStart = day => add(day,-asDate(day).getUTCDay());
  window.cultrDates = {asDate,dayNumber,weekday,dayText,add,weekStart};
  function node(tag,cls,text='') {
    const el = document.createElement(tag);
    el.className = cls;
    el.textContent = text;
    return el;
  }
  function button(cls,text,label,click) {
    const el = node('button',cls,text);
    el.type = 'button';
    el.setAttribute('aria-label',label);
    el.addEventListener('click',click);
    return el;
  }

  window.cultrPlanDates = ({day,clear,updateDay,today,initialDays=[],onChange}) => {
    // The existing Date input is the primary date. Editing it replaces only
    // that date. Removing it promotes another date without clearing the time.
    let extra = new Set(initialDays.filter(iso=>iso && iso.length===10));
    const primary = () => day.value.length===10 ? day.value : '';
    const days = () => [...new Set([primary(),...extra].filter(Boolean))].sort();
    const root = node('div','pe-dates');
    const toggle = button('pe-dates-toggle','','Add dates',()=>{
      calendar.hidden = !calendar.hidden;
      if (!calendar.hidden) showMonth(primary() || today);
      render();
    });
    const count = node('span','pe-hint');
    count.setAttribute('role','status');
    const chips = node('div','pe-date-chips');
    const calendar = node('div','pe-month');
    calendar.hidden = true;
    const title = node('strong','');
    title.setAttribute('aria-live','polite');
    const prev = button('pe-month-prev','‹','Previous month',()=>moveMonth(-1));
    const next = button('pe-month-next','›','Next month',()=>moveMonth(1));
    const bar = node('div','pe-month-bar');
    bar.append(prev,title,next);
    const grid = node('div','pe-month-grid');
    calendar.append(bar,grid);
    root.append(count,calendar,chips);
    let month;

    function moveMonth(offset) {
      const d = asDate(month);
      d.setUTCMonth(d.getUTCMonth()+offset);
      showMonth(isoDay(d));
      render();
    }
    function showMonth(focus) {
      month = focus.slice(0,7)+'-01';
      const d = asDate(month);
      prev.disabled = month==='0001-01-01';
      next.disabled = month==='9999-12-01';
      title.textContent = monthName.format(d);
      grid.replaceChildren(...dayNames.map(s=>node('span','',s.slice(0,2))));
      const first = d.getUTCDay();
      const m = d.getUTCMonth();
      while (d.getUTCMonth()===m) {
        const iso = isoDay(d);
        const b = button('',d.getUTCDate(),dayText(iso),()=>select(iso));
        b.dataset.peDate = iso;
        b.tabIndex = iso===focus ? 0 : -1;
        if (d.getUTCDate()===1) b.style.gridColumnStart = first+1;
        if (iso===today) b.setAttribute('aria-current','date');
        grid.append(b);
        d.setUTCDate(d.getUTCDate()+1);
      }
    }
    grid.addEventListener('keydown',e=>{
      const shift = {ArrowLeft:-1,ArrowRight:1,ArrowUp:-7,ArrowDown:7}[e.key];
      if (!shift) return;
      e.preventDefault();
      const d = asDate(e.target.dataset.peDate);
      d.setUTCDate(d.getUTCDate()+shift);
      if (d.getUTCFullYear()<1 || d.getUTCFullYear()>9999) return;
      const iso = isoDay(d);
      if (!iso.startsWith(month.slice(0,7))) {
        showMonth(iso);
        render();
      }
      grid.querySelector('[data-pe-date="'+iso+'"]').focus();
    });
    grid.addEventListener('focusin',e=>{
      grid.querySelector('button[tabindex="0"]').tabIndex = -1;
      e.target.tabIndex = 0;
    });

    function render() {
      const selected = days();
      const many = selected.length>1;
      root.hidden=calendar.hidden && !many;
      toggle.textContent = calendar.hidden ? (many?'Edit dates':'+ Add dates') : 'Done';
      toggle.setAttribute('aria-label',calendar.hidden ? (many?'Edit dates':'Add dates') : 'Done choosing dates');
      toggle.setAttribute('aria-expanded',String(!calendar.hidden));
      count.textContent = many ? selected.length+' separate items' :
        calendar.hidden ? '' : 'Select dates to create one item per day.';
      chips.hidden = !many && calendar.hidden;
      chips.replaceChildren();
      if (!chips.hidden) for (const iso of selected) {
        const label = dayText(iso);
        const chip = button('',label+'  ×','Remove '+label,()=>{
          select(iso);
          toggle.focus({preventScroll:true});
        });
        chip.dataset.peRemove = iso;
        chips.append(chip);
      }
      if (!calendar.hidden) for (const b of grid.querySelectorAll('button'))
        b.setAttribute('aria-pressed',String(selected.includes(b.dataset.peDate)));
      clear.setAttribute('aria-label',many?'Clear all dates':'Clear date');
    }
    function sync(notify=true) {
      if (!primary() && extra.size) day.value = days()[0];
      extra.delete(day.value);
      updateDay();
      render();
      if (notify) onChange();
    }
    function select(iso) {
      if (day.value===iso) day.value = '';
      else if (!extra.delete(iso)) extra.add(iso);
      sync();
    }
    function shift(offset) {
      day.value = add(day.value,offset);
      extra = new Set(Array.from(extra,iso=>add(iso,offset)));
      if (!calendar.hidden) showMonth(day.value);
      sync(false); // The editor refreshes the whole draft once all rows have moved.
    }
    day.addEventListener('input',()=>{
      if (day.validity.badInput || day.validity.rangeOverflow) return updateDay();
      if (!calendar.hidden && day.value) showMonth(day.value);
      sync();
    });
    clear.addEventListener('click',()=>{
      extra.clear();
      day.value = '';
      sync();
      day.focus();
    });
    sync(false);
    return {root,days,toggle,shift};
  };
})();
