$(function () {
  const byId = id => document.getElementById(id);
  const page = byId('help_page'), article = byId('help_article');
  const nav = byId('help_contents'), menu = byId('help_menu');
  const links = new Map(Array.from(nav.querySelectorAll('[data-help-go]'), b => [b.dataset.helpGo,b]));
  let opener;

  const expand = value => menu.setAttribute('aria-expanded',String(value));
  function show(key) {
    const link = links.get(key) || links.get('start');
    const chapter = link.closest('.help-chapter');
    const button = chapter.firstElementChild;
    const id = button.dataset.helpGo;
    const topic = link===button ? '' : link.dataset.helpGo;
    if (page.dataset.chapter!==id) {
      article.replaceChildren(byId('help_chapter_'+id).content.cloneNode(true));
      // Keep the hosted app path, without copying query parameters or fragments.
      for (const url of article.querySelectorAll('.help-mcp-url'))
        url.textContent = location.origin + location.pathname.replace(/\/+$/, '') + '/mcp';
      page.dataset.chapter=id;
      byId('help_current').textContent=button.textContent;
      for (const group of nav.querySelectorAll('.help-topics')) group.hidden=group.parentElement!==chapter;
    }
    page.dataset.topic=topic;
    nav.querySelectorAll('[aria-current]').forEach(b=>b.removeAttribute('aria-current'));
    button.setAttribute('aria-current','page');
    if (topic) link.setAttribute('aria-current','location');
    expand(false);
    const heading = topic ? byId('help_topic_'+topic) : article.querySelector('h1');
    heading.focus({preventScroll:true});
    article.scrollTop = topic ? heading.offsetTop-24 : 0;
    if (nav.clientHeight) link.scrollIntoView({block:'nearest'});
  }

  document.addEventListener('click',event=>{
    const button = event.target.closest('.help-open');
    if (!button || page.open) return;
    opener=button;
    const {topic,name}=window.cultrWorkspace();
    // A second native modal leaves the original Shiny or Plans form mounted.
    // Its values and scroll containers never have to be serialized or rebuilt.
    const fromDialog=!!button.closest('.modal,dialog,#ask_panel.with-form');
    page.querySelector('.brand').disabled=fromDialog;
    byId('help_back').textContent=fromDialog?'Back':name;
    page.showModal();
    show(button.dataset.help || topic);
  });
  page.addEventListener('click',event=>{
    const link = event.target.closest('[data-help-go]');
    if (link) show(link.dataset.helpGo);
  });
  menu.addEventListener('click',()=>{
    const opening = menu.getAttribute('aria-expanded')!=='true';
    expand(opening);
    if (opening) (nav.querySelector('[aria-current=location]') || nav.querySelector('[aria-current=page]'))
      .scrollIntoView({block:'nearest'});
  });
  byId('help_back').addEventListener('click',()=>page.close());
  page.querySelector('.brand').addEventListener('click',()=>{
    opener=null;
    page.close();
    document.querySelector('.mast .brand').click();
  });
  // Bootstrap traps focus inside its own modal. Keep focus and Escape on the
  // top dialog so the underlying form or expanded chart stays open.
  page.addEventListener('focusin',event=>event.stopPropagation());
  page.addEventListener('keydown',event=>{
    if (event.key==='Escape') event.stopPropagation();
  });
  page.addEventListener('cancel',event=>{
    if (menu.clientHeight && menu.getAttribute('aria-expanded')==='true') {
      event.preventDefault();
      expand(false);
      menu.focus();
    }
  });
  page.addEventListener('close',()=>{
    if (opener?.isConnected) opener.focus({preventScroll:true});
    opener=null;
  });
});
