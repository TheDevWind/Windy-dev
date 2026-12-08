// Test de recrutement USMS — v1. Les bonnes réponses du QCM ne sont PAS ici : elles sont stockées et corrigées côté serveur.
window.TEST = {
  version: 'v1',
  traits: ['Intégrité', 'Sang-froid', 'Discipline', 'Esprit d’équipe', 'Initiative', 'Empathie'],
  sections: [
    { id: 'identite', name: 'Identité', icon: 'id-badge-2', intro: 'Renseignez vos informations personnelles.', type: 'fields', fields: [
      { k: 'nom', l: 'Nom et prénom', req: 1 },
      { k: 'age', l: 'Âge', req: 1 },
      { k: 'naissance', l: 'Lieu de naissance' },
      { k: 'anciennete', l: 'Depuis combien de temps résidez-vous dans l’État ?', req: 1 },
      { k: 'parcours', l: 'Emplois, services ou entreprises précédents', t: 'textarea' },
      { k: 'casier', l: 'Casier judiciaire', t: 'select', opts: ['Vierge', 'Infractions mineures', 'Délits ou crimes'], req: 1 },
      { k: 'ppa', l: 'Permis de port d’arme (PPA)', t: 'select', opts: ['Oui', 'Non', 'En cours'], req: 1 },
      { k: 'dispo', l: 'Disponibilités habituelles (jours, heures)', req: 1 },
      { k: 'discord', l: 'Téléphone ou moyen de contact', req: 1 },
    ]},
    { id: 'histoire', name: 'Parcours et motivations', icon: 'book-2', intro: 'Il n’y a pas de bonne ou de mauvaise réponse : le jury souhaite mieux vous connaître.', type: 'open', items: [
      { k: 'h1', q: 'Présentez votre parcours : d’où venez-vous, qu’avez-vous fait jusqu’ici, qu’est-ce qui vous amène à postuler ?', big: 1 },
      { k: 'h2', q: 'Pourquoi souhaitez-vous rejoindre l’USMS plutôt que le LSPD ou le BCSO ?' },
      { k: 'h3', q: 'Citez trois qualités et deux défauts qui vous caractérisent.' },
      { k: 'h4', q: 'Comment vos proches vous décriraient-ils en trois mots ?' },
      { k: 'h5', q: 'Qu’est-ce qui pourrait vous faire quitter le service ?' },
      { k: 'h6', q: 'Quelle unité vous attire à terme (Fugitive Task Force, Internal Affairs, Judicial Security) et pourquoi ?' },
    ]},
    { id: 'qcm', name: 'Connaissances', icon: 'scale', intro: 'Chaque question vaut 2 points. Pour les questions à plusieurs réponses, chaque bonne réponse rapporte 1 point, mais une seule réponse fausse cochée donne 0 à la question.', type: 'qcm', items: [
      { k: 'q1', q: 'Dans quels cadres doit-on utiliser les codes 2 ou 3 ?', m: 1, o: ['Dans tous nos déplacements', 'Lors des convois', 'Lors des transports de VIP', 'Lorsque j’ai besoin de me déplacer vite mais sans urgence'] },
      { k: 'q2', q: 'En tant qu’USMS, le fait de m’identifier lorsque je suis en service est-il obligatoire ?', o: ['Oui', 'Non'] },
      { k: 'q3', q: 'Lorsque je suis en mission, suis-je soumis aux mêmes lois que les autres citoyens ?', o: ['Oui', 'Non'] },
      { k: 'q4', q: 'Lors d’une arrestation hors mission (ex. flagrant délit), que dois-je faire ?', m: 1, o: ['Notifier ses droits Miranda à l’individu', 'Appeler des renforts', 'Signaler la situation aux services de police', 'Rien de tout cela'] },
      { k: 'q5', q: 'De quel service public l’USMS dépend-il ?', o: ['Du gouvernement', 'Du DOJ', 'Du LSPD', 'Du BCSO'] },
      { k: 'q6', q: 'De quel pouvoir l’USMS dépend-il ?', o: ['Du pouvoir judiciaire', 'Du pouvoir législatif', 'Du pouvoir exécutif'] },
      { k: 'q7', q: 'Les lois adoptées sont-elles rétroactives ?', o: ['Oui', 'Non'] },
      { k: 'q8', q: 'En combien de temps une mise en accusation doit-elle être faite dans le cadre de l’impeachment ?', o: ['24 heures', '48 heures', '7 jours'] },
      { k: 'q9', q: 'Dans quels cas peut-on arrêter une personne ?', o: ['En cas de simple soupçon', 'En flagrance ou sur mandat d’arrêt valide', 'Si elle refuse de répondre aux questions', 'Si elle a un casier chargé'] },
      { k: 'q10', q: 'Quelle est la durée maximale d’une rétention sur place pour vérification ?', o: ['5 UP', '10 UP', '30 UP', '2 heures'] },
      { k: 'q11', q: 'Un suspect avoue avant la lecture de ses droits Miranda. Que valent ses aveux ?', o: ['Ils sont valables', 'Ils valent seulement s’il les répète', 'Ils ne peuvent pas être utilisés contre lui'] },
      { k: 'q12', q: 'Le suspect demande un avocat qui tarde à arriver. Peut-on l’interroger sur les faits ?', o: ['Oui, après 15 UP', 'Non, pas sans son avocat', 'Oui, si le procureur l’autorise par radio'] },
      { k: 'q13', q: 'Quelle signature est obligatoire sur un mandat ?', o: ['Celle du juge', 'Celle de l’US Marshal', 'Celle du gouverneur'] },
      { k: 'q14', q: 'Un suspect s’enfuit à pied, sans arme visible. Pouvez-vous tirer ?', o: ['Oui, après sommation', 'Oui, dans les jambes', 'Non'] },
      { k: 'q15', q: 'Un mandat comporte une petite faute sur le prénom, mais la photo et la date de naissance correspondent. Que faites-vous ?', o: ['Je l’exécute : c’est une faute de plume', 'Je refuse : c’est un vice de forme', 'J’attends un nouveau mandat'] },
    ]},
    { id: 'ouvertes', name: 'Questions ouvertes', icon: 'pencil', intro: 'Répondez avec vos mots, en quelques phrases.', type: 'open', graded: 1, items: [
      { k: 'o1', q: 'L’arrestation est-elle une privation de liberté ? Si oui, qu’est-ce que cela implique ?' },
      { k: 'o2', q: 'Un Deputy US Marshal a-t-il le droit de garder son insigne et ses armes hors service ? Justifie.' },
      { k: 'o3', q: 'Explique la différence entre une rétention sur place et une arrestation.' },
      { k: 'o4', q: 'Qu’est-ce qu’un vice de procédure ? Donne un exemple et sa conséquence.' },
    ]},
    { id: 'situations', name: 'Mises en situation', icon: 'route', intro: 'Décrivez ce que vous faites, dans l’ordre, et pourquoi.', type: 'open', graded: 1, items: [
      { k: 's1', q: 'Pendant un transfert, le détenu vous propose 10 000 $ pour le laisser partir. Votre coéquipier semble hésiter. Que faites-vous ?', big: 1 },
      { k: 's2', q: 'Vous arrivez en renfort : un agent du LSPD frappe un suspect déjà menotté au sol. Que faites-vous, sur le moment et après ?', big: 1 },
      { k: 's3', q: 'Votre supérieur vous donne un ordre que vous pensez contraire à la loi. Comment réagissez-vous ?', big: 1 },
      { k: 's4', q: 'Vous devez exécuter un mandat d’arrêt contre un ami proche. Comment gérez-vous la situation ?', big: 1 },
      { k: 's5', q: 'En pleine audience, un proche de l’accusé se lève et menace le juge. Que faites-vous ?', big: 1 },
      { k: 's6', q: 'Vous découvrez une erreur importante dans un rapport déjà transmis au procureur. Que faites-vous ?', big: 1 },
    ]},
    { id: 'caractere', name: 'Caractère', icon: 'user-heart', intro: 'Pour chaque phrase, indiquez si elle vous décrit. Répondez spontanément : il n’y a pas de bonne réponse.', type: 'likert', items: [
      { k: 'l1', q: 'Une règle reste une règle, même quand personne ne regarde.', t: 0, s: 1 },
      { k: 'l2', q: 'Un petit arrangement peut être acceptable si personne n’est lésé.', t: 0, s: -1 },
      { k: 'l3', q: 'Je garde mon calme quand on me provoque.', t: 1, s: 1 },
      { k: 'l4', q: 'Sous pression, j’ai tendance à agir avant de réfléchir.', t: 1, s: -1 },
      { k: 'l5', q: 'J’exécute un ordre même si je ne le comprends pas tout de suite.', t: 2, s: 1 },
      { k: 'l6', q: 'Je préfère faire les choses à ma façon.', t: 2, s: -1 },
      { k: 'l7', q: 'Je préfère réussir en équipe que briller seul.', t: 3, s: 1 },
      { k: 'l8', q: 'Je supporte mal qu’on corrige mon travail.', t: 3, s: -1 },
      { k: 'l9', q: 'Je propose des solutions sans attendre qu’on me le demande.', t: 4, s: 1 },
      { k: 'l10', q: 'J’attends des consignes précises avant d’agir.', t: 4, s: -1 },
      { k: 'l11', q: 'Je cherche à comprendre pourquoi une personne en est arrivée là.', t: 5, s: 1 },
      { k: 'l12', q: 'Un suspect mérite d’être traité durement.', t: 5, s: -1 },
    ], dilemmas: [
      { k: 'd1', q: 'Votre coéquipier commet une faute légère en intervention. Vous…', o: [
        { l: 'le couvrez : on se serre les coudes', w: { 0: -2, 3: 2 } },
        { l: 'lui en parlez seul à seul après la mission', w: { 0: 1, 3: 2, 5: 1 } },
        { l: 'le signalez immédiatement à votre hiérarchie', w: { 0: 2, 2: 2, 3: -1 } }] },
      { k: 'd2', q: 'Une poursuite devient dangereuse pour les civils. Vous…', o: [
        { l: 'continuez : il ne doit pas s’échapper', w: { 4: 2, 1: -2 } },
        { l: 'abandonnez et transmettez son signalement', w: { 1: 2, 2: 1, 5: 1 } },
        { l: 'demandez l’ordre du chef d’opération', w: { 2: 2, 1: 1, 4: -1 } }] },
      { k: 'd3', q: 'Un suspect en pleurs dit qu’il a volé pour nourrir sa famille. Vous…', o: [
        { l: 'appliquez la loi sans en tenir compte', w: { 2: 2, 5: -2 } },
        { l: 'l’interpellez, mais le mentionnez dans votre rapport', w: { 0: 1, 2: 1, 5: 2 } },
        { l: 'le laissez partir avec un avertissement', w: { 5: 2, 0: -2, 2: -1 } }] },
    ]},
  ],
};
// Profil de caractère calculé à partir des réponses (sur 100 par trait).
window.traitProfile = a => {
  const T = window.TEST, sec = T.sections.find(s => s.id === 'caractere'), sum = T.traits.map(() => 0), max = T.traits.map(() => 0), min = T.traits.map(() => 0);
  sec.items.forEach(it => { const v = +((a.caractere || {})[it.k] || 0); max[it.t] += 2; min[it.t] -= 2; if (v) sum[it.t] += (v - 3) * it.s; });
  sec.dilemmas.forEach(d => { const c = (a.caractere || {})[d.k]; const hi = {}, lo = {};
    d.o.forEach(o => Object.entries(o.w).forEach(([t, w]) => { hi[t] = Math.max(hi[t] ?? -9, w); lo[t] = Math.min(lo[t] ?? 9, w); }));
    T.traits.forEach((_, t) => { if (hi[t] !== undefined) { max[t] += Math.max(hi[t], 0); min[t] += Math.min(lo[t], 0); } });
    if (c !== undefined && d.o[c]) Object.entries(d.o[c].w).forEach(([t, w]) => sum[t] += w); });
  return T.traits.map((n, i) => ({ n, v: Math.round(((sum[i] - min[i]) / ((max[i] - min[i]) || 1)) * 100) }));
};
