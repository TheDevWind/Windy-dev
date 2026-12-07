# Serveur Casino sur Raspberry Pi (à la maison, joignable de partout)

Le Pi, chez toi, fait tout : le site, la base de données, l'API, le contrôle d'accès, l'analyse réseau et le kill switch. **Tailscale Funnel** le publie sur Internet en HTTPS, à une adresse du type `https://casino.nom-du-reseau.ts.net`. Tu n'ouvres aucun port sur ta box, et l'IP de la maison reste cachée.

```
 N'importe où (école, 4G…)                       Maison
 ────────────────────────                        ──────────────────────────────────────────────
  élève      ─┐                                  ┌ Raspberry Pi ─────────────────────────────┐
  toi        ─┼── https://casino.xxx.ts.net ───► │ Tailscale Funnel → Caddy (site + API)      │
  ESP32 (kill switch) ─┘    (Tailscale)          │   chaque requête vérifiée par le gardien  │
                                                 │ PostgREST → PostgreSQL 17                  │
                                                 │ analyse du réseau de la maison (DNS, ARP)  │
                                                 └───────────────────────────────────────────┘
```

## Ce qu'il fait

- **Première connexion** : quelqu'un qui ouvre le site pour la première fois voit la page « Demander l'accès » et donne juste un nom. Tant qu'un admin n'a pas accepté, rien d'autre n'est accessible, même pas l'API.
- **Identification** : sur Internet, on ne voit pas les adresses MAC. Chaque appareil est donc reconnu par un **cookie secret** que le serveur lui donne au moment de la demande. Refusé ou bloqué, l'appareil ne passe plus. Tu peux aussi bloquer **son adresse IP**. Attention : à l'école, beaucoup d'élèves partagent la même adresse.
- **Toi** : sur chacun de tes appareils, ouvre `/acces/proprio` et entre le code admin principal. Ces appareils passent toujours, même pendant le kill switch.
- **Validation** : dans l'admin, onglet **Réseau** (code admin principal seulement), tu acceptes ou refuses les demandes. Tu peux aussi faire bloquer automatiquement une demande restée sans réponse après N heures (0 = jamais, par défaut).
- **Analyse réseau** :
  - visiteurs du site : requêtes et volume par appareil sur 24 h, navigateur, dernière IP ;
  - réseau de la maison : appareils vus (fabricant, MAC aléatoire repérée), sites demandés (si la box donne le Pi comme DNS), scans de ports, usurpation d'adresse ;
  - alertes : nouvelle demande, code propriétaire faux, demandes en rafale, kill switch refusé ou déclenché.
- **Kill switch**, de n'importe où, avec deux combinaisons sur l'ESP32 :
  - **verrou** : tous les écrans passent au noir en moins de 5 secondes, tout est fermé sauf tes appareils, et le serveur **reste allumé**. Tu rouvres ensuite depuis n'importe où ;
  - **extinction** : pareil, puis le Pi **s'éteint** après 15 secondes. Pour le rallumer, il faut être à la maison (débrancher, rebrancher). Au redémarrage, tout reste fermé.

  Dans les deux cas, chaque visiteur est suspendu : tu le rouvres à la main dans l'onglet Réseau, puis « Rouvrir le casino » pour accepter de nouveau les demandes.

## Matériel

