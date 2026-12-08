// ---------- Recrutement : liste et création ----------
async function viewRecruit() {
  app.innerHTML = shell(`<div class="page-head"><div><h1>Recrutement</h1><p class="muted">Créez un lien de test pour chaque candidat, puis corrigez ses réponses.</p></div></div>
    <section class="panel"><div class="panel-head"><h2>${ic('user-plus')}Nouveau candidat</h2></div>
      <form id="nc" class="newcand"><label>Nom et prénom du candidat<input name="name" required placeholder="Ex. Jack Ross"></label>
        <label>Note interne (facultatif)<input name="note" placeholder="Ex. recommandé par le Chief Deputy"></label><button class="btn primary">${ic('link-plus')}Créer le lien</button></form>
      <div id="newlink"></div></section>
    <div class="stats" id="rstats">${['Liens envoyés', 'En cours', 'Terminés', 'Admis'].map(l => `<div class="stat"><span>${l}</span><b>—</b></div>`).join('')}</div>
    <section class="panel"><div class="panel-head"><h2>${ic('users')}Candidats</h2></div><div id="clist" class="list"><p class="muted pad">Chargement…</p></div></section>`, 'rec');
  bindShell();
  const load = async () => {
    try {
      const rows = await rpc('list_candidates', { p_code: S.get().code });
      $$('#rstats .stat b').forEach((b, i) => b.textContent = [rows.length, rows.filter(r => r.status === 'en_cours').length, rows.filter(r => r.status === 'termine').length, rows.filter(r => r.decision === 'Admis').length][i]);
      $('#clist').innerHTML = rows.length ? rows.map(r => {
        const n = finalNote(r), st = { envoye: ['wait', 'send', 'Lien envoyé'], en_cours: ['wait', 'pencil', 'En cours'], termine: ['ok', 'circle-check', 'Terminé'] }[r.status];
        return `<a class="row crow" href="#/candidat/${r.id}"><span class="dicon">${ic('user')}</span><div class="rmain"><b>${esc(r.name)}</b><span>${r.perso ? 'Identité déclarée : ' + esc(r.perso) : 'Créé par ' + esc(r.created_by)}</span></div>
          <span class="rmeta">${r.submitted_at ? 'Rendu le ' + fmtDT(r.submitted_at) : 'Créé le ' + fmtDT(r.created_at)}</span>
          <span class="score">${r.qcm_total ? `${r.qcm_score}/${r.qcm_total}` : '—'}<small>QCM</small></span><span class="score">${n !== null ? n.toFixed(1) + '/20' : '—'}<small>Note</small></span>
          <span class="status ${st[0]}">${ic(st[1])}${st[2]}</span>${r.decision ? `<span class="status ${r.decision === 'Admis' ? 'ok' : r.decision === 'Refusé' ? 'bad' : 'wait'}">${esc(r.decision)}</span>` : '<span></span>'}</a>`;
      }).join('') : `<div class="empty">${ic('user-search')}<p>Aucun candidat pour l’instant.</p></div>`;
    } catch (err) { if (/Code/.test(err.message)) { S.clear(); return route(); } toast(err.message, 1); }
  };
  $('#nc').onsubmit = async e => {
    e.preventDefault(); const fd = new FormData(e.target);
    try {
      const c = await rpc('create_candidate', { p_code: S.get().code, p_name: fd.get('name'), p_note: fd.get('note'), p_author: S.get().name });
      const link = `${location.origin}${location.pathname}#/t/${c.token}`;
      $('#newlink').innerHTML = `<div class="linkbox">${ic('circle-check')}<div><b>Lien créé pour ${esc(c.name)}</b><span class="muted small">Envoyez-le au candidat. Il est personnel et ne sert qu’une fois.</span></div>
        <input readonly value="${esc(link)}"><button class="btn primary sm" id="cp">${ic('copy')}Copier</button></div>`;
      $('#cp').onclick = () => copy(link, $('#newlink input')); e.target.reset(); load();
    } catch (err) { toast(err.message, 1); }
  };
  load();
}

