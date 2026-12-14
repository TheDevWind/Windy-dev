-- ---------------------------------------------------------------- v5 / 5. Anti double compte
-- Chaque navigateur a un identifiant (tiré au hasard une fois, gardé dans le navigateur) ; sur le Pi, le gardien
-- ajoute en plus l'identifiant de l'appareil validé (en-tête X-Casino-Device, impossible à choisir soi-même).
-- On note quels comptes passent par quels appareils, puis :
--   1. on limite le nombre de comptes créés depuis un même appareil ;
--   2. un seul bonus du jour (roue ou bonus) par appareil et par jour ;
--   3. pas d'échange de jetons (marché, prêts) entre deux comptes « liés » (même appareil personnel).
-- Un appareil utilisé par beaucoup de comptes (ordinateur de la salle) est considéré comme partagé : il ne lie personne.
-- L'admin voit les liens, peut autoriser un lien (frères et sœurs…) et libérer un appareil.

create table if not exists casino_devices_seen (
  player_id uuid not null references casino_players(id) on delete cascade,
  kind text not null check (kind in ('pi', 'nav')),        -- pi : appareil validé par le gardien ; nav : identifiant du navigateur
  dev text not null,
  ip text,
  registered boolean not null default false,              -- le compte a été créé depuis cet appareil
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  primary key (player_id, kind, dev)
);
create index if not exists casino_devices_seen_dev on casino_devices_seen(kind, dev);
alter table casino_devices_seen enable row level security;

-- liens autorisés par l'admin (toujours rangés a < b)
create table if not exists casino_alt_ok (
  a uuid not null references casino_players(id) on delete cascade,
  b uuid not null references casino_players(id) on delete cascade,
  at timestamptz not null default now(),
  primary key (a, b), check (a < b)
);
alter table casino_alt_ok enable row level security;

-- appareils de la session en cours (renseignés par casino_seen)
alter table casino_sessions add column if not exists dev_nav text;
alter table casino_sessions add column if not exists dev_pi text;

-- qui a pris le bonus du jour depuis quel appareil
create table if not exists casino_daily_dev (
  day date not null, kind text not null, dev text not null, player_id uuid not null references casino_players(id) on delete cascade,
  primary key (day, kind, dev)
);
alter table casino_daily_dev enable row level security;

create or replace function casino_alt_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('enabled', true,
    'max_accounts', 1,          -- comptes qu'on peut créer depuis un même appareil (0 = pas de limite)
    'one_daily', true,          -- un seul bonus du jour par appareil
    'block_transfers', true,    -- marché et prêts interdits entre comptes liés
    'shared_after', 4           -- à partir de ce nombre de comptes, un appareil est « partagé » et ne lie plus personne
  ) || coalesce(casino_opt('doublons'), '{}') $$;

-- en-têtes de la requête (PostgREST) ; rien hors d'une requête HTTP
create or replace function casino_req_header(k text) returns text language plpgsql stable as $$
begin
  return nullif(btrim(current_setting('request.headers', true)::json->>k), '');
exception when others then return null;
end $$;
create or replace function casino_req_ip() returns text language sql stable as $$
  select left(coalesce(casino_req_header('cf-connecting-ip'), split_part(casino_req_header('x-forwarded-for'), ',', 1), casino_req_header('x-real-ip')), 64) $$;
create or replace function casino_req_pi() returns text language sql stable as $$
  select case when casino_req_header('x-casino-device') ~ '^[A-Za-z0-9_-]{4,64}$' then casino_req_header('x-casino-device') end $$;
create or replace function casino_dev_ok(d text) returns text language sql immutable as $$
  select case when d ~ '^[a-f0-9]{16,64}$' then d end $$;

-- note l'appareil d'un compte (et de sa session)
create or replace function casino_seen_note(p_player uuid, p_token text, p_nav text, p_reg boolean default false) returns void language plpgsql security definer set search_path to 'public' as $$
declare nav text := casino_dev_ok(p_nav); pi text := casino_req_pi(); ip text := casino_req_ip(); k text; d text;
begin
  foreach k in array array['nav', 'pi'] loop
    d := case k when 'nav' then nav else pi end;
    continue when d is null;
    insert into casino_devices_seen(player_id, kind, dev, ip, registered) values (p_player, k, d, ip, p_reg)
      on conflict (player_id, kind, dev) do update set last_seen = now(), ip = coalesce(excluded.ip, casino_devices_seen.ip),
        registered = casino_devices_seen.registered or excluded.registered;
  end loop;
  if p_token is not null then update casino_sessions set dev_nav = coalesce(nav, dev_nav), dev_pi = coalesce(pi, dev_pi) where token = p_token; end if;
