#!/usr/bin/env bash
# Copie tout le Casino (tables casino_*, données, fonctions, droits) de Supabase vers le Pi.
#
#   sudo ./migrer-supabase.sh "postgresql://postgres.xxxx:MOT_DE_PASSE@aws-0-xx.pooler.supabase.com:5432/postgres"
#   sudo ./migrer-supabase.sh --remplacer "…"   # écrase une base casino déjà remplie
#
# L'adresse se trouve dans le tableau de bord Supabase : bouton « Connect », « Session pooler ».
# Rien n'est modifié chez Supabase : on ne fait que lire.
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "Lance ce script avec sudo."; exit 1; }

REMPLACER=0
if [ "${1:-}" = "--remplacer" ]; then REMPLACER=1; shift; fi
SRC="${1:-${SUPABASE_DB_URL:-}}"
[ -n "$SRC" ] || { read -rsp "Adresse de connexion Supabase (Session pooler) : " SRC; echo; }

PGBIN=/usr/lib/postgresql/17/bin
[ -x "$PGBIN/pg_dump" ] || { echo "PostgreSQL 17 manquant : lance d'abord ./install.sh"; exit 1; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT; chmod 755 "$TMP"
OUT=/var/backups/casino; mkdir -p "$OUT"; chown postgres: "$OUT"
asdb(){ sudo -u postgres psql -X -v ON_ERROR_STOP=1 -q "$@"; }

echo "1/5  Lecture des tables et des données chez Supabase…"
"$PGBIN/pg_dump" "$SRC" --no-owner --no-privileges --no-comments --table='public.casino_*' -f "$TMP/tables.sql"

echo "2/5  Lecture des fonctions et des droits…"
"$PGBIN/psql" "$SRC" -X -At -v ON_ERROR_STOP=1 -c "
  select pg_get_functiondef(p.oid) || ';'
    from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname like 'casino\_%' and p.prokind in ('f','p') order by p.proname" > "$TMP/fonctions.sql"
"$PGBIN/psql" "$SRC" -X -At -v ON_ERROR_STOP=1 -c "
  select format('grant execute on function public.%I(%s) to %s;', p.proname, pg_get_function_identity_arguments(p.oid), r)
    from pg_proc p cross join (values ('anon'), ('authenticated')) v(r)
   where p.pronamespace = 'public'::regnamespace and p.proname like 'casino\_%'
     and has_function_privilege(r, p.oid, 'execute') order by 1" > "$TMP/droits.sql"
echo "     $(grep -c '^CREATE TABLE' "$TMP/tables.sql") tables, $(grep -c '^CREATE OR REPLACE' "$TMP/fonctions.sql") fonctions, $(grep -c 'to anon;' "$TMP/droits.sql") ouvertes au site"

if asdb -d casino -Atc "select 1 from pg_tables where tablename = 'casino_players'" 2>/dev/null | grep -q 1; then
  if [ "$REMPLACER" = 1 ]; then
    echo "     Base existante : sauvegarde dans $OUT puis remplacement."
    sudo -u postgres pg_dump -Fc casino > "$OUT/avant-migration-$(date +%F-%H%M).dump"
    systemctl stop casino-gardien casino-postgrest 2>/dev/null || true
    asdb -c "drop database casino"
  else
    echo "La base casino contient déjà des données. Relance avec --remplacer pour l'écraser (une sauvegarde est faite avant)."
    exit 1
  fi
fi

echo "3/5  Création de la base sur le Pi…"
asdb -Atc "select 1 from pg_database where datname = 'casino'" | grep -q 1 || asdb -c "create database casino"
asdb -d casino -f db/init.sql

echo "4/5  Import (tout ou rien)…"
{
  echo "set check_function_bodies = off;"
  cat "$TMP/tables.sql"
  # pg_dump vide le chemin de recherche : on le remet, car des fonctions prennent une table comme type (casino_tables…)
  echo "set search_path = public, extensions;"
  cat "$TMP/fonctions.sql"
  echo "revoke execute on all functions in schema public from public, anon, authenticated;"
  cat "$TMP/droits.sql"
} > "$TMP/import.sql"
asdb -d casino -1 -f "$TMP/import.sql"
asdb -d casino -f db/pi.sql
for f in db/v[0-9]*/*.sql; do asdb -d casino -f "$f"; done

echo "5/5  Vérification…"
asdb -d casino -At -c "select 'joueurs : ' || count(*) from casino_players" || true
asdb -d casino -At -c "select 'cartes : ' || count(*) from casino_cards" || true
systemctl restart casino-postgrest
systemctl enable casino-gardien; systemctl restart casino-gardien
echo "Migration terminée. Étape suivante : sudo ./publier-site.sh"
