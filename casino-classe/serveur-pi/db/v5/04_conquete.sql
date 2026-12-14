-- ---------------------------------------------------------------- v5 / 4. Conquête (monde partagé en 3D)
-- Une grande carte en cases hexagonales pour toute la classe. Chacun a un quartier général, construit des usines
-- qui produisent même hors connexion (or, acier, pétrole), entraîne des soldats, des chars et des avions,
-- et attaque ses voisins en direct : les troupes se déplacent sur la carte et le serveur règle les combats à l'arrivée.
-- Le comptoir de change transforme les ressources en jetons du casino (plafond par jour), ou l'inverse.
-- Tout est calculé ici : le site ne fait qu'afficher.

-- coordonnées axiales (q, r) ; distance hexagonale
create or replace function casino_cq_dist(q1 int, r1 int, q2 int, r2 int) returns int language sql immutable as $$
  select (abs(q1 - q2) + abs(r1 - r2) + abs(q1 + r1 - q2 - r2)) / 2 $$;

create table if not exists casino_cq_world (
  id int primary key default 1 check (id = 1),
  seed int not null,
  radius int not null,
  season int not null default 1,
  started_at timestamptz not null default now()
);

create sequence if not exists casino_cq_ver;

create table if not exists casino_cq_tiles (
  q int not null, r int not null,
  terrain text not null check (terrain in ('eau', 'sable', 'plaine', 'foret', 'montagne')),
  h real not null default 0,                                  -- altitude, pour le relief en 3D
  deposit text check (deposit in ('or', 'fer', 'petrole')),
  owner uuid references casino_players(id) on delete set null,
  building text, level int not null default 0,
  units jsonb not null default '{}',                          -- {s: soldats, c: chars, a: avions}
  ver bigint not null default nextval('casino_cq_ver'),
  primary key (q, r)
);
create index if not exists casino_cq_tiles_ver on casino_cq_tiles(ver);
create index if not exists casino_cq_tiles_owner on casino_cq_tiles(owner);
alter table casino_cq_tiles enable row level security;

create or replace function casino_cq_bump() returns trigger language plpgsql as $$
begin new.ver := nextval('casino_cq_ver'); return new; end $$;
drop trigger if exists casino_cq_tiles_bump on casino_cq_tiles;
create trigger casino_cq_tiles_bump before update on casino_cq_tiles for each row execute function casino_cq_bump();

create table if not exists casino_cq_players (
  player_id uuid primary key references casino_players(id) on delete cascade,
  color text not null,
  res jsonb not null default '{"or":300,"acier":100,"petrole":50}',
  collected_at timestamptz not null default now(),
  shield_until timestamptz,
  hq_q int, hq_r int,
  exch_day date, exch_jetons int not null default 0,
  joined_at timestamptz not null default now()
);
alter table casino_cq_players enable row level security;

create table if not exists casino_cq_moves (
  id bigserial primary key,
  player_id uuid references casino_players(id) on delete cascade,
  kind text not null default 'aller' check (kind in ('aller', 'retour')),
  fq int not null, fr int not null, tq int not null, tr int not null,
  units jsonb not null,
  depart timestamptz not null default now(),
  arrive timestamptz not null,
  done boolean not null default false
);
create index if not exists casino_cq_moves_open on casino_cq_moves(arrive) where not done;
alter table casino_cq_moves enable row level security;

create table if not exists casino_cq_train (
  id bigserial primary key,
  player_id uuid not null references casino_players(id) on delete cascade,
  q int not null, r int not null, unit text not null, n int not null,
  ready_at timestamptz not null, done boolean not null default false
);
create index if not exists casino_cq_train_open on casino_cq_train(ready_at) where not done;
alter table casino_cq_train enable row level security;

create table if not exists casino_cq_events (
  id bigserial primary key,
  at timestamptz not null default now(),
  kind text not null,                 -- bataille, raid, capture, pillage, defense, info
  q int, r int,
  players uuid[] not null default '{}',
  text text not null
);
create index if not exists casino_cq_events_at on casino_cq_events(at);
alter table casino_cq_events enable row level security;

-- 5.1 : alliances, bateaux, bâtiments rares, saisons classées
alter table casino_cq_world add column if not exists ends_at timestamptz;
alter table casino_cq_world add column if not exists finished boolean not null default false;

create table if not exists casino_cq_alliances (
  id bigserial primary key,
  name text not null,
  tag text not null,
  color text not null,
  leader uuid references casino_players(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists casino_cq_alliances_name on casino_cq_alliances(lower(name));
create unique index if not exists casino_cq_alliances_tag on casino_cq_alliances(upper(tag));
alter table casino_cq_alliances enable row level security;

alter table casino_cq_players add column if not exists alliance_id bigint references casino_cq_alliances(id) on delete set null;
alter table casino_cq_players add column if not exists wins int not null default 0;
alter table casino_cq_players add column if not exists missile_at timestamptz;

create table if not exists casino_cq_invites (
  alliance_id bigint not null references casino_cq_alliances(id) on delete cascade,
  player_id uuid not null references casino_players(id) on delete cascade,
  by_id uuid references casino_players(id) on delete set null,
  at timestamptz not null default now(),
  primary key (alliance_id, player_id)
);
alter table casino_cq_invites enable row level security;

alter table casino_cq_moves add column if not exists grp bigint;     -- attaque à plusieurs : id du mouvement qui mène l'attaque
alter table casino_cq_events add column if not exists fq int;
alter table casino_cq_events add column if not exists fr int;

create table if not exists casino_cq_seasons (
  season int primary key,
  ended_at timestamptz not null default now(),
  results jsonb not null default '[]'
);
alter table casino_cq_seasons enable row level security;

/* ------------------------------------------------------------------ règles du jeu */
-- Tout est réglable par l'admin (options.conquete) ; ces valeurs sont celles par défaut.
create or replace function casino_cq_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select c || jsonb_build_object('speed', least(20, greatest(0.25, coalesce((c->>'speed')::numeric, 1))),
                                 'shield_hours', least(168, greatest(0, coalesce((c->>'shield_hours')::int, 12))),
                                 'storage', greatest(500, coalesce((c->>'storage')::int, 3000)))
  from (select jsonb_build_object(
    'enabled', true,
    'speed', 1,                         -- 2 = tout va deux fois plus vite (déplacements, entraînement)
    'shield_hours', 12,                 -- protection des nouveaux joueurs
    'units', '{
      "s": {"name": "Soldats", "atk": 1,  "def": 1.3, "cost": {"or": 15},                  "train": 3,  "speed": 30, "range": 3, "from": "caserne"},
      "c": {"name": "Chars",   "atk": 6,  "def": 5,   "cost": {"acier": 25, "petrole": 10}, "train": 8,  "speed": 18, "range": 4, "from": "usine"},
      "a": {"name": "Avions",  "atk": 5,  "def": 0,   "cost": {"acier": 20, "petrole": 30}, "train": 12, "speed": 6,  "range": 7, "from": "aerodrome"},
      "b": {"name": "Bateaux", "atk": 0,  "def": 0.5, "cost": {"or": 60, "acier": 40},      "train": 10, "speed": 14, "range": 8, "from": "port", "cap": 20}
    }'::jsonb,
    'load', '{"s": 1, "c": 4}'::jsonb,  -- place prise dans un bateau
    'jetons', '{"port": 300, "laboratoire": 2000, "forteresse": 3000, "missiles": 5000}'::jsonb,
    'alliance_max', 5,
    'alliance_cost', 500,               -- en or
    'rewards', '[5000, 3000, 2000, 1000, 500]'::jsonb,
    'participation', 100,
    'score', '{"tile": 10, "level": 25, "win": 20}'::jsonb,
    'buildings', '{
      "qg":         {"name": "Quartier général", "cost": {}, "prod": {"or": [80, 80, 80]}, "def": 20},
      "mine":       {"name": "Mine d''or",       "cost": {"or": 100},                         "prod": {"or": [150, 280, 420]}},
      "acierie":    {"name": "Aciérie",          "cost": {"or": 200},                         "prod": {"acier": [80, 150, 230]}, "needs": "fer"},
      "raffinerie": {"name": "Raffinerie",       "cost": {"or": 200, "acier": 50},            "prod": {"petrole": [70, 130, 200]}, "needs": "petrole"},
      "caserne":    {"name": "Caserne",          "cost": {"or": 150}},
      "usine":      {"name": "Usine de chars",   "cost": {"or": 300, "acier": 100}},
      "aerodrome":  {"name": "Aérodrome",        "cost": {"or": 400, "acier": 200, "petrole": 100}},
      "tour":       {"name": "Tour de défense",  "cost": {"or": 120, "acier": 40}},
      "dca":        {"name": "Défense anti-aérienne", "cost": {"or": 150, "acier": 60}},
      "entrepot":   {"name": "Entrepôt",         "cost": {"or": 200}},
      "comptoir":   {"name": "Comptoir de change", "cost": {"or": 500, "acier": 100}},
      "port":       {"name": "Port",             "cost": {"or": 150, "acier": 50},            "coast": true, "rare": true},
      "laboratoire":{"name": "Laboratoire",      "cost": {"or": 500, "acier": 200},           "max": 1, "boost": [15, 25, 35], "rare": true},
      "forteresse": {"name": "Forteresse",       "cost": {"or": 400, "acier": 300},           "max": 2, "fort": [1, 1.5, 2], "rare": true},
      "missiles":   {"name": "Base de missiles", "cost": {"acier": 400, "petrole": 300},      "max": 1, "range": 10, "cooldown_h": [8, 6, 4], "kill": 0.6, "rare": true}
    }'::jsonb,
    'storage', 3000,                    -- par ressource, + 3000 par niveau d''entrepôt
    'exchange', '{"sell": {"or": 8, "acier": 4, "petrole": 4}, "buy": {"or": 4, "acier": 2, "petrole": 2}, "cap": 150}'::jsonb
  ) || coalesce(casino_opt('conquete'), '{}') c) z $$;

