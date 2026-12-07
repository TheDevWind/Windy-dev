# Système d'animation

Toutes les animations du site passent par les mêmes tokens CSS et le même module JS `M`, défini dans `index.html`.

## Tokens (`:root`)

| Token | Valeur | Usage |
|---|---|---|
| `--d-micro` | 120 ms | retour immédiat : appui, survol |
| `--d-ui` | 240 ms | menus, onglets, toasts, interrupteurs |
| `--d-scene` | 600 ms | page, modale, carte qui arrive |
| `--d-cere` | 1200 ms et plus | ouverture de booster, gros gain |
| `--stagger` | 45 ms | décalage entre deux éléments d'une cascade |
| `--ease` | `cubic-bezier(.2,.8,.2,1)` | courbe par défaut, sortie douce |
| `--ease-in` | `cubic-bezier(.5,0,.75,0)` | ce qui quitte l'écran |
| `--ease-io` | `cubic-bezier(.65,0,.35,1)` | aller-retour |
| `--spring` | vrai ressort amorti (`linear()`), sinon `cubic-bezier(.34,1.56,.64,1)` | rebond franc |
| `--spring-soft` | ressort plus amorti | arrivée d'élément, réordonnancement |

En JS, les mêmes valeurs sont dans `M.D` (durées) et `M.E` (courbes).

## Règles de rendu

- N'animer que `transform` et `opacity`. Les couleurs ne changent que par transition courte, jamais en boucle.
- Web Animations API (`M.animate`) ou transitions CSS. `requestAnimationFrame` pour ce qui suit le pointeur ou un compteur.
- `will-change` seulement le temps de l'animation (option `wc` de `M.animate`).

## Module `M`

| Fonction | Rôle |
|---|---|
| `M.animate(el, images, {duration, easing, delay, calm, wc})` | Anime un élément et renvoie une promesse, jamais rejetée. |
| `M.stagger(els, images, {step, max})` | Cascade : décalage de 45 ms par défaut, plafonné à 600 ms. |
| `M.flip(conteneur, sélecteur, changement)` | Réordonne sans saut. Les éléments sont identifiés par `data-flip` ou `data-id`. |
| `M.count(el, de, à, {format, duration})` | Compteur qui défile. |
| `M.canFlash()` | Autorise au plus 3 flashs par seconde, et aucun en mode réduit. |
| `M.frame(fn)` | Regroupe les appels sur une seule image (pointeur, gyroscope). |
| `M.vibrate(motif)` | Vibration sur mobile, coupée en mode réduit. |
| `M.wait(ms)` | Pause, nulle en mode réduit. |
| `M.reduced()`, `M.set(bool)` | Lit ou change le réglage « Animations réduites ». |

## Animations réduites

- **Déclenchement** : le mode est actif si l'appareil le demande (`prefers-reduced-motion`) ou si le joueur l'active dans son profil. Le choix du joueur est enregistré dans `localStorage` sous `casino_motion`.
- **Effet visible** : `<html data-motion="reduced">`. Les animations CSS s'arrêtent sur leur état final. Les transitions ne gardent que l'opacité et les couleurs, en 160 ms.
- **Version calme** : par défaut, `M.animate` ne garde que les images clés d'opacité. On peut donner une autre version avec l'option `calm`. Sans opacité, l'élément passe directement à son état final.
- **Dans le code** : la variable `RM` suit ce réglage pour le code existant.
