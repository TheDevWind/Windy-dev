// ---------- Effectif ----------
const STATUTS = { probatoire: ['wait', 'Probatoire'], actif: ['ok', 'Actif'], conge: ['wait', 'Congé'], suspendu: ['bad', 'Suspendu'], radie: ['bad', 'Radié'] };
const UNITS = { FTF: 'Fugitive Task Force', IA: 'Internal Affairs', JS: 'Judicial Security' };
const statusTag = s => { const v = STATUTS[s] || ['wait', s]; return `<span class="status ${v[0]}">${esc(v[1])}</span>`; };

async function viewRoster() {
  app.innerHTML = shell(`<div class="page-head"><div><h1>Effectif</h1><p class="muted">Les agents du service, par grade.</p></div>${can(4) ? `<button class="btn primary" id="new">${ic('user-plus')}Nouvel agent</button>` : ''}</div>
    <div id="newform"></div>
    <div class="stats" id="rs">${['Agents', 'Actifs', 'En probation', 'FTO'].map(l => `<div class="stat"><span>${l}</span><b>—</b></div>`).join('')}</div>
    <div class="toolbar"><div class="search">${ic('search')}<input id="q" placeholder="Nom, matricule, unité…"></div>
      <div class="chips" id="chips">${[['all', 'Tous'], ['actif', 'Actifs'], ['probatoire', 'Probation'], ['autres', 'Autres']].map(([k, l], i) => `<button data-f="${k}" class="chip ${i ? '' : 'on'}">${l}</button>`).join('')}</div></div>
    <div id="list"><p class="muted">Chargement…</p></div>`, 'eff');
  bindShell();
  let rows = [], f = 'all', q = '';
  const draw = () => {
    const v = rows.filter(a => (f === 'all' || (f === 'autres' ? !['actif', 'probatoire'].includes(a.status) : a.status === f)) && (!q || `${a.name} ${a.matricule || ''} ${a.unit || ''} ${a.username}`.toLowerCase().includes(q)));
    $('#list').innerHTML = [5, 4, 3, 2, 1].map(g => { const l = v.filter(a => a.grade === g); return l.length ? `<section class="panel"><div class="panel-head"><h2>${esc(GRADES[g])}</h2><span class="muted small">${l.length}</span></div><div class="list">${l.map(a => `
      <a class="row arow" href="#/agent/${a.id}"><span class="avatar lg">${esc(a.name[0] || '?')}</span><div class="rmain"><b>${esc(a.name)}</b><span>${a.matricule ? 'Matricule ' + esc(a.matricule) + ' · ' : ''}${esc(UNITS[a.unit] || (a.grade === 1 ? 'Sans unité (probation)' : 'Missions communes'))}</span></div>
        <span class="tags">${a.is_fto ? '<span class="tag">FTO</span>' : ''}${a.ppa ? '<span class="tag">PPA</span>' : ''}${a.discord_id ? `<span class="tag">${ic('brand-discord')}</span>` : ''}</span>
        <span class="rmeta">Depuis le ${fmtD(a.joined_at)}${a.status === 'probatoire' ? `<br>${a.modules}/${MODULES.length} modules` : ''}</span>${statusTag(a.status)}</a>`).join('')}</div></section>` : ''; }).join('') || `<div class="panel empty">${ic('users')}<p>Aucun agent.</p></div>`;
  };
  try {
    rows = await rpc('agents_list', { p_token: S.get().code }); if (!$('#rs')) return;
    $$('#rs .stat b').forEach((b, i) => b.textContent = [rows.length, rows.filter(a => a.status === 'actif').length, rows.filter(a => a.status === 'probatoire').length, rows.filter(a => a.is_fto).length][i]);
    draw();
  } catch (err) { toast(err.message, 1); }
  $$('#chips .chip').forEach(b => b.onclick = () => { f = b.dataset.f; $$('#chips .chip').forEach(x => x.classList.toggle('on', x === b)); draw(); });
  $('#q').oninput = e => { q = e.target.value.trim().toLowerCase(); draw(); };
  if ($('#new')) $('#new').onclick = () => { $('#newform').innerHTML = agentForm({}); bindAgentForm(null); $('#new').remove(); };
}

