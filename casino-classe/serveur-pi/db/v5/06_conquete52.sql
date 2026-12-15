-- ---------------------------------------------------------------- v5.2 / Conquête : saisons de 2 semaines
-- Complète 04_conquete.sql (rejoué avant lui) : les fonctions redéfinies ici remplacent les siennes.
--  · rythme : les bâtiments se construisent avec un délai, un chantier à la fois, niveaux 1 à 5 (jamais au-dessus du QG)
--  · arbre de recherche (8 technologies, 5 niveaux)
--  · camps de pillards (ils attaquent aussi) et trésors qui apparaissent sur la carte
--  · merveille au centre : points pour celui qui la tient, gros bonus pour l'alliance qui l'a gardée le plus longtemps
--  · brouillard de guerre et éclaireurs (espionnage)
--  · objectifs du jour, chat d'alliance, dons entre alliés et offres d'échange, général qui gagne de l'expérience

/* ------------------------------------------------------------------ tables */
alter table casino_cq_tiles add column if not exists build_until timestamptz;   -- chantier en cours
alter table casino_cq_tiles add column if not exists build_to int;               -- niveau visé par le chantier
alter table casino_cq_tiles add column if not exists treasure jsonb;             -- trésor à ramasser {or: 300}
alter table casino_cq_tiles add column if not exists loot jsonb;                 -- butin d'un camp de pillards
alter table casino_cq_tiles add column if not exists expires_at timestamptz;     -- fin du trésor

alter table casino_cq_players add column if not exists research_tech text;
alter table casino_cq_players add column if not exists research_until timestamptz;
alter table casino_cq_players add column if not exists gen_q int;               -- case du général (null : en route)
alter table casino_cq_players add column if not exists gen_r int;
alter table casino_cq_players add column if not exists gen_xp int not null default 0;
alter table casino_cq_players add column if not exists wonder_pts numeric not null default 0;
alter table casino_cq_players add column if not exists gift_day date;
alter table casino_cq_players add column if not exists gift_sent jsonb not null default '{}';
alter table casino_cq_players add column if not exists chat_at timestamptz;

alter table casino_cq_moves add column if not exists gen boolean not null default false;
alter table casino_cq_events add column if not exists private boolean not null default false;
alter table casino_cq_world add column if not exists wonder_at timestamptz;
alter table casino_cq_world add column if not exists spawn_at timestamptz;

create table if not exists casino_cq_research (
  player_id uuid not null references casino_players(id) on delete cascade,
  tech text not null,
  level int not null default 0,
  primary key (player_id, tech)
);
alter table casino_cq_research enable row level security;

create table if not exists casino_cq_intel (          -- cases espionnées : garnison visible jusqu'à « until »
  player_id uuid not null references casino_players(id) on delete cascade,
  q int not null, r int not null,
  until timestamptz not null,
  primary key (player_id, q, r)
);
alter table casino_cq_intel enable row level security;

create table if not exists casino_cq_wonder (         -- temps passé à tenir la merveille, par alliance (a12) ou joueur seul (p<uuid>)
  holder text primary key,
  alliance_id bigint,
  player_id uuid,
  secs numeric not null default 0
);
alter table casino_cq_wonder enable row level security;

create table if not exists casino_cq_daily (
  player_id uuid primary key references casino_players(id) on delete cascade,
  day date not null,
  quests jsonb not null,
  bonus boolean not null default false
);
alter table casino_cq_daily enable row level security;

create table if not exists casino_cq_chat (
  id bigserial primary key,
  alliance_id bigint not null references casino_cq_alliances(id) on delete cascade,
  player_id uuid references casino_players(id) on delete set null,
  at timestamptz not null default now(),
  text text not null,
  q int, r int                                         -- point signalé sur la carte
);
create index if not exists casino_cq_chat_al on casino_cq_chat(alliance_id, id);
alter table casino_cq_chat enable row level security;

create table if not exists casino_cq_offers (
  id bigserial primary key,
  seller uuid not null references casino_players(id) on delete cascade,
  give_res text not null, give_n int not null,
  want_res text not null, want_n int not null,
  at timestamptz not null default now()
);
alter table casino_cq_offers enable row level security;

-- une case qui change de propriétaire perd son chantier (un bâtiment pas encore fini disparaît)
create or replace function casino_cq_owner_chg() returns trigger language plpgsql as $$
begin
  if new.owner is distinct from old.owner and old.build_until is not null then
    if old.level = 0 then new.building := null; new.level := 0; end if;
    new.build_until := null; new.build_to := null;
  end if;
  return new;
end $$;
drop trigger if exists casino_cq_tiles_owner on casino_cq_tiles;
create trigger casino_cq_tiles_owner before update of owner on casino_cq_tiles for each row execute function casino_cq_owner_chg();

-- le général d'un nouveau joueur attend au quartier général
create or replace function casino_cq_player_new() returns trigger language plpgsql as $$
begin
  if new.gen_q is null then new.gen_q := new.hq_q; new.gen_r := new.hq_r; end if;
  return new;
end $$;
drop trigger if exists casino_cq_players_new on casino_cq_players;
create trigger casino_cq_players_new before insert on casino_cq_players for each row execute function casino_cq_player_new();
update casino_cq_players p set gen_q = hq_q, gen_r = hq_r
 where gen_q is null and not exists (select 1 from casino_cq_moves m where m.player_id = p.player_id and m.gen and not m.done);

/* ------------------------------------------------------------------ règles du jeu (valeurs par défaut, réglables par l'admin) */
create or replace function casino_cq_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select c || jsonb_build_object('speed', least(20, greatest(0.25, coalesce((c->>'speed')::numeric, 1))),
                                 'shield_hours', least(168, greatest(0, coalesce((c->>'shield_hours')::int, 24))),
                                 'storage', greatest(500, coalesce((c->>'storage')::int, 2000)),
                                 'max_level', 5)
  from (select jsonb_build_object(
    'enabled', true,
    'speed', 1,
    'shield_hours', 24,
    'season_days', 14,
    'units', '{
      "s": {"name": "Soldats",    "atk": 1,  "def": 1.3, "cost": {"or": 20},                   "train": 40,  "speed": 60, "range": 3, "from": "caserne"},
      "c": {"name": "Chars",      "atk": 6,  "def": 5,   "cost": {"acier": 30, "petrole": 12}, "train": 150, "speed": 40, "range": 4, "from": "usine"},
      "a": {"name": "Avions",     "atk": 5,  "def": 0,   "cost": {"acier": 25, "petrole": 35}, "train": 240, "speed": 14, "range": 7, "from": "aerodrome"},
      "b": {"name": "Bateaux",    "atk": 0,  "def": 0.5, "cost": {"or": 70, "acier": 50},      "train": 200, "speed": 30, "range": 8, "from": "port", "cap": 20},
      "e": {"name": "Éclaireurs", "atk": 0,  "def": 0,   "cost": {"or": 40},                   "train": 60,  "speed": 20, "range": 6, "from": "caserne"}
    }'::jsonb,
    'load', '{"s": 1, "c": 4}'::jsonb,
    'jetons', '{"port": 300, "laboratoire": 2000, "forteresse": 3000, "missiles": 5000}'::jsonb,
    'alliance_max', 5,
    'alliance_cost', 500,
    'rewards', '[5000, 3000, 2000, 1000, 500]'::jsonb,
    'participation', 100,
    'score', '{"tile": 10, "level": 15, "win": 20, "research": 15}'::jsonb,
    'up_cost', '[1, 2, 4, 7, 12]'::jsonb,       -- coût du niveau visé (× coût de base)
    'up_time', '[1, 2, 4, 8, 14]'::jsonb,       -- durée du niveau visé (× durée de base)
    'qg_cost', '{"or": 500, "acier": 200}'::jsonb,
    'tech_time', 40,                             -- minutes pour le niveau 1 d'une recherche
    'techs', '{
      "eco":   {"name": "Économie",        "cost": {"or": 300, "acier": 100}, "txt": "+6 % de production par niveau"},
      "arme":  {"name": "Armement",        "cost": {"acier": 200, "petrole": 100}, "txt": "+6 % d''attaque par niveau"},
      "fort":  {"name": "Fortifications",  "cost": {"or": 250, "acier": 150}, "txt": "+6 % de défense par niveau"},
      "logi":  {"name": "Logistique",      "cost": {"or": 200, "petrole": 150}, "txt": "+8 % de vitesse des troupes par niveau"},
      "forma": {"name": "Entraînement",    "cost": {"or": 300},               "txt": "−8 % de temps de formation par niveau"},
      "inge":  {"name": "Ingénierie",      "cost": {"or": 350, "acier": 150}, "txt": "−8 % de temps de construction par niveau, 2e chantier au niveau 3"},
      "rens":  {"name": "Renseignement",   "cost": {"or": 250},               "txt": "+1 case de vision tous les 2 niveaux, éclaireurs plus discrets"},
      "stock": {"name": "Entrepôts",       "cost": {"or": 200},               "txt": "+15 % de stockage par niveau"}
    }'::jsonb,
    'buildings', '{
      "qg":         {"name": "Quartier général", "cost": {}, "time": 60, "prod": {"or": [80, 110, 150, 200, 260]}, "def": 20, "defs": [20, 30, 45, 60, 80]},
      "mine":       {"name": "Mine d''or",       "cost": {"or": 120},                     "time": 8,   "prod": {"or": [60, 110, 170, 240, 320]}},
      "acierie":    {"name": "Aciérie",          "cost": {"or": 220},                     "time": 15,  "prod": {"acier": [35, 65, 100, 140, 190]}, "needs": "fer"},
      "raffinerie": {"name": "Raffinerie",       "cost": {"or": 220, "acier": 60},        "time": 20,  "prod": {"petrole": [30, 55, 85, 120, 160]}, "needs": "petrole"},
      "caserne":    {"name": "Caserne",          "cost": {"or": 150},                     "time": 10},
      "usine":      {"name": "Usine de chars",   "cost": {"or": 320, "acier": 120},       "time": 30},
      "aerodrome":  {"name": "Aérodrome",        "cost": {"or": 450, "acier": 220, "petrole": 120}, "time": 60},
      "tour":       {"name": "Tour de défense",  "cost": {"or": 140, "acier": 50},        "time": 15},
      "dca":        {"name": "Défense anti-aérienne", "cost": {"or": 160, "acier": 70},   "time": 20},
      "entrepot":   {"name": "Entrepôt",         "cost": {"or": 200},                     "time": 10},
      "comptoir":   {"name": "Comptoir de change", "cost": {"or": 500, "acier": 100},     "time": 45},
      "port":       {"name": "Port",             "cost": {"or": 160, "acier": 60},        "time": 30,  "coast": true, "rare": true},
      "laboratoire":{"name": "Laboratoire",      "cost": {"or": 600, "acier": 250},       "time": 120, "max": 1, "boost": [10, 15, 20, 25, 30], "rare": true},
      "forteresse": {"name": "Forteresse",       "cost": {"or": 450, "acier": 350},       "time": 180, "max": 2, "fort": [1, 1.3, 1.6, 1.9, 2.2], "rare": true},
      "missiles":   {"name": "Base de missiles", "cost": {"acier": 450, "petrole": 350},  "time": 240, "max": 1, "range": 10, "cooldown_h": [12, 10, 8, 7, 6], "kill": 0.6, "rare": true},
      "merveille":  {"name": "Merveille",        "cost": {}, "special": true},
      "camp":       {"name": "Camp de pillards", "cost": {}, "special": true}
    }'::jsonb,
    'storage', 2000,
    'exchange', '{"sell": {"or": 8, "acier": 4, "petrole": 4}, "buy": {"or": 4, "acier": 2, "petrole": 2}, "cap": 150}'::jsonb,
    'fog', true,
    'intel_hours', 6,
    'wonder', '{"guard": {"s": 160, "c": 25}, "pts_h": 12, "bonus_score": 600, "bonus_jetons": 1000}'::jsonb,
    'camps', '{"count": 4, "raid_chance": 0.35}'::jsonb,
    'treasures', '{"count": 3, "hours": 24}'::jsonb,
    'gift_cap', 1500,                            -- dons à un allié : par ressource et par jour
    'gift_tax', 10,                              -- % perdus en route
    'offers_max', 5
  ) || coalesce(casino_opt('conquete'), '{}') c) z $$;

