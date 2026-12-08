const SB_URL = 'https://yaazmbwbaxvztfaoyglg.supabase.co';
const SB_KEY = 'sb_publishable_nomFrGKGiXLAvc0O5n-zUw_gyoIkXfN';
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const app = $('#app');
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const ic = n => `<i class="ti ti-${n}"></i>`;

const SIG_FONTS = [
  ['Great Vibes', 54], ['Allura', 58], ['Mrs Saint Delafield', 62], ['Alex Brush', 54], ['Parisienne', 46],
  ['Sacramento', 58], ['Herr Von Muellerhoff', 66], ['Monsieur La Doulaise', 58], ['Dancing Script', 46], ['Homemade Apple', 34],
];

// ---------- session ----------
const S = {
  get() { try { const v = JSON.parse(localStorage.getItem('usms-session2') || 'null'); return v && v.code ? { ...v, name: v.agent?.name || '' } : null; } catch { return null; } },
  set(v) { try { localStorage.setItem('usms-session2', JSON.stringify({ code: v.code, agent: v.agent })); } catch {} },
  clear() { try { localStorage.removeItem('usms-session2'); } catch {} },
};
async function rpc(fn, args) {
  const r = await fetch(`${SB_URL}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json' }, body: JSON.stringify(args) });
  const j = await r.json().catch(() => null);
  if (!r.ok) throw new Error((j && (j.message || j.hint)) || `Erreur ${r.status}`);
  return j;
}
function toast(msg, bad) {
  const t = document.createElement('div'); t.className = 'toast' + (bad ? ' bad' : ''); t.innerHTML = ic(bad ? 'alert-circle' : 'check') + esc(msg);
  document.body.appendChild(t); requestAnimationFrame(() => t.classList.add('show')); setTimeout(() => { t.classList.remove('show'); setTimeout(() => t.remove(), 300); }, 3200);
}
const MONTHS = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
const fmtDT = v => { if (!v) return ''; const d = new Date(v); if (isNaN(d)) return v; return d.toLocaleDateString('fr-FR') + ' à ' + d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }); };
const fmtD = v => { if (!v) return ''; const d = new Date(v + 'T00:00'); return isNaN(d) ? v : d.toLocaleDateString('fr-FR'); };
const fmtLong = v => { const d = new Date(v); return `${d.getDate()} ${MONTHS[d.getMonth()]} ${d.getFullYear()}`; };
const signLink = token => `${location.origin}${location.pathname}#/s/${token}`;
const copy = async (txt, el, msg = 'Lien copié') => { try { await navigator.clipboard.writeText(txt); toast(msg); } catch { if (el) { el.select(); } toast('Copiez avec Ctrl+C'); } };

// ---------- layout ----------
const GRADES = ['', 'Deputy Marshal Probationary', 'Deputy US Marshal', 'Supervisory Deputy US Marshal', 'Chief Deputy US Marshal', 'US Marshal'];
const me = () => S.get()?.agent || {};
const can = (min, fto) => { const a = me(); return !!(a.is_admin || a.grade >= min || (fto && a.is_fto)); };
function shell(inner, active) {
  const a = me(), pill = (h, k, i, l) => `<a href="${h}" class="pill-nav ${active === k ? 'on' : ''}"${active === k ? ' aria-current="page"' : ''}>${ic(i)}<span>${l}</span></a>`;
  return `<a class="skip" href="#main" onclick="event.preventDefault();document.getElementById('main').focus()">Aller au contenu</a><header class="top"><a class="brand" href="#/"><img src="seal.png" alt=""><span><b>USMS</b></span></a>
    <nav aria-label="Navigation principale">${pill('#/', 'home', 'layout-dashboard', 'Accueil')}${pill('#/registre', 'reg', 'files', 'Documents')}${pill('#/operations', 'ops', 'shield-check', 'Opérations')}${pill('#/carte', 'map', 'map-2', 'Carte')}${pill('#/effectif', 'eff', 'users', 'Effectif')}${pill('#/formation', 'for', 'school', 'Formation')}${can(3, true) ? pill('#/recrutement', 'rec', 'user-plus', 'Recrutement') : ''}${pill('#/bibliotheque', 'lib', 'books', 'Bibliothèque')}</nav>
    <div class="user"><a class="ulink" href="#/compte" title="Mon compte"><span class="avatar">${esc((a.name || '?').trim()[0] || '?')}</span><span class="uname">${esc(a.name || '')}<small>${esc(GRADES[a.grade] || '')}</small></span></a>
      ${a.is_admin ? `<a class="icon-btn" href="#/parametres" title="Paramètres" aria-label="Paramètres">${ic('settings')}</a>` : ''}<button class="icon-btn" id="logout" title="Déconnexion" aria-label="Déconnexion">${ic('logout')}</button></div>
  </header><main id="main" tabindex="-1">${inner}</main>`;
}
function bindShell() { const b = $('#logout'); if (b) b.onclick = async () => { rpc('logout', { p_token: S.get()?.code }).catch(() => {}); S.clear(); location.hash = '#/connexion'; route(); }; }
const statusPill = r => r.status === 'signe' ? `<span class="status ok">${ic('circle-check')}Signé</span>` : `<span class="status wait">${ic('clock')}${r.total ? `${r.signed}/${r.total} signés` : 'En attente'}</span>`;
const docIcon = t => `<span class="dicon">${ic(DOCS[t]?.icon || 'file-text')}</span>`;

// ---------- connexion ----------
function viewLogin(params = new URLSearchParams()) {
  if (params.get('token')) { const t = params.get('token'); rpc('me', { p_token: t }).then(a => { if (a) { S.set({ code: t, agent: a }); location.hash = '#/'; } else toast('Session invalide', 1); }); return; }
  app.innerHTML = `<div class="login"><div class="login-side" style="background-image:url(hero.jpg)"><div><img src="seal.png" alt=""><h1>United States Marshals Service</h1><p>District de San Andreas · Intranet du service</p></div></div>
    <form class="login-form" id="f"><h2>Connexion</h2><p class="muted">Accès réservé aux agents du service.</p>
      ${params.get('err') ? `<p class="alert">${ic('alert-circle')}${esc(params.get('err'))}</p>` : ''}
      <a class="btn discord" href="/api/discord?mode=login">${ic('brand-discord')}Se connecter avec Discord</a>
      <div class="sep"><span>ou</span></div>
      <label>Identifiant<input name="u" required autocomplete="username" placeholder="prenom.nom"></label>
      <label>Mot de passe<input name="p" type="password" required autocomplete="current-password"></label>
      <button class="btn primary">${ic('login-2')}Se connecter</button>
      <p class="muted small">Pas de compte ? Demandez-le au Chief Deputy ou à l’US Marshal. Les personnes qui doivent signer un document ou passer un test reçoivent un lien direct.</p></form></div>`;
  $('#f').onsubmit = async e => {
    e.preventDefault(); const fd = new FormData(e.target), b = e.target.querySelector('.primary'); b.disabled = true;
    try { const r = await rpc('login', { p_username: fd.get('u'), p_password: fd.get('p') }); S.set({ code: r.token, agent: r.agent }); checked = true; if (location.hash === '#/') route(); else location.hash = '#/'; }
    catch (err) { toast(err.message, 1); b.disabled = false; }
  };
}
function viewChangePw(forced) {
  app.innerHTML = (forced ? '' : '') + shell(`<div class="page-head"><div><h1>${forced ? 'Choisissez votre mot de passe' : 'Mon compte'}</h1><p class="muted">${forced ? 'Première connexion : remplacez le mot de passe provisoire.' : esc(GRADES[me().grade] || '')}</p></div></div>
    <div class="cols"><form class="panel" id="pw"><div class="panel-head"><h2>${ic('key')}Mot de passe</h2></div>
      ${forced ? '' : '<label>Mot de passe actuel<input name="old" type="password" required></label>'}
      <label class="mt">Nouveau mot de passe (8 caractères minimum)<input name="nw" type="password" minlength="8" required autocomplete="new-password"></label>
      <label class="mt">Confirmer<input name="nw2" type="password" minlength="8" required autocomplete="new-password"></label>
      <button class="btn primary mt">Enregistrer</button></form>
      ${forced ? '' : `<section class="panel"><div class="panel-head"><h2>${ic('brand-discord')}Discord</h2></div>
        ${me().discord_id ? `<p>Compte lié : <b>${esc(me().discord_name || me().discord_id)}</b>. Vous pouvez vous connecter avec Discord.</p><button class="btn ghost" id="unlink">Délier Discord</button>`
          : `<p class="muted">Liez votre compte Discord pour vous connecter en un clic.</p><a class="btn discord" href="/api/discord?mode=link&token=${encodeURIComponent(S.get().code)}">${ic('brand-discord')}Lier mon Discord</a>`}
        <dl class="idgrid mt"><div><dt>Identifiant</dt><dd>${esc(me().username)}</dd></div><div><dt>Matricule</dt><dd>${esc(me().matricule || '—')}</dd></div></dl></section>`}</div>`, 'acc');
  bindShell();
  $('#pw').onsubmit = async e => { e.preventDefault(); const fd = new FormData(e.target);
    if (fd.get('nw') !== fd.get('nw2')) return toast('Les deux mots de passe sont différents', 1);
    try { await rpc('change_password', { p_token: S.get().code, p_old: fd.get('old') || '', p_new: fd.get('nw') }); await refreshMe(); toast('Mot de passe enregistré'); location.hash = '#/'; route(); } catch (err) { toast(err.message, 1); } };
  if ($('#unlink')) $('#unlink').onclick = async () => { await rpc('discord_unlink', { p_token: S.get().code }); await refreshMe(); viewChangePw(false); };
}
async function refreshMe() { const s = S.get(); if (!s) return null; const a = await rpc('me', { p_token: s.code }).catch(() => null); if (!a) { S.clear(); return null; } S.set({ code: s.code, agent: a }); return a; }

// ---------- tableau de bord ----------
async function viewHome() {
  const me = S.get().name;
  app.innerHTML = shell(`<div class="page-head"><div><h1>Bonjour, ${esc(me.split(/[—,-]/)[0].trim())}</h1><p class="muted">${fmtLong(new Date())}</p></div><a class="btn primary" href="#/nouveau">${ic('plus')}Nouveau document</a></div>
    <div class="stats" id="stats">${['Documents', 'En attente de signature', 'Signés', 'Ce mois-ci'].map(l => `<div class="stat"><span>${l}</span><b>—</b></div>`).join('')}</div>
    <div class="cols"><section class="panel"><div class="panel-head"><h2>${ic('clock')}À faire signer</h2><a href="#/registre?f=wait" class="link">Tout voir</a></div><div id="pending" class="list"><p class="muted pad">Chargement…</p></div></section>
      <section class="panel"><div class="panel-head"><h2>${ic('bolt')}Création rapide</h2></div><div class="quick">${Object.entries(DOCS).map(([k, d]) => `<a href="#/nouveau/${k}">${ic(d.icon)}<span>${esc(d.name)}</span></a>`).join('')}</div></section></div>
    <section class="panel"><div class="panel-head"><h2>${ic('history')}Derniers documents</h2><a href="#/registre" class="link">Registre complet</a></div><div id="recent" class="list"></div></section>`, 'home');
  bindShell();
  try {
    const rows = (await rpc('list_documents', { p_code: S.get().code, p_search: null })).filter(r => !isExo(r));
    const now = new Date(), month = rows.filter(r => { const d = new Date(r.created_at); return d.getMonth() === now.getMonth() && d.getFullYear() === now.getFullYear(); });
    const wait = rows.filter(r => r.status !== 'signe');
    $$('.stat b').forEach((b, i) => b.textContent = [rows.length, wait.length, rows.length - wait.length, month.length][i]);
    $('#pending').innerHTML = wait.length ? wait.slice(0, 6).map(rowHTML).join('') : `<p class="muted pad">${ic('circle-check')} Rien en attente.</p>`;
    $('#recent').innerHTML = rows.length ? rows.slice(0, 8).map(rowHTML).join('') : `<div class="empty">${ic('file-off')}<p>Aucun document pour l’instant.</p><a class="btn primary" href="#/nouveau">${ic('plus')}Créer le premier</a></div>`;
  } catch (err) { if (/Session/.test(err.message)) { S.clear(); return route(); } toast(err.message, 1); }
}
const isExo = r => /^Exercice — /.test(r.title || '');
const rowHTML = r => `<a class="row" href="#/doc/${r.id}">${docIcon(r.type)}<div class="rmain"><b>${esc(DOCS[r.type]?.name || r.type)}</b><span>${esc(r.title)}</span></div>
  <span class="ref">${esc(r.ref)}</span><span class="rmeta">${esc(r.author)}<br>${fmtDT(r.created_at)}</span>${statusPill(r)}</a>`;

// ---------- registre ----------
async function viewRegistry(params) {
  let filter = params.get('f') || 'all', fam = 'all', rows = [];
  app.innerHTML = shell(`<div class="page-head"><div><h1>Registre</h1><p class="muted">Tous les documents du service.</p></div><a class="btn primary" href="#/nouveau">${ic('plus')}Nouveau document</a></div>
    <div class="toolbar"><div class="search">${ic('search')}<input id="q" placeholder="Référence, nom, lieu…"></div>
      <div class="chips" id="chips">${[['all', 'Tous'], ['wait', 'En attente'], ['ok', 'Signés'], ['exo', 'Exercices']].map(([k, l]) => `<button data-f="${k}" class="chip ${k === filter ? 'on' : ''}">${l}</button>`).join('')}</div>
      <select id="fam"><option value="all">Toutes les catégories</option>${FAMILIES.map(f => `<option value="${f.id}">${esc(f.name)}</option>`).join('')}</select></div>
    <section class="panel"><div id="list" class="list"><p class="muted pad">Chargement…</p></div></section>`, 'reg');
  bindShell();
  const draw = () => {
    const v = rows.filter(r => (filter === 'exo' ? isExo(r) : !isExo(r) && (filter === 'all' || (filter === 'ok') === (r.status === 'signe'))) && (fam === 'all' || DOCS[r.type]?.family === fam));
    $('#list').innerHTML = v.length ? v.map(rowHTML).join('') : `<div class="empty">${ic('search-off')}<p>Aucun document.</p></div>`;
  };
  const load = async q => { try { rows = await rpc('list_documents', { p_code: S.get().code, p_search: q || null }); draw(); } catch (err) { if (/Session/.test(err.message)) { S.clear(); return route(); } toast(err.message, 1); } };
  $$('#chips .chip').forEach(b => b.onclick = () => { filter = b.dataset.f; $$('#chips .chip').forEach(x => x.classList.toggle('on', x === b)); draw(); });
  $('#fam').onchange = e => { fam = e.target.value; draw(); };
  let t; $('#q').oninput = e => { clearTimeout(t); t = setTimeout(() => load(e.target.value.trim()), 300); };
  load();
}

// ---------- choix ----------
function viewPicker() {
  app.innerHTML = shell(`<div class="page-head"><div><h1>Nouveau document</h1><p class="muted">Choisissez le type de document.</p></div></div>
    ${FAMILIES.map(f => `<section class="fam"><h2>${ic(f.icon)}${esc(f.name)}</h2><div class="tiles">
      ${Object.entries(DOCS).filter(([, d]) => d.family === f.id).map(([k, d]) => `<a class="tile" href="#/nouveau/${k}">${docIcon(k)}<div><b>${esc(d.name)}</b><span>${esc(d.intro)}</span></div>${ic('chevron-right')}</a>`).join('')}
    </div></section>`).join('')}`, 'new');
  bindShell();
}

// ---------- formulaire ----------
function fieldHTML(f) {
  const req = f.req ? ' required' : '', star = f.req ? '<em>*</em>' : '', ph = f.ph ? ` placeholder="${esc(f.ph)}"` : '';
  switch (f.t) {
    case 'textarea': return `<label class="full">${esc(f.l)}${star}<textarea name="${f.k}" rows="${f.big ? 5 : 2}"${req}${ph}></textarea></label>`;
    case 'select': return `<label>${esc(f.l)}${star}<select name="${f.k}"${req}><option value="">—</option>${f.opts.map(o => `<option>${esc(o)}</option>`).join('')}</select></label>`;
    case 'check': return `<label class="check full"><input type="checkbox" name="${f.k}"${req}><span>${esc(f.l)}${star}</span></label>`;
    case 'date': return `<label>${esc(f.l)}${star}<input type="date" name="${f.k}"${req}></label>`;
    case 'time': return `<label>${esc(f.l)}${star}<input type="time" name="${f.k}"${req}></label>`;
    case 'datetime': return `<label>${esc(f.l)}${star}<input type="datetime-local" name="${f.k}"${req}></label>`;
    case 'rows': return `<div class="full rows" data-k="${f.k}"><div class="rl">${esc(f.l)}${star}</div><div class="rbody"></div>
      <button type="button" class="btn ghost sm addrow">${ic('plus')}Ajouter une ligne</button></div>`;
    default: return `<label>${esc(f.l)}${star}<input name="${f.k}"${req}${ph}></label>`;
  }
}
function addRow(box, cols) {
  const r = document.createElement('div'); r.className = 'rline'; r.style.gridTemplateColumns = `repeat(${cols.length}, 1fr) 32px`;
  r.innerHTML = cols.map(c => `<input placeholder="${esc(c)}">`).join('') + `<button type="button" class="icon-btn" title="Supprimer">${ic('x')}</button>`;
  r.querySelector('button').onclick = () => r.remove(); box.querySelector('.rbody').appendChild(r);
}
function collect(def, form) {
  const data = {}, flat = [];
  for (const f of def.sections.flatMap(s => s.f)) {
    if (f.t === 'check') { data[f.k] = form.elements[f.k].checked; if (data[f.k]) flat.push({ label: f.l, value: 'oui' }); }
    else if (f.t === 'rows') {
      data[f.k] = $$(`.rows[data-k="${f.k}"] .rline`).map(l => $$('input', l).map(i => i.value.trim())).filter(r => r.some(Boolean));
      data[f.k].forEach(r => flat.push({ label: f.l, value: f.cols.map((c, i) => r[i] ? `${c} : ${r[i]}` : '').filter(Boolean).join(' ; ') }));
    } else { data[f.k] = form.elements[f.k].value.trim(); if (data[f.k]) flat.push({ label: f.l, value: f.t === 'datetime' ? fmtDT(data[f.k]) : f.t === 'date' ? fmtD(data[f.k]) : data[f.k] }); }
  }
  return { data, flat };
}
function viewForm(type) {
  const def = DOCS[type]; if (!def) return viewPicker();
  const me = S.get().name;
  app.innerHTML = shell(`<a class="back" href="#/nouveau">${ic('arrow-left')}Retour</a>
    <div class="page-head"><div><h1>${docIcon(type)}${esc(def.name)}</h1><p class="muted">${esc(def.intro)}</p></div></div>
    <form id="f" class="formgrid">
      <div class="formmain">${def.sections.map((s, i) => `<section class="panel"><div class="panel-head"><h2><span class="num">${i + 1}</span>${esc(s.n)}</h2></div><div class="fields">${s.f.map(fieldHTML).join('')}</div></section>`).join('')}
        <section class="panel"><div class="panel-head"><h2><span class="num">${def.sections.length + 1}</span>Annexes : schémas et photos</h2><div class="row-btns"><button type="button" class="btn sm" id="ax-s">${ic('vector-triangle')}Schéma</button><label class="btn sm">${ic('photo')}Photo<input type="file" accept="image/*" multiple hidden id="ax-p"></label></div></div><div class="annex" id="annex"><p class="muted small">Facultatif : plan des lieux, positions, photos des saisies…</p></div></section></div>
      <aside class="formside">
        <section class="panel"><div class="panel-head"><h2>${ic('sparkles')}Rédaction</h2></div>
          <label>Notes de l’agent<textarea id="notes" rows="4" placeholder="Ce qui s’est passé, en vrac : l’IA s’en sert pour rédiger."></textarea></label>
          <button type="button" class="btn ai" id="ai">${ic('wand')}Rédiger avec l’IA</button>
          <label class="mt">Texte du document<textarea id="redac" rows="12" placeholder="Le texte rédigé apparaît ici. Vous pouvez le modifier, ou l’écrire vous-même."></textarea></label>
        </section>
        <section class="panel"><div class="panel-head"><h2>${ic('signature')}Signataires</h2></div><p class="muted small">Chaque signataire reçoit un lien personnel.</p>
          ${def.signers.map((s, i) => `<div class="signer"><span>${esc(s.role)}</span><input data-i="${i}" placeholder="Nom (facultatif)" value="${s.self ? esc(me) : ''}">
            ${/facultatif/.test(s.role) ? `<label class="check"><input type="checkbox" data-skip="${i}"><span>Pas de signature</span></label>` : ''}</div>`).join('')}
        </section>
        <button class="btn primary block" id="go">${ic('file-check')}Générer le document</button>
      </aside></form>`, 'new');
  bindShell();
  def.sections.flatMap(s => s.f).filter(f => f.t === 'rows').forEach(f => { const box = $(`.rows[data-k="${f.k}"]`); box.querySelector('.addrow').onclick = () => addRow(box, f.cols); addRow(box, f.cols); });
  const form = $('#f');
  let pre = null; try { pre = JSON.parse(sessionStorage.getItem('prefill') || 'null'); sessionStorage.removeItem('prefill'); } catch {}
  if (pre && pre.type === type) Object.entries(pre.data || {}).forEach(([k, v]) => { if (form.elements[k] && v) form.elements[k].value = v; });
  let annex = (pre && pre.type === type && pre.schemas || []).map(d => ({ k: 's', d }));
  const drawAnnex = () => { $('#annex').innerHTML = annex.length ? annex.map((a, i) => `<div class="axc">${a.k === 's' ? `<button type="button" class="axv" data-ae="${i}">${SCHEMA.render(a.d)}</button>` : `<img src="${esc(a.url)}" alt="">`}<input data-ac="${i}" value="${esc(a.k === 's' ? a.d.title || '' : a.cap || '')}" placeholder="Légende"><button type="button" class="icon-btn" data-ad="${i}">${ic('trash')}</button></div>`).join('') : '<p class="muted small">Facultatif : plan des lieux, positions, photos des saisies…</p>';
    $$('[data-ae]').forEach(b => b.onclick = () => SCHEMA.open(annex[+b.dataset.ae].d, d => { annex[+b.dataset.ae].d = d; drawAnnex(); }));
    $$('[data-ad]').forEach(b => b.onclick = () => { annex.splice(+b.dataset.ad, 1); drawAnnex(); });
    $$('[data-ac]').forEach(b => b.oninput = () => { const a = annex[+b.dataset.ac]; if (a.k === 's') a.d.title = b.value; else a.cap = b.value; }); };
  drawAnnex();
  $('#ax-s').onclick = () => SCHEMA.open(null, d => { annex.push({ k: 's', d }); drawAnnex(); });
  $('#ax-p').onchange = async e => { for (const fl of e.target.files) { try { toast('Envoi de la photo…'); annex.push({ k: 'p', url: await uploadImage(fl), cap: '' }); drawAnnex(); } catch (err) { toast(err.message, 1); } } e.target.value = ''; };
  const exo = pre && pre.type === type && pre.exercise ? pre.situation || 'Exercice' : null;
  if (exo) form.insertAdjacentHTML('beforebegin', `<div class="exo-banner">${ic('school')}<div><b>Mode exercice</b><span>${esc(exo)} · le document est classé à part dans le registre et ne prend pas de numéro officiel.</span></div></div>`);
  $('#ai').onclick = async () => {
    const { flat } = collect(def, form), notes = $('#notes').value.trim();
    if (!flat.length && !notes) return toast('Remplissez au moins quelques champs ou des notes', 1);
    const b = $('#ai'); b.disabled = true; b.innerHTML = `${ic('loader-2 spin')}Rédaction en cours…`;
    try {
      const r = await fetch('/api/redige', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ code: S.get().code, docName: def.name, author: me, fields: flat, notes }) });
      const j = await r.json().catch(() => ({ error: `Erreur ${r.status}` }));
      if (!r.ok || j.error) throw new Error(j.error || `Erreur ${r.status}`);
      $('#redac').value = j.text; toast('Texte rédigé : relisez-le avant de générer');
    } catch (err) { toast(err.message, 1); }
    b.disabled = false; b.innerHTML = `${ic('wand')}Rédiger à nouveau`;
  };
  form.onsubmit = async e => {
    e.preventDefault();
    const { data } = collect(def, form);
    for (const f of def.sections.flatMap(s => s.f)) if (f.t === 'rows' && f.req && !data[f.k].length) return toast(`« ${f.l} » : ajoutez au moins une ligne`, 1);
    data._redaction = $('#redac').value.trim(); data._notes = $('#notes').value.trim();
    if (exo) { data._exercice = true; data._situation = exo; }
    if (annex.length) data._annexes = annex;
    const signers = def.signers.map((s, i) => ({ role: s.role, name: $(`[data-i="${i}"]`).value.trim(), skip: $(`[data-skip="${i}"]`)?.checked })).filter(s => !s.skip).map(({ role, name }) => ({ role, name }));
    const btn = $('#go'); btn.disabled = true;
    try {
      const doc = await rpc('create_document', { p_code: S.get().code, p_type: type, p_prefix: (exo ? 'EX' : '') + def.prefix, p_title: (exo ? 'Exercice — ' : '') + def.title(data), p_data: data, p_author: me, p_signers: signers });
      if (pre && pre.op_id) await rpc('op_save', { p_token: S.get().code, p_op: { id: pre.op_id, document_id: doc.id, status: 'terminee' } }).catch(() => {});
      toast(`Document ${doc.ref} créé`); location.hash = `#/doc/${doc.id}`;
    } catch (err) { toast(err.message, 1); btn.disabled = false; }
  };
}