function agentForm(a) {
  return `<form class="panel" id="af"><div class="panel-head"><h2>${ic(a.id ? 'pencil' : 'user-plus')}${a.id ? 'Modifier la fiche' : 'Nouvel agent'}</h2></div><div class="fields">
    <label>Nom et prénom<em>*</em><input name="name" required value="${esc(a.name || '')}"></label>
    ${a.id ? '' : '<label>Identifiant de connexion<em>*</em><input name="username" required placeholder="prenom.nom" pattern="[a-z0-9._-]{3,40}"></label>'}
    <label>Grade<select name="grade">${[1, 2, 3, 4, 5].map(g => `<option value="${g}" ${(a.grade || 1) === g ? 'selected' : ''}>${GRADES[g]}</option>`).join('')}</select></label>
    <label>Matricule<input name="matricule" value="${esc(a.matricule || '')}"></label>
    <label>Unité<select name="unit"><option value="">Aucune</option>${Object.entries(UNITS).map(([k, l]) => `<option value="${k}" ${a.unit === k ? 'selected' : ''}>${l}</option>`).join('')}</select></label>
    <label>Statut<select name="status">${Object.entries(STATUTS).map(([k, v]) => `<option value="${k}" ${(a.status || 'probatoire') === k ? 'selected' : ''}>${v[1]}</option>`).join('')}</select></label>
    <label>Date d’entrée<input type="date" name="joined_at" value="${esc(a.joined_at || new Date().toISOString().slice(0, 10))}"></label>
    <div class="checks"><label class="check"><input type="checkbox" name="is_fto" ${a.is_fto ? 'checked' : ''}><span>FTO (formateur)</span></label>
      <label class="check"><input type="checkbox" name="ppa" ${a.ppa ? 'checked' : ''}><span>Titulaire du PPA</span></label>
      ${me().is_admin ? `<label class="check"><input type="checkbox" name="is_admin" ${a.is_admin ? 'checked' : ''}><span>Administrateur du site</span></label>` : ''}
      ${a.id ? `<label class="check"><input type="checkbox" name="active" ${a.active !== false ? 'checked' : ''}><span>Compte actif</span></label>` : ''}</div>
    <label class="full">Notes internes<textarea name="notes" rows="2">${esc(a.notes || '')}</textarea></label></div>
    <div class="actions"><button class="btn primary">${ic('device-floppy')}${a.id ? 'Enregistrer' : 'Créer le compte'}</button></div></form><div id="created"></div>`;
}
function bindAgentForm(id) {
  $('#af').onsubmit = async e => {
    e.preventDefault(); const f = e.target, v = { id: id || '' };
    ['name', 'username', 'grade', 'matricule', 'unit', 'status', 'joined_at', 'notes'].forEach(k => { if (f[k]) v[k] = f[k].value; });
    ['is_fto', 'ppa', 'is_admin', 'active'].forEach(k => { if (f[k]) v[k] = f[k].checked; });
    try {
      const r = await rpc('agent_save', { p_token: S.get().code, p_agent: v });
      if (r.temp_password) { showCreds(r.name, r.username, r.temp_password, '#created'); f.remove(); toast('Compte créé'); }
      else { toast('Fiche enregistrée'); viewAgent(id); }
    } catch (err) { toast(err.message, 1); }
  };
}
function showCreds(name, user, pw, sel) {
  const txt = `Intranet USMS : ${location.origin}\nIdentifiant : ${user}\nMot de passe provisoire : ${pw}\n(à changer à la première connexion)`;
  $(sel).innerHTML = `<div class="panel linkbox">${ic('circle-check')}<div><b>Compte de ${esc(name)}</b><span class="muted small">Transmettez ces accès à l’agent. Le mot de passe provisoire ne sera plus affiché.</span></div>
    <textarea readonly rows="4">${esc(txt)}</textarea><button class="btn primary sm" id="cpc">${ic('copy')}Copier</button></div>`;
  $('#cpc').onclick = () => copy(txt, $(sel + ' textarea'));
}