/* ------------------------------------------------------------------ petits outils */
create or replace function casino_cq_tech(p uuid, k text) returns int language sql stable security definer set search_path to 'public' as $$
  select coalesce((select level from casino_cq_research where player_id = p and tech = k), 0) $$;

create or replace function casino_cq_genlvl(xp int) returns int language sql immutable as $$
  select count(*)::int from unnest(array[0, 50, 120, 220, 350, 520, 740, 1000, 1300, 1650]) t where t <= coalesce(xp, 0) $$;

-- valeur d'un tableau par niveau (le dernier élément si le tableau est plus court)
create or replace function casino_cq_at(a jsonb, lvl int) returns numeric language sql immutable as $$
  select case when jsonb_typeof(a) = 'array' and jsonb_array_length(a) > 0
              then (a->>(least(greatest(lvl, 1), jsonb_array_length(a)) - 1))::numeric
              when jsonb_typeof(a) = 'number' then a::text::numeric end $$;

create or replace function casino_cq_qglvl(p uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select coalesce((select t.level from casino_cq_tiles t join casino_cq_players c on c.hq_q = t.q and c.hq_r = t.r where c.player_id = p), 1) $$;

-- unités : les éclaireurs (e) s'ajoutent aux soldats, chars, avions et bateaux
create or replace function casino_cq_total(u jsonb) returns int language sql immutable as $$
  select casino_cq_n(u, 's') + casino_cq_n(u, 'c') + casino_cq_n(u, 'a') + casino_cq_n(u, 'b') + casino_cq_n(u, 'e') $$;
create or replace function casino_cq_add(a jsonb, b jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, casino_cq_n(a, k) + casino_cq_n(b, k)) filter (where casino_cq_n(a, k) + casino_cq_n(b, k) <> 0), '{}')
  from unnest(array['s', 'c', 'a', 'b', 'e']) k $$;
create or replace function casino_cq_keep(u jsonb, loss double precision) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, n) filter (where n > 0), '{}')
  from (select k, round(casino_cq_n(u, k) * (1 - least(1, greatest(0, loss))))::int n from unnest(array['s', 'c', 'a', 'b', 'e']) k) z $$;
create or replace function casino_cq_power(u jsonb, what text) returns double precision language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(casino_cq_n(u, k) * coalesce((casino_cq_conf()->'units'->k->>what)::double precision, 0)), 0) from unnest(array['s', 'c', 'a', 'b', 'e']) k $$;
create or replace function casino_cq_units_txt(u jsonb) returns text language sql immutable as $$
  select coalesce(nullif(concat_ws(', ', case when casino_cq_n(u, 's') > 0 then casino_cq_n(u, 's') || ' soldat' || case when casino_cq_n(u, 's') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'c') > 0 then casino_cq_n(u, 'c') || ' char' || case when casino_cq_n(u, 'c') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'a') > 0 then casino_cq_n(u, 'a') || ' avion' || case when casino_cq_n(u, 'a') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'b') > 0 then casino_cq_n(u, 'b') || ' bateau' || case when casino_cq_n(u, 'b') > 1 then 'x' else '' end end,
    case when casino_cq_n(u, 'e') > 0 then casino_cq_n(u, 'e') || ' éclaireur' || case when casino_cq_n(u, 'e') > 1 then 's' else '' end end), ''), 'personne') $$;

-- ajoute des ressources à un joueur (sans dépasser son stockage, sauf p_over)
create or replace function casino_cq_give(p uuid, r jsonb, p_over boolean default false) returns void language plpgsql security definer set search_path to 'public' as $$
declare me casino_cq_players := casino_cq_collect(p); cap int := casino_cq_cap(p); k text; v numeric;
begin
  if me.player_id is null then return; end if;
  for k in select jsonb_object_keys(coalesce(r, '{}')) loop
    continue when k not in ('or', 'acier', 'petrole');
    v := coalesce((me.res->>k)::numeric, 0) + coalesce((r->>k)::numeric, 0);
    if not p_over then v := least(v, greatest(cap, coalesce((me.res->>k)::numeric, 0))); end if;
    me.res := jsonb_set(me.res, array[k], to_jsonb(round(v, 2)));
  end loop;
  update casino_cq_players set res = me.res where player_id = p;
end $$;

create or replace function casino_cq_res_txt(r jsonb) returns text language sql immutable as $$
  select coalesce(nullif(concat_ws(', ', case when coalesce((r->>'or')::int, 0) > 0 then (r->>'or')::int || ' or' end,
    case when coalesce((r->>'acier')::int, 0) > 0 then (r->>'acier')::int || ' acier' end,
    case when coalesce((r->>'petrole')::int, 0) > 0 then (r->>'petrole')::int || ' pétrole' end), ''), 'rien') $$;

/* ------------------------------------------------------------------ ressources */
create or replace function casino_cq_rates(p_player uuid) returns jsonb language sql stable security definer set search_path to 'public' as $$
  with c as (select casino_cq_conf() conf),
  b as (select e.key res, casino_cq_at(e.value, t.level) v
          from casino_cq_tiles t, c, jsonb_each(c.conf->'buildings'->t.building->'prod') e
         where t.owner = p_player and t.building is not null and t.level > 0),
  k as (select (1 + coalesce((select max(casino_cq_at(c.conf->'buildings'->'laboratoire'->'boost', t.level)) from casino_cq_tiles t
                              where t.owner = p_player and t.building = 'laboratoire' and t.level > 0), 0) / 100)
             * (1 + .06 * casino_cq_tech(p_player, 'eco')) m from c)
  select jsonb_build_object('or', round(coalesce(sum(v) filter (where res = 'or'), 0) * (select m from k)),
                            'acier', round(coalesce(sum(v) filter (where res = 'acier'), 0) * (select m from k)),
                            'petrole', round(coalesce(sum(v) filter (where res = 'petrole'), 0) * (select m from k))) from b $$;

create or replace function casino_cq_cap(p_player uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select ((casino_cq_conf()->>'storage')::int * (1 + coalesce((select sum(level) from casino_cq_tiles where owner = p_player and building = 'entrepot'), 0))
          * (1 + .15 * casino_cq_tech(p_player, 'stock')))::int $$;

/* ------------------------------------------------------------------ objectifs du jour */
create or replace function casino_cq_daily_pool() returns jsonb language sql immutable as $$
  select '{
    "build":    {"txt": "Lance 2 chantiers",               "t": 2,  "r": {"or": 300}},
    "train":    {"txt": "Forme 40 unités",                 "t": 40, "r": {"acier": 150, "or": 100}},
    "win":      {"txt": "Gagne une bataille",              "t": 1,  "r": {"or": 400, "acier": 100}},
    "capture":  {"txt": "Prends 2 cases",                  "t": 2,  "r": {"or": 300, "petrole": 100}},
    "renfort":  {"txt": "Envoie des renforts à un allié",  "t": 1,  "r": {"or": 250, "acier": 80}},
    "spy":      {"txt": "Espionne une case",               "t": 1,  "r": {"or": 200, "petrole": 80}},
    "research": {"txt": "Lance une recherche",             "t": 1,  "r": {"acier": 200}},
    "tresor":   {"txt": "Ramasse un trésor",               "t": 1,  "r": {"petrole": 200}},
    "camp":     {"txt": "Détruis un camp de pillards",     "t": 1,  "r": {"or": 500, "acier": 200}},
    "gift":     {"txt": "Fais un don ou un échange",       "t": 1,  "r": {"or": 200}}
  }'::jsonb $$;

-- les 3 objectifs du jour du joueur (tirés au premier passage de la journée)
create or replace function casino_cq_daily_get(p uuid) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare d casino_cq_daily; pool jsonb := casino_cq_daily_pool(); qs jsonb; al boolean;
begin
  select * into d from casino_cq_daily where player_id = p;
  if d.player_id is not null and d.day = casino_today() then return to_jsonb(d); end if;
  al := exists (select 1 from casino_cq_players where player_id = p and alliance_id is not null);
  select jsonb_agg(jsonb_build_object('k', k, 'n', 0, 'c', false)) into qs
    from (select k from jsonb_object_keys(pool) k where al or k <> 'renfort' order by random() limit 3) z;
  insert into casino_cq_daily(player_id, day, quests, bonus) values (p, casino_today(), qs, false)
    on conflict (player_id) do update set day = excluded.day, quests = excluded.quests, bonus = false;
  select * into d from casino_cq_daily where player_id = p;
  return to_jsonb(d);
end $$;

create or replace function casino_cq_progress(p uuid, k text, n int default 1) returns void language plpgsql security definer set search_path to 'public' as $$
declare pool jsonb := casino_cq_daily_pool();
begin
  if p is null then return; end if;
  update casino_cq_daily set quests = (select jsonb_agg(case when x->>'k' = k
                                              then jsonb_set(x, '{n}', to_jsonb(least((pool->k->>'t')::int, (x->>'n')::int + n))) else x end order by o)
                                       from jsonb_array_elements(quests) with ordinality z(x, o))
   where player_id = p and day = casino_today();
end $$;

create or replace function casino_cq_daily_claim(p_token text, p_i int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); d jsonb; x jsonb; pool jsonb := casino_cq_daily_pool(); mult numeric; rw jsonb := '{}'; k text; row casino_cq_daily;
begin
  if not exists (select 1 from casino_cq_players where player_id = pl.id) then raise exception 'Rejoins d''abord la carte'; end if;
  d := casino_cq_daily_get(pl.id);
  x := d->'quests'->p_i;
  if x is null then raise exception 'Objectif introuvable'; end if;
  if (x->>'c')::boolean then raise exception 'Récompense déjà récupérée'; end if;
  if (x->>'n')::int < (pool->(x->>'k')->>'t')::int then raise exception 'Objectif pas encore atteint'; end if;
  mult := 1 + .5 * (casino_cq_qglvl(pl.id) - 1);                 -- les récompenses grandissent avec le QG
  for k in select jsonb_object_keys(pool->(x->>'k')->'r') loop rw := rw || jsonb_build_object(k, round((pool->(x->>'k')->'r'->>k)::numeric * mult)); end loop;
  perform casino_cq_give(pl.id, rw, true);
  update casino_cq_daily set quests = jsonb_set(quests, array[p_i::text, 'c'], 'true') where player_id = pl.id returning * into row;
  if not row.bonus and (select bool_and((q->>'c')::boolean) from jsonb_array_elements(row.quests) q) then
    perform casino_cq_give(pl.id, jsonb_build_object('or', round(300 * mult), 'acier', round(150 * mult), 'petrole', round(100 * mult)), true);
    update casino_cq_daily set bonus = true where player_id = pl.id;
    return jsonb_build_object('reward', rw, 'bonus', jsonb_build_object('or', round(300 * mult), 'acier', round(150 * mult), 'petrole', round(100 * mult)));
  end if;
  return jsonb_build_object('reward', rw);
end $$;