- Raspberry Pi 4 ou 5 (2 Go suffisent), carte microSD 16 Go ou plus, alimentation officielle, câble Ethernet vers la box (recommandé).
- ESP32 (n'importe quelle carte de développement), un bouton poussoir, deux fils.
- Un compte **Tailscale** gratuit (tailscale.com).

## Installation

1. **Raspberry Pi Imager** : installe **Raspberry Pi OS Lite (64 bits)**. Dans les réglages de l'Imager, active SSH et donne un nom d'utilisateur.
2. Copie le dossier `serveur-pi` sur le Pi, puis :

   ```bash
   cd serveur-pi
   ```

   ```bash
   sudo ./install.sh
   ```

   Pendant l'installation, ouvre le lien Tailscale affiché pour relier le Pi à ton compte. La première fois, Tailscale peut aussi afficher un lien pour **autoriser Funnel** : ouvre-le et accepte. À la fin, le script affiche l'adresse du casino et le secret du kill switch.

3. **Copie la base depuis Supabase** (tables, joueurs, cartes, fonctions, droits). L'adresse est dans le tableau de bord Supabase, bouton **Connect**, **Session pooler** (avec le mot de passe de la base) :

   ```bash
   sudo ./migrer-supabase.sh "postgresql://postgres.xxxx:MOT_DE_PASSE@aws-0-xx.pooler.supabase.com:5432/postgres"
   ```

   Rien n'est modifié chez Supabase. Pour recopier plus tard par-dessus (une sauvegarde est faite avant) : `--remplacer`.

4. **Publie le site** (il parlera au Pi au lieu de Supabase) :

   ```bash
   sudo ./publier-site.sh
   ```

5. **Enregistre tes appareils** : sur ton ordinateur et ton téléphone, ouvre `https://casino.xxx.ts.net/acces/proprio` et entre le code admin principal.

6. Donne l'adresse `https://casino.xxx.ts.net` aux élèves. Utilise toujours cette adresse, même à la maison : avec `http://casino.local`, le navigateur garde un autre cookie et il faudrait valider l'appareil deux fois.

7. **Analyse DNS de la maison** (facultatif) : dans la box, règle le serveur DNS distribué sur l'IP du Pi.

## Kill switch (ESP32)

Câblage : un bouton entre **GPIO 13** et **GND**. La LED de la carte (GPIO 2) sert de témoin.

1. Arduino IDE, gestionnaire de cartes : installe **esp32** (Espressif).
2. Dans `esp32/killswitch/`, copie `config.h.example` en `config.h` et remplis :
   - le Wi-Fi où sera l'ESP32 (celui de l'école, par exemple) et un second réseau de secours (le partage de connexion de ton téléphone) ;
   - `SERVER_URL` : l'adresse du casino ;
   - `KILL_SECRET` : affiché à la fin de `install.sh`, ou `sudo grep KILL_SECRET /etc/casino/casino.env` ;
   - tes deux combinaisons (`C` = appui court, `L` = appui long) : `PATTERN_LOCK` pour verrouiller, `PATTERN_OFF` pour verrouiller puis éteindre.
3. Téléverse. Le moniteur série (115200) affiche la connexion Wi-Fi et les ordres envoyés.

Témoins : LED fixe 3 s = ordre accepté ; 5 clignotements lents = échec (Wi-Fi, serveur injoignable) ; 2 clignotements courts = mauvaise combinaison. Après 5 mauvaises combinaisons, le bouton est ignoré une minute. Après une bonne combinaison, la LED clignote vite 3 secondes : un appui **annule**.

Sécurité : le serveur envoie un défi à usage unique (valable 20 s), l'ESP32 le signe avec le secret et le mode choisi (HMAC-SHA256), en HTTPS avec vérification du certificat. Un ordre rejoué ou mal signé est refusé et lève une alerte grave ; après 5 refus, l'adresse est ignorée une minute.

Si le Wi-Fi de l'école demande une page de connexion (portail captif), l'ESP32 ne pourra pas s'y connecter : utilise le partage de connexion de ton téléphone comme second réseau.

## Appli de contrôle (téléphone)

Adresse : `https://<ton-pi>.ts.net/controle/`. Elle est réservée à tes appareils propriétaire. Sur un appareil qui ne l'est pas encore, elle demande le code admin principal.

