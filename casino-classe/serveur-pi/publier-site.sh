#!/usr/bin/env bash
# Publie le site sur le Pi : copie index.html (et vendor/, le moteur 3D) dans /var/www/casino en le faisant
# parler à l'API du Pi (même adresse) au lieu de Supabase.
#   sudo ./publier-site.sh            # prend ../index.html
#   sudo ./publier-site.sh chemin/vers/index.html
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
SRC="${1:-../index.html}"
[ -f "$SRC" ] || { echo "Fichier introuvable : $SRC"; exit 1; }
mkdir -p /var/www/casino
sed -E "s#^const SB = '[^']*';#const SB = '';#" "$SRC" > /var/www/casino/index.html.new
grep -q "^const SB = '';" /var/www/casino/index.html.new || { echo "Ligne « const SB » introuvable : rien publié."; rm -f /var/www/casino/index.html.new; exit 1; }
mv /var/www/casino/index.html.new /var/www/casino/index.html
chmod 644 /var/www/casino/index.html
# appli installable : manifeste, service worker et icônes, à côté de index.html
APPDIR="$(dirname "$SRC")"
for f in manifest.webmanifest sw.js; do [ -f "$APPDIR/$f" ] && install -m 644 "$APPDIR/$f" /var/www/casino/$f; done
if [ -d "$APPDIR/app" ]; then mkdir -p /var/www/casino/app; install -m 644 "$APPDIR"/app/* /var/www/casino/app/; fi
# moteur 3D de la conquête (three.js), à côté de index.html
VENDOR="$(dirname "$SRC")/vendor"
if [ -d "$VENDOR" ]; then
  mkdir -p /var/www/casino/vendor
  cp "$VENDOR"/*.js "$VENDOR"/*.txt /var/www/casino/vendor/ 2>/dev/null || true
  chmod 644 /var/www/casino/vendor/*
else
  echo "Attention : dossier vendor/ introuvable, la carte 3D de la conquête ne se chargera que depuis internet (jsdelivr)."
fi
echo "Site publié : $(tailscale funnel status 2>/dev/null | grep -oE 'https://[^ ]+' | head -1)  (à la maison : http://$(hostname).local/)"