/* ------------------------------------------------------------------ brouillard de guerre */
-- cases que voit un joueur : autour de ses cases et de celles de son alliance, plus les cases espionnées
create or replace function casino_cq_vis(p uuid) returns table(q int, r int) language sql stable security definer set search_path to 'public' as $$
  with me as (select alliance_id al from casino_cq_players where player_id = p),
  own as (select t.q, t.r, 2 + coalesce(rs.level, 0) / 2 v
            from casino_cq_tiles t left join casino_cq_research rs on rs.player_id = t.owner and rs.tech = 'rens'
           where t.owner = p or t.owner in (select x.player_id from casino_cq_players x, me where me.al is not null and x.alliance_id = me.al))
  select distinct o.q + dq, o.r + dr from own o, generate_series(-4, 4) dq, generate_series(-4, 4) dr
   where (abs(dq) + abs(dr) + abs(dq + dr)) / 2 <= o.v
  union
  select i.q, i.r from casino_cq_intel i where i.player_id = p and i.until > now() $$;

/* ------------------------------------------------------------------ combats */
create or replace function casino_cq_defense(t casino_cq_tiles) returns double precision language sql stable security definer set search_path to 'public' as $$
  select (casino_cq_power(t.units - 'a' - 'e', 'def')
          + case when t.building = 'qg' then coalesce(casino_cq_at(casino_cq_conf()->'buildings'->'qg'->'defs', t.level), (casino_cq_conf()->'buildings'->'qg'->>'def')::numeric)
                 when t.building in ('merveille', 'camp') then 0
                 when t.building is not null and t.owner is not null then 3 * t.level else 0 end)
       * (1 + case t.terrain when 'montagne' then .5 when 'foret' then .25 else 0 end
            + case when t.building = 'tour' then .6 * t.level else 0 end
            + case when t.building = 'merveille' then 1 else 0 end
            + case when t.building = 'forteresse' and t.level > 0
                   then casino_cq_at(casino_cq_conf()->'buildings'->'forteresse'->'fort', t.level) else 0 end
            + coalesce((select max(case x.building when 'tour' then .15 * x.level else .3 end) from casino_cq_tiles x
                         where x.building in ('tour', 'forteresse') and x.level > 0 and x.owner = t.owner and t.owner is not null
                           and casino_cq_dist(x.q, x.r, t.q, t.r) = 1), 0))
       * (1 + .06 * casino_cq_tech(t.owner, 'fort'))
       * (1 + coalesce((select .04 * casino_cq_genlvl(g.gen_xp) from casino_cq_players g where g.player_id = t.owner and g.gen_q = t.q and g.gen_r = t.r), 0)) $$;

-- retour : la logistique accélère aussi le retour
create or replace function casino_cq_back(p uuid, p_fq int, p_fr int, p_tq int, p_tr int, u jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := casino_cq_conf(); spd int := 0; k text;
begin
  if casino_cq_total(u) = 0 or p is null then return; end if;
  foreach k in array array['s', 'c', 'a', 'b', 'e'] loop
    if casino_cq_n(u, k) > 0 and not (k in ('s', 'c') and casino_cq_n(u, 'b') > 0) then spd := greatest(spd, (c->'units'->k->>'speed')::int); end if;
  end loop;
  insert into casino_cq_moves(player_id, kind, fq, fr, tq, tr, units, arrive)
    values (p, 'retour', p_fq, p_fr, p_tq, p_tr, u,
            now() + make_interval(secs => casino_cq_dist(p_fq, p_fr, p_tq, p_tr) * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(p, 'logi'))));
end $$;

-- règle l'arrivée d'une troupe et renvoie ce qui s'est passé :
-- merge, renfort, claim, spy, spyfail, raid, pillage, capture, defeat, pillards, null (rien)
create or replace function casino_cq_resolve(m casino_cq_moves) returns text language plpgsql security definer set search_path to 'public' as $$
declare t casino_cq_tiles; parts casino_cq_moves[]; j casino_cq_moves; att jsonb; tot jsonb := '{}'; a double precision := 0; d double precision; air boolean; dca int;
        loss double precision; foe uuid; who text; loot jsonb := '{}'; k text; v numeric; fme casino_cq_players; me casino_cq_players; pw double precision; share double precision;
        boats jsonb; jp double precision; ch double precision; c jsonb := casino_cq_conf(); sh timestamptz;
begin
  update casino_cq_moves set done = true where id = m.id and not done;
  if not found then return null; end if;
  select * into t from casino_cq_tiles where q = m.tq and r = m.tr for update;
  if t.q is null then return null; end if;

  -- pillards (troupes sans joueur) : ils abîment la garnison et volent un peu, puis disparaissent
  if m.player_id is null then
    if t.owner is null then return null; end if;
    select shield_until into sh from casino_cq_players where player_id = t.owner;
    if sh > now() then return null; end if;
    a := casino_cq_power(m.units, 'atk') * (0.9 + random() * 0.2); d := casino_cq_defense(t);
    if a > d then
      loss := least(.6, a / greatest(a + d, 1));
      update casino_cq_tiles set units = casino_cq_keep(units, loss) where q = t.q and r = t.r;
      fme := casino_cq_collect(t.owner);
      foreach k in array array['or', 'acier', 'petrole'] loop
        v := least(300, floor(coalesce((fme.res->>k)::numeric, 0) * .05));
        loot := loot || jsonb_build_object(k, v);
        fme.res := jsonb_set(fme.res, array[k], to_jsonb(coalesce((fme.res->>k)::numeric, 0) - v));
      end loop;
      update casino_cq_players set res = fme.res where player_id = t.owner;
      insert into casino_cq_events(kind, q, r, fq, fr, players, text) values ('pillards', t.q, t.r, m.fq, m.fr, array[t.owner],
        format('Des pillards ont attaqué une case de %s : %s %% de la garnison perdue, %s volés.', casino_cq_pseudo(t.owner), round(loss * 100), casino_cq_res_txt(loot)));
    else
      update casino_cq_tiles set units = casino_cq_keep(units, power(a / greatest(d, .01), 1.5) * .5) where q = t.q and r = t.r;
      insert into casino_cq_events(kind, q, r, fq, fr, players, text) values ('defense', t.q, t.r, m.fq, m.fr, array[t.owner],
        format('%s a repoussé une attaque de pillards.', casino_cq_pseudo(t.owner)));
      perform casino_cq_progress(t.owner, 'win');
    end if;
    return 'pillards';
  end if;

  boats := case when casino_cq_n(m.units, 'b') > 0 then jsonb_build_object('b', casino_cq_n(m.units, 'b')) else '{}' end;
  att := m.units - 'b';
  -- retour, ou arrivée sur une de ses cases : les troupes s'ajoutent
  if m.kind = 'retour' or t.owner = m.player_id then
    if t.owner = m.player_id then update casino_cq_tiles set units = casino_cq_add(units, m.units) where q = t.q and r = t.r; end if;
    update casino_cq_moves set grp = null where grp = m.id and not done;
    return 'merge';
  end if;
  who := casino_cq_pseudo(m.player_id);
  -- case d'un allié : renfort
  if casino_cq_friend(t.owner, m.player_id) then
    update casino_cq_tiles set units = casino_cq_add(units, att) where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    update casino_cq_moves set grp = null where grp = m.id and not done;
    if casino_cq_total(att) > 0 then
      insert into casino_cq_events(kind, q, r, players, text) values ('renfort', t.q, t.r, array[m.player_id, t.owner],
        format('%s envoie des renforts à %s (%s).', who, casino_cq_pseudo(t.owner), casino_cq_units_txt(att)));
    end if;
    return 'renfort';
  end if;
  foe := t.owner;
  -- éclaireurs seuls : espionnage
  if casino_cq_total(att - 'e') = 0 and casino_cq_n(att, 'e') > 0 then
    ch := .75 + .05 * casino_cq_tech(m.player_id, 'rens') - .05 * casino_cq_tech(foe, 'rens') - case when casino_cq_n(t.units, 'e') > 0 then .15 else 0 end;
    ch := least(.95, greatest(.1, ch));
    if random() < ch then
      insert into casino_cq_intel(player_id, q, r, until)
        select m.player_id, x.q, x.r, now() + make_interval(hours => coalesce((c->>'intel_hours')::int, 6))
          from casino_cq_tiles x where casino_cq_dist(x.q, x.r, t.q, t.r) <= 1
        on conflict (player_id, q, r) do update set until = excluded.until;
      perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, m.units);
      insert into casino_cq_events(kind, q, r, players, private, text) values ('espion', t.q, t.r, array[m.player_id], true,
        format('Tes éclaireurs ont repéré %s : %s.', case when foe is null then 'un camp de bandits' else 'une case de ' || casino_cq_pseudo(foe) end, casino_cq_units_txt(t.units)));
      perform casino_cq_progress(m.player_id, 'spy');
      return 'spy';
    end if;
    update casino_cq_moves set grp = null where grp = m.id and not done;
    insert into casino_cq_events(kind, q, r, players, private, text) values ('espion', t.q, t.r, array_remove(array[m.player_id, foe], null), true,
      format('Les éclaireurs de %s ont été repérés et capturés%s.', who, case when foe is null then ' par les bandits' else ' par ' || casino_cq_pseudo(foe) end));
    return 'spyfail';
  end if;
  att := att - 'e';
  -- case vide et neutre : on la prend
  if foe is null and casino_cq_total(t.units) = 0 and casino_cq_total(att) > 0 and t.building is distinct from 'camp' and t.building is distinct from 'merveille' then
    update casino_cq_tiles set owner = m.player_id, units = casino_cq_add(att, m.units - 'b' - 's' - 'c' - 'a') where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    update casino_cq_moves set grp = null where grp = m.id and not done;
    return 'claim';
  end if;
  -- combat : l'attaque et ceux qui l'ont rejointe ; armement et général augmentent la force de chacun
  select array_agg(x order by x.id) into parts from casino_cq_moves x where x.grp = m.id and not x.done;
  update casino_cq_moves set done = true where grp = m.id and not done;
  parts := array[m] || coalesce(parts, '{}');
  foreach j in array parts loop
    tot := casino_cq_add(tot, j.units - 'b' - 'e');
    jp := casino_cq_power(j.units - 'b' - 'e', 'atk') * (1 + .06 * casino_cq_tech(j.player_id, 'arme'))
          * (1 + case when j.gen then .04 * casino_cq_genlvl((select gen_xp from casino_cq_players where player_id = j.player_id)) else 0 end);
    a := a + jp;
  end loop;
  if array_length(parts, 1) > 1 then
    who := (select string_agg(distinct casino_cq_pseudo(x.player_id), ', ') from unnest(parts) x);
  end if;
  air := casino_cq_total(tot - 'a') = 0;
  d := casino_cq_defense(t);
  if air then
    dca := coalesce((select max(level) from casino_cq_tiles x where x.building = 'dca' and x.owner = foe and foe is not null and casino_cq_dist(x.q, x.r, t.q, t.r) <= 2), 0);
    loss := least(.7, a / greatest(d + a, 1));
    update casino_cq_tiles set units = casino_cq_keep(units, loss) where q = t.q and r = t.r;
    foreach j in array parts loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b' - 'e', least(.8, .1 + .25 * dca)), j.units - 's' - 'c' - 'a'));
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('raid', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
      format('Raid aérien de %s sur %s : %s %% de la garnison détruite%s.', who, casino_cq_pseudo(foe), round(loss * 100),
             case when dca > 0 then ', la DCA a riposté' else '' end));
    return 'raid';
  end if;
  pw := a;
  a := a * (0.9 + random() * 0.2);
  if a > d then
    loss := power(d / a, 1.5);
    update casino_cq_players set wins = wins + 1 where player_id in (select x.player_id from unnest(parts) x) and foe is not null;
    foreach j in array parts loop perform casino_cq_progress(j.player_id, 'win'); end loop;
    if t.building = 'qg' then
      fme := casino_cq_collect(foe);
      foreach k in array array['or', 'acier', 'petrole'] loop
        v := floor(coalesce((fme.res->>k)::numeric, 0) * .25);
        loot := loot || jsonb_build_object(k, v);
        fme.res := jsonb_set(fme.res, array[k], to_jsonb(coalesce((fme.res->>k)::numeric, 0) - v));
      end loop;
      update casino_cq_players set res = fme.res where player_id = foe;
      foreach j in array parts loop
        share := casino_cq_power(j.units - 'b' - 'e', 'atk') / greatest(casino_cq_power(tot, 'atk'), .01);
        perform casino_cq_give(j.player_id, jsonb_build_object('or', floor((loot->>'or')::numeric * share), 'acier', floor((loot->>'acier')::numeric * share),
                                                                'petrole', floor((loot->>'petrole')::numeric * share)), true);
        perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b' - 'e', loss), j.units - 's' - 'c' - 'a'));
      end loop;
      update casino_cq_tiles set units = '{}' where q = t.q and r = t.r;
      insert into casino_cq_events(kind, q, r, players, text) values ('pillage', t.q, t.r, array(select distinct x.player_id from unnest(parts) x) || foe,
        format('%s %s pillé le quartier général de %s : %s or, %s acier, %s pétrole.', who, case when array_length(parts, 1) > 1 then 'ont' else 'a' end,
               casino_cq_pseudo(foe), loot->>'or', loot->>'acier', loot->>'petrole'));
      return 'pillage';
    end if;
    update casino_cq_tiles set owner = m.player_id, units = casino_cq_keep(m.units - 'b' - 'e', loss),
      level = case when building in ('merveille', 'camp') then level when building is not null then greatest(1, level - 1) else 0 end where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    foreach j in array parts[2:] loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b' - 'e', loss), j.units - 's' - 'c' - 'a'));
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('capture', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
      format('%s %s pris %s%s.', who, case when array_length(parts, 1) > 1 then 'ont' else 'a' end,
             case when t.building = 'merveille' then 'la merveille' when t.building = 'camp' then 'un camp de pillards'
                  when foe is null then 'une case aux bandits' else 'une case à ' || casino_cq_pseudo(foe) end,
             case when t.building is not null and t.building not in ('merveille', 'camp') then ' (' || (c->'buildings'->t.building->>'name') || ' compris)'
                  when t.building = 'merveille' and foe is not null then ' à ' || casino_cq_pseudo(foe) else '' end));
    foreach j in array parts loop perform casino_cq_progress(j.player_id, 'capture'); end loop;
    return 'capture';
  end if;
  update casino_cq_tiles set units = casino_cq_keep(units, power(a / greatest(d, .01), 1.5)) where q = t.q and r = t.r;
  if foe is not null then update casino_cq_players set wins = wins + 1 where player_id = foe; perform casino_cq_progress(foe, 'win'); end if;
  foreach j in array parts loop
    perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, j.units - 's' - 'c' - 'a' - 'e');
  end loop;
  insert into casino_cq_events(kind, q, r, players, text) values ('defense', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
    format('%s repoussé l''attaque de %s (%s).', case when foe is null then 'Les bandits ont' else casino_cq_pseudo(foe) || ' a' end, who, casino_cq_units_txt(tot)));
  return 'defeat';