/* ------------------------------------------------------------------ génération du monde */
-- bruit de valeur lissé, sans extension
create or replace function casino_cq_hash(x int, y int, s int) returns double precision language sql immutable as $$
  select abs(sin(x * 127.1 + y * 311.7 + s * 74.7) * 43758.5453) - floor(abs(sin(x * 127.1 + y * 311.7 + s * 74.7) * 43758.5453)) $$;
create or replace function casino_cq_noise(x double precision, y double precision, s int) returns double precision language plpgsql immutable as $$
declare xi int := floor(x); yi int := floor(y); fx double precision := x - floor(x); fy double precision := y - floor(y);
        a double precision; b double precision; c double precision; d double precision;
begin
  fx := fx * fx * (3 - 2 * fx); fy := fy * fy * (3 - 2 * fy);
  a := casino_cq_hash(xi, yi, s); b := casino_cq_hash(xi + 1, yi, s); c := casino_cq_hash(xi, yi + 1, s); d := casino_cq_hash(xi + 1, yi + 1, s);
  return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
end $$;

drop function if exists casino_cq_generate(int, int);
create or replace function casino_cq_generate(p_radius int, p_seed int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
declare q int; r int; x double precision; y double precision; h double precision; d double precision; t text; dep text; u jsonb; k double precision;
begin
  delete from casino_cq_moves; delete from casino_cq_train; delete from casino_cq_events; delete from casino_cq_invites;
  delete from casino_cq_players; delete from casino_cq_alliances; delete from casino_cq_tiles;
  insert into casino_cq_world(id, seed, radius, ends_at) values (1, p_seed, p_radius, p_ends_at)
    on conflict (id) do update set seed = excluded.seed, radius = excluded.radius, season = casino_cq_world.season + 1, started_at = now(),
                                   ends_at = excluded.ends_at, finished = false;
  for q in -p_radius..p_radius loop
    for r in greatest(-p_radius, -q - p_radius)..least(p_radius, -q + p_radius) loop
      x := q + r / 2.0; y := r * 0.866;
      h := casino_cq_noise(x / 5.5, y / 5.5, p_seed) * .55 + casino_cq_noise(x / 2.6, y / 2.6, p_seed + 7) * .3 + casino_cq_noise(x / 1.2, y / 1.2, p_seed + 13) * .15;
      d := casino_cq_dist(0, 0, q, r)::double precision / p_radius;
      h := h + .28 - d * d * .75;                                -- une grande île au centre, l'océan sur les bords
      t := case when h < .30 then 'eau' when h < .34 then 'sable' when h < .58 then 'plaine' when h < .79 then 'foret' else 'montagne' end;
      k := casino_cq_hash(q, r, p_seed + 99); dep := null; u := '{}';
      if t <> 'eau' and k < .11 then
        dep := case when t = 'montagne' or (t = 'foret' and k < .05) then 'fer' when t = 'sable' or k < .04 then 'petrole' else 'or' end;
        u := jsonb_build_object('s', 4 + floor(casino_cq_hash(q, r, p_seed + 5) * 9)::int);   -- un camp neutre garde chaque gisement
      end if;
      insert into casino_cq_tiles(q, r, terrain, h, deposit, units) values (q, r, t, greatest(h, .24), dep, u);
    end loop;
  end loop;
end $$;

/* ------------------------------------------------------------------ ressources */
create or replace function casino_cq_rates(p_player uuid) returns jsonb language sql stable security definer set search_path to 'public' as $$
  with c as (select casino_cq_conf() conf),
  b as (select t.building, t.level, t.deposit, e.key res, (e.value->>(least(t.level, 3) - 1))::numeric v
          from casino_cq_tiles t, c, jsonb_each(c.conf->'buildings'->t.building->'prod') e
         where t.owner = p_player and t.building is not null and t.level > 0)
  , lab as (select 1 + coalesce(max((c.conf->'buildings'->'laboratoire'->'boost'->>(least(t.level, 3) - 1))::numeric), 0) / 100 k   -- le laboratoire booste tout
          from casino_cq_tiles t, c where t.owner = p_player and t.building = 'laboratoire' and t.level > 0)
  select jsonb_build_object('or', round(coalesce(sum(v) filter (where res = 'or'), 0) * (select k from lab)),
                            'acier', round(coalesce(sum(v) filter (where res = 'acier'), 0) * (select k from lab)),
                            'petrole', round(coalesce(sum(v) filter (where res = 'petrole'), 0) * (select k from lab))) from b $$;

create or replace function casino_cq_cap(p_player uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select ((casino_cq_conf()->>'storage')::int * (1 + coalesce((select sum(level) from casino_cq_tiles where owner = p_player and building = 'entrepot'), 0)))::int $$;

-- encaisse la production depuis la dernière fois (plafonnée par les entrepôts) et renvoie la ligne à jour
create or replace function casino_cq_collect(p_player uuid) returns casino_cq_players language plpgsql security definer set search_path to 'public' as $$
declare me casino_cq_players; rt jsonb := casino_cq_rates(p_player); cap int := casino_cq_cap(p_player); hrs double precision; k text; v numeric;
begin
  select * into me from casino_cq_players where player_id = p_player for update;
  if me.player_id is null then return null; end if;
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

-- paie un coût {or, acier, petrole} × n ; erreur si pas assez
create or replace function casino_cq_pay(p_player uuid, p_cost jsonb, p_n numeric default 1) returns void language plpgsql security definer set search_path to 'public' as $$
declare me casino_cq_players := casino_cq_collect(p_player); k text; need numeric;
begin
  for k in select jsonb_object_keys(coalesce(p_cost, '{}')) loop
    need := (p_cost->>k)::numeric * p_n;
    if coalesce((me.res->>k)::numeric, 0) < need then
      raise exception 'Pas assez %: il faut % (tu as %)', case k when 'or' then 'd''or' when 'acier' then 'd''acier' else 'de pétrole' end,
        round(need), floor(coalesce((me.res->>k)::numeric, 0));
    end if;
    me.res := jsonb_set(me.res, array[k], to_jsonb(round((me.res->>k)::numeric - need, 2)));
  end loop;
  update casino_cq_players set res = me.res where player_id = p_player;
end $$;

/* ------------------------------------------------------------------ combats et déplacements */
create or replace function casino_cq_n(u jsonb, k text) returns int language sql immutable as $$ select coalesce((u->>k)::int, 0) $$;
create or replace function casino_cq_total(u jsonb) returns int language sql immutable as $$
  select casino_cq_n(u, 's') + casino_cq_n(u, 'c') + casino_cq_n(u, 'a') + casino_cq_n(u, 'b') $$;
create or replace function casino_cq_add(a jsonb, b jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, casino_cq_n(a, k) + casino_cq_n(b, k)) filter (where casino_cq_n(a, k) + casino_cq_n(b, k) <> 0), '{}')
  from unnest(array['s', 'c', 'a', 'b']) k $$;
-- garde une fraction (1 - perte) de chaque type, arrondi
create or replace function casino_cq_keep(u jsonb, loss double precision) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, n) filter (where n > 0), '{}')
  from (select k, round(casino_cq_n(u, k) * (1 - least(1, greatest(0, loss))))::int n from unnest(array['s', 'c', 'a', 'b']) k) z $$;