- **Installer sur l'écran d'accueil.** Sur Android (Chrome) : menu ⋮ → *Ajouter à l'écran d'accueil* (ou *Installer l'appli*). Sur iPhone (Safari) : bouton Partager → *Sur l'écran d'accueil*.
- **Sur iPhone,** l'appli installée a ses propres cookies, séparés de Safari : au premier lancement, elle redemande le code admin principal. C'est normal, une seule fois suffit.
- **Suspendre les accès :** tout le monde sauf toi voit la page noire. Les visiteurs gardent leur accès, et **Rouvrir le casino** les fait revenir d'un coup. Le kill switch, lui, suspend chaque visiteur, qu'il faut ensuite rouvrir un par un.
- **En attente :** accepte ou refuse les demandes d'accès et rouvre les visiteurs suspendus par le kill switch.
- **Redémarrer** et **Éteindre** demandent une confirmation. On voit aussi la température, le processeur, la mémoire, le disque, l'état des services et les dernières alertes.
- **Rallumer :** un Pi éteint n'écoute plus rien, donc ni l'appli ni rien d'autre ne peut le rallumer à distance. Il faut couper puis remettre son courant. Une prise connectée (avec son appli) permet de le faire de partout.

## Rouvrir après un kill switch

1. Mode **extinction** seulement : à la maison, débranche puis rebranche le Pi. Il redémarre **fermé**.
2. Depuis un de tes appareils, admin, onglet **Réseau** : rouvre chaque visiteur avec ✓.
3. **Rouvrir le casino** pour que de nouvelles personnes puissent de nouveau demander l'accès.

Tu as perdu le cookie de ton appareil (navigateur vidé) ? `/acces/proprio` marche aussi pendant le verrou.

## Limites

- Si le Pi ou la connexion de la maison tombe, le casino est injoignable. Le kill switch aussi : le casino est alors déjà inaccessible pour tout le monde.
- Un élève qui vide ses cookies ou change de navigateur redevient inconnu et doit refaire une demande.
- L'analyse du réseau de la maison ne concerne que la maison ; à l'école, le serveur ne voit que les visites du site.
- Tailscale Funnel est gratuit, avec une limite de débit largement suffisante pour une classe.

## Au quotidien

| Besoin | Commande |
|---|---|
| Adresse publique | `tailscale funnel status` |
| État des services | `systemctl status casino-gardien casino-postgrest caddy` |
| Journal du gardien | `journalctl -u casino-gardien -f` |
| Mettre à jour le site | `sudo ./publier-site.sh` |
| Mettre à jour le gardien, l'appli de contrôle et Caddy | `sudo ./mettre-a-jour.sh` |
| Administrer le Pi de n'importe où | `tailscale ssh <utilisateur>@casino` (depuis un appareil relié à ton compte Tailscale) |
| Sauvegardes (chaque nuit, 14 jours) | `/var/backups/casino/` |
| Restaurer une sauvegarde | `sudo -u postgres pg_restore --clean -d casino /var/backups/casino/casino-AAAA-MM-JJ.dump` |
| **Secours** : rouvrir le casino depuis le Pi | `sudo -u postgres psql casino -c "update casino_net_state set lockdown = false"` puis `sudo systemctl restart casino-gardien` |

## Fichiers

| Fichier | Rôle |
|---|---|
| `install.sh` | installe et configure tout, Tailscale compris (rejouable) |
| `migrer-supabase.sh` | copie le Casino depuis Supabase |
| `publier-site.sh` | publie `index.html` en le branchant sur le Pi |
| `mettre-a-jour.sh` | met à jour un Pi déjà installé (gardien, appli, Caddy, base, site) |
| `gardien/gardien.py` | contrôle d'accès, page de demande, page noire, kill switch, analyse |
| `gardien/controle/` | appli de contrôle pour téléphone (`/controle/`) |
| `db/init.sql`, `db/pi.sql` | rôles de l'API, tables et fonctions `casino_net_*` |
| `config/` | Caddy, PostgREST, dnsmasq, logrotate, modèle de `casino.env` |
| `systemd/` | services et sauvegarde nocturne |
| `esp32/killswitch/` | firmware du kill switch |