end $$;

-- appelée par le site au démarrage et après chaque connexion
create or replace function casino_seen(p_token text, p_dev text) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token);
begin
  perform casino_seen_note(pl.id, p_token, p_dev);
end $$;

-- deux comptes sont liés s'ils sont passés par un même appareil personnel (pas partagé), sauf lien autorisé par l'admin
create or replace function casino_alt_linked(a uuid, b uuid) returns boolean language sql stable security definer set search_path to 'public' as $$
  select a <> b
     and not exists (select 1 from casino_alt_ok o where o.a = least(a, b) and o.b = greatest(a, b))
     and exists (select 1 from casino_devices_seen x join casino_devices_seen y on y.kind = x.kind and y.dev = x.dev
                  where x.player_id = a and y.player_id = b
                    and (select count(distinct z.player_id) from casino_devices_seen z where z.kind = x.kind and z.dev = x.dev) < (casino_alt_conf()->>'shared_after')::int) $$;

create or replace function casino_alt_guard(a uuid, b uuid) returns void language plpgsql stable security definer set search_path to 'public' as $$
begin
  if (casino_alt_conf()->>'enabled')::boolean and (casino_alt_conf()->>'block_transfers')::boolean and casino_alt_linked(a, b) then
    raise exception 'Échange refusé : ces deux comptes sont utilisés sur le même appareil. Si ce n''est pas un double compte, demande à l''admin d''autoriser le lien.';
  end if;
end $$;

-- bonus du jour : un seul par appareil et par jour (appareils de la session)
create or replace function casino_daily_guard(p_player uuid, p_token text) returns void language plpgsql security definer set search_path to 'public' as $$
declare s casino_sessions; k text; d text; other uuid;
begin
  if not ((casino_alt_conf()->>'enabled')::boolean and (casino_alt_conf()->>'one_daily')::boolean) then return; end if;
  select * into s from casino_sessions where token = p_token;
  foreach k in array array['nav', 'pi'] loop
    d := case k when 'nav' then s.dev_nav else coalesce(casino_req_pi(), s.dev_pi) end;
    continue when d is null;
    select player_id into other from casino_daily_dev where day = casino_today() and kind = k and dev = d;
    if other is not null and other <> p_player and not exists (select 1 from casino_alt_ok o where o.a = least(other, p_player) and o.b = greatest(other, p_player)) then
      raise exception 'Le bonus du jour a déjà été pris sur cet appareil avec un autre compte. Reviens demain, ou prends-le depuis ton propre appareil.';
    end if;
  end loop;
  foreach k in array array['nav', 'pi'] loop
    d := case k when 'nav' then s.dev_nav else coalesce(casino_req_pi(), s.dev_pi) end;
    continue when d is null;
    insert into casino_daily_dev(day, kind, dev, player_id) values (casino_today(), k, d, p_player) on conflict do nothing;
  end loop;
  delete from casino_daily_dev where day < casino_today() - 7;
end $$;

/* ------------------------------------------------------------------ fonctions existantes, avec la vérification en plus */
-- session d'un joueur : même code qu'avant, et on retient le jeton le temps de la requête (pour le bonus du jour)
create or replace function casino_player(p_token text) returns casino_players language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players;
begin
  select p.* into pl from casino_sessions s join casino_players p on p.id = s.player_id
   where s.token = p_token for update of p;
  if pl.id is null then raise exception 'Session expirée, reconnecte-toi'; end if;
  if pl.banned then raise exception 'Compte suspendu'; end if;
  perform set_config('casino.token', p_token, true);
  return pl;
end $$;

