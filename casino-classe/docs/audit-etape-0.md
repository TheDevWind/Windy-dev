# Audit du Casino de la classe : étape 0

7 décembre 2026. Aucune modification du site.

Version auditée : `casino-classe/index.html` du commit `ca60df1` (v3.1, avec l'équipe et les gabarits de stats).

## Méthode

- **Copie de travail** : l'audit tourne sur une copie du site dans un dossier temporaire. Un faux backend y intercepte uniquement les appels `…supabase.co/rest/v1/rpc/*`, car Supabase est injoignable depuis le navigateur de test. Les vrais appels API du site ne sont pas modifiés.
- **Navigateur** : Chromium (Playwright), servi en http (`http://casino.test/`) plutôt qu'en `file://`.
- **Formats** : desktop 1440×900 et mobile 390×844. Les débordements ont aussi été testés en 1024, 768 et 320.
- **Vues** :
  - accueil et connexion ;
  - caisses, avec l'ouverture d'un booster ;
  - collection, avec le détail d'une carte ;
  - les quatre jeux, au repos et en cours de partie ;
  - marché, missions, classement, profil.
- **Mesures** :
  - animations en cours, via `document.getAnimations()` sur chaque vue ;
  - images par seconde mesurées avec `requestAnimationFrame` pendant 3 s ;
  - layout shift (CLS) via `PerformanceObserver` ;
  - mobile émulé avec le CPU ralenti ×4 (CDP).
- **Skill `design-taste-frontend`** :
  - `copy-lint` et `consistency.mjs`, en mode `--quick`, à 1440 et 390, pour une page de type gaming ;
  - vidéos « avant » des animations clés.

## 1. Ce qui est statique, plat ou générique

### Accueil / connexion
- Les trois cartes en éventail sont posées d'un coup, sans entrée orchestrée ni parallaxe.
- Le titre « Le casino *de la classe* » est statique : pas de révélation mot par mot, et le mot doré ne s'allume pas.
- **Mobile** : le formulaire n'est pas visible sans défiler. La page fait 1030 px pour un écran de 844 px, et les champs commencent sous la ligne de flottaison.
- Les boutons n'ont pas d'état « chargement » ni « succès ». Le passage à la page suivante est une coupure sèche.

### Ouverture de booster (l'écran le plus important)
- Séquence actuelle :
  1. le booster tremble (`shake`) ;
  2. il s'ouvre (`burst`) ;
  3. une bande de défilement façon roulette à caisses tourne ;
  4. la carte est révélée.
- Il n'y a ni geste de déchirure, ni jauge de tension, ni réaction au curseur avant l'ouverture.
- **Règle de jeu à connaître** : un booster donne **une seule carte**. `casino_open_case` renvoie une carte par achat. La séquence décrite dans la demande (plusieurs cartes face cachée, puis un récapitulatif de valeur) suppose un pack de plusieurs cartes, donc un changement de règle.
- L'intensité par rareté existe déjà en partie (particules `burst()`, couleur de la rareté), mais sans palier « ralenti », sans assombrissement plein écran et sans vibration.
- Le bouton « Passer l'animation » existe déjà.

### Cartes
- Inclinaison 3D qui suit la souris et reflet (`--mx`, `--my`) : déjà présents.
  - Le gestionnaire `pointermove` écrit dans le style à chaque évènement, sans `requestAnimationFrame`.
  - Il n'y a pas de transition de retour amortie : la carte revient d'un coup.
- Pas de retournement 3D pour voir le verso.
- L'effet des cartes secrètes (`twinkle`, `glitch`) tourne en permanence, même quand la carte est immobile.

### Collection
- La grille apparaît d'un coup, sans cascade.
- Les filtres reconstruisent la grille (`innerHTML`) : les cartes sautent, sans animation FLIP.
- Le détail s'ouvre dans une modale centrée qui apparaît en fondu, sans transition partagée depuis la carte cliquée.

### Jeux
- **Machine à sous** : les rouleaux défilent via `setInterval` et un `translateY` par symbole, puis s'arrêtent sans rebond. Pas de lumière ni de pluie de jetons sur un gros gain.
- **Roulette** : la roue tourne avec une transition CSS. Il n'y a pas de bille, pas de zoom sur le numéro gagnant, et le ralenti n'est que celui de la courbe d'easing.
- **Blackjack** : les cartes apparaissent (`deal`) sans glisser depuis un sabot. La carte cachée se retourne sans suspense.
- **Pile ou face** : la pièce tourne (`toss`) sans rebond.
- **Solde** : le compteur défile déjà (`setCoins`, avec un « +/- » qui flotte). Il n'y a pas de vert ou de rouge sur le chiffre lui-même.
- **Mises** : les jetons sont des boutons, rien ne glisse sur le tapis.

### Classement, missions, marché, profil
- **Podium** : il est statique, il ne monte pas.
- **Missions** : elles n'ont pas de barre de progression. Il n'existe pas de donnée de progression : une mission est à faire, en attente ou faite.
- **Toasts** : ils glissent sans élasticité. « Impossible de joindre le serveur » n'est qu'un toast, il n'y a pas d'écran d'état avec « Réessayer ».
- **Transitions de page** : aucune, le contenu est remplacé d'un coup.
- **Profil** : l'historique des jetons est une simple liste, sans courbe.

## 2. Animations existantes et leur coût

**25 `@keyframes`** :
`charge`, `crateout`, `deal`, `dropin`, `ember`, `epic`, `fanin`, `fin`, `flash`, `floatup`, `glitch`, `lidjump`, `mup`, `mwin`, `prism`, `quake`, `rot`, `shake`, `spin`, `stack`, `sweep`, `tin`, `toss`, `twinkle`, `winpulse`.

**Moteurs** : 6 `requestAnimationFrame`, 4 `setInterval` (les 3 jeux, plus le rafraîchissement du solde), aucun appel à la Web Animations API.

### Animations infinies (repérées en direct sur les vues)

| Animation | Où | Propriétés animées | Coût |
|---|---|---|---|
| `spin` (variable `@property --ang`, dégradé conique) | bordure des cartes prismatiques et du dos de carte révélé | variable CSS → **repeint à chaque image** | élevé (une par carte prismatique visible) |
| `sweep` | reflet de toutes les cartes rares et plus | `background-position` | **repeint** |
| `prism` | cartes prismatiques | `background-position` | **repeint** |
| `epic` | cartes épiques | `filter: drop-shadow` | **repeint**, le plus coûteux |
| `glitch` | nom des cartes secrètes | `transform` + `text-shadow` | repeint du texte |
| `ember`, `twinkle` | légendaires, secrètes | `opacity` | faible (composité) |
| `rot` (30 s) | rayons derrière la carte révélée | `transform` | faible |

- La collection compte 8 animations infinies, et 10 avec la modale de détail. Elles tournent même hors écran et même quand rien ne bouge.

### Transitions sur des propriétés non composées

`width` (barre de progression), `left`, `filter`, `box-shadow`, `background`, `border-color`.

### Autres points de coût

- **`backdrop-filter: blur()`** : 6 éléments (barre du haut, barre d'onglets mobile, toasts, modale, prix des caisses, scène d'ouverture). Le flou sous la modale d'ouverture est le plus coûteux, car il recalcule toute la page derrière à chaque image.
- **`will-change: transform`** : 2 éléments seulement. Correct, mais rien n'est préparé pour l'ouverture.

### Mesures (Chromium sans GPU : chiffres pessimistes, mais comparables entre eux)

| Scène | Desktop | Mobile, CPU ×4 |
|---|---|---|
| Collection au repos | 54 i/s | 59 i/s |
| Collection, survol des cartes | 49 i/s (p95 33 ms) | 56 i/s |
| **Ouverture de booster** | **14 i/s** (37 images > 50 ms) | 42 i/s |
| Roulette | 60 i/s | 60 i/s |

- **L'ouverture de booster est la seule scène vraiment lente.** En cause : le flou de fond plein écran, la bande de 60 cartes illustrées qui défile avec des ombres, et les reflets animés.
- Layout shift : 0 sur les pages, 0,005 à 0,008 pendant l'ouverture (sous le seuil de 0,1).

### Accessibilité du mouvement

- **Préférence système** : `prefers-reduced-motion` est respecté globalement, en ramenant les durées à 0,01 ms. Ça coupe aussi les retours utiles au lieu de les remplacer par un fondu calme.
- **Réglage dans le site** : il n'y en a pas pour réduire les animations.

## 3. Résultats du skill `design-taste-frontend`

- **`copy-lint`** : 0 mot lu. Le site écrit tout son texte en JavaScript, et l'outil lit le HTML statique. Il ne pourra rien vérifier tant que le texte n'est pas dans le HTML.
- **`consistency.mjs`** : 65 FAIL et 38 WARN. Ils se répartissent en deux groupes.

### Vrais problèmes à corriger

| Constat | Détail |
|---|---|
| **Défilement horizontal à 1024 px** | La page fait 1137 px de large. La barre du haut (navigation, solde, avatar) ne tient pas. |
| Débordement à 320 px | L'avatar et les filtres de la collection dépassent de 25 px. |
| Prix sur le texte | Sur le booster saisonnier en mobile, le prix « 250 » recouvre « Édition limitée · 2 cartes possibles ». |
| Contraste du badge | La pastille rouge de notification fait 3,9:1, il faut 4,5:1. |
| Contraste des surtitres | Les petits textes en capitales (« BOUTIQUE »…) sont sous 4,5:1. |
| Contraste de la barre mobile | Les onglets inactifs font 2,7:1 sur le fond flouté. |
| Zone de saison à moitié vide | Avec un seul booster saisonnier, 51 % du bloc est vide. |
| Cibles tactiles | 13 avertissements de cibles sous 44 px sur mobile : puces de mise, filtres, petits boutons. |
| Métadonnées | Pas de lien d'évitement (skip link), pas de description ni de balises de partage. |

### Règles de site vitrine, qui ne s'appliquent pas à une appli de jeu

« Une section par écran », « le héros remplit le premier écran », « le h1 nomme ce qui est vendu », « bords de conteneur égaux », et 16 FAIL « links ». Les liens en `#caisses` sont la navigation interne de l'appli : l'outil les croit cassés parce qu'il ne lit pas le routage par hash.

Pour faire passer le gate, il faudra les déclarer en dérogation dans `.taste-skill/waivers.json`, avec ces raisons. Les respecter casserait l'appli.

## 4. Contraintes relevées pour la suite

1. **Booster à une carte** (voir section 1). Une ouverture à plusieurs cartes demande soit un changement de règle, soit un achat groupé : par exemple « Ouvrir ×5 », qui fait 5 achats normaux sans changer les règles. C'est une décision à prendre.
2. **Missions** : il n'existe pas de donnée de progression. Une barre qui se remplit n'a de sens que pour une jauge réelle, par exemple la collection (8 sur 12), ou les missions du jour faites sur le total.
3. **Violet** : le skill interdit le violet dans le design du site. La demande veut une « onde violette » pour l'épique, qui est la couleur de rareté existante. On garde la couleur de rareté, puisque c'est une donnée du jeu.
4. **Fichiers** : séparer le CSS et le JS change le déploiement (plusieurs fichiers). Netlify le gère sans souci.
5. **Lighthouse** : il n'est pas installé dans le conteneur. Il pourra passer par `npx lighthouse` avec le Chromium déjà présent.

## Fichiers produits (hors dépôt)

- Captures de toutes les vues, en 1440 et 390.
- Planche de la séquence d'ouverture actuelle.
- Vidéos « avant » : booster, rouleaux, roulette, blackjack, pile ou face, carte de la collection, connexion mobile.
- Rapport complet du checker.
