-- =====================================================================
--  Casino de la classe : partie « réseau » du serveur Raspberry Pi
--  À appliquer APRÈS la migration des tables et fonctions casino_*.
--  Rejouable sans risque (create if not exists / create or replace).
-- =====================================================================

-- Appareils.
--   web : visiteur du site (maison ou Internet), reconnu par un jeton gardé dans son navigateur.
--         id = « w-… », seul le hachage du jeton est stocké.
--   lan : appareil vu sur le réseau de la maison (id = adresse MAC), pour l'analyse seulement.
--   ip  : adresse IP bloquée à la main (id = « ip:<adresse> »).
create table if not exists casino_net_devices(
  id text primary key,
  kind text not null default 'web' check (kind in ('web','lan','ip')),
  token_hash text unique,
  name text,
  ip text,
  vendor text,
  status text not null default 'vu'
    check (status in ('vu','demande','autorise','refuse','bloque','suspendu','proprio')),
  user_agent text,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  requested_at timestamptz,
  decided_at timestamptz);

-- Trafic par appareil, par minute. rx = octets envoyés par l'appareil, tx = octets reçus, hits = requêtes.
create table if not exists casino_net_traffic(
  dev text not null, at timestamptz not null,
  rx bigint not null default 0, tx bigint not null default 0, hits int not null default 0,
  primary key (dev, at));

-- Sites demandés par les appareils de la maison qui utilisent le Pi comme serveur DNS.
create table if not exists casino_net_dns(
  dev text not null, domain text not null, day date not null, hits int not null default 0,
  primary key (dev, domain, day));

create table if not exists casino_net_alerts(
  id bigserial primary key,
  at timestamptz not null default now(),
  level text not null default 'info' check (level in ('info','attention','grave')),
  kind text not null,
  dev text,
  ip text,
  detail text not null,
  seen boolean not null default false);
create index if not exists casino_net_alerts_at on casino_net_alerts(at desc);

-- État général : verrouillage après un kill switch.
create table if not exists casino_net_state(
  id int primary key default 1 check (id = 1),
  lockdown boolean not null default false,
  lockdown_at timestamptz,
  lockdown_mode text,                          -- verrou | extinction
  pending_hours int not null default 0);      -- 0 = une demande n'expire jamais ; sinon bloquée après N heures sans réponse
insert into casino_net_state(id) values (1) on conflict do nothing;

-- Ces tables ne sont lisibles que par les fonctions ci-dessous (et le gardien).
alter table casino_net_devices enable row level security;
alter table casino_net_traffic enable row level security;
alter table casino_net_dns enable row level security;
alter table casino_net_alerts enable row level security;
alter table casino_net_state enable row level security;
revoke all on casino_net_devices, casino_net_traffic, casino_net_dns, casino_net_alerts, casino_net_state from public;
do $$ begin if exists (select 1 from pg_roles where rolname = 'anon') then
  execute 'revoke all on casino_net_devices, casino_net_traffic, casino_net_dns, casino_net_alerts, casino_net_state from anon'; end if; end $$;

-- Le réseau est réservé au code admin principal (le propriétaire), comme l'onglet Équipe.
create or replace function casino_net_need_owner(p text) returns void
 language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not coalesce((casino_admin_who(p)->>'owner')::boolean, false) then
    raise exception 'Réservé au code admin principal';
  end if;
end $$;

create or replace function casino_net_notify() returns void language sql as $$ select pg_notify('casino_net', 'sync') $$;

-- Tableau de bord
create or replace function casino_admin_net(p text)
 returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  return jsonb_build_object(
    'state', (select jsonb_build_object('lockdown', lockdown, 'lockdown_at', lockdown_at, 'lockdown_mode', lockdown_mode, 'pending_hours', pending_hours) from casino_net_state),
    'devices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', d.id, 'kind', d.kind, 'name', d.name, 'ip', d.ip, 'vendor', d.vendor, 'status', d.status, 'user_agent', d.user_agent,
        'first_seen', d.first_seen, 'last_seen', d.last_seen, 'requested_at', d.requested_at, 'decided_at', d.decided_at,
        'rx24', coalesce(t.rx, 0), 'tx24', coalesce(t.tx, 0), 'hits24', coalesce(t.hits, 0))
        order by (d.status = 'demande') desc, d.last_seen desc)
      from casino_net_devices d
      left join (select dev, sum(rx) rx, sum(tx) tx, sum(hits) hits from casino_net_traffic
                  where at > now() - interval '24 hours' group by dev) t on t.dev = d.id), '[]'),
    'alerts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'at', a.at, 'level', a.level, 'kind', a.kind, 'dev', a.dev, 'ip', a.ip,
        'name', (select name from casino_net_devices d where d.id = a.dev), 'detail', a.detail, 'seen', a.seen) order by a.at desc)
      from (select * from casino_net_alerts order by at desc limit 150) a), '[]'),
    'traffic', coalesce((select jsonb_agg(jsonb_build_object('at', b, 'rx', rx, 'tx', tx) order by b) from (
        select date_bin('15 minutes', at, timestamptz '2000-01-01') b, sum(rx) rx, sum(tx) tx
        from casino_net_traffic where at > now() - interval '24 hours' group by 1) x), '[]'));
end $$;

