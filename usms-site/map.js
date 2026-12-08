// ---------- Carte de San Andreas : GPS, itinéraires et points de passage ----------
// Fond : carte satellite en tuiles ; routes et lieux calés sur les coordonnées de jeu (1 unité ≈ 1 m).
const GEO = (() => {
  // [x, y, nom] — y vers le nord
  const NODES = NET.nodes, EDGES = NET.edges;
  const SPEED = { fwy: 33, hwy: 25, st: 15 }; // m/s
  const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
  const plen = p => p.slice(1).reduce((s, q, i) => s + dist(p[i], q), 0);

  const E = EDGES.map(([a, b, cls, name, mid = []], i) => {
    const pts = [NODES[a].slice(0, 2), ...mid, NODES[b].slice(0, 2)];
    return { i, a, b, cls, name, pts, len: plen(pts) };
  });
  const ADJ = {};
  Object.keys(NODES).forEach(k => ADJ[k] = []);
  E.forEach(e => {
    ADJ[e.a].push({ to: e.b, pts: e.pts, name: e.name, cls: e.cls, len: e.len });
    ADJ[e.b].push({ to: e.a, pts: e.pts.slice().reverse(), name: e.name, cls: e.cls, len: e.len });
  });

  // point de la route le plus proche (le GPS « colle » à la route)
  function snap(x, y) {
    let best = null;
    for (const e of E) {
      let acc = 0;
      for (let j = 0; j < e.pts.length - 1; j++) {
        const [x1, y1] = e.pts[j], [x2, y2] = e.pts[j + 1], dx = x2 - x1, dy = y2 - y1, l2 = dx * dx + dy * dy || 1;
        const t = Math.max(0, Math.min(1, ((x - x1) * dx + (y - y1) * dy) / l2)), px = x1 + t * dx, py = y1 + t * dy, d = Math.hypot(x - px, y - py), sl = Math.sqrt(l2);
        if (!best || d < best.d) best = { d, e, x: px, y: py, s: acc + t * sl };
        acc += sl;
      }
    }
    for (const k of [best.e.a, best.e.b]) if (Math.hypot(best.x - NODES[k][0], best.y - NODES[k][1]) < 70) return { node: k, x: NODES[k][0], y: NODES[k][1], d: best.d };
    return { e: best.e, s: best.s, x: best.x, y: best.y, d: best.d };
  }
  function slice(e, s0, s1) {
    const cum = [0]; e.pts.slice(1).forEach((q, i) => cum.push(cum[i] + dist(e.pts[i], q)));
    const at = s => { for (let j = 0; j < e.pts.length - 1; j++) if (s <= cum[j + 1] || j === e.pts.length - 2) { const t = (s - cum[j]) / ((cum[j + 1] - cum[j]) || 1); return [e.pts[j][0] + t * (e.pts[j + 1][0] - e.pts[j][0]), e.pts[j][1] + t * (e.pts[j + 1][1] - e.pts[j][1])]; } };
    const rev = s0 > s1, [lo, hi] = rev ? [s1, s0] : [s0, s1], out = [at(lo)];
    e.pts.forEach((p, j) => { if (cum[j] > lo + .01 && cum[j] < hi - .01) out.push(p); });
    out.push(at(hi));
    return rev ? out.reverse() : out;
  }
  function overlay(snaps) {
    const adj = {}; Object.keys(ADJ).forEach(k => adj[k] = ADJ[k].slice());
    const byEdge = {};
    snaps.forEach((p, i) => { if (p.e) { p.id = '~' + i; (byEdge[p.e.i] = byEdge[p.e.i] || []).push(p); adj[p.id] = []; } else p.id = p.node; });
    Object.values(byEdge).forEach(list => {
      const e = list[0].e; list.sort((p, q) => p.s - q.s);
      const chain = [{ id: e.a, s: 0 }, ...list.map(p => ({ id: p.id, s: p.s })), { id: e.b, s: e.len }];
      for (let i = 0; i < chain.length - 1; i++) {
        const A = chain[i], B = chain[i + 1], pts = slice(e, A.s, B.s), len = plen(pts);
        adj[A.id].push({ to: B.id, pts, name: e.name, cls: e.cls, len });
        adj[B.id].push({ to: A.id, pts: pts.slice().reverse(), name: e.name, cls: e.cls, len });
      }
    });
    return adj;
  }
  function dijkstra(adj, src, dst) {
    if (src === dst) return [];
    const D = { [src]: 0 }, prev = {}, todo = new Set(Object.keys(adj));
    while (todo.size) {
      let u = null; for (const k of todo) if (D[k] !== undefined && (u === null || D[k] < D[u])) u = k;
      if (u === null) return null; if (u === dst) break; todo.delete(u);
      for (const ed of adj[u]) { const c = D[u] + ed.len / SPEED[ed.cls]; if (D[ed.to] === undefined || c < D[ed.to]) { D[ed.to] = c; prev[ed.to] = { from: u, ed }; } }
    }
    if (D[dst] === undefined) return null;
    const out = []; for (let k = dst; k !== src; k = prev[k].from) out.unshift(prev[k].ed);
    return out;
  }
  // stops = [{x,y}] → { pieces:[], legs:[{pieces,len,sec}], len, sec, snaps }
  function route(stops) {
    const snaps = stops.map(s => snap(s.x, s.y)), adj = overlay(snaps), legs = [];
    for (let i = 0; i < snaps.length - 1; i++) {
      const pc = dijkstra(adj, snaps[i].id, snaps[i + 1].id);
      if (!pc) return { error: true, snaps };
      legs.push({ pieces: pc, len: pc.reduce((s, p) => s + p.len, 0), sec: pc.reduce((s, p) => s + p.len / SPEED[p.cls], 0) });
    }
    return { legs, snaps, len: legs.reduce((s, l) => s + l.len, 0), sec: legs.reduce((s, l) => s + l.sec, 0) };
  }
  // consignes façon GPS
  function steps(r, labels) {
    const out = [], dirOf = (pts, end) => { const a = end ? pts[pts.length - 2] : pts[0], b = end ? pts[pts.length - 1] : pts[1]; return [b[0] - a[0], b[1] - a[1]]; };
    let last = null;
    r.legs.forEach((leg, li) => {
      leg.pieces.forEach(p => {
        if (last && last.name === p.name) { last.len += p.len; last.end = p.pts; return; }
        const s = { name: p.name, cls: p.cls, len: p.len, start: p.pts, end: p.pts, turn: li ? 'Repartez sur' : 'Départ sur' };
        if (last) {
          const a = dirOf(last.end, true), b = dirOf(p.pts, false), ang = Math.atan2(a[0] * b[1] - a[1] * b[0], a[0] * b[0] + a[1] * b[1]) * 180 / Math.PI, m = Math.abs(ang), side = ang > 0 ? 'gauche' : 'droite';
          s.turn = m < 22 ? 'Continuez sur' : m < 60 ? `Tournez légèrement à ${side} sur` : m < 130 ? `Tournez à ${side} sur` : `Virage serré à ${side} sur`;
          s.icon = m < 22 ? 'arrow-up' : m < 130 ? (ang > 0 ? 'arrow-left' : 'arrow-right') : (ang > 0 ? 'corner-up-left' : 'corner-up-right');
        } else s.icon = 'navigation';
        out.push(s); last = s;
      });
      out.push({ stop: true, label: labels[li + 1], last: li === r.legs.length - 1 });
      last = null;
    });
    return out;
  }
  return { NODES, E, snap, route, steps, SPEED };
})();