// note finale /20 : QCM 8 pts, questions ouvertes 4 pts, mises en situation 8 pts
function finalNote(c) {
  if (c.status !== 'termine' || !c.qcm_total) return null;
  const g = c.grades || {}, avg = ks => { const v = ks.map(k => g[k]?.n).filter(x => x !== undefined && x !== null && x !== ''); return v.length === ks.length ? v.reduce((a, b) => a + +b, 0) / v.length : null; };
  const sec = id => TEST.sections.find(s => s.id === id).items.map(i => i.k);
  const o = avg(sec('ouvertes')), s = avg(sec('situations'));
  if (o === null || s === null) return null;
  return c.qcm_score / c.qcm_total * 8 + o / 5 * 4 + s / 5 * 8;
}

// ---------- Recrutement : fiche candidat ----------
async function viewCandidate(id) {
  app.innerHTML = shell('<p class="muted">Chargement…</p>', 'rec'); bindShell();
  const H0 = location.hash; let c; try { c = await rpc('get_candidate', { p_code: S.get().code, p_id: id }); } catch (err) { return toast(err.message, 1); }
  if (location.hash !== H0) return;
  if (!c) { $('main').innerHTML = '<p>Candidat introuvable.</p>'; return; }
  const a = c.answers || {}, g = c.grades || {}, link = `${location.origin}${location.pathname}#/t/${c.token}`;
  const done = c.status === 'termine', prof = traitProfile(a);
  const sectionHTML = s => {
    if (s.type === 'fields') return `<dl class="idgrid">${s.fields.map(f => `<div><dt>${esc(f.l)}</dt><dd>${esc((a[s.id] || {})[f.k]) || '<span class="muted">—</span>'}</dd></div>`).join('')}</dl>`;
    if (s.type === 'qcm') return s.items.map((it, n) => {
      const sel = [].concat((a.qcm || {})[it.k] ?? []), key = c.key?.[it.k] || { c: [] };
      let pts = 0; if (sel.length) { if (key.m) { pts = sel.some(x => !key.c.includes(x)) ? 0 : Math.min(sel.length, 2); } else pts = sel.length === 1 && sel[0] === key.c[0] ? 2 : 0; }
      return `<div class="qc"><div class="qh"><b>${n + 1}. ${esc(it.q)}</b><span class="pts ${pts === 2 ? 'ok' : pts ? 'mid' : 'bad'}">${pts}/2</span></div><ul>${it.o.map((o, i) => {
        const isSel = sel.includes(i), isOk = key.c.includes(i);
        return `<li class="${isSel ? (isOk ? 'sel ok' : 'sel bad') : isOk ? 'miss' : ''}">${ic(isSel ? (isOk ? 'circle-check' : 'circle-x') : isOk ? 'circle-dashed-check' : 'circle')}${esc(o)}</li>`; }).join('')}</ul></div>`;
    }).join('');
    if (s.type === 'open') return s.items.map((it, n) => `<div class="qo"><b>${n + 1}. ${esc(it.q)}</b><p>${esc((a[s.id] || {})[it.k] || '') .replace(/\n/g, '<br>') || '<span class="muted">Pas de réponse</span>'}</p>
      ${s.graded ? `<div class="grade"><label>Note<select data-g="${it.k}"><option value="">—</option>${[0, 1, 2, 3, 4, 5].map(v => `<option ${String(g[it.k]?.n) === String(v) ? 'selected' : ''}>${v}</option>`).join('')}</select></label>
        <label class="grow">Commentaire<input data-gc="${it.k}" value="${esc(g[it.k]?.c || '')}" placeholder="Facultatif"></label></div>` : ''}</div>`).join('');
    if (s.type === 'likert') {
      const L = ['Pas du tout', 'Plutôt non', 'Neutre', 'Plutôt oui', 'Tout à fait'];
      return `<div class="profile">${prof.map(p => `<div class="tr"><span>${esc(p.n)}</span><div class="bar"><i style="width:${p.v}%"></i></div><b>${p.v}</b></div>`).join('')}</div>
        <details><summary>Voir les réponses détaillées</summary>${s.items.map(it => `<div class="lk2"><span>${esc(it.q)}</span><b>${L[((a.caractere || {})[it.k] || 0) - 1] || '—'}</b></div>`).join('')}
        ${s.dilemmas.map(d => `<div class="lk2"><span>${esc(d.q)}</span><b>${esc(d.o[(a.caractere || {})[d.k]]?.l || '—')}</b></div>`).join('')}</details>`;
    }
  };
  const n = finalNote(c);
  $('main').innerHTML = `<a class="back" href="#/recrutement">${ic('arrow-left')}Recrutement</a>
    <div class="page-head"><div><h1><span class="dicon">${ic('user')}</span>${esc(c.name)}</h1><p class="muted">${a.identite?.nom ? 'Identité déclarée : ' + esc(a.identite.nom) + ' · ' : ''}${done ? 'Test rendu le ' + fmtDT(c.submitted_at) : c.status === 'en_cours' ? 'Test en cours' : 'Lien pas encore ouvert'}${c.note_admin ? ' · ' + esc(c.note_admin) : ''}</p></div></div>
    <div class="docgrid"><div>${done ? TEST.sections.map(s => `<section class="panel"><div class="panel-head"><h2>${ic(s.icon)}${esc(s.name)}</h2>${s.id === 'qcm' ? `<span class="status ok">${c.qcm_score}/${c.qcm_total}</span>` : ''}</div>${sectionHTML(s)}</section>`).join('')
      : `<section class="panel"><div class="empty">${ic('hourglass')}<p>Le candidat n’a pas encore rendu son test.</p></div></section>`}</div>
    <aside class="docside"><section class="panel"><div class="panel-head"><h2>${ic('report')}Évaluation</h2></div>
      <div class="bignote">${n !== null ? n.toFixed(1) : '—'}<small>/20</small></div>
      <p class="muted small">QCM sur 8 pts, questions ouvertes sur 4 pts, mises en situation sur 8 pts. La note s’affiche quand toutes les réponses ouvertes sont notées.</p>
      <label>Décision<select id="dec"><option value="">—</option>${['Entretien', 'Admis', 'Refusé', 'Liste d’attente'].map(d => `<option ${c.decision === d ? 'selected' : ''}>${d}</option>`).join('')}</select></label>
      <label class="mt">Commentaire général<textarea id="gen" rows="3">${esc(g._comment || '')}</textarea></label>
      <div class="actions-v"><button class="btn primary" id="save" ${done ? '' : 'disabled'}>${ic('device-floppy')}Enregistrer</button></div></section>
      ${can(3) && done ? `<section class="panel"><div class="panel-head"><h2>${ic('user-check')}Admission</h2></div>${c.agent_id ? `<p>Compte agent créé.</p><a class="btn block" href="#/agent/${c.agent_id}">${ic('id')}Voir la fiche agent</a>`
        : `<p class="muted small">Crée le compte du nouvel agent (grade Probationary) et démarre son suivi probatoire.</p><label>Identifiant<input id="un" placeholder="prenom.nom"></label><button class="btn primary block mt" id="admit">${ic('user-plus')}Admettre et créer le compte</button><div id="adm"></div>`}</section>` : ''}
      <section class="panel"><div class="panel-head"><h2>${ic('link')}Lien du test</h2></div><div class="lkrow"><input readonly value="${esc(link)}"><button class="icon-btn" id="cpl">${ic('copy')}</button></div>
        <button class="btn ghost danger block mt" id="del">${ic('trash')}Supprimer le candidat</button></section></aside></div>`;
  $('#cpl').onclick = () => copy(link, $('#cpl').previousElementSibling);
  if ($('#admit')) $('#admit').onclick = async () => { const u = $('#un').value.trim().toLowerCase(); if (!/^[a-z0-9._-]{3,40}$/.test(u)) return toast('Identifiant : lettres minuscules, chiffres, point ou tiret', 1);
    try { const r = await rpc('candidate_admit', { p_token: S.get().code, p_id: id, p_username: u }); showCreds(r.name, r.username, r.temp_password, '#adm'); $('#admit').remove(); toast('Compte créé, suivi probatoire démarré'); } catch (err) { toast(err.message, 1); } };
  $('#del').onclick = async () => { if (!confirm(`Supprimer ${c.name} et ses réponses ?`)) return; try { await rpc('delete_candidate', { p_code: S.get().code, p_id: id }); toast('Candidat supprimé'); location.hash = '#/recrutement'; } catch (err) { toast(err.message, 1); } };
  $('#save').onclick = async () => {
    const grades = { _comment: $('#gen').value.trim() };
    $$('[data-g]').forEach(s => { grades[s.dataset.g] = { n: s.value === '' ? null : +s.value, c: $(`[data-gc="${s.dataset.g}"]`).value.trim() }; });
    try { await rpc('grade_candidate', { p_code: S.get().code, p_id: id, p_grades: grades, p_decision: $('#dec').value }); toast('Évaluation enregistrée'); viewCandidate(id); } catch (err) { toast(err.message, 1); }
  };
}