end $$;

-- arrivée d'une troupe : combat (casino_cq_resolve), puis trésor, camp détruit, général et objectifs
create or replace function casino_cq_arrive(m casino_cq_moves) returns void language plpgsql security definer set search_path to 'public' as $$
declare t0 casino_cq_tiles; t1 casino_cq_tiles; o text; g casino_cq_moves; hq record; xp int; dg casino_cq_players;
begin
  select * into t0 from casino_cq_tiles where q = m.tq and r = m.tr;
  o := casino_cq_resolve(m);
  if o is null or m.player_id is null then return; end if;
  select * into t1 from casino_cq_tiles where q = m.tq and r = m.tr;
  -- trésor : ramassé par celui qui arrive sur une case de son camp
  if t1.treasure is not null and m.kind = 'aller' and o in ('merge', 'claim', 'capture', 'renfort') then
    perform casino_cq_give(m.player_id, t1.treasure, true);
    update casino_cq_tiles set treasure = null, expires_at = null where q = t1.q and r = t1.r;
    insert into casino_cq_events(kind, q, r, players, text) values ('tresor', t1.q, t1.r, array[m.player_id],
      format('%s a trouvé %s : %s.', casino_cq_pseudo(m.player_id), case when t1.terrain = 'sable' then 'une épave' else 'un trésor' end, casino_cq_res_txt(t1.treasure)));
    perform casino_cq_progress(m.player_id, 'tresor');
  end if;
  -- camp de pillards pris : son butin, puis il disparaît
  if o = 'capture' and t0.building = 'camp' then
    perform casino_cq_give(m.player_id, t0.loot, true);
    update casino_cq_tiles set building = null, level = 0, loot = null where q = t1.q and r = t1.r;
    insert into casino_cq_events(kind, q, r, players, text) values ('camp', t1.q, t1.r, array[m.player_id],
      format('%s a détruit un camp de pillards et récupère son butin : %s.', casino_cq_pseudo(m.player_id), casino_cq_res_txt(t0.loot)));
    perform casino_cq_progress(m.player_id, 'camp');
  end if;
  if o = 'renfort' then perform casino_cq_progress(m.player_id, 'renfort'); end if;
  -- général du défenseur : chassé de la case prise, ou récompensé s'il a tenu
  if t0.owner is not null and o in ('capture', 'defeat') then
    select * into dg from casino_cq_players where player_id = t0.owner and gen_q = t0.q and gen_r = t0.r;
    if dg.player_id is not null then
      if o = 'capture' then update casino_cq_players set gen_q = hq_q, gen_r = hq_r where player_id = dg.player_id;
      else update casino_cq_players set gen_xp = gen_xp + 20 where player_id = dg.player_id; end if;
    end if;
  end if;
  -- généraux de l'attaque : expérience, puis ils restent sur la case prise ou rentrent
  for g in select * from casino_cq_moves where (id = m.id or (grp = m.id and done)) and gen loop
    xp := case o when 'capture' then 30 when 'pillage' then 30 when 'raid' then 10 when 'defeat' then 8 else 0 end;
    if (o in ('capture', 'merge', 'claim') and g.id = m.id) then
      update casino_cq_players set gen_q = t1.q, gen_r = t1.r, gen_xp = gen_xp + xp where player_id = g.player_id and t1.owner = g.player_id;
      if found then continue; end if;
    end if;
    select q, r into hq from casino_cq_tiles where q = g.fq and r = g.fr and owner = g.player_id;
    if hq.q is null then select hq_q q, hq_r r into hq from casino_cq_players where player_id = g.player_id; end if;
    update casino_cq_players set gen_q = hq.q, gen_r = hq.r, gen_xp = gen_xp + xp where player_id = g.player_id;
  end loop;
end $$;

/* ------------------------------------------------------------------ score, merveille, apparitions */
create or replace function casino_cq_scores() returns table(player_id uuid, tiles int, levels int, wins int, score int) language sql stable security definer set search_path to 'public' as $$
  select c.player_id, coalesce(t.n, 0)::int, coalesce(t.lv, 0)::int, c.wins,
         (coalesce(t.n, 0) * coalesce((s->>'tile')::numeric, 10) + coalesce(t.lv, 0) * coalesce((s->>'level')::numeric, 15) + c.wins * coalesce((s->>'win')::numeric, 20)
          + coalesce(rs.n, 0) * coalesce((s->>'research')::numeric, 15) + c.wonder_pts)::int
  from casino_cq_players c
  cross join (select casino_cq_conf()->'score' s) z
  left join (select owner, count(*) n, sum(level) filter (where building is not null and building not in ('merveille', 'camp')) lv
               from casino_cq_tiles where owner is not null group by owner) t on t.owner = c.player_id
  left join (select r.player_id, sum(r.level) n from casino_cq_research r group by r.player_id) rs on rs.player_id = c.player_id $$;

-- place la merveille sur la case de terre la plus proche du centre, gardée par une grosse armée neutre
create or replace function casino_cq_place_wonder() returns void language plpgsql security definer set search_path to 'public' as $$
declare t casino_cq_tiles;
begin
  if exists (select 1 from casino_cq_tiles where building = 'merveille') then return; end if;
  select * into t from casino_cq_tiles where terrain in ('plaine', 'foret', 'sable') and owner is null and building is null
   order by casino_cq_dist(q, r, 0, 0), random() limit 1;
  if t.q is null then return; end if;
  update casino_cq_tiles set building = 'merveille', level = 1, deposit = null, treasure = null,
         units = casino_cq_add('{}', coalesce(casino_cq_conf()->'wonder'->'guard', '{"s": 160, "c": 25}'))
   where q = t.q and r = t.r;
  update casino_cq_world set wonder_at = now() where id = 1;
end $$;

-- toutes les heures : nouveaux camps de pillards et trésors, trésors expirés, raids des camps
create or replace function casino_cq_spawn() returns void language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world; c jsonb := casino_cq_conf(); dy numeric; n int; i int; t casino_cq_tiles; lv int; cp casino_cq_tiles; tg casino_cq_tiles; u jsonb; res text; amt int;
begin
  select * into w from casino_cq_world where id = 1 for update;
  if w.id is null or w.finished then return; end if;
  update casino_cq_world set spawn_at = now() where id = 1;
  update casino_cq_tiles set treasure = null, expires_at = null where treasure is not null and expires_at <= now();
  dy := extract(epoch from now() - w.started_at) / 86400;
  -- camps : plus forts au fil de la saison
  n := coalesce((c->'camps'->>'count')::int, 4) + (select count(*) from casino_cq_players)::int / 4 - (select count(*) from casino_cq_tiles where building = 'camp')::int;
  for i in 1..greatest(n, 0) loop
    select x.* into t from casino_cq_tiles x
     where x.terrain <> 'eau' and x.owner is null and x.building is null and x.deposit is null and casino_cq_total(x.units) = 0 and x.treasure is null
       and not exists (select 1 from casino_cq_tiles y where y.owner is not null and casino_cq_dist(x.q, x.r, y.q, y.r) <= 3)
     order by random() limit 1;
    exit when t.q is null;
    lv := least(3, 1 + floor(dy / 4)::int + case when random() < .3 then 1 else 0 end);
    u := casino_cq_add('{}', jsonb_build_object('s', round((12 + 10 * lv) * (1 + dy / 5)), 'c', case when lv >= 2 then round(2 * lv * (1 + dy / 6)) else 0 end));
    update casino_cq_tiles set building = 'camp', level = lv, units = u,
           loot = jsonb_build_object('or', 300 * lv + round(dy * 40), 'acier', 120 * lv + round(dy * 15), 'petrole', 80 * lv + round(dy * 10))
     where q = t.q and r = t.r;
  end loop;
  -- raids : un camp attaque parfois la case de joueur la plus proche (pas un QG, pas un joueur protégé)
  for cp in select * from casino_cq_tiles where building = 'camp' loop
    continue when random() > coalesce((c->'camps'->>'raid_chance')::numeric, .35);
    select x.* into tg from casino_cq_tiles x join casino_cq_players p on p.player_id = x.owner
     where x.building is distinct from 'qg' and x.building is distinct from 'merveille' and (p.shield_until is null or p.shield_until < now())
       and casino_cq_dist(x.q, x.r, cp.q, cp.r) <= 5
     order by casino_cq_dist(x.q, x.r, cp.q, cp.r), random() limit 1;
    continue when tg.q is null;
    u := casino_cq_keep(cp.units - 'c', .6);
    continue when casino_cq_total(u) < 3;
    update casino_cq_tiles set units = casino_cq_add(units, (select jsonb_object_agg(key, -(value::int)) from jsonb_each_text(u))) where q = cp.q and r = cp.r;
    insert into casino_cq_moves(player_id, fq, fr, tq, tr, units, arrive)
      values (null, cp.q, cp.r, tg.q, tg.r, u, now() + make_interval(secs => casino_cq_dist(cp.q, cp.r, tg.q, tg.r) * 60 / (c->>'speed')::numeric));
  end loop;
  -- trésors (épaves sur les plages)
  n := coalesce((c->'treasures'->>'count')::int, 3) + (select count(*) from casino_cq_players)::int / 5 - (select count(*) from casino_cq_tiles where treasure is not null)::int;
  for i in 1..greatest(n, 0) loop
    select x.* into t from casino_cq_tiles x
     where x.terrain <> 'eau' and x.owner is null and x.building is null and casino_cq_total(x.units) = 0 and x.treasure is null
     order by random() limit 1;
    exit when t.q is null;
    res := (array['or', 'or', 'acier', 'petrole'])[1 + floor(random() * 4)::int];
    amt := round((200 + random() * 400) * case res when 'or' then 1 else .6 end * (1 + dy / 7));
    update casino_cq_tiles set treasure = jsonb_build_object(res, amt),
           expires_at = now() + make_interval(hours => coalesce((c->'treasures'->>'hours')::int, 24))
     where q = t.q and r = t.r;
  end loop;