// catégories de lieux : forme + couleur
const CAT = {
  law: { n: 'Police et shérifs', c: '#1D2C47' }, prison: { n: 'Prison et justice', c: '#B0413A' }, med: { n: 'Hôpitaux', c: '#2F7A4D' },
  air: { n: 'Aéroports', c: '#4A6A8A' }, spot: { n: 'Lieux', c: '#B8932A' },
};

function viewMap(params) {
  const KEY = 'usms-carte', KEYR = 'usms-carte-routes', SPEED_LBL = 'Vitesse de patrouille normale';
  const read = (k, d) => { try { return JSON.parse(localStorage.getItem(k) || 'null') || d; } catch { return d; } };
  let plan = { start: null, via: [], end: null };
  if (params && params.get('r')) { try { plan = JSON.parse(decodeURIComponent(escape(atob(params.get('r').replace(/-/g, '+').replace(/_/g, '/'))))); } catch { toast('Lien d’itinéraire illisible', 1); } }
  else plan = read(KEY, plan);
  let saved = read(KEYR, []), res = null, steps = [], sim = null, pop = null;
  const hidden = new Set(read('usms-carte-hide', []));

  app.innerHTML = shell(`<div class="mapview">
    <div class="mapcol"><div class="mapbox" id="mapbox">
      <svg id="map" tabindex="0" role="application" aria-label="Carte de San Andreas. Flèches pour déplacer, plus et moins pour zoomer."><g id="world"></g><g id="ov"></g></svg>
      <div class="mapctl" role="group" aria-label="Zoom"><button class="icon-btn" id="zin" title="Zoom avant" aria-label="Zoom avant">${ic('plus')}</button><button class="icon-btn" id="zout" title="Zoom arrière" aria-label="Zoom arrière">${ic('minus')}</button><button class="icon-btn" id="zfit" title="Vue d’ensemble" aria-label="Vue d’ensemble">${ic('focus-2')}</button></div>
      <div class="maphint" id="hint">${ic('click')}Cliquez sur la carte ou sur un lieu pour fixer un départ, des étapes et une arrivée.</div>
      <div class="mappop" id="pop" hidden></div>
      <div class="mapnow" id="now" hidden></div>
    </div>
    <div class="maplegend" id="legend">${Object.entries(CAT).map(([k, c]) => `<label class="lg"><input type="checkbox" data-c="${k}" ${hidden.has(k) ? '' : 'checked'}><i style="background:${c.c}"></i>${c.n}</label>`).join('')}<span class="lg route"><i></i>Itinéraire</span><span class="lg credit">Fond : carte satellite de GTA V, projet ZeroDream 3DMap (GPL-3.0)</span></div></div>
    <aside class="mapside">
      <section class="panel"><div class="panel-head"><h2>${ic('route')}Itinéraire</h2><div class="row-btns"><button class="btn sm ghost" id="swap" title="Inverser départ et arrivée">${ic('arrows-exchange')}Inverser</button><button class="btn sm ghost" id="clear">${ic('trash')}Effacer</button></div></div>
        <ol class="stops" id="stops"></ol>
        <div class="addplace"><label>Ajouter un lieu connu<select id="poisel"><option value="">Choisir un lieu…</option>${Object.entries(CAT).map(([k, c]) => `<optgroup label="${c.n}">${POIS.filter(p => p.c === k).map(p => `<option value="${p.id}">${esc(p.n)}</option>`).join('')}</optgroup>`).join('')}</select></label>
          <div class="row-btns"><button class="btn sm" data-add="start">Départ</button><button class="btn sm" data-add="via">Étape</button><button class="btn sm" data-add="end">Arrivée</button></div></div>
      </section>
      <section class="panel" id="sumbox"></section>
      <section class="panel"><div class="panel-head"><h2>${ic('bookmarks')}Itinéraires enregistrés</h2></div><div id="saved"></div></section>
    </aside></div>`, 'map');
  bindShell();
  const svg = $('#map'), world = $('#world'), ov = $('#ov'), box = $('#mapbox');
  const NS = 'http://www.w3.org/2000/svg', el = (t, a = {}, p) => { const n = document.createElementNS(NS, t); for (const k in a) n.setAttribute(k, a[k]); if (p) p.appendChild(n); return n; };
  const P = pts => pts.map((p, i) => (i ? 'L' : 'M') + p[0] + ' ' + -p[1]).join(' ');

  // ----- vue : svg x = tx + k·x ; svg y = ty − k·y
  const V = { k: .06, tx: 0, ty: 0 }, KMIN = .035, KMAX = 1.6, KFIT = () => Math.min(box.clientWidth / 8000, box.clientHeight / 11400);
  const fit = () => { const w = box.clientWidth, h = box.clientHeight; V.k = KFIT(); V.tx = w / 2 - V.k * 529; V.ty = h / 2 + V.k * 2025; KMIN_ = V.k * .8; apply(); };
  let KMIN_ = KMIN;
  function apply() {
    V.k = Math.max(KMIN_, Math.min(KMAX, V.k));
    world.setAttribute('transform', `translate(${V.tx} ${V.ty}) scale(${V.k})`);
    svg.style.setProperty('--kz', Math.pow(V.k / KFIT(), .42).toFixed(3));
    placeAll(); updateTiles();
  }
  const toWorld = (px, py) => [(px - V.tx) / V.k, (V.ty - py) / V.k];
  const toScreen = (x, y) => [V.tx + V.k * x, V.ty - V.k * y];
  const zoomAt = (px, py, f) => { const [wx, wy] = toWorld(px, py), k0 = V.k; V.k = Math.max(KMIN_, Math.min(KMAX, V.k * f)); if (V.k === k0) return; V.tx = px - V.k * wx; V.ty = py + V.k * wy; apply(); };

  // ----- fond de carte
  el('rect', { x: -9000, y: -12000, width: 18000, height: 24000, class: 'm-sea' }, world);
  // tuiles satellite (pyramide 4 niveaux, tuiles de 512 px)
  const TL = { X0: -5713, Y0: 8406, W: 12493 }, LV = [1024, 2048, 4096, 8192], HAVE = new Set(TILES), tileG = el('g', { class: 'm-tiles' }, world), tiles = new Map();
  function updateTiles() {
    const w = box.clientWidth, h = box.clientHeight, [wx0, wy1] = toWorld(0, h), [wx1, wy0] = toWorld(w, 0), want = new Set();
    let z = 0; while (z < 3 && V.k * TL.W / LV[z] > 1.4) z++;
    for (const zz of z ? [0, z] : [0]) {
      const n = LV[zz] / 512, u = TL.W / n, x0 = Math.max(0, Math.floor((wx0 - TL.X0) / u)), x1 = Math.min(n - 1, Math.floor((wx1 - TL.X0) / u)), y0 = Math.max(0, Math.floor((TL.Y0 - wy0) / u)), y1 = Math.min(n - 1, Math.floor((TL.Y0 - wy1) / u));
      for (let ty = y0; ty <= y1; ty++) for (let tx = x0; tx <= x1; tx++) {
        const key = `${zz}/${tx}_${ty}`; want.add(key);
        if (!tiles.has(key) && HAVE.has(key)) tiles.set(key, el('image', { href: `tiles/${key}.jpg`, x: TL.X0 + tx * u, y: ty * u - TL.Y0, width: u + 1.5, height: u + 1.5, preserveAspectRatio: 'none', alt: '' }, tileG));
      }
    }
    tiles.forEach((im, key) => { if (!want.has(key)) { im.remove(); tiles.delete(key); } });
  }
  const routeG = el('g', { class: 'm-route' }, world);

  // ----- éléments à taille d'écran fixe (libellés, marqueurs)
  const items = [];
  function item(x, y, minK, node, cls) { const g = el('g', { class: cls || '' }, ov); g.appendChild(node); const it = { x, y, minK, g }; items.push(it); return it; }
  function placeAll() {
    for (const it of items) { const [sx, sy] = toScreen(it.x, it.y); it.g.setAttribute('transform', `translate(${sx.toFixed(1)} ${sy.toFixed(1)})`); it.g.style.display = V.k >= it.minK && !it.hide ? '' : 'none'; }
    if (pop) placePop();
  }
  AREAS.forEach(([n, x, y, t, kind]) => { const tx = el('text', { class: 'm-area ' + (kind || '') }); tx.textContent = n; item(x, y, t === 1 ? 0 : t === 2 ? 0.1 : 0.22, tx); });
  const GLYPH = {
    law: 'M0-6 L1.7-2 L6-1.8 L2.7 1 L3.7 5.4 L0 3 L-3.7 5.4 L-2.7 1 L-6-1.8 L-1.7-2Z',
    prison: 'M-5-5H5V5H-5Z M-2.5-5V5 M0-5V5 M2.5-5V5',
    med: 'M-1.8-5.5H1.8V-1.8H5.5V1.8H1.8V5.5H-1.8V1.8H-5.5V-1.8H-1.8Z',
    air: 'M0-6.5L1.2-2 6 1 6 2.4 1.2 1 .8 4.6 2.6 5.6 2.6 6.6 0 6-2.6 6.6-2.6 5.6-.8 4.6-1.2 1-6 2.4-6 1-1.2-2Z',
    spot: 'M0-5.5L5.5 0 0 5.5-5.5 0Z',
  };
  const poiNodes = {};
  POIS.forEach(p => {
    const g = el('g', { class: 'poi', tabindex: 0, role: 'button', 'aria-label': p.n }), c = CAT[p.c];
    el('circle', { r: 11, fill: '#fff', stroke: c.c, 'stroke-width': 2 }, g); el('path', { d: GLYPH[p.c], fill: p.c === 'prison' ? 'none' : c.c, stroke: p.c === 'prison' ? c.c : 'none', 'stroke-width': 1.3, transform: 'scale(1.05)' }, g);
    const tx = el('text', { class: 'poi-l', y: 25 }, g); tx.textContent = p.n; poiNodes[p.id] = item(p.x, p.y, p.t === 1 ? 0 : p.t === 2 ? 0.085 : 0.18, g);
    g.addEventListener('click', e => { e.stopPropagation(); openPop(p.x, p.y, p.n, p); });
    g.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); openPop(p.x, p.y, p.n, p); } });
    g.addEventListener('pointerdown', e => e.stopPropagation());
    const hide = hidden.has(p.c); const it = items[items.length - 1]; it.hide = hide; it.cat = p.c;
  });

  // ----- libellé d'un point : lieu proche, sinon secteur
  function nameAt(x, y) {
    let b = null; for (const p of POIS) { const d = Math.hypot(p.x - x, p.y - y); if (d < 260 && (!b || d < b.d)) b = { d, n: p.n }; } if (b) return b.n;
    let a = null; for (const n of Object.values(GEO.NODES)) { const d = Math.hypot(n[0] - x, n[1] - y); if (!a || d < a.d) a = { d, n: n[2] }; }
    return 'Près de ' + a.n;
  }

  // ----- plan : départ, étapes, arrivée
  const stopsList = () => [plan.start, ...plan.via, plan.end].filter(Boolean);
  const mk = (x, y, label) => ({ x: Math.round(x), y: Math.round(y), label: label || nameAt(x, y) });
  function setStop(kind, x, y, label) {
    const s = mk(x, y, label);
    if (kind === 'start') plan.start = s; else if (kind === 'end') plan.end = s; else plan.via.push(s);
    if (!plan.start && kind === 'via') { plan.start = plan.via.shift(); }
    closePop(); update();
  }
  function tools() {
    $('#swap').onclick = () => { [plan.start, plan.end] = [plan.end, plan.start]; plan.via.reverse(); update(); };
    $('#clear').onclick = () => { plan = { start: null, via: [], end: null }; stopSim(); update(); };
    $$('[data-add]').forEach(b => b.onclick = () => { const p = POIS[+$('#poisel').value]; if (!$('#poisel').value) return toast('Choisissez un lieu dans la liste', 1); setStop(b.dataset.add, p.x, p.y, p.n); zoomTo(p.x, p.y); });
    $('#zin').onclick = () => zoomAt(box.clientWidth / 2, box.clientHeight / 2, 1.6); $('#zout').onclick = () => zoomAt(box.clientWidth / 2, box.clientHeight / 2, 1 / 1.6); $('#zfit').onclick = fit;
    $$('#legend [data-c]').forEach(c => c.onchange = () => { c.checked ? hidden.delete(c.dataset.c) : hidden.add(c.dataset.c); localStorage.setItem('usms-carte-hide', JSON.stringify([...hidden])); items.forEach(it => { if (it.cat) it.hide = hidden.has(it.cat); }); placeAll(); });
  }
  function zoomTo(x, y, k) { V.k = Math.max(V.k, k || 0.2); V.tx = box.clientWidth / 2 - V.k * x; V.ty = box.clientHeight / 2 + V.k * y; apply(); }

  // ----- fenêtre au clic
  function openPop(x, y, title, poi) {
    pop = { x, y, title }; const p = $('#pop'); p.hidden = false;
    p.innerHTML = `<b>${esc(title || nameAt(x, y))}</b>${poi ? `<small>${esc(CAT[poi.c].n)}</small>` : '<small>Point sur la carte</small>'}<div class="row-btns"><button class="btn sm" data-k="start">${ic('player-play')}Départ</button><button class="btn sm" data-k="via">${ic('map-pin-plus')}Étape</button><button class="btn sm primary" data-k="end">${ic('flag')}Arrivée</button></div>`;
    $$('button', p).forEach(b => b.onclick = e => { e.stopPropagation(); setStop(b.dataset.k, x, y, poi ? poi.n : null); });
    $('#hint').hidden = true; placePop();
  }
  function placePop() { const p = $('#pop'), [sx, sy] = toScreen(pop.x, pop.y), w = box.clientWidth; p.style.left = Math.max(8, Math.min(w - p.offsetWidth - 8, sx - p.offsetWidth / 2)) + 'px'; p.style.top = Math.max(8, sy - p.offsetHeight - 22) + 'px'; }
  function closePop() { pop = null; $('#pop').hidden = true; }

  // ----- marqueurs de l'itinéraire (déplaçables)
  const stopItems = [];
  function drawStops() {
    stopItems.splice(0).forEach(it => { it.g.remove(); items.splice(items.indexOf(it), 1); });
    const L = stopsList(), n = L.length;
    L.forEach((s, i) => {
      const isStart = s === plan.start, isEnd = s === plan.end && n > 1 || (s === plan.end), via = !isStart && !isEnd, num = plan.via.indexOf(s) + 1;
      const g = el('g', { class: 'stopmk ' + (isStart ? 'a' : isEnd ? 'b' : 'v'), tabindex: 0, role: 'button', 'aria-label': (isStart ? 'Départ : ' : isEnd ? 'Arrivée : ' : `Étape ${num} : `) + s.label });
      el('path', { d: 'M0 0C-3-9-13-13-13-22A13 13 0 0 1 13-22C13-13 3-9 0 0Z', class: 'pin' }, g);
      const t = el('text', { y: -17, class: 'pin-t' }, g); t.textContent = isStart ? 'A' : isEnd ? 'B' : num;
      const rec = (item(s.x, s.y, 0, g), items[items.length - 1]); stopItems.push(rec);
      g.addEventListener('pointerdown', e => beginDrag(e, s, rec));
      g.addEventListener('click', e => e.stopPropagation());
      g.addEventListener('keydown', e => { if (e.key === 'Delete' || e.key === 'Backspace') removeStop(s); });
    });
    placeAll();
  }
  function beginDrag(e, s, rec) {
    e.stopPropagation(); const r0 = svg.getBoundingClientRect(); let moved = false; const sx = e.clientX, sy = e.clientY;
    const mv = ev => { if (!moved && Math.hypot(ev.clientX - sx, ev.clientY - sy) < 4) return; moved = true; const [x, y] = toWorld(ev.clientX - r0.left, ev.clientY - r0.top); rec.x = x; rec.y = y; placeAll(); };
    const up = ev => { window.removeEventListener('pointermove', mv); window.removeEventListener('pointerup', up);
      if (moved) { const [x, y] = toWorld(ev.clientX - r0.left, ev.clientY - r0.top), n = mk(x, y); s.x = n.x; s.y = n.y; s.label = n.label; update(); } else openPop(s.x, s.y, s.label); };
    window.addEventListener('pointermove', mv); window.addEventListener('pointerup', up);
  }
  function removeStop(s) { if (plan.start === s) plan.start = null; else if (plan.end === s) plan.end = null; else plan.via = plan.via.filter(v => v !== s); update(); }

  // ----- calcul et tracé
  const km = m => (m / 1000).toFixed(m < 10000 ? 1 : 0).replace('.', ',') + ' km', mn = s => { const m = Math.max(1, Math.round(s / 60)); return m >= 60 ? `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, '0')}` : m + ' min'; };
  let routePts = [];
  function compute() {
    const L = stopsList(); res = null; steps = []; routePts = [];
    if (L.length >= 2) {
      res = GEO.route(L);
      if (!res.error) { steps = GEO.steps(res, L.map(s => s.label)); res.legs.forEach(l => l.pieces.forEach(p => routePts.push(...p.pts))); }
    }
  }
  function drawRoute() {
    routeG.innerHTML = '';
    const L = stopsList(); (res && res.snaps || []).forEach((sp, i) => { if (L[i] && Math.hypot(sp.x - L[i].x, sp.y - L[i].y) > 25) el('path', { d: P([[L[i].x, L[i].y], [sp.x, sp.y]]), class: 'rt-off' }, routeG); });
    if (!routePts.length) return;
    const d = P(routePts); el('path', { d, class: 'rt-case' }, routeG); el('path', { d, class: 'rt-line' }, routeG); el('path', { d, class: 'rt-flow' }, routeG);
  }
  function renderSide() {
    const L = stopsList(), list = $('#stops');
    list.innerHTML = L.length ? L.map((s, i) => {
      const isStart = s === plan.start, isEnd = s === plan.end, vi = plan.via.indexOf(s);
      return `<li class="stop ${isStart ? 'a' : isEnd ? 'b' : 'v'}"><span class="bdg">${isStart ? 'A' : isEnd ? ic('flag') : vi + 1}</span>
        <input data-i="${i}" value="${esc(s.label)}" aria-label="${isStart ? 'Départ' : isEnd ? 'Arrivée' : 'Étape ' + (vi + 1)}">
        <span class="sbtn">${vi >= 0 ? `<button class="icon-btn" data-up="${vi}" ${vi === 0 ? 'disabled' : ''} title="Monter" aria-label="Monter l’étape">${ic('chevron-up')}</button><button class="icon-btn" data-dn="${vi}" ${vi === plan.via.length - 1 ? 'disabled' : ''} title="Descendre" aria-label="Descendre l’étape">${ic('chevron-down')}</button>` : ''}<button class="icon-btn" data-go="${i}" title="Centrer" aria-label="Centrer sur ce point">${ic('current-location')}</button><button class="icon-btn" data-rm="${i}" title="Retirer" aria-label="Retirer ce point">${ic('x')}</button></span></li>`;
    }).join('') : `<li class="muted small empty-s">Aucun point. Cliquez sur la carte pour commencer.</li>`;
    $$('#stops input').forEach(i => i.onchange = () => { L[+i.dataset.i].label = i.value.trim() || L[+i.dataset.i].label; update(); });
    $$('[data-rm]').forEach(b => b.onclick = () => removeStop(L[+b.dataset.rm]));
    $$('[data-go]').forEach(b => b.onclick = () => { const s = L[+b.dataset.go]; zoomTo(s.x, s.y); });
    $$('[data-up]').forEach(b => b.onclick = () => { const i = +b.dataset.up;[plan.via[i - 1], plan.via[i]] = [plan.via[i], plan.via[i - 1]]; update(); });
    $$('[data-dn]').forEach(b => b.onclick = () => { const i = +b.dataset.dn;[plan.via[i + 1], plan.via[i]] = [plan.via[i], plan.via[i + 1]]; update(); });
    const sb = $('#sumbox');
    if (!L.length) sb.innerHTML = `<div class="empty small">${ic('route')}<p>Placez un départ et une arrivée pour calculer l’itinéraire. Ajoutez autant d’étapes que nécessaire : points de passage d’un transfert, relais, hôpital de repli.</p></div>`;
    else if (L.length === 1) sb.innerHTML = `<p class="muted small pad0">Ajoutez une arrivée pour voir l’itinéraire.</p>`;
    else if (res && res.error) sb.innerHTML = `<p class="alert">${ic('alert-circle')}Aucune route ne relie ces points.</p>`;
    else if (res) {
      let n = 0;
      sb.innerHTML = `<div class="sum"><div><b>${km(res.len)}</b><span>Distance</span></div><div><b>${mn(res.sec)}</b><span>Durée estimée</span></div><div><b>${plan.via.length}</b><span>Étape${plan.via.length > 1 ? 's' : ''}</span></div></div>
        <p class="muted small">${SPEED_LBL}. Le calcul préfère les voies rapides, comme le GPS du jeu.</p>
        <ol class="steps">${steps.map(s => s.stop ? `<li class="st-stop ${s.last ? 'end' : ''}"><span class="si">${ic(s.last ? 'flag' : 'map-pin')}</span><div><b>${s.last ? 'Arrivée' : 'Étape ' + (++n)}</b><span>${esc(s.label)}</span></div></li>`
          : `<li><span class="si">${ic(s.icon)}</span><div><b>${esc(s.turn)} ${esc(s.name)}</b><span>${km(s.len)}</span></div></li>`).join('')}</ol>
        <div class="actions-v"><button class="btn primary" id="follow">${ic('player-play')}Suivre l’itinéraire</button><div class="row-btns"><button class="btn sm" id="clink">${ic('link')}Copier le lien</button><button class="btn sm" id="ctxt">${ic('clipboard-text')}Copier le texte</button><button class="btn sm" id="save">${ic('device-floppy')}Enregistrer</button></div></div>`;
      $('#follow').onclick = startSim;
      $('#clink').onclick = () => copy(`${location.origin}${location.pathname}#/carte?r=${btoa(unescape(encodeURIComponent(JSON.stringify(plan)))).replace(/\+/g, '-').replace(/\//g, '_')}`);
      $('#ctxt').onclick = () => copy(planText(), null, 'Texte copié');
      $('#save').onclick = () => { const name = prompt('Nom de l’itinéraire', `${plan.start.label} → ${plan.end.label}`); if (!name) return; saved.unshift({ name, plan: JSON.parse(JSON.stringify(plan)) }); localStorage.setItem(KEYR, JSON.stringify(saved)); renderSaved(); toast('Itinéraire enregistré'); };
    }
  }
  const planText = () => [`Départ : ${plan.start.label}`, ...plan.via.map((v, i) => `Étape ${i + 1} : ${v.label}`), `Arrivée : ${plan.end.label}`].join(' → ') + ` · ${km(res.len)} · environ ${mn(res.sec)}`;
  function renderSaved() {
    $('#saved').innerHTML = saved.length ? saved.map((s, i) => `<div class="svd"><button class="svn" data-l="${i}"><b>${esc(s.name)}</b><span>${s.plan.via.length} étape(s)</span></button><button class="icon-btn" data-d="${i}" title="Supprimer" aria-label="Supprimer l’itinéraire">${ic('trash')}</button></div>`).join('') : '<p class="muted small pad0">Rien d’enregistré pour l’instant.</p>';
    $$('[data-l]').forEach(b => b.onclick = () => { plan = JSON.parse(JSON.stringify(saved[+b.dataset.l].plan)); stopSim(); update(); fitRoute(); });
    $$('[data-d]').forEach(b => b.onclick = () => { saved.splice(+b.dataset.d, 1); localStorage.setItem(KEYR, JSON.stringify(saved)); renderSaved(); });
  }
  function fitRoute() {
    const L = stopsList(); if (!L.length) return; const xs = L.map(s => s.x).concat(routePts.map(p => p[0])), ys = L.map(s => s.y).concat(routePts.map(p => p[1]));
    const x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys), w = box.clientWidth, h = box.clientHeight;
    V.k = Math.max(KMIN_, Math.min(.35, .8 * Math.min(w / ((x1 - x0) || 600), h / ((y1 - y0) || 600)))); V.tx = w / 2 - V.k * (x0 + x1) / 2; V.ty = h / 2 + V.k * (y0 + y1) / 2; apply();
  }
  function update() {
    compute(); try { localStorage.setItem(KEY, JSON.stringify(plan)); } catch {}
    drawRoute(); drawStops(); renderSide();
    $('#hint').hidden = stopsList().length > 0;
  }

  // ----- suivi de l'itinéraire (simulation façon GPS)
  function startSim() {
    stopSim(); if (!routePts.length) return;
    const seg = []; let tot = 0; for (let i = 0; i < routePts.length - 1; i++) { const l = Math.hypot(routePts[i + 1][0] - routePts[i][0], routePts[i + 1][1] - routePts[i][1]); seg.push(l); tot += l; }
    const dur = Math.max(10, Math.min(45, tot / 450)) * 1000, t0 = performance.now(), dot = el('g', { class: 'car' }); el('circle', { r: 11, class: 'car-r' }, dot); el('path', { d: 'M0-8L6 6 0 3-6 6Z', class: 'car-a' }, dot);
    const rec = item(routePts[0][0], routePts[0][1], 0, dot); const now = $('#now'); now.hidden = false; now.innerHTML = `<i class="ti"></i><div><b></b><span></span></div><button class="icon-btn" id="stopsim" aria-label="Arrêter">${ic('player-stop')}</button>`; $('#stopsim').onclick = stopSim; const nI = now.firstChild, nB = $('b', now), nS = $('span', now); V.k = Math.max(V.k, 0.25);
    const stepAt = d => { let acc = 0; for (const s of steps.filter(x => !x.stop)) { acc += s.len; if (d <= acc) return s; } return steps.filter(x => !x.stop).slice(-1)[0]; };
    const tick = t => {
      const f = Math.min(1, (t - t0) / dur), want = f * tot; let acc = 0, i = 0; while (i < seg.length - 1 && acc + seg[i] < want) acc += seg[i++];
      const u = seg[i] ? (want - acc) / seg[i] : 0, x = routePts[i][0] + u * (routePts[i + 1][0] - routePts[i][0]), y = routePts[i][1] + u * (routePts[i + 1][1] - routePts[i][1]);
      rec.x = x; rec.y = y; const ang = Math.atan2(routePts[i + 1][0] - routePts[i][0], routePts[i + 1][1] - routePts[i][1]) * 180 / Math.PI; dot.querySelector('.car-a').setAttribute('transform', `rotate(${ang})`);
      V.tx = box.clientWidth / 2 - V.k * x; V.ty = box.clientHeight / 2 + V.k * y; apply();
      const s = stepAt(want / tot * res.len); nI.className = 'ti ti-' + (s.icon || 'navigation'); nB.textContent = `${s.turn} ${s.name}`; nS.textContent = `Reste ${km(res.len * (1 - f))} · ${mn(res.sec * (1 - f))}`;
      if (f < 1) sim = { raf: requestAnimationFrame(tick), rec }; else { toast('Arrivée à destination'); stopSim(); }
    };
    sim = { raf: requestAnimationFrame(tick), rec };
  }
  function stopSim() { if (!sim) return; cancelAnimationFrame(sim.raf); sim.rec.g.remove(); const i = items.indexOf(sim.rec); if (i >= 0) items.splice(i, 1); sim = null; $('#now').hidden = true; }

  // ----- gestes : déplacer, zoom molette, pincer, clavier
  const ptrs = new Map(); let pan = null, pinch = null;
  svg.addEventListener('pointerdown', e => { svg.setPointerCapture(e.pointerId); ptrs.set(e.pointerId, { x: e.clientX, y: e.clientY }); if (ptrs.size === 1) pan = { x: e.clientX, y: e.clientY, tx: V.tx, ty: V.ty, moved: false }; else { pan = null; const [a, b] = [...ptrs.values()]; pinch = { d: Math.hypot(a.x - b.x, a.y - b.y), k: V.k }; } });
  svg.addEventListener('pointermove', e => {
    if (!ptrs.has(e.pointerId)) return; ptrs.set(e.pointerId, { x: e.clientX, y: e.clientY });
    if (pinch && ptrs.size === 2) { const [a, b] = [...ptrs.values()], r = svg.getBoundingClientRect(), d = Math.hypot(a.x - b.x, a.y - b.y); zoomAt((a.x + b.x) / 2 - r.left, (a.y + b.y) / 2 - r.top, d / pinch.d * pinch.k / V.k); }
    else if (pan) { const dx = e.clientX - pan.x, dy = e.clientY - pan.y; if (!pan.moved && Math.hypot(dx, dy) > 4) pan.moved = true; if (pan.moved) { V.tx = pan.tx + dx; V.ty = pan.ty + dy; box.classList.add('drag'); apply(); } }
  });
  const end = e => { const p = pan; ptrs.delete(e.pointerId); if (ptrs.size < 2) pinch = null; if (!ptrs.size) { pan = null; box.classList.remove('drag'); if (p && !p.moved && e.type === 'pointerup') { const r = svg.getBoundingClientRect(), [x, y] = toWorld(e.clientX - r.left, e.clientY - r.top); openPop(x, y, nameAt(x, y)); } } };
  svg.addEventListener('pointerup', end); svg.addEventListener('pointercancel', end);
  svg.addEventListener('wheel', e => { e.preventDefault(); const r = svg.getBoundingClientRect(); zoomAt(e.clientX - r.left, e.clientY - r.top, Math.exp(-e.deltaY * .0016)); }, { passive: false });
  svg.addEventListener('keydown', e => {
    const s = 60, m = { ArrowLeft: [s, 0], ArrowRight: [-s, 0], ArrowUp: [0, s], ArrowDown: [0, -s] }[e.key];
    if (m) { e.preventDefault(); V.tx += m[0]; V.ty += m[1]; apply(); } else if (e.key === '+' || e.key === '=') zoomAt(box.clientWidth / 2, box.clientHeight / 2, 1.4); else if (e.key === '-') zoomAt(box.clientWidth / 2, box.clientHeight / 2, 1 / 1.4); else if (e.key === 'Escape') closePop();
  });
  const ro = new ResizeObserver(() => { if (!svg.dataset.fitted) { svg.dataset.fitted = 1; fit(); update(); if (stopsList().length > 1) fitRoute(); } }); ro.observe(box);
  window.addEventListener('hashchange', () => { stopSim(); ro.disconnect(); }, { once: true });
  tools(); renderSaved();
}
