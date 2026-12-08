// ---------- Opérations ----------
const OP_KINDS = ['Exécution de mandat', 'Transfert de détenu', 'Protection rapprochée', 'Sécurité d’audience', 'Recherche de fugitif', 'Sécurisation de bâtiment', 'Autre'];
const OP_ROLES = ['Chef d’opération', 'Équipe d’entrée', 'Couverture des sorties', 'Conducteur', 'Garde du détenu', 'Ouvreur', 'Fermeture', 'Protection rapprochée', 'Périmètre extérieur', 'Observateur'];
const opStatus = s => s === 'terminee' ? '<span class="status ok">Terminée</span>' : s === 'annulee' ? '<span class="status bad">Annulée</span>' : '<span class="status wait">Planifiée</span>';

async function viewOps() {
  app.innerHTML = shell(`<div class="page-head"><div><h1>Opérations</h1><p class="muted">Briefing avant, débrief et rapport après.</p></div><a class="btn primary" href="#/operations/nouvelle">${ic('plus')}Nouvelle opération</a></div>
    <section class="panel"><div id="list" class="list"><p class="muted pad">Chargement…</p></div></section>`, 'ops');
  bindShell();
  try {
    const rows = await rpc('op_list', { p_token: S.get().code });
    $('#list').innerHTML = rows.length ? rows.map(o => `<a class="row orow" href="#/operations/${o.id}"><span class="dicon">${ic('map-2')}</span><div class="rmain"><b>${esc(o.title)}</b><span>${esc(o.kind || '')}${o.lieu ? ' · ' + esc(o.lieu) : ''}</span></div>
      <span class="ref">${esc(o.ref || '')}</span><span class="rmeta">${o.op_date ? fmtDT(o.op_date) : 'Date à fixer'}<br>${(o.equipe || []).length} agent(s)</span>${opStatus(o.status)}</a>`).join('')
      : `<div class="empty">${ic('map-2')}<p>Aucune opération.</p><a class="btn primary" href="#/operations/nouvelle">${ic('plus')}Planifier la première</a></div>`;
  } catch (err) { toast(err.message, 1); }
}

const RISQUES = ['Faible', 'Modéré', 'Élevé', 'Critique'];
const PHASES_TYPE = {
  'Exécution de mandat': [['H-30', 'Briefing', 'Vérification du mandat, photo de la cible, rôles, plan B', 'Chef d’opération'], ['H-10', 'Mise en place', 'Couverture des sorties arrière et latérales, périmètre extérieur', 'Couverture'], ['H', 'Annonce et entrée', '« US Marshals, mandat d’arrêt ! » puis entrée', 'Équipe d’entrée'], ['H+5', 'Interpellation', 'Menottage, fouille, droits Miranda, heure notée', 'Équipe d’entrée'], ['H+15', 'Transfert', 'Fouille du véhicule, transfert en code 2', 'Conducteur'], ['Fin', 'Débrief et rapports', 'Débrief à chaud, rapport d’opération et d’arrestation', 'Chef d’opération']],
  'Transfert de détenu': [['H-20', 'Préparation', 'Identité, document de transfert, niveau de risque, itinéraires', 'Chef d’opération'], ['H-5', 'Fouilles', 'Fouille du véhicule puis du détenu, installation', 'Garde du détenu'], ['H', 'Départ', 'Annonce de départ sur le canal 29, code 2', 'Conducteur'], ['H+…', 'Points de passage', 'Annonce à chaque point de passage', 'Ouvreur'], ['Arrivée', 'Remise', 'Remise contre signature, fouille finale du véhicule', 'Garde du détenu']],
  'Protection rapprochée': [['J-1', 'Reconnaissance', 'Itinéraire, entrée, sortie de secours, hôpital le plus proche', 'Chef d’opération'], ['H-15', 'Mise en place', 'Vérification du lieu d’arrivée, périmètre', 'Périmètre extérieur'], ['H', 'Arrivée', 'Dispositif en place avant l’ouverture de portière', 'Protection rapprochée'], ['H+…', 'Présence sur place', 'Losange autour de la personne, chacun son secteur', 'Protection rapprochée'], ['Départ', 'Départ', 'Retour au véhicule, itinéraire tenu secret', 'Conducteur']],
  'Sécurité d’audience': [['H-30', 'Vérification de la salle', 'Bancs, bureau du juge, issues de secours', 'Chef d’opération'], ['H-15', 'Contrôle d’accès', 'Palpation ou détecteur pour chaque visiteur', 'Périmètre extérieur'], ['H', 'Audience', 'Un agent sur l’accusé, un sur le juge, les autres sur le public', 'Protection rapprochée'], ['Fin', 'Sortie', 'Sortie de l’accusé puis du public', 'Garde du détenu']],
  'Sécurisation de bâtiment': [['H-10', 'Périmètre', 'Bouclage extérieur, toutes les sorties couvertes', 'Couverture des sorties'], ['H', 'Progression', 'Colonne de quatre, pièces dégagées une par une', 'Équipe d’entrée'], ['H+…', 'Annonces', '« Pièce dégagée » à chaque pièce, plan mis à jour', 'Chef d’opération'], ['Fin', 'Bâtiment sécurisé', 'Annonce radio, levée progressive du périmètre', 'Chef d’opération']],
};
const PLANB_TYPE = [['Le suspect fuit par une sortie non couverte', 'Poursuite par l’équipe la plus proche, alerte radio, bouclage du secteur'], ['Un agent est blessé', 'Code 3, mise à l’abri, demande EMS, évacuation vers l’hôpital prévu'], ['Route bloquée sur l’itinéraire', 'Itinéraire de secours sur ordre du chef d’opération']];