end $$;

-- fin de saison : bonus de la merveille, classement figé et récompenses
create or replace function casino_cq_finish() returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world; c jsonb := casino_cq_conf(); res jsonb := '[]'; x record; i int := 0; gift int; wb casino_cq_wonder; keepers uuid[] := '{}'; wname text;
begin
  select * into w from casino_cq_world where id = 1 for update;
  if w.id is null or w.finished then return null; end if;
  select * into wb from casino_cq_wonder order by secs desc limit 1;
  if wb.holder is not null and wb.secs > 0 then
    keepers := array(select player_id from casino_cq_players where (wb.alliance_id is not null and alliance_id = wb.alliance_id) or player_id = wb.player_id);
    update casino_cq_players set wonder_pts = wonder_pts + coalesce((c->'wonder'->>'bonus_score')::numeric, 600) where player_id = any(keepers);
    wname := coalesce((select 'l''alliance ' || name from casino_cq_alliances where id = wb.alliance_id), casino_cq_pseudo(wb.player_id));
  end if;
  for x in select s.*, p.pseudo from casino_cq_scores() s join casino_players p on p.id = s.player_id order by s.score desc, s.tiles desc, p.pseudo loop
    i := i + 1;
    gift := coalesce((c->'rewards'->>(i - 1))::int, 0) + coalesce((c->>'participation')::int, 0)
            + case when x.player_id = any(keepers) then coalesce((c->'wonder'->>'bonus_jetons')::int, 0) else 0 end;
    if gift > 0 then perform casino_add(x.player_id, gift, 'conquete', format('Conquête : fin de la saison %s (%s%s)', w.season, i, case when i = 1 then 'er' else 'e' end)); end if;
    res := res || jsonb_build_object('rank', i, 'id', x.player_id, 'pseudo', x.pseudo, 'score', x.score, 'tiles', x.tiles, 'wins', x.wins, 'reward', gift,
                                     'wonder', x.player_id = any(keepers));
  end loop;
  update casino_cq_world set finished = true, ends_at = least(coalesce(ends_at, now()), now()) where id = 1;
  insert into casino_cq_seasons(season, ended_at, results) values (w.season, now(), res)
    on conflict (season) do update set ended_at = excluded.ended_at, results = excluded.results;
  delete from casino_cq_moves where not done; delete from casino_cq_train where not done; delete from casino_cq_invites; delete from casino_cq_offers;
  update casino_cq_tiles set build_until = null, build_to = null where build_until is not null;
  update casino_cq_players set research_tech = null, research_until = null where research_until is not null;
  insert into casino_cq_events(kind, players, text) values ('info', '{}',
    format('Fin de la saison %s ! %s%s', w.season, coalesce('Victoire de ' || (res->0->>'pseudo') || '.', 'Personne n''a joué.'),
           case when wname is not null then ' La merveille revient à ' || wname || '.' else '' end));
  return res;
end $$;

-- fait avancer le monde : entraînements, chantiers, recherches, arrivées, merveille, apparitions, fin de saison
create or replace function casino_cq_tick() returns void language plpgsql security definer set search_path to 'public' as $$
declare m casino_cq_moves; tr casino_cq_train; w casino_cq_world; x record; secs numeric; ho uuid; al bigint; c jsonb;
begin
  if not pg_try_advisory_xact_lock(424242) then return; end if;
  select * into w from casino_cq_world where id = 1;
  if w.id is null or w.finished then return; end if;
  for tr in select * from casino_cq_train where not done and ready_at <= now() order by ready_at, id loop
    update casino_cq_train set done = true where id = tr.id;
    update casino_cq_tiles set units = casino_cq_add(units, jsonb_build_object(tr.unit, tr.n)) where q = tr.q and r = tr.r and owner = tr.player_id;
  end loop;
  -- chantiers terminés
  for x in update casino_cq_tiles set level = build_to, build_until = null, build_to = null
            where build_until is not null and build_until <= now() returning owner, building, level, q, r loop
    insert into casino_cq_events(kind, q, r, players, private, text) values ('chantier', x.q, x.r, array[x.owner], true,
      format('Chantier terminé : %s niveau %s.', (casino_cq_conf()->'buildings'->x.building->>'name'), x.level));
  end loop;
  -- recherches terminées
  for x in select player_id, research_tech from casino_cq_players where research_until is not null and research_until <= now() loop
    insert into casino_cq_research(player_id, tech, level) values (x.player_id, x.research_tech, 1)
      on conflict (player_id, tech) do update set level = casino_cq_research.level + 1;
    update casino_cq_players set research_tech = null, research_until = null where player_id = x.player_id;
    insert into casino_cq_events(kind, players, private, text) values ('recherche', array[x.player_id], true,
      format('Recherche terminée : %s niveau %s.', casino_cq_conf()->'techs'->x.research_tech->>'name', casino_cq_tech(x.player_id, x.research_tech)));
  end loop;
  for m in select * from casino_cq_moves where not done and arrive <= now() order by arrive, id loop
    perform casino_cq_arrive(m);
  end loop;
  -- merveille : points pour celui qui la tient
  if w.wonder_at is null then update casino_cq_world set wonder_at = now() where id = 1;
  else
    secs := extract(epoch from now() - w.wonder_at);
    if secs >= 30 then
      select owner into ho from casino_cq_tiles where building = 'merveille' limit 1;
      if ho is not null then
        c := casino_cq_conf();
        update casino_cq_players set wonder_pts = wonder_pts + secs / 3600 * coalesce((c->'wonder'->>'pts_h')::numeric, 12) where player_id = ho returning alliance_id into al;
        insert into casino_cq_wonder(holder, alliance_id, player_id, secs)
          values (coalesce('a' || al, 'p' || ho), al, case when al is null then ho end, secs)
          on conflict (holder) do update set secs = casino_cq_wonder.secs + excluded.secs;
      end if;
      update casino_cq_world set wonder_at = now() where id = 1;
    end if;
  end if;
  if w.spawn_at is null or w.spawn_at < now() - interval '1 hour' then perform casino_cq_spawn(); end if;
  if exists (select 1 from casino_cq_world where ends_at <= now()) then perform casino_cq_finish(); end if;
end $$;

/* ------------------------------------------------------------------ monde */
drop function if exists casino_cq_generate(int, int, timestamptz);
create or replace function casino_cq_generate(p_radius int, p_seed int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
declare q int; r int; x double precision; y double precision; h double precision; d double precision; t text; dep text; u jsonb; k double precision;
begin
  delete from casino_cq_moves; delete from casino_cq_train; delete from casino_cq_events; delete from casino_cq_invites;
  delete from casino_cq_offers; delete from casino_cq_intel; delete from casino_cq_wonder; delete from casino_cq_research; delete from casino_cq_daily;
  delete from casino_cq_chat;
  delete from casino_cq_players; delete from casino_cq_alliances; delete from casino_cq_tiles;
  insert into casino_cq_world(id, seed, radius, ends_at) values (1, p_seed, p_radius, p_ends_at)
    on conflict (id) do update set seed = excluded.seed, radius = excluded.radius, season = casino_cq_world.season + 1, started_at = now(),
                                   ends_at = excluded.ends_at, finished = false, wonder_at = now(), spawn_at = null;
  for q in -p_radius..p_radius loop
    for r in greatest(-p_radius, -q - p_radius)..least(p_radius, -q + p_radius) loop
      x := q + r / 2.0; y := r * 0.866;
      h := casino_cq_noise(x / 5.5, y / 5.5, p_seed) * .55 + casino_cq_noise(x / 2.6, y / 2.6, p_seed + 7) * .3 + casino_cq_noise(x / 1.2, y / 1.2, p_seed + 13) * .15;
      d := casino_cq_dist(0, 0, q, r)::double precision / p_radius;
      h := h + .28 - d * d * .75;
      t := case when h < .30 then 'eau' when h < .34 then 'sable' when h < .58 then 'plaine' when h < .79 then 'foret' else 'montagne' end;
      k := casino_cq_hash(q, r, p_seed + 99); dep := null; u := '{}';
      if t <> 'eau' and k < .11 then
        dep := case when t = 'montagne' or (t = 'foret' and k < .05) then 'fer' when t = 'sable' or k < .04 then 'petrole' else 'or' end;
        u := jsonb_build_object('s', 4 + floor(casino_cq_hash(q, r, p_seed + 5) * 9)::int);
      end if;
      insert into casino_cq_tiles(q, r, terrain, h, deposit, units) values (q, r, t, greatest(h, .24), dep, u);
    end loop;
  end loop;
  perform casino_cq_place_wonder();
end $$;

/* ------------------------------------------------------------------ actions : chantiers */
create or replace function casino_cq_slot(p uuid) returns void language plpgsql security definer set search_path to 'public' as $$
declare n int := 1 + case when casino_cq_tech(p, 'inge') >= 3 then 1 else 0 end;
begin
  if (select count(*) from casino_cq_tiles where owner = p and build_until is not null) >= n then
    raise exception '%', case when n = 1 then 'Un chantier est déjà en cours : attends qu''il se termine (Ingénierie niveau 3 : deux chantiers en même temps)'
                              else 'Tes deux chantiers sont occupés : attends qu''un se termine' end;
  end if;
end $$;

create or replace function casino_cq_btime(p uuid, b text, lvl int) returns interval language sql stable security definer set search_path to 'public' as $$
  select make_interval(secs => coalesce((c->'buildings'->b->>'time')::numeric, 10) * 60 * coalesce(casino_cq_at(c->'up_time', lvl), 1)
                               * (1 - .08 * casino_cq_tech(p, 'inge')) / (c->>'speed')::numeric)
  from (select casino_cq_conf() c) z $$;

create or replace function casino_cq_build(p_token text, p_q int, p_r int, p_building text) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); b jsonb := casino_cq_conf()->'buildings'->p_building;
        jt int := coalesce((casino_cq_conf()->'jetons'->>p_building)::int, 0);
