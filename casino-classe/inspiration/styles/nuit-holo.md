# Nuit Holo Style

Un casino de nuit, calme et précis : fond presque noir, filets fins, une seule touche de doré champagne, et des cartes à collectionner qui s'allument d'un reflet holo quand on les bouge.

**Reference vibe:** https://linear.app (finition d'interface, capturé le 2026-12-29) + https://www.pokemon.com/fr (codes des cartes à collectionner, capturé le 2026-12-29) + la charte existante de Jòc (police, doré, logo).
**Mixed from:** colors ← Jòc (accent) + linear (surfaces, filets, statuts), typography ← Jòc (familles) + linear (poids, échelle, interlettrage), layout ← linear, shapes ← linear, cards ← pokemon

---

## Core vibe

- **Presque noir, par paliers.** Le fond `#0a0a0b` et trois surfaces à peine plus claires. La profondeur vient des paliers de valeur et des filets, pas des ombres.
- **Filets blancs à 8 %.** Toutes les bordures sont des filets `rgba(255,255,255,.08)`, jamais un trait épais.
- **Un seul doré.** Le champagne `#d6b67a` marque l'action principale, les jetons et un mot en italique dans les titres. Rien d'autre n'est doré, sauf les cartes légendaires et secrètes.
- **Deux polices, poids moyens.** Instrument Serif pour les titres et le nom des cartes ; Geist en 400 / 500 / 600 pour tout le reste. Jamais de gras 700 dans l'interface.
- **Pilules.** Les boutons sont des pilules : la principale en champagne, la secondaire translucide avec un filet intérieur.
- **La carte est le héros.** Format 5:7, cadre coloré selon la rareté, illustration en haut, chiffres en grand, reflet holo qui suit la souris ou le téléphone.
- **Le gris fait le travail.** Le texte courant est gris doux ; le blanc cassé est gardé pour les titres et les chiffres.

---

## Color

| Role | Hex | CSS var (suggested) | Usage |
|------|-----|---------------------|-------|
| Canvas | `#0A0A0B` | `--nh-bg` | Fond de page |
| Surface 1 | `#0F0F11` | `--nh-s0` | Bandes, barre de navigation |
| Surface 2 | `#131315` | `--nh-s1` | Cartes d'interface, panneaux de jeu |
| Surface 3 | `#18181B` | `--nh-s2` | Survol, lignes surélevées, champs |
| Overlay | `rgba(255,255,255,.05)` | `--nh-overlay` | Boutons secondaires, puces, icônes |
| Ink | `#EEECE6` | `--nh-fg` | Titres, chiffres clés, solde |
| Body ink | `#C9C6BE` | `--nh-body` | Petits titres, texte important |
| Muted ink | `#A5A29A` | `--nh-muted` | Texte courant, liens de navigation |
| Subtle ink | `#85837C` | `--nh-subtle` | Métadonnées, désactivé |
| Border | `rgba(255,255,255,.08)` | `--nh-border` | Cartes, barre, séparateurs |
| Border strong | `rgba(255,255,255,.14)` | `--nh-border-strong` | Survol, focus discret |
| Champagne | `#D6B67A` | `--nh-gold` | Bouton principal, jetons, mot en italique |
| Champagne clair | `#ECD3A0` | `--nh-gold-2` | Texte doré sur fond sombre, reflets |
| Champagne encre | `#1A1408` | `--nh-gold-fg` | Texte sur le bouton champagne |
| Tapis | `#0C3527` | `--nh-felt` | Tables de jeu seulement (blackjack, roulette, courses) |
| Vert | `#3DD68C` | `--nh-green` | Gain, succès |
| Rouge | `#E5484D` | `--nh-red` | Perte, erreur |
| Rouge vif | `#C2453B` | `--nh-roge` | Pastille de notification |

### Raretés (cadre et reflet des cartes)