create or replace function casino_cq_power(u jsonb, what text) returns double precision language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(casino_cq_n(u, k) * coalesce((casino_cq_conf()->'units'->k->>what)::double precision, 0)), 0) from unnest(array['s', 'c', 'a', 'b']) k $$;
create or replace function casino_cq_units_txt(u jsonb) returns text language sql immutable as $$
  select coalesce(nullif(concat_ws(', ', case when casino_cq_n(u, 's') > 0 then casino_cq_n(u, 's') || ' soldat' || case when casino_cq_n(u, 's') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'c') > 0 then casino_cq_n(u, 'c') || ' char' || case when casino_cq_n(u, 'c') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'a') > 0 then casino_cq_n(u, 'a') || ' avion' || case when casino_cq_n(u, 'a') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'b') > 0 then casino_cq_n(u, 'b') || ' bateau' || case when casino_cq_n(u, 'b') > 1 then 'x' else '' end end), ''), 'personne') $$;

-- deux joueurs du même camp (soi-même ou la même alliance)
create or replace function casino_cq_friend(a uuid, b uuid) returns boolean language sql stable security definer set search_path to 'public' as $$
  select a is not null and b is not null and (a = b or exists (select 1 from casino_cq_players x join casino_cq_players y on y.alliance_id = x.alliance_id
                                                                 where x.player_id = a and y.player_id = b)) $$;
-- case au bord de l'eau
create or replace function casino_cq_coast(p_q int, p_r int) returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from casino_cq_tiles x where x.terrain = 'eau' and casino_cq_dist(x.q, x.r, p_q, p_r) = 1) $$;

-- défense d'une case : troupes au sol + bâtiment (milice), multipliée par le terrain et les tours
create or replace function casino_cq_defense(t casino_cq_tiles) returns double precision language sql stable security definer set search_path to 'public' as $$
  select (casino_cq_power(t.units - 'a', 'def')
          + case when t.building = 'qg' then (casino_cq_conf()->'buildings'->'qg'->>'def')::double precision
                 when t.building is not null and t.owner is not null then 3 * t.level else 0 end)
       * (1 + case t.terrain when 'montagne' then .5 when 'foret' then .25 else 0 end
            + case when t.building = 'tour' then .6 * t.level else 0 end
            + case when t.building = 'forteresse' and t.level > 0
                   then (casino_cq_conf()->'buildings'->'forteresse'->'fort'->>(least(t.level, 3) - 1))::double precision else 0 end
            + coalesce((select max(case x.building when 'tour' then .15 * x.level else .3 end) from casino_cq_tiles x
                         where x.building in ('tour', 'forteresse') and x.owner = t.owner and t.owner is not null
                           and casino_cq_dist(x.q, x.r, t.q, t.r) = 1), 0)) $$;

create or replace function casino_cq_pseudo(p uuid) returns text language sql stable security definer set search_path to 'public' as $$
  select coalesce((select pseudo from casino_players where id = p), 'les bandits') $$;