begin
  if b is null or p_building = 'qg' or (b->>'special')::boolean then raise exception 'Bâtiment inconnu'; end if;
  if t.building is not null then raise exception 'Il y a déjà un bâtiment ici'; end if;
  if t.terrain = 'eau' then raise exception 'On ne construit pas sur l''eau'; end if;
  if b ? 'needs' and t.deposit is distinct from b->>'needs' then
    raise exception 'Il faut un gisement de % sur la case', case b->>'needs' when 'fer' then 'fer' else 'pétrole' end; end if;
  if p_building = 'comptoir' and exists (select 1 from casino_cq_tiles where owner = pl.id and building = 'comptoir') then
    raise exception 'Tu as déjà un comptoir de change'; end if;
  if (b->>'coast')::boolean and not casino_cq_coast(p_q, p_r) then raise exception 'Un port se construit au bord de l''eau'; end if;
  if b ? 'max' and (select count(*) from casino_cq_tiles where owner = pl.id and building = p_building) >= (b->>'max')::int then
    raise exception 'Tu as déjà % % (maximum)', (b->>'max'), lower(b->>'name'); end if;
  perform casino_cq_slot(pl.id);
  if jt > 0 and pl.coins < jt then raise exception 'Il faut % jetons du casino pour ce bâtiment (tu en as %)', jt, pl.coins; end if;
  perform casino_cq_pay(pl.id, b->'cost');
  if jt > 0 then perform casino_add(pl.id, -jt, 'conquete', 'Conquête : ' || (b->>'name')); end if;
  update casino_cq_tiles set building = p_building, level = 0, build_to = 1, build_until = now() + casino_cq_btime(pl.id, p_building, 1)
   where q = p_q and r = p_r;
  perform casino_cq_progress(pl.id, 'build');
end $$;

-- amélioration : coût × up_cost, durée × up_time ; jamais au-dessus du niveau du QG (le QG monte jusqu'au niveau 5)
create or replace function casino_cq_upgrade(p_token text, p_q int, p_r int) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); c jsonb := casino_cq_conf(); jt int; tgt int; cost jsonb;
begin
  if t.building is null or t.building in ('merveille', 'camp') then raise exception 'Rien à améliorer ici'; end if;
  if t.build_until is not null then raise exception 'Ce bâtiment est déjà en chantier'; end if;
  tgt := t.level + 1;
  if tgt > 5 then raise exception 'Déjà au niveau maximum'; end if;
  if t.building <> 'qg' and tgt > casino_cq_qglvl(pl.id) then raise exception 'Améliore d''abord ton quartier général au niveau %', tgt; end if;
  perform casino_cq_slot(pl.id);
  cost := case when t.building = 'qg' then c->'qg_cost' else c->'buildings'->t.building->'cost' end;
  jt := coalesce((c->'jetons'->>t.building)::int, 0) * t.level;
  if jt > 0 and pl.coins < jt then raise exception 'Il faut % jetons du casino pour cette amélioration (tu en as %)', jt, pl.coins; end if;
  perform casino_cq_pay(pl.id, cost, coalesce(casino_cq_at(c->'up_cost', tgt), 1));
  if jt > 0 then perform casino_add(pl.id, -jt, 'conquete', 'Conquête : ' || (c->'buildings'->t.building->>'name') || ' niveau ' || tgt); end if;
  update casino_cq_tiles set build_to = tgt, build_until = now() + casino_cq_btime(pl.id, t.building, tgt) where q = p_q and r = p_r;
  perform casino_cq_progress(pl.id, 'build');
end $$;

create or replace function casino_cq_demolish(p_token text, p_q int, p_r int) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r);
begin
  if t.building is null then raise exception 'Rien à démolir ici'; end if;
  if t.building in ('qg', 'merveille') then raise exception 'Ce bâtiment ne se démolit pas'; end if;
  update casino_cq_tiles set building = null, level = 0, build_until = null, build_to = null where q = p_q and r = p_r;
end $$;

create or replace function casino_cq_train(p_token text, p_q int, p_r int, p_unit text, p_n int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); u jsonb := casino_cq_conf()->'units'->p_unit;
        start timestamptz; ready timestamptz;
begin
  if u is null then raise exception 'Unité inconnue'; end if;
  if t.building is distinct from u->>'from' then raise exception 'Il faut un bâtiment « % » pour former des %', casino_cq_conf()->'buildings'->(u->>'from')->>'name', lower(u->>'name'); end if;
  if t.level < 1 then raise exception 'Ce bâtiment est encore en chantier'; end if;
  if p_n is null or p_n < 1 or p_n > 200 then raise exception 'Entre 1 et 200 unités à la fois'; end if;
  perform casino_cq_pay(pl.id, u->'cost', p_n);
  start := greatest(now(), coalesce((select max(ready_at) from casino_cq_train where q = p_q and r = p_r and not done), now()));
  ready := start + make_interval(secs => p_n * (u->>'train')::numeric / t.level * (1 - .08 * casino_cq_tech(pl.id, 'forma')) / (casino_cq_conf()->>'speed')::numeric);
  insert into casino_cq_train(player_id, q, r, unit, n, ready_at) values (pl.id, p_q, p_r, p_unit, p_n, ready);
  perform casino_cq_progress(pl.id, 'train', p_n);
  return jsonb_build_object('ready_at', ready);
end $$;

/* ------------------------------------------------------------------ actions : déplacements (général, éclaireurs, logistique) */
drop function if exists casino_cq_send(text, int, int, int, int, jsonb, bigint);
create or replace function casino_cq_send(p_token text, p_fq int, p_fr int, p_tq int, p_tr int, p_units jsonb, p_join bigint default null, p_gen boolean default false) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; c jsonb := casino_cq_conf();
        u jsonb := '{}'; k text; n int; dist int; rng int := 99; spd int := 0; ground boolean; water boolean := false; boats int; need int; i int;
        lq double precision; lr double precision; me casino_cq_players; lead casino_cq_moves; arr timestamptz; mid bigint; ku text; spy boolean;
begin
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr;
  if t.q is null then raise exception 'Case introuvable'; end if;
  foreach k in array array['s', 'c', 'a', 'b', 'e'] loop
    n := greatest(0, coalesce((p_units->>k)::int, 0));
    if n > casino_cq_n(f.units, k) then raise exception 'Tu n''as que % % sur cette case', casino_cq_n(f.units, k), lower(c->'units'->k->>'name'); end if;
    if n > 0 then u := u || jsonb_build_object(k, n); end if;
  end loop;
  if casino_cq_total(u) = 0 then raise exception 'Choisis au moins une unité'; end if;
  if casino_cq_n(u, 'e') > 0 and casino_cq_total(u - 'e') > 0 then raise exception 'Les éclaireurs partent seuls'; end if;
  spy := casino_cq_n(u, 'e') > 0 and not casino_cq_friend(t.owner, pl.id);
  dist := casino_cq_dist(p_fq, p_fr, p_tq, p_tr);
  if dist = 0 then raise exception 'Choisis une autre case'; end if;
  ground := casino_cq_n(u, 's') + casino_cq_n(u, 'c') + casino_cq_n(u, 'e') > 0;
  boats := casino_cq_n(u, 'b');
  if (ground or boats > 0) and t.terrain = 'eau' then raise exception 'On ne s''arrête pas sur l''eau : choisis une case de terre'; end if;
  if boats > 0 and not (casino_cq_coast(p_fq, p_fr) and casino_cq_coast(p_tq, p_tr)) then
    raise exception 'Les bateaux partent et arrivent au bord de l''eau'; end if;
  if boats > 0 and not ground and casino_cq_n(u, 'a') = 0 and not casino_cq_friend(t.owner, pl.id) then
    raise exception 'Les bateaux ne se battent pas : ils transportent des troupes'; end if;
  if casino_cq_n(u, 's') + casino_cq_n(u, 'c') > 0 then
    for i in 1..dist - 1 loop
      lq := p_fq + (p_tq - p_fq) * i::double precision / dist + 1e-6; lr := p_fr + (p_tr - p_fr) * i::double precision / dist + 1e-6;
      if (select x.terrain from casino_cq_tiles x, casino_cq_hexround(lq, lr) hx where x.q = hx.q and x.r = hx.r) = 'eau' then water := true; exit; end if;
    end loop;
    need := ceil((casino_cq_n(u, 's') * (c->'load'->>'s')::numeric + casino_cq_n(u, 'c') * (c->'load'->>'c')::numeric) / (c->'units'->'b'->>'cap')::numeric);
    if water and boats < need then
      raise exception 'Il y a de l''eau sur le chemin : il faut % bateau% pour ces troupes (un bateau porte % soldats, un char en vaut %)',
        need, case when need > 1 then 'x' else '' end, c->'units'->'b'->>'cap', c->'load'->>'c'; end if;
  end if;
  foreach k in array array['s', 'c', 'a', 'b', 'e'] loop
    if casino_cq_n(u, k) > 0 then
      ku := case when k in ('s', 'c') and boats > 0 then 'b' else k end;
      rng := least(rng, (c->'units'->ku->>'range')::int); spd := greatest(spd, (c->'units'->ku->>'speed')::int);
    end if;
  end loop;
  if dist > rng then raise exception 'Trop loin : % cases au maximum pour ces unités', rng; end if;
  if not spy and t.owner is not null and t.owner <> pl.id and not casino_cq_friend(t.owner, pl.id) then
    select * into me from casino_cq_players where player_id = t.owner;
    if me.shield_until > now() then raise exception 'Ce joueur est encore protégé (nouveau sur la carte)'; end if;
    update casino_cq_players set shield_until = null where player_id = pl.id and shield_until > now();
  end if;
  if p_gen then
    if casino_cq_n(u, 's') + casino_cq_n(u, 'c') = 0 then raise exception 'Le général accompagne des soldats ou des chars'; end if;
    if not exists (select 1 from casino_cq_players where player_id = pl.id and gen_q = p_fq and gen_r = p_fr) then raise exception 'Ton général n''est pas sur cette case'; end if;
  end if;
  arr := now() + make_interval(secs => dist * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(pl.id, 'logi')));
  if p_join is not null then
    select * into lead from casino_cq_moves where id = p_join and not done and kind = 'aller' and grp is null for update;
    if lead.id is null then raise exception 'Cette attaque est déjà terminée'; end if;
    if not casino_cq_friend(lead.player_id, pl.id) then raise exception 'Tu ne peux rejoindre que les attaques de ton alliance'; end if;
    if lead.tq <> p_tq or lead.tr <> p_tr then raise exception 'Envoie tes troupes sur la case attaquée'; end if;
    if casino_cq_friend(t.owner, pl.id) then raise exception 'Cette case est déjà à ton camp'; end if;
    if spy then raise exception 'Les éclaireurs ne rejoignent pas une attaque'; end if;
    if arr > lead.arrive then
      raise exception 'Trop tard : tes troupes arriveraient % s après l''attaque', ceil(extract(epoch from arr - lead.arrive)); end if;
    arr := lead.arrive;
  end if;
  update casino_cq_tiles set units = casino_cq_add(units, (select jsonb_object_agg(key, -(value::int)) from jsonb_each_text(u))) where q = p_fq and r = p_fr;
  insert into casino_cq_moves(player_id, fq, fr, tq, tr, units, arrive, grp, gen) values (pl.id, p_fq, p_fr, p_tq, p_tr, u, arr, p_join, p_gen) returning id into mid;
  if p_gen then update casino_cq_players set gen_q = null, gen_r = null where player_id = pl.id; end if;
  return jsonb_build_object('id', mid, 'arrive', arr);
