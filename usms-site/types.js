// Définition des documents. Chaque champ : k (clé), l (libellé), t (type), req, opts, ph, cols (pour les tableaux).
// Types : text, textarea, date, time, datetime, select, check, rows
const RISQUE = ['Standard (1 véhicule, 2 agents)', 'Élevé (2 véhicules, 4 agents)', 'Critique (3 véhicules, 6 agents)'];
const OUINON = ['Non', 'Oui'];

window.FAMILIES = [
  { id: 'transfert', name: 'Transfert de détenu', icon: 'truck', desc: 'Déclaration du transfert et procès-verbal de remise signé à l’arrivée.' },
  { id: 'arrestation', name: 'Arrestation et saisies', icon: 'lock', desc: 'Rapport d’arrestation et PV de saisie des preuves.' },
  { id: 'attestation', name: 'Attestations', icon: 'signature', desc: 'Témoignage, audition, plainte contre un service public.' },
  { id: 'incident', name: 'Incidents, force et opérations', icon: 'alert-triangle', desc: 'Incident, usage de la force, évasion, rapport d’opération.' },
];

window.DOCS = {
  transfert: {
    icon: 'truck', family: 'transfert', prefix: 'TRF', name: 'Déclaration de transfert de détenu',
    intro: 'Déclaration de transfert et procès-verbal de remise du détenu à l’établissement de destination (MGO ch. 10).',
    title: d => `Transfert — ${d.detenu_nom || 'détenu'} → ${d.destination || ''}`,
    sections: [
      { n: 'Détenu', f: [
        { k: 'detenu_nom', l: 'Nom et prénom', t: 'text', req: 1 },
        { k: 'detenu_naissance', l: 'Date de naissance', t: 'date' },
        { k: 'detenu_motif', l: 'Motif de la détention / charges', t: 'textarea', req: 1 },
        { k: 'autorisation', l: 'Document autorisant le transfert', t: 'text', ph: 'Mandat n°, décision de justice, ordre du chef d’opération…', req: 1 },
      ]},
      { n: 'Dispositif', f: [
        { k: 'risque', l: 'Niveau de risque', t: 'select', opts: RISQUE, req: 1 },
        { k: 'chef_op', l: 'Chef d’opération', t: 'text', req: 1 },
        { k: 'agents', l: 'Agents de l’escorte', t: 'textarea', ph: 'Un agent par ligne, avec matricule', req: 1 },
        { k: 'vehicules', l: 'Véhicules', t: 'text', ph: 'Ex. 2 SUV banalisés' },
        { k: 'tenue', l: 'Tenue', t: 'select', opts: ['Hybride', 'Full tactique', 'Représentation'] },
      ]},
      { n: 'Trajet', f: [
        { k: 'depart', l: 'Lieu de départ', t: 'text', req: 1 },
        { k: 'destination', l: 'Destination', t: 'text', req: 1, ph: 'Ex. Prison fédérale de Bolingbroke' },
        { k: 'depart_dt', l: 'Date et heure de départ', t: 'datetime', req: 1 },
        { k: 'arrivee_dt', l: 'Date et heure d’arrivée', t: 'datetime' },
        { k: 'itineraire', l: 'Itinéraire (confidentiel)', t: 'textarea', ph: 'Itinéraire principal et itinéraire de secours' },
      ]},
      { n: 'Contrôles avant départ', f: [
        { k: 'c_fouille_veh', l: 'Véhicule fouillé entièrement', t: 'check' },
        { k: 'c_fouille', l: 'Détenu fouillé par l’USMS', t: 'check', req: 1 },
        { k: 'c_menottes', l: 'Menottes dans le dos, double-verrouillées, ceinture attachée', t: 'check', req: 1 },
        { k: 'c_radio', l: 'Départ annoncé sur le canal 29', t: 'check' },
      ]},
      { n: 'Effets personnels saisis', f: [
        { k: 'effets', l: 'Effets remis avec le détenu', t: 'rows', cols: ['Objet', 'Quantité', 'Observation'] },
      ]},
      { n: 'Déroulement', f: [
        { k: 'incident', l: 'Incident pendant le trajet', t: 'select', opts: ['Aucun', 'Oui — voir rapport d’incident'] },
        { k: 'observations', l: 'Observations', t: 'textarea' },
      ]},
    ],
    signers: [{ role: 'Chef d’opération', self: 1 }, { role: 'Agent réceptionnaire (établissement de destination)' }],
    footer: 'Le détenu et ses effets ont été remis contre signature à l’établissement de destination.',
  },

  arrestation: {
    icon: 'lock', family: 'arrestation', prefix: 'ARR', name: 'Rapport d’arrestation',
    intro: 'Rapport établi après toute arrestation (MGO ch. 13). Ce qui n’est pas écrit n’existe pas au procès (CPP 3-3.3).',
    title: d => `Arrestation — ${d.personnes ? d.personnes.split('\n')[0] : ''}`,
    sections: [
      { n: 'Circonstances', f: [
        { k: 'dt', l: 'Date et heure de l’arrestation', t: 'datetime', req: 1 },
        { k: 'lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'agents', l: 'Agents présents et matricules', t: 'textarea', req: 1 },
        { k: 'base', l: 'Base de l’arrestation', t: 'select', opts: ['Flagrance', 'Mandat d’arrêt'], req: 1 },
        { k: 'mandat_num', l: 'N° du mandat (si mandat)', t: 'text' },
      ]},
      { n: 'Personnes arrêtées et charges', f: [
        { k: 'charges', l: 'Personnes et chefs d’inculpation', t: 'rows', cols: ['Nom et prénom', 'Chefs d’inculpation', 'Niveau'], req: 1 },
      ]},
      { n: 'Récit des faits', f: [
        { k: 'recit', l: 'Récit chronologique', t: 'textarea', req: 1, big: 1 },
      ]},
      { n: 'Droits', f: [
        { k: 'miranda_h', l: 'Heure de lecture des droits Miranda', t: 'time', req: 1 },
        { k: 'avocat', l: 'Avocat demandé', t: 'select', opts: OUINON, req: 1 },
        { k: 'proche', l: 'Proche prévenu', t: 'select', opts: ['Non demandé', 'Oui', 'Refusé par la personne'] },
      ]},
      { n: 'Saisies et suite', f: [
        { k: 'saisies', l: 'Saisies (détail dans le PV de saisie)', t: 'textarea', ph: 'Réf. du PV de saisie si établi' },
        { k: 'suite', l: 'Suite donnée', t: 'select', opts: ['Amende sur place (délit mineur)', 'Transmis au procureur (délit majeur)', 'Présenté au juge (crime)', 'Remis en liberté'], req: 1 },
      ]},
    ],
    signers: [{ role: 'Agent rédacteur', self: 1 }, { role: 'Supervisory Deputy US Marshal' }],
  },

  saisie: {
    icon: 'package', family: 'arrestation', prefix: 'SAI', name: 'Procès-verbal de saisie',
    intro: 'Toute preuve est photographiée, enregistrée et placée sous scellés. Chaque remise est notée, sinon la preuve peut être écartée.',
    title: d => `Saisie — ${d.proprietaire || d.lieu || ''}`,
    sections: [
      { n: 'Saisie', f: [
        { k: 'dt', l: 'Date et heure', t: 'datetime', req: 1 },
        { k: 'lieu', l: 'Lieu de la saisie', t: 'text', req: 1 },
        { k: 'agent', l: 'Agent saisissant et matricule', t: 'text', req: 1 },
        { k: 'proprietaire', l: 'Personne concernée', t: 'text' },
        { k: 'affaire', l: 'Affaire liée (réf. rapport d’arrestation)', t: 'text' },
      ]},
      { n: 'Objets saisis', f: [
        { k: 'objets', l: 'Objets', t: 'rows', cols: ['Description', 'Quantité', 'N° de scellé'], req: 1 },
        { k: 'photo', l: 'Photographies prises', t: 'check' },
      ]},
      { n: 'Traçabilité', f: [
        { k: 'remises', l: 'Remises successives', t: 'rows', cols: ['Date et heure', 'Remis par', 'Remis à'] },
        { k: 'observations', l: 'Observations', t: 'textarea' },
      ]},
    ],
    signers: [{ role: 'Agent saisissant', self: 1 }, { role: 'Personne concernée (facultatif)' }],
  },

  temoin: {
    icon: 'user-check', family: 'attestation', prefix: 'ATT', name: 'Attestation de témoin',
    intro: 'Déclaration écrite d’un témoin, recueillie par un agent de l’USMS.',
    title: d => `Témoignage — ${d.temoin_nom || ''}`,
    sections: [
      { n: 'Témoin', f: [
        { k: 'temoin_nom', l: 'Nom et prénom', t: 'text', req: 1 },
        { k: 'temoin_naissance', l: 'Date de naissance', t: 'date' },
        { k: 'temoin_contact', l: 'Téléphone / adresse', t: 'text' },
        { k: 'lien', l: 'Lien avec les personnes concernées', t: 'text', ph: 'Aucun, voisin, collègue…' },
      ]},
      { n: 'Faits', f: [
        { k: 'faits_dt', l: 'Date et heure des faits', t: 'datetime', req: 1 },
        { k: 'faits_lieu', l: 'Lieu des faits', t: 'text', req: 1 },
        { k: 'declaration', l: 'Déclaration du témoin', t: 'textarea', req: 1, big: 1 },
      ]},
      { n: 'Recueil', f: [
        { k: 'agent', l: 'Agent ayant recueilli la déclaration', t: 'text', req: 1 },
        { k: 'affaire', l: 'Affaire liée', t: 'text' },
      ]},
    ],
    certif: 'Je certifie sur l’honneur l’exactitude des faits relatés ci-dessus. Je sais qu’une fausse déclaration m’expose à des poursuites.',
    signers: [{ role: 'Témoin' }, { role: 'Agent USMS', self: 1 }],
  },

  audition: {
    icon: 'microphone', family: 'attestation', prefix: 'AUD', name: 'Procès-verbal d’audition',
    intro: 'Audition d’une personne entendue comme témoin, victime ou suspect. Un suspect est entendu après lecture de ses droits ; s’il demande un avocat, aucune question sur les faits sans lui.',
    title: d => `Audition — ${d.personne || ''} (${d.qualite || ''})`,
    sections: [
      { n: 'Personne entendue', f: [
        { k: 'personne', l: 'Nom et prénom', t: 'text', req: 1 },
        { k: 'qualite', l: 'Entendue en qualité de', t: 'select', opts: ['Témoin', 'Victime', 'Suspect'], req: 1 },
        { k: 'miranda', l: 'Droits Miranda lus (suspect)', t: 'select', opts: ['Sans objet', 'Oui'] },
        { k: 'avocat', l: 'Avocat présent', t: 'text', ph: 'Nom de l’avocat, ou « aucun »' },
      ]},
      { n: 'Audition', f: [
        { k: 'dt_debut', l: 'Début de l’audition', t: 'datetime', req: 1 },
        { k: 'dt_fin', l: 'Fin de l’audition', t: 'datetime' },
        { k: 'lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'agents', l: 'Agents présents', t: 'text', req: 1 },
        { k: 'qr', l: 'Questions et réponses', t: 'rows', cols: ['Question', 'Réponse'], req: 1 },
      ]},
    ],
    certif: 'Après lecture, la personne entendue déclare que ses réponses sont fidèlement retranscrites.',
    signers: [{ role: 'Personne entendue' }, { role: 'Agent auditeur', self: 1 }, { role: 'Avocat (facultatif)' }],
  },

  plainte: {
    icon: 'message-report', family: 'attestation', prefix: 'PLT', name: 'Plainte contre un service public',
    intro: 'Plainte visant un agent ou un service public, transmise aux Internal Affairs (CPP 4-4).',
    title: d => `Plainte — ${d.plaignant || ''} contre ${d.service || ''}`,
    sections: [
      { n: 'Plaignant', f: [
        { k: 'plaignant', l: 'Nom et prénom', t: 'text', req: 1 },
        { k: 'contact', l: 'Téléphone / adresse', t: 'text' },
      ]},
      { n: 'Mis en cause', f: [
        { k: 'service', l: 'Service visé', t: 'select', opts: ['LSPD', 'BCSO', 'IRS', 'USMS', 'DOJ', 'EMS', 'Gouvernement', 'Autre'], req: 1 },
        { k: 'agent_vise', l: 'Agent visé (nom, matricule, description)', t: 'text' },
      ]},
      { n: 'Faits', f: [
        { k: 'faits_dt', l: 'Date et heure des faits', t: 'datetime', req: 1 },
        { k: 'faits_lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'faits', l: 'Description des faits', t: 'textarea', req: 1, big: 1 },
        { k: 'preuves', l: 'Preuves et témoins', t: 'textarea', ph: 'Vidéos, photos, témoins…' },
      ]},
    ],
    certif: 'Je certifie l’exactitude des faits relatés. Je sais qu’une dénonciation mensongère m’expose à des poursuites.',
    signers: [{ role: 'Plaignant' }, { role: 'Agent USMS recevant la plainte', self: 1 }],
  },

  incident: {
    icon: 'alert-triangle', family: 'incident', prefix: 'INC', name: 'Rapport d’incident',
    intro: 'Rapport à rédiger avant la fin du service après tout incident : attaque, accident, panne, malaise, détenu agressif.',
    title: d => `Incident — ${d.type || ''} — ${d.lieu || ''}`,
    sections: [
      { n: 'Incident', f: [
        { k: 'type', l: 'Nature', t: 'select', opts: ['Attaque de convoi', 'Accident', 'Panne', 'Malaise d’un détenu', 'Détenu agressif', 'Menace extérieure', 'Autre'], req: 1 },
        { k: 'dt', l: 'Date et heure', t: 'datetime', req: 1 },
        { k: 'lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'mission', l: 'Mission en cours', t: 'text', ph: 'Réf. du transfert, du mandat…' },
        { k: 'agents', l: 'Agents présents', t: 'textarea', req: 1 },
      ]},
      { n: 'Déroulement', f: [
        { k: 'recit', l: 'Récit chronologique', t: 'textarea', req: 1, big: 1 },
        { k: 'alerte', l: 'Alerte radio canal 29', t: 'select', opts: ['Oui, immédiate', 'Oui, différée', 'Non'] },
        { k: 'renforts', l: 'Renforts demandés', t: 'text', ph: 'Services et heure' },
      ]},
      { n: 'Bilan', f: [
        { k: 'blesses', l: 'Blessés', t: 'rows', cols: ['Nom', 'Qualité', 'Blessure / prise en charge'] },
        { k: 'degats', l: 'Dégâts matériels', t: 'textarea' },
        { k: 'interpelles', l: 'Personnes interpellées', t: 'textarea' },
        { k: 'mesures', l: 'Mesures prises', t: 'textarea' },
      ]},
    ],
    signers: [{ role: 'Agent rédacteur', self: 1 }, { role: 'Chef d’opération' }],
  },

  force: {
    icon: 'hand-stop', family: 'incident', prefix: 'FOR', name: 'Rapport d’usage de la force',
    intro: 'Obligatoire pour tout usage de la force au-delà du contrôle physique et pour tout tir (MGO ch. 8).',
    title: d => `Usage de la force — ${d.niveau || ''} — ${d.personne || ''}`,
    sections: [
      { n: 'Circonstances', f: [
        { k: 'dt', l: 'Date et heure', t: 'datetime', req: 1 },
        { k: 'lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'agent', l: 'Agent ayant fait usage de la force', t: 'text', req: 1 },
        { k: 'personne', l: 'Personne visée', t: 'text', req: 1 },
      ]},
      { n: 'Usage de la force', f: [
        { k: 'niveau', l: 'Niveau le plus élevé atteint', t: 'select', opts: ['Contrôle physique', 'Taser', 'Arme à feu'], req: 1 },
        { k: 'menace', l: 'Menace à laquelle l’agent a répondu', t: 'textarea', req: 1 },
        { k: 'sommations', l: 'Sommations / ordres donnés', t: 'select', opts: ['Oui, répétées', 'Oui, une fois', 'Non (urgence absolue)'], req: 1 },
        { k: 'tirs', l: 'Nombre de tirs (si arme à feu)', t: 'text' },
        { k: 'arret', l: 'Moment où la force a cessé', t: 'text', ph: 'Ex. dès le menottage' },
      ]},
      { n: 'Suites', f: [
        { k: 'blessures', l: 'Blessures constatées', t: 'textarea' },
        { k: 'secours', l: 'Secours appelés', t: 'select', opts: ['Sans objet', 'Oui', 'Non'] },
        { k: 'poudre', l: 'Test de résidus de poudre (si usage d’arme suspecté)', t: 'select', opts: ['Sans objet', 'Positif', 'Négatif', 'Non réalisé'] },
        { k: 'justification', l: 'Justification de la nécessité et de la proportionnalité', t: 'textarea', req: 1, big: 1 },
      ]},
    ],
    signers: [{ role: 'Agent concerné', self: 1 }, { role: 'Supervisory Deputy US Marshal' }],
  },

  evasion: {
    icon: 'run', family: 'incident', prefix: 'EVA', name: 'Rapport d’évasion',
    intro: 'Évasion ou tentative : alerte immédiate, un superviseur est désigné pour coordonner les recherches (CP 6-16).',
    title: d => `Évasion — ${d.detenu || ''}`,
    sections: [
      { n: 'Détenu', f: [
        { k: 'detenu', l: 'Nom et prénom', t: 'text', req: 1 },
        { k: 'description', l: 'Signalement', t: 'textarea', ph: 'Tenue, signes distinctifs' },
        { k: 'charges', l: 'Charges initiales', t: 'text' },
      ]},
      { n: 'Évasion', f: [
        { k: 'type', l: 'Nature', t: 'select', opts: ['Évasion', 'Tentative d’évasion'], req: 1 },
        { k: 'dt', l: 'Date et heure', t: 'datetime', req: 1 },
        { k: 'lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'circonstances', l: 'Circonstances', t: 'textarea', req: 1, big: 1 },
        { k: 'complices', l: 'Complices', t: 'textarea' },
        { k: 'direction', l: 'Dernière position / direction de fuite', t: 'text' },
      ]},
      { n: 'Mesures', f: [
        { k: 'superviseur', l: 'Superviseur désigné pour les recherches', t: 'text', req: 1 },
        { k: 'services', l: 'Services prévenus', t: 'text', ph: 'LSPD, BCSO…' },
        { k: 'resultat', l: 'Résultat', t: 'select', opts: ['Recherches en cours', 'Détenu repris', 'Tentative déjouée'] },
      ]},
    ],
    signers: [{ role: 'Agent rédacteur', self: 1 }, { role: 'Superviseur désigné' }],
  },
  operation: {
    icon: 'map-2', family: 'incident', prefix: 'OPR', name: 'Rapport d’opération',
    intro: 'Compte rendu d’une opération planifiée (mandat, transfert, protection, sécurisation), rédigé après le débrief.',
    title: d => `Opération — ${d.op_titre || d.lieu || ''}`,
    sections: [
      { n: 'Opération', f: [
        { k: 'op_ref', l: 'Référence de l’opération', t: 'text' },
        { k: 'op_titre', l: 'Intitulé', t: 'text', req: 1 },
        { k: 'dt', l: 'Date et heure', t: 'datetime', req: 1 },
        { k: 'lieu', l: 'Lieu', t: 'text', req: 1 },
        { k: 'objectif', l: 'Objectif', t: 'textarea', req: 1 },
      ]},
      { n: 'Moyens', f: [
        { k: 'equipe', l: 'Équipe et rôles', t: 'textarea', req: 1 },
        { k: 'vehicules', l: 'Véhicules', t: 'text' },
      ]},
      { n: 'Déroulement', f: [
        { k: 'deroulement', l: 'Déroulement et débrief', t: 'textarea', req: 1, big: 1 },
        { k: 'resultat', l: 'Résultat', t: 'select', opts: ['Objectif atteint', 'Objectif partiellement atteint', 'Objectif non atteint'], req: 1 },
        { k: 'interpelles', l: 'Personnes interpellées', t: 'textarea' },
        { k: 'saisies', l: 'Saisies', t: 'textarea' },
        { k: 'incidents', l: 'Incidents', t: 'textarea' },
      ]},
    ],
    signers: [{ role: 'Chef d’opération', self: 1 }, { role: 'Supervisory Deputy US Marshal' }],
  },
};