-- renvoie des troupes vers leur case de départ ; avec des bateaux, les troupes au sol vont à leur vitesse
create or replace function casino_cq_back(p uuid, p_fq int, p_fr int, p_tq int, p_tr int, u jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := casino_cq_conf(); spd int := 0; k text;
begin
  if casino_cq_total(u) = 0 then return; end if;
  foreach k in array array['s', 'c', 'a', 'b'] loop
    if casino_cq_n(u, k) > 0 and not (k in ('s', 'c') and casino_cq_n(u, 'b') > 0) then spd := greatest(spd, (c->'units'->k->>'speed')::int); end if;
  end loop;
  insert into casino_cq_moves(player_id, kind, fq, fr, tq, tr, units, arrive)
    values (p, 'retour', p_fq, p_fr, p_tq, p_tr, u, now() + make_interval(secs => casino_cq_dist(p_fq, p_fr, p_tq, p_tr) * spd / (c->>'speed')::numeric));
end $$;

-- arrivée d'une troupe (et des alliés qui ont rejoint son attaque)
create or replace function casino_cq_arrive(m casino_cq_moves) returns void language plpgsql security definer set search_path to 'public' as $$
declare t casino_cq_tiles; parts casino_cq_moves[]; j casino_cq_moves; att jsonb; tot jsonb := '{}'; a double precision := 0; d double precision; air boolean; dca int;
        loss double precision; foe uuid; who text; loot jsonb := '{}'; k text; v numeric; fme casino_cq_players; me casino_cq_players; pw double precision; share double precision;
        boats jsonb;
begin
  update casino_cq_moves set done = true where id = m.id and not done;
  if not found then return; end if;                 -- déjà réglé avec l'attaque qu'il avait rejointe
  select * into t from casino_cq_tiles where q = m.tq and r = m.tr for update;
  if t.q is null then return; end if;
  boats := case when casino_cq_n(m.units, 'b') > 0 then jsonb_build_object('b', casino_cq_n(m.units, 'b')) else '{}' end;
  att := m.units - 'b';
  -- retour, ou arrivée sur une de ses cases : les troupes s'ajoutent (perdues si la case a été prise entre-temps)
  if m.kind = 'retour' or t.owner = m.player_id then
    if t.owner = m.player_id then update casino_cq_tiles set units = casino_cq_add(units, m.units) where q = t.q and r = t.r; end if;
    update casino_cq_moves set grp = null where grp = m.id and not done;
    return;
  end if;
  who := casino_cq_pseudo(m.player_id);
  -- case d'un allié : renfort (les troupes rejoignent sa garnison, les bateaux rentrent)
  if casino_cq_friend(t.owner, m.player_id) then
    update casino_cq_tiles set units = casino_cq_add(units, att) where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    update casino_cq_moves set grp = null where grp = m.id and not done;
    if casino_cq_total(att) > 0 then
      insert into casino_cq_events(kind, q, r, players, text) values ('renfort', t.q, t.r, array[m.player_id, t.owner],
        format('%s envoie des renforts à %s (%s).', who, casino_cq_pseudo(t.owner), casino_cq_units_txt(att)));
    end if;
    return;
  end if;
  foe := t.owner;
  -- case vide et neutre : on la prend
  if foe is null and casino_cq_total(t.units) = 0 and casino_cq_total(att) > 0 then
    update casino_cq_tiles set owner = m.player_id, units = att where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    update casino_cq_moves set grp = null where grp = m.id and not done;
    return;
  end if;
  -- combat : on réunit l'attaque et ceux qui l'ont rejointe
  select array_agg(x order by x.id) into parts from casino_cq_moves x where x.grp = m.id and not x.done;
  update casino_cq_moves set done = true where grp = m.id and not done;
  parts := array[m] || coalesce(parts, '{}');
  foreach j in array parts loop
    tot := casino_cq_add(tot, j.units - 'b');
    a := a + casino_cq_power(j.units - 'b', 'atk');
  end loop;
  if array_length(parts, 1) > 1 then
    who := (select string_agg(distinct casino_cq_pseudo(x.player_id), ', ') from unnest(parts) x);
  end if;
  air := casino_cq_total(tot - 'a') = 0;
  d := casino_cq_defense(t);
  if air then
    -- raid aérien : abîme la garnison, ne prend pas la case ; la DCA abat des avions
    dca := coalesce((select max(level) from casino_cq_tiles x where x.building = 'dca' and x.owner = foe and foe is not null and casino_cq_dist(x.q, x.r, t.q, t.r) <= 2), 0);
    loss := least(.7, a / greatest(d + a, 1));
    update casino_cq_tiles set units = casino_cq_keep(units, loss) where q = t.q and r = t.r;
    foreach j in array parts loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b', least(.8, .1 + .25 * dca)), j.units - 's' - 'c' - 'a'));
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('raid', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
      format('Raid aérien de %s sur %s : %s %% de la garnison détruite%s.', who, casino_cq_pseudo(foe), round(loss * 100),
             case when dca > 0 then ', la DCA a riposté' else '' end));
    return;
  end if;
  pw := a;
  a := a * (0.9 + random() * 0.2);
  if a > d then
    loss := power(d / a, 1.5);
    update casino_cq_players set wins = wins + 1 where player_id in (select x.player_id from unnest(parts) x) and foe is not null;
    if t.building = 'qg' then
      -- on ne prend pas un QG : on le pille (25 % des ressources, partagées selon la force de chacun) et la garnison est détruite
      fme := casino_cq_collect(foe);
      foreach k in array array['or', 'acier', 'petrole'] loop
        v := floor(coalesce((fme.res->>k)::numeric, 0) * .25);
        loot := loot || jsonb_build_object(k, v);
        fme.res := jsonb_set(fme.res, array[k], to_jsonb(coalesce((fme.res->>k)::numeric, 0) - v));
      end loop;
      update casino_cq_players set res = fme.res where player_id = foe;
      foreach j in array parts loop
        share := casino_cq_power(j.units - 'b', 'atk') / greatest(pw, .01);
        me := casino_cq_collect(j.player_id);
        foreach k in array array['or', 'acier', 'petrole'] loop
          me.res := jsonb_set(me.res, array[k], to_jsonb(coalesce((me.res->>k)::numeric, 0) + floor((loot->>k)::numeric * share)));
        end loop;
        update casino_cq_players set res = me.res where player_id = j.player_id;
        perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b', loss), j.units - 's' - 'c' - 'a'));
      end loop;
      update casino_cq_tiles set units = '{}' where q = t.q and r = t.r;
      insert into casino_cq_events(kind, q, r, players, text) values ('pillage', t.q, t.r, array(select distinct x.player_id from unnest(parts) x) || foe,
        format('%s %s pillé le quartier général de %s : %s or, %s acier, %s pétrole.', who, case when array_length(parts, 1) > 1 then 'ont' else 'a' end,
               casino_cq_pseudo(foe), loot->>'or', loot->>'acier', loot->>'petrole'));
    else
      -- le chef de l'attaque prend la case ; les alliés rentrent chez eux
      update casino_cq_tiles set owner = m.player_id, units = casino_cq_keep(m.units - 'b', loss),
        level = case when building is not null then greatest(1, level - 1) else 0 end where q = t.q and r = t.r;
      perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
      foreach j in array parts[2:] loop
        perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b', loss), j.units - 's' - 'c' - 'a'));
      end loop;
      insert into casino_cq_events(kind, q, r, players, text) values ('capture', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
        format('%s %s pris une case %s%s.', who, case when array_length(parts, 1) > 1 then 'ont' else 'a' end,
               case when foe is null then 'aux bandits' else 'à ' || casino_cq_pseudo(foe) end,
               case when t.building is not null then ' (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ' compris)' else '' end));
    end if;
  else
    -- attaque repoussée : les troupes au sol sont perdues, les bateaux rentrent
    update casino_cq_tiles set units = casino_cq_keep(units, power(a / greatest(d, .01), 1.5)) where q = t.q and r = t.r;
    if foe is not null then update casino_cq_players set wins = wins + 1 where player_id = foe; end if;
    foreach j in array parts loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, j.units - 's' - 'c' - 'a');
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('defense', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
      format('%s repoussé l''attaque de %s (%s).', case when foe is null then 'Les bandits ont' else casino_cq_pseudo(foe) || ' a' end, who, casino_cq_units_txt(tot)));
  end if;
end $$;

-- score de la saison : cases × 10 + niveaux de bâtiments × 25 + victoires × 20 (réglable)
create or replace function casino_cq_scores() returns table(player_id uuid, tiles int, levels int, wins int, score int) language sql stable security definer set search_path to 'public' as $$
  select c.player_id, coalesce(t.n, 0)::int, coalesce(t.lv, 0)::int, c.wins,
         (coalesce(t.n, 0) * (s->>'tile')::numeric + coalesce(t.lv, 0) * (s->>'level')::numeric + c.wins * (s->>'win')::numeric)::int
  from casino_cq_players c
  cross join (select casino_cq_conf()->'score' s) z
  left join (select owner, count(*) n, sum(level) filter (where building is not null) lv from casino_cq_tiles where owner is not null group by owner) t on t.owner = c.player_id $$;

-- fin de saison : classement figé et récompenses en jetons
create or replace function casino_cq_finish() returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world; c jsonb := casino_cq_conf(); res jsonb := '[]'; x record; i int := 0; gift int;
begin
  select * into w from casino_cq_world where id = 1 for update;
  if w.id is null or w.finished then return null; end if;
  for x in select s.*, p.pseudo from casino_cq_scores() s join casino_players p on p.id = s.player_id order by s.score desc, s.tiles desc, p.pseudo loop
    i := i + 1;
    gift := coalesce((c->'rewards'->>(i - 1))::int, 0) + coalesce((c->>'participation')::int, 0);
    if gift > 0 then perform casino_add(x.player_id, gift, 'conquete', format('Conquête : fin de la saison %s (%s%s)', w.season, i, case when i = 1 then 'er' else 'e' end)); end if;
    res := res || jsonb_build_object('rank', i, 'id', x.player_id, 'pseudo', x.pseudo, 'score', x.score, 'tiles', x.tiles, 'wins', x.wins, 'reward', gift);
  end loop;
  update casino_cq_world set finished = true, ends_at = least(coalesce(ends_at, now()), now()) where id = 1;
  insert into casino_cq_seasons(season, ended_at, results) values (w.season, now(), res)
    on conflict (season) do update set ended_at = excluded.ended_at, results = excluded.results;
  delete from casino_cq_moves where not done; delete from casino_cq_train where not done; delete from casino_cq_invites;
  insert into casino_cq_events(kind, players, text) values ('info', '{}',
    format('Fin de la saison %s ! %s', w.season, coalesce('Victoire de ' || (res->0->>'pseudo') || '.', 'Personne n''a joué.')));
  return res;
end $$;

-- fait avancer le monde : entraînements terminés, troupes arrivées, fin de saison. Appelée au début de chaque action et de chaque lecture.
create or replace function casino_cq_tick() returns void language plpgsql security definer set search_path to 'public' as $$
declare m casino_cq_moves; tr casino_cq_train;
begin
  if not pg_try_advisory_xact_lock(424242) then return; end if;
  if exists (select 1 from casino_cq_world where finished) then return; end if;
  for tr in select * from casino_cq_train where not done and ready_at <= now() order by ready_at, id loop
    update casino_cq_train set done = true where id = tr.id;
    update casino_cq_tiles set units = casino_cq_add(units, jsonb_build_object(tr.unit, tr.n)) where q = tr.q and r = tr.r and owner = tr.player_id;
  end loop;
  for m in select * from casino_cq_moves where not done and arrive <= now() order by arrive, id loop
    perform casino_cq_arrive(m);
  end loop;
  if exists (select 1 from casino_cq_world where ends_at <= now()) then perform casino_cq_finish(); end if;
end $$;

/* ------------------------------------------------------------------ actions des joueurs */
drop function if exists casino_cq_need(text);
create or replace function casino_cq_need(p_token text, p_act boolean default true) returns casino_players language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token);
begin
  if not (casino_cq_conf()->>'enabled')::boolean then raise exception 'La conquête est fermée pour le moment'; end if;
  if not exists (select 1 from casino_cq_world) then raise exception 'Le monde n''est pas encore créé : un admin doit lancer une saison'; end if;
  perform casino_cq_tick();
  if p_act and exists (select 1 from casino_cq_world where finished) then raise exception 'La saison est terminée : attends que l''admin lance la suivante'; end if;
  return pl;
end $$;