end $$;

-- le général rentre au quartier général (s'il n'est pas en route)
create or replace function casino_cq_general(p_token text, p_action text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); me casino_cq_players;
begin
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is null then raise exception 'Rejoins d''abord la carte'; end if;
  if p_action = 'home' then
    if me.gen_q is null then raise exception 'Ton général est en route : attends qu''il arrive'; end if;
    update casino_cq_players set gen_q = hq_q, gen_r = hq_r where player_id = pl.id;
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'Action inconnue';
end $$;

create or replace function casino_cq_missile(p_token text, p_fq int, p_fr int, p_tq int, p_tr int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; b jsonb := casino_cq_conf()->'buildings'->'missiles';
        me casino_cq_players; foe casino_cq_players; cd numeric; kill double precision := coalesce((b->>'kill')::double precision, .6); txt text; hit boolean;
begin
  if f.building is distinct from 'missiles' then raise exception 'Il faut tirer depuis une base de missiles'; end if;
  if f.level < 1 then raise exception 'La base de missiles est encore en chantier'; end if;
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr for update;
  if t.q is null then raise exception 'Case introuvable'; end if;
  if casino_cq_dist(p_fq, p_fr, p_tq, p_tr) > (b->>'range')::int then raise exception 'Trop loin : % cases au maximum', b->>'range'; end if;
  if casino_cq_friend(t.owner, pl.id) then raise exception 'On ne tire pas sur son propre camp'; end if;
  if t.owner is null and casino_cq_total(t.units) = 0 then raise exception 'Il n''y a rien à viser ici'; end if;
  select * into me from casino_cq_players where player_id = pl.id for update;
  cd := casino_cq_at(b->'cooldown_h', f.level) / (casino_cq_conf()->>'speed')::numeric;
  if me.missile_at > now() - make_interval(secs => cd * 3600) then
    raise exception 'Missile en recharge : prêt à %', to_char((me.missile_at + make_interval(secs => cd * 3600)) at time zone 'Europe/Paris', 'HH24:MI'); end if;
  if t.owner is not null then
    select * into foe from casino_cq_players where player_id = t.owner;
    if foe.shield_until > now() then raise exception 'Ce joueur est encore protégé (nouveau sur la carte)'; end if;
  end if;
  hit := t.building is not null and t.building not in ('qg', 'merveille', 'camp');
  update casino_cq_players set missile_at = now(), shield_until = case when shield_until > now() then null else shield_until end where player_id = pl.id;
  update casino_cq_tiles set units = casino_cq_keep(units, kill),
         building = case when hit and level <= 1 then null else building end,
         level = case when not hit then level when level <= 1 then 0 else level - 1 end,
         build_until = case when hit then null else build_until end, build_to = case when hit then null else build_to end
   where q = p_tq and r = p_tr;
  txt := format('%s a tiré un missile sur %s : %s %% de la garnison détruite%s.', pl.pseudo, casino_cq_pseudo(t.owner), round(kill * 100),
    case when not hit then ''
         when t.level <= 1 then ', bâtiment détruit (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ')'
         else ', bâtiment endommagé (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ')' end);
  insert into casino_cq_events(kind, q, r, fq, fr, players, text) values ('missile', p_tq, p_tr, p_fq, p_fr, array_remove(array[pl.id, t.owner], null), txt);
  return jsonb_build_object('ok', true, 'text', txt);
end $$;

/* ------------------------------------------------------------------ actions : recherche */
create or replace function casino_cq_research(p_token text, p_tech text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); me casino_cq_players; c jsonb := casino_cq_conf(); tk jsonb := c->'techs'->p_tech; lvl int; lab int; secs numeric;
begin
  if tk is null then raise exception 'Recherche inconnue'; end if;
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is null then raise exception 'Rejoins d''abord la carte'; end if;
  if me.research_until is not null then raise exception 'Une recherche est déjà en cours'; end if;
  lvl := casino_cq_tech(pl.id, p_tech) + 1;
  if lvl > 5 then raise exception 'Déjà au niveau maximum'; end if;
  if lvl > casino_cq_qglvl(pl.id) then raise exception 'Améliore d''abord ton quartier général au niveau %', lvl; end if;
  perform casino_cq_pay(pl.id, tk->'cost', coalesce(casino_cq_at(c->'up_cost', lvl), 1));
  lab := coalesce((select max(level) from casino_cq_tiles where owner = pl.id and building = 'laboratoire' and level > 0), 0);
  secs := coalesce((c->>'tech_time')::numeric, 40) * 60 * coalesce(casino_cq_at(c->'up_time', lvl), 1)
          / (1 + case when lab > 0 then casino_cq_at(c->'buildings'->'laboratoire'->'boost', lab) / 100 else 0 end) / (c->>'speed')::numeric;
  update casino_cq_players set research_tech = p_tech, research_until = now() + make_interval(secs => secs) where player_id = pl.id;
  perform casino_cq_progress(pl.id, 'research');
  return jsonb_build_object('until', now() + make_interval(secs => secs));
end $$;

/* ------------------------------------------------------------------ actions : chat d'alliance */
create or replace function casino_cq_chat_send(p_token text, p_text text, p_q int default null, p_r int default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token, false); me casino_cq_players; tx text := btrim(coalesce(p_text, '')); mid bigint;
begin
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.alliance_id is null then raise exception 'Le chat est réservé aux membres d''une alliance'; end if;
  if length(tx) = 0 and p_q is null then raise exception 'Message vide'; end if;
  if length(tx) > 300 then raise exception 'Message trop long (300 caractères au maximum)'; end if;
  if me.chat_at > now() - interval '2 seconds' then raise exception 'Doucement : attends un peu avant le message suivant'; end if;
  if p_q is not null and not exists (select 1 from casino_cq_tiles where q = p_q and r = p_r) then raise exception 'Case introuvable'; end if;
  update casino_cq_players set chat_at = now() where player_id = pl.id;
  insert into casino_cq_chat(alliance_id, player_id, text, q, r) values (me.alliance_id, pl.id, tx, p_q, case when p_q is null then null else p_r end) returning id into mid;
  delete from casino_cq_chat where alliance_id = me.alliance_id and id < (select min(id) from (select id from casino_cq_chat where alliance_id = me.alliance_id order by id desc limit 300) z);
  return jsonb_build_object('id', mid);
end $$;

/* ------------------------------------------------------------------ actions : commerce */
-- give {to, res: {or, acier, petrole}} · offer {give, gn, want, wn} · accept {id} · cancel {id}
create or replace function casino_cq_trade(p_token text, p_action text, p_arg jsonb default '{}') returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); c jsonb := casino_cq_conf(); me casino_cq_players; ot casino_cq_players; k text; n int; sent jsonb; got jsonb := '{}';
        o casino_cq_offers; tax numeric := coalesce((c->>'gift_tax')::numeric, 10) / 100; capd int := coalesce((c->>'gift_cap')::int, 1500); oid bigint;
begin
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is null then raise exception 'Rejoins d''abord la carte'; end if;
  if p_action = 'give' then
    select * into ot from casino_cq_players where player_id = (p_arg->>'to')::uuid;
    if ot.player_id is null or ot.player_id = pl.id then raise exception 'Choisis un allié'; end if;
    if not casino_cq_friend(ot.player_id, pl.id) then raise exception 'Les dons se font seulement entre membres d''une même alliance'; end if;
    if to_regprocedure('casino_alt_linked(uuid,uuid)') is not null and casino_alt_linked(pl.id, ot.player_id) then
      raise exception 'Ces deux comptes semblent appartenir à la même personne : demande à un admin'; end if;
    sent := case when me.gift_day = casino_today() then me.gift_sent else '{}' end;
    for k in select jsonb_object_keys(coalesce(p_arg->'res', '{}')) loop
      continue when k not in ('or', 'acier', 'petrole');
      n := greatest(0, coalesce((p_arg->'res'->>k)::int, 0));
      continue when n = 0;
      if coalesce((sent->>k)::int, 0) + n > capd then raise exception 'Limite des dons : % % par jour (déjà % aujourd''hui)', capd, k, coalesce((sent->>k)::int, 0); end if;
      sent := sent || jsonb_build_object(k, coalesce((sent->>k)::int, 0) + n);
      got := got || jsonb_build_object(k, floor(n * (1 - tax)));
      perform casino_cq_pay(pl.id, jsonb_build_object(k, n));
    end loop;
    if got = '{}' then raise exception 'Choisis ce que tu donnes'; end if;
    update casino_cq_players set gift_day = casino_today(), gift_sent = sent where player_id = pl.id;
    perform casino_cq_give(ot.player_id, got, true);
    insert into casino_cq_events(kind, players, private, text) values ('don', array[pl.id, ot.player_id], true,
      format('%s envoie %s à %s.', pl.pseudo, casino_cq_res_txt(got), casino_cq_pseudo(ot.player_id)));
    perform casino_cq_progress(pl.id, 'gift');
    return jsonb_build_object('got', got);
  elsif p_action = 'offer' then
    if not exists (select 1 from casino_cq_tiles where owner = pl.id and building = 'comptoir' and level > 0) then raise exception 'Il faut un comptoir de change pour proposer un échange'; end if;
    if (select count(*) from casino_cq_offers where seller = pl.id) >= coalesce((c->>'offers_max')::int, 5) then raise exception 'Tu as déjà % offres en cours', c->>'offers_max'; end if;
    if p_arg->>'give' not in ('or', 'acier', 'petrole') or p_arg->>'want' not in ('or', 'acier', 'petrole') or p_arg->>'give' = p_arg->>'want' then
      raise exception 'Choisis deux ressources différentes'; end if;
    if coalesce((p_arg->>'gn')::int, 0) not between 1 and 100000 or coalesce((p_arg->>'wn')::int, 0) not between 1 and 100000 then raise exception 'Quantités entre 1 et 100 000'; end if;
    perform casino_cq_pay(pl.id, jsonb_build_object(p_arg->>'give', (p_arg->>'gn')::int));
    insert into casino_cq_offers(seller, give_res, give_n, want_res, want_n) values (pl.id, p_arg->>'give', (p_arg->>'gn')::int, p_arg->>'want', (p_arg->>'wn')::int) returning id into oid;
    return jsonb_build_object('id', oid);
  elsif p_action = 'accept' then
    select * into o from casino_cq_offers where id = (p_arg->>'id')::bigint for update;
    if o.id is null then raise exception 'Cette offre n''existe plus'; end if;
    if o.seller = pl.id then raise exception 'C''est ton offre'; end if;
    if to_regprocedure('casino_alt_linked(uuid,uuid)') is not null and casino_alt_linked(pl.id, o.seller) then
      raise exception 'Ces deux comptes semblent appartenir à la même personne : demande à un admin'; end if;
    perform casino_cq_pay(pl.id, jsonb_build_object(o.want_res, o.want_n));
    perform casino_cq_give(pl.id, jsonb_build_object(o.give_res, o.give_n), true);
    perform casino_cq_give(o.seller, jsonb_build_object(o.want_res, o.want_n), true);
    delete from casino_cq_offers where id = o.id;
    insert into casino_cq_events(kind, players, private, text) values ('echange', array[pl.id, o.seller], true,
      format('Échange conclu : %s donne %s %s à %s contre %s %s.', casino_cq_pseudo(o.seller), o.give_n, o.give_res, pl.pseudo, o.want_n, o.want_res));
    perform casino_cq_progress(pl.id, 'gift'); perform casino_cq_progress(o.seller, 'gift');
    return jsonb_build_object('ok', true);
  elsif p_action = 'cancel' then
    select * into o from casino_cq_offers where id = (p_arg->>'id')::bigint and seller = pl.id for update;
    if o.id is null then raise exception 'Offre introuvable'; end if;
    delete from casino_cq_offers where id = o.id;
    perform casino_cq_give(pl.id, jsonb_build_object(o.give_res, o.give_n), true);
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'Action inconnue';
end $$;

