-- ---------------------------------------------------------------- 5. Onglets masqués, fermeture du site, suspension des accès
-- site.mode : auto (fermé pendant les créneaux du calendrier), ferme (fermé tout de suite), ouvert (calendrier ignoré)
create or replace function casino_site_closed() returns boolean language sql stable security definer set search_path to 'public' as $$
  select case coalesce(casino_opt('site')->>'mode', 'auto') when 'ferme' then true when 'ouvert' then false
              else casino_sched_on(casino_opt('site')) end $$;

create or replace function casino_site_message() returns text language sql stable security definer set search_path to 'public' as $$
  select nullif(btrim(casino_opt('site')->>'message'), '') $$;

-- Réglages actuels pour l'admin (onglets, site, état calculé maintenant)
create or replace function casino_admin_options(p text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return jsonb_build_object('options', (select options from casino_settings where id = 1),
    'tabs_now', casino_tabs_state(), 'site_closed', casino_site_closed(),
    'lockdown', (select to_jsonb(s) - 'id' from casino_net_state s where id = 1),
    'now', to_char(now() at time zone 'Europe/Paris', 'YYYY-MM-DD"T"HH24:MI'));
exception when undefined_table then
  return jsonb_build_object('options', (select options from casino_settings where id = 1), 'tabs_now', casino_tabs_state(),
    'site_closed', casino_site_closed(), 'lockdown', null, 'now', to_char(now() at time zone 'Europe/Paris', 'YYYY-MM-DD"T"HH24:MI'));
end $$;

-- Bouton « Suspendre les accès » de l'admin : la même pause que l'appli de contrôle du téléphone
create or replace function casino_admin_net_lock(p text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_owner(p);
  update casino_net_state set lockdown = true, lockdown_at = now(), lockdown_mode = 'pause' where id = 1 and not lockdown;
  insert into casino_net_alerts(level, kind, detail) values ('attention', 'pause', 'Accès suspendus depuis l''espace admin');
  perform pg_notify('casino_net', 'sync');
end $$;

do $$ begin
  if to_regclass('public.casino_net_state') is null then
    -- pas sur le Raspberry Pi : la suspension n'existe pas
    execute 'drop function if exists casino_admin_net_lock(text)';
  end if;
end $$;

revoke all on function casino_site_closed(), casino_site_message(), casino_admin_options(text) from public;
grant execute on function casino_admin_options(text) to anon, authenticated;
-- appelée par PostgREST avant chaque requête (db-pre-request), avec le rôle anon
revoke all on function casino_pre_request() from public;
grant execute on function casino_pre_request() to anon, authenticated;
do $$ begin
  if to_regprocedure('casino_admin_net_lock(text)') is not null then
    revoke all on function casino_admin_net_lock(text) from public;
    grant execute on function casino_admin_net_lock(text) to anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'gardien') then
    grant execute on function casino_site_closed(), casino_site_message() to gardien;
  end if;
end $$;
