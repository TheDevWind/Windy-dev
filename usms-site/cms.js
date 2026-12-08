// ---------- Contenus modifiables (MGO, mémos, pages, modules) ----------
window.CONTENT = {};
const DEFAULT_MD = {
  memo_legal: `## Arrêter
- **Deux cas seulement :** flagrance, ou mandat d’arrêt valide (CPP 3-1.3). Un simple doute, une rumeur ou le refus de répondre ne suffisent pas.
- La cause probable repose sur des faits, jamais sur l’apparence, les antécédents ou les opinions (CPP 3-1.1).
- **Rétention sur place :** 10 UP maximum, sans droits Miranda : ce n’est pas une arrestation (CPP 3-1.9). Menottes possibles si danger, en précisant que ce n’est pas une arrestation (CPP 3-1.10).
- **Au poste :** 1 heure maximum sans autorisation du magistrat ; ensuite bracelet électronique pour un délit majeur ou un crime (CPP 3-1.5).
- Le suspect arrêté peut être fouillé (CPP 3-1.4).

## Droits Miranda (CPP 3-1.2)
{{MIRANDA}}

- Lus dès l’arrestation, en entier, heure notée au rapport.
- Répétés jusqu’à trois fois ; après la troisième lecture, ils sont réputés compris. Un refus vaut refus des droits.
- Aveux obtenus avant la lecture : inutilisables.
- Avocat demandé : aucune question sur les faits sans lui. Il a 15 UP pour arriver après l’appel (CPP 2-4.10), puis 10 minutes d’entretien confidentiel (CPP 2-4.11).
- Prévenir la famille ou l’employeur : droit du suspect, que l’agent peut refuser dans l’intérêt de l’enquête.

## Usage de la force
1. Présence
2. Ordres verbaux
3. Contrôle physique
4. Taser
5. Arme à feu : menace immédiate pour une vie

- La force cesse dès que la personne se rend ou est maîtrisée.
- Pas de tir sur un fuyard à pied non armé.
- Test de résidus de poudre positif obligatoire avant d’interpeller pour usage d’arme à feu (CP 5-11).
- Rapport d’usage de la force avant la fin du service.

## Mandats
- Délivré par le DOJ sous signature du juge (CPP 2-1.8).
- Vérifier : signature du juge, identité, lieu précis, autorité.
- **Vice de forme** (pas de signature, pas de lieu) : on n’exécute pas.
- **Faute de plume** sans doute sur l’identité : exécutable.
- Un mandat pour un lieu ne couvre jamais un autre bâtiment.

## Infractions fréquentes en mission
| Infraction | Texte | Niveau | Peine nominale |
| --- | --- | --- | --- |
| Outrage à magistrat | CP 6-4 | Délit mineur | 1 000 $ · 10 UP |
| Agression sur agent | CPP 3-1.13 | Délit majeur | 1 200 $ · 30 UP |
| Usurpation de fonctions | CP 6-8 | Délit majeur | 2 000 $ · 30 UP |
| Tentative de corruption | CP 6-6 | Délit majeur | 2 500 $ · 30 UP |
| Prise d’otage sur agent | CP 1-17 | Délit majeur | 2 000 $ · 60 UP |
| Évasion | CP 6-16 | Crime | 5 000 $ · 240 UP |
| Tentative d’homicide sur agent | CP 1-11 | Crime | 7 000 $ · 240 UP |

> Le complice est puni comme l’auteur (CP 1-11). Délit mineur : traité sur place ; délit majeur : procureur ; crime : juge.`,
  memo_radio: `## Canal 29
- Langage clair, pas de codes 10.
- Un message = **qui · où · quoi · ce qu’on demande**.
- Prise et fin de service, départs et arrivées : toujours annoncés.
- Une urgence coupe toutes les communications.
- Jamais d’itinéraire de transfert ni d’information sur un témoin sur une fréquence partagée.

## Codes de déplacement
| Code | Signalisation | Quand |
| --- | --- | --- |
| 1 | Aucune | Déplacement normal, code de la route respecté |
| 2 | Gyrophares seuls | Convois, transferts, transports de personnalités ou de témoins |
| 3 | Gyrophares et sirène | Agent en danger, évasion, fugitif en fuite, menace immédiate |

> Être en retard ne justifie jamais un code 2 ou 3.

## Exemples de messages
- « Moana pour USMS, en service. »
- « Moana pour USMS, départ du bureau vers le tribunal, transfert d’un détenu, code 2. »
- « Urgence ! Convoi bloqué route 68 hauteur station-service, individus armés, demande renforts tous services, passage code 3. »
- « Moana pour USMS, arrivée prison fédérale, remise effectuée, fin de transfert. »`,
};
let MGO_DEFAULT = null;
async function loadContent() {
  try { CONTENT = await rpc('content_all', { p_token: S.get().code }) || {}; } catch { CONTENT = {}; }
  window.MODULES = getModules();
}
const getModules = () => (CONTENT.modules && Array.isArray(CONTENT.modules.list)) ? CONTENT.modules.list : DEFAULT_MODULES;
async function getMd(key) {
  if (CONTENT[key] && typeof CONTENT[key].md === 'string') return CONTENT[key].md;
  if (key === 'mgo') { if (MGO_DEFAULT === null) MGO_DEFAULT = await fetch('mgo.md').then(r => r.text()).catch(() => ''); return MGO_DEFAULT; }
  return DEFAULT_MD[key] || '';
}
const canEdit = key => key === 'modules' ? can(4, true) : can(4);
async function saveContent(key, data) { await rpc('content_save', { p_token: S.get().code, p_key: key, p_data: data }); CONTENT[key] = { ...data, _by: me().name, _at: new Date().toISOString() }; window.MODULES = getModules(); }

