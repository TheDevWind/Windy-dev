// ---------- Formation ----------
async function viewTraining(params) {
  const tab = params.get('t') || (can(3, true) ? 'suivi' : 'programme');
  app.innerHTML = shell(`<div class="page-head"><div><h1>Formation</h1><p class="muted">Programme probatoire : ${MODULES.length} modules pratiques.</p></div></div>
    <div class="chips tabs2"><a class="chip ${tab === 'suivi' ? 'on' : ''}" href="#/formation?t=suivi">Suivi probatoire</a><a class="chip ${tab === 'programme' ? 'on' : ''}" href="#/formation?t=programme">Programme</a><a class="chip ${tab === 'memo' ? 'on' : ''}" href="#/bibliotheque/memo">Mémo légal</a></div>
    <div id="tz"></div>`, 'for');
  bindShell();
  if (tab === 'programme') {
    $('#tz').innerHTML = `${canEdit('modules') ? `<div class="row-btns mb"><a class="btn" href="#/formation/editer/nouveau">${ic('plus')}Ajouter un module</a></div>` : ''}${MODULES.length ? '' : `<div class="panel empty">${ic('school')}<p>Aucun module pour l’instant.</p>${canEdit('modules') ? `<div class="row-btns"><a class="btn primary" href="#/formation/editer/nouveau">${ic('plus')}Créer le premier module</a><button class="btn ghost" id="restore">${ic('history')}Reprendre le programme initial</button></div>` : ''}</div>`}<div class="tiles">${MODULES.map((m, i) => `<a class="tile" href="#/formation/module/${m.key}"><span class="dicon">${ic(m.icon)}</span><div><b>${i + 1}. ${esc(m.title)}</b><span>${esc(m.objectif)}</span><span class="tag mt-s">${esc(m.duree)} · ${(m.situations || []).length} situations</span></div>${ic('chevron-right')}</a>`).join('')}</div>`;
    if ($('#restore')) $('#restore').onclick = async () => { if (!confirm(`Recharger les ${DEFAULT_MODULES.length} modules du programme initial ?`)) return; try { await saveContent('modules', { list: DEFAULT_MODULES }); toast('Programme initial rétabli'); viewTraining(params); } catch (err) { toast(err.message, 1); } };
    return;
  }
  $('#tz').innerHTML = '<p class="muted">Chargement…</p>';
  try {
    const all = await rpc('agents_list', { p_token: S.get().code });
    const mine = me().grade === 1 && !can(3, true) ? all.filter(a => a.id === me().id) : all.filter(a => a.status === 'probatoire');
    $('#tz').innerHTML = mine.length ? `<section class="panel"><div class="list">${mine.map(a => { const pct = Math.round(a.modules / MODULES.length * 100), days = Math.floor((Date.now() - new Date(a.joined_at)) / 864e5);
      return `<a class="row trow" href="#/formation/suivi/${a.id}"><span class="avatar lg">${esc(a.name[0])}</span><div class="rmain"><b>${esc(a.name)}</b><span>Entré le ${fmtD(a.joined_at)} · ${days} jour${days > 1 ? 's' : ''} de probation</span></div>
        <div class="prog"><div class="bar"><i style="width:${pct}%"></i></div><span>${a.modules}/${MODULES.length} modules</span></div>${days >= 7 && a.modules >= MODULES.length ? '<span class="status ok">Prêt pour décision</span>' : '<span class="status wait">En cours</span>'}</a>`; }).join('')}</div></section>`
      : `<div class="panel empty">${ic('school')}<p>Aucun agent en probation.</p></div>`;
  } catch (err) { toast(err.message, 1); }
}