-- inscription : même code qu'avant, plus l'identifiant du navigateur et la limite par appareil
drop function if exists casino_register(text, text, text);
create or replace function casino_register(p_class text, p_pseudo text, p_pass text, p_dev text default null) returns text
language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare st casino_settings; pid uuid; t text; c jsonb := casino_alt_conf(); nav text := casino_dev_ok(p_dev); pi text := casino_req_pi(); n int;
begin
  select * into st from casino_settings;
  if st.class_hash <> crypt(coalesce(upper(trim(p_class)),''), st.class_hash) then raise exception 'Code de classe incorrect'; end if;
  p_pseudo := trim(p_pseudo);
  if p_pseudo is null or p_pseudo !~ '^[A-Za-zÀ-ÿ0-9_ .-]{2,20}$' then
    raise exception 'Pseudo : 2 à 20 caractères (lettres, chiffres, espace, _ . -)'; end if;
  if length(coalesce(p_pass,'')) < 4 then raise exception 'Mot de passe : 4 caractères minimum'; end if;
  if exists(select 1 from casino_players where lower(pseudo) = lower(p_pseudo)) then raise exception 'Ce pseudo est déjà pris'; end if;
  if (c->>'enabled')::boolean and (c->>'max_accounts')::int > 0 then
    select count(distinct player_id) into n from casino_devices_seen
     where registered and ((kind = 'nav' and dev = nav) or (kind = 'pi' and dev = pi));
    if n >= (c->>'max_accounts')::int then
      raise exception 'Un compte a déjà été créé sur cet appareil. Connecte-toi avec ce compte, ou demande à l''admin s''il te faut un autre compte.';
    end if;
  end if;
  insert into casino_players(pseudo, pass_hash) values (p_pseudo, crypt(p_pass, gen_salt('bf'))) returning id into pid;
  perform casino_add(pid, st.start_coins, 'bienvenue', 'Jetons de bienvenue');
  insert into casino_sessions(player_id) values (pid) returning token into t;
  perform casino_seen_note(pid, t, p_dev, true);
  return t;
end $$;

-- connexion : inchangée, on note seulement l'appareil (le site rappelle casino_seen avec l'identifiant du navigateur)
create or replace function casino_login(p_pseudo text, p_pass text) returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare pl casino_players; t text;
begin
  select * into pl from casino_players where lower(pseudo) = lower(trim(p_pseudo));
  if pl.id is null then return jsonb_build_object('error','Pseudo ou mot de passe incorrect'); end if;
  if pl.locked_until > now() then return jsonb_build_object('error','Trop d''essais ratés, réessaie dans 10 minutes'); end if;
  if pl.pass_hash <> crypt(coalesce(p_pass,''), pl.pass_hash) then
    update casino_players set
      locked_until = case when fails >= 4 then now() + interval '10 minutes' else locked_until end,
      fails = case when fails >= 4 then 0 else fails + 1 end
     where id = pl.id;
    return jsonb_build_object('error','Pseudo ou mot de passe incorrect');
  end if;
  if pl.banned then return jsonb_build_object('error','Compte suspendu'); end if;
  update casino_players set fails = 0, locked_until = null where id = pl.id;
  insert into casino_sessions(player_id) values (pl.id) returning token into t;
  perform casino_seen_note(pl.id, t, null);
  return jsonb_build_object('token', t);
end $$;

-- marché : même code, plus la vérification acheteur / vendeur
create or replace function casino_market_buy(p_token text, p_listing bigint) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players; m casino_market; cname text; net int; c int; isnew boolean;
begin
  pl := casino_player(p_token);
  select * into m from casino_market where id = p_listing for update;
  if m.id is null then raise exception 'Cette carte vient d''être vendue ou retirée'; end if;
  if m.seller_id = pl.id then raise exception 'Tu ne peux pas acheter ta propre carte'; end if;
  perform casino_alt_guard(pl.id, m.seller_id);
  if pl.coins < m.price then raise exception 'Pas assez de jetons'; end if;
  select name into cname from casino_cards where id = m.card_id;
  net := m.price - ceil(m.price * 0.05)::int;
  isnew := not exists(select 1 from casino_inventory where player_id = pl.id and card_id = m.card_id);
  c := casino_add(pl.id, -m.price, 'marche', 'Achat au marché : ' || cname);
  if net > 0 then perform casino_add(m.seller_id, net, 'marche', 'Vente au marché : ' || cname || ' à ' || pl.pseudo); end if;
  insert into casino_inventory(player_id, card_id, source) values (pl.id, m.card_id, 'Marché');
  delete from casino_market where id = m.id;
  return jsonb_build_object('card_id', m.card_id, 'coins', c, 'new', isnew);
end $$;

-- prêts entre joueurs : vérification à la proposition et à l'acceptation (déclencheur, sans toucher au code des prêts)
create or replace function casino_loans_alt_check() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.lender is not null and new.borrower is not null
     and (tg_op = 'INSERT' or (new.status = 'actif' and old.status is distinct from 'actif')) then
    perform casino_alt_guard(new.lender, new.borrower);
  end if;
  return new;
