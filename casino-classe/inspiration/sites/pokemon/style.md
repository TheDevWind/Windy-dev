# Pokémon Style

Site grand public chaleureux : fond gris anthracite à rayures, grosses tuiles de couleur pleine aux coins à 5 px, typo ronde Flexo, et des cartes à collectionner montrées en grand sur des plaques gris clair.

**Reference vibe:** https://www.pokemon.com/fr (accueil, desktop 1440 et mobile 390) + un article du site avec des cartes JCC en grand (`/fr/actualites/lextension-mega-evolution-poings-fluides-du-jcc-pokemon-arrive-le-6-fevrier-2027`), capturés le 2026-12-29. L'encyclopédie des cartes (`/fr/jcc-pokemon/cartes-pokemon`) n'a pas été explorée plus loin : sa liste ne s'affiche qu'après l'envoi d'un formulaire de recherche, ce qui était interdit. Les captures `.png` contiennent des illustrations Pokémon : elles restent en local, hors git.

---

## Core vibe

- **Une tuile = une couleur pleine.** Chaque actualité est un bloc de couleur franche (jaune `#daa31c`, bleu `#1b53ba`, vert `#4dad5b`, violet `#b38aea`, cyan `#30a7d7`, orange `#ee6b2f`) avec un titre blanc ou très sombre selon le contraste.
- **Image en haut, texte en bas.** Le visuel occupe le haut de la tuile, le titre en 22 px blanc est posé sur le bloc de couleur en dessous.
- **Fond gris foncé à rayures claires** derrière un grand panneau blanc : le contenu flotte sur une « page » blanche, bordée de gris.
- **Coins peu arrondis : 4-5 px** sur les boutons et tuiles, 8-12 px seulement autour des cartes.
- **Typo ronde et lisible** : Flexo (propriétaire) pour les titres, Roboto / IBM Plex Sans pour le texte, Plus Jakarta Sans 700 pour les gros titres d'article.
- **Les cartes sont des images plates**, sans effet CSS : tout le brillant est imprimé dans l'illustration. Sur la page d'article, elles sont posées sur une plaque gris clair, sans ombre, avec une loupe en bas à gauche.

---

## Color

| Role | Hex | CSS var (suggested) | Usage |
|------|-----|---------------------|-------|
| Fond de page | `#424242` + rayures `body_bg.png` | `--pk-bg` | Marges autour du panneau |
| Gris profond | `#313131` | `--pk-dark` | Bouton « Plus de Pokémon », bandeaux |
| Gris panneau | `#616161` | `--pk-grey` | Grandes zones sombres |
| Panneau | `#ffffff` | `--pk-panel` | Page de contenu |
| Plaque carte | `#f5f5f5` | `--pk-plate` | Fond sous les cartes en grand |
| Encre | `#212121` | `--pk-ink` | Texte sur fond clair / jaune |
| Texte doux | `#cccccc` / `#919191` | `--pk-muted` | Texte sur fond sombre, sous-titres |
| Jaune | `#daa31c` / `#e6bc2f` | `--pk-yellow` | Tuile vedette |
| Orange | `#ee6b2f` | `--pk-orange` | Tuile, bouton « Rechercher » |
| Bleu | `#1b53ba` | `--pk-blue` | Tuile JCC |
| Cyan | `#30a7d7` | `--pk-cyan` | Tuile |
| Vert | `#4dad5b` | `--pk-green` | Tuile |
| Violet | `#b38aea` (texte `#4b1a8e`) | `--pk-violet` | Tuile |
| Bouton bleu | `#3454de` | `--pk-cta` | Appel à l'action dans les articles |

**Rule:** les couleurs vives sont des aplats de tuiles ; le texte reste blanc ou quasi noir selon le contraste ; pas de dégradé de page.

---

## Typography

| Role | Stack |
|------|-------|
| Titres | `Flexo-Medium, arial, sans-serif` (propriétaire ; proche : `Nunito` ou `Plus Jakarta Sans`) |
| Texte | `Roboto` / `'IBM Plex Sans'` |
| Gros titre d'article | `'Plus Jakarta Sans'` 700, 36 px, blanc |

Échelle mesurée : 140 / 95 px (chiffres décoratifs), 30 px (titre de section, gris `#919191`), 24 px, **22 px (titre de tuile, le plus utilisé)**, 16 px (texte, poids 400 ou 500), 16,8 px (bouton). Texte d'article 18 px / `#202120`.