create or replace function casino_cq_mine(p uuid, q int, r int) returns casino_cq_tiles language plpgsql security definer set search_path to 'public' as $$
declare t casino_cq_tiles;
begin
  select * into t from casino_cq_tiles x where x.q = casino_cq_mine.q and x.r = casino_cq_mine.r for update;
  if t.q is null then raise exception 'Case introuvable'; end if;
  if t.owner is distinct from p then raise exception 'Cette case n''est pas à toi'; end if;
  return t;
end $$;

create or replace function casino_cq_join(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles; cols text[] := array['#e5484d','#3f6fd1','#2fa36b','#e8a23a','#8e5cd8','#3fc6d8','#d6338a','#c0662f',
          '#6b8e23','#f28bb4','#1f8f8f','#b5651d','#7a5cff','#c9b037','#ff7a59','#4f9d69','#a0522d','#5f9ea0','#d2691e','#9acd32'];
        col text;
begin
  if exists (select 1 from casino_cq_players where player_id = pl.id) then raise exception 'Tu es déjà sur la carte'; end if;
  select x.* into t from casino_cq_tiles x
   where x.terrain in ('plaine', 'foret', 'sable') and x.owner is null and casino_cq_total(x.units) = 0
     and not exists (select 1 from casino_cq_tiles y where y.owner is not null and casino_cq_dist(x.q, x.r, y.q, y.r) <= 4)
     and (select count(*) from casino_cq_tiles z where casino_cq_dist(x.q, x.r, z.q, z.r) = 1 and z.terrain <> 'eau') >= 4
   order by random() limit 1;
  if t.q is null then raise exception 'Plus de place sur la carte : demande à un admin d''agrandir le monde'; end if;
  select c into col from unnest(cols) c where c not in (select color from casino_cq_players) order by random() limit 1;
  insert into casino_cq_players(player_id, color, shield_until, hq_q, hq_r)
    values (pl.id, coalesce(col, '#' || lpad(to_hex(floor(random() * 16777215)::int), 6, '0')),
            now() + make_interval(hours => (casino_cq_conf()->>'shield_hours')::int), t.q, t.r);
  update casino_cq_tiles set owner = pl.id, building = 'qg', level = 1, units = '{"s":12}' where q = t.q and r = t.r;
  update casino_cq_tiles set owner = pl.id where casino_cq_dist(q, r, t.q, t.r) = 1 and terrain <> 'eau' and owner is null and casino_cq_total(units) = 0;
  insert into casino_cq_events(kind, q, r, players, text) values ('info', t.q, t.r, array[pl.id], pl.pseudo || ' débarque sur la carte.');
  return jsonb_build_object('q', t.q, 'r', t.r);
end $$;

create or replace function casino_cq_build(p_token text, p_q int, p_r int, p_building text) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); b jsonb := casino_cq_conf()->'buildings'->p_building;
        jt int := coalesce((casino_cq_conf()->'jetons'->>p_building)::int, 0);
begin
  if b is null or p_building = 'qg' then raise exception 'Bâtiment inconnu'; end if;
  if t.building is not null then raise exception 'Il y a déjà un bâtiment ici'; end if;
  if t.terrain = 'eau' then raise exception 'On ne construit pas sur l''eau'; end if;
  if b ? 'needs' and t.deposit is distinct from b->>'needs' then
    raise exception 'Il faut un gisement de % sur la case', case b->>'needs' when 'fer' then 'fer' else 'pétrole' end; end if;
  if p_building = 'comptoir' and exists (select 1 from casino_cq_tiles where owner = pl.id and building = 'comptoir') then
    raise exception 'Tu as déjà un comptoir de change'; end if;
  if (b->>'coast')::boolean and not casino_cq_coast(p_q, p_r) then raise exception 'Un port se construit au bord de l''eau'; end if;
  if b ? 'max' and (select count(*) from casino_cq_tiles where owner = pl.id and building = p_building) >= (b->>'max')::int then
    raise exception 'Tu as déjà % % (maximum)', (b->>'max'), lower(b->>'name'); end if;
  if jt > 0 and pl.coins < jt then raise exception 'Il faut % jetons du casino pour ce bâtiment (tu en as %)', jt, pl.coins; end if;
  perform casino_cq_pay(pl.id, b->'cost');
  if jt > 0 then perform casino_add(pl.id, -jt, 'conquete', 'Conquête : ' || (b->>'name')); end if;
  update casino_cq_tiles set building = p_building, level = 1 where q = p_q and r = p_r;
end $$;

-- amélioration : ressources × 2 puis × 4 ; pour un bâtiment rare, jetons × 1 puis × 2
create or replace function casino_cq_upgrade(p_token text, p_q int, p_r int) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); jt int;
begin
  if t.building is null or t.building = 'qg' then raise exception 'Rien à améliorer ici'; end if;
  if t.level >= 3 then raise exception 'Déjà au niveau maximum'; end if;
  jt := coalesce((casino_cq_conf()->'jetons'->>t.building)::int, 0) * t.level;
  if jt > 0 and pl.coins < jt then raise exception 'Il faut % jetons du casino pour cette amélioration (tu en as %)', jt, pl.coins; end if;
  perform casino_cq_pay(pl.id, casino_cq_conf()->'buildings'->t.building->'cost', case t.level when 1 then 2 else 4 end);
  if jt > 0 then perform casino_add(pl.id, -jt, 'conquete', 'Conquête : ' || (casino_cq_conf()->'buildings'->t.building->>'name') || ' niveau ' || (t.level + 1)); end if;
  update casino_cq_tiles set level = level + 1 where q = p_q and r = p_r;
end $$;

create or replace function casino_cq_demolish(p_token text, p_q int, p_r int) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r);
begin
  if t.building is null then raise exception 'Rien à démolir ici'; end if;
  if t.building = 'qg' then raise exception 'Le quartier général ne se démolit pas'; end if;
  update casino_cq_tiles set building = null, level = 0 where q = p_q and r = p_r;
end $$;

create or replace function casino_cq_train(p_token text, p_q int, p_r int, p_unit text, p_n int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); u jsonb := casino_cq_conf()->'units'->p_unit;
        start timestamptz; ready timestamptz;
begin
  if u is null then raise exception 'Unité inconnue'; end if;
  if t.building is distinct from u->>'from' then raise exception 'Il faut un bâtiment « % » pour former des %', casino_cq_conf()->'buildings'->(u->>'from')->>'name', lower(u->>'name'); end if;
  if p_n is null or p_n < 1 or p_n > 200 then raise exception 'Entre 1 et 200 unités à la fois'; end if;
  perform casino_cq_pay(pl.id, u->'cost', p_n);
  start := greatest(now(), coalesce((select max(ready_at) from casino_cq_train where q = p_q and r = p_r and not done), now()));
  ready := start + make_interval(secs => p_n * (u->>'train')::numeric / t.level / (casino_cq_conf()->>'speed')::numeric);
  insert into casino_cq_train(player_id, q, r, unit, n, ready_at) values (pl.id, p_q, p_r, p_unit, p_n, ready);
  return jsonb_build_object('ready_at', ready);
end $$;

-- envoie des troupes d'une case à une autre (déplacement, renfort chez un allié ou attaque)
-- p_join : rejoindre l'attaque d'un allié sur la même case (les troupes arrivent en même temps que les siennes)
drop function if exists casino_cq_send(text, int, int, int, int, jsonb);
create or replace function casino_cq_send(p_token text, p_fq int, p_fr int, p_tq int, p_tr int, p_units jsonb, p_join bigint default null) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; c jsonb := casino_cq_conf();
        u jsonb := '{}'; k text; n int; dist int; rng int := 99; spd int := 0; ground boolean; water boolean := false; boats int; need int; i int;
        lq double precision; lr double precision; me casino_cq_players; lead casino_cq_moves; arr timestamptz; mid bigint; ku text;
