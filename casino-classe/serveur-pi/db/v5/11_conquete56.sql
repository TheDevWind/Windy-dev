-- Conquête 5.6
--  · ouverture annoncée : l'admin fixe une date d'ouverture ; d'ici là, chacun place son QG où il veut (et peut le déplacer),
--    puis tout le monde démarre en même temps (production et protection partent de l'ouverture)
--  · placement libre du QG, même après l'ouverture
--  · alliances de 3 joueurs au maximum (réglable dans l'admin)
-- Rejouable sans risque.

alter table casino_cq_world add column if not exists opens_at timestamptz;
alter table casino_cq_world add column if not exists opened boolean not null default true;

-- exploration : cases déjà vues par chaque joueur (elles restent découvertes, comme dans Polytopia)
create table if not exists casino_cq_explored (
  player_id uuid not null references casino_players(id) on delete cascade,
  q int not null, r int not null,
  ver bigint not null default 0,                  -- version de la découverte : renvoyée une fois au joueur
  primary key (player_id, q, r)
);
create index if not exists casino_cq_explored_ver on casino_cq_explored(player_id, ver);
alter table casino_cq_explored enable row level security;

-- une seule fois : les alliances passent à 3 membres au maximum (l'admin peut changer ensuite)
update casino_settings
   set options = coalesce(options, '{}') || jsonb_build_object('conquete', coalesce(options->'conquete', '{}') || '{"alliance_max": 3, "v56": true}')
 where id = 1 and not coalesce((options->'conquete'->>'v56')::boolean, false);

-- production : rien avant l'ouverture (collected_at peut être dans le futur pendant la phase de placement)
create or replace function casino_cq_collect(p_player uuid) returns casino_cq_players language plpgsql security definer set search_path to 'public' as $$
declare me casino_cq_players; rt jsonb := casino_cq_rates(p_player); cap int := casino_cq_cap(p_player); hrs double precision; k text; v numeric;
begin
  select * into me from casino_cq_players where player_id = p_player for update;
  if me.player_id is null then return null; end if;
  if me.collected_at >= now() then return me; end if;
  hrs := least(48, extract(epoch from now() - me.collected_at) / 3600);
  foreach k in array array['or', 'acier', 'petrole'] loop
    v := coalesce((me.res->>k)::numeric, 0);
    if v < cap then v := least(cap, v + coalesce((rt->>k)::numeric, 0) * hrs); end if;
    me.res := jsonb_set(me.res, array[k], to_jsonb(round(v, 2)));
  end loop;
  update casino_cq_players set res = me.res, collected_at = now() where player_id = p_player;
  me.collected_at := now();
  return me;
end $$;

-- avant l'ouverture : seuls la carte, le placement du QG et le chat sont permis (les alliances aussi, mais fonder coûte de l'or)
create or replace function casino_cq_need(p_token text, p_act boolean default true) returns casino_players language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); w casino_cq_world; ctx text;
begin
  if not (casino_cq_conf()->>'enabled')::boolean then raise exception 'La conquête est fermée pour le moment'; end if;
  select * into w from casino_cq_world where id = 1;
  if w.id is null then raise exception 'Le monde n''est pas encore créé : un admin doit lancer une saison'; end if;
  if not w.opened and w.opens_at <= now() then                 -- l'heure est venue : la partie démarre pour tout le monde
    update casino_cq_world set opened = true, started_at = w.opens_at, wonder_at = w.opens_at where id = 1 and not opened;
    if found then insert into casino_cq_events(kind, players, text) values ('info', '{}', 'La saison commence : bonne conquête à tous !'); end if;
    w.opened := true;
  end if;
  perform casino_cq_tick();
  select * into w from casino_cq_world where id = 1;
  if p_act and w.finished then raise exception 'La saison est terminée : attends que l''admin lance la suivante'; end if;
  if p_act and not w.opened then
    get diagnostics ctx = pg_context;
    if ctx !~ 'casino_cq_(alliance|join)\(' then
      raise exception 'La partie commence le % : en attendant, tu peux seulement placer ton QG et discuter',
        to_char(w.opens_at at time zone 'Europe/Paris', 'DD/MM à HH24"h"MI'); end if;
  end if;
  return pl;
end $$;

-- pourquoi un QG ne peut pas aller sur cette case (null = c'est bon)
create or replace function casino_cq_spot(p_q int, p_r int, p_me uuid) returns text language plpgsql stable security definer set search_path to 'public' as $$
declare t casino_cq_tiles;
begin
  select * into t from casino_cq_tiles where q = p_q and r = p_r;
  if t.q is null then return 'Cette case n''existe pas'; end if;
  if t.terrain not in ('plaine', 'foret', 'sable') then return 'Un QG se pose sur une plaine, une forêt ou une plage'; end if;
  if (t.owner is not null and t.owner is distinct from p_me) or t.building is not null or (t.units <> '{}' and t.owner is null) or t.treasure is not null then
    return 'Cette case est déjà occupée'; end if;
  if exists (select 1 from casino_cq_tiles y where y.owner is not null and y.owner is distinct from p_me
               and y.q between p_q - 4 and p_q + 4 and y.r between p_r - 4 and p_r + 4 and casino_cq_dist(p_q, p_r, y.q, y.r) <= 4) then
    return 'Trop près d''un autre joueur : il faut au moins 5 cases d''écart'; end if;
  if exists (select 1 from casino_cq_tiles y where y.building = 'camp' and y.q between p_q - 2 and p_q + 2 and y.r between p_r - 2 and p_r + 2
               and casino_cq_dist(p_q, p_r, y.q, y.r) <= 2) then
    return 'Trop près d''un camp de pillards'; end if;
  if (select count(*) from casino_cq_tiles z where z.q between p_q - 1 and p_q + 1 and z.r between p_r - 1 and p_r + 1
        and casino_cq_dist(p_q, p_r, z.q, z.r) = 1 and z.terrain not in ('eau', 'sommet')) < 4 then
    return 'Pas assez de terre autour : choisis une case avec au moins 4 voisines praticables'; end if;
  return null;
end $$;

-- rejoindre la carte : à l'endroit choisi (p_q, p_r) ou tiré au hasard ; avant l'ouverture, on peut déplacer son QG
drop function if exists casino_cq_join(text);
create or replace function casino_cq_join(p_token text, p_q int default null, p_r int default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); w casino_cq_world; me casino_cq_players; t casino_cq_tiles; col text; q0 int; q1 int; r0 int; r1 int; why text; st timestamptz;
begin
  select * into w from casino_cq_world where id = 1 for update;
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is not null then
    if p_q is null then raise exception 'Tu es déjà sur la carte'; end if;
    if w.opened then raise exception 'La partie a commencé : ton QG ne peut plus bouger'; end if;
    if me.hq_q = p_q and me.hq_r = p_r then return jsonb_build_object('q', p_q, 'r', p_r); end if;
  end if;
  if p_q is not null then
    why := casino_cq_spot(p_q, p_r, pl.id);
    if why is not null then raise exception '%', why; end if;
    select * into t from casino_cq_tiles where q = p_q and r = p_r;
  else
    select coalesce(min(hq_q) - 16, -20), coalesce(max(hq_q) + 16, 20), coalesce(min(hq_r) - 16, -20), coalesce(max(hq_r) + 16, 20)
      into q0, q1, r0, r1 from casino_cq_players;
    select x.* into t from casino_cq_tiles x
     where x.terrain in ('plaine', 'foret', 'sable') and x.owner is null and x.units = '{}' and x.building is null
       and x.q between q0 and q1 and x.r between r0 and r1
       and (exists (select 1 from casino_cq_players h where x.q between h.hq_q - 16 and h.hq_q + 16 and x.r between h.hq_r - 16 and h.hq_r + 16
                      and casino_cq_dist(x.q, x.r, h.hq_q, h.hq_r) between 6 and 16)
            or not exists (select 1 from casino_cq_players))
       and casino_cq_spot(x.q, x.r, pl.id) is null
     order by random() limit 1;
    if t.q is null then
      select x.* into t from (select * from casino_cq_tiles where terrain in ('plaine', 'foret', 'sable') and owner is null and units = '{}' and building is null
                                order by random() limit 600) x
       where casino_cq_spot(x.q, x.r, pl.id) is null limit 1;
    end if;
    if t.q is null then raise exception 'Plus de place sur la carte : demande à un admin d''agrandir le monde'; end if;
  end if;
  st := greatest(now(), case when w.opened then now() else w.opens_at end);
  if me.player_id is not null then                                  -- déménagement avant l'ouverture
    update casino_cq_tiles set owner = null, building = null, level = 0, units = '{}', road = false where owner = pl.id;
    update casino_cq_players set hq_q = t.q, hq_r = t.r, gen_q = t.q, gen_r = t.r where player_id = pl.id;
  else
    select c into col from unnest(casino_cq_palette()) c where c not in (select color from casino_cq_players) order by random() limit 1;
    insert into casino_cq_players(player_id, color, shield_until, hq_q, hq_r, collected_at)
      values (pl.id, coalesce(col, (casino_cq_palette())[1 + floor(random() * 20)::int]),
              st + make_interval(hours => (casino_cq_conf()->>'shield_hours')::int), t.q, t.r, st);
    insert into casino_cq_events(kind, q, r, players, text) values ('info', t.q, t.r, array[pl.id],
      pl.pseudo || case when w.opened then ' débarque sur la carte.' else ' a choisi son point de départ.' end);
  end if;
  update casino_cq_tiles set owner = pl.id, building = 'qg', level = 1, units = '{"s":12}' where q = t.q and r = t.r;
  update casino_cq_tiles set owner = pl.id where q between t.q - 1 and t.q + 1 and r between t.r - 1 and t.r + 1 and casino_cq_dist(q, r, t.q, t.r) = 1
     and terrain not in ('eau', 'sommet') and owner is null and units = '{}' and building is null;
  perform nextval('casino_cq_ver');
  return jsonb_build_object('q', t.q, 'r', t.r);
end $$;

-- nouvelle saison : date d'ouverture facultative (placement libre jusque-là)
drop function if exists casino_admin_cq_new(text, int, timestamptz, boolean);
create or replace function casino_admin_cq_new(p text, p_radius int, p_ends_at timestamptz default null, p_test boolean default false, p_opens_at timestamptz default null)
returns void language plpgsql security definer set search_path to 'public' as $$
declare st timestamptz := greatest(now(), coalesce(p_opens_at, now())); s int;
begin
  perform casino_need_admin(p);
  if p_radius < 8 or p_radius > 150 then raise exception 'Taille du monde : entre 8 et 150'; end if;
  if p_opens_at is not null and p_opens_at <= now() then raise exception 'La date d''ouverture doit être dans le futur'; end if;
  if p_ends_at is not null and p_ends_at <= st then raise exception 'La date de fin doit être après l''ouverture'; end if;
  perform casino_cq_tick();
  if exists (select 1 from casino_cq_world where not finished) and exists (select 1 from casino_cq_players) then perform casino_cq_finish(); end if;
  delete from casino_cq_explored;
  perform casino_cq_generate(p_radius, floor(random() * 100000)::int,
                             case when p_test then p_ends_at else coalesce(p_ends_at, st + make_interval(days => coalesce((casino_cq_conf()->>'season_days')::int, 14))) end);
  s := coalesce((select max(season) from casino_cq_seasons), 0) + 1;
  update casino_cq_world set test = coalesce(p_test, false), season = s, opens_at = p_opens_at, opened = p_opens_at is null,
         started_at = st, wonder_at = st where id = 1;
  if p_opens_at is not null then
    insert into casino_cq_events(kind, players, text) values ('info', '{}',
      format('%s : ouverture le %s. Choisis dès maintenant où placer ton QG.', case when p_test then 'Saison de test' else 'Saison ' || s end,
             to_char(p_opens_at at time zone 'Europe/Paris', 'DD/MM à HH24"h"MI')));
  end if;
end $$;

-- saison en cours : + changer la date d'ouverture ('opens', dans p_ends_at) ou ouvrir tout de suite ('open_now')
create or replace function casino_admin_cq_season(p text, p_action text, p_ends_at timestamptz default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world;
begin
  perform casino_need_admin(p);
  select * into w from casino_cq_world where id = 1;
  if w.id is null then raise exception 'Aucun monde'; end if;
  if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date doit être dans le futur'; end if;
  if p_action in ('opens', 'open_now') then
    if w.opened or w.finished then raise exception 'La saison a déjà commencé'; end if;
    if p_action = 'opens' and p_ends_at is null then raise exception 'Choisis une date d''ouverture'; end if;
    if p_action = 'opens' and w.ends_at is not null and p_ends_at >= w.ends_at then raise exception 'L''ouverture doit être avant la fin de la saison'; end if;
    update casino_cq_world set opens_at = case when p_action = 'opens' then p_ends_at else now() end where id = 1;
    update casino_cq_players set collected_at = case when p_action = 'opens' then p_ends_at else now() end,
           shield_until = case when p_action = 'opens' then p_ends_at else now() end + make_interval(hours => (casino_cq_conf()->>'shield_hours')::int);
    if p_action = 'open_now' then
      update casino_cq_world set opened = true, started_at = now(), wonder_at = now() where id = 1;
      insert into casino_cq_events(kind, players, text) values ('info', '{}', 'La saison commence : bonne conquête à tous !');
    else
      insert into casino_cq_events(kind, players, text) values ('info', '{}', 'Nouvelle date d''ouverture : le ' || to_char(p_ends_at at time zone 'Europe/Paris', 'DD/MM à HH24"h"MI') || '.');
    end if;
    perform nextval('casino_cq_ver');
    return jsonb_build_object('opens_at', case when p_action = 'opens' then p_ends_at else now() end);
  elsif p_action = 'reopen' then
    if not w.finished then raise exception 'La saison n''est pas terminée'; end if;
    delete from casino_cq_seasons where season = w.season and w.test;
    update casino_cq_world set finished = false, ends_at = p_ends_at, wonder_at = now() where id = 1;
    insert into casino_cq_events(kind, players, text) values ('info', '{}', 'La saison reprend !');
    return jsonb_build_object('reopened', true);
  elsif p_action in ('test', 'real') then
    update casino_cq_world set test = (p_action = 'test') where id = 1;
    return jsonb_build_object('test', p_action = 'test');
  end if;
  if w.finished then raise exception 'La saison est déjà terminée'; end if;
  if p_action = 'end' then
    perform casino_cq_tick();
    return casino_cq_finish();
  elsif p_action = 'date' then
    update casino_cq_world set ends_at = p_ends_at where id = 1;
    return jsonb_build_object('ends_at', p_ends_at);
  end if;
  raise exception 'Action inconnue';
end $$;

revoke all on function casino_cq_spot(int, int, uuid) from public, anon, authenticated;
revoke all on function casino_cq_join(text, int, int), casino_admin_cq_new(text, int, timestamptz, boolean, timestamptz) from public;
grant execute on function casino_cq_join(text, int, int), casino_admin_cq_new(text, int, timestamptz, boolean, timestamptz) to anon, authenticated;
