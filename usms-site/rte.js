// ---------- Éditeur de texte visuel (images, schémas, tableaux) ----------
const RICH_TAGS = new Set(['P', 'BR', 'B', 'STRONG', 'I', 'EM', 'U', 'S', 'H2', 'H3', 'H4', 'UL', 'OL', 'LI', 'BLOCKQUOTE', 'TABLE', 'THEAD', 'TBODY', 'TR', 'TH', 'TD', 'FIGURE', 'FIGCAPTION', 'IMG', 'DIV', 'SPAN', 'HR', 'A', 'MARK']);
const DROP_TAGS = new Set(['SCRIPT', 'STYLE', 'IFRAME', 'OBJECT', 'EMBED', 'SVG', 'MATH', 'TEMPLATE', 'LINK', 'META', 'FORM', 'INPUT', 'BUTTON', 'TEXTAREA', 'SELECT', 'VIDEO', 'AUDIO']);
const CLASS_OK = /^(fig|schema|s|m|l|left|right|callout|miranda|mlab|mnote|tscroll|dtable|note|warn|ok)$/;
function sanitize(html) {
  const doc = new DOMParser().parseFromString(`<div>${html || ''}</div>`, 'text/html'), root = doc.body.firstChild;
  (function walk(el) {
    [...el.childNodes].forEach(c => {
      if (c.nodeType === 3) return;
      if (c.nodeType !== 1) return c.remove();
      if (DROP_TAGS.has(c.tagName)) return c.remove();
      walk(c);
      if (!RICH_TAGS.has(c.tagName)) { c.replaceWith(...c.childNodes); return; }
      [...c.attributes].forEach(a => {
        const k = a.name.toLowerCase(), v = a.value;
        const ok = k === 'class' || (k === 'colspan' || k === 'rowspan') && /^\d+$/.test(v) || k === 'data-schema' && c.tagName === 'FIGURE'
          || k === 'src' && c.tagName === 'IMG' && /^(\/api\/img\/[a-z0-9-]+|https:\/\/[^"'\s]+)$/i.test(v) || k === 'alt' || k === 'href' && c.tagName === 'A' && /^https?:\/\//i.test(v);
        if (!ok) c.removeAttribute(a.name);
      });
      if (c.hasAttribute('class')) { const cl = c.getAttribute('class').split(/\s+/).filter(x => CLASS_OK.test(x)).join(' '); cl ? c.setAttribute('class', cl) : c.removeAttribute('class'); }
      if (c.tagName === 'A') { c.setAttribute('target', '_blank'); c.setAttribute('rel', 'noopener'); }
      if (c.tagName === 'IMG' && !c.getAttribute('src')) c.remove();
    });
  })(root);
  return root.innerHTML;
}
const schemaOf = fig => { try { return JSON.parse(decodeURIComponent(fig.getAttribute('data-schema') || '')); } catch { return null; } };
// Rendu final : nettoie, dessine les schémas, numérote les titres
function richHTML(html, opts = {}) {
  const box = document.createElement('div'); box.innerHTML = sanitize(html);
  $$('figure.schema', box).forEach(f => { const d = schemaOf(f); if (d) f.insertAdjacentHTML('afterbegin', SCHEMA.render(d)); });
  $$('table', box).forEach(t => { t.classList.add('dtable'); if (!t.parentElement.classList.contains('tscroll')) { const w = document.createElement('div'); w.className = 'tscroll'; t.replaceWith(w); w.appendChild(t); } });
  const toc = []; let k = 0; $$('h2', box).forEach(h => { h.id = 's' + (k++); toc.push([h.id, h.textContent]); });
  return opts.toc ? { html: box.innerHTML, toc } : box.innerHTML;
}
const MIRANDA_HTML = () => `<div class="miranda" contenteditable="false"><div class="mlab">Droits Miranda — texte à lire</div>${MIRANDA.split('\n').map(x => `<p>${esc(x)}</p>`).join('')}</div><p><br></p>`;

function createRTE(host, html, opts = {}) {
  host.innerHTML = `<div class="rte"><div class="rte-bar">
      <select class="rte-block" title="Style du paragraphe"><option value="p">Texte</option><option value="h2">Titre</option><option value="h3">Sous-titre</option><option value="h4">Petit titre</option></select>
      <span class="rte-sep"></span>
      <button type="button" data-cmd="bold" title="Gras (Ctrl+B)"><b>G</b></button><button type="button" data-cmd="italic" title="Italique (Ctrl+I)"><i>I</i></button><button type="button" data-cmd="underline" title="Souligné (Ctrl+U)"><u>S</u></button><button type="button" data-cmd="hilite" title="Surligner">${ic('highlight')}</button>
      <span class="rte-sep"></span>
      <button type="button" data-cmd="insertUnorderedList" title="Liste à puces">${ic('list')}</button><button type="button" data-cmd="insertOrderedList" title="Liste numérotée">${ic('list-numbers')}</button><button type="button" data-cmd="callout" title="Encadré">${ic('quote')}</button><button type="button" data-cmd="hr" title="Séparateur">${ic('separator-horizontal')}</button>
      <span class="rte-sep"></span>
      <button type="button" data-cmd="table" title="Tableau">${ic('table')}</button><label class="rte-file" title="Image">${ic('photo')}<span>Image</span><input type="file" accept="image/*" hidden></label><button type="button" data-cmd="schema" title="Schéma" class="wide">${ic('vector-triangle')}<span>Schéma</span></button><button type="button" data-cmd="miranda" title="Droits Miranda" class="wide">${ic('scale')}<span>Miranda</span></button>
      <span class="rte-sep"></span>
      <button type="button" data-cmd="removeFormat" title="Effacer la mise en forme">${ic('clear-formatting')}</button><button type="button" data-cmd="undo" title="Annuler">${ic('arrow-back-up')}</button><button type="button" data-cmd="redo" title="Rétablir">${ic('arrow-forward-up')}</button>
    </div><div class="rte-tbl hide">Tableau : <button type="button" data-t="row">+ Ligne</button><button type="button" data-t="col">+ Colonne</button><button type="button" data-t="delrow">− Ligne</button><button type="button" data-t="delcol">− Colonne</button><button type="button" data-t="deltable">Supprimer le tableau</button></div>
    <div class="rte-area prose-ui" contenteditable="true" spellcheck="true"></div>
    <div class="rte-fig hide"><button type="button" data-f="s">Petit</button><button type="button" data-f="m">Moyen</button><button type="button" data-f="l">Pleine largeur</button><button type="button" data-f="edit" class="only-schema">${ic('pencil')}Modifier le schéma</button><button type="button" data-f="del" class="danger">${ic('trash')}Retirer</button></div></div>`;
  const area = $('.rte-area', host), bar = $('.rte-bar', host), figbar = $('.rte-fig', host), tblbar = $('.rte-tbl', host);
  document.execCommand('defaultParagraphSeparator', false, 'p');
  const hydrate = () => {
    $$('figure', area).forEach(f => { f.setAttribute('contenteditable', 'false'); let cap = $('figcaption', f); if (!cap) { cap = document.createElement('figcaption'); f.appendChild(cap); } cap.setAttribute('contenteditable', 'true'); cap.dataset.ph = 'Légende (facultatif)';
      if (f.classList.contains('schema')) { $$('svg', f).forEach(s => s.remove()); const d = schemaOf(f); if (d) f.insertAdjacentHTML('afterbegin', SCHEMA.render(d)); } });
    $$('.miranda', area).forEach(m => m.setAttribute('contenteditable', 'false'));
  };
  area.innerHTML = sanitize(html) || '<p><br></p>'; hydrate();
  let range = null, curFig = null;
  const keep = () => { const s = getSelection(); if (s.rangeCount && area.contains(s.anchorNode)) range = s.getRangeAt(0).cloneRange(); };
  const restore = () => { area.focus(); if (range) { const s = getSelection(); s.removeAllRanges(); s.addRange(range); } };
  const insertHTML = h => { restore(); document.execCommand('insertHTML', false, h); hydrate(); opts.onChange?.(); };
  const blockOf = n => { while (n && n !== area) { if (n.nodeType === 1 && /^(P|H2|H3|H4|LI|BLOCKQUOTE|TD|TH)$/.test(n.tagName)) return n; n = n.parentNode; } return null; };
  const refresh = () => {
    const s = getSelection(); if (!s.rangeCount || !area.contains(s.anchorNode)) return;
    const b = blockOf(s.anchorNode); $('.rte-block', host).value = b && /^H[234]$/.test(b.tagName) ? b.tagName.toLowerCase() : 'p';
    ['bold', 'italic', 'underline', 'insertUnorderedList', 'insertOrderedList'].forEach(c => $(`[data-cmd="${c}"]`, bar).classList.toggle('on', document.queryCommandState(c)));
    tblbar.classList.toggle('hide', !s.anchorNode.parentElement?.closest('td,th'));
  };
  document.addEventListener('selectionchange', () => { if (document.activeElement === area || area.contains(document.activeElement)) { keep(); refresh(); } });
  bar.addEventListener('mousedown', e => { if (e.target.closest('button')) e.preventDefault(); });
  tblbar.addEventListener('mousedown', e => e.preventDefault()); figbar.addEventListener('mousedown', e => e.preventDefault());
  $('.rte-block', host).onchange = e => { restore(); document.execCommand('formatBlock', false, e.target.value); opts.onChange?.(); };
  $$('[data-cmd]', bar).forEach(b => b.onclick = () => {
    const c = b.dataset.cmd; restore();
    if (c === 'callout') { const bl = blockOf(getSelection().anchorNode); document.execCommand('formatBlock', false, bl && bl.closest('blockquote') ? 'p' : 'blockquote'); }
    else if (c === 'hilite') { const inMark = getSelection().anchorNode?.parentElement?.closest('mark'); if (inMark) inMark.replaceWith(...inMark.childNodes); else { const t = getSelection().toString(); if (t) document.execCommand('insertHTML', false, `<mark>${esc(t)}</mark>`); } }
    else if (c === 'hr') document.execCommand('insertHTML', false, '<hr><p><br></p>');
    else if (c === 'table') document.execCommand('insertHTML', false, `<table><thead><tr><th>Colonne 1</th><th>Colonne 2</th><th>Colonne 3</th></tr></thead><tbody>${'<tr><td><br></td><td><br></td><td><br></td></tr>'.repeat(2)}</tbody></table><p><br></p>`);
    else if (c === 'miranda') document.execCommand('insertHTML', false, MIRANDA_HTML());
    else if (c === 'schema') { const r = range; SCHEMA.open(null, d => { range = r; insertHTML(figHTML(d)); }); return; }
    else document.execCommand(c, false, null);
    hydrate(); refresh(); opts.onChange?.();
  });
  const figHTML = d => `<figure class="fig schema l" data-schema="${encodeURIComponent(JSON.stringify(d))}"><figcaption>${esc(d.title || '')}</figcaption></figure><p><br></p>`;
  const addImages = async files => { for (const f of files) { if (!/^image\//.test(f.type)) continue; try { toast('Envoi de l’image…'); const url = await uploadImage(f); insertHTML(`<figure class="fig m"><img src="${url}" alt=""><figcaption></figcaption></figure><p><br></p>`); toast('Image ajoutée'); } catch (err) { toast(err.message, 1); } } };
  $('.rte-file input', host).onchange = e => { addImages([...e.target.files]); e.target.value = ''; };
  area.addEventListener('paste', e => {
    const files = [...(e.clipboardData?.files || [])]; if (files.length) { e.preventDefault(); keep(); return addImages(files); }
    const h = e.clipboardData?.getData('text/html'); if (h) { e.preventDefault(); document.execCommand('insertHTML', false, sanitize(h).replace(/ class="[^"]*"/g, '')); hydrate(); }
  });
  area.addEventListener('drop', e => { const files = [...(e.dataTransfer?.files || [])].filter(f => /^image\//.test(f.type)); if (!files.length) return; e.preventDefault();
    const r = document.caretRangeFromPoint?.(e.clientX, e.clientY); if (r) range = r; addImages(files); });
  area.addEventListener('input', () => opts.onChange?.());
  // barre des figures
  const placeFig = () => { if (!curFig) return figbar.classList.add('hide'); const a = area.getBoundingClientRect(), r = curFig.getBoundingClientRect(); figbar.classList.remove('hide'); figbar.style.top = (r.top - a.top + area.offsetTop + 8) + 'px'; figbar.style.left = (r.left - a.left + 8) + 'px'; $('.only-schema', figbar).style.display = curFig.classList.contains('schema') ? '' : 'none'; };
  area.addEventListener('click', e => { const f = e.target.closest('figure'); if (e.target.closest('figcaption')) return; $$('figure.on', area).forEach(x => x.classList.remove('on')); curFig = f && area.contains(f) ? f : null; if (curFig) curFig.classList.add('on'); placeFig(); });
  area.addEventListener('dblclick', e => { const f = e.target.closest('figure.schema'); if (f) editFig(f); });
  const editFig = f => SCHEMA.open(schemaOf(f), d => { f.setAttribute('data-schema', encodeURIComponent(JSON.stringify(d))); const cap = $('figcaption', f); if (cap && !cap.textContent.trim()) cap.textContent = d.title || ''; hydrate(); placeFig(); opts.onChange?.(); });
  $$('[data-f]', figbar).forEach(b => b.onclick = () => { if (!curFig) return; const a = b.dataset.f;
    if (a === 'del') { curFig.remove(); curFig = null; } else if (a === 'edit') return editFig(curFig); else { curFig.classList.remove('s', 'm', 'l'); curFig.classList.add(a); }
    placeFig(); opts.onChange?.(); });
  document.addEventListener('scroll', placeFig, { passive: true });
  // tableaux
  $$('[data-t]', tblbar).forEach(b => b.onclick = () => {
    const cell = getSelection().anchorNode?.parentElement?.closest('td,th'); if (!cell) return; const tr = cell.parentElement, table = cell.closest('table'), idx = [...tr.children].indexOf(cell), a = b.dataset.t;
    if (a === 'row') { const nr = document.createElement('tr'); nr.innerHTML = [...tr.children].map(() => '<td><br></td>').join(''); (tr.parentElement.tagName === 'THEAD' ? table.tBodies[0] || table.createTBody() : tr.parentElement).insertBefore(nr, tr.parentElement.tagName === 'THEAD' ? (table.tBodies[0]?.firstChild || null) : tr.nextSibling); }
    if (a === 'col') $$('tr', table).forEach(r => { const c = document.createElement(r.parentElement.tagName === 'THEAD' ? 'th' : 'td'); c.innerHTML = '<br>'; r.insertBefore(c, r.children[idx + 1] || null); });
    if (a === 'delrow' && tr.parentElement.tagName !== 'THEAD') tr.remove();
    if (a === 'delcol') { $$('tr', table).forEach(r => r.children[idx]?.remove()); if (!$('td,th', table)) table.remove(); }
    if (a === 'deltable') table.remove();
    refresh(); opts.onChange?.();
  });
  return {
    getHTML() { const c = area.cloneNode(true); $$('svg', c).forEach(s => s.remove()); $$('[contenteditable]', c).forEach(x => x.removeAttribute('contenteditable')); $$('figure.on', c).forEach(x => x.classList.remove('on')); $$('[data-ph]', c).forEach(x => x.removeAttribute('data-ph'));
      return sanitize(c.innerHTML).replace(/<p><br><\/p>$/,''); },
    setHTML(h) { area.innerHTML = sanitize(h) || '<p><br></p>'; hydrate(); },
    focus() { area.focus(); }, area,
  };
}
