$(function () {
  const el = name => document.getElementById('backup_' + name);
  const page = el('page'), dialog = el('dialog'), menu = el('open').closest('details');
  const nav = document.querySelector('.workspace-nav');
  const types = {automatic:'Automatic',manual:'Manual',before_restore:'Before restore',before_reset:'Before reset'};
  const units = ['B','KB','MB','GB','TB'];
  const bytes = n => {
    let i = 0;
    while (n >= 1024 && i < units.length-1) { n /= 1024; i++; }
    return Number(n.toFixed(1)) + ' ' + units[i];
  };
  function node(tag, text, cls) {
    const element = document.createElement(tag);
    element.textContent = text;
    if (cls) element.className = cls;
    return element;
  }
  let previous, scroll, busy=false, previewKey, activeOp, refresh=false;
  function request(op, data={}) {
    Shiny.setInputValue('backup_request',{op,...data},{priority:'event'});
  }
  function message(text, error=false) {
    const box = el('message');
    box.classList.toggle('is-error',error);
    box.textContent = text;
    if (text) box.scrollIntoView({block:'nearest'});
  }
  function loading(value) {
    busy=value;
    page.setAttribute('aria-busy',String(value));
    for (const b of page.querySelectorAll('button, input, select')) b.disabled=value;
  }
  function action(op, data) {
    if (busy) return;
    activeOp=op;
    message(op==='reset' && data.target==='demo'?'Preparing demo data…':'');
    loading(true);
    request(op,data);
  }
  function leave() {
    if (page.hidden) return;
    page.hidden=true;
    document.body.classList.remove('backup-active');
    previous.setAttribute('aria-current','page');
    previous.focus({preventScroll:true});
    window.scrollTo(0,scroll);
    $(document.getElementById('culture_workspace')).trigger('shown');
  }
  el('open').addEventListener('click',()=>{
    menu.open=false;
    if (!page.hidden) return;
    previous=nav.querySelector('[aria-current]');
    scroll=window.scrollY;
    previous.removeAttribute('aria-current');
    document.body.classList.add('backup-active');
    page.hidden=false;
    el('back').textContent='Back to '+(previous.id==='tab_plans'?'Plans':'Cultures');
    el('title').focus();
    window.scrollTo(0,0);
    action('view');
  });
  el('back').addEventListener('click',leave);
  window.cultrLeaveBackup = leave;
  nav.addEventListener('click',event=>{
    if (event.target.closest('button')) leave();
  },true);
  const enabled=()=>{
    el('enabled_text').textContent=el('enabled').checked?'Enabled':'Disabled';
  };
  for (const id of ['enabled','interval','unit','keep']) el(id).addEventListener('input',()=>{
    page.setAttribute('data-unsaved','');
    enabled();
    message('');
  });
  el('save').addEventListener('click',()=>{
    for (const id of ['interval','keep']) {
      if (el(id).validity.valid) continue;
      message(id==='interval'?'Backup interval — Enter a whole number of days or weeks (1 or more).':
        'Keep latest — Enter a whole number of backups (1 or more).',true);
      el(id).focus();
      return;
    }
    action('save',{enabled:el('enabled').checked,interval:el('interval').valueAsNumber,
      unit:el('unit').value,keep:el('keep').valueAsNumber});
  });
  el('now').addEventListener('click',()=>action('create',{note:el('note').value}));
  el('retry').addEventListener('click',()=>action('retry'));
  for (const target of ['demo','empty'])
    el('reset_'+target).addEventListener('click',()=>action('reset',{target}));
  el('upload').addEventListener('change',event=>{
    const file=event.target.files[0];
    if (!file) return;
    const isBackup=/\.sqlite$/i.test(file.name);
    if (!isBackup || file.size>128*1024*1024) {
      event.stopImmediatePropagation();
      event.target.value='';
      message(isBackup?'This file is too large. Choose a backup of 128 MiB or less.':
        'Choose a Cultr backup with the .sqlite extension.',true);
      return;
    }
    message('Checking backup…');
  },true);

  function history(items) {
    el('count').textContent=items.length;
    const container=el('history');
    if (!items.length) {
      container.replaceChildren(node('p','No backups yet. Use Back up now to create one.','backup-empty'));
      return;
    }
    const table=node('table','');
    const header=table.createTHead().insertRow();
    for (const text of ['Created','Type','Note','Size','Actions']) header.append(node('th',text));
    const body=table.createTBody();
    for (const item of items) {
      const row=body.insertRow();
      row.dataset.backupId=item.id;
      row.insertCell().textContent=item.created;
      row.insertCell().append(node('span',types[item.kind],'backup-kind '+item.kind));
      row.insertCell().textContent=item.note||'—';
      row.insertCell().textContent=bytes(item.size);
      const buttons=row.insertCell();
      for (const label of ['Download','Restore','Delete']) {
        const button=node('button',label);
        button.type='button';
        button.addEventListener('click',()=>action(label.toLowerCase(),{id:item.id}));
        buttons.append(button);
      }
    }
    container.replaceChildren(table);
  }
  function render(data) {
    const {items,settings}=data;
    warning(data.error);
    el('last').textContent=data.last||'No backup yet';
    el('next').textContent=settings.enabled?(data.due||'First visit with data'):'Disabled';
    el('size').textContent=bytes(items.reduce((sum,item)=>sum+item.size,0));
    if (!page.hasAttribute('data-unsaved') || activeOp==='save') {
      el('enabled').checked=settings.enabled;
      for (const key of ['interval','unit','keep']) el(key).value=settings[key];
      enabled();
      page.removeAttribute('data-unsaved');
    }
    history(items);
  }
  function offer(data) {
    previewKey=data.key;
    const compare=el('comparison');
    let description=data.title;
    if (data.reset) {
      const final=data.kind==='reset_final';
      el('action').textContent=final?data.title+'? (2 of 2)':'Review reset (1 of 2)';
      const target=data.reset==='demo'?'fictional demo data dated relative to '+data.demo_day:'an empty database';
      description='Everyone will see '+target+'. This replaces all cultures, history, frozen stock, samples, plans and reference data.';
      el('notice').textContent='Cultr will save and verify a “Before reset” backup. Existing backups and backup settings stay in place. All tabs must reload. Unsaved input and pending previews will be lost.';
      el('confirm').textContent=final?data.title:'Confirm choice';
    } else if (data.kind==='restore') {
      el('action').textContent='Review restore';
      el('notice').textContent='This will replace the current database. Cultr will save a Before restore backup first. All tabs must reload and unsaved input will be lost.';
      el('confirm').textContent='Restore database';
    } else {
      el('action').textContent='Delete backup?';
      el('notice').textContent='This permanently deletes the selected backup. Your current records will stay unchanged.';
      el('confirm').textContent='Delete backup';
    }
    compare.replaceChildren(node('p',description));
    if (data.kind==='restore' || data.kind==='reset') {
      const table=node('table','');
      const header=table.createTHead().insertRow();
      for (const label of ['','Current',data.reset?'After reset':'Restore target']) header.append(node('th',label));
      const body=table.createTBody();
      const labels={active:'Active cultures',groups:'Total groups',records:'Records',vials:'Frozen vials',latest:'Latest record'};
      for (const [key,label] of Object.entries(labels)) {
        const row=body.insertRow();
        if (data.current[key]!==data.target[key]) row.className='backup-change';
        row.append(node('th',label));
        for (const side of [data.current,data.target]) row.insertCell().textContent=side[key]??'Unknown';
      }
      compare.append(table);
    }
    dialog.showModal();
    el('cancel').focus();
  }
  dialog.addEventListener('cancel',()=>request('cancel'));
  el('cancel').addEventListener('click',()=>{
    dialog.close();
    request('cancel');
  });
  el('confirm').addEventListener('click',()=>{
    dialog.close();
    action('confirm',{key:previewKey});
    message('Working…');
  });
  el('reload').addEventListener('cancel',event=>event.preventDefault());
  el('reload_now').addEventListener('click',()=>window.location.reload());
  Shiny.addCustomMessageHandler('cultr-restored',state=>{
    if (state.reload) {
      window.location.reload();
      return;
    }
    document.querySelectorAll('dialog[open]').forEach(d=>d.close());
    if (state.reset) el('reload_title').textContent=state.reset==='demo'?'Demo data loaded':'Database reset to empty';
    el('reload').showModal();
    el('reload_now').focus();
  });
  function warning(error) {
    el('warning').hidden=!error;
    el('problem').hidden=!error;
    el('reason').textContent=error||'';
  }
  Shiny.addCustomMessageHandler('cultr-backup-state',state=>{
    warning(state.error);
    if (state.refresh && !page.hidden) {
      if (busy) refresh=true;
      else request('view');
    }
  });
  const parts=[];
  Shiny.addCustomMessageHandler('cultr-backup-part',encoded=>{
    const raw=atob(encoded);
    const bytes=new Uint8Array(raw.length);
    for (let i=0;i<raw.length;i++) bytes[i]=raw.charCodeAt(i);
    parts.push(bytes);
  });
  async function saveBackup({url,name,size}) {
    let file;
    if (url) {
      // The signal covers both the initial response and reading its body.
      const response=await fetch(url,{mode:'same-origin',cache:'no-store',redirect:'error',
        signal:AbortSignal.timeout(15000)});
      if (!response.ok) throw new Error('Backup unavailable');
      file=await response.blob();
    } else {
      file=new Blob(parts,{type:'application/octet-stream'});
    }
    // Never offer a proxy error page or a partial response as a backup.
    if (file.size!==size || await file.slice(0,16).text()!=='SQLite format 3\0')
      throw new Error('Invalid backup');
    const a=document.createElement('a');
    a.href=URL.createObjectURL(file);
    a.download=name;
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(()=>URL.revokeObjectURL(a.href),60000);
  }
  function finish(reply) {
    parts.length=0;
    loading(false);
    if (reply.view) render(reply.view);
    if (reply.error) message(reply.error,true);
    else if (reply.message) {
      if (activeOp==='create') el('note').value='';
      message(reply.message);
    } else if (reply.offer && page.hidden) {
      request('cancel');
    } else if (reply.offer) {
      message('');
      offer(reply.offer);
    }
    activeOp=null;
    if (refresh) { refresh=false; request('view'); }
  }
  Shiny.addCustomMessageHandler('cultr-backup',reply=>{
    const file=reply.download;
    if (!file) return finish(reply);
    // Shiny awaits handlers in order. Keep only the backup controls busy
    // while HTTP runs, including through a retry on the Shiny session.
    saveBackup(file).then(()=>finish(reply),()=>{
      if (file.url) request('download',{id:file.id,via_session:true});
      else finish({error:'Could not download a complete SQLite file. Try again or choose another backup.'});
    });
  });
});