// ---------- rendu officiel (prose) ----------
function proseHTML(text) {
  return text.split(/\n{2,}|\n(?=## )/).map(b => b.trim()).filter(Boolean).map(b => b.startsWith('## ')
    ? `<h3>${esc(b.slice(3).split('\n')[0])}</h3>${b.includes('\n') ? `<p>${esc(b.split('\n').slice(1).join(' '))}</p>` : ''}`
    : `<p>${esc(b).replace(/\n/g, '<br>')}</p>`).join('');
}
function fallbackProse(def, d) {
  return def.sections.map(s => {
    const parts = s.f.map(f => {
      const v = d[f.k];
      if (f.t === 'rows') return v?.length ? `${f.l} : ${v.map(r => f.cols.map((c, i) => r[i]).filter(Boolean).join(', ')).join(' ; ')}` : '';
      if (f.t === 'check') return v ? f.l : '';
      if (!v) return '';
      return `${f.l} : ${f.t === 'datetime' ? fmtDT(v) : f.t === 'date' ? fmtD(v) : v}`;
    }).filter(Boolean);
    return parts.length ? `<h3>${esc(s.n)}</h3><p>${parts.map(x => esc(x)).join('. ').replace(/\n/g, ' ')}.</p>` : '';
  }).join('');
}
function renderOfficial(doc) {
  const def = DOCS[doc.type] || { name: doc.type, sections: [] }, d = doc.data || {}, sigs = doc.signatures || [];
  return `<article class="paper">
    <header class="ph"><img src="seal.png" alt=""><div class="pht"><b>United States Marshals Service</b><span>District de San Andreas</span></div>
      <div class="phr"><span class="cls">Diffusion restreinte</span><b>${esc(doc.ref)}</b></div></header>
    <h2 class="pt">${esc(def.name)}</h2>
    <p class="pm">Établi le ${fmtLong(doc.created_at)} par ${esc(doc.author)}</p>
    <div class="prose">${d._redaction ? proseHTML(d._redaction) : fallbackProse(def, d)}</div>
    ${(d._annexes || []).length ? `<div class="annexes"><h3>Annexes</h3>${d._annexes.map((a, i) => `<figure class="fig l">${a.k === 's' ? SCHEMA.render(a.d) : `<img src="${esc(/^\/api\/img\//.test(a.url) ? a.url : '')}" alt="">`}<figcaption>Annexe ${i + 1}${(a.k === 's' ? a.d.title : a.cap) ? ' — ' + esc(a.k === 's' ? a.d.title : a.cap) : ''}</figcaption></figure>`).join('')}</div>` : ''}
    ${def.footer ? `<p class="certif">${esc(def.footer)}</p>` : ''}${def.certif ? `<p class="certif">${esc(def.certif)}</p>` : ''}
    ${sigs.length ? `<div class="sigs">${sigs.map(s => `<div class="sig"><span class="role">${esc(s.role)}</span>
      <div class="img">${s.image ? `<img src="${s.image}" alt="Signature">` : '<span>En attente</span>'}</div>
      <b>${esc(s.signer_name || '')}</b><small>${s.signed_at ? 'Signé le ' + fmtDT(s.signed_at) : ''}</small></div>`).join('')}</div>` : ''}
    <footer class="pf"><span>${esc(doc.ref)}</span><span>Diffusion restreinte — usage interne USMS</span></footer></article>`;
}

async function viewDoc(id) {
  app.innerHTML = shell('<p class="muted">Chargement…</p>', 'reg'); bindShell();
  const H0 = location.hash; let doc; try { doc = await rpc('get_document', { p_code: S.get().code, p_id: id }); } catch (err) { return toast(err.message, 1); }
  if (location.hash !== H0) return;
  if (!doc) { $('main').innerHTML = '<p>Document introuvable.</p>'; return; }
  const pending = doc.signatures.filter(s => !s.signed_at);
  $('main').innerHTML = `<a class="back noprint" href="#/registre">${ic('arrow-left')}Registre</a><div class="docgrid">${renderOfficial(doc)}
    <aside class="noprint docside">
      <section class="panel"><div class="panel-head"><h2>${docIcon(doc.type)}${esc(doc.ref)}</h2></div>${statusPill({ ...doc, signed: doc.signatures.length - pending.length, total: doc.signatures.length })}
        <div class="actions-v"><button class="btn primary" id="print">${ic('printer')}Imprimer / PDF</button><button class="btn ghost danger" id="del">${ic('trash')}Supprimer</button></div></section>
      ${pending.length ? `<section class="panel"><div class="panel-head"><h2>${ic('link')}Liens de signature</h2></div><p class="muted small">Envoyez à chaque signataire son lien personnel.</p>
        ${pending.map(s => `<div class="lk"><b>${esc(s.role)}</b>${s.signer_name ? `<span class="muted small">${esc(s.signer_name)}</span>` : ''}<div class="lkrow"><input readonly value="${esc(signLink(s.token))}">
          <button class="icon-btn" data-copy="${esc(signLink(s.token))}" title="Copier">${ic('copy')}</button><a class="icon-btn" href="#/s/${s.token}" title="Signer ici">${ic('pencil')}</a></div></div>`).join('')}</section>` : ''}
    </aside></div>`;
  $('#print').onclick = () => window.print();
  $('#del').onclick = async () => { if (!confirm(`Supprimer définitivement ${doc.ref} ?`)) return; try { await rpc('delete_document', { p_code: S.get().code, p_id: id }); toast('Document supprimé'); location.hash = '#/registre'; } catch (err) { toast(err.message, 1); } };
  $$('[data-copy]').forEach(b => b.onclick = () => copy(b.dataset.copy, b.previousElementSibling));
}

// ---------- signature ----------
const sigName = n => (n || '').split(/\s+[—–-]\s+|,/)[0].trim();
function sigCanvas(name, font, size) {
  const c = document.createElement('canvas'); c.width = 600; c.height = 180; const x = c.getContext('2d');
  let s = size * 1.6; x.font = `${s}px "${font}"`;
  while (x.measureText(name).width > 540 && s > 20) { s -= 2; x.font = `${s}px "${font}"`; }
  x.fillStyle = '#14254A'; x.textBaseline = 'middle'; x.fillText(name, 30, 95); return c;
}
async function viewSign(token) {
  app.innerHTML = `<div class="signpage"><p class="muted">Chargement…</p></div>`;
  let doc; try { doc = await rpc('get_by_token', { p_token: token }); } catch (err) { app.innerHTML = `<div class="signpage"><p>${esc(err.message)}</p></div>`; return; }
  if (!doc) { app.innerHTML = `<div class="signpage"><div class="panel narrow"><h2>Lien invalide</h2><p>Ce lien n’existe pas ou le document a été supprimé.</p></div></div>`; return; }
  const me = doc.signatures.find(s => s.id === doc.me), def = DOCS[doc.type] || {};
  if (me.signed_at) {
    app.innerHTML = `<div class="signpage"><div class="panel narrow done noprint">${ic('circle-check')}<div><h2>Document signé</h2><p>Signé en tant que <b>${esc(me.role)}</b> le ${fmtDT(me.signed_at)}.</p></div><button class="btn ghost" onclick="print()">${ic('printer')}Imprimer</button></div>${renderOfficial(doc)}</div>`; return;
  }
  app.innerHTML = `<div class="signpage"><div class="docgrid">${renderOfficial(doc)}
    <aside class="docside noprint"><section class="panel signbox"><div class="panel-head"><h2>${ic('signature')}Signer ce document</h2></div>
      <p class="small">Vous signez en tant que <b>${esc(me.role)}</b>.</p>
      <label>Nom et prénom<input id="nm" value="${esc(sigName(me.signer_name))}" placeholder="Votre nom"></label>
      <div class="tabs"><button class="tab on" data-t="pick">${ic('typography')}Choisir</button><button class="tab" data-t="draw">${ic('writing')}Dessiner</button></div>
      <div id="pick" class="sigpick"></div>
      <div id="draw" class="padwrap" hidden><canvas id="pad"></canvas><button type="button" class="link" id="clr">Effacer</button></div>
      <label class="check"><input type="checkbox" id="ok"><span>${esc(def.certif || 'J’ai lu le document et je le signe en connaissance de cause.')}</span></label>
      <button class="btn primary block" id="go">${ic('check')}Signer</button></section></aside></div></div>`;
  let mode = 'pick', chosen = 0, dirty = false;
  const renderPicks = async () => {
    const name = sigName($('#nm').value) || 'Votre nom';
    await Promise.all(SIG_FONTS.map(([f]) => document.fonts.load(`40px "${f}"`).catch(() => {})));
    $('#pick').innerHTML = SIG_FONTS.map(([f, s], i) => `<button type="button" class="sigopt ${i === chosen ? 'on' : ''}" data-i="${i}" style="font-family:'${f}';font-size:${s * 0.62}px">${esc(name)}</button>`).join('');
    $$('.sigopt').forEach(b => b.onclick = () => { chosen = +b.dataset.i; $$('.sigopt').forEach(x => x.classList.toggle('on', x === b)); });
  };
  renderPicks(); let t; $('#nm').oninput = () => { clearTimeout(t); t = setTimeout(renderPicks, 200); };
  $$('.tab').forEach(b => b.onclick = () => { mode = b.dataset.t; $$('.tab').forEach(x => x.classList.toggle('on', x === b)); $('#pick').hidden = mode !== 'pick'; $('#draw').hidden = mode !== 'draw'; if (mode === 'draw') size(); });
  const cv = $('#pad'), ctx = cv.getContext('2d'); let drawing = false, last;
  const size = () => { const r = cv.getBoundingClientRect(), dpr = window.devicePixelRatio || 1; cv.width = r.width * dpr; cv.height = r.height * dpr; ctx.scale(dpr, dpr); ctx.lineWidth = 2.4; ctx.lineCap = ctx.lineJoin = 'round'; ctx.strokeStyle = '#14254A'; dirty = false; };
  const pos = e => { const r = cv.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
  cv.addEventListener('pointerdown', e => { drawing = true; last = pos(e); cv.setPointerCapture(e.pointerId); });
  cv.addEventListener('pointermove', e => { if (!drawing) return; const p = pos(e); ctx.beginPath(); ctx.moveTo(...last); ctx.lineTo(...p); ctx.stroke(); last = p; dirty = true; });
  ['pointerup', 'pointercancel'].forEach(ev => cv.addEventListener(ev, () => drawing = false));
  $('#clr').onclick = () => { ctx.clearRect(0, 0, cv.width, cv.height); dirty = false; };
  $('#go').onclick = async () => {
    const name = $('#nm').value.trim();
    if (name.length < 2) return toast('Indiquez votre nom', 1);
    if (mode === 'draw' && !dirty) return toast('Signez dans le cadre', 1);
    if (!$('#ok').checked) return toast('Cochez la case de certification', 1);
    let img;
    if (mode === 'pick') { const [f, s] = SIG_FONTS[chosen]; await document.fonts.load(`40px "${f}"`); img = sigCanvas(sigName(name), f, s).toDataURL('image/png'); }
    else { const out = document.createElement('canvas'); out.width = 600; out.height = 180; out.getContext('2d').drawImage(cv, 0, 0, 600, 180); img = out.toDataURL('image/png'); }
    $('#go').disabled = true;
    try { await rpc('sign_document', { p_token: token, p_name: name, p_image: img }); toast('Document signé'); viewSign(token); }
    catch (err) { toast(err.message, 1); $('#go').disabled = false; }
  };
}

// ---------- paramètres (admin) ----------
async function viewSettings() {
  if (!me().is_admin) return viewHome();
  app.innerHTML = shell(`<div class="page-head"><div><h1>Paramètres</h1><p class="muted">Réglages du site, réservés à l’administration.</p></div></div>
    <form class="panel narrow" id="f"><div class="panel-head"><h2>${ic('bell')}Notifications Discord</h2></div>
      <label>URL du webhook du salon<input name="w" placeholder="https://discord.com/api/webhooks/…"></label>
      <p class="muted small">Dans Discord : paramètres du salon › Intégrations › Webhooks › Nouveau webhook › Copier l’URL.</p>
      <div class="panel-head mt"><h2>${ic('brand-discord')}Restriction de la connexion Discord</h2></div>
      <label>ID du serveur Discord<input name="g" placeholder="Facultatif"></label><label class="mt">ID du rôle requis<input name="r" placeholder="Facultatif"></label>
      <p class="muted small">Laissez vide pour accepter tout compte Discord déjà lié à un agent. Pour copier un ID : activez le mode développeur dans Discord, puis clic droit › Copier l’identifiant.</p>
      <button class="btn primary mt">Enregistrer</button></form>`, 'set');
  bindShell();
  const form = $('#f');
  form.onsubmit = async e => { e.preventDefault(); const f = e.target;
    try { await rpc('settings_save', { p_token: S.get().code, p_webhook: f.w.value, p_guild: f.g.value, p_role: f.r.value }); toast('Paramètres enregistrés'); } catch (err) { toast(err.message, 1); } };
  try { const v = await rpc('settings_get', { p_token: S.get().code }); form.w.value = v.webhook_url || ''; form.g.value = v.discord_guild_id || ''; form.r.value = v.discord_role_id || ''; } catch (err) { toast(err.message, 1); }
}

// ---------- routeur ----------
let checked = false;
async function route() {
  const [path, qs] = location.hash.replace(/^#\/?/, '').split('?'), h = path.split('/'), params = new URLSearchParams(qs || '');
  window.scrollTo(0, 0);
  if (h[0] === 's' && h[1]) return viewSign(h[1]);
  if (h[0] === 't' && h[1]) return viewTest(h[1]);
  if (h[0] === 'connexion' || !S.get()) return viewLogin(params);
  if (!checked) { checked = true; if (!(await refreshMe())) return viewLogin(params); }
  if (me().must_change_pw) return viewChangePw(true);
  if (!window._cl) { window._cl = true; await loadContent(); }
  if (h[0] === 'compte') { if (params.get('err')) toast(params.get('err'), 1); if (params.get('discord')) { await refreshMe(); toast('Discord lié à votre compte'); } return viewChangePw(false); }
  if (h[0] === 'nouveau' && h[1]) return viewForm(h[1]);
  if (h[0] === 'nouveau') return viewPicker();
  if (h[0] === 'registre') return viewRegistry(params);
  if (h[0] === 'doc' && h[1]) return viewDoc(h[1]);
  if (h[0] === 'parametres') return viewSettings();
  if (h[0] === 'recrutement') return can(3, true) ? viewRecruit() : viewHome();
  if (h[0] === 'candidat' && h[1]) return viewCandidate(h[1]);
  if (h[0] === 'effectif') return viewRoster();
  if (h[0] === 'agent' && h[1]) return viewAgent(h[1]);
  if (h[0] === 'formation' && h[1] === 'module' && h[2]) return viewModule(h[2]);
  if (h[0] === 'formation' && h[1] === 'editer' && h[2]) return viewEditModule(h[2]);
  if (h[0] === 'editer' && h[1] === 'page') return viewEditMd('page', h[2] === 'nouvelle' ? null : h[2]);
  if (h[0] === 'editer' && h[1]) return viewEditMd(h[1]);
  if (h[0] === 'formation' && h[1] === 'suivi' && h[2]) return viewTrainee(h[2]);
  if (h[0] === 'formation') return viewTraining(params);
  if (h[0] === 'carte') return viewMap(params);
  if (h[0] === 'operations' && h[1]) return viewOp(h[1]);
  if (h[0] === 'operations') return viewOps();
  if (h[0] === 'bibliotheque') return viewLibrary(h[1]);
  return viewHome();
}
window.addEventListener('hashchange', route);
route();
