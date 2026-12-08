// Schémas tactiques générés en SVG
window.DIAG = (() => {
  const C = { navy: '#1D2C47', gold: '#B8932A', red: '#B0413A', grey: '#9AA0AA', light: '#F1EEE7', green: '#2F7A4D', blue: '#3A6EA5' };
  const car = (x, y, rot, label, fill = C.navy, w = 64, h = 34) => `<g transform="translate(${x} ${y}) rotate(${rot})"><rect x="${-w / 2}" y="${-h / 2}" width="${w}" height="${h}" rx="7" fill="${fill}"/><rect x="${w / 2 - 16}" y="${-h / 2 + 5}" width="9" height="${h - 10}" rx="2" fill="#fff" opacity=".35"/>${label ? `<text x="0" y="4" font-size="11" fill="#fff" text-anchor="middle" font-weight="600" transform="rotate(${-rot})">${label}</text>` : ''}</g>`;
  const ag = (x, y, label, fill = C.gold, r = 12) => `<g><circle cx="${x}" cy="${y}" r="${r}" fill="${fill}" stroke="#fff" stroke-width="2"/><text x="${x}" y="${y + 4}" font-size="10.5" fill="#fff" text-anchor="middle" font-weight="700">${label}</text></g>`;
  const arrow = (x1, y1, x2, y2, col = C.grey, dash = '') => { const a = Math.atan2(y2 - y1, x2 - x1), s = 9; return `<g stroke="${col}" fill="${col}" stroke-width="2.2"><line x1="${x1}" y1="${y1}" x2="${x2 - Math.cos(a) * 6}" y2="${y2 - Math.sin(a) * 6}" ${dash ? `stroke-dasharray="${dash}"` : ''}/><path stroke="none" d="M${x2} ${y2} L${x2 - s * Math.cos(a - .45)} ${y2 - s * Math.sin(a - .45)} L${x2 - s * Math.cos(a + .45)} ${y2 - s * Math.sin(a + .45)} Z"/></g>`; };
  const txt = (x, y, t, o = {}) => `<text x="${x}" y="${y}" font-size="${o.s || 12}" fill="${o.c || '#22262F'}" text-anchor="${o.a || 'middle'}" font-weight="${o.w || 500}">${t}</text>`;
  const svg = (w, h, inner, legend = []) => `<svg viewBox="0 0 ${w} ${h + (legend.length ? 34 : 0)}" xmlns="http://www.w3.org/2000/svg" font-family="Work Sans, Arial, sans-serif" class="diag">${inner}
    ${legend.length ? `<g transform="translate(14 ${h + 12})">${legend.map((l, i) => `<g transform="translate(${i * (w - 28) / legend.length} 0)"><rect width="14" height="14" rx="3" fill="${l[0]}"/>${txt(20, 11, l[1], { a: 'start', s: 11.5 })}</g>`).join('')}</g>` : ''}</svg>`;
  const road = (w, y, h = 90) => `<rect x="0" y="${y}" width="${w}" height="${h}" fill="#E7E3DA"/><line x1="0" y1="${y + h / 2}" x2="${w}" y2="${y + h / 2}" stroke="#fff" stroke-width="3" stroke-dasharray="22 16"/>`;

  return {
    convoi: () => svg(760, 330, `
      ${txt(20, 26, 'STANDARD — 1 véhicule, 2 agents', { a: 'start', w: 700, c: C.navy })}${road(760, 38, 60)}${car(380, 68, 0, 'TRANSPORT', C.navy, 96)}${arrow(450, 68, 520, 68)}
      ${txt(20, 136, 'ÉLEVÉ — 2 véhicules, 4 agents', { a: 'start', w: 700, c: C.navy })}${road(760, 148, 60)}${car(300, 178, 0, 'TRANSPORT', C.navy, 96)}${car(440, 178, 0, 'ESCORTE', C.gold, 80)}${txt(370, 166, '2 longueurs', { s: 10.5, c: '#666' })}${arrow(500, 178, 560, 178)}
      ${txt(20, 246, 'CRITIQUE — 3 véhicules, 6 agents, itinéraire secret', { a: 'start', w: 700, c: C.navy })}${road(760, 258, 60)}${car(200, 288, 0, 'FERMETURE', C.gold, 84)}${car(380, 288, 0, 'TRANSPORT', C.navy, 96)}${car(560, 288, 0, 'OUVREUR', C.gold, 84)}${arrow(620, 288, 690, 288)}`,
      [[C.navy, 'Véhicule de transport (détenu ou personne protégée)'], [C.gold, 'Véhicule d’escorte']]),

    vehicule: () => svg(760, 360, `
      ${road(760, 120, 130)}${car(520, 185, 0, 'SUSPECT', C.red, 90)}
      ${car(250, 160, 12, 'V1', C.navy, 80)}${car(250, 222, -12, 'V2', C.navy, 80)}
      ${ag(205, 128, 'A1', C.gold)}${ag(205, 278, 'A2', C.gold)}${ag(145, 190, 'A3', C.blue)}
      <path d="M215 128 L470 175 M215 278 L470 195" stroke="${C.gold}" stroke-width="1.6" stroke-dasharray="5 5" fill="none"/>
      ${arrow(470, 230, 330, 300, C.green, '7 6')}${txt(405, 318, 'Sortie des occupants un par un, à reculons, vers l’arrière', { s: 11.5, c: C.green, w: 600 })}
      ${txt(250, 108, '10 à 15 m', { s: 11, c: '#666' })}${txt(145, 222, 'Couverture', { s: 10.5, c: C.blue })}${txt(620, 108, 'Zone dangereuse : aucun agent devant', { s: 11, c: C.red })}
      <rect x="470" y="128" width="190" height="114" fill="${C.red}" opacity=".07"/>`,
      [[C.gold, 'A1 donne les ordres, A2 couvre'], [C.blue, 'A3 menotte, couvert par A1 et A2'], [C.red, 'Véhicule suspect']]),

    batiment: () => svg(760, 380, `
      <rect x="40" y="40" width="680" height="300" fill="${C.light}" stroke="${C.navy}" stroke-width="3"/>
      <rect x="40" y="150" width="440" height="80" fill="#fff"/><text x="110" y="196" font-size="12" fill="#666" text-anchor="middle">COULOIR</text>
      <line x1="480" y1="40" x2="480" y2="150" stroke="${C.navy}" stroke-width="3"/><line x1="480" y1="230" x2="480" y2="340" stroke="${C.navy}" stroke-width="3"/>
      <line x1="40" y1="150" x2="380" y2="150" stroke="${C.navy}" stroke-width="3"/><line x1="420" y1="150" x2="480" y2="150" stroke="${C.navy}" stroke-width="3"/>
      <line x1="40" y1="230" x2="480" y2="230" stroke="${C.navy}" stroke-width="3"/>
      ${txt(600, 196, 'PIÈCE 2', { s: 11, c: '#666' })}${txt(250, 100, 'PIÈCE 1', { s: 11, c: '#666' })}
      ${ag(330, 175, '1')}${ag(305, 190, '2')}${ag(280, 175, '3')}${ag(255, 195, '4', C.blue)}
      ${arrow(345, 165, 395, 130, C.gold)}${arrow(345, 185, 470, 190, C.navy, '6 5')}
      <path d="M400 150 L300 60 M400 150 L470 60" stroke="${C.gold}" stroke-width="1.4" stroke-dasharray="4 4" fill="none"/>
      ${txt(560, 268, 'Angle mort : on dégage depuis l’extérieur', { s: 10.5, c: C.red })}<path d="M480 230 L560 255" stroke="${C.red}" stroke-width="1.2" fill="none"/>
      ${txt(130, 270, 'Arrière toujours couvert', { s: 11, c: C.blue })}${arrow(240, 210, 160, 250, C.blue)}`,
      [[C.gold, '1-2-3 : équipe d’entrée'], [C.blue, '4 : sécurité arrière'], [C.navy, 'Murs et ouvertures']]),

    mandat: () => svg(760, 380, `
      <rect x="30" y="30" width="700" height="320" rx="10" fill="none" stroke="${C.grey}" stroke-width="2" stroke-dasharray="10 8"/>${txt(380, 22, 'PÉRIMÈTRE EXTÉRIEUR — circulation bloquée, curieux tenus à distance', { s: 11, c: '#666' })}
      <rect x="200" y="90" width="360" height="200" rx="8" fill="none" stroke="${C.gold}" stroke-width="2.2" stroke-dasharray="6 5"/>${txt(380, 84, 'PÉRIMÈTRE INTÉRIEUR — toutes les sorties couvertes', { s: 11, c: C.gold, w: 600 })}
      <rect x="290" y="140" width="180" height="110" fill="${C.light}" stroke="${C.navy}" stroke-width="3"/>${txt(380, 200, 'DOMICILE', { s: 12, c: C.navy, w: 700 })}
      <rect x="370" y="246" width="22" height="6" fill="#fff"/><rect x="368" y="137" width="24" height="6" fill="#fff"/>
      ${ag(360, 280, 'E1')}${ag(385, 296, 'E2')}${ag(410, 280, 'E3')}${ag(380, 112, 'S1', C.blue)}${ag(255, 195, 'S2', C.blue)}${ag(505, 195, 'S3', C.blue)}
      ${car(110, 300, 0, 'PC', C.navy, 70)}${car(650, 300, 0, 'TRANSF.', C.gold, 76)}
      ${txt(520, 330, 'Équipe d’entrée : porte principale', { s: 11, c: C.gold })}${txt(110, 270, 'Chef d’opération', { s: 10.5 })}`,
      [[C.gold, 'E : équipe d’entrée'], [C.blue, 'S : couverture des sorties'], [C.navy, 'PC : chef d’opération']]),

    tribunal: () => svg(760, 380, `
      <rect x="30" y="30" width="700" height="320" fill="${C.light}" stroke="${C.navy}" stroke-width="3"/>
      <rect x="300" y="45" width="160" height="50" rx="4" fill="${C.navy}"/>${txt(380, 75, 'JUGE', { s: 12, c: '#fff', w: 700 })}
      <rect x="560" y="60" width="60" height="30" rx="4" fill="#fff" stroke="${C.navy}"/>${txt(590, 80, 'Sortie', { s: 10 })}
      <rect x="170" y="140" width="130" height="40" rx="4" fill="#fff" stroke="${C.navy}"/>${txt(235, 165, 'Défense', { s: 11 })}
      <rect x="460" y="140" width="130" height="40" rx="4" fill="#fff" stroke="${C.navy}"/>${txt(525, 165, 'Accusation', { s: 11 })}
      <rect x="215" y="195" width="40" height="30" rx="4" fill="${C.red}"/>${txt(235, 214, 'Acc.', { s: 10, c: '#fff' })}
      <line x1="60" y1="245" x2="700" y2="245" stroke="${C.navy}" stroke-width="2"/>${txt(380, 300, 'PUBLIC', { s: 12, c: '#666' })}
      <rect x="350" y="338" width="60" height="12" fill="#fff"/>${txt(380, 334, 'Entrée', { s: 10 })}
      ${ag(275, 210, 'M1')}${ag(470, 80, 'M2')}${ag(440, 310, 'M3', C.blue)}${ag(700, 270, 'M4', C.blue)}
      ${arrow(470, 92, 560, 78, C.green, '6 5')}${txt(640, 120, 'Évacuation du juge', { s: 10.5, c: C.green })}`,
      [[C.gold, 'M1 accusé · M2 juge'], [C.blue, 'M3-M4 : la salle'], [C.red, 'Accusé']]),

    protection: () => svg(760, 340, `
      ${txt(190, 26, 'À PIED — formation en losange', { w: 700, c: C.navy })}
      ${ag(190, 170, 'P', C.red, 16)}${ag(190, 95, 'AV', C.gold)}${ag(120, 170, 'G', C.gold)}${ag(260, 170, 'D', C.gold)}${ag(190, 245, 'AR', C.gold)}
      <circle cx="190" cy="170" r="85" fill="none" stroke="${C.gold}" stroke-dasharray="5 5"/>${arrow(190, 60, 190, 40, C.grey)}${txt(190, 300, 'Chef de dispositif collé à P (AR ou côté menace)', { s: 11 })}
      ${txt(560, 26, 'ARRIVÉE EN VÉHICULE', { w: 700, c: C.navy })}${road(760, 200, 70).replace('x="0"', 'x="390"').replace('width="760"', 'width="370"').replace('x1="0"', 'x1="390"')}
      <rect x="390" y="90" width="370" height="110" fill="${C.light}"/>${txt(575, 110, 'Entrée du bâtiment', { s: 11, c: '#666' })}<rect x="545" y="90" width="60" height="8" fill="${C.navy}"/>
      ${car(470, 235, 0, 'ESC.', C.gold, 70)}${car(575, 235, 0, 'P', C.navy, 76)}${car(680, 235, 0, 'ESC.', C.gold, 70)}
      ${ag(575, 190, 'CD')}${ag(530, 160, '2')}${ag(620, 160, '3')}${arrow(575, 205, 575, 110, C.green, '6 5')}`,
      [[C.red, 'P : personne protégée'], [C.gold, 'Agents de protection'], [C.green, 'Cheminement']]),

    interpellation: () => svg(760, 300, `
      <rect x="0" y="0" width="760" height="300" fill="${C.light}"/>
      ${ag(420, 150, 'S', C.red, 15)}${ag(330, 120, 'C', C.gold)}${ag(310, 210, 'R', C.blue)}
      <path d="M342 116 L405 142" stroke="${C.gold}" stroke-width="1.5" stroke-dasharray="4 4"/><path d="M322 205 L407 158" stroke="${C.blue}" stroke-width="1.5" stroke-dasharray="4 4"/>
      <circle cx="420" cy="150" r="70" fill="none" stroke="${C.red}" stroke-dasharray="6 6" opacity=".6"/>${txt(560, 236, 'Distance : 2 à 3 m tant qu’il n’est pas maîtrisé', { s: 11, c: C.red })}
      ${txt(330, 95, 'Contact : parle et menotte', { s: 11, c: C.gold })}${txt(230, 262, 'Couverture : surveille les mains et les environs', { s: 11, c: C.blue })}
      ${arrow(560, 150, 470, 150, C.grey)}${txt(620, 154, 'Mains visibles', { s: 11 })}`,
      [[C.gold, 'Agent au contact'], [C.blue, 'Agent en couverture'], [C.red, 'Suspect']]),

    transfert: () => svg(760, 260, `
      <g transform="translate(150 40)"><rect x="0" y="0" width="460" height="180" rx="40" fill="${C.light}" stroke="${C.navy}" stroke-width="3"/>
        <rect x="70" y="20" width="140" height="60" rx="8" fill="#fff" stroke="${C.navy}"/><rect x="70" y="100" width="140" height="60" rx="8" fill="#fff" stroke="${C.navy}"/>
        <rect x="250" y="20" width="140" height="60" rx="8" fill="#fff" stroke="${C.navy}"/><rect x="250" y="100" width="140" height="60" rx="8" fill="#fff" stroke="${C.navy}"/>
        ${ag(140, 50, 'Ch.', C.navy, 15)}${ag(140, 130, 'A2', C.gold, 15)}${ag(320, 50, 'D', C.red, 15)}
        ${txt(140, -8, 'AVANT', { s: 11, c: '#666' })}${txt(320, -8, 'ARRIÈRE', { s: 11, c: '#666' })}${txt(320, 135, 'Libre', { s: 11, c: '#999' })}
        ${arrow(480, 90, 410, 90, C.grey)}</g>${txt(690, 134, 'Sens de marche', { s: 11 })}`,
      [[C.navy, 'Conducteur'], [C.gold, 'Garde, en diagonale'], [C.red, 'Détenu, derrière le conducteur']]),
  };
})();