async function viewAgent(id) {
  app.innerHTML = shell('<p class="muted">Chargement…</p>', 'eff'); bindShell();
  const H0 = location.hash; let a; try { a = await rpc('agent_get', { p_token: S.get().code, p_id: id }); } catch (err) { return toast(err.message, 1); }
  if (location.hash !== H0) return;
  if (!a) { $('main').innerHTML = '<p>Agent introuvable.</p>'; return; }
  const done = new Set(a.validations.filter(v => v.score >= 3 && v.elim_ok).map(v => v.module));
  const EV = { promotion: ['arrow-big-up', 'Promotion'], retrogradation: ['arrow-big-down', 'Rétrogradation'], sanction: ['gavel', 'Sanction'], felicitation: ['award', 'Félicitations'], note: ['note', 'Note'], decision: ['flag', 'Décision'] };
  $('main').innerHTML = `<a class="back" href="#/effectif">${ic('arrow-left')}Effectif</a>
    <div class="page-head"><div class="who-head"><span class="avatar xl">${esc(a.name[0])}</span><div><h1>${esc(a.name)}</h1><p class="muted">${esc(GRADES[a.grade])}${a.unit ? ' · ' + esc(UNITS[a.unit]) : ''} ${statusTag(a.status)}</p></div></div>
      ${a.status === 'probatoire' ? `<a class="btn" href="#/formation/suivi/${a.id}">${ic('school')}Suivi probatoire</a>` : ''}</div>
    <div class="docgrid"><div>
      <section class="panel"><div class="panel-head"><h2>${ic('id')}Fiche</h2></div><dl class="idgrid">
        <div><dt>Matricule</dt><dd>${esc(a.matricule || '—')}</dd></div><div><dt>Identifiant</dt><dd>${esc(a.username)}</dd></div>
        <div><dt>Date d’entrée</dt><dd>${fmtD(a.joined_at)}</dd></div><div><dt>Discord</dt><dd>${esc(a.discord_name || 'Non lié')}</dd></div>
        <div><dt>Habilitations</dt><dd>${[a.is_fto && 'FTO', a.ppa && 'PPA', a.is_admin && 'Administrateur'].filter(Boolean).join(', ') || '—'}</dd></div>
        <div><dt>Formation</dt><dd>${done.size}/${MODULES.length} modules validés</dd></div>
        ${a.probation_decision ? `<div><dt>Fin de probation</dt><dd>${esc(a.probation_decision)} — ${esc(a.probation_decided_by || '')}, ${fmtD((a.probation_decided_at || '').slice(0, 10))}</dd></div>` : ''}
        ${a.notes && can(3) ? `<div class="full"><dt>Notes internes</dt><dd>${esc(a.notes)}</dd></div>` : ''}</dl></section>
      <div id="editzone"></div>
      <section class="panel"><div class="panel-head"><h2>${ic('timeline')}Historique</h2></div>
        ${can(3) ? `<form class="evform" id="ev"><select name="k"><option value="note">Note</option><option value="felicitation">Félicitations</option><option value="sanction">Sanction</option></select><input name="t" required placeholder="Ex. avertissement écrit pour retard en audience"><button class="btn sm">${ic('plus')}Ajouter</button></form>` : ''}
        <div class="timeline">${a.events.map(e => `<div class="ev"><span class="evi">${ic((EV[e.kind] || EV.note)[0])}</span><div><b>${esc((EV[e.kind] || EV.note)[1])}</b> · <span class="muted small">${fmtDT(e.created_at)} — ${esc(e.author || '')}</span><p>${esc(e.text)}</p></div></div>`).join('') || '<p class="muted">Aucun événement.</p>'}</div></section>
    </div><aside class="docside">
      ${can(4) ? `<section class="panel"><div class="panel-head"><h2>${ic('settings')}Gestion</h2></div><div class="actions-v">
        <button class="btn" id="edit">${ic('pencil')}Modifier la fiche</button><button class="btn ghost" id="reset">${ic('key')}Nouveau mot de passe provisoire</button></div><div id="pwz"></div></section>` : ''}
      <section class="panel"><div class="panel-head"><h2>${ic('school')}Modules</h2></div><ul class="modlist">${MODULES.map(m => `<li class="${done.has(m.key) ? 'ok' : ''}">${ic(done.has(m.key) ? 'circle-check' : 'circle')}${esc(m.title)}</li>`).join('')}</ul></section>
    </aside></div>`;
  if ($('#ev')) $('#ev').onsubmit = async e => { e.preventDefault(); try { await rpc('agent_event_add', { p_token: S.get().code, p_id: id, p_kind: e.target.k.value, p_text: e.target.t.value }); viewAgent(id); } catch (err) { toast(err.message, 1); } };
  if ($('#edit')) $('#edit').onclick = () => { $('#editzone').innerHTML = agentForm(a); bindAgentForm(id); $('#editzone').scrollIntoView({ behavior: 'smooth' }); };
  if ($('#reset')) $('#reset').onclick = async () => { if (!confirm(`Générer un nouveau mot de passe provisoire pour ${a.name} ? Ses sessions seront fermées.`)) return;
    try { const pw = await rpc('agent_reset_password', { p_token: S.get().code, p_id: id }); showCreds(a.name, a.username, pw, '#pwz'); } catch (err) { toast(err.message, 1); } };
}