function viewModule(key) {
  const i = MODULES.findIndex(m => m.key === key), m = MODULES[i]; if (!m) return viewTraining(new URLSearchParams());
  app.innerHTML = shell(`<a class="back noprint" href="#/formation?t=programme">${ic('arrow-left')}Programme</a>
    <div class="page-head"><div><h1><span class="dicon">${ic(m.icon)}</span>Module ${i + 1} — ${esc(m.title)}</h1><p class="muted">${esc(m.objectif)} · ${esc(m.duree)}</p></div>
      <div class="noprint row-btns"><div class="chips"><button class="chip on" data-v="fto">Fiche FTO</button><button class="chip" data-v="memo">Mémo recrue</button></div>${canEdit('modules') ? `<a class="btn" href="#/formation/editer/${m.key}">${ic('pencil')}Modifier</a>` : ''}<button class="btn" onclick="print()">${ic('printer')}Imprimer</button></div></div>
    <div id="mv"></div>
    <div class="modnav noprint">${i > 0 ? `<a class="btn ghost" href="#/formation/module/${MODULES[i - 1].key}">${ic('arrow-left')}${esc(MODULES[i - 1].title)}</a>` : '<span></span>'}${i < MODULES.length - 1 ? `<a class="btn ghost" href="#/formation/module/${MODULES[i + 1].key}">${esc(MODULES[i + 1].title)}${ic('arrow-right')}</a>` : ''}</div>`, 'for');
  bindShell();
  const memo = () => `<div class="memo"><div class="memo-head"><img src="seal.png" alt=""><div><b>MÉMO RECRUE</b><span>Module ${i + 1} — ${esc(m.title)}</span></div></div>
    ${m.schema ? `<div class="diagbox">${DIAG[m.schema]()}</div>` : ''}
    ${m.encadre ? `<div class="miranda"><div class="mlab">${esc(m.encadre.titre)}</div><p>${txtWithMiranda(m.encadre.texte)}</p>${m.encadre.note ? `<p class="mnote">${esc(m.encadre.note)}</p>` : ''}</div>` : ''}
    <h3>Les ${(m.regles || []).length} règles à retenir</h3><ol class="rules">${(m.regles || []).map(r => `<li>${esc(r)}</li>`).join('')}</ol>
    ${(m.erreurs || []).length ? `<h3>Erreurs à éviter</h3><ul class="errs">${m.erreurs.map(e => `<li>${ic('x')}${esc(e)}</li>`).join('')}</ul>` : ''}</div>`;
  const fto = () => `${''}<div class="docgrid"><div>
    ${m.encadre ? `<div class="miranda"><div class="mlab">${esc(m.encadre.titre)}</div><p>${txtWithMiranda(m.encadre.texte)}</p>${m.encadre.note ? `<p class="mnote">${esc(m.encadre.note)}</p>` : ''}</div>` : ''}
    ${m.contenu && m.contenu.replace(/<[^>]+>/g, '').trim() || /<(figure|img)/.test(m.contenu || '') ? `<section class="panel prose-ui">${richHTML(m.contenu)}</section>` : ''}
    ${(m.etapes || []).length ? `<section class="panel"><div class="panel-head"><h2>${ic('list-numbers')}Déroulé de la séance</h2><span class="tag">${esc(m.duree)}</span></div>
      <div class="steps">${(m.etapes || []).map(([t, d], k) => `<div class="step"><span class="num">${k + 1}</span><div><b>${esc(t)}</b>${d ? `<p>${esc(d)}</p>` : ''}</div></div>`).join('')}</div></section>` : ''}
    ${m.schema ? `<section class="panel"><div class="panel-head"><h2>${ic('map')}Schéma à montrer</h2></div><div class="diagbox">${DIAG[m.schema]()}</div></section>` : ''}
    <section class="panel"><div class="panel-head"><h2>${ic('route')}Situations d’entraînement</h2><span class="tag">${(m.situations || []).length}</span></div>
      ${(m.situations || []).length ? `<div class="sits">${m.situations.map((x, k) => `<article class="sit"><div class="sit-head"><b>${k + 1}. ${esc(x.titre)}</b><span class="tag lv-${esc((x.niveau || '').slice(0, 3).toLowerCase())}">${esc(x.niveau || '')}</span></div>
        <p class="brief">${ic('message-2')}<span><b>À lire à la recrue :</b> « ${esc(x.briefing)} »</span></p>
        ${x.roles ? `<p><b>Rôles.</b> ${esc(x.roles)}</p>` : ''}${x.consignes ? `<p><b>Pour le FTO.</b> ${esc(x.consignes)}</p>` : ''}<p><b>Attendu.</b> ${esc(x.attendu)}</p>
        ${x.document && DOCS[x.document] ? `<div class="sit-doc noprint"><span>${ic(DOCS[x.document].icon)} Document à rédiger : <b>${esc(DOCS[x.document].name)}</b></span><button class="btn sm" data-ex="${k}">${ic('pencil')}Rédiger en exercice</button></div>` : ''}</article>`).join('')}</div>` : '<p class="muted">Aucune situation pour ce module.</p>'}</section>
    </div><aside class="docside"><section class="panel"><div class="panel-head"><h2>${ic('target-arrow')}Objectif</h2></div><p>${esc(m.objectif)}</p></section>
      ${(m.legal || []).length ? `<section class="panel"><div class="panel-head"><h2>${ic('scale')}Cadre légal</h2></div><ul class="legal">${m.legal.map(l => `<li>${esc(l)}</li>`).join('')}</ul></section>` : ''}
      <section class="panel"><div class="panel-head"><h2>${ic('checklist')}Validation</h2></div><p class="muted small">Validé à partir de 3/5, sans critère éliminatoire manqué.</p>
        <ul class="crit">${(m.criteres || []).map(([c, e]) => `<li>${ic(e ? 'alert-octagon' : 'circle-check')}<span>${esc(c)}${e ? ' <em>éliminatoire</em>' : ''}</span></li>`).join('')}</ul></section>
      <section class="panel"><div class="panel-head"><h2>${ic('book')}Règles clés</h2></div><ol class="rules sm">${(m.regles || []).map(r => `<li>${esc(r)}</li>`).join('')}</ol></section></aside></div>`;
  const show = v => { $('#mv').innerHTML = v === 'memo' ? memo() : fto(); $$('[data-v]').forEach(b => b.classList.toggle('on', b.dataset.v === v));
    $$('[data-ex]').forEach(b => b.onclick = () => { const x = m.situations[+b.dataset.ex]; startExercise(x.document, x, `Module ${i + 1}`); }); };
  $$('[data-v]').forEach(b => b.onclick = () => show(b.dataset.v)); show('fto');
}