// ---------- rendu Markdown ----------
function mdInline(s) {
  return esc(s).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>').replace(/(^|[\s(])\*(?!\s)(.+?)\*(?=[\s).,;:!?]|$)/g, '$1<i>$2</i>').replace(/`(.+?)`/g, '<code>$1</code>');
}
function md(text, opts = {}) {
  const lines = String(text || '').replace(/\r/g, '').split('\n'), out = [], toc = []; let i = 0, hid = 0;
  while (i < lines.length) {
    const l = lines[i];
    if (!l.trim()) { i++; continue; }
    if (l.trim() === '{{MIRANDA}}') { out.push(`<div class="miranda"><div class="mlab">Droits Miranda — texte à lire</div>${MIRANDA.split('\n').map(x => `<p>${esc(x)}</p>`).join('')}</div>`); i++; continue; }
    let m = l.match(/^(#{1,3})\s+(.*)$/);
    if (m) { const n = m[1].length, id = 's' + (hid++); if (n === 1) toc.push([id, m[2]]); out.push(`<h${n + 1} id="${id}">${mdInline(m[2])}</h${n + 1}>`); i++; continue; }
    if (/^---+$/.test(l.trim())) { out.push('<hr>'); i++; continue; }
    if (l.startsWith('|')) {
      const rows = []; while (i < lines.length && lines[i].startsWith('|')) { rows.push(lines[i]); i++; }
      const cells = r => r.trim().replace(/^\||\|$/g, '').split('|').map(c => c.trim());
      const body = rows.filter((r, k) => !(k === 1 && /^\|?\s*:?-{2,}/.test(r)));
      out.push(`<div class="tscroll"><table class="dtable"><thead><tr>${cells(body[0]).map(c => `<th>${mdInline(c)}</th>`).join('')}</tr></thead><tbody>${body.slice(1).map(r => `<tr>${cells(r).map(c => `<td>${mdInline(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`); continue;
    }
    if (/^>\s?/.test(l)) { const q = []; while (i < lines.length && /^>\s?/.test(lines[i])) { q.push(lines[i].replace(/^>\s?/, '')); i++; } out.push(`<div class="callout">${q.map(mdInline).join('<br>')}</div>`); continue; }
    if (/^\s*[-*]\s+/.test(l)) { const it = []; while (i < lines.length && /^\s*[-*]\s+/.test(lines[i])) { it.push(lines[i].replace(/^\s*[-*]\s+/, '')); i++; } out.push(`<ul>${it.map(x => `<li>${mdInline(x)}</li>`).join('')}</ul>`); continue; }
    if (/^\s*\d+[.)]\s+/.test(l)) { const it = []; while (i < lines.length && /^\s*\d+[.)]\s+/.test(lines[i])) { it.push(lines[i].replace(/^\s*\d+[.)]\s+/, '')); i++; } out.push(`<ol>${it.map(x => `<li>${mdInline(x)}</li>`).join('')}</ol>`); continue; }
    const p = []; while (i < lines.length && lines[i].trim() && !/^(#{1,3}\s|\||>|\s*[-*]\s|\s*\d+[.)]\s|---)/.test(lines[i]) && lines[i].trim() !== '{{MIRANDA}}') { p.push(lines[i]); i++; }
    out.push(`<p>${p.map(mdInline).join('<br>')}</p>`);
  }
  return opts.toc ? { html: out.join(''), toc } : out.join('');
}
const txtWithMiranda = s => esc(s).replace('{{MIRANDA}}', esc(MIRANDA)).replace(/\n/g, '<br>');

// contenu en HTML (nouveau format) ou Markdown (ancien format, converti à la volée)
async function getHtml(key) { const c = CONTENT[key]; if (c && typeof c.html === 'string') return c.html; return md(await getMd(key)); }
const pageHtml = p => typeof p.html === 'string' ? p.html : md(p.md || '');
const metaLine = key => CONTENT[key]?._by ? `<p class="muted small noprint">Dernière modification : ${esc(CONTENT[key]._by)}, ${fmtDT(CONTENT[key]._at)}</p>` : '';

// ---------- Bibliothèque ----------
async function viewLibrary(sub) {
  const pages = (CONTENT.pages && CONTENT.pages.list) || [];
  const tabs = [['mgo', 'book-2', 'MGO'], ['memo_legal', 'scale', 'Mémo légal'], ['memo_radio', 'radio', 'Radio et codes'], ...pages.map(p => [p.id, p.icon || 'file-text', p.title])];
  sub = sub === 'memo' ? 'memo_legal' : sub === 'radio' ? 'memo_radio' : (sub || 'mgo');
  const cur = tabs.find(t => t[0] === sub) || tabs[0], custom = pages.find(p => p.id === cur[0]);
  app.innerHTML = shell(`<div class="page-head"><div><h1>Bibliothèque</h1><p class="muted">Textes de référence du service.</p></div><div class="row-btns noprint">
      ${canEdit('pages') ? `<a class="btn" href="#/editer/page/nouvelle">${ic('file-plus')}Nouvelle page</a>` : ''}${canEdit(cur[0]) ? `<a class="btn" href="#/editer/${custom ? 'page/' + cur[0] : cur[0]}">${ic('pencil')}Modifier</a>` : ''}<button class="btn" onclick="print()">${ic('printer')}Imprimer</button></div></div>
    <div class="chips tabs2 noprint wrap">${tabs.map(([k, i, l]) => `<a class="chip ${cur[0] === k ? 'on' : ''}" href="#/bibliotheque/${k}">${ic(i)} ${esc(l)}</a>`).join('')}</div><div id="lz"><p class="muted">Chargement…</p></div>`, 'lib');
  bindShell();
  const html = custom ? pageHtml(custom) : await getHtml(cur[0]); if (!$('#lz')) return;
  const r = richHTML(html, { toc: true }), meta = custom ? '' : metaLine(cur[0]);
  $('#lz').innerHTML = r.toc.length > 3 ? `<div class="docgrid libgrid"><article class="panel prose-ui">${r.html}${meta}</article><aside class="docside noprint"><section class="panel toc"><div class="panel-head"><h2>${ic('list')}Sommaire</h2></div>${r.toc.map(([id, t]) => `<a href="#" data-go="${id}">${esc(t)}</a>`).join('')}</section></aside></div>`
    : `<article class="panel prose-ui narrowdoc">${r.html || '<p class="muted">Page vide.</p>'}${meta}</article>`;
  $$('[data-go]').forEach(a => a.onclick = e => { e.preventDefault(); document.getElementById(a.dataset.go).scrollIntoView({ behavior: 'smooth' }); });
}

// ---------- Éditeur (MGO, mémos, pages) ----------
async function viewEditMd(key, pageId) {
  const isPage = key === 'page', pages = (CONTENT.pages && CONTENT.pages.list) || [];
  if (!canEdit(isPage ? 'pages' : key)) return viewHome();
  const page = isPage ? (pages.find(p => p.id === pageId) || { id: 'page_' + Date.now().toString(36), title: '', icon: 'file-text', html: '', _new: true }) : null;
  const names = { mgo: 'MGO', memo_legal: 'Mémo légal', memo_radio: 'Radio et codes' };
  const html = isPage ? pageHtml(page) : await getHtml(key);
  const back = `#/bibliotheque/${isPage ? (page._new ? 'mgo' : page.id) : key}`;
  app.innerHTML = shell(`<div class="ed-top noprint"><a class="back" href="${back}">${ic('arrow-left')}Bibliothèque</a>
      <div class="row-btns"><span class="muted small" id="dirty"></span>${!isPage ? `<button class="btn ghost" id="hist">${ic('history')}Versions</button>` : ''}${isPage && !page._new ? `<button class="btn ghost danger" id="delp">${ic('trash')}Supprimer</button>` : ''}<button class="btn primary" id="save">${ic('device-floppy')}Enregistrer</button></div></div>
    <div class="ed-doc">${isPage ? `<input class="ed-title" id="pt" value="${esc(page.title)}" placeholder="Titre de la page"><div class="ed-icons">${['file-text', 'book', 'shield', 'map', 'gavel', 'car', 'users', 'alert-triangle', 'clipboard-list', 'radio', 'building', 'route'].map(i => `<button type="button" class="icon-btn ${page.icon === i ? 'on' : ''}" data-icon="${i}">${ic(i)}</button>`).join('')}</div>` : `<h1 class="ed-title-static">${names[key]}</h1>`}
      <div id="rte"></div></div><div id="hz" class="ed-doc"></div>`, 'lib');
  bindShell();
  let icon = isPage ? page.icon : null, dirty = false;
  const ed = createRTE($('#rte'), html, { onChange: () => { if (!dirty) { dirty = true; $('#dirty').textContent = 'Modifications non enregistrées'; } } });
  $$('[data-icon]').forEach(b => b.onclick = () => { icon = b.dataset.icon; $$('[data-icon]').forEach(x => x.classList.toggle('on', x === b)); });
  const leave = e => { if (dirty) { e.preventDefault(); e.returnValue = ''; } }; window.addEventListener('beforeunload', leave);
  const H0 = location.hash, guard = () => { if (location.hash !== H0) { window.removeEventListener('beforeunload', leave); window.removeEventListener('hashchange', guard); } }; window.addEventListener('hashchange', guard);
  $('#save').onclick = async () => {
    const out = ed.getHTML();
    try {
      if (isPage) { const t = $('#pt').value.trim(); if (!t) return toast('Donnez un titre à la page', 1);
        await saveContent('pages', { list: pages.filter(p => p.id !== page.id).concat([{ id: page.id, title: t, icon, html: out }]) }); dirty = false; location.hash = `#/bibliotheque/${page.id}`; }
      else { await saveContent(key, { html: out }); dirty = false; location.hash = back; }
      toast('Enregistré');
    } catch (err) { toast(err.message, 1); }
  };
  if ($('#delp')) $('#delp').onclick = async () => { if (!confirm(`Supprimer la page « ${page.title} » ?`)) return; await saveContent('pages', { list: pages.filter(p => p.id !== page.id) }); dirty = false; toast('Page supprimée'); location.hash = '#/bibliotheque'; };
  if ($('#hist')) $('#hist').onclick = () => showHistory(key, d => { ed.setHTML(typeof d.html === 'string' ? d.html : md(d.md || '')); dirty = true; $('#dirty').textContent = 'Version chargée : enregistrez pour la rétablir'; window.scrollTo({ top: 0, behavior: 'smooth' }); });
}
async function showHistory(key, onPick) {
  try {
    const h = await rpc('content_history_list', { p_token: S.get().code, p_key: key });
    $('#hz').innerHTML = `<section class="panel"><div class="panel-head"><h2>${ic('history')}Versions précédentes</h2></div>${h.length ? `<div class="list">${h.map((v, i) => `<div class="row hrow"><div class="rmain"><b>${fmtDT(v.at)}</b><span>${esc(v.by || '—')}</span></div><button class="btn sm" data-h="${i}">Charger</button></div>`).join('')}</div>` : '<p class="muted">Aucune version précédente : le contenu n’a pas encore été modifié.</p>'}</section>`;
    $$('[data-h]').forEach(b => b.onclick = () => onPick(h[+b.dataset.h].data));
    $('#hz').scrollIntoView({ behavior: 'smooth' });
  } catch (err) { toast(err.message, 1); }
}

// ---------- Éditeur de module ----------
function viewEditModule(key) {
  if (!canEdit('modules')) return viewHome();
  const list = getModules().map(m => JSON.parse(JSON.stringify(m))), isNew = key === 'nouveau';
  const m = isNew ? { key: '', title: '', icon: 'school', duree: '60 min', objectif: '', legal: [], regles: [], etapes: [], situations: [], criteres: [], erreurs: [] } : list.find(x => x.key === key);
  if (!m) return viewTraining(new URLSearchParams());
  const lines = a => (a || []).join('\n'), DOCOPTS = [['', 'Aucun'], ...Object.entries(DOCS).map(([k, d]) => [k, d.name])];
  const sitCard = (s = {}) => `<div class="sitc panel"><div class="sit-head"><b>Situation</b><button type="button" class="icon-btn rm">${ic('trash')}</button></div><div class="fields">
    <label>Titre<input class="s-titre" value="${esc(s.titre || '')}"></label><label>Niveau<select class="s-niveau">${['Débutant', 'Intermédiaire', 'Avancé'].map(n => `<option ${s.niveau === n ? 'selected' : ''}>${n}</option>`).join('')}</select></label>
    <label class="full">Briefing lu à la recrue<textarea class="s-briefing" rows="2">${esc(s.briefing || '')}</textarea></label>
    <label class="full">Rôles (qui joue quoi)<input class="s-roles" value="${esc(s.roles || '')}"></label>
    <label class="full">Consignes pour le FTO (déroulé, imprévus)<textarea class="s-consignes" rows="2">${esc(s.consignes || '')}</textarea></label>
    <label class="full">Attendu<textarea class="s-attendu" rows="2">${esc(s.attendu || '')}</textarea></label>
    <label>Document à rédiger<select class="s-document">${DOCOPTS.map(([k, l]) => `<option value="${k}" ${s.document === k ? 'selected' : ''}>${esc(l)}</option>`).join('')}</select></label></div></div>`;
  app.innerHTML = shell(`<a class="back" href="#/formation${isNew ? '?t=programme' : '/module/' + key}">${ic('arrow-left')}Retour</a>
    <div class="page-head"><div><h1>${isNew ? 'Nouveau module' : 'Modifier : ' + esc(m.title)}</h1><p class="muted">Une ligne par élément dans les listes.</p></div>
      <div class="row-btns"><button class="btn ghost" id="hist">${ic('history')}Versions</button>${isNew ? '' : `<button class="btn ghost danger" id="delm">${ic('trash')}Supprimer</button>`}<button class="btn primary" id="save">${ic('device-floppy')}Enregistrer</button></div></div>
    <form id="mf"><section class="panel"><div class="panel-head"><h2>${ic('info-circle')}Général</h2></div><div class="fields">
      <label>Titre<em>*</em><input name="title" required value="${esc(m.title)}"></label><label>Durée<input name="duree" value="${esc(m.duree || '')}"></label>
      <label>Position dans le programme<input name="pos" type="number" min="1" max="${list.length + 1}" value="${isNew ? list.length : list.findIndex(x => x.key === key) + 1}"></label>
      <label>Schéma<select name="schema"><option value="">Aucun</option>${Object.keys(DIAG).map(k => `<option ${m.schema === k ? 'selected' : ''}>${k}</option>`).join('')}</select></label>
      <label>Icône (nom Tabler)<input name="icon" value="${esc(m.icon || 'school')}"></label><span></span>
      <label class="full">Objectif<textarea name="objectif" rows="2">${esc(m.objectif || '')}</textarea></label></div></section>
    <section class="panel"><div class="panel-head"><h2>${ic('article')}Contenu du module</h2><span class="muted small">Texte libre, images, schémas, tableaux</span></div><div id="mrte"></div></section>
    <section class="panel"><div class="panel-head"><h2>${ic('scale')}Cadre légal</h2></div><label>Une règle par ligne<textarea name="legal" rows="4">${esc(lines(m.legal))}</textarea></label>
      <div class="fields mt"><label>Encadré : titre<input name="enc_t" value="${esc(m.encadre?.titre || '')}" placeholder="Facultatif"></label><span></span>
      <label class="full">Encadré : texte ({{MIRANDA}} insère les droits complets)<textarea name="enc_x" rows="2">${esc(m.encadre?.texte || '')}</textarea></label>
      <label class="full">Encadré : note<textarea name="enc_n" rows="2">${esc(m.encadre?.note || '')}</textarea></label></div></section>
    <section class="panel"><div class="panel-head"><h2>${ic('book')}Mémo recrue</h2></div><div class="fields"><label class="full">Règles à retenir<textarea name="regles" rows="5">${esc(lines(m.regles))}</textarea></label>
      <label class="full">Erreurs à éviter<textarea name="erreurs" rows="3">${esc(lines(m.erreurs))}</textarea></label></div></section>
    <section class="panel"><div class="panel-head"><h2>${ic('list-numbers')}Déroulé de la séance</h2></div><label>Une étape par ligne, au format « Titre :: description »<textarea name="etapes" rows="6">${esc((m.etapes || []).map(([t, d]) => d ? `${t} :: ${d}` : t).join('\n'))}</textarea></label></section>
    <section class="panel"><div class="panel-head"><h2>${ic('checklist')}Critères de validation</h2></div><label>Un critère par ligne ; ajoutez « :: E » pour un critère éliminatoire<textarea name="criteres" rows="4">${esc((m.criteres || []).map(([c, e]) => e ? `${c} :: E` : c).join('\n'))}</textarea></label></section>
    <section class="panel"><div class="panel-head"><h2>${ic('route')}Situations d’entraînement</h2><button type="button" class="btn sm" id="adds">${ic('plus')}Ajouter</button></div><div id="sits">${(m.situations || []).map(sitCard).join('')}</div></section></form><div id="hz"></div>`, 'for');
  bindShell();
  const mrte = createRTE($('#mrte'), m.contenu || '');
  const bindRm = () => $$('.sitc .rm').forEach(b => b.onclick = () => b.closest('.sitc').remove()); bindRm();
  $('#adds').onclick = () => { $('#sits').insertAdjacentHTML('beforeend', sitCard()); bindRm(); };
  const L = v => v.split('\n').map(x => x.trim()).filter(Boolean);
  const save = async (newList, msg, go) => { try { await saveContent('modules', { list: newList }); toast(msg); location.hash = go; } catch (err) { toast(err.message, 1); } };
  $('#save').onclick = () => {
    const f = $('#mf'); if (!f.title.value.trim()) return toast('Titre obligatoire', 1);
    const slug = isNew ? (f.title.value.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 30) || 'module') + '-' + Date.now().toString(36).slice(-4) : m.key;
    const nm = { key: slug, title: f.title.value.trim(), icon: f.icon.value.trim() || 'school', duree: f.duree.value.trim(), objectif: f.objectif.value.trim(), contenu: mrte.getHTML(), schema: f.schema.value || undefined,
      legal: L(f.legal.value), regles: L(f.regles.value), erreurs: L(f.erreurs.value),
      etapes: L(f.etapes.value).map(x => { const [t, ...d] = x.split('::'); return [t.trim(), d.join('::').trim()]; }),
      criteres: L(f.criteres.value).map(x => { const e = /::\s*E\s*$/i.test(x); return [x.replace(/::\s*E\s*$/i, '').trim(), e ? 1 : 0]; }),
      encadre: f.enc_t.value.trim() || f.enc_x.value.trim() ? { titre: f.enc_t.value.trim(), texte: f.enc_x.value.trim(), note: f.enc_n.value.trim() } : undefined,
      situations: $$('.sitc').map(c => ({ titre: $('.s-titre', c).value.trim(), niveau: $('.s-niveau', c).value, briefing: $('.s-briefing', c).value.trim(), roles: $('.s-roles', c).value.trim(), consignes: $('.s-consignes', c).value.trim(), attendu: $('.s-attendu', c).value.trim(), document: $('.s-document', c).value })).filter(s => s.titre || s.briefing) };
    const rest = list.filter(x => x.key !== slug), pos = Math.max(0, Math.min(rest.length, (+f.pos.value || rest.length + 1) - 1));
    rest.splice(pos, 0, nm);
    save(rest, isNew ? 'Module créé' : 'Module enregistré', `#/formation/module/${slug}`);
  };
  if ($('#delm')) $('#delm').onclick = () => { if (!confirm(`Supprimer le module « ${m.title} » ? Les validations déjà enregistrées restent dans l’historique des agents.`)) return; save(list.filter(x => x.key !== key), 'Module supprimé', '#/formation?t=programme'); };
  $('#hist').onclick = () => showHistory('modules', d => { if (confirm('Rétablir cette version de tout le programme ?')) save(d.list || [], 'Version rétablie', '#/formation?t=programme'); });
}

// ---------- Exercice : rédiger le document d’une situation ----------
function startExercise(docType, sit, mod) {
  try { sessionStorage.setItem('prefill', JSON.stringify({ type: docType, exercise: true, situation: `${mod} — ${sit.titre}`, data: {} })); } catch {}
  location.hash = `#/nouveau/${docType}`;
}