/* ------------------------------------------------------------------ lecture de l'état */
create or replace function casino_cq_state(p_token text, p_since bigint default 0) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token, false); me casino_cq_players := casino_cq_collect(pl.id); w casino_cq_world; v bigint; fog boolean;
        vis jsonb; seen jsonb; tl jsonb;
begin
  select * into w from casino_cq_world;
  v := (select last_value from casino_cq_ver);
  fog := coalesce((casino_cq_conf()->>'fog')::boolean, true) and me.player_id is not null and not w.finished;
  create temp table if not exists cq_vis(q int, r int) on commit drop;
  truncate cq_vis;
  if fog then insert into cq_vis select * from casino_cq_vis(pl.id); end if;
  tl := coalesce((select jsonb_agg(jsonb_build_array(q, r, terrain, round(h::numeric, 3), deposit, owner, building, level,
                                                      case when fog then null else units end, build_until, build_to, treasure))
                    from casino_cq_tiles where ver > coalesce(p_since, 0)), '[]');
  if fog then
    vis := coalesce((select jsonb_agg(z.x) from (select unnest(array[q, r]) x from cq_vis) z), '[]');
    seen := coalesce((select jsonb_object_agg(t.q || ',' || t.r, t.units) from casino_cq_tiles t join cq_vis x on x.q = t.q and x.r = t.r
                       where t.units <> '{}'), '{}');
  end if;
  return jsonb_build_object(
    'now', now(), 'ver', v, 'season', w.season, 'radius', w.radius,
    'ends_at', w.ends_at, 'finished', w.finished, 'started_at', w.started_at,
    'results', case when w.finished then (select results from casino_cq_seasons where season = w.season) end,
    'conf', case when coalesce(p_since, 0) = 0 then casino_cq_conf() - 'enabled' end,
    'fog', fog, 'vis', vis, 'seen', seen,
    'tiles', tl,
    'moves', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'p', player_id, 'k', kind, 'f', array[fq, fr], 't', array[tq, tr], 'u', units, 'd', depart, 'a', arrive, 'g', grp, 'gen', gen))
               from casino_cq_moves mv where not done
                and (not fog or casino_cq_friend(mv.player_id, pl.id)
                     or exists (select 1 from casino_cq_tiles x where x.q = mv.tq and x.r = mv.tr and casino_cq_friend(x.owner, pl.id))
                     or exists (select 1 from cq_vis x where (x.q = mv.fq and x.r = mv.fr) or (x.q = mv.tq and x.r = mv.tr)))), '[]'),
    'train', coalesce((select jsonb_agg(jsonb_build_object('q', q, 'r', r, 'u', unit, 'n', n, 'at', ready_at) order by ready_at)
               from casino_cq_train where player_id = pl.id and not done), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'at', at, 'k', kind, 'q', q, 'r', r, 'f', case when fq is not null then array[fq, fr] end,
                                                             'me', pl.id = any(players), 'txt', text) order by id desc)
               from (select * from casino_cq_events where not private or pl.id = any(players) order by id desc limit 40) e), '[]'),
    'players', coalesce((select jsonb_object_agg(c.player_id, jsonb_build_object('pseudo', p.pseudo, 'color', c.color, 'hq', array[c.hq_q, c.hq_r],
                 'tiles', s.tiles, 'score', s.score, 'wins', s.wins, 'al', c.alliance_id, 'shield', c.shield_until > now(),
                 'gen', casino_cq_genlvl(c.gen_xp), 'gq', case when not fog or casino_cq_friend(c.player_id, pl.id) or exists (select 1 from cq_vis x where x.q = c.gen_q and x.r = c.gen_r)
                                                          then array[c.gen_q, c.gen_r] end))
               from casino_cq_players c join casino_players p on p.id = c.player_id join casino_cq_scores() s on s.player_id = c.player_id), '{}'),
    'alliances', coalesce((select jsonb_object_agg(a.id, jsonb_build_object('name', a.name, 'tag', a.tag, 'color', a.color, 'leader', a.leader,
                 'members', (select coalesce(jsonb_agg(x.player_id order by x.joined_at), '[]') from casino_cq_players x where x.alliance_id = a.id),
                 'invited', (select coalesce(jsonb_agg(casino_cq_pseudo(i.player_id)), '[]') from casino_cq_invites i where i.alliance_id = a.id)))
               from casino_cq_alliances a), '{}'),
    'wonder', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce((select a.name from casino_cq_alliances a where a.id = x.alliance_id), casino_cq_pseudo(x.player_id)),
                 'al', x.alliance_id, 'p', x.player_id, 'secs', round(x.secs)) order by x.secs desc) from (select * from casino_cq_wonder order by secs desc limit 5) x), '[]'),
    'offers', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'p', o.seller, 'mine', o.seller = pl.id, 'g', array[o.give_res, o.give_n::text], 'w', array[o.want_res, o.want_n::text], 'at', o.at) order by o.id desc)
               from (select * from casino_cq_offers order by id desc limit 60) o), '[]'),
    'chat', case when me.alliance_id is null then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id', ch.id, 'p', ch.player_id, 'at', ch.at, 't', ch.text, 'q', ch.q, 'r', ch.r) order by ch.id)
               from (select * from casino_cq_chat where alliance_id = me.alliance_id order by id desc limit 60) ch), '[]') end,
    'me', case when me.player_id is null then null else jsonb_build_object('id', pl.id, 'res', me.res, 'rates', casino_cq_rates(pl.id), 'cap', casino_cq_cap(pl.id),
            'shield', me.shield_until, 'hq', array[me.hq_q, me.hq_r], 'color', me.color, 'coins', pl.coins, 'al', me.alliance_id, 'missile_at', me.missile_at,
            'invites', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'tag', a.tag, 'by', casino_cq_pseudo(i.by_id)))
                                 from casino_cq_invites i join casino_cq_alliances a on a.id = i.alliance_id where i.player_id = pl.id), '[]'),
            'exch', case when me.exch_day = casino_today() then me.exch_jetons else 0 end,
            'qg', casino_cq_qglvl(pl.id),
            'builders', 1 + case when casino_cq_tech(pl.id, 'inge') >= 3 then 1 else 0 end,
            'tech', coalesce((select jsonb_object_agg(tech, level) from casino_cq_research where player_id = pl.id), '{}'),
            'rs', case when me.research_until is not null then jsonb_build_object('k', me.research_tech, 'at', me.research_until) end,
            'gen', jsonb_build_object('q', me.gen_q, 'r', me.gen_r, 'xp', me.gen_xp, 'lvl', casino_cq_genlvl(me.gen_xp)),
            'wonder_pts', round(me.wonder_pts),
            'daily', case when not w.finished then casino_cq_daily_get(pl.id) end,
            'gift', case when me.gift_day = casino_today() then me.gift_sent else '{}' end,
            'intel', coalesce((select jsonb_agg(jsonb_build_array(q, r, until)) from casino_cq_intel where player_id = pl.id and until > now()), '[]')) end);
end $$;

/* ------------------------------------------------------------------ admin */
drop function if exists casino_admin_cq_new(text, int, timestamptz);
create or replace function casino_admin_cq_new(p text, p_radius int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if p_radius < 8 or p_radius > 30 then raise exception 'Taille du monde : entre 8 et 30'; end if;
  if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date de fin doit être dans le futur'; end if;
  perform casino_cq_tick();
  if exists (select 1 from casino_cq_world where not finished) and exists (select 1 from casino_cq_players) then perform casino_cq_finish(); end if;
  perform casino_cq_generate(p_radius, floor(random() * 100000)::int,
                             coalesce(p_ends_at, now() + make_interval(days => coalesce((casino_cq_conf()->>'season_days')::int, 14))));
end $$;

-- modération du chat des alliances : list (200 derniers messages) ou delete {id}
create or replace function casino_admin_cq_chat(p text, p_action text, p_id bigint default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if p_action = 'delete' then delete from casino_cq_chat where id = p_id; return jsonb_build_object('ok', true); end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', ch.id, 'at', ch.at, 'tag', a.tag, 'alliance', a.name, 'pseudo', casino_cq_pseudo(ch.player_id), 't', ch.text) order by ch.id desc)
                   from (select * from casino_cq_chat order by id desc limit 200) ch join casino_cq_alliances a on a.id = ch.alliance_id), '[]');
end $$;

-- monde déjà lancé avant la 5.2 : on ajoute la merveille
do $$ begin
  if exists (select 1 from casino_cq_world where not finished) then perform casino_cq_place_wonder(); end if;
end $$;

/* ------------------------------------------------------------------ droits */
revoke all on function casino_cq_owner_chg(), casino_cq_player_new(), casino_cq_tech(uuid, text), casino_cq_genlvl(int), casino_cq_at(jsonb, int), casino_cq_qglvl(uuid),
  casino_cq_give(uuid, jsonb, boolean), casino_cq_res_txt(jsonb), casino_cq_daily_pool(), casino_cq_daily_get(uuid), casino_cq_progress(uuid, text, int),
  casino_cq_vis(uuid), casino_cq_resolve(casino_cq_moves), casino_cq_place_wonder(), casino_cq_spawn(), casino_cq_slot(uuid), casino_cq_btime(uuid, text, int),
  casino_cq_generate(int, int, timestamptz), casino_cq_total(jsonb), casino_cq_add(jsonb, jsonb), casino_cq_keep(jsonb, double precision), casino_cq_power(jsonb, text),
  casino_cq_units_txt(jsonb), casino_cq_defense(casino_cq_tiles), casino_cq_back(uuid, int, int, int, int, jsonb), casino_cq_arrive(casino_cq_moves),
  casino_cq_scores(), casino_cq_finish(), casino_cq_tick(), casino_cq_rates(uuid), casino_cq_cap(uuid), casino_cq_conf()
  from public, anon, authenticated;
revoke all on function casino_cq_send(text, int, int, int, int, jsonb, bigint, boolean), casino_cq_general(text, text), casino_cq_research(text, text),
  casino_cq_chat_send(text, text, int, int), casino_cq_trade(text, text, jsonb), casino_cq_daily_claim(text, int), casino_admin_cq_chat(text, text, bigint),
  casino_admin_cq_new(text, int, timestamptz), casino_cq_build(text, int, int, text), casino_cq_upgrade(text, int, int), casino_cq_demolish(text, int, int),
  casino_cq_train(text, int, int, text, int), casino_cq_missile(text, int, int, int, int), casino_cq_state(text, bigint) from public;
grant execute on function casino_cq_send(text, int, int, int, int, jsonb, bigint, boolean), casino_cq_general(text, text), casino_cq_research(text, text),
  casino_cq_chat_send(text, text, int, int), casino_cq_trade(text, text, jsonb), casino_cq_daily_claim(text, int), casino_admin_cq_chat(text, text, bigint),
  casino_admin_cq_new(text, int, timestamptz), casino_cq_build(text, int, int, text), casino_cq_upgrade(text, int, int), casino_cq_demolish(text, int, int),
  casino_cq_train(text, int, int, text, int), casino_cq_missile(text, int, int, int, int), casino_cq_state(text, bigint) to anon, authenticated;