begin
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr;
  if t.q is null then raise exception 'Case introuvable'; end if;
  foreach k in array array['s', 'c', 'a', 'b'] loop
    n := greatest(0, coalesce((p_units->>k)::int, 0));
    if n > casino_cq_n(f.units, k) then raise exception 'Tu n''as que % % sur cette case', casino_cq_n(f.units, k), lower(c->'units'->k->>'name'); end if;
    if n > 0 then u := u || jsonb_build_object(k, n); end if;
  end loop;
  if casino_cq_total(u) = 0 then raise exception 'Choisis au moins une unité'; end if;
  dist := casino_cq_dist(p_fq, p_fr, p_tq, p_tr);
  if dist = 0 then raise exception 'Choisis une autre case'; end if;
  ground := casino_cq_n(u, 's') + casino_cq_n(u, 'c') > 0;
  boats := casino_cq_n(u, 'b');
  if (ground or boats > 0) and t.terrain = 'eau' then raise exception 'On ne s''arrête pas sur l''eau : choisis une case de terre'; end if;
  if boats > 0 and not (casino_cq_coast(p_fq, p_fr) and casino_cq_coast(p_tq, p_tr)) then
    raise exception 'Les bateaux partent et arrivent au bord de l''eau'; end if;
  if boats > 0 and not ground and casino_cq_n(u, 'a') = 0 and not casino_cq_friend(t.owner, pl.id) then
    raise exception 'Les bateaux ne se battent pas : ils transportent des troupes'; end if;
  if ground then
    for i in 1..dist - 1 loop           -- ligne droite : y a-t-il de l'eau sur le chemin ?
      lq := p_fq + (p_tq - p_fq) * i::double precision / dist + 1e-6; lr := p_fr + (p_tr - p_fr) * i::double precision / dist + 1e-6;
      if (select x.terrain from casino_cq_tiles x, casino_cq_hexround(lq, lr) hx where x.q = hx.q and x.r = hx.r) = 'eau' then water := true; exit; end if;
    end loop;
    need := ceil((casino_cq_n(u, 's') * (c->'load'->>'s')::numeric + casino_cq_n(u, 'c') * (c->'load'->>'c')::numeric) / (c->'units'->'b'->>'cap')::numeric);
    if water and boats < need then
      raise exception 'Il y a de l''eau sur le chemin : il faut % bateau% pour ces troupes (un bateau porte % soldats, un char en vaut %)',
        need, case when need > 1 then 'x' else '' end, c->'units'->'b'->>'cap', c->'load'->>'c'; end if;
  end if;
  -- portée et vitesse : la plus courte portée et le plus lent ; en bateau, les troupes au sol vont à la vitesse des bateaux
  foreach k in array array['s', 'c', 'a', 'b'] loop
    if casino_cq_n(u, k) > 0 then
      ku := case when k in ('s', 'c') and boats > 0 then 'b' else k end;
      rng := least(rng, (c->'units'->ku->>'range')::int); spd := greatest(spd, (c->'units'->ku->>'speed')::int);
    end if;
  end loop;
  if dist > rng then raise exception 'Trop loin : % cases au maximum pour ces unités', rng; end if;
  if t.owner is not null and t.owner <> pl.id and not casino_cq_friend(t.owner, pl.id) then
    select * into me from casino_cq_players where player_id = t.owner;
    if me.shield_until > now() then raise exception 'Ce joueur est encore protégé (nouveau sur la carte)'; end if;
    update casino_cq_players set shield_until = null where player_id = pl.id and shield_until > now();   -- attaquer fait perdre sa protection
  end if;
  arr := now() + make_interval(secs => dist * spd / (c->>'speed')::numeric);
  if p_join is not null then
    select * into lead from casino_cq_moves where id = p_join and not done and kind = 'aller' and grp is null for update;
    if lead.id is null then raise exception 'Cette attaque est déjà terminée'; end if;
    if not casino_cq_friend(lead.player_id, pl.id) then raise exception 'Tu ne peux rejoindre que les attaques de ton alliance'; end if;
    if lead.tq <> p_tq or lead.tr <> p_tr then raise exception 'Envoie tes troupes sur la case attaquée'; end if;
    if casino_cq_friend(t.owner, pl.id) then raise exception 'Cette case est déjà à ton camp'; end if;
    if arr > lead.arrive then
      raise exception 'Trop tard : tes troupes arriveraient % s après l''attaque', ceil(extract(epoch from arr - lead.arrive)); end if;
    arr := lead.arrive;
  end if;
  update casino_cq_tiles set units = casino_cq_add(units, (select jsonb_object_agg(key, -(value::int)) from jsonb_each_text(u))) where q = p_fq and r = p_fr;
  insert into casino_cq_moves(player_id, fq, fr, tq, tr, units, arrive, grp) values (pl.id, p_fq, p_fr, p_tq, p_tr, u, arr, p_join) returning id into mid;
  return jsonb_build_object('id', mid, 'arrive', arr);
end $$;

-- base de missiles : frappe une case à distance (garnison -60 %, bâtiment abîmé), puis recharge
create or replace function casino_cq_missile(p_token text, p_fq int, p_fr int, p_tq int, p_tr int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; b jsonb := casino_cq_conf()->'buildings'->'missiles';
        me casino_cq_players; foe casino_cq_players; cd numeric; kill double precision := coalesce((b->>'kill')::double precision, .6); txt text;
begin
  if f.building is distinct from 'missiles' then raise exception 'Il faut tirer depuis une base de missiles'; end if;
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr for update;
  if t.q is null then raise exception 'Case introuvable'; end if;
  if casino_cq_dist(p_fq, p_fr, p_tq, p_tr) > (b->>'range')::int then raise exception 'Trop loin : % cases au maximum', b->>'range'; end if;
  if casino_cq_friend(t.owner, pl.id) then raise exception 'On ne tire pas sur son propre camp'; end if;
  if t.owner is null and casino_cq_total(t.units) = 0 then raise exception 'Il n''y a rien à viser ici'; end if;
  select * into me from casino_cq_players where player_id = pl.id for update;
  cd := (b->'cooldown_h'->>(least(f.level, 3) - 1))::numeric / (casino_cq_conf()->>'speed')::numeric;
  if me.missile_at > now() - make_interval(secs => cd * 3600) then
    raise exception 'Missile en recharge : prêt à %', to_char((me.missile_at + make_interval(secs => cd * 3600)) at time zone 'Europe/Paris', 'HH24:MI'); end if;
  if t.owner is not null then
    select * into foe from casino_cq_players where player_id = t.owner;
    if foe.shield_until > now() then raise exception 'Ce joueur est encore protégé (nouveau sur la carte)'; end if;
  end if;
  update casino_cq_players set missile_at = now(), shield_until = case when shield_until > now() then null else shield_until end where player_id = pl.id;
  update casino_cq_tiles set units = casino_cq_keep(units, kill),
         building = case when building is not null and building <> 'qg' and level <= 1 then null else building end,
         level = case when building is null then 0 when building = 'qg' then level when level <= 1 then 0 else level - 1 end
   where q = p_tq and r = p_tr;
  txt := format('%s a tiré un missile sur %s : %s %% de la garnison détruite%s.', pl.pseudo, casino_cq_pseudo(t.owner), round(kill * 100),
    case when t.building is null or t.building = 'qg' then ''
         when t.level <= 1 then ', bâtiment détruit (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ')'
         else ', bâtiment endommagé (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ')' end);
  insert into casino_cq_events(kind, q, r, fq, fr, players, text) values ('missile', p_tq, p_tr, p_fq, p_fr, array_remove(array[pl.id, t.owner], null), txt);
  return jsonb_build_object('ok', true, 'text', txt);
end $$;

-- alliances : une seule fonction, plusieurs actions
-- create {name, tag} · invite {pseudo} · accept {id} · refuse {id} · leave · kick {id joueur}
create or replace function casino_cq_alliance(p_token text, p_action text, p_arg jsonb default '{}') returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); me casino_cq_players; c jsonb := casino_cq_conf(); al casino_cq_alliances; nm text; tg text; other casino_players;
        ot casino_cq_players; aid bigint; n int;