// ---------- Page candidat (lien public) ----------
async function viewTest(token) {
  app.innerHTML = `<div class="tpage"><p class="muted">Chargement…</p></div>`;
  let t; try { t = await rpc('get_test', { p_token: token }); } catch (err) { app.innerHTML = `<div class="tpage"><p>${esc(err.message)}</p></div>`; return; }
  const head = `<header class="thead"><img src="seal.png" alt=""><div><b>United States Marshals Service</b><span>Recrutement · District de San Andreas</span></div></header>`;
  if (!t) { app.innerHTML = `<div class="tpage">${head}<section class="panel tcard"><h2>Lien invalide</h2><p>Ce lien n’existe pas ou a été supprimé. Contactez le recruteur.</p></section></div>`; return; }
  if (t.status === 'termine') { app.innerHTML = `<div class="tpage">${head}<section class="panel tcard center">${ic('circle-check')}<h2>Test envoyé</h2><p>Merci ${esc(t.name)}, vos réponses ont bien été reçues le ${fmtDT(t.submitted_at)}. Le service vous recontactera.</p></section></div>`; return; }
  const A = t.answers || {}; let step = A._step || 0, timer;
  const secs = TEST.sections, total = secs.length;
  const save = (submit = false) => rpc('save_test', { p_token: token, p_answers: { ...A, _step: step }, p_submit: submit });
  const queue = () => { clearTimeout(timer); timer = setTimeout(() => save().then(() => { const s = $('#saved'); if (s) { s.textContent = 'Enregistré'; } }).catch(() => {}), 800); const s = $('#saved'); if (s) s.textContent = 'Enregistrement…'; };
  const L = ['Pas du tout', 'Plutôt non', 'Neutre', 'Plutôt oui', 'Tout à fait'];

  const render = () => {
    if (step === -1 || step >= total) step = 0;
    const s = secs[step], v = A[s.id] || (A[s.id] = {});
    let body = '';
    if (s.type === 'fields') body = `<div class="fields">${s.fields.map(f => f.t === 'select'
      ? `<label>${esc(f.l)}${f.req ? '<em>*</em>' : ''}<select data-k="${f.k}"><option value="">—</option>${f.opts.map(o => `<option ${v[f.k] === o ? 'selected' : ''}>${esc(o)}</option>`).join('')}</select></label>`
      : f.t === 'textarea' ? `<label class="full">${esc(f.l)}<textarea data-k="${f.k}" rows="2">${esc(v[f.k] || '')}</textarea></label>`
      : `<label>${esc(f.l)}${f.req ? '<em>*</em>' : ''}<input data-k="${f.k}" value="${esc(v[f.k] || '')}"></label>`).join('')}</div>`;
    if (s.type === 'open') body = s.items.map((it, n) => `<div class="tq"><div class="tqh"><span class="qn">${n + 1}</span>${esc(it.q)}</div><textarea data-k="${it.k}" rows="${it.big ? 5 : 3}">${esc(v[it.k] || '')}</textarea></div>`).join('');
    if (s.type === 'qcm') body = s.items.map((it, n) => { const sel = [].concat(v[it.k] ?? []);
      return `<div class="tq"><div class="tqh"><span class="qn">${n + 1}</span>${esc(it.q)}${it.m ? '<span class="multi">Plusieurs réponses possibles</span>' : ''}</div><div class="opts">${it.o.map((o, i) =>
        `<label class="opt ${sel.includes(i) ? 'on' : ''}"><input type="${it.m ? 'checkbox' : 'radio'}" name="${it.k}" data-q="${it.k}" value="${i}" ${sel.includes(i) ? 'checked' : ''}><span>${esc(o)}</span></label>`).join('')}</div></div>`; }).join('');
    if (s.type === 'likert') body = s.items.map(it => `<div class="tq lik"><div class="tqh">${esc(it.q)}</div><div class="scale">${L.map((l, i) =>
        `<label class="sc ${v[it.k] === i + 1 ? 'on' : ''}"><input type="radio" name="${it.k}" data-l="${it.k}" value="${i + 1}" ${v[it.k] === i + 1 ? 'checked' : ''}><span>${l}</span></label>`).join('')}</div></div>`).join('')
      + `<h3 class="dil">Dilemmes</h3>` + s.dilemmas.map(d => `<div class="tq"><div class="tqh">${esc(d.q)}</div><div class="opts">${d.o.map((o, i) =>
        `<label class="opt ${v[d.k] === i ? 'on' : ''}"><input type="radio" name="${d.k}" data-d="${d.k}" value="${i}" ${v[d.k] === i ? 'checked' : ''}><span>${esc(o.l)}</span></label>`).join('')}</div></div>`).join('');
    app.innerHTML = `<div class="tpage">${head}
      <nav class="stepper">${secs.map((x, i) => `<button class="${i === step ? 'on' : ''} ${i < step ? 'done' : ''}" data-step="${i}">${ic(i < step ? 'check' : x.icon)}<span>${esc(x.name)}</span></button>`).join('')}</nav>
      <div class="progress"><i style="width:${(step + 1) / total * 100}%"></i></div>
      <section class="panel tcard"><div class="panel-head"><h2>${ic(s.icon)}${esc(s.name)}</h2><span class="muted small">Étape ${step + 1} sur ${total}</span></div>
        <p class="muted">${esc(s.intro)}</p>${step === 0 ? `<p class="hello">Bonjour <b>${esc(t.name)}</b>. Vos réponses sont enregistrées automatiquement : vous pouvez fermer la page et revenir plus tard avec le même lien.</p>` : ''}
        ${body}
        <div class="tnav"><button class="btn ghost" id="prev" ${step === 0 ? 'disabled' : ''}>${ic('arrow-left')}Précédent</button><span id="saved" class="muted small"></span>
          ${step < total - 1 ? `<button class="btn primary" id="next">Suivant${ic('arrow-right')}</button>` : `<button class="btn primary" id="send">${ic('send')}Envoyer mes réponses</button>`}</div></section></div>`;
    $$('[data-k]').forEach(el => el.oninput = () => { v[el.dataset.k] = el.value; queue(); });
    $$('[data-q]').forEach(el => el.onchange = () => {
      const k = el.dataset.q; v[k] = $$(`[data-q="${k}"]`).filter(x => x.checked).map(x => +x.value);
      $$(`[data-q="${k}"]`).forEach(x => x.parentElement.classList.toggle('on', x.checked)); queue(); });
    $$('[data-l]').forEach(el => el.onchange = () => { v[el.dataset.l] = +el.value; $$(`[data-l="${el.dataset.l}"]`).forEach(x => x.parentElement.classList.toggle('on', x.checked)); queue(); });
    $$('[data-d]').forEach(el => el.onchange = () => { v[el.dataset.d] = +el.value; $$(`[data-d="${el.dataset.d}"]`).forEach(x => x.parentElement.classList.toggle('on', x.checked)); queue(); });
    const go = i => { step = i; save().catch(() => {}); render(); window.scrollTo(0, 0); };
    $$('[data-step]').forEach(b => b.onclick = () => go(+b.dataset.step));
    $('#prev').onclick = () => go(step - 1);
    if ($('#next')) $('#next').onclick = () => {
      const miss = s.type === 'fields' ? s.fields.filter(f => f.req && !(v[f.k] || '').trim()).map(f => f.l) : [];
      if (miss.length) return toast('À remplir : ' + miss.join(', '), 1);
      go(step + 1);
    };
    if ($('#send')) $('#send').onclick = async () => {
      const empty = [];
      secs.forEach(x => { const vv = A[x.id] || {};
        if (x.type === 'fields') x.fields.filter(f => f.req && !(vv[f.k] || '').trim()).forEach(() => empty.push(x.name));
        else if (x.type === 'qcm') x.items.filter(it => ![].concat(vv[it.k] ?? []).length).forEach(() => empty.push(x.name));
        else if (x.type === 'open') x.items.filter(it => !(vv[it.k] || '').trim()).forEach(() => empty.push(x.name));
        else if (x.type === 'likert') [...x.items, ...x.dilemmas].filter(it => vv[it.k] === undefined).forEach(() => empty.push(x.name)); });
      const u = [...new Set(empty)];
      if (u.length && !confirm(`Il reste des réponses vides dans : ${u.join(', ')}.\nEnvoyer quand même ?`)) return;
      if (!u.length && !confirm('Envoyer vos réponses ? Vous ne pourrez plus les modifier.')) return;
      clearTimeout(timer); $('#send').disabled = true;
      try { await save(true); viewTest(token); } catch (err) { toast(err.message, 1); $('#send').disabled = false; }
    };
  };
  render();
}