-- Détail d'un appareil : trafic sur 24 h par tranche de 15 min, et sites demandés sur 7 jours
create or replace function casino_admin_net_device(p text, p_id text)
 returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  return jsonb_build_object(
    'traffic', coalesce((select jsonb_agg(jsonb_build_object('at', b, 'rx', rx, 'tx', tx) order by b) from (
        select date_bin('15 minutes', at, timestamptz '2000-01-01') b, sum(rx) rx, sum(tx) tx
        from casino_net_traffic where dev = p_id and at > now() - interval '24 hours' group by 1) x), '[]'),
    'dns', coalesce((select jsonb_agg(jsonb_build_object('domain', domain, 'hits', hits) order by hits desc) from (
        select domain, sum(hits) hits from casino_net_dns where dev = p_id and day > current_date - 7
        group by domain order by 2 desc limit 40) x), '[]'));
end $$;

-- Accepter, refuser, bloquer, suspendre, rouvrir un visiteur
create or replace function casino_admin_net_decide(p text, p_id text, p_status text)
 returns void language plpgsql security definer set search_path to 'public' as $$
declare cur text; k text;
begin
  perform casino_net_need_owner(p);
  if p_status not in ('autorise','refuse','bloque','suspendu') then raise exception 'Décision inconnue'; end if;
  select status, kind into cur, k from casino_net_devices where id = p_id;
  if cur is null then raise exception 'Appareil introuvable'; end if;
  if k <> 'web' then raise exception 'Seuls les visiteurs du site peuvent être acceptés ou bloqués'; end if;
  if cur = 'proprio' then raise exception 'Un appareil du propriétaire ne peut pas être bloqué'; end if;
  update casino_net_devices set status = p_status, decided_at = now() where id = p_id;
  perform casino_net_notify();
end $$;

-- Bloquer une adresse IP (en plus de l'appareil) : plus aucune requête n'est acceptée depuis elle
create or replace function casino_admin_net_block_ip(p text, p_ip text)
 returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  if p_ip is null or p_ip !~ '^[0-9a-fA-F.:]{3,45}$' then raise exception 'Adresse IP invalide'; end if;
  insert into casino_net_devices(id, kind, ip, status, name, decided_at) values ('ip:' || p_ip, 'ip', p_ip, 'bloque', 'Adresse IP bloquée', now())
    on conflict (id) do update set status = 'bloque', decided_at = now();
  perform casino_net_notify();
end $$;

create or replace function casino_admin_net_rename(p text, p_id text, p_name text)
 returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  update casino_net_devices set name = left(nullif(trim(p_name), ''), 40) where id = p_id;
end $$;

-- Oublier : un visiteur oublié repasse par « Demander l'accès » ; une IP oubliée est débloquée
create or replace function casino_admin_net_forget(p text, p_id text)
 returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  if exists(select 1 from casino_net_devices where id = p_id and status = 'proprio')
     and (select count(*) from casino_net_devices where status = 'proprio') < 2 then
    raise exception 'C''est ton seul appareil propriétaire : impossible de l''oublier';
  end if;
  delete from casino_net_devices where id = p_id;
  delete from casino_net_traffic where dev = p_id;
  delete from casino_net_dns where dev = p_id;
  perform casino_net_notify();
end $$;

-- Après un kill switch : accepter de nouveau les demandes.
-- Les appareils suspendus restent fermés : on les rouvre un par un.
create or replace function casino_admin_net_unlock(p text)
 returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  update casino_net_state set lockdown = false, lockdown_mode = null where id = 1;
  insert into casino_net_alerts(level, kind, detail) values ('info', 'deverrouillage', 'Casino rouvert : nouvelles demandes d''accès de nouveau acceptées');
  perform casino_net_notify();
end $$;

create or replace function casino_admin_net_settings(p text, p_pending_hours int)
 returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  update casino_net_state set pending_hours = greatest(0, least(720, coalesce(p_pending_hours, 0))) where id = 1;
end $$;

create or replace function casino_admin_net_alerts_seen(p text)
 returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_net_need_owner(p);
  update casino_net_alerts set seen = true where not seen;
end $$;

-- Rôle du programme « gardien », qui écrit directement dans ces tables
do $$ begin
  if not exists(select 1 from pg_roles where rolname = 'gardien') then create role gardien login; end if;
end $$;
-- les tables ont la sécurité par ligne (aucune ligne visible sans politique) : le gardien la contourne,
-- et il n'a de droits que sur les tables casino_net_* ci-dessous
alter role gardien bypassrls;
grant select, insert, update, delete on casino_net_devices, casino_net_traffic, casino_net_dns, casino_net_alerts, casino_net_state to gardien;
grant usage on sequence casino_net_alerts_id_seq to gardien;
-- le gardien vérifie le code admin principal quand le propriétaire enregistre un appareil
grant execute on function casino_admin_who(text) to gardien;

do $$ begin if exists (select 1 from pg_roles where rolname = 'anon') then
  execute 'grant execute on function casino_admin_net(text), casino_admin_net_device(text,text), casino_admin_net_decide(text,text,text),
    casino_admin_net_block_ip(text,text), casino_admin_net_rename(text,text,text), casino_admin_net_forget(text,text),
    casino_admin_net_unlock(text), casino_admin_net_settings(text,int), casino_admin_net_alerts_seen(text) to anon';
  execute 'revoke execute on function casino_net_need_owner(text), casino_net_notify() from anon, public';
end if; end $$;