async function viewOp(id) {
  app.innerHTML = shell('<p class="muted">Chargement…</p>', 'ops'); bindShell();
  const isNew = id === 'nouvelle';
  let o = { equipe: [], status: 'planifiee', details: {} }, agents = [];
  try {
    agents = await rpc('agents_list', { p_token: S.get().code });
    if (!isNew) o = await rpc('op_get', { p_token: S.get().code, p_id: id });
  } catch (err) { return toast(err.message, 1); }
  if (!location.hash.includes(id)) return;
  if (!o) { $('main').innerHTML = '<p>Opération introuvable.</p>'; return; }
  const D = Object.assign({ risque: 'Modéré', phases: [], planb: [], schemas: [], radio: '29' }, o.details || {});
  let schemas = D.schemas.slice();
  const dtLocal = v => v ? new Date(new Date(v).getTime() - new Date().getTimezoneOffset() * 6e4).toISOString().slice(0, 16) : '';
  const teamRow = (t = {}) => `<div class="tline tline4"><select class="ta"><option value="">Agent…</option>${agents.filter(a => a.active !== false).map(a => `<option ${t.agent === a.name ? 'selected' : ''}>${esc(a.name)}</option>`).join('')}</select>
    <select class="tr2">${OP_ROLES.map(r => `<option ${t.role === r ? 'selected' : ''}>${esc(r)}</option>`).join('')}</select><input class="tp" value="${esc(t.position || '')}" placeholder="Position (ex. sortie arrière)"><input class="tv" value="${esc(t.vehicule || '')}" placeholder="Véhicule"><button type="button" class="icon-btn x">${ic('x')}</button></div>`;
  const phaseRow = (p = []) => `<div class="prow"><input class="ph-h" value="${esc(p[0] || '')}" placeholder="H-10"><input class="ph-p" value="${esc(p[1] || '')}" placeholder="Phase"><input class="ph-a" value="${esc(p[2] || '')}" placeholder="Action, consigne"><input class="ph-q" value="${esc(p[3] || '')}" placeholder="Qui"><button type="button" class="icon-btn x">${ic('x')}</button></div>`;
  const pbRow = (p = []) => `<div class="pbrow"><span>Si</span><input class="pb-si" value="${esc(p[0] || '')}" placeholder="le suspect fuit par l’arrière"><span>alors</span><input class="pb-al" value="${esc(p[1] || '')}" placeholder="la couverture interpelle, alerte radio"><button type="button" class="icon-btn x">${ic('x')}</button></div>`;
  const sec = (n, icn, t, body, extra = '') => `<section class="panel"><div class="panel-head"><h2><span class="num">${n}</span>${t}</h2>${extra}</div>${body}</section>`;
  $('main').innerHTML = `<a class="back noprint" href="#/operations">${ic('arrow-left')}Opérations</a>
    <div class="page-head noprint"><div><h1><span class="dicon">${ic('map-2')}</span>${isNew ? 'Nouvelle opération' : esc(o.title)}</h1><p class="muted">${isNew ? 'Plan d’intervention : visible par toute l’équipe.' : `${esc(o.ref)} · créée par ${esc(o.created_by)}`} ${isNew ? '' : opStatus(o.status)}</p></div></div>
    <form id="of" class="docgrid noprint"><div>
      ${sec(1, '', 'Situation et objectif', `<div class="fields">
        <label class="full">Intitulé<em>*</em><input name="title" required value="${esc(o.title || '')}" placeholder="Ex. Interpellation de J. Doe — mandat 2026-114"></label>
        <label>Type<select name="kind">${OP_KINDS.map(k => `<option ${o.kind === k ? 'selected' : ''}>${esc(k)}</option>`).join('')}</select></label>
        <label>Date et heure<input type="datetime-local" name="op_date" value="${dtLocal(o.op_date)}"></label>
        <label>Lieu<input name="lieu" value="${esc(o.lieu || '')}"></label>
        <label>Niveau de risque<div class="seg" id="risk">${RISQUES.map(r => `<button type="button" class="seg-b r-${r[0].toLowerCase()} ${D.risque === r ? 'on' : ''}" data-r="${r}">${r}</button>`).join('')}</div></label>
        <label class="full">Objectif<textarea name="objectif" rows="2" placeholder="Ce qui doit être obtenu à la fin de l’opération">${esc(o.objectif || '')}</textarea></label>
        <label class="full">Cible et menaces connues<textarea name="cible" rows="2" placeholder="Identité, signalement, arme signalée, complices, chiens, antécédents de fuite…">${esc(D.cible || '')}</textarea></label></div>`)}
      ${sec(2, '', 'Équipe et moyens', `<div class="tline tline4 thead"><span>Agent</span><span>Rôle</span><span>Position</span><span>Véhicule</span><span></span></div><div id="team">${(o.equipe.length ? o.equipe : [{ agent: me().name, role: 'Chef d’opération' }]).map(teamRow).join('')}</div>
        <button type="button" class="btn ghost sm" id="addt">${ic('plus')}Ajouter un agent</button>
        <label class="mt">Véhicules et matériel<input name="vehicules" value="${esc(o.vehicules || '')}" placeholder="Ex. 2 SUV banalisés, 1 fourgon de transport, bélier, gilets lourds"></label>`)}
      ${sec(3, '', 'Schémas et plans', `<div class="schs" id="schs"></div>`, `<button type="button" class="btn sm" id="adds">${ic('vector-triangle')}Nouveau schéma</button>`)}
      ${sec(4, '', 'Déroulé', `<div class="prow thead"><span>Heure</span><span>Phase</span><span>Action</span><span>Qui</span><span></span></div><div id="phases">${D.phases.map(phaseRow).join('')}</div>
        <div class="row-btns"><button type="button" class="btn ghost sm" id="addp">${ic('plus')}Ajouter une phase</button><button type="button" class="btn ghost sm" id="tplp">${ic('wand')}Déroulé type</button></div>`)}
      ${sec(5, '', 'Itinéraires, radio et repli', `<div class="fields">
        <label>Itinéraire principal<input name="it1" value="${esc(D.it1 || '')}" placeholder="Ex. Route 68 puis Senora Freeway"></label><label>Itinéraire de secours<input name="it2" value="${esc(D.it2 || '')}"></label>
        <label>Canal radio<input name="radio" value="${esc(D.radio || '')}"></label><label>Point de rendez-vous / repli<input name="repli" value="${esc(D.repli || '')}"></label>
        <label class="full">Hôpital ou point d’évacuation<input name="hopital" value="${esc(D.hopital || '')}"></label></div>`)}
      ${sec(6, '', 'Plan B', `<div id="planb">${D.planb.map(pbRow).join('')}</div><div class="row-btns"><button type="button" class="btn ghost sm" id="addb">${ic('plus')}Ajouter un cas</button><button type="button" class="btn ghost sm" id="tplb">${ic('wand')}Cas courants</button></div>`)}
      ${sec(7, '', 'Consignes', `<label>Règles d’engagement, points de vigilance, informations complémentaires<textarea name="plan" rows="4">${esc(o.plan || '')}</textarea></label>`)}
      ${isNew ? '' : sec(8, '', 'Débrief', `<label>Ce qui s’est passé, résultat, incidents, points à améliorer<textarea name="debrief" rows="6">${esc(o.debrief || '')}</textarea></label>`)}
    </div><aside class="docside"><section class="panel sticky"><div class="panel-head"><h2>${ic('settings')}Actions</h2></div>
      ${isNew ? '' : `<label>Statut<select name="status"><option value="planifiee" ${o.status === 'planifiee' ? 'selected' : ''}>Planifiée</option><option value="terminee" ${o.status === 'terminee' ? 'selected' : ''}>Terminée</option><option value="annulee" ${o.status === 'annulee' ? 'selected' : ''}>Annulée</option></select></label>`}
      <div class="actions-v mt"><button class="btn primary">${ic('device-floppy')}${isNew ? 'Créer l’opération' : 'Enregistrer'}</button>
        <button type="button" class="btn" id="prt">${ic('printer')}Imprimer le briefing</button>
        ${isNew ? '' : `${o.document_id ? `<a class="btn" href="#/doc/${o.document_id}">${ic('file-text')}Voir le rapport</a>` : `<button type="button" class="btn" id="rep">${ic('file-plus')}Rédiger le rapport</button>`}
        <button type="button" class="btn ghost danger" id="del">${ic('trash')}Supprimer</button>`}</div></section></aside></form><div id="brief" class="printonly"></div>`;
  const f = $('#of');
  const bindX = () => $$('#of .x').forEach(b => b.onclick = () => b.parentElement.remove()); bindX();
  const add = (sel, html) => { $(sel).insertAdjacentHTML('beforeend', html); bindX(); };
  $('#addt').onclick = () => add('#team', teamRow({ role: 'Équipe d’entrée' }));
  $('#addp').onclick = () => add('#phases', phaseRow());
  $('#addb').onclick = () => add('#planb', pbRow());
  $('#tplp').onclick = () => { const t = PHASES_TYPE[f.kind.value]; if (!t) return toast('Pas de déroulé type pour ce type d’opération', 1); if ($$('.prow', $('#phases')).length && !confirm('Remplacer le déroulé actuel par le déroulé type ?')) return; $('#phases').innerHTML = t.map(phaseRow).join(''); bindX(); };
  $('#tplb').onclick = () => add('#planb', PLANB_TYPE.map(pbRow).join(''));
  $$('#risk [data-r]').forEach(b => b.onclick = () => $$('#risk [data-r]').forEach(x => x.classList.toggle('on', x === b)));
  const drawSchs = () => {
    $('#schs').innerHTML = schemas.map((s, k) => `<div class="schc"><button type="button" class="schc-v" data-e="${k}">${SCHEMA.render(s)}</button><div class="schc-f"><b>${esc(s.title || 'Schéma ' + (k + 1))}</b><span><button type="button" class="icon-btn" data-e="${k}" title="Modifier">${ic('pencil')}</button><button type="button" class="icon-btn" data-d="${k}" title="Supprimer">${ic('trash')}</button></span></div></div>`).join('')
      + `<button type="button" class="schc schc-add" id="adds2">${ic('vector-triangle')}<span>Dessiner un schéma</span><small>Véhicules, agents, itinéraires, bâtiments, sur fond de carte si besoin</small></button>`;
    $$('#schs [data-e]').forEach(b => b.onclick = () => SCHEMA.open(schemas[+b.dataset.e], d => { schemas[+b.dataset.e] = d; drawSchs(); }));
    $$('#schs [data-d]').forEach(b => b.onclick = () => { if (confirm('Supprimer ce schéma ?')) { schemas.splice(+b.dataset.d, 1); drawSchs(); } });
    $('#adds2').onclick = newSch;
  };
  const newSch = () => SCHEMA.open({ items: [], bg: 'grid', title: '' }, d => { schemas.push(d); drawSchs(); });
  $('#adds').onclick = newSch; drawSchs();
  const collectOp = () => { const v = { id: isNew ? '' : id };
    ['title', 'kind', 'lieu', 'objectif', 'vehicules', 'plan', 'debrief', 'status'].forEach(k => { if (f[k]) v[k] = f[k].value; });
    v.op_date = f.op_date.value ? new Date(f.op_date.value).toISOString() : '';
    v.equipe = $$('#team .tline').map(l => ({ agent: $('.ta', l).value, role: $('.tr2', l).value, position: $('.tp', l).value.trim(), vehicule: $('.tv', l).value.trim() })).filter(t => t.agent);
    v.details = { risque: $('#risk .on')?.dataset.r || 'Modéré', cible: f.cible.value, it1: f.it1.value, it2: f.it2.value, radio: f.radio.value, repli: f.repli.value, hopital: f.hopital.value,
      phases: $$('#phases .prow').map(r => [$('.ph-h', r).value, $('.ph-p', r).value, $('.ph-a', r).value, $('.ph-q', r).value].map(x => x.trim())).filter(r => r.some(Boolean)),
      planb: $$('#planb .pbrow').map(r => [$('.pb-si', r).value.trim(), $('.pb-al', r).value.trim()]).filter(r => r[0] || r[1]), schemas };
    return v; };
  f.onsubmit = async e => { e.preventDefault();
    try { const r = await rpc('op_save', { p_token: S.get().code, p_op: collectOp() }); toast(isNew ? `Opération ${r.ref} créée` : 'Opération enregistrée'); if (isNew) location.hash = `#/operations/${r.id}`; } catch (err) { toast(err.message, 1); } };
  $('#prt').onclick = () => { $('#brief').innerHTML = briefingHTML({ ...o, ...collectOp(), ref: o.ref }); print(); };
  if ($('#del')) $('#del').onclick = async () => { if (!confirm('Supprimer cette opération ?')) return; try { await rpc('op_delete', { p_token: S.get().code, p_id: id }); location.hash = '#/operations'; } catch (err) { toast(err.message, 1); } };
  if ($('#rep')) $('#rep').onclick = async () => {
    const v = collectOp(); await rpc('op_save', { p_token: S.get().code, p_op: v }).catch(() => {});
    try { sessionStorage.setItem('prefill', JSON.stringify({ type: 'operation', op_id: id, schemas: v.details.schemas, data: { op_ref: o.ref, op_titre: v.title, dt: v.op_date ? dtLocal(v.op_date) : '', lieu: v.lieu, objectif: v.objectif,
      equipe: v.equipe.map(t => `${t.agent} — ${t.role}${t.position ? ' (' + t.position + ')' : ''}`).join('\n'), vehicules: v.vehicules, deroulement: v.debrief } })); } catch {}
    location.hash = '#/nouveau/operation';
  };
}

