-- Prépare la base « casino » du Pi comme chez Supabase : rôles de l'API et extension pgcrypto.
-- Lancé par install.sh et migrer-supabase.sh (en tant que postgres). Rejouable.
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticator') then create role authenticator login noinherit; end if;
end $$;
grant anon to authenticator;
grant usage on schema public to anon;

-- Aucune fonction n'est appelable par tout le monde par défaut :
-- seules celles listées par la migration (ouvertes chez Supabase) le sont.
alter default privileges in schema public revoke execute on functions from public;