end $$;
do $$ begin
  if to_regclass('casino_loans') is not null then
    execute 'drop trigger if exists casino_loans_alt on casino_loans';
    execute 'create trigger casino_loans_alt before insert or update on casino_loans for each row execute function casino_loans_alt_check()';
  end if;
end $$;

-- bonus du jour (roue et bonus simple) : déclencheur sur la date du dernier bonus, sans réécrire ces fonctions
create or replace function casino_daily_alt_check() returns trigger language plpgsql security definer set search_path to 'public' as $$
declare tok text;
begin
  if new.last_daily is distinct from old.last_daily and new.last_daily = casino_today() then
    tok := nullif(current_setting('casino.token', true), '');   -- mis par casino_player() pendant cette requête
    perform casino_daily_guard(new.id, tok);
  end if;
  return new;
end $$;
drop trigger if exists casino_players_daily_alt on casino_players;
create trigger casino_players_daily_alt before update of last_daily on casino_players for each row execute function casino_daily_alt_check();

/* ------------------------------------------------------------------ admin */
create or replace function casino_admin_alts(p text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare names jsonb := '{}'; shared int := (casino_alt_conf()->>'shared_after')::int;
begin
  perform casino_need_admin(p);
  if to_regclass('casino_net_devices') is not null then
    execute 'select coalesce(jsonb_object_agg(id, coalesce(name, vendor, id)), ''{}'') from casino_net_devices where kind = ''web''' into names;
  end if;
  return jsonb_build_object('conf', casino_alt_conf(),
    'devices', coalesce((select jsonb_agg(d order by (d->>'shared')::boolean, d->>'last' desc) from (
      select jsonb_build_object('kind', s.kind, 'dev', s.dev, 'name', case when s.kind = 'pi' then names->>s.dev end,
               'shared', count(distinct s.player_id) >= shared, 'last', max(s.last_seen),
               'players', jsonb_agg(jsonb_build_object('id', pl.id, 'pseudo', pl.pseudo, 'coins', pl.coins, 'banned', pl.banned,
                            'registered', s.registered, 'last', s.last_seen, 'ip', s.ip) order by s.first_seen)) d
        from casino_devices_seen s join casino_players pl on pl.id = s.player_id
       group by s.kind, s.dev having count(distinct s.player_id) >= 2) x), '[]'),
    'allowed', coalesce((select jsonb_agg(jsonb_build_object('a', o.a, 'b', o.b, 'pa', pa.pseudo, 'pb', pb.pseudo, 'at', o.at) order by o.at desc)
       from casino_alt_ok o join casino_players pa on pa.id = o.a join casino_players pb on pb.id = o.b), '[]'));
end $$;

create or replace function casino_admin_alt_allow(p text, p_a uuid, p_b uuid, p_ok boolean) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if p_a = p_b then raise exception 'Choisis deux comptes différents'; end if;
  if p_ok then insert into casino_alt_ok(a, b) values (least(p_a, p_b), greatest(p_a, p_b)) on conflict do nothing;
  else delete from casino_alt_ok where a = least(p_a, p_b) and b = greatest(p_a, p_b); end if;
end $$;

-- « libérer » un appareil : les comptes déjà créés dessus ne comptent plus dans la limite d'inscription
create or replace function casino_admin_alt_free(p text, p_kind text, p_dev text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  update casino_devices_seen set registered = false where kind = p_kind and dev = p_dev;
end $$;

-- droits
revoke all on function casino_player(text), casino_alt_conf(), casino_req_header(text), casino_req_ip(), casino_req_pi(), casino_dev_ok(text),
  casino_seen_note(uuid, text, text, boolean), casino_alt_linked(uuid, uuid), casino_alt_guard(uuid, uuid), casino_daily_guard(uuid, text),
  casino_loans_alt_check(), casino_daily_alt_check() from public, anon, authenticated;
revoke all on function casino_seen(text, text), casino_register(text, text, text, text), casino_login(text, text), casino_market_buy(text, bigint),
  casino_admin_alts(text), casino_admin_alt_allow(text, uuid, uuid, boolean), casino_admin_alt_free(text, text, text) from public;
grant execute on function casino_seen(text, text), casino_register(text, text, text, text), casino_login(text, text), casino_market_buy(text, bigint),
  casino_admin_alts(text), casino_admin_alt_allow(text, uuid, uuid, boolean), casino_admin_alt_free(text, text, text) to anon, authenticated;
