// ---------- Schémas : rendu SVG + éditeur avec modèles de formes ----------
(function () {
  const W = 840, H = 520;
  const COLORS = ['#161c2a', '#1d4ed8', '#b91c1c', '#15803d', '#b8932a', '#ea580c', '#7c3aed', '#6b7280', '#ffffff'];
  const uid = () => Math.random().toString(36).slice(2, 9);
  const X = s => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  const n = v => Math.round(v * 10) / 10;

  // Palette : t = type, g = groupe, l = libellé, d = valeurs par défaut
  const PAL = [
    ['Véhicules', [['usms', 'Véhicule USMS', { c: '#161c2a' }], ['car', 'Véhicule civil', { c: '#6b7280' }], ['suv', 'SUV', { c: '#161c2a' }], ['van', 'Fourgon de transport', { c: '#1f2d47' }], ['moto', 'Moto', { c: '#161c2a' }], ['heli', 'Hélicoptère', { c: '#161c2a' }]]],
    ['Personnes', [['agent', 'Marshal', { c: '#1d4ed8', label: 'M1' }], ['suspect', 'Suspect', { c: '#b91c1c' }], ['detenu', 'Détenu', { c: '#ea580c' }], ['vip', 'Personne protégée', { c: '#b8932a' }], ['civil', 'Civil / témoin', { c: '#6b7280' }], ['ext', 'Autre service', { c: '#15803d', label: 'LSPD' }]]],
    ['Lignes', [['arrow', 'Déplacement', { c: '#1d4ed8' }], ['arrowdash', 'Itinéraire de secours', { c: '#b8932a' }], ['line', 'Trait', { c: '#161c2a' }], ['wall', 'Mur', { c: '#161c2a' }], ['road', 'Route', { c: '#9ca3af' }]]],
    ['Zones', [['rect', 'Zone', { c: '#1d4ed8' }], ['circle', 'Périmètre', { c: '#b91c1c' }], ['room', 'Pièce / bâtiment', { c: '#161c2a' }], ['sector', 'Secteur de surveillance', { c: '#1d4ed8' }]]],
    ['Repères', [['door', 'Porte', { c: '#161c2a' }], ['barrier', 'Barrière', { c: '#b91c1c' }], ['target', 'Objectif', { c: '#b91c1c' }], ['danger', 'Danger', { c: '#ea580c' }], ['rdv', 'Point de rendez-vous', { c: '#15803d', label: 'RDV' }], ['tree', 'Arbre / couvert', { c: '#15803d' }], ['text', 'Texte', { c: '#161c2a', label: 'Texte' }]]],
  ];
  const DEF = {}; PAL.forEach(([, items]) => items.forEach(([t, l, d]) => DEF[t] = { l, ...d }));
  const LINES = ['arrow', 'arrowdash', 'line', 'wall', 'road'], BOXES = ['rect', 'room'];
  const ROT = t => !LINES.includes(t) && !BOXES.includes(t) && t !== 'circle';

  function make(t, x, y, extra = {}) {
    const it = { id: uid(), t, x, y, r: 0, s: 1, c: DEF[t].c, label: DEF[t].label || '' };
    if (LINES.includes(t)) Object.assign(it, { x: x - 80, y, x2: x + 80, y2: y });
    if (BOXES.includes(t)) Object.assign(it, { x: x - 110, y: y - 70, w: 220, h: 140 });
    if (t === 'circle') it.rad = 90;
    if (t === 'sector') Object.assign(it, { rad: 120, spread: 70 });
    if (t === 'text') it.size = 22;
    return Object.assign(it, extra);
  }

  // ----- dessin d'un symbole centré en 0,0 (avant vers la droite) -----
  const car = (w, h, c, bar) => `<rect x="${-w / 2}" y="${-h / 2}" width="${w}" height="${h}" rx="6" fill="${c}" stroke="#0b0f18" stroke-width="1.2"/><rect x="${w / 2 - 15}" y="${-h / 2 + 3}" width="7" height="${h - 6}" rx="2" fill="#cbd5e1" opacity=".85"/><rect x="${-w / 2 + 5}" y="${-h / 2 + 4}" width="6" height="${h - 8}" rx="2" fill="#cbd5e1" opacity=".6"/>${bar ? `<rect x="-3" y="${-h / 2 + 2}" width="6" height="${h / 2 - 2}" fill="#dc2626"/><rect x="-3" y="0" width="6" height="${h / 2 - 2}" fill="#2563eb"/>` : ''}`;
  const pawn = (c, txt) => `<circle r="13" fill="${c}" stroke="#fff" stroke-width="2.5"/><path d="M13 0 l6 0" stroke="${c}" stroke-width="3" stroke-linecap="round"/>${txt ? `<text y="4.5" text-anchor="middle" font-size="12" font-weight="700" fill="#fff" font-family="Work Sans,sans-serif">${txt}</text>` : ''}`;
  function sym(it) {
    const c = it.c;
    switch (it.t) {
      case 'usms': return car(46, 23, c, 1);
      case 'car': return car(44, 22, c);
      case 'suv': return car(52, 26, c);
      case 'van': return car(64, 28, c) + `<text y="4" x="-6" text-anchor="middle" font-size="9" font-weight="700" fill="#fff" font-family="Work Sans,sans-serif">USMS</text>`;
      case 'moto': return `<ellipse rx="17" ry="5.5" fill="${c}" stroke="#0b0f18"/><circle cx="-3" r="4.5" fill="#94a3b8"/>`;
      case 'heli': return `<ellipse rx="26" ry="11" fill="${c}"/><rect x="18" y="-2.5" width="34" height="5" fill="${c}"/><g stroke="#94a3b8" stroke-width="3" stroke-linecap="round"><path d="M-36 -36 L36 36"/><path d="M-36 36 L36 -36"/></g>`;
      case 'agent': return pawn(c, 'M');
      case 'suspect': return pawn(c, 'S');
      case 'detenu': return pawn(c, 'D');
      case 'civil': return pawn(c, 'C');
      case 'ext': return pawn(c, 'P');
      case 'vip': return `<circle r="15" fill="${c}" stroke="#fff" stroke-width="2.5"/><path d="M0 -8 L2.4 -2.5 L8.3 -2.5 L3.6 1.2 L5.3 7 L0 3.6 L-5.3 7 L-3.6 1.2 L-8.3 -2.5 L-2.4 -2.5Z" fill="#fff"/>`;
      case 'door': return `<path d="M-18 0 L18 0" stroke="#fff" stroke-width="7"/><path d="M-18 0 L-18 -34" stroke="${c}" stroke-width="3"/><path d="M-18 -34 A34 34 0 0 1 16 0" fill="none" stroke="${c}" stroke-width="1.5" stroke-dasharray="4 3"/>`;
      case 'barrier': return `<rect x="-34" y="-5" width="68" height="10" fill="#fff" stroke="${c}" stroke-width="1.5"/><g fill="${c}">${[-28, -14, 0, 14].map(x => `<path d="M${x} -5 h7 l-7 10 h-7z"/>`).join('')}</g>`;
      case 'target': return `<circle r="16" fill="none" stroke="${c}" stroke-width="3"/><circle r="6" fill="${c}"/><path d="M-24 0h8M16 0h8M0 -24v8M0 16v8" stroke="${c}" stroke-width="3"/>`;
      case 'danger': return `<path d="M0 -17 L17 13 L-17 13Z" fill="${c}" stroke="#fff" stroke-width="2"/><text y="9" text-anchor="middle" font-size="16" font-weight="800" fill="#fff" font-family="Work Sans,sans-serif">!</text>`;
      case 'rdv': return `<path d="M0 18 C-14 2 -14 -18 0 -18 C14 -18 14 2 0 18Z" fill="${c}" stroke="#fff" stroke-width="2"/><circle cy="-6" r="5" fill="#fff"/>`;
      case 'tree': return `<circle r="20" fill="${c}" opacity=".55"/><circle r="11" fill="${c}" opacity=".7"/>`;
      case 'sector': { const a = (it.spread || 70) / 2 * Math.PI / 180, R = it.rad || 120; return `<path d="M0 0 L${n(R * Math.cos(a))} ${n(-R * Math.sin(a))} A${R} ${R} 0 0 1 ${n(R * Math.cos(a))} ${n(R * Math.sin(a))}Z" fill="${c}" fill-opacity=".16" stroke="${c}" stroke-opacity=".6" stroke-dasharray="5 4"/>`; }
      case 'text': return `<text text-anchor="middle" dominant-baseline="middle" font-size="${it.size || 22}" font-weight="600" fill="${c}" font-family="Work Sans,sans-serif">${X(it.label)}</text>`;
    }
    return '';
  }

  function item(it) {
    const c = it.c, lab = it.label && it.t !== 'text' ? it.label : '';
    if (LINES.includes(it.t)) {
      const d = `M${n(it.x)} ${n(it.y)} L${n(it.x2)} ${n(it.y2)}`, mx = (it.x + it.x2) / 2, my = (it.y + it.y2) / 2;
      let body;
      if (it.t === 'road') body = `<path d="${d}" stroke="${c}" stroke-width="${46 * (it.s || 1)}" stroke-linecap="square"/><path d="${d}" stroke="#fff" stroke-width="2" stroke-dasharray="14 12"/>`;
      else if (it.t === 'wall') body = `<path d="${d}" stroke="${c}" stroke-width="${8 * (it.s || 1)}" stroke-linecap="square"/>`;
      else body = `<path d="${d}" stroke="${c}" stroke-width="${3 * (it.s || 1)}" fill="none" ${it.t === 'arrowdash' ? 'stroke-dasharray="10 7"' : ''} ${it.t !== 'line' ? `marker-end="url(#ah-${c.slice(1)})"` : ''}/>`;
      return `<g data-id="${it.id}">${body}<path d="${d}" stroke="transparent" stroke-width="18" class="hit"/>${lab ? `<text x="${n(mx)}" y="${n(my - 10)}" text-anchor="middle" font-size="13" font-weight="600" fill="${c === '#ffffff' ? '#161c2a' : c}" paint-order="stroke" stroke="#fff" stroke-width="4" font-family="Work Sans,sans-serif">${X(lab)}</text>` : ''}</g>`;
    }
    if (BOXES.includes(it.t)) {
      const b = it.t === 'room' ? `<rect x="${n(it.x)}" y="${n(it.y)}" width="${n(it.w)}" height="${n(it.h)}" fill="#fff" fill-opacity=".5" stroke="${c}" stroke-width="${7 * (it.s || 1)}"/>` : `<rect x="${n(it.x)}" y="${n(it.y)}" width="${n(it.w)}" height="${n(it.h)}" rx="6" fill="${c}" fill-opacity=".13" stroke="${c}" stroke-width="2" stroke-dasharray="7 5"/>`;
      return `<g data-id="${it.id}">${b}${lab ? `<text x="${n(it.x + 10)}" y="${n(it.y + 22)}" font-size="14" font-weight="600" fill="${c}" font-family="Work Sans,sans-serif">${X(lab)}</text>` : ''}</g>`;
    }
    if (it.t === 'circle') return `<g data-id="${it.id}"><circle cx="${n(it.x)}" cy="${n(it.y)}" r="${n(it.rad)}" fill="${c}" fill-opacity=".1" stroke="${c}" stroke-width="2" stroke-dasharray="7 5"/>${lab ? `<text x="${n(it.x)}" y="${n(it.y - it.rad - 8)}" text-anchor="middle" font-size="14" font-weight="600" fill="${c}" font-family="Work Sans,sans-serif">${X(lab)}</text>` : ''}</g>`;
    const ly = it.t === 'sector' ? 0 : 26 * (it.s || 1) + 4;
    return `<g data-id="${it.id}"><g transform="translate(${n(it.x)} ${n(it.y)}) rotate(${n(it.r || 0)}) scale(${it.s || 1})">${sym(it)}</g>${lab ? `<text x="${n(it.x)}" y="${n(it.y + ly)}" text-anchor="middle" font-size="13" font-weight="600" fill="#161c2a" paint-order="stroke" stroke="#fff" stroke-width="4" font-family="Work Sans,sans-serif">${X(lab)}</text>` : ''}</g>`;
  }

  const NUM = ['x', 'y', 'x2', 'y2', 'w', 'h', 'r', 's', 'rad', 'spread', 'size'];
  function clean(i) {
    if (!i || !DEF[i.t]) return null;
    const o = { id: String(i.id || uid()).replace(/[^a-z0-9]/gi, ''), t: i.t, c: /^#[0-9a-f]{6}$/i.test(i.c) ? i.c : DEF[i.t].c, label: String(i.label || '').slice(0, 80) };
    NUM.forEach(k => { if (i[k] !== undefined) o[k] = Number(i[k]) || 0; }); if (!o.s) o.s = 1; return o;
  }
  function render(data, extra = '') {
    const d = { ...(data || {}) }, items = (d.items || []).map(clean).filter(Boolean);
    if (d.img && !/^\/api\/img\/[a-z0-9-]+$/.test(d.img)) delete d.img; d.imgOp = Math.min(1, Math.max(0, Number(d.imgOp ?? 1)));
    const cols = [...new Set(items.filter(i => i.t.startsWith('arrow')).map(i => i.c))];
    const bg = d.bg === 'blank' ? '<rect width="100%" height="100%" fill="#fff"/>' : '<rect width="100%" height="100%" fill="#fbfaf7"/><rect width="100%" height="100%" fill="url(#sgrid)"/>';
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" class="schema-svg" font-family="Work Sans,sans-serif"><defs><pattern id="sgrid" width="40" height="40" patternUnits="userSpaceOnUse"><path d="M40 0H0V40" fill="none" stroke="#e7e3da" stroke-width="1"/></pattern>${cols.map(c => `<marker id="ah-${c.slice(1)}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="${c}"/></marker>`).join('')}</defs>
      ${bg}${d.img ? `<image href="${X(d.img)}" x="0" y="0" width="${W}" height="${H}" preserveAspectRatio="xMidYMid meet" opacity="${d.imgOp ?? 1}"/>` : ''}<g class="items">${items.map(item).join('')}</g>${extra}${d.legend !== false && items.length ? legend(items) : ''}</svg>`;
  }
  function legend(items) {
    const used = [...new Set(items.map(i => i.t))].filter(t => !['text', 'line', 'wall', 'road', 'rect', 'room', 'circle', 'sector', 'tree'].includes(t)).slice(0, 8);
    if (!used.length) return '';
    const w = 170, h = 14 + used.length * 22;
    return `<g transform="translate(${W - w - 12} ${H - h - 12})"><rect width="${w}" height="${h}" rx="8" fill="#fff" fill-opacity=".92" stroke="#e7e3da"/>${used.map((t, k) => { const it = { t, c: (items.find(i => i.t === t) || {}).c || DEF[t].c, s: .6 };
      return `<g transform="translate(20 ${18 + k * 22})">${LINES.includes(t) ? `<path d="M-10 0h22" stroke="${it.c}" stroke-width="3" ${t === 'arrowdash' ? 'stroke-dasharray="5 4"' : ''}/>` : `<g transform="scale(.6)">${sym(it)}</g>`}<text x="24" y="4.5" font-size="12.5" fill="#22262f">${X(DEF[t].l)}</text></g>`; }).join('')}</g>`;
  }

  // ----- modèles intégrés (coordonnées relatives au centre) -----
  const BUILTIN = [
    { name: 'Convoi escorté', items: [make('usms', 140, 0, { label: 'Ouvreur' }), make('van', 0, 0, { label: 'Transport' }), make('usms', -140, 0, { label: 'Fermeture' }), make('arrow', 0, 0, { x: 200, y: 0, x2: 300, y2: 0, label: 'Sens' })] },
    { name: 'Contrôle à risque', items: [make('car', 170, 0, { c: '#b91c1c', label: 'Véhicule suspect' }), make('usms', -60, -55, { r: 20, label: 'V1' }), make('usms', -60, 55, { r: -20, label: 'V2' }), make('agent', -20, -95, { label: 'Commande' }), make('agent', -20, 95, { label: 'Couverture' }), make('sector', -20, -95, { r: 15, rad: 170, spread: 30 }), make('sector', -20, 95, { r: -15, rad: 170, spread: 30 })] },
    { name: 'Colonne de quatre', items: [0, 1, 2, 3].map(k => make('agent', 75 - k * 50, 0, { label: 'M' + (k + 1), r: k === 3 ? 180 : 0 })).concat([make('sector', 75, 0, { rad: 110, spread: 60 }), make('sector', 25, 0, { r: -80, rad: 90, spread: 60 }), make('sector', -25, 0, { r: 80, rad: 90, spread: 60 }), make('sector', -75, 0, { r: 180, rad: 90, spread: 60 })]) },
    { name: 'Losange de protection', items: [make('vip', 0, 0, { label: 'Protégé' }), make('agent', 0, -60, { label: 'Chef', r: -90 }), make('agent', 70, 0, { label: 'M2' }), make('agent', 0, 60, { label: 'M3', r: 90 }), make('agent', -70, 0, { label: 'M4', r: 180 })] },
    { name: 'Couverture d’un bâtiment', items: [make('room', 0, 0, { x: -130, y: -90, w: 260, h: 180, label: 'Bâtiment' }), make('door', 0, 90, { label: 'Entrée', r: 0 }), make('door', 0, -90, { r: 180, label: 'Sortie arrière' }), make('agent', 0, 150, { label: 'Équipe d’entrée', r: -90 }), make('agent', 0, -150, { label: 'Couverture', r: 90 }), make('agent', 180, 0, { label: 'M3', r: 180 }), make('agent', -180, 0, { label: 'M4' })] },
    { name: 'Carrefour', items: [make('road', 0, 0, { x: -400, y: 0, x2: 400, y2: 0 }), make('road', 0, 0, { x: 0, y: -260, x2: 0, y2: 260 })] },
    { name: 'Périmètre bouclé', items: [make('circle', 0, 0, { rad: 150, label: 'Périmètre extérieur' }), make('target', 0, 0, { label: 'Objectif' }), make('barrier', 0, -150, {}), make('barrier', 0, 150, {}), make('barrier', 150, 0, { r: 90 }), make('barrier', -150, 0, { r: 90 })] },
  ];

  // ----- éditeur -----
  function open(initial, onSave, opts = {}) {
    let data = JSON.parse(JSON.stringify(initial || { items: [], bg: 'grid' }));
    data.items = data.items || [];
    let sel = [], undo = [], redo = [], drag = null;
    const custom = () => (window.CONTENT?.shapes?.list) || [];
    const ov = document.createElement('div'); ov.className = 'sch-ov';
    ov.innerHTML = `<div class="sch-win"><header><b>${ic('vector-triangle')} Éditeur de schéma</b><input class="sch-title" placeholder="Titre du schéma" value="${X(data.title || '')}">
        <div class="sch-hbtn"><button class="icon-btn" data-a="undo" title="Annuler (Ctrl+Z)">${ic('arrow-back-up')}</button><button class="icon-btn" data-a="redo" title="Rétablir (Ctrl+Y)">${ic('arrow-forward-up')}</button>
        <button class="btn ghost" data-a="cancel">Annuler</button><button class="btn primary" data-a="save">${ic('check')}Enregistrer le schéma</button></div></header>
      <div class="sch-body"><aside class="sch-pal">${PAL.map(([g, items]) => `<h4>${g}</h4><div class="sch-grid">${items.map(([t, l]) => `<button type="button" class="sch-tool" data-add="${t}" title="${X(l)}"><svg viewBox="-34 -34 68 68">${LINES.includes(t) ? item({ ...make(t, 0, 0), x: -24, y: 14, x2: 24, y2: -14, label: '', id: 'p' }).replace('class="hit"', '') : BOXES.includes(t) ? `<rect x="-24" y="-17" width="48" height="34" fill="${t === 'room' ? 'none' : DEF[t].c + '22'}" stroke="${DEF[t].c}" stroke-width="${t === 'room' ? 5 : 2}" ${t === 'rect' ? 'stroke-dasharray="5 4"' : ''}/>` : t === 'circle' ? `<circle r="24" fill="${DEF[t].c}22" stroke="${DEF[t].c}" stroke-width="2" stroke-dasharray="5 4"/>` : t === 'sector' ? `<g transform="translate(-20 0)">${sym({ t, c: DEF[t].c, rad: 46, spread: 70 })}</g>` : t === 'text' ? '<text text-anchor="middle" y="8" font-size="26" font-weight="700" fill="#161c2a">T</text>' : `<g transform="scale(${['heli'].includes(t) ? .6 : t === 'van' ? .8 : 1})">${sym({ t, c: DEF[t].c, s: 1 })}</g>`}</svg><span>${X(l)}</span></button>`).join('')}</div>`).join('')}
        <h4>Modèles</h4><div class="sch-tpl" id="tpls"></div>
        <h4>Fond</h4><div class="sch-bg"><button type="button" class="chip" data-bg="grid">Quadrillage</button><button type="button" class="chip" data-bg="blank">Blanc</button><label class="chip">${ic('photo')} Carte / photo<input type="file" accept="image/*" hidden id="bgimg"></label></div>
        <label class="sch-op ${data.img ? '' : 'hide'}">Opacité du fond<input type="range" min=".15" max="1" step=".05" id="bgop" value="${data.imgOp ?? 1}"></label>${data.img ? '' : ''}<button type="button" class="btn ghost sm ${data.img ? '' : 'hide'}" id="bgdel">${ic('photo-off')}Retirer l’image</button>
        <label class="check mt"><input type="checkbox" id="leg" ${data.legend === false ? '' : 'checked'}><span>Afficher la légende</span></label></aside>
        <div class="sch-stage"><div class="sch-canvas" id="cv"></div><p class="sch-hint">Cliquez une forme pour l’ajouter · glissez pour déplacer · Maj + clic ou cadre pour sélectionner plusieurs éléments · Suppr pour effacer · Ctrl+D pour dupliquer</p></div>
        <aside class="sch-props" id="props"></aside></div></div>`;
    document.body.appendChild(ov); document.body.classList.add('noscroll');
    const cv = $('#cv', ov), props = $('#props', ov);
    const snap = () => { undo.push(JSON.stringify(data)); if (undo.length > 80) undo.shift(); redo = []; };
    const get = id => data.items.find(i => i.id === id);
    const pt = e => { const svg = $('svg', cv), p = svg.createSVGPoint(); p.x = e.clientX; p.y = e.clientY; return p.matrixTransform(svg.getScreenCTM().inverse()); };

    function overlay() {
      return sel.map(get).filter(Boolean).map(it => {
        if (LINES.includes(it.t)) return `<g class="sel"><path d="M${it.x} ${it.y}L${it.x2} ${it.y2}" stroke="#2563eb" stroke-width="1.5" stroke-dasharray="4 3" fill="none"/>${sel.length === 1 ? `<circle class="hd" data-h="p1" cx="${it.x}" cy="${it.y}" r="7"/><circle class="hd" data-h="p2" cx="${it.x2}" cy="${it.y2}" r="7"/>` : ''}</g>`;
        if (BOXES.includes(it.t)) return `<g class="sel"><rect x="${it.x - 4}" y="${it.y - 4}" width="${it.w + 8}" height="${it.h + 8}" fill="none" stroke="#2563eb" stroke-width="1.5" stroke-dasharray="4 3"/>${sel.length === 1 ? `<rect class="hd" data-h="wh" x="${it.x + it.w - 3}" y="${it.y + it.h - 3}" width="12" height="12"/>` : ''}</g>`;
        if (it.t === 'circle') return `<g class="sel"><circle cx="${it.x}" cy="${it.y}" r="${it.rad + 4}" fill="none" stroke="#2563eb" stroke-width="1.5" stroke-dasharray="4 3"/>${sel.length === 1 ? `<circle class="hd" data-h="rad" cx="${it.x + it.rad}" cy="${it.y}" r="7"/>` : ''}</g>`;
        const R = it.t === 'sector' ? (it.rad || 120) * (it.s || 1) : 30 * (it.s || 1), a = (it.r || 0) * Math.PI / 180;
        return `<g class="sel"><circle cx="${it.x}" cy="${it.y}" r="${it.t === 'sector' ? 14 : R}" fill="none" stroke="#2563eb" stroke-width="1.5" stroke-dasharray="4 3"/>${sel.length === 1 && ROT(it.t) ? `<line x1="${it.x}" y1="${it.y}" x2="${n(it.x + (R + 18) * Math.cos(a))}" y2="${n(it.y + (R + 18) * Math.sin(a))}" stroke="#2563eb" stroke-width="1"/><circle class="hd rot" data-h="rot" cx="${n(it.x + (R + 18) * Math.cos(a))}" cy="${n(it.y + (R + 18) * Math.sin(a))}" r="7"/>${it.t === 'sector' ? `<circle class="hd" data-h="srad" cx="${n(it.x + R * Math.cos(a))}" cy="${n(it.y + R * Math.sin(a))}" r="6"/>` : ''}` : ''}</g>`;
      }).join('') + (drag && drag.box ? `<rect class="marq" x="${Math.min(drag.x0, drag.x1)}" y="${Math.min(drag.y0, drag.y1)}" width="${Math.abs(drag.x1 - drag.x0)}" height="${Math.abs(drag.y1 - drag.y0)}"/>` : '');
    }
    const draw = () => { cv.innerHTML = render({ ...data, legend: data.legend }, overlay()); };
    const center = () => ({ x: W / 2 + (Math.random() * 40 - 20), y: H / 2 + (Math.random() * 40 - 20) });

    function drawProps() {
      const its = sel.map(get).filter(Boolean);
      if (!its.length) { props.innerHTML = `<p class="muted small">Sélectionnez un élément pour le modifier.</p><p class="muted small">${data.items.length} élément(s) sur le schéma.</p>${data.items.length ? `<button type="button" class="btn ghost sm" data-p="all">${ic('select-all')}Tout sélectionner</button>` : ''}`; bindProps(); return; }
      const it = its[0], one = its.length === 1;
      props.innerHTML = `<h4>${one ? X(DEF[it.t].l) : its.length + ' éléments'}</h4>
        ${one ? `<label>${it.t === 'text' ? 'Texte' : 'Étiquette'}<input id="pl" value="${X(it.label || '')}" placeholder="${it.t === 'agent' ? 'Ex. M1, Moana' : 'Facultatif'}"></label>` : ''}
        <label>Couleur</label><div class="sch-cols">${COLORS.map(c => `<button type="button" data-c="${c}" style="background:${c}" class="${its.every(i => i.c === c) ? 'on' : ''}"></button>`).join('')}</div>
        ${one && ROT(it.t) ? `<label>Orientation <span class="muted">${Math.round(it.r || 0)}°</span><input type="range" id="pr" min="-180" max="180" step="5" value="${Math.round(it.r || 0)}"></label>` : ''}
        ${one && it.t === 'sector' ? `<label>Ouverture <span class="muted">${it.spread}°</span><input type="range" id="psp" min="15" max="180" step="5" value="${it.spread}"></label>` : ''}
        ${one && it.t === 'text' ? `<label>Taille du texte<input type="range" id="pfs" min="12" max="60" step="2" value="${it.size || 22}"></label>` : one && !BOXES.includes(it.t) && it.t !== 'circle' || one && it.t === 'room' ? `<label>${LINES.includes(it.t) || it.t === 'room' ? 'Épaisseur' : 'Taille'}<input type="range" id="ps" min=".5" max="3" step=".1" value="${it.s || 1}"></label>` : ''}
        <div class="sch-pbtn"><button type="button" class="btn sm" data-p="dup">${ic('copy')}Dupliquer</button><button type="button" class="btn sm" data-p="front">${ic('arrow-bar-to-up')}Devant</button><button type="button" class="btn sm" data-p="back">${ic('arrow-bar-to-down')}Derrière</button><button type="button" class="btn sm danger" data-p="del">${ic('trash')}Supprimer</button></div>
        <div class="sch-save"><label>Enregistrer comme modèle de formes</label><div class="row-btns"><input id="tn" placeholder="Nom du modèle"><button type="button" class="btn sm" data-p="tpl">${ic('bookmark-plus')}Enregistrer</button></div><p class="muted small">Le modèle sera disponible pour tout le service, dans la rubrique Modèles.</p></div>`;
      bindProps();
    }
    function bindProps() {
      const its = () => sel.map(get).filter(Boolean);
      const live = (id, fn) => { const el = $('#' + id, props); if (!el) return; el.onfocus = el.onmousedown = () => snap(); el.oninput = () => { its().forEach(i => fn(i, el.value)); draw(); }; };
      live('pl', (i, v) => i.label = v); live('pr', (i, v) => i.r = +v); live('psp', (i, v) => i.spread = +v); live('ps', (i, v) => i.s = +v); live('pfs', (i, v) => i.size = +v);
      $$('[data-c]', props).forEach(b => b.onclick = () => { snap(); its().forEach(i => i.c = b.dataset.c); draw(); drawProps(); });
      $$('[data-p]', props).forEach(b => b.onclick = () => act(b.dataset.p));
    }
    function act(a) {
      if (a === 'all') { sel = data.items.map(i => i.id); }
      if (a === 'del') { snap(); data.items = data.items.filter(i => !sel.includes(i.id)); sel = []; }
      if (a === 'dup') { snap(); const cp = sel.map(get).filter(Boolean).map(i => ({ ...JSON.parse(JSON.stringify(i)), id: uid() })); cp.forEach(i => move(i, 30, 30)); data.items.push(...cp); sel = cp.map(i => i.id); }
      if (a === 'front' || a === 'back') { snap(); const s = data.items.filter(i => sel.includes(i.id)), r = data.items.filter(i => !sel.includes(i.id)); data.items = a === 'front' ? [...r, ...s] : [...s, ...r]; }
      if (a === 'tpl') return saveTpl();
      draw(); drawProps();
    }
    const move = (i, dx, dy) => { i.x += dx; i.y += dy; if (LINES.includes(i.t)) { i.x2 += dx; i.y2 += dy; } };
    function bbox(items) { let a = 1e9, b = 1e9, c = -1e9, d = -1e9; items.forEach(i => { const pts = LINES.includes(i.t) ? [[i.x, i.y], [i.x2, i.y2]] : BOXES.includes(i.t) ? [[i.x, i.y], [i.x + i.w, i.y + i.h]] : [[i.x, i.y]]; pts.forEach(([x, y]) => { a = Math.min(a, x); b = Math.min(b, y); c = Math.max(c, x); d = Math.max(d, y); }); }); return { cx: (a + c) / 2, cy: (b + d) / 2 }; }
    async function saveTpl() {
      const name = $('#tn', props).value.trim(); if (!name) return toast('Donnez un nom au modèle', 1);
      const its = sel.map(get).filter(Boolean), { cx, cy } = bbox(its);
      const items = its.map(i => { const c = JSON.parse(JSON.stringify(i)); move(c, -cx, -cy); return c; });
      try { await saveContent('shapes', { list: [...custom(), { id: uid(), name, by: me().name, items }] }); toast('Modèle enregistré'); drawTpls(); } catch (err) { toast(err.message, 1); }
    }
    function addItems(list) { snap(); const c = center(); const its = list.map(i => { const x = JSON.parse(JSON.stringify(i)); x.id = uid(); move(x, c.x, c.y); return x; }); data.items.push(...its); sel = its.map(i => i.id); draw(); drawProps(); }
    function drawTpls() {
      const all = [...BUILTIN.map(t => ({ ...t, builtin: 1 })), ...custom()];
      $('#tpls', ov).innerHTML = all.map((t, k) => `<div class="tplrow"><button type="button" class="sch-tplb" data-t="${k}"><svg viewBox="-230 -160 460 320">${t.items.map(item).join('')}</svg><span>${X(t.name)}</span></button>${t.builtin ? '' : `<button type="button" class="icon-btn" data-tdel="${t.id}" title="Supprimer ce modèle">${ic('x')}</button>`}</div>`).join('');
      $$('[data-t]', ov).forEach(b => b.onclick = () => addItems(all[+b.dataset.t].items));
      $$('[data-tdel]', ov).forEach(b => b.onclick = async () => { if (!confirm('Supprimer ce modèle pour tout le service ?')) return; try { await saveContent('shapes', { list: custom().filter(t => t.id !== b.dataset.tdel) }); drawTpls(); } catch (err) { toast(err.message, 1); } });
    }

    // palette
    $$('[data-add]', ov).forEach(b => b.onclick = () => { snap(); const c = center(), it = make(b.dataset.add, c.x, c.y); data.items.push(it); sel = [it.id]; draw(); drawProps(); if (it.t === 'text') setTimeout(() => $('#pl', props)?.select(), 0); });
    $$('[data-bg]', ov).forEach(b => b.onclick = () => { snap(); data.bg = b.dataset.bg; draw(); });
    $('#leg', ov).onchange = e => { data.legend = e.target.checked; draw(); };
    $('#bgimg', ov).onchange = async e => { const f = e.target.files[0]; if (!f) return; try { toast('Envoi de l’image…'); const url = await uploadImage(f); snap(); data.img = url; data.imgOp = .85; draw(); $('.sch-op', ov).classList.remove('hide'); $('#bgdel', ov).classList.remove('hide'); } catch (err) { toast(err.message, 1); } };
    $('#bgop', ov).oninput = e => { data.imgOp = +e.target.value; draw(); };
    $('#bgdel', ov).onclick = () => { snap(); delete data.img; draw(); $('#bgdel', ov).classList.add('hide'); $('.sch-op', ov).classList.add('hide'); };

    // canvas
    cv.addEventListener('pointerdown', e => {
      const p = pt(e), hd = e.target.closest('.hd'), g = e.target.closest('[data-id]');
      if (hd && sel.length === 1) { snap(); drag = { h: hd.dataset.h, it: get(sel[0]) }; }
      else if (g) { const id = g.dataset.id; if (e.shiftKey) sel = sel.includes(id) ? sel.filter(x => x !== id) : [...sel, id]; else if (!sel.includes(id)) sel = [id]; snap(); drag = { move: 1, x: p.x, y: p.y, moved: 0 }; drawProps(); }
      else { if (!e.shiftKey) sel = []; drag = { box: 1, x0: p.x, y0: p.y, x1: p.x, y1: p.y, add: e.shiftKey ? [...sel] : [] }; drawProps(); }
      cv.setPointerCapture(e.pointerId); draw();
    });
    cv.addEventListener('pointermove', e => {
      if (!drag) return; const p = pt(e);
      if (drag.move) { const dx = p.x - drag.x, dy = p.y - drag.y; drag.x = p.x; drag.y = p.y; drag.moved = 1; sel.map(get).filter(Boolean).forEach(i => move(i, dx, dy)); }
      else if (drag.box) { drag.x1 = p.x; drag.y1 = p.y; const [a, b, c, d] = [Math.min(drag.x0, p.x), Math.min(drag.y0, p.y), Math.max(drag.x0, p.x), Math.max(drag.y0, p.y)];
        sel = [...new Set([...drag.add, ...data.items.filter(i => { const x = BOXES.includes(i.t) ? i.x + i.w / 2 : LINES.includes(i.t) ? (i.x + i.x2) / 2 : i.x, y = BOXES.includes(i.t) ? i.y + i.h / 2 : LINES.includes(i.t) ? (i.y + i.y2) / 2 : i.y; return x >= a && x <= c && y >= b && y <= d; }).map(i => i.id)])]; }
      else { const it = drag.it;
        if (drag.h === 'p1') { it.x = p.x; it.y = p.y; } if (drag.h === 'p2') { it.x2 = p.x; it.y2 = p.y; }
        if (drag.h === 'wh') { it.w = Math.max(30, p.x - it.x); it.h = Math.max(30, p.y - it.y); }
        if (drag.h === 'rad') it.rad = Math.max(15, Math.hypot(p.x - it.x, p.y - it.y));
        if (drag.h === 'srad') it.rad = Math.max(30, Math.hypot(p.x - it.x, p.y - it.y) / (it.s || 1));
        if (drag.h === 'rot') { let a = Math.atan2(p.y - it.y, p.x - it.x) * 180 / Math.PI; if (!e.altKey) a = Math.round(a / 15) * 15; it.r = a; } }
      draw();
    });
    const end = () => { if (!drag) return; if (drag.move && !drag.moved) undo.pop(); const was = drag; drag = null; draw(); if (was.box || was.h) drawProps(); };
    cv.addEventListener('pointerup', end); cv.addEventListener('pointercancel', end);
    cv.addEventListener('dblclick', e => { const g = e.target.closest('[data-id]'); if (g) { sel = [g.dataset.id]; drawProps(); setTimeout(() => $('#pl', props)?.select(), 0); } });

    const key = e => {
      if (/INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName)) { if (e.key === 'Escape') document.activeElement.blur(); return; }
      const mod = e.ctrlKey || e.metaKey;
      if ((e.key === 'Delete' || e.key === 'Backspace') && sel.length) { e.preventDefault(); act('del'); }
      else if (mod && e.key.toLowerCase() === 'z') { e.preventDefault(); doUndo(); }
      else if (mod && e.key.toLowerCase() === 'y') { e.preventDefault(); doRedo(); }
      else if (mod && e.key.toLowerCase() === 'd' && sel.length) { e.preventDefault(); act('dup'); }
      else if (mod && e.key.toLowerCase() === 'a') { e.preventDefault(); act('all'); }
      else if (e.key.startsWith('Arrow') && sel.length) { e.preventDefault(); snap(); const s = e.shiftKey ? 10 : 2; sel.map(get).filter(Boolean).forEach(i => move(i, e.key === 'ArrowLeft' ? -s : e.key === 'ArrowRight' ? s : 0, e.key === 'ArrowUp' ? -s : e.key === 'ArrowDown' ? s : 0)); draw(); }
      else if (e.key === 'Escape') { sel = []; draw(); drawProps(); }
    };
    const doUndo = () => { if (!undo.length) return; redo.push(JSON.stringify(data)); data = JSON.parse(undo.pop()); sel = sel.filter(get); draw(); drawProps(); };
    const doRedo = () => { if (!redo.length) return; undo.push(JSON.stringify(data)); data = JSON.parse(redo.pop()); draw(); drawProps(); };
    document.addEventListener('keydown', key);
    const close = () => { document.removeEventListener('keydown', key); ov.remove(); document.body.classList.remove('noscroll'); };
    $('[data-a="undo"]', ov).onclick = doUndo; $('[data-a="redo"]', ov).onclick = doRedo;
    $('[data-a="cancel"]', ov).onclick = () => { if (undo.length && !confirm('Fermer sans enregistrer les modifications ?')) return; close(); };
    $('[data-a="save"]', ov).onclick = () => { data.title = $('.sch-title', ov).value.trim(); sel = []; close(); onSave(data); };
    draw(); drawProps(); drawTpls();
  }

  window.SCHEMA = { render, open, W, H };
})();

// ---------- envoi d’image (compressée dans le navigateur) ----------
async function uploadImage(file) {
  if (!/^image\//.test(file.type)) throw new Error('Ce fichier n’est pas une image');
  let blob = file, type = file.type;
  if (type !== 'image/gif') {
    const img = await createImageBitmap(file), max = 1800, k = Math.min(1, max / Math.max(img.width, img.height));
    const c = document.createElement('canvas'); c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
    c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
    type = type === 'image/png' && file.size < 1.5e6 ? 'image/png' : 'image/jpeg';
    blob = await new Promise(r => c.toBlob(r, type, .86));
  }
  if (blob.size > 4.4e6) throw new Error('Image trop lourde, même après compression');
  const r = await fetch('/api/img', { method: 'POST', headers: { 'Content-Type': type, 'x-usms-token': S.get().code }, body: blob });
  const j = await r.json().catch(() => ({ error: `Erreur ${r.status}` }));
  if (!r.ok || j.error) throw new Error(j.error || `Erreur ${r.status}`);
  return j.url;
}