begin
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is null then raise exception 'Rejoins d''abord la carte'; end if;
  if me.alliance_id is not null then select * into al from casino_cq_alliances where id = me.alliance_id; end if;
  if p_action = 'create' then
    if al.id is not null then raise exception 'Tu es déjà dans une alliance'; end if;
    nm := btrim(coalesce(p_arg->>'name', '')); tg := upper(btrim(coalesce(p_arg->>'tag', '')));
    if length(nm) < 3 or length(nm) > 24 then raise exception 'Le nom doit faire entre 3 et 24 caractères'; end if;
    if tg !~ '^[A-Z0-9]{2,4}$' then raise exception 'Le sigle : 2 à 4 lettres ou chiffres'; end if;
    if exists (select 1 from casino_cq_alliances where lower(name) = lower(nm) or upper(tag) = tg) then raise exception 'Ce nom ou ce sigle est déjà pris'; end if;
    perform casino_cq_pay(pl.id, jsonb_build_object('or', (c->>'alliance_cost')::int));
    insert into casino_cq_alliances(name, tag, color, leader) values (nm, tg, me.color, pl.id) returning id into aid;
    update casino_cq_players set alliance_id = aid where player_id = pl.id;
    delete from casino_cq_invites where player_id = pl.id;
    insert into casino_cq_events(kind, players, text) values ('alliance', array[pl.id], format('%s fonde l''alliance %s [%s].', pl.pseudo, nm, tg));
    return jsonb_build_object('id', aid);
  elsif p_action = 'invite' then
    if al.id is null or al.leader is distinct from pl.id then raise exception 'Seul le chef de l''alliance peut inviter'; end if;
    select * into other from casino_players where lower(pseudo) = lower(btrim(coalesce(p_arg->>'pseudo', '')));
    if other.id is null then raise exception 'Joueur introuvable'; end if;
    select * into ot from casino_cq_players where player_id = other.id;
    if ot.player_id is null then raise exception '% n''est pas encore sur la carte', other.pseudo; end if;
    if ot.alliance_id is not null then raise exception '% est déjà dans une alliance', other.pseudo; end if;
    if to_regprocedure('casino_alt_linked(uuid,uuid)') is not null and casino_alt_linked(pl.id, other.id) then
      raise exception 'Ces deux comptes semblent appartenir à la même personne : demande à un admin'; end if;
    n := (select count(*) from casino_cq_players where alliance_id = al.id) + (select count(*) from casino_cq_invites where alliance_id = al.id);
    if n >= (c->>'alliance_max')::int then raise exception 'Alliance complète (% membres au maximum, invitations comprises)', c->>'alliance_max'; end if;
    insert into casino_cq_invites(alliance_id, player_id, by_id) values (al.id, other.id, pl.id) on conflict do nothing;
    return jsonb_build_object('ok', true);
  elsif p_action in ('accept', 'refuse') then
    aid := (p_arg->>'id')::bigint;
    if not exists (select 1 from casino_cq_invites where alliance_id = aid and player_id = pl.id) then raise exception 'Invitation introuvable'; end if;
    delete from casino_cq_invites where alliance_id = aid and player_id = pl.id;
    if p_action = 'refuse' then return jsonb_build_object('ok', true); end if;
    if al.id is not null then raise exception 'Quitte d''abord ton alliance'; end if;
    select * into al from casino_cq_alliances where id = aid;
    if (select count(*) from casino_cq_players where alliance_id = aid) >= (c->>'alliance_max')::int then raise exception 'Cette alliance est complète'; end if;
    update casino_cq_players set alliance_id = aid where player_id = pl.id;
    delete from casino_cq_invites where player_id = pl.id;
    insert into casino_cq_events(kind, players, text) values ('alliance', array[pl.id], format('%s rejoint l''alliance %s [%s].', pl.pseudo, al.name, al.tag));
    return jsonb_build_object('ok', true);
  elsif p_action = 'leave' or p_action = 'kick' then
    if al.id is null then raise exception 'Tu n''es dans aucune alliance'; end if;
    if p_action = 'kick' then
      if al.leader is distinct from pl.id then raise exception 'Seul le chef peut exclure un membre'; end if;
      select * into ot from casino_cq_players where player_id = (p_arg->>'id')::uuid and alliance_id = al.id;
      if ot.player_id is null or ot.player_id = pl.id then raise exception 'Membre introuvable'; end if;
    else
      ot := me;
    end if;
    update casino_cq_players set alliance_id = null where player_id = ot.player_id;
    update casino_cq_moves set grp = null where grp in (select id from casino_cq_moves where player_id = ot.player_id and not done) and not done;
    update casino_cq_moves set grp = null where player_id = ot.player_id and not done;
    insert into casino_cq_events(kind, players, text) values ('alliance', array[ot.player_id],
      format('%s %s l''alliance %s.', casino_cq_pseudo(ot.player_id), case when p_action = 'kick' then 'est exclu de' else 'quitte' end, al.name));
    if not exists (select 1 from casino_cq_players where alliance_id = al.id) then
      delete from casino_cq_alliances where id = al.id;
    elsif al.leader = ot.player_id then          -- le plus ancien membre devient chef
      update casino_cq_alliances set leader = (select player_id from casino_cq_players where alliance_id = al.id order by joined_at, player_id limit 1) where id = al.id;
    end if;
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'Action inconnue';
end $$;

-- arrondi d'une position fractionnaire à la case hexagonale la plus proche
create or replace function casino_cq_hexround(fq double precision, fr double precision, out q int, out r int) language plpgsql immutable as $$
declare fs double precision := -fq - fr; rq int := round(fq); rr int := round(fr); rs int := round(fs); dq double precision; dr double precision; ds double precision;
begin
  dq := abs(rq - fq); dr := abs(rr - fr); ds := abs(rs - fs);
  if dq > dr and dq > ds then rq := -rr - rs; elsif dr > ds then rr := -rq - rs; end if;
  q := rq; r := rr;
end $$;

-- comptoir de change : ressources → jetons (plafond par jour) ou jetons → ressources
create or replace function casino_cq_exchange(p_token text, p_dir text, p_res text, p_amount int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); c jsonb := casino_cq_conf()->'exchange'; lvl int; me casino_cq_players; got int; cap int; coins int; give numeric; room numeric;
begin
  lvl := (select max(level) from casino_cq_tiles where owner = pl.id and building = 'comptoir');
  if lvl is null then raise exception 'Construis d''abord un comptoir de change'; end if;
  if p_res not in ('or', 'acier', 'petrole') then raise exception 'Ressource inconnue'; end if;
  if p_amount is null or p_amount < 1 then raise exception 'Montant invalide'; end if;
  me := casino_cq_collect(pl.id);
  if p_dir = 'vendre' then
    if me.exch_day is distinct from casino_today() then me.exch_jetons := 0; end if;
    cap := (c->>'cap')::int * lvl;
    got := least(floor(p_amount / (c->'sell'->>p_res)::numeric)::int, cap - me.exch_jetons);
    if got < 1 then raise exception 'Plafond du jour atteint (% jetons) : reviens demain ou améliore ton comptoir', cap; end if;
    give := got * (c->'sell'->>p_res)::numeric;
    if coalesce((me.res->>p_res)::numeric, 0) < give then raise exception 'Pas assez de cette ressource'; end if;
    update casino_cq_players set res = jsonb_set(res, array[p_res], to_jsonb((res->>p_res)::numeric - give)), exch_day = casino_today(), exch_jetons = me.exch_jetons + got
     where player_id = pl.id;
    coins := casino_add(pl.id, got, 'conquete', 'Comptoir : ' || round(give) || ' ' || p_res || ' échangés');
    return jsonb_build_object('jetons', got, 'coins', coins, 'left', cap - me.exch_jetons - got);
  elsif p_dir = 'acheter' then
    room := casino_cq_cap(pl.id) - coalesce((me.res->>p_res)::numeric, 0);
    got := least(p_amount * (c->'buy'->>p_res)::int, floor(room)::int);
    if got < 1 then raise exception 'Ton stock est plein : construis un entrepôt'; end if;
    p_amount := ceil(got / (c->'buy'->>p_res)::numeric);
    if pl.coins < p_amount then raise exception 'Pas assez de jetons'; end if;
    coins := casino_add(pl.id, -p_amount, 'conquete', 'Comptoir : achat de ' || got || ' ' || p_res);
    update casino_cq_players set res = jsonb_set(res, array[p_res], to_jsonb(coalesce((res->>p_res)::numeric, 0) + got)) where player_id = pl.id;
    return jsonb_build_object('bought', got, 'coins', coins);
  end if;
  raise exception 'Choisis vendre ou acheter';
end $$;