function briefingHTML(o) {
  const D = o.details || {}, row = (l, v) => v ? `<tr><th>${l}</th><td>${esc(v)}</td></tr>` : '';
  return `<article class="paper brief"><header class="ph"><img src="seal.png" alt=""><div class="pht"><b>United States Marshals Service</b><span>District de San Andreas</span></div><div class="phr"><span class="cls">Diffusion restreinte</span><b>${esc(o.ref || '')}</b></div></header>
    <h2 class="pt">Plan d’intervention</h2><p class="pm">${esc(o.title || '')}</p>
    <table class="btab">${row('Type', o.kind)}${row('Date', o.op_date ? fmtDT(o.op_date) : '')}${row('Lieu', o.lieu)}${row('Niveau de risque', D.risque)}${row('Objectif', o.objectif)}${row('Cible et menaces', D.cible)}</table>
    ${(o.equipe || []).length ? `<h3>Équipe</h3><table class="dtable"><thead><tr><th>Agent</th><th>Rôle</th><th>Position</th><th>Véhicule</th></tr></thead><tbody>${o.equipe.map(t => `<tr><td>${esc(t.agent)}</td><td>${esc(t.role)}</td><td>${esc(t.position || '')}</td><td>${esc(t.vehicule || '')}</td></tr>`).join('')}</tbody></table>${o.vehicules ? `<p><b>Moyens :</b> ${esc(o.vehicules)}</p>` : ''}` : ''}
    ${(D.phases || []).length ? `<h3>Déroulé</h3><table class="dtable"><thead><tr><th>Heure</th><th>Phase</th><th>Action</th><th>Qui</th></tr></thead><tbody>${D.phases.map(p => `<tr>${p.map(x => `<td>${esc(x)}</td>`).join('')}</tr>`).join('')}</tbody></table>` : ''}
    ${(D.schemas || []).map(s => `<figure class="fig l bfig">${SCHEMA.render(s)}${s.title ? `<figcaption>${esc(s.title)}</figcaption>` : ''}</figure>`).join('')}
    <h3>Itinéraires, radio et repli</h3><table class="btab">${row('Itinéraire principal', D.it1)}${row('Itinéraire de secours', D.it2)}${row('Canal radio', D.radio)}${row('Rendez-vous / repli', D.repli)}${row('Hôpital', D.hopital)}</table>
    ${(D.planb || []).length ? `<h3>Plan B</h3><ul>${D.planb.map(p => `<li><b>Si</b> ${esc(p[0])} <b>alors</b> ${esc(p[1])}</li>`).join('')}</ul>` : ''}
    ${o.plan ? `<h3>Consignes</h3><p>${esc(o.plan).replace(/\n/g, '<br>')}</p>` : ''}
    <footer class="pf"><span>${esc(o.ref || '')}</span><span>Diffusion restreinte — usage interne USMS</span></footer></article>`;
}
