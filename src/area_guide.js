// Two fixed illustrations, built once on the first nonzero reading. Moving
// the slider reveals more of the same pattern without re-randomizing it.
const bindAreaGuide = (() => {
  const size = 256;
  let patterns;

  function makePatterns() {
    // Jitter the centers in a staggered grid. Include a margin so the
    // circular crop also shows parts of cells centered outside the field.
    let seed = 27314;
    const random = () => (seed = seed * 16807 % 2147483647) / 2147483647;
    const width = 11, margin = 4, stride = width + 2*margin;
    const centers = [];
    function cluster(u,v) {
      return .83*Math.sin(13*u-4.6*v+.8*Math.sin(9*v)) + .72*Math.cos(5*u+14.8*v)
        + .47*Math.cos(18*u+12*v+1.4) + .39*Math.sin(-3*u+24.6*v+2);
    }
    for (let row=-margin; row<width+margin; row++) {
      for (let col=-margin; col<width+margin; col++) {
        const x = col + (row%2===0 ? .24 : .74) + .72*(random()-.5);
        const y = row + .5 + .72*(random()-.5);
        const angle = random()*Math.PI;
        centers.push({x,y,sin:Math.sin(angle),cos:Math.cos(angle),stretch:1+.28*random(),
          delay:random()-.5, shade:random()-.5, bias:cluster(x/width,y/width),
          dx:(random()-.5)*.085, dy:(random()-.5)*.085});
      }
    }
    const pixels = [], colors = new ImageData(size,size);
    const dispersed = new Float32Array(size*size), clustered = new Float32Array(size*size);
    for (let i=0; i<size*size; i++) {
      const u = (i%size+.5)/size, v = (Math.floor(i/size)+.5)/size;
      if ((u-.5)**2 + (v-.5)**2 > .25) continue;
      pixels.push(i);
      // Slightly bend the coordinates to soften the oval outlines.
      const a = width*u, b = width*v;
      const x = a + .23*Math.cos(.85*b+.55*a) + .053*Math.sin(4.2*b-1.3*a) + .026*Math.sin(6.4*a+3.7*b);
      const y = b + .26*Math.sin(1.21*a-.56*b) + .073*Math.cos(3*a+2.73*b) + .024*Math.sin(6*b-4*a);
      const mid = (margin+Math.floor(y))*stride + margin+Math.floor(x);
      let best = Infinity, second = Infinity, cell, major, minor;
      for (let row=mid-2*stride; row<=mid+2*stride; row+=stride) {
        for (let j=row-2; j<=row+2; j++) {
          const c = centers[j], dx = x-c.x, dy = y-c.y;
          const along = (c.cos*dx+c.sin*dy)/c.stretch;
          const across = (c.cos*dy-c.sin*dx)*c.stretch;
          const distance = along*along + across*across;
          if (distance < best) {
            second = best;
            best = distance;
            cell = c;
            major = along;
            minor = across;
          } else if (distance < second) second = distance;
        }
      }
      // Rank by distance to a center. In the second view a broad spatial
      // bias makes neighboring cells appear together, with identical area.
      const radius = Math.sqrt(best), edge = Math.sqrt(second)-radius;
      const interior = Math.min(1,edge/.28), bias = cluster(u,v);
      dispersed[i] = radius + .055*(1-interior) + cell.delay*.49*(.36+.64*interior);
      clustered[i] = dispersed[i] + .85*(bias+(cell.bias-bias)*.6*interior);

      // Internal detail changes the tint only, never the occupied area.
      const core = ((major-cell.dx)/.148)**2 + ((minor-cell.dy)/.111)**2;
      const nucleus = Math.max(0,Math.min(1,(1.06-core)*3.8));
      const tone = .28*cell.shade + .07*Math.cos(major*4+minor*3) - .06*minor
        - .63*nucleus + .51*Math.max(0,1-edge/.10);
      const darker = tone<0;
      colors.data[4*i] = 54 + tone*(darker ? 37 : 78);
      colors.data[4*i+1] = 150 + tone*(darker ? 67 : 56);
      colors.data[4*i+2] = 125 + tone*(darker ? 58 : 49);
      colors.data[4*i+3] = 255;
    }
    const orders = [dispersed,clustered].map(rank => Uint32Array.from(pixels).sort((a,b)=>rank[a]-rank[b]));
    return {orders, colors:new Uint32Array(colors.data.buffer)};
  }

  function draw(canvas,index,pct) {
    const context = canvas.getContext('2d');
    if (!context) return;
    if (!pct) return context.clearRect(0,0,size,size);
    patterns ??= makePatterns();
    const order = patterns.orders[index], count = Math.round(pct*order.length/100);
    const image = context.createImageData(size,size);
    const rgba = new Uint32Array(image.data.buffer);
    for (let i=0; i<count; i++) rgba[order[i]] = patterns.colors[order[i]];
    context.putImageData(image,0,0);
  }

  return function (form,number) {
    const toggle = form.querySelector('.area-guide-toggle');
    const guide = form.querySelector('.area-guide');
    const views = guide.querySelectorAll('canvas');
    for (const canvas of views) canvas.width = canvas.height = size;
    let expanded = document.getElementById('area_guide_default').checked;
    let drawn;
    function refresh() {
      toggle.setAttribute('aria-expanded',String(expanded && !number.disabled));
      guide.hidden = !expanded || number.disabled;
      if (guide.hidden) return;
      // The range thumb is rounded and sits at 50 even when nothing was entered.
      const pct = number.validity.valid && number.value!=='' ? number.valueAsNumber : null;
      if (pct===drawn) return;
      drawn = pct;
      guide.classList.toggle('area-unset',pct===null);
      views.forEach((canvas,index) => {
        const caption = canvas.closest('figure').querySelector('figcaption').textContent;
        canvas.setAttribute('aria-label',caption+' · '+(pct===null ? 'Not entered' : pct+'%'));
        draw(canvas,index,pct);
      });
    }
    toggle.onclick = () => {
      expanded = !expanded;
      refresh();
    };
    return refresh;
  };
})();