/* ------------------------------------------------------------------ lecture de l'état (appelée toutes les 2 s par le site) */
create or replace function casino_cq_state(p_token text, p_since bigint default 0) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token, false); me casino_cq_players := casino_cq_collect(pl.id); w casino_cq_world; v bigint;
begin
  select * into w from casino_cq_world;
  v := (select last_value from casino_cq_ver);
  return jsonb_build_object(
    'now', now(), 'ver', v, 'season', w.season, 'radius', w.radius,
    'ends_at', w.ends_at, 'finished', w.finished,
    'results', case when w.finished then (select results from casino_cq_seasons where season = w.season) end,
    'conf', case when coalesce(p_since, 0) = 0 then casino_cq_conf() - 'enabled' end,
    'tiles', coalesce((select jsonb_agg(jsonb_build_array(q, r, terrain, round(h::numeric, 3), deposit, owner, building, level, units))
               from casino_cq_tiles where ver > coalesce(p_since, 0)), '[]'),
    'moves', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'p', player_id, 'k', kind, 'f', array[fq, fr], 't', array[tq, tr], 'u', units, 'd', depart, 'a', arrive, 'g', grp))
               from casino_cq_moves where not done), '[]'),
    'train', coalesce((select jsonb_agg(jsonb_build_object('q', q, 'r', r, 'u', unit, 'n', n, 'at', ready_at) order by ready_at)
               from casino_cq_train where player_id = pl.id and not done), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'at', at, 'k', kind, 'q', q, 'r', r, 'f', case when fq is not null then array[fq, fr] end,
                                                             'me', pl.id = any(players), 'txt', text) order by id desc)
               from (select * from casino_cq_events order by id desc limit 30) e), '[]'),
    'players', coalesce((select jsonb_object_agg(c.player_id, jsonb_build_object('pseudo', p.pseudo, 'color', c.color, 'hq', array[c.hq_q, c.hq_r],
                 'tiles', s.tiles, 'score', s.score, 'wins', s.wins, 'al', c.alliance_id,
                 'shield', c.shield_until > now()))
               from casino_cq_players c join casino_players p on p.id = c.player_id join casino_cq_scores() s on s.player_id = c.player_id), '{}'),
    'alliances', coalesce((select jsonb_object_agg(a.id, jsonb_build_object('name', a.name, 'tag', a.tag, 'color', a.color, 'leader', a.leader,
                 'members', (select coalesce(jsonb_agg(x.player_id order by x.joined_at), '[]') from casino_cq_players x where x.alliance_id = a.id),
                 'invited', (select coalesce(jsonb_agg(casino_cq_pseudo(i.player_id)), '[]') from casino_cq_invites i where i.alliance_id = a.id)))
               from casino_cq_alliances a), '{}'),
    'me', case when me.player_id is null then null else jsonb_build_object('id', pl.id, 'res', me.res, 'rates', casino_cq_rates(pl.id), 'cap', casino_cq_cap(pl.id),
            'shield', me.shield_until, 'hq', array[me.hq_q, me.hq_r], 'color', me.color, 'coins', pl.coins, 'al', me.alliance_id, 'missile_at', me.missile_at,
            'invites', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'tag', a.tag, 'by', casino_cq_pseudo(i.by_id)))
                                 from casino_cq_invites i join casino_cq_alliances a on a.id = i.alliance_id where i.player_id = pl.id), '[]'),
            'exch', case when me.exch_day = casino_today() then me.exch_jetons else 0 end) end);
end $$;

/* ------------------------------------------------------------------ admin */
-- nouvelle saison : si la précédente n'est pas finie, elle se termine d'abord (classement et récompenses)
drop function if exists casino_admin_cq_new(text, int);
create or replace function casino_admin_cq_new(p text, p_radius int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if p_radius < 8 or p_radius > 30 then raise exception 'Taille du monde : entre 8 et 30'; end if;
  if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date de fin doit être dans le futur'; end if;
  perform casino_cq_tick();
  if exists (select 1 from casino_cq_world where not finished) and exists (select 1 from casino_cq_players) then perform casino_cq_finish(); end if;
  perform casino_cq_generate(p_radius, floor(random() * 100000)::int, p_ends_at);
end $$;

-- saison en cours : 'end' la termine maintenant (récompenses), 'date' change la date de fin (null = pas de fin)
create or replace function casino_admin_cq_season(p text, p_action text, p_ends_at timestamptz default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if not exists (select 1 from casino_cq_world) then raise exception 'Aucun monde'; end if;
  if exists (select 1 from casino_cq_world where finished) then raise exception 'La saison est déjà terminée'; end if;
  if p_action = 'end' then
    perform casino_cq_tick();
    return casino_cq_finish();
  elsif p_action = 'date' then
    if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date de fin doit être dans le futur'; end if;
    update casino_cq_world set ends_at = p_ends_at where id = 1;
    return jsonb_build_object('ends_at', p_ends_at);
  end if;
  raise exception 'Action inconnue';
end $$;

create or replace function casino_admin_cq_info(p text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return jsonb_build_object('world', (select to_jsonb(w) from casino_cq_world w), 'conf', casino_cq_conf(),
    'players', (select count(*) from casino_cq_players), 'tiles', (select count(*) from casino_cq_tiles),
    'land', (select count(*) from casino_cq_tiles where terrain <> 'eau'),
    'alliances', (select count(*) from casino_cq_alliances),
    'ranking', (select coalesce(jsonb_agg(jsonb_build_object('pseudo', p.pseudo, 'score', s.score, 'tiles', s.tiles, 'wins', s.wins) order by s.score desc), '[]')
                  from casino_cq_scores() s join casino_players p on p.id = s.player_id),
    'seasons', (select coalesce(jsonb_agg(jsonb_build_object('season', season, 'ended_at', ended_at, 'top', results->0) order by season desc), '[]') from (select * from casino_cq_seasons order by season desc limit 10) z));
end $$;

-- droits
revoke all on function casino_cq_dist(int, int, int, int), casino_cq_conf(), casino_cq_hash(int, int, int), casino_cq_noise(double precision, double precision, int),
  casino_cq_generate(int, int, timestamptz), casino_cq_rates(uuid), casino_cq_cap(uuid), casino_cq_collect(uuid), casino_cq_pay(uuid, jsonb, numeric),
  casino_cq_n(jsonb, text), casino_cq_total(jsonb), casino_cq_add(jsonb, jsonb), casino_cq_keep(jsonb, double precision), casino_cq_power(jsonb, text),
  casino_cq_units_txt(jsonb), casino_cq_defense(casino_cq_tiles), casino_cq_pseudo(uuid), casino_cq_arrive(casino_cq_moves), casino_cq_tick(),
  casino_cq_need(text, boolean), casino_cq_mine(uuid, int, int), casino_cq_hexround(double precision, double precision), casino_cq_bump(),
  casino_cq_friend(uuid, uuid), casino_cq_coast(int, int), casino_cq_back(uuid, int, int, int, int, jsonb), casino_cq_scores(), casino_cq_finish()
  from public, anon, authenticated;
revoke all on function casino_cq_join(text), casino_cq_build(text, int, int, text), casino_cq_upgrade(text, int, int), casino_cq_demolish(text, int, int),
  casino_cq_train(text, int, int, text, int), casino_cq_send(text, int, int, int, int, jsonb, bigint), casino_cq_exchange(text, text, text, int), casino_cq_state(text, bigint),
  casino_cq_missile(text, int, int, int, int), casino_cq_alliance(text, text, jsonb),
  casino_admin_cq_new(text, int, timestamptz), casino_admin_cq_season(text, text, timestamptz), casino_admin_cq_info(text) from public;
grant execute on function casino_cq_join(text), casino_cq_build(text, int, int, text), casino_cq_upgrade(text, int, int), casino_cq_demolish(text, int, int),
  casino_cq_train(text, int, int, text, int), casino_cq_send(text, int, int, int, int, jsonb, bigint), casino_cq_exchange(text, text, text, int), casino_cq_state(text, bigint),
  casino_cq_missile(text, int, int, int, int), casino_cq_alliance(text, text, jsonb),
  casino_admin_cq_new(text, int, timestamptz), casino_admin_cq_season(text, text, timestamptz), casino_admin_cq_info(text) to anon, authenticated;