| Rareté | Hex | CSS var | Reflet |
|--------|-----|---------|--------|
| Commune | `#A3A9B3` | `--nh-r1` | aucun |
| Rare | `#4F8FF7` | `--nh-r2` | très léger (0,10 → 0,25) |
| Épique | `#A46CF5` | `--nh-r3` | léger (0,15 → 0,35) |
| Légendaire | `#F2B33D` | `--nh-r4` | moyen, nom en lettres dorées |
| Mythique | `#F0506E` | `--nh-r5` | moyen, cadre en dégradé rose-orange |
| Prismatique | dégradé `#ff6b6b → #ffd166 → #5ee6a0 → #5cc8ff → #a78bfa` | `--nh-r6` | fort, sur toute la carte |
| Secrète | `#E5C07B` | `--nh-r7` | fort, doré avec paillettes |

Couleurs du reflet holo (arc-en-ciel pastel, d'après les cartes ex) : `#ff9ad5`, `#ffd86b`, `#9bff9b`, `#6bd6ff`, `#b49bff`.

### Tailwind mapping (when no project tokens)

```css
:root {
  --nh-bg: #0a0a0b; --nh-s0: #0f0f11; --nh-s1: #131315; --nh-s2: #18181b;
  --nh-overlay: rgba(255,255,255,.05);
  --nh-fg: #eeece6; --nh-body: #c9c6be; --nh-muted: #a5a29a; --nh-subtle: #85837c;
  --nh-border: rgba(255,255,255,.08); --nh-border-strong: rgba(255,255,255,.14);
  --nh-gold: #d6b67a; --nh-gold-2: #ecd3a0; --nh-gold-fg: #1a1408;
  --nh-felt: #0c3527; --nh-green: #3dd68c; --nh-red: #e5484d;
  --nh-r1: #a3a9b3; --nh-r2: #4f8ff7; --nh-r3: #a46cf5; --nh-r4: #f2b33d;
  --nh-r5: #f0506e; --nh-r7: #e5c07b;
}
```

| Tailwind | Value |
|----------|-------|
| `bg-[#0a0a0b]` | Canvas |
| `bg-[#131315]` | Panneau |
| `text-[#eeece6]` | Titres |
| `text-[#a5a29a]` | Texte courant |
| `border-white/[.08]` | Filets |
| `bg-[#d6b67a]` | Action principale |

**Rule:** l'interface est en gris. Le champagne est réservé à UNE action par écran, aux jetons et à un mot en italique dans les titres. Les couleurs de rareté ne vivent que sur les cartes (cadre, pied, reflet) et dans de petites pastilles ; jamais en fond d'interface ni en texte courant. Le tapis vert est réservé aux tables de jeu.

---

## Typography

### Font stacks

| Role | Stack |
|------|-------|
| Titres, nom des cartes, grands chiffres de jeu | `'Instrument Serif', Georgia, serif` |
| Interface | `'Geist', system-ui, -apple-system, sans-serif` |
| Chiffres | Geist avec `font-variant-numeric: tabular-nums` |

Les deux polices sont gratuites sur Google Fonts. Geist (variable) remplace l'Inter de Linear : même famille de grotesque, et c'est déjà la police de Jòc.

### Scale

| Level | Pattern |
|-------|---------|
| Display h1 | Instrument Serif 56-64px / 1, weight 400, tracking -0.01em, un mot en italique champagne |
| h2 | Instrument Serif 36-40px / 1.1, tracking -0.005em |
| h3 (titre de jeu, de panneau) | Instrument Serif 28-32px / 1.15 |
| Nom de carte | Instrument Serif, 9cqw de la carte |
| Eyebrow | Geist 12px, weight 500, uppercase, tracking 0.14em, gris subtil |
| Lead | Geist 17-18px / 28px, weight 400, gris doux |
| Body | Geist 15px / 24px, weight 400 (la taille la plus utilisée) |
| Label, bouton | Geist 14-15px, weight 500 |
| Small, navigation | Geist 13px / 20px, weight 400-500 |
| Micro | Geist 12px, weight 500 (jamais plus petit sur mobile) |

### Weight & tracking

Geist 400 texte, 500 libellés et boutons, 600 chiffres importants (solde, gains). Pas de 700. Les titres en Instrument Serif restent en 400, avec un léger interlettrage négatif.

---

## Layout tokens

| Token | Value |
|-------|-------|
| Largeur max | 1200px (Conquête : 1680px) |
| Marge de page | `clamp(16px, 3vw, 36px)` |
| Barre de navigation | 64px, collante, flou 20px, filet du bas |
| Rythme de section | 48px en haut de page, 28-40px entre blocs |
| Panneau de jeu | 28px de marge interne, 12px sur mobile |
| Grille de cartes | colonnes de 180-220px, écart 16-24px |
| Cible tactile | 44px minimum |

Coquille de page : barre de navigation en haut sur ordinateur, barre flottante en bas sur mobile. En-tête de page aligné à gauche : eyebrow, h1 en Instrument Serif, une phrase en gris doux. Les pages de jeu : rangée d'onglets compacte, puis le panneau de jeu (table à gauche, commandes à droite sur ordinateur ; empilées sur mobile).

---

## Borders, radius & elevation

| Element | Radius | Border | Shadow |
|---------|--------|--------|--------|
| Boutons | pilule (9999px) | aucun | voir les jetons d'ombre |
| Puces, onglets compacts | 8-12px | filet 8 % | aucune |
| Petites commandes, icônes | 8px | aucun | aucune |
| Panneau, carte d'interface | 16px | filet 8 % | aucune ; léger éclairage radial en haut à gauche |
| Grands cadres (modale, panneau de jeu) | 20-24px | filet 8 % | `0 24px 60px rgba(0,0,0,.5)` pour les modales seulement |
| Champs | 12px | filet 8 %, 14 % au focus | anneau champagne au focus |
| Carte à collectionner | 4,5 % de sa largeur | cadre de rareté ≈ 3,5 % de sa largeur | repos `0 2px 8px rgba(0,0,0,.25)`, survol `0 12px 28px rgba(0,0,0,.45)` |

Jetons d'ombre :
- `--nh-sh-ghost` (bouton secondaire) : `inset 0 0 0 1px rgba(255,255,255,.03), inset 0 1px 0 rgba(255,255,255,.04), 0 0 0 1px rgba(0,0,0,.6), 0 4px 4px rgba(0,0,0,.1)`
- `--nh-sh-pill` (bouton principal) : `0 1px 1px rgba(0,0,0,.07), 0 3px 2px rgba(0,0,0,.04), inset 0 1px 0 rgba(255,255,255,.35)`
- `--nh-sh-card` : repos et survol ci-dessus.

---

## Component patterns

- **Bouton principal :** pilule champagne `#d6b67a`, texte `#1a1408` Geist 15px / 500, 44px de haut, 20px de côté. Un seul par écran (« Lancer », « Distribuer », « Ouvrir le booster »).
- **Bouton clair :** pilule `#e5e5e6`, texte `#0a0a0b`, ombre `--nh-sh-pill` (repris de Linear). Pour les actions importantes mais pas uniques : ouvrir un booster, tourner la roue, fermer une fenêtre.
- **Bouton secondaire :** pilule `rgba(255,255,255,.05)`, texte blanc cassé, ombre `--nh-sh-ghost`.
- **Navigation :** collante, 64px, fond `rgba(10,10,11,.8)` avec flou 20px, filet du bas ; liens Geist 13-14px gris doux en pilules, le lien actif sur `rgba(255,255,255,.06)` ; solde à droite dans une pilule avec un jeton doré.
- **Panneau :** `#131315`, 16-24px d'arrondi, filet 8 %, `radial-gradient(300px at 0 0, rgba(255,255,255,.03), transparent)`.
- **Onglets de jeux :** rangée de tuiles compactes (icône en Instrument Serif champagne + nom en Geist 13,5px), l'active avec un filet champagne à 50 %.
- **Champ :** `#18181b`, filet 8 %, 12px d'arrondi, 44px ; focus : filet 14 % + anneau `0 0 0 3px rgba(214,182,122,.25)`.
- **Puce de statut :** Geist 12px / 500, petit point coloré, pas de fond coloré.
- **Carte à collectionner** (signature, d'après les codes des cartes à collectionner) :
  1. Format 5:7, coins à 4,5 % de la largeur, cadre plein de la couleur de rareté (≈ 3,5 % de la largeur) autour d'une surface `#131315`.
  2. En haut : petit numéro « N° 001 » (Geist micro) et prof en petites capitales à gauche ; à droite, la rareté en pastille.
  3. Nom : le plus gros texte de la carte, Instrument Serif ; doré `#ecd3a0` pour légendaire et au-dessus.
  4. Illustration : la plus grande zone, plein cadre, coins de 3 % ; pour les raretés hautes, elle peut déborder sur le cadre.
  5. Citation en italique dans un encadré pâle (fond `rgba(255,255,255,.04)`, 6px d'arrondi).
  6. Stats : nom à gauche en petit, **valeur à droite en grand chiffre** (Geist 600, tabular), fine jauge de la couleur de rareté.
  7. Pied : rareté et symbole répété (1 à 7 points), numéro, en tout petit.
  8. Le texte reste net : le reflet passe sur l'illustration et les bandeaux, jamais sur le texte.

---

## Motion & effects

- **Interface (d'après Linear) :** couleur, fond, filet et ombre en 120-160ms, `cubic-bezier(.25,.46,.45,.94)`. Appui : `scale(.97)` en 100ms.
- **Cartes :** survol `translateY(-4px) scale(1.02)` + ombre, en 200ms `ease-in-out`. Inclinaison 3D qui suit la souris (PC) ou le gyroscope (téléphone), 8° maximum.
- **Reflet holo :** un calque `linear-gradient(115deg, …)` de 200 % de large aux couleurs du reflet, `mix-blend-mode: color-dodge` (ou `overlay` sur les cartes claires), décalé selon la souris ; un second calque de grain à 10 % pour les paillettes (secrète, prismatique). Au repos il est presque invisible ; au survol il monte jusqu'à l'opacité de la rareté.
- **Cérémonies (booster, retournement, rouleaux) :** à reprendre avec `apple-design` (ressorts, interruptibles, réponse dès l'appui).
- `prefers-reduced-motion` : pas d'inclinaison ni de reflet animé, fondus courts seulement.

---

## Mode selection

| Surface type | Background | Accent | Notes |
|--------------|------------|--------|-------|
| Pages (caisses, collection, marché, missions) | `#0a0a0b` | champagne, une action | Mode sombre uniquement |
| Tables de jeu | tapis `#0c3527` dans un panneau `#131315` | champagne | Blackjack, roulette, courses |
| Crash, mines, machine à sous | `#0e0e10` | champagne, vert et rouge pour gain et perte | Pas de tapis |
| Carte révélée, booster | voile `rgba(0,0,0,.7)` + flou | couleur de rareté | La carte est seule au centre |

---

## Anti-patterns

| Avoid | Why |
|-------|-----|
| Plusieurs boutons champagne à l'écran | Le doré perd son sens : une seule action principale |
| Couleurs de rareté en fond d'interface ou en texte courant | Elles appartiennent aux cartes |
| Noir pur `#000` ou ombres lourdes | La profondeur vient des paliers de gris et des filets |
| Gras 700, titres en Geist | L'identité tient à Instrument Serif et aux poids moyens |
| Reflet holo permanent ou sur le texte | Il fatigue et brouille la lecture ; il vit au survol et sur l'illustration |
| Copier un cadre, un logo ou une mise en page de cartes existantes | On reprend les codes (format, cadre, reflet, hiérarchie), pas le dessin |
| Tapis vert hors des tables de jeu | C'est le repère « table de casino » |
| Coins très arrondis sur les cartes (> 6 %) | Les cartes à collectionner restent nettes |

---

## Project overrides

Jòc (`casino-classe/index.html`) définit déjà ses jetons dans `:root` (`--bg`, `--s1`, `--gold`, `--serif`, `--commune`…) et ses raretés dans `RAR` : les garder comme noms, et aligner leurs valeurs sur ce fichier.