async function viewTrainee(id) {
  app.innerHTML = shell('<p class="muted">Chargement…</p>', 'for'); bindShell();
  const H0 = location.hash; let a; try { a = await rpc('agent_get', { p_token: S.get().code, p_id: id }); } catch (err) { return toast(err.message, 1); }
  if (!a || location.hash !== H0) return;
  const isFto = can(3, true), byMod = {};
  a.validations.slice().reverse().forEach(v => byMod[v.module] = v);
  const nOk = MODULES.filter(m => byMod[m.key] && byMod[m.key].score >= 3 && byMod[m.key].elim_ok).length;
  const days = Math.floor((Date.now() - new Date(a.joined_at)) / 864e5), fautes = a.evals.filter(e => e.faute_grave).length;
  const avg = a.evals.length ? (a.evals.reduce((s, e) => { const v = Object.values(e.scores).map(Number).filter(Boolean); return s + (v.length ? v.reduce((x, y) => x + y, 0) / v.length : 0); }, 0) / a.evals.length).toFixed(1) : '—';
  $('main').innerHTML = `<a class="back" href="#/formation">${ic('arrow-left')}Suivi probatoire</a>
    <div class="page-head"><div class="who-head"><span class="avatar xl">${esc(a.name[0])}</span><div><h1>${esc(a.name)}</h1><p class="muted">${esc(GRADES[a.grade])} · entré le ${fmtD(a.joined_at)}</p></div></div><a class="btn ghost" href="#/agent/${a.id}">${ic('id')}Fiche agent</a></div>
    <div class="stats">${[['Jours de probation', days + (days < 7 ? ' / 7 min.' : '')], ['Modules validés', `${nOk}/${MODULES.length}`], ['Moyenne quotidienne', avg + (avg !== '—' ? '/5' : '')], ['Fautes graves', fautes]].map(([l, v]) => `<div class="stat"><span>${l}</span><b>${v}</b></div>`).join('')}</div>
    <div class="docgrid"><div>
      <section class="panel"><div class="panel-head"><h2>${ic('school')}Modules</h2></div><div class="modgrid">${MODULES.map((m, i) => { const v = byMod[m.key], ok = v && v.score >= 3 && v.elim_ok;
        return `<div class="modc ${v ? (ok ? 'ok' : 'ko') : ''}"><a href="#/formation/module/${m.key}">${ic(m.icon)}<b>${i + 1}. ${esc(m.title)}</b></a><span>${v ? `${ok ? 'Validé' : 'À reprendre'} · ${v.score}/5 · ${esc(v.fto_name || '')}` : 'Non passé'}</span></div>`; }).join('')}</div></section>
      ${isFto ? `<section class="panel"><div class="panel-head"><h2>${ic('circle-check')}Valider un module</h2></div><form id="vm" class="fields">
        <label>Module<select name="m" required>${MODULES.map(m => `<option value="${m.key}">${esc(m.title)}</option>`).join('')}</select></label>
        <label>Note<select name="s">${[5, 4, 3, 2, 1].map(n => `<option>${n}</option>`).join('')}</select></label>
        <label class="check full"><input type="checkbox" name="e"><span>Un critère éliminatoire a été manqué</span></label>
        <label class="full">Commentaire<input name="c" placeholder="Points forts, points à revoir"></label><div class="actions full"><button class="btn primary">Enregistrer</button></div></form></section>
      <section class="panel"><div class="panel-head"><h2>${ic('calendar-check')}Évaluation du jour</h2></div><form id="de">
        <div class="evgrid">${COMPETENCES.map((c, k) => `<label>${esc(c)}<select data-c="${k}"><option value="">—</option>${[1, 2, 3, 4, 5].map(n => `<option>${n}</option>`).join('')}</select></label>`).join('')}</div>
        <div class="fields mt"><label>Date<input type="date" name="d" value="${new Date().toISOString().slice(0, 10)}"></label><span></span>
        <label class="full">Points forts<input name="f"></label><label class="full">Points à travailler<input name="t"></label>
        <label class="check full"><input type="checkbox" name="g"><span>Faute grave constatée</span></label><label class="full">Détail de la faute<input name="gd"></label></div>
        <div class="actions"><button class="btn primary">Enregistrer l’évaluation</button></div></form></section>` : ''}
      <section class="panel"><div class="panel-head"><h2>${ic('history')}Historique</h2></div><div class="timeline">${[...a.evals.map(e => ({ d: e.eval_date + 'T12:00', k: 'e', e })), ...a.validations.map(v => ({ d: v.created_at, k: 'v', v }))].sort((x, y) => y.d.localeCompare(x.d)).map(x => x.k === 'e'
        ? `<div class="ev"><span class="evi ${x.e.faute_grave ? 'bad' : ''}">${ic(x.e.faute_grave ? 'alert-triangle' : 'calendar')}</span><div><b>Évaluation du ${fmtD(x.e.eval_date)}</b> · <span class="muted small">${esc(x.e.fto_name || '')}</span>
            <p class="small">${COMPETENCES.map((c, k) => x.e.scores[k] ? `${esc(c)} ${x.e.scores[k]}/5` : '').filter(Boolean).join(' · ') || '—'}</p>${x.e.forts ? `<p class="small"><b>+</b> ${esc(x.e.forts)}</p>` : ''}${x.e.travailler ? `<p class="small"><b>À travailler :</b> ${esc(x.e.travailler)}</p>` : ''}${x.e.faute_grave ? `<p class="small bad">Faute grave : ${esc(x.e.faute_detail || '')}</p>` : ''}</div>${can(3) ? `<button class="icon-btn del" data-del="eval:${x.e.id}">${ic('trash')}</button>` : ''}</div>`
        : `<div class="ev"><span class="evi ${x.v.score >= 3 && x.v.elim_ok ? 'ok' : 'bad'}">${ic('school')}</span><div><b>${esc(MODULES.find(m => m.key === x.v.module)?.title || x.v.module)}</b> · ${x.v.score}/5 ${x.v.elim_ok ? '' : '· éliminatoire manqué'} · <span class="muted small">${fmtDT(x.v.created_at)} — ${esc(x.v.fto_name || '')}</span>${x.v.comment ? `<p class="small">${esc(x.v.comment)}</p>` : ''}</div>${can(3) ? `<button class="icon-btn del" data-del="val:${x.v.id}">${ic('trash')}</button>` : ''}</div>`).join('') || '<p class="muted">Rien pour l’instant.</p>'}</div></section>
    </div><aside class="docside">
      <section class="panel"><div class="panel-head"><h2>${ic('flag')}Décision de fin de probation</h2></div>
        ${a.probation_decision ? `<p><b>${esc(a.probation_decision)}</b><br><span class="muted small">${esc(a.probation_decided_by)} — ${fmtDT(a.probation_decided_at)}</span></p>` : `<p class="muted small">${days >= 7 && nOk >= MODULES.length && !fautes ? 'Les conditions de titularisation sont remplies.' : `Conditions : 7 jours minimum, ${MODULES.length} modules validés, aucune faute grave.`}</p>`}
        ${can(3) ? `<label>Décision<select id="dec"><option value="">—</option><option>Titularisation</option><option>Prolongation</option><option>Fin de contrat</option></select></label><button class="btn primary block mt" id="decide">Enregistrer la décision</button>` : ''}</section>
    </aside></div>`;
  const reload = () => viewTrainee(id);
  if ($('#vm')) $('#vm').onsubmit = async e => { e.preventDefault(); const f = e.target;
    try { await rpc('module_validate', { p_token: S.get().code, p_id: id, p_module: f.m.value, p_score: +f.s.value, p_elim_ok: !f.e.checked, p_comment: f.c.value }); toast('Module enregistré'); reload(); } catch (err) { toast(err.message, 1); } };
  if ($('#de')) $('#de').onsubmit = async e => { e.preventDefault(); const f = e.target, sc = {}; $$('[data-c]').forEach(s => { if (s.value) sc[s.dataset.c] = +s.value; });
    try { await rpc('eval_add', { p_token: S.get().code, p_id: id, p_date: f.d.value, p_scores: sc, p_forts: f.f.value, p_travailler: f.t.value, p_faute: f.g.checked, p_detail: f.gd.value }); toast('Évaluation enregistrée'); reload(); } catch (err) { toast(err.message, 1); } };
  $$('[data-del]').forEach(b => b.onclick = async () => { if (!confirm('Supprimer cette entrée ?')) return; const [k, r] = b.dataset.del.split(':');
    try { await rpc('training_delete', { p_token: S.get().code, p_kind: k, p_row: r }); reload(); } catch (err) { toast(err.message, 1); } });
  if ($('#decide')) $('#decide').onclick = async () => { const d = $('#dec').value; if (!d) return toast('Choisissez une décision', 1); if (!confirm(`Confirmer : ${d} pour ${a.name} ?`)) return;
    try { await rpc('probation_decide', { p_token: S.get().code, p_id: id, p_decision: d }); toast('Décision enregistrée'); reload(); } catch (err) { toast(err.message, 1); } };
}