---

## Layout tokens

Panneau central étroit (≈ 820 px de contenu sur 1094 px de fenêtre), grille 2/3 + 1/3 : une tuile vedette large à gauche, 3 tuiles empilées à droite, 2 petites tuiles dessous. Espacement entre tuiles 24 px. Sections : 16-32 px de marge verticale (≈ 64 px sous la dernière). Mobile : une seule colonne, tuiles pleine largeur, image au-dessus du titre ; la tuile « Dracolosse » garde l'image à gauche, texte à droite. Navigation fixe blanche, logo à gauche, menu burger à droite.

---

## Borders, radius & elevation

| Element | Radius | Border | Shadow |
|---------|--------|--------|--------|
| Tuile (image + bloc de texte) | 5 px en bas ; 5 px en haut sur l'image | none | none |
| Bouton | 5 px | none | none |
| Bouton bleu d'article | 4 px | none | none |
| Plaque sous les cartes | 12 px | none (fond `#f5f5f5`, 16 px de marge) | none |
| Bouton qui entoure une carte | 8 px | none | `0 2px 8px 0 rgba(0,0,0,0)` au repos, transition 0,2 s (devient visible au survol, valeur d'arrivée non mesurée) |
| Carte (image) | 0 px en CSS, l'arrondi est dans l'image (≈ 4,5 % de la largeur) | dans l'image | aucune ombre du site |

Seule ombre relevée sur l'accueil : `0 0 5px 0 #808080`.

---

## Component patterns

- **Tuile d'actualité :** visuel plein bord, titre 22 px sur aplat de couleur, 24 px de marge interne environ.
- **Bouton gris :** `#313131`, texte blanc 16,8 px, 5 px de rayon, `12,6px 21px`.
- **Bouton d'article :** `#3454de`, blanc, 4 px de rayon, flèche à droite.
- **Fiche d'extension :** cadre blanc fin, titre italique, tableau « Date de sortie / Série / Nombre de cartes » à gauche des valeurs.
- **Galerie de cartes :** 2 colonnes, cartes de 358 × 500 px (rapport environ 5:7), écart de 24 px, sur plaque `#f5f5f5` à 12 px de rayon.

---

## Codes des cartes

Source : les cartes d'une page d'article (extension « Méga-Évolution – Poings Fluides »), regardées en grand. Le site ne code aucun effet : les cartes sont des PNG. Ce qui suit décrit ce que l'on voit sur l'image, et propose des valeurs pour le recréer en CSS, marquées `(proposition)`.

### Reflet holo

- **Ce qu'on voit :** sur les cartes ex, une bande pastel (vert menthe vers jaune) traverse le bandeau « forme méga-évoluée » sous le nom, et l'illustration est saturée avec des traînées de couleurs vives (rose fuchsia, vert, turquoise, orange). Les textes et bords de carte restent nets.
- **Couleurs du reflet** `(proposition)` : arc-en-ciel pastel `#ff9ad5`, `#ffd86b`, `#9bff9b`, `#6bd6ff`, `#b49bff`, à 25-40 % d'opacité.
- **Angle** `(proposition)` : bandes diagonales à 115° environ, larges d'un tiers de la carte.
- **Mouvement** `(proposition)` : la bande suit la position de la souris ou l'inclinaison du téléphone ; au repos elle est à peine visible (opacité 0,15), au survol elle monte à 0,5, transition 0,2 s (comme la transition de la plaque : `box-shadow` et `transform` en `0.2s ease-in-out`).
- **Mélange** `(proposition)` : `mix-blend-mode: color-dodge` ou `overlay` sur un calque `linear-gradient(115deg, ...)` de 200 % de large, décalé selon la souris ; un second calque de points ou de grain à 10 % pour l'effet « paillettes ».

### Cadres par rareté

Le site ne montre pas de cadre CSS par rareté. Sur les images :

| Rareté | Ce qu'on voit sur la carte |
|--------|----------------------------|
| Base / Niveau 1 | Cadre foncé arrondi, onglet « BASE » ou « NIVEAU 1 » en haut à gauche, nom en lettres claires sur bandeau coloré |
| Pokémon-ex (carte vue) | Nom en lettres dorées biseautées, suffixe « ex » stylisé en métal, encadré noir épais, illustration qui déborde sur tout le cadre (pleine carte) |
| Couleur du cadre selon le type | Psy : magenta-violet ; Dragon : orange-or ; Obscurité : bleu nuit-turquoise ; Métal : gris acier avec illustration verte (valeurs hex non mesurées) |
| Symbole de rareté | Petit symbole en bas à droite à côté du numéro (`058/080`), répété une ou deux fois pour les cartes plus rares |

Échelle à utiliser pour Jòc `(proposition)` : commune = bord gris `#8a8f98` sans reflet ; rare = bord bleu `#4ea7fc` et reflet très léger ; épique = bord violet `#b38aea` et reflet moyen ; légendaire = bord doré `#e6bc2f` (nom en lettres dorées) et reflet fort sur toute la carte.

### Hiérarchie des infos

1. **En haut :** onglet de stade (petit, majuscules, en haut à gauche), puis le **nom** (le plus gros texte de la carte, couleur dorée ou claire) et à droite **PV** (petit « PV » + valeur en gros, ex. « 330 »), suivis du symbole de type.
2. Ligne « Évolution de : … » en petit italique sous le nom.
3. **Illustration** : la plus grande zone, au centre.
4. **Talent / attaques** sur un fond parchemin pâle : nom de l'attaque en gras (≈ 2 fois la taille du texte), coût en énergie à gauche en pastilles rondes, **dégâts à droite en gros chiffres** (ex. « 160 », « 120+ »), description en petit.
5. **Pied de carte :** Faiblesse, Résistance, Retraite sur une ligne ; puis bandeau jaune de la règle (« Règle des Méga-Évolutions ex »), enfin illustrateur, numéro et rareté en tout petit.

Le talent se distingue par une étiquette rouge « Talent » ; les attaques n'ont pas d'étiquette. Les chiffres (PV, dégâts) sont toujours en gras et en grand ; tout le reste est petit et condensé.

### Arrondis et ombres

- Carte entière : rapport 5:7 (358 × 500), coins à ≈ 4,5 % de la largeur (≈ 16 px à 358 px de large).
- Cadre noir ou très foncé de ≈ 3-4 % de la largeur autour de l'illustration.
- Encadrés internes (bandeau « forme méga-évoluée », règle jaune) : coins de 4-6 px, bord clair biseauté.
- Pastilles d'énergie : cercles de ≈ 5 % de la largeur.
- Ombre : le site n'en met pas au repos ; au survol il anime `box-shadow` (`0 2px 8px`) et `transform`. Pour Jòc `(proposition)` : repos `0 2px 8px rgba(0,0,0,.25)`, survol `0 12px 28px rgba(0,0,0,.45)` avec `translateY(-4px) scale(1.02)`.

---

## Motion & effects

Transitions : `background 0.35s cubic-bezier(0.215, 0.61, 0.355, 1)` (tuiles, menus), `background-color 0.1s linear` (boutons), `box-shadow / transform 0.2s ease-in-out` (cartes en grand). Hover des tuiles `(estimated)`. Les 3 menus déroulants ouvrent en `max-height 0.35s`.

## Mode selection

| Surface | Background | Accent | Notes |
|---------|------------|--------|-------|
| Accueil, actualités | `#424242` rayé + panneau blanc | tuiles colorées | Style produit grand public |
| Page de cartes | `#f5f5f5` plaque sur blanc | bandeau de rubrique en couleur pleine | Cartes toujours au premier plan |

## Anti-patterns

| Avoid | Why |
|-------|-----|
| Copier logo, illustrations ou textes de cartes | Seul le style est repris |
| Arrondir fortement les tuiles (> 8 px) | Le site reste à 4-5 px, sauf autour des cartes |
| Mettre un effet holo sur le texte des cartes | Sur les vraies cartes le texte reste net, le reflet est dans l'illustration et les bandeaux |
| Un seul grand effet permanent | Le reflet doit apparaître au survol ou à l'inclinaison, sinon il fatigue |

## Project overrides

Jòc a déjà son style de finition tiré de Linear (`../linear/style.md`) : garder ses surfaces sombres et filets fins, et ne prendre de Pokémon que les codes des cartes ci-dessus (reflet, cadres par rareté, hiérarchie des infos).
