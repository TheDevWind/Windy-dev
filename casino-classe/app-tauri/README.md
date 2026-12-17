# Appli du casino (Tauri)

L'appli est une fenêtre native (Rust + Tauri 2) qui ouvre le casino en ligne.
Chaque mise à jour du site arrive dans l'appli sans la réinstaller.

- **Écran d'accueil** (`dist/index.html`) : vérifie la connexion, puis ouvre le casino. Sans réseau, il affiche « Réessayer ».
- **Notifications** : le site n'a accès qu'au module de notifications (`src-tauri/src/lib.rs`).
  Côté site, l'objet `NATIVE` de `index.html` les envoie quand la fenêtre est en arrière-plan (événements de la Conquête).
- **Adresse** : `CASINO_URL` à la compilation, sinon le Pi (`https://serveur-pi.taild666a5.ts.net/`).

## Construire

GitHub Actions (`.github/workflows/casino-appli.yml`) fabrique l'installeur Windows et l'APK Android.
Les fichiers sont dans l'onglet Actions, en bas de chaque exécution.

- Variable du dépôt `CASINO_URL` : adresse du casino sur le Pi.
- Secrets `ANDROID_KEYSTORE` (fichier .jks en base64) et `ANDROID_KEYSTORE_PASSWORD` : sans eux, chaque APK est signé avec une clé jetable, et il faut désinstaller l'ancienne appli avant d'installer la nouvelle.

Sur un PC avec Rust et Node :

```bash
npm ci
CASINO_URL=https://adresse-du-casino npx tauri dev
```
