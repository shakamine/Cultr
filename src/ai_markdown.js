// Use Marked only to tokenize. Build the same restricted DOM for new and saved
// replies, without interpreting model text as HTML or using any supplied URLs.
function cultrAnswer(text) {
  const answer = document.createElement('div');
  answer.className = 'ask-answer';
  const tags = {paragraph:'p', blockquote:'blockquote', strong:'strong', em:'em', del:'del', list_item:'li'};

  function add(parent,tag) {
    const element = document.createElement(tag);
    parent.append(element);
    return element;
  }
  function table(parent,token) {
    const frame = add(parent,'div');
    frame.className = 'ask-table';
    frame.tabIndex = 0;
    frame.setAttribute('role','region');
    frame.setAttribute('aria-label','Response table');
    const grid = add(frame,'table');
    function row(section,cells) {
      const tr = add(section,'tr');
      for (const cell of cells) {
        const el = add(tr,cell.header ? 'th' : 'td');
        if (cell.header) el.scope = 'col';
        if (cell.align) el.style.textAlign = cell.align;
        render(el,cell.tokens);
      }
    }
    row(add(grid,'thead'),token.header);
    const body = add(grid,'tbody');
    for (const cells of token.rows) row(body,cells);
  }
  function render(parent,tokens) {
    for (const token of tokens) {
      const type = token.type;
      if (type==='space') continue;
      if (tags[type]) render(add(parent,tags[type]),token.tokens);
      else if (type==='heading') render(add(parent,'h'+token.depth),token.tokens);
      else if (type==='list') {
        const list = add(parent,token.ordered ? 'ol' : 'ul');
        if (token.ordered) list.start = token.start;
        render(list,token.items);
      } else if (type==='table') table(parent,token);
      else if (type==='code') add(add(parent,'pre'),'code').textContent = token.text;
      else if (type==='codespan') add(parent,'code').textContent = token.text;
      else if (type==='br' || type==='hr') add(parent,type);
      else if (token.tokens) render(parent,token.tokens);
      else parent.append(token.text ?? token.raw);
    }
  }
  try {
    render(answer,window.marked.lexer(text,{gfm:true,breaks:true}));
  } catch {
    // The original reply is still readable if the local parser fails to load.
    answer.textContent = text;
    answer.classList.add('ask-plain');
  }
  return answer;
}
