#!/usr/bin/env bash
# Installe le serveur Casino sur un Raspberry Pi à la maison (Raspberry Pi OS 64 bits, Bookworm ou plus récent),
# joignable de partout grâce à Tailscale Funnel.
#   sudo ./install.sh
# Rejouable : relancer le script met à jour le gardien, les réglages et les services.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(uname -m)" = aarch64 ] || { echo "Il faut Raspberry Pi OS 64 bits (uname -m = $(uname -m))."; exit 1; }
HOSTNAME_CASINO="${CASINO_HOSTNAME:-casino}"
say(){ printf '\n\033[1m== %s\033[0m\n' "$*"; }

say "Paquets"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q curl ca-certificates gnupg xz-utils postgresql-common nftables dnsmasq \
  python3 python3-psycopg2 ieee-data avahi-daemon libgmp10 logrotate
if [ ! -f /etc/apt/sources.list.d/caddy-stable.list ]; then
  # Caddy officiel (la version de Debian est trop ancienne pour transmettre l'IP des visiteurs venus de Tailscale)
  curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -q
fi
apt-get install -y -q caddy
if [ ! -x /usr/lib/postgresql/17/bin/postgres ]; then
  /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y   # dépôt officiel PostgreSQL (même version que Supabase)
  apt-get install -y -q postgresql-17 libpq5
fi

say "Réglages (/etc/casino/casino.env)"
install -d -m 755 /etc/casino
[ -f /etc/casino/casino.env ] || install -m 600 config/casino.env.example /etc/casino/casino.env
if ! grep -q '^KILL_SECRET=.\+' /etc/casino/casino.env; then
  sed -i "s/^KILL_SECRET=.*/KILL_SECRET=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')/" /etc/casino/casino.env
  echo "Secret du kill switch généré."
fi
chmod 600 /etc/casino/casino.env

say "Base de données"
PGCONF=/etc/postgresql/17/main
# le gardien tourne en root et se connecte en tant que « gardien » par le socket local
grep -q '^casino' "$PGCONF/pg_ident.conf" || echo 'casino  root  gardien' >> "$PGCONF/pg_ident.conf"
grep -q 'map=casino' "$PGCONF/pg_hba.conf" || sed -i '0,/^local/s//local   casino          gardien                                 peer map=casino\n&/' "$PGCONF/pg_hba.conf"
systemctl enable --now postgresql
systemctl reload postgresql
sudo -u postgres psql -X -qAtc "select 1 from pg_database where datname = 'casino'" | grep -q 1 \
  || sudo -u postgres psql -X -qc "create database casino"
sudo -u postgres psql -X -q -v ON_ERROR_STOP=1 -d casino -f db/init.sql
# la base n'écoute que sur le Pi lui-même (le pare-feu ferme aussi le port 5432)
grep -q "^listen_addresses = 'localhost'" "$PGCONF/postgresql.conf" || echo "listen_addresses = 'localhost'" >> "$PGCONF/postgresql.conf"
install -d -o postgres -g postgres -m 750 /var/backups/casino

say "API (PostgREST)"
if [ ! -x /usr/local/bin/postgrest ]; then
  URL=$(curl -fsSL https://api.github.com/repos/PostgREST/postgrest/releases/latest \
        | grep -oE '"browser_download_url": *"[^"]+(linux-static|ubuntu)-(aarch64|arm64)[^"]*\.tar\.xz"' | head -1 | cut -d'"' -f4)
  [ -n "$URL" ] || { echo "Archive PostgREST pour arm64 introuvable : télécharge-la sur github.com/PostgREST/postgrest/releases et mets le binaire dans /usr/local/bin/postgrest"; exit 1; }
  curl -fsSL "$URL" | tar -xJ -C /usr/local/bin postgrest
  chmod 755 /usr/local/bin/postgrest
fi
id postgrest >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin postgrest
if [ ! -f /etc/casino/postgrest.conf ]; then
  PW=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')
  sudo -u postgres psql -X -qc "alter role authenticator password '$PW'"
  sed "s/MOT_DE_PASSE/$PW/" config/postgrest.conf.example > /etc/casino/postgrest.conf
fi
chown root:postgrest /etc/casino/postgrest.conf; chmod 640 /etc/casino/postgrest.conf

say "Serveur web (Caddy)"
install -d -m 755 /var/www/casino /var/log/caddy
chown caddy: /var/log/caddy
install -m 644 config/Caddyfile /etc/caddy/Caddyfile
systemctl enable caddy; systemctl restart caddy

say "DNS et nom casino.local"
install -m 644 config/dnsmasq-casino.conf /etc/dnsmasq.d/casino.conf
touch /var/log/casino-dns.log; chown dnsmasq:root /var/log/casino-dns.log 2>/dev/null || true
install -m 644 config/logrotate-casino /etc/logrotate.d/casino
systemctl enable dnsmasq; systemctl restart dnsmasq
if [ "$(hostname)" != "$HOSTNAME_CASINO" ]; then
  hostnamectl set-hostname "$HOSTNAME_CASINO"
  sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t$HOSTNAME_CASINO/" /etc/hosts
fi
systemctl enable --now avahi-daemon; systemctl restart avahi-daemon

say "Gardien et services"
install -d -m 755 /opt/casino/gardien
install -m 755 gardien/gardien.py /opt/casino/gardien/gardien.py
install -d -m 755 /opt/casino/gardien/controle
install -m 644 gardien/controle/* /opt/casino/gardien/controle/
install -m 644 systemd/*.service systemd/*.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now casino-postgrest casino-sauvegarde.timer
systemctl restart casino-postgrest

if sudo -u postgres psql -X -qAtd casino -c "select 1 from pg_tables where tablename = 'casino_net_state'" | grep -q 1; then
  systemctl enable casino-gardien; systemctl restart casino-gardien
else
  echo "Le gardien démarrera après la migration (./migrer-supabase.sh)."
fi

say "Accès depuis Internet (Tailscale Funnel)"
command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
if ! tailscale status >/dev/null 2>&1; then
  echo "Ouvre le lien affiché pour relier le Pi à ton compte Tailscale (gratuit) :"
  tailscale up --ssh --hostname "$HOSTNAME_CASINO"
fi
# publie le port 80 du Pi en HTTPS sur Internet ; la première fois, Tailscale peut afficher un lien pour autoriser Funnel
tailscale funnel --bg 80
ADRESSE=$(tailscale funnel status 2>/dev/null | grep -oE 'https://[^ ]+' | head -1 | sed 's#/$##')

say "Terminé"
echo "Adresse du casino : ${ADRESSE:-voir « tailscale funnel status »}"
echo "Étapes suivantes :"
echo "  1. sudo ./migrer-supabase.sh \"<adresse Session pooler de Supabase>\""
echo "  2. sudo ./publier-site.sh"
echo "  3. Sur chacun de TES appareils : ${ADRESSE:-https://…}/acces/proprio (code admin principal)"
echo "  4. Dans esp32/killswitch/config.h : SERVER_URL=${ADRESSE:-https://…} et ce secret :"
grep '^KILL_SECRET=' /etc/casino/casino.env
