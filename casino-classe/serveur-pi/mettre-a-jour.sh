#!/usr/bin/env bash
# Met à jour un Pi déjà installé avec les fichiers de ce dossier, sans rien réinstaller :
# gardien (et appli de contrôle), configuration de Caddy, services systemd, partie réseau de la base, site.
#   sudo ./mettre-a-jour.sh
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo."; exit 1; }

echo "1/4  Gardien et appli de contrôle…"
install -d -m 755 /opt/casino/gardien/controle
install -m 755 gardien/gardien.py /opt/casino/gardien/gardien.py
install -m 644 gardien/controle/* /opt/casino/gardien/controle/

echo "2/4  Caddy et services…"
caddy validate --config config/Caddyfile --adapter caddyfile >/dev/null
install -m 644 config/Caddyfile /etc/caddy/Caddyfile
install -m 644 systemd/*.service systemd/*.timer /etc/systemd/system/
systemctl daemon-reload

echo "3/4  Base de données (partie réseau)…"
sudo -u postgres PGOPTIONS="-c client_min_messages=warning" psql -X -q -v ON_ERROR_STOP=1 -d casino -f db/pi.sql >/dev/null

echo "4/4  Site et redémarrage des services…"
./publier-site.sh >/dev/null
systemctl restart caddy        # « reload » passe par l API d admin de Caddy, coupée ici (admin off)
systemctl restart casino-gardien
sleep 2
systemctl is-active --quiet casino-gardien || { echo "Le gardien ne démarre pas : journalctl -u casino-gardien -n 30"; exit 1; }
URL=$(tailscale funnel status 2>/dev/null | grep -oE 'https://[^ ]+' | head -1 | sed 's#/$##')
echo "Mis à jour. Appli de contrôle : ${URL:-https://<ton-pi>.ts.net}/controle/"
