-- ---------------------------------------------------------------- v5.5 / Conquête : types d'unités, guerre, routes, sommets, très grandes cartes
-- Rejouable. Remplace des fonctions de 04, 06 et 09 (copiées puis modifiées) :
--   unités décrites seulement dans la config (classe sol, helico, air, mer, transport, espion) : chars légers / moyens / lourds,
--   hélicoptères, bombardiers et chasseurs, bateaux de transport, destroyers, sous-marins, porte-avions ;
--   déclaration de guerre avant d'attaquer un joueur, cession de cases, routes, chaînes de sommets infranchissables,
--   chat général, vision des éclaireurs partagée dans l'alliance, défense des bandits et du terrain revue,
--   2 chantiers en même temps, formation plus rapide, cartes jusqu'au rayon 150 (chargement compact).

alter table casino_cq_tiles add column if not exists road boolean not null default false;
alter table casino_cq_tiles drop constraint if exists casino_cq_tiles_terrain_check;
alter table casino_cq_tiles add constraint casino_cq_tiles_terrain_check check (terrain in ('eau', 'sable', 'plaine', 'foret', 'montagne', 'sommet'));
alter table casino_cq_chat alter column alliance_id drop not null;     -- alliance_id null : chat général
create index if not exists casino_cq_chat_gen on casino_cq_chat(id) where alliance_id is null;
create index if not exists casino_cq_tiles_bld on casino_cq_tiles(building) where building is not null;

create table if not exists casino_cq_wars (
  a uuid not null references casino_players(id) on delete cascade,
  b uuid not null references casino_players(id) on delete cascade,
  by_id uuid not null,                                   -- celui qui a déclaré la guerre
  at timestamptz not null default now(),
  peace uuid[] not null default '{}',                    -- ceux qui proposent la paix
  primary key (a, b), check (a < b)
);
alter table casino_cq_wars enable row level security;

create table if not exists casino_cq_cedes (
  id bigserial primary key,
  from_id uuid not null references casino_players(id) on delete cascade,
  to_id uuid not null references casino_players(id) on delete cascade,
  q int not null, r int not null,
  at timestamptz not null default now()
);
alter table casino_cq_cedes enable row level security;

/* ------------------------------------------------------------------ configuration */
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
      "s": {"name": "Soldats", "one": "soldat", "cls": "sol", "fam": "inf", "atk": 1, "def": 1.3, "cost": {"or": 20}, "train": 28, "speed": 60, "range": 3, "load": 1, "from": "caserne"},
      "e": {"name": "Éclaireurs", "one": "éclaireur", "cls": "espion", "atk": 0, "def": 0, "cost": {"or": 40}, "train": 42, "speed": 20, "range": 6, "from": "caserne"},
      "l": {"name": "Chars légers", "one": "char léger", "cls": "sol", "fam": "char", "atk": 3, "def": 2.2, "cost": {"acier": 14, "petrole": 8}, "train": 60, "speed": 30, "range": 5, "load": 2, "from": "usine"},
      "c": {"name": "Chars moyens", "one": "char moyen", "cls": "sol", "fam": "char", "atk": 6, "def": 5, "cost": {"acier": 30, "petrole": 12}, "train": 105, "speed": 40, "range": 4, "load": 4, "from": "usine"},
      "h": {"name": "Chars lourds", "one": "char lourd", "cls": "sol", "fam": "char", "atk": 10, "def": 10, "cost": {"acier": 60, "petrole": 25}, "train": 190, "speed": 65, "range": 3, "load": 6, "from": "usine", "lvl": 3},
      "x": {"name": "Hélicoptères", "one": "hélicoptère", "cls": "helico", "atk": 4, "def": 1.5, "cost": {"acier": 30, "petrole": 30}, "train": 150, "speed": 18, "range": 5, "from": "aerodrome", "lvl": 2},
      "a": {"name": "Bombardiers", "one": "bombardier", "cls": "air", "atk": 5, "def": 0, "aa": 0.5, "cost": {"acier": 25, "petrole": 35}, "train": 170, "speed": 14, "range": 7, "from": "aerodrome"},
      "f": {"name": "Chasseurs", "one": "chasseur", "cls": "air", "atk": 1.5, "def": 0, "aa": 3, "cost": {"acier": 20, "petrole": 25}, "train": 120, "speed": 10, "range": 6, "from": "aerodrome"},
      "b": {"name": "Bateaux de transport", "one": "bateau de transport", "cls": "transport", "atk": 0, "def": 0.5, "cost": {"or": 70, "acier": 50}, "train": 140, "speed": 30, "range": 8, "from": "port", "cap": 20},
      "d": {"name": "Destroyers", "one": "destroyer", "cls": "mer", "atk": 5, "def": 4, "aa": 1, "cost": {"acier": 90, "petrole": 45}, "train": 196, "speed": 26, "range": 9, "from": "port"},
      "u": {"name": "Sous-marins", "one": "sous-marin", "cls": "mer", "atk": 7, "def": 2, "stealth": true, "cost": {"acier": 70, "petrole": 40}, "train": 170, "speed": 28, "range": 10, "from": "port", "lvl": 2},
      "p": {"name": "Porte-avions", "one": "porte-avions", "cls": "mer", "atk": 2, "def": 7, "aa": 2, "carrier": 4, "cost": {"acier": 220, "petrole": 120}, "train": 420, "speed": 34, "range": 8, "from": "port", "lvl": 3}
    }'::jsonb,
    'order', '["s", "e", "l", "c", "h", "x", "a", "f", "b", "d", "u", "p"]'::jsonb,
    'load', '{"s": 1, "l": 2, "c": 4, "h": 6}'::jsonb,
    'classes', '{
      "sol": "Prend les cases. Traverse la mer en bateau de transport, jamais les sommets.",
      "helico": "Prend les cases et survole la mer et les sommets, mais porte peu loin.",
      "air": "Raid : frappe la garnison sans prendre la case. La DCA et les chasseurs ennemis l''abattent.",
      "mer": "Navire : part d''une côte ou d''une rivière, bombarde le bord de l''eau.",
      "transport": "Porte les troupes au sol sur l''eau.",
      "espion": "Espionne une case et ses voisines."
    }'::jsonb,
    'specs', '{
      "s": {"txt": "Fort en forêt et en montagne (+25 %)", "atk": {"foret": 1.25, "montagne": 1.25}, "def": {"foret": 1.25, "montagne": 1.25}},
      "e": {"txt": "Espionne une case et ses voisines. Repérés plus souvent si la case a des éclaireurs."},
      "l": {"txt": "Rapide et pas cher, porte loin. Bon en plaine (+20 %)", "atk": {"plaine": 1.2, "sable": 1.2}},
      "c": {"txt": "Écrase tout en plaine et sur la plage (+30 %), peine en forêt et en montagne (−30 %)", "atk": {"plaine": 1.3, "sable": 1.3, "foret": 0.7, "montagne": 0.7}, "def": {"plaine": 1.2, "sable": 1.2}},
      "h": {"txt": "Une forteresse qui roule : lent, très solide. Usine niveau 3. Peine en forêt et en montagne (−40 %)", "atk": {"foret": 0.6, "montagne": 0.6}, "def": {"plaine": 1.2}},
      "x": {"txt": "Survole la mer et les sommets et prend les cases. Aérodrome niveau 2."},
      "a": {"txt": "Bombarde la garnison à grande distance (raid). La DCA et les chasseurs l''abattent."},
      "f": {"txt": "Protège les cases à 2 cases autour de lui contre les raids, et escorte tes bombardiers."},
      "b": {"txt": "Transporte les troupes sur l''eau et sur les rivières (20 places : char léger 2, moyen 4, lourd 6)."},
      "d": {"txt": "Bombarde les côtes et les rivières, escorte les débarquements (+20 % aux troupes débarquées)."},
      "u": {"txt": "Invisible pour l''ennemi, frappe fort les côtes. Port niveau 2."},
      "p": {"txt": "Base volante : les avions et hélicos qui partent de sa case portent 4 cases plus loin. Port niveau 3."}
    }'::jsonb,
    'doctrines', '{
      "infanterie": {"name": "Infanterie", "txt": "Soldats +15 % en combat, 20 % moins chers et plus rapides à former"},
      "blindes":    {"name": "Blindés",    "txt": "Tous les chars +15 % en combat et 10 % moins chers"},
      "aviation":   {"name": "Aviation",   "txt": "Avions et hélicoptères +20 %, la DCA ennemie en abat moitié moins"},
      "marine":     {"name": "Marine",     "txt": "Navires +20 %, bateaux de transport 50 % plus grands, flotte 25 % plus rapide"}
    }'::jsonb,
    'doctrine_days', 3,
    'terrain_def', '{"montagne": 0.2, "foret": 0.1}'::jsonb,   -- bonus de défense du terrain (cases des joueurs)
    'neutral_def', 0.8,                          -- défense des bandits : leurs troupes sans aucun bonus, × 0,8
    'war_hours', 12,                             -- délai entre la déclaration de guerre et la première attaque (0 = pas de déclaration)
    'road_cost', '{"or": 40}'::jsonb,
    'road_speed', 0.4,                           -- sur une route, une case coûte 40 % du temps
    'builders', 2,                               -- chantiers en même temps (+1 avec Ingénierie niveau 3)
    'cede_max', 5,
    'river_bonus', 15,
    'jetons', '{"port": 300, "laboratoire": 2000, "forteresse": 3000, "missiles": 5000}'::jsonb,
    'alliance_max', 3,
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
      "inge":  {"name": "Ingénierie",      "cost": {"or": 350, "acier": 150}, "txt": "−8 % de temps de construction par niveau, 3e chantier au niveau 3"},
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
      "port":       {"name": "Port",             "cost": {"or": 160, "acier": 60},        "time": 30,  "coast": true, "rare": true, "prod": {"or": [20, 40, 60, 85, 110]}},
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
/* ------------------------------------------------------------------ unités : fonctions génériques (les clés viennent des troupes elles-mêmes) */
create or replace function casino_cq_total(u jsonb) returns int language sql immutable as $$
  select coalesce(sum(case when jsonb_typeof(e.value) = 'number' then (e.value #>> '{}')::numeric else 0 end), 0)::int from jsonb_each(coalesce(u, '{}')) e $$;

create or replace function casino_cq_add(a jsonb, b jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, n) filter (where n <> 0), '{}')
  from (select k, casino_cq_n(a, k) + casino_cq_n(b, k) n
          from (select jsonb_object_keys(coalesce(a, '{}')) k union select jsonb_object_keys(coalesce(b, '{}'))) z) y $$;

create or replace function casino_cq_keep(u jsonb, loss double precision) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, n) filter (where n > 0), '{}')
  from (select k, round(casino_cq_n(u, k) * (1 - least(1, greatest(0, loss))))::int n from jsonb_object_keys(coalesce(u, '{}')) k) z $$;

create or replace function casino_cq_power(u jsonb, what text) returns double precision language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(casino_cq_n(u, k) * coalesce((z.c->'units'->k->>what)::double precision, 0)), 0)
  from (select casino_cq_conf() c) z, jsonb_object_keys(coalesce(u, '{}')) k $$;

create or replace function casino_cq_units_txt(u jsonb) returns text language sql stable security definer set search_path to 'public' as $$
  select coalesce(string_agg(y.n || ' ' || lower(case when y.n > 1 then z.c->'units'->y.k->>'name' else coalesce(z.c->'units'->y.k->>'one', z.c->'units'->y.k->>'name') end), ', ' order by y.o), 'personne')
  from (select casino_cq_conf() c) z,
       lateral (select k, casino_cq_n(u, k) n, coalesce((select o.i from jsonb_array_elements_text(z.c->'order') with ordinality o(v, i) where o.v = k), 99) o
                  from jsonb_object_keys(coalesce(u, '{}')) k) y
  where y.n > 0 $$;

-- troupes d'une ou plusieurs classes (sol, helico, air, mer, transport, espion)
create or replace function casino_cq_pick(u jsonb, cls text[]) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_object_agg(e.key, e.value) filter (where (z.c->'units'->e.key->>'cls') = any(cls)), '{}')
  from (select casino_cq_conf() c) z, jsonb_each(coalesce(u, '{}')) e $$;
create or replace function casino_cq_ncls(u jsonb, cls text[]) returns int language sql stable security definer set search_path to 'public' as $$
  select casino_cq_total(casino_cq_pick(u, cls)) $$;
-- sans les unités invisibles (sous-marins), pour ce que voit l'ennemi
create or replace function casino_cq_nostealth(u jsonb) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_object_agg(e.key, e.value) filter (where coalesce((z.c->'units'->e.key->>'stealth')::boolean, false) = false), '{}')
  from (select casino_cq_conf() c) z, jsonb_each(coalesce(u, '{}')) e $$;
-- places prises dans les bateaux de transport
create or replace function casino_cq_load(u jsonb) returns numeric language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(casino_cq_n(u, k) * coalesce((z.c->'units'->k->>'load')::numeric, 1)), 0)
  from (select casino_cq_conf() c) z, jsonb_object_keys(coalesce(u, '{}')) k where z.c->'units'->k->>'cls' = 'sol' $$;

create or replace function casino_cq_docmul(doc text, fam text, cls text) returns double precision language sql immutable as $$
  select case when doc = 'infanterie' and fam = 'inf' then 1.15 when doc = 'blindes' and fam = 'char' then 1.15
              when doc = 'aviation' and cls in ('air', 'helico') then 1.2 when doc = 'marine' and cls = 'mer' then 1.2 else 1 end::double precision $$;

create or replace function casino_cq_fight(u jsonb, what text, p_terrain text, p uuid) returns double precision language sql stable security definer set search_path to 'public' as $$
  with c as (select casino_cq_conf() conf, (select doctrine from casino_cq_players where player_id = p) doc)
  select coalesce(sum(casino_cq_n(u, k) * coalesce((c.conf->'units'->k->>what)::double precision, 0)
           * coalesce((c.conf->'specs'->k->what->>p_terrain)::double precision, 1)
           * casino_cq_docmul(c.doc, c.conf->'units'->k->>'fam', c.conf->'units'->k->>'cls')), 0)
  from c, jsonb_object_keys(coalesce(u, '{}')) k $$;

create or replace function casino_cq_speed(p uuid, k text) returns int language sql stable security definer set search_path to 'public' as $$
  select ceil((z.c->'units'->k->>'speed')::numeric
              * case when z.c->'units'->k->>'cls' in ('mer', 'transport') and (select doctrine from casino_cq_players where player_id = p) = 'marine' then .75 else 1 end)::int
  from (select casino_cq_conf() c) z $$;

/* ------------------------------------------------------------------ trajets : ligne droite, routes, sommets */
-- cases de la ligne droite entre deux cases (i = 0 au départ, i = distance à l'arrivée)
create or replace function casino_cq_line(p_fq int, p_fr int, p_tq int, p_tr int) returns table(i int, q int, r int) language sql immutable as $$
  select g.i, hx.q, hx.r
  from (select casino_cq_dist(p_fq, p_fr, p_tq, p_tr) d) z, generate_series(0, z.d) g(i),
       lateral casino_cq_hexround(p_fq + (p_tq - p_fq) * g.i::double precision / greatest(1, z.d) + 1e-6,
                                  p_fr + (p_tr - p_fr) * g.i::double precision / greatest(1, z.d) + 1e-6) hx $$;

-- distance « ressentie » à pied : sur une route (les deux cases), un pas coûte road_speed
create or replace function casino_cq_travel(p_fq int, p_fr int, p_tq int, p_tr int) returns double precision language sql stable security definer set search_path to 'public' as $$
  with l as (select x.i, coalesce(t.road, false) rd from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x left join casino_cq_tiles t on t.q = x.q and t.r = x.r),
       s as (select coalesce((casino_cq_conf()->>'road_speed')::double precision, .4) v)
  select coalesce(sum(case when a.rd and b.rd then s.v else 1 end), 0) from l a join l b on b.i = a.i + 1, s $$;

create or replace function casino_cq_blocked(p_fq int, p_fr int, p_tq int, p_tr int) returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x join casino_cq_tiles t on t.q = x.q and t.r = x.r where t.terrain = 'sommet') $$;

create or replace function casino_cq_wet(p_fq int, p_fr int, p_tq int, p_tr int) returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x join casino_cq_tiles t on t.q = x.q and t.r = x.r
                  where x.i between 1 and casino_cq_dist(p_fq, p_fr, p_tq, p_tr) - 1 and t.terrain = 'eau') $$;

/* ------------------------------------------------------------------ guerre et paix */
create or replace function casino_cq_warhours() returns numeric language sql stable security definer set search_path to 'public' as $$
  select greatest(0, coalesce((c->>'war_hours')::numeric, 12)) / (c->>'speed')::numeric from (select casino_cq_conf() c) z $$;

-- deux joueurs peuvent se battre : guerre déclarée depuis assez longtemps (ou déclaration désactivée)
create or replace function casino_cq_atwar(a uuid, b uuid) returns boolean language sql stable security definer set search_path to 'public' as $$
  select casino_cq_warhours() <= 0
      or exists (select 1 from casino_cq_wars w where w.a = least(a, b) and w.b = greatest(a, b)
                   and w.at <= now() - make_interval(secs => casino_cq_warhours() * 3600)) $$;

create or replace function casino_cq_war(p_token text, p_action text, p_player uuid) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); w casino_cq_wars; hrs numeric := casino_cq_warhours();
begin
  if not exists (select 1 from casino_cq_players where player_id = pl.id) then raise exception 'Rejoins d''abord la carte'; end if;
  if p_player is null or p_player = pl.id or not exists (select 1 from casino_cq_players where player_id = p_player) then raise exception 'Joueur introuvable'; end if;
  select * into w from casino_cq_wars where a = least(pl.id, p_player) and b = greatest(pl.id, p_player) for update;
  if p_action = 'declare' then
    if casino_cq_friend(p_player, pl.id) then raise exception 'C''est ton allié'; end if;
    if w.a is not null then raise exception 'Vous êtes déjà en guerre'; end if;
    insert into casino_cq_wars(a, b, by_id) values (least(pl.id, p_player), greatest(pl.id, p_player), pl.id);
    insert into casino_cq_events(kind, players, text) values ('guerre', array[pl.id, p_player],
      format('%s déclare la guerre à %s. Premiers combats possibles %s.', pl.pseudo, casino_cq_pseudo(p_player),
             case when hrs <= 0 then 'tout de suite'
                  else 'le ' || to_char((now() + make_interval(secs => hrs * 3600)) at time zone 'Europe/Paris', 'DD/MM à HH24:MI') end));
    return jsonb_build_object('at', now(), 'ready', now() + make_interval(secs => hrs * 3600));
  elsif p_action = 'peace' then
    if w.a is null then raise exception 'Vous n''êtes pas en guerre'; end if;
    if pl.id = any(w.peace) then raise exception 'Tu as déjà proposé la paix'; end if;
    if cardinality(w.peace) > 0 then
      delete from casino_cq_wars where a = w.a and b = w.b;
      insert into casino_cq_events(kind, players, text) values ('paix', array[w.a, w.b], format('%s et %s font la paix.', casino_cq_pseudo(w.a), casino_cq_pseudo(w.b)));
      return jsonb_build_object('peace', true);
    end if;
    update casino_cq_wars set peace = peace || pl.id where a = w.a and b = w.b;
    insert into casino_cq_events(kind, players, private, text) values ('paix', array[w.a, w.b], true, format('%s propose la paix à %s.', pl.pseudo, casino_cq_pseudo(p_player)));
    return jsonb_build_object('peace', false);
  elsif p_action = 'unpeace' then
    update casino_cq_wars set peace = array_remove(peace, pl.id) where a = w.a and b = w.b;
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'Action inconnue';
end $$;

/* ------------------------------------------------------------------ cession de cases (sans guerre) */
-- offer {q, r, to: pseudo} · accept {id} · refuse {id} · cancel {id}
create or replace function casino_cq_cede(p_token text, p_action text, p_arg jsonb default '{}') returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles; o casino_cq_cedes; dst uuid; c jsonb := casino_cq_conf(); hq record;
begin
  if p_action = 'offer' then
    t := casino_cq_mine(pl.id, (p_arg->>'q')::int, (p_arg->>'r')::int);
    if t.building in ('qg', 'merveille') then raise exception 'On ne cède ni son quartier général ni la merveille'; end if;
    select x.player_id into dst from casino_cq_players x join casino_players p on p.id = x.player_id where lower(p.pseudo) = lower(btrim(coalesce(p_arg->>'to', '')));
    if dst is null then raise exception 'Ce joueur n''est pas sur la carte'; end if;
    if dst = pl.id then raise exception 'Choisis un autre joueur'; end if;
    if not exists (select 1 from casino_cq_tiles x where x.owner = dst and x.q between t.q - 1 and t.q + 1 and x.r between t.r - 1 and t.r + 1
                     and casino_cq_dist(x.q, x.r, t.q, t.r) = 1) then
      raise exception 'Ce joueur doit avoir une case juste à côté'; end if;
    if exists (select 1 from casino_cq_train where q = t.q and r = t.r and not done) then raise exception 'Une formation est en cours sur cette case'; end if;
    if exists (select 1 from casino_cq_cedes where q = t.q and r = t.r) then raise exception 'Cette case est déjà proposée'; end if;
    if (select count(*) from casino_cq_cedes where from_id = pl.id) >= coalesce((c->>'cede_max')::int, 5) then raise exception 'Trop de propositions en attente'; end if;
    perform casino_alt_guard(pl.id, dst);
    insert into casino_cq_cedes(from_id, to_id, q, r) values (pl.id, dst, t.q, t.r) returning * into o;
    insert into casino_cq_events(kind, q, r, players, private, text) values ('cession', t.q, t.r, array[pl.id, dst], true,
      format('%s propose de céder une case à %s.', pl.pseudo, casino_cq_pseudo(dst)));
    return jsonb_build_object('id', o.id);
  end if;
  select * into o from casino_cq_cedes where id = (p_arg->>'id')::bigint for update;
  if o.id is null or pl.id not in (o.from_id, o.to_id) then raise exception 'Proposition introuvable'; end if;
  if p_action in ('refuse', 'cancel') then
    delete from casino_cq_cedes where id = o.id;
    return jsonb_build_object('ok', true);
  elsif p_action = 'accept' then
    if pl.id <> o.to_id then raise exception 'C''est à l''autre joueur d''accepter'; end if;
    delete from casino_cq_cedes where id = o.id;
    select * into t from casino_cq_tiles where q = o.q and r = o.r for update;
    if t.owner is distinct from o.from_id then raise exception 'Cette case n''est plus à %', casino_cq_pseudo(o.from_id); end if;
    if exists (select 1 from casino_cq_train where q = t.q and r = t.r and not done) then raise exception 'Une formation est en cours sur cette case'; end if;
    perform casino_alt_guard(o.from_id, o.to_id);
    -- la garnison et le général rentrent au QG de celui qui cède
    select hq_q, hq_r into hq from casino_cq_players where player_id = o.from_id;
    perform casino_cq_back(o.from_id, t.q, t.r, hq.hq_q, hq.hq_r, t.units);
    update casino_cq_players set gen_q = hq_q, gen_r = hq_r where player_id = o.from_id and gen_q = t.q and gen_r = t.r;
    update casino_cq_tiles set owner = o.to_id, units = '{}' where q = t.q and r = t.r;
    delete from casino_cq_cedes where q = t.q and r = t.r;
    insert into casino_cq_events(kind, q, r, players, text) values ('cession', t.q, t.r, array[o.from_id, o.to_id],
      format('%s cède une case à %s.', casino_cq_pseudo(o.from_id), pl.pseudo));
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'Action inconnue';
end $$;

/* ------------------------------------------------------------------ routes */
create or replace function casino_cq_road(p_token text, p_q int, p_r int, p_on boolean default true) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r);
begin
  if t.terrain in ('eau', 'sommet') then raise exception 'Pas de route ici'; end if;
  if coalesce(p_on, true) then
    if t.road then raise exception 'Il y a déjà une route'; end if;
    perform casino_cq_pay(pl.id, coalesce(casino_cq_conf()->'road_cost', '{"or": 40}'));
  end if;
  update casino_cq_tiles set road = coalesce(p_on, true) where q = p_q and r = p_r;
  return jsonb_build_object('road', coalesce(p_on, true));
end $$;

/* ------------------------------------------------------------------ défense */
-- bandits (cases neutres) : leurs troupes, sans bonus, × neutral_def ; joueurs : bonus du terrain (config) et des bâtiments
create or replace function casino_cq_defense(t casino_cq_tiles) returns double precision language sql stable security definer set search_path to 'public' as $$
  select case when t.owner is null and t.building is distinct from 'merveille'
    then casino_cq_power(casino_cq_pick(t.units, '{sol,helico,transport,mer}'), 'def') * coalesce((casino_cq_conf()->>'neutral_def')::double precision, .8)
    else
      (casino_cq_fight(casino_cq_pick(t.units, case when casino_cq_coast(t.q, t.r) then '{sol,helico,transport,mer}'::text[] else '{sol,helico,transport}'::text[] end), 'def', t.terrain, t.owner)
          + case when t.building = 'qg' then coalesce(casino_cq_at(casino_cq_conf()->'buildings'->'qg'->'defs', t.level), (casino_cq_conf()->'buildings'->'qg'->>'def')::numeric)
                 when t.building in ('merveille', 'camp') then 0
                 when t.building is not null and t.owner is not null then 3 * t.level else 0 end)
       * (1 + coalesce((casino_cq_conf()->'terrain_def'->>t.terrain)::numeric, 0)
            + case when t.building = 'tour' then .6 * t.level else 0 end
            + case when t.building = 'merveille' then 1 else 0 end
            + case when t.building = 'forteresse' and t.level > 0
                   then casino_cq_at(casino_cq_conf()->'buildings'->'forteresse'->'fort', t.level) else 0 end
            + coalesce((select max(case x.building when 'tour' then .15 * x.level else .3 end) from casino_cq_tiles x
                         where x.building in ('tour', 'forteresse') and x.level > 0 and x.owner = t.owner and t.owner is not null
                           and x.q between t.q - 1 and t.q + 1 and x.r between t.r - 1 and t.r + 1 and casino_cq_dist(x.q, x.r, t.q, t.r) = 1), 0))
       * (1 + .06 * casino_cq_tech(t.owner, 'fort'))
       * (1 + coalesce((select .04 * casino_cq_genlvl(g.gen_xp) from casino_cq_players g where g.player_id = t.owner and g.gen_q = t.q and g.gen_r = t.r), 0))
  end $$;

/* ------------------------------------------------------------------ retour des troupes */
create or replace function casino_cq_back(p uuid, p_fq int, p_fr int, p_tq int, p_tr int, u jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := casino_cq_conf(); spd int := 0; k text; tr boolean; walk boolean := true; d double precision; cl text;
begin
  if casino_cq_total(u) = 0 or p is null or p_tq is null then return; end if;
  tr := casino_cq_ncls(u, '{transport}') > 0;
  for k in select jsonb_object_keys(u) loop
    continue when casino_cq_n(u, k) <= 0;
    cl := c->'units'->k->>'cls';
    if cl is distinct from 'sol' and cl is distinct from 'espion' then walk := false; end if;
    if not (cl = 'sol' and tr) then spd := greatest(spd, coalesce(casino_cq_speed(p, k), 60)); end if;
  end loop;
  d := case when walk then casino_cq_travel(p_fq, p_fr, p_tq, p_tr) else casino_cq_dist(p_fq, p_fr, p_tq, p_tr) end;
  insert into casino_cq_moves(player_id, kind, fq, fr, tq, tr, units, arrive)
    values (p, 'retour', p_fq, p_fr, p_tq, p_tr, u, now() + make_interval(secs => d * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(p, 'logi'))));
end $$;

/* ------------------------------------------------------------------ combats */
create or replace function casino_cq_resolve(m casino_cq_moves) returns text language plpgsql security definer set search_path to 'public' as $$
declare t casino_cq_tiles; parts casino_cq_moves[]; j casino_cq_moves; att jsonb; tot jsonb := '{}'; a double precision := 0; d double precision; air boolean; dca int;
        loss double precision; foe uuid; who text; loot jsonb := '{}'; k text; v numeric; fme casino_cq_players; me casino_cq_players; pw double precision; share double precision;
        boats jsonb; jp double precision; ch double precision; c jsonb := casino_cq_conf(); sh timestamptz; daa double precision := 0; aaa double precision; icp double precision := 0;
        lf double precision;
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

  boats := casino_cq_pick(m.units, '{transport}');
  att := casino_cq_pick(m.units, '{sol,helico,air,mer,espion}');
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
  if casino_cq_ncls(att, '{sol,helico,air,mer}') = 0 and casino_cq_ncls(att, '{espion}') > 0 then
    ch := .75 + .05 * casino_cq_tech(m.player_id, 'rens') - .05 * casino_cq_tech(foe, 'rens') - case when casino_cq_ncls(t.units, '{espion}') > 0 then .15 else 0 end;
    ch := least(.95, greatest(.1, ch));
    if random() < ch then
      insert into casino_cq_intel(player_id, q, r, until)
        select m.player_id, x.q, x.r, now() + make_interval(hours => coalesce((c->>'intel_hours')::int, 6))
          from casino_cq_tiles x where x.q between t.q - 1 and t.q + 1 and x.r between t.r - 1 and t.r + 1 and casino_cq_dist(x.q, x.r, t.q, t.r) <= 1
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
  att := casino_cq_pick(att, '{sol,helico,air,mer}');
  -- case vide et neutre : on la prend
  if foe is null and casino_cq_total(t.units) = 0 and casino_cq_total(att) > 0 and t.building is distinct from 'camp' and t.building is distinct from 'merveille' then
    update casino_cq_tiles set owner = m.player_id, units = att where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    update casino_cq_moves set grp = null where grp = m.id and not done;
    return 'claim';
  end if;
  -- combat : l'attaque et ceux qui l'ont rejointe ; armement et général augmentent la force de chacun
  select array_agg(x order by x.id) into parts from casino_cq_moves x where x.grp = m.id and not x.done;
  update casino_cq_moves set done = true where grp = m.id and not done;
  parts := array[m] || coalesce(parts, '{}');
  foreach j in array parts loop
    tot := casino_cq_add(tot, casino_cq_pick(j.units, '{sol,helico,air,mer}'));
    jp := casino_cq_fight(casino_cq_pick(j.units, '{sol,helico,air,mer}'), 'atk', t.terrain, j.player_id) * (1 + .06 * casino_cq_tech(j.player_id, 'arme'))
          * (1 + case when casino_cq_ncls(j.units, '{mer}') > 0 and casino_cq_ncls(j.units, '{sol}') > 0 then .2 else 0 end)
          * (1 + case when j.gen then .04 * casino_cq_genlvl((select gen_xp from casino_cq_players where player_id = j.player_id)) else 0 end);
    a := a + jp;
  end loop;
  if array_length(parts, 1) > 1 then
    who := (select string_agg(distinct casino_cq_pseudo(x.player_id), ', ') from unnest(parts) x);
  end if;
  air := casino_cq_ncls(tot, '{sol,helico}') = 0;
  d := casino_cq_defense(t);
  if air then
    -- raid : DCA et chasseurs ennemis (à 2 cases) contre l'escorte ; les navires ne craignent pas la DCA
    dca := coalesce((select max(level) from casino_cq_tiles x where x.building = 'dca' and x.owner = foe and foe is not null
                       and x.q between t.q - 2 and t.q + 2 and x.r between t.r - 2 and t.r + 2 and casino_cq_dist(x.q, x.r, t.q, t.r) <= 2), 0);
    if casino_cq_ncls(tot, '{air}') = 0 then dca := 0; end if;
    if foe is not null then
      daa := coalesce((select sum(casino_cq_power(casino_cq_pick(x.units, '{air}'), 'aa')) from casino_cq_tiles x where x.owner = foe
                         and x.q between t.q - 2 and t.q + 2 and x.r between t.r - 2 and t.r + 2 and casino_cq_dist(x.q, x.r, t.q, t.r) <= 2), 0)
             + casino_cq_power(casino_cq_pick(t.units, '{mer}'), 'aa');
    end if;
    aaa := casino_cq_power(tot, 'aa');
    if casino_cq_ncls(tot, '{air}') > 0 then icp := daa / (daa + aaa + 2); end if;
    a := a * (1 - .5 * icp);
    loss := least(.7, a / greatest(d + a, 1));
    lf := least(.6, aaa / (aaa + daa + 2) * .4);
    update casino_cq_tiles set units = casino_cq_add(casino_cq_keep(casino_cq_pick(units, '{sol,helico,mer,transport,espion}'), loss), casino_cq_keep(casino_cq_pick(units, '{air}'), lf))
     where q = t.q and r = t.r;
    foreach j in array parts loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_add(
        casino_cq_keep(casino_cq_pick(j.units, '{air}'), least(.9, (.1 + .25 * dca) * case when (select doctrine from casino_cq_players where player_id = j.player_id) = 'aviation' then .5 else 1 end + .6 * icp)),
        casino_cq_keep(casino_cq_pick(j.units, '{mer}'), case when t.building in ('port', 'tour', 'forteresse') then .15 else .05 end)),
        casino_cq_pick(j.units, '{transport,espion}')));
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('raid', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
      format('%s de %s sur %s : %s %% de la garnison détruite%s%s.', case when casino_cq_ncls(tot, '{air}') = 0 then 'Bombardement naval' when casino_cq_ncls(tot, '{mer}') > 0 then 'Attaque aéronavale' else 'Raid aérien' end,
             who, coalesce(casino_cq_pseudo(foe), 'les bandits'), round(loss * 100),
             case when dca > 0 then ', la DCA a riposté' else '' end, case when icp > .1 then ', les chasseurs ennemis ont intercepté' else '' end));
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
        share := casino_cq_power(casino_cq_pick(j.units, '{sol,helico,air,mer}'), 'atk') / greatest(casino_cq_power(tot, 'atk'), .01);
        perform casino_cq_give(j.player_id, jsonb_build_object('or', floor((loot->>'or')::numeric * share), 'acier', floor((loot->>'acier')::numeric * share),
                                                                'petrole', floor((loot->>'petrole')::numeric * share)), true);
        perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(casino_cq_pick(j.units, '{sol,helico,air,mer}'), loss), casino_cq_pick(j.units, '{transport}')));
      end loop;
      update casino_cq_tiles set units = '{}' where q = t.q and r = t.r;
      insert into casino_cq_events(kind, q, r, players, text) values ('pillage', t.q, t.r, array(select distinct x.player_id from unnest(parts) x) || foe,
        format('%s %s pillé le quartier général de %s : %s or, %s acier, %s pétrole.', who, case when array_length(parts, 1) > 1 then 'ont' else 'a' end,
               casino_cq_pseudo(foe), loot->>'or', loot->>'acier', loot->>'petrole'));
      return 'pillage';
    end if;
    update casino_cq_tiles set owner = m.player_id, units = casino_cq_keep(casino_cq_pick(m.units, '{sol,helico,air,mer}'), loss),
      level = case when building in ('merveille', 'camp') then level when building is not null then greatest(1, level - 1) else 0 end where q = t.q and r = t.r;
    delete from casino_cq_cedes where q = t.q and r = t.r;
    perform casino_cq_back(m.player_id, t.q, t.r, m.fq, m.fr, boats);
    foreach j in array parts[2:] loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(casino_cq_pick(j.units, '{sol,helico,air,mer}'), loss), casino_cq_pick(j.units, '{transport}')));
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
    perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_pick(j.units, '{transport}'), casino_cq_keep(casino_cq_pick(j.units, '{mer}'), .5)));
  end loop;
  insert into casino_cq_events(kind, q, r, players, text) values ('defense', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
    format('%s repoussé l''attaque de %s (%s).', case when foe is null then 'Les bandits ont' else casino_cq_pseudo(foe) || ' a' end, who, casino_cq_units_txt(tot)));
  return 'defeat';
end $$;

/* ------------------------------------------------------------------ envoi de troupes */
create or replace function casino_cq_send(p_token text, p_fq int, p_fr int, p_tq int, p_tr int, p_units jsonb, p_join bigint default null, p_gen boolean default false) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; c jsonb := casino_cq_conf();
        u jsonb := '{}'; k text; n int; dist int; rng int := 999; spd int := 0; nsol int; nhel int; nair int; nmer int; ntr int; nesp int; need int;
        me casino_cq_players; lead casino_cq_moves; arr timestamptz; mid bigint; ku text; tk text; spy boolean; own boolean; dd double precision; carrier int; cl text;
begin
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr;
  if t.q is null then raise exception 'Case introuvable'; end if;
  for k in select jsonb_object_keys(coalesce(p_units, '{}')) loop
    if not (c->'units' ? k) then raise exception 'Unité inconnue'; end if;
    n := greatest(0, coalesce((p_units->>k)::int, 0));
    if n > casino_cq_n(f.units, k) then raise exception 'Tu n''as que % % sur cette case', casino_cq_n(f.units, k), lower(c->'units'->k->>'name'); end if;
    if n > 0 then u := u || jsonb_build_object(k, n); end if;
  end loop;
  if casino_cq_total(u) = 0 then raise exception 'Choisis au moins une unité'; end if;
  nsol := casino_cq_ncls(u, '{sol}'); nhel := casino_cq_ncls(u, '{helico}'); nair := casino_cq_ncls(u, '{air}');
  nmer := casino_cq_ncls(u, '{mer}'); ntr := casino_cq_ncls(u, '{transport}'); nesp := casino_cq_ncls(u, '{espion}');
  if nesp > 0 and casino_cq_total(u) > nesp then raise exception 'Les éclaireurs partent seuls'; end if;
  spy := nesp > 0 and not casino_cq_friend(t.owner, pl.id);
  own := t.owner = pl.id;
  dist := casino_cq_dist(p_fq, p_fr, p_tq, p_tr);
  if dist = 0 then raise exception 'Choisis une autre case'; end if;
  if t.terrain = 'eau' then raise exception 'On ne s''arrête pas sur l''eau : choisis une case de terre'; end if;
  if t.terrain = 'sommet' then raise exception 'Ces sommets sont infranchissables : personne ne peut s''y poser'; end if;
  if ntr + nmer > 0 and not (casino_cq_coast(p_fq, p_fr) and casino_cq_coast(p_tq, p_tr)) then
    raise exception 'Les bateaux et les navires partent et arrivent au bord de la mer ou d''une rivière'; end if;
  if ntr > 0 and nsol + nhel + nair + nmer = 0 and not casino_cq_friend(t.owner, pl.id) then
    raise exception 'Les bateaux de transport ne se battent pas : ils portent des troupes (ajoute des navires pour bombarder)'; end if;
  -- à pied : jamais à travers les sommets ; la mer se traverse en bateau de transport
  if nsol + nesp > 0 and casino_cq_blocked(p_fq, p_fr, p_tq, p_tr) then
    raise exception 'Une chaîne de sommets bloque le passage : contourne-la, prends la mer ou envoie des hélicoptères'; end if;
  if nsol > 0 then
    need := ceil(casino_cq_load(u) / casino_cq_boatcap(pl.id));
    if ntr < need and casino_cq_wet(p_fq, p_fr, p_tq, p_tr) then
      raise exception 'Il y a de l''eau sur le chemin : il faut % bateau% de transport pour ces troupes (% places chacun)',
        need, case when need > 1 then 'x' else '' end, casino_cq_boatcap(pl.id); end if;
  end if;
  -- portée : la plus courte des unités envoyées (+ porte-avions pour les avions) ; illimitée vers ses propres cases
  carrier := coalesce((select max((c->'units'->x->>'carrier')::int) from jsonb_object_keys(f.units) x where casino_cq_n(f.units, x) > 0), 0);
  tk := (select x from jsonb_object_keys(u) x where c->'units'->x->>'cls' = 'transport' limit 1);
  for k in select jsonb_object_keys(u) loop
    cl := c->'units'->k->>'cls';
    ku := case when cl = 'sol' and tk is not null then tk else k end;
    rng := least(rng, (c->'units'->ku->>'range')::int + case when cl in ('air', 'helico') then carrier else 0 end);
    spd := greatest(spd, casino_cq_speed(pl.id, ku));
  end loop;
  if dist > rng and not own then raise exception 'Trop loin : % cases au maximum pour ces unités (pas de limite vers tes propres cases)', rng; end if;
  if not spy and t.owner is not null and t.owner <> pl.id and not casino_cq_friend(t.owner, pl.id) then
    select * into me from casino_cq_players where player_id = t.owner;
    if me.shield_until > now() then raise exception 'Ce joueur est encore protégé (nouveau sur la carte)'; end if;
    if not casino_cq_atwar(pl.id, t.owner) then
      if exists (select 1 from casino_cq_wars w where w.a = least(pl.id, t.owner) and w.b = greatest(pl.id, t.owner)) then
        raise exception 'La guerre contre % commence le %', casino_cq_pseudo(t.owner),
          (select to_char((w.at + make_interval(secs => casino_cq_warhours() * 3600)) at time zone 'Europe/Paris', 'DD/MM à HH24:MI')
             from casino_cq_wars w where w.a = least(pl.id, t.owner) and w.b = greatest(pl.id, t.owner));
      end if;
      raise exception 'Déclare d''abord la guerre à % : les combats commencent % h après', casino_cq_pseudo(t.owner), rtrim(rtrim(round(casino_cq_warhours(), 1)::text, '0'), '.');
    end if;
    update casino_cq_players set shield_until = null where player_id = pl.id and shield_until > now();
  end if;
  if p_gen then
    if nsol + nhel = 0 then raise exception 'Le général accompagne des troupes au sol ou des hélicoptères'; end if;
    if not exists (select 1 from casino_cq_players where player_id = pl.id and gen_q = p_fq and gen_r = p_fr) then raise exception 'Ton général n''est pas sur cette case'; end if;
  end if;
  dd := case when nsol + nesp = casino_cq_total(u) then casino_cq_travel(p_fq, p_fr, p_tq, p_tr) else dist end;
  arr := now() + make_interval(secs => dd * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(pl.id, 'logi')));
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

/* ------------------------------------------------------------------ formation, chantiers, missiles */
create or replace function casino_cq_train(p_token text, p_q int, p_r int, p_unit text, p_n int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); c jsonb := casino_cq_conf(); u jsonb := c->'units'->p_unit;
        doc text := (select doctrine from casino_cq_players where player_id = pl.id); fam text := u->>'fam';
        dc numeric := case when doc = 'infanterie' and fam = 'inf' then .8 when doc = 'blindes' and fam = 'char' then .9 else 1 end;
        lv int := coalesce((u->>'lvl')::int, 1); start timestamptz; ready timestamptz;
begin
  if u is null then raise exception 'Unité inconnue'; end if;
  if t.building is distinct from u->>'from' then raise exception 'Il faut un bâtiment « % » pour former des %', c->'buildings'->(u->>'from')->>'name', lower(u->>'name'); end if;
  if t.level < 1 then raise exception 'Ce bâtiment est encore en chantier'; end if;
  if t.level < lv then raise exception 'Il faut % niveau % pour former des %', lower(c->'buildings'->(u->>'from')->>'name'), lv, lower(u->>'name'); end if;
  if p_n is null or p_n < 1 or p_n > 200 then raise exception 'Entre 1 et 200 unités à la fois'; end if;
  perform casino_cq_pay(pl.id, u->'cost', p_n * dc);
  start := greatest(now(), coalesce((select max(ready_at) from casino_cq_train where q = p_q and r = p_r and not done), now()));
  ready := start + make_interval(secs => p_n * (u->>'train')::numeric / t.level * (1 - .08 * casino_cq_tech(pl.id, 'forma'))
                                         * case when doc = 'infanterie' and fam = 'inf' then .8 else 1 end / (c->>'speed')::numeric);
  insert into casino_cq_train(player_id, q, r, unit, n, ready_at) values (pl.id, p_q, p_r, p_unit, p_n, ready);
  perform casino_cq_progress(pl.id, 'train', p_n);
  return jsonb_build_object('ready_at', ready);
end $$;

create or replace function casino_cq_builders(p uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select coalesce((casino_cq_conf()->>'builders')::int, 2) + case when casino_cq_tech(p, 'inge') >= 3 then 1 else 0 end $$;

create or replace function casino_cq_slot(p uuid) returns void language plpgsql security definer set search_path to 'public' as $$
declare n int := casino_cq_builders(p);
begin
  if (select count(*) from casino_cq_tiles where owner = p and build_until is not null) >= n then
    raise exception 'Tes % chantiers sont occupés : attends qu''un se termine%', n, case when casino_cq_tech(p, 'inge') < 3 then ' (Ingénierie niveau 3 : un chantier de plus)' else '' end;
  end if;
end $$;

create or replace function casino_cq_build(p_token text, p_q int, p_r int, p_building text) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); b jsonb := casino_cq_conf()->'buildings'->p_building;
        jt int := coalesce((casino_cq_conf()->'jetons'->>p_building)::int, 0);
begin
  if b is null or p_building = 'qg' or (b->>'special')::boolean then raise exception 'Bâtiment inconnu'; end if;
  if t.building is not null then raise exception 'Il y a déjà un bâtiment ici'; end if;
  if t.terrain in ('eau', 'sommet') then raise exception 'On ne construit pas ici'; end if;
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
    if not casino_cq_atwar(pl.id, t.owner) then raise exception 'Il faut être en guerre contre % (déclarée depuis % h) pour tirer', casino_cq_pseudo(t.owner), rtrim(rtrim(round(casino_cq_warhours(), 1)::text, '0'), '.'); end if;
  end if;
  hit := t.building is not null and t.building not in ('qg', 'merveille', 'camp');
  update casino_cq_players set missile_at = now(), shield_until = case when shield_until > now() then null else shield_until end where player_id = pl.id;
  update casino_cq_tiles set units = casino_cq_keep(units, kill),
         building = case when hit and level <= 1 then null else building end,
         level = case when not hit then level when level <= 1 then 0 else level - 1 end,
         build_until = case when hit then null else build_until end, build_to = case when hit then null else build_to end
   where q = p_tq and r = p_tr;
  txt := format('%s a tiré un missile sur %s : %s %% de la garnison détruite%s.', pl.pseudo, coalesce(casino_cq_pseudo(t.owner), 'les bandits'), round(kill * 100),
    case when not hit then ''
         when t.level <= 1 then ', bâtiment détruit (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ')'
         else ', bâtiment endommagé (' || (casino_cq_conf()->'buildings'->t.building->>'name') || ')' end);
  insert into casino_cq_events(kind, q, r, fq, fr, players, text) values ('missile', p_tq, p_tr, p_fq, p_fr, array_remove(array[pl.id, t.owner], null), txt);
  return jsonb_build_object('ok', true, 'text', txt);
end $$;

/* ------------------------------------------------------------------ monde : génération (jusqu'au rayon 150), arrivée, apparitions */
-- requêtes de voisinage par encadrement (q, r) : la clé primaire sert d'index, même avec 68 000 cases
create or replace function casino_cq_generate(p_radius int, p_seed int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
declare q int; r int; src record; cq int; cr int; nq int; nr int; nh real; k2 int; n_riv int; pq int[]; pr int[]; ok boolean; x double precision; y double precision;
        h double precision; d double precision; t text; dep text; u jsonb; k double precision; rn double precision;
begin
  delete from casino_cq_moves; delete from casino_cq_train; delete from casino_cq_events; delete from casino_cq_invites;
  delete from casino_cq_offers; delete from casino_cq_intel; delete from casino_cq_wonder; delete from casino_cq_research; delete from casino_cq_daily;
  delete from casino_cq_chat; delete from casino_cq_wars; delete from casino_cq_cedes;
  delete from casino_cq_players; delete from casino_cq_alliances; delete from casino_cq_tiles;
  insert into casino_cq_world(id, seed, radius, ends_at) values (1, p_seed, p_radius, p_ends_at)
    on conflict (id) do update set seed = excluded.seed, radius = excluded.radius, season = casino_cq_world.season + 1, started_at = now(),
                                   ends_at = excluded.ends_at, finished = false, wonder_at = now(), spawn_at = null;
  for q in -p_radius..p_radius loop
    for r in greatest(-p_radius, -q - p_radius)..least(p_radius, -q + p_radius) loop
      x := q + r / 2.0; y := r * 0.866;
      h := casino_cq_noise(x / 5.5, y / 5.5, p_seed) * .55 + casino_cq_noise(x / 2.6, y / 2.6, p_seed + 7) * .3 + casino_cq_noise(x / 1.2, y / 1.2, p_seed + 13) * .15;
      -- grandes cartes : des continents en plus du relief local
      if p_radius > 40 then h := h * .7 + casino_cq_noise(x / 22, y / 22, p_seed + 3) * .3 + .02; end if;
      d := casino_cq_dist(0, 0, q, r)::double precision / p_radius;
      h := h + .28 - d * d * .75;
      t := case when h < .30 then 'eau' when h < .34 then 'sable' when h < .58 then 'plaine' when h < .79 then 'foret' else 'montagne' end;
      -- chaînes de sommets infranchissables : les lignes de crête d'un bruit lent (avec des cols)
      rn := 1 - abs(casino_cq_noise(x / 7.5, y / 7.5, p_seed + 71) * 2 - 1);
      if t in ('plaine', 'foret', 'montagne') and rn > .945 and d > .07 and casino_cq_hash(q, r, p_seed + 73) > .12 then t := 'sommet'; h := greatest(h, .9); end if;
      k := casino_cq_hash(q, r, p_seed + 99); dep := null; u := '{}';
      if t not in ('eau', 'sommet') and k < .11 then
        dep := case when t = 'montagne' or (t = 'foret' and k < .05) then 'fer' when t = 'sable' or k < .04 then 'petrole' else 'or' end;
        u := jsonb_build_object('s', 4 + floor(casino_cq_hash(q, r, p_seed + 5) * 9)::int);
      end if;
      insert into casino_cq_tiles(q, r, terrain, h, deposit, units) values (q, r, t, greatest(h, .24), dep, u);
    end loop;
  end loop;
  -- rivières : elles partent des hauteurs et descendent vers la mer (ou rejoignent une autre rivière), case par case
  n_riv := greatest(3, p_radius / 3);
  for src in select tt.q sq, tt.r sr from casino_cq_tiles tt where tt.terrain in ('montagne', 'foret') and tt.h > .62 and tt.building is null
             order by casino_cq_hash(tt.q, tt.r, p_seed + 41) limit n_riv * 4 loop
    exit when n_riv <= 0;
    continue when exists (select 1 from casino_cq_tiles y where y.river and y.q between src.sq - 5 and src.sq + 5 and y.r between src.sr - 5 and src.sr + 5
                                                     and casino_cq_dist(y.q, y.r, src.sq, src.sr) <= 5);
    cq := src.sq; cr := src.sr; k2 := 0; pq := array[cq]; pr := array[cr]; ok := false;
    loop
      nq := null;
      select tt.q, tt.r, tt.h, tt.terrain = 'eau' or tt.river into nq, nr, nh, ok from casino_cq_tiles tt
        where tt.q between cq - 1 and cq + 1 and tt.r between cr - 1 and cr + 1 and casino_cq_dist(tt.q, tt.r, cq, cr) = 1 and tt.terrain <> 'sommet'
          and not exists (select 1 from unnest(pq, pr) v(a, b) where v.a = tt.q and v.b = tt.r)
        order by (tt.terrain = 'eau') desc, tt.river desc, tt.h + casino_cq_hash(tt.q, tt.r, p_seed + k2) * .06 limit 1;
      exit when nq is null or ok or k2 > p_radius * 2;
      cq := nq; cr := nr; k2 := k2 + 1; pq := pq || cq; pr := pr || cr;
    end loop;
    if ok and k2 >= 3 then
      update casino_cq_tiles tt set river = true from unnest(pq, pr) v(a, b) where tt.q = v.a and tt.r = v.b;
      n_riv := n_riv - 1;
    end if;
  end loop;
  perform casino_cq_place_wonder();
end $$;

-- arrivée d'un joueur : près des autres (6 à 16 cases du plus proche) pour qu'ils se rencontrent, jamais collé ; couleurs vives (pas de vert, de gris ni de marron)
create or replace function casino_cq_palette() returns text[] language sql immutable as $$
  select array['#e5484d','#3f6fd1','#8e5cd8','#ff8a1f','#d6338a','#ffd23f','#ff6fb5','#5b5bff','#b0124a','#b48cff',
               '#a020f0','#1e3a8a','#ff3d00','#e879f9','#60a5fa','#f2f2f2','#c026d3','#7f1d1d','#0047ab','#ffb703'] $$;

create or replace function casino_cq_join(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles; col text; q0 int; q1 int; r0 int; r1 int;
begin
  if exists (select 1 from casino_cq_players where player_id = pl.id) then raise exception 'Tu es déjà sur la carte'; end if;
  select coalesce(min(hq_q) - 16, -20), coalesce(max(hq_q) + 16, 20), coalesce(min(hq_r) - 16, -20), coalesce(max(hq_r) + 16, 20)
    into q0, q1, r0, r1 from casino_cq_players;
  -- candidats : autour des QG existants (ou du centre pour le premier), puis n'importe où
  select x.* into t from casino_cq_tiles x
   where x.terrain in ('plaine', 'foret', 'sable') and x.owner is null and x.units = '{}' and x.building is null
     and x.q between q0 and q1 and x.r between r0 and r1
     and (exists (select 1 from casino_cq_players h where x.q between h.hq_q - 16 and h.hq_q + 16 and x.r between h.hq_r - 16 and h.hq_r + 16
                    and casino_cq_dist(x.q, x.r, h.hq_q, h.hq_r) between 6 and 16)
          or not exists (select 1 from casino_cq_players))
     and not exists (select 1 from casino_cq_tiles y where y.owner is not null and y.q between x.q - 4 and x.q + 4 and y.r between x.r - 4 and x.r + 4
                       and casino_cq_dist(x.q, x.r, y.q, y.r) <= 4)
     and (select count(*) from casino_cq_tiles z where z.q between x.q - 1 and x.q + 1 and z.r between x.r - 1 and x.r + 1
            and casino_cq_dist(x.q, x.r, z.q, z.r) = 1 and z.terrain not in ('eau', 'sommet')) >= 4
   order by random() limit 1;
  if t.q is null then
    select x.* into t from (select * from casino_cq_tiles where terrain in ('plaine', 'foret', 'sable') and owner is null and units = '{}' and building is null
                              order by random() limit 600) x
     where not exists (select 1 from casino_cq_tiles y where y.owner is not null and y.q between x.q - 4 and x.q + 4 and y.r between x.r - 4 and x.r + 4
                         and casino_cq_dist(x.q, x.r, y.q, y.r) <= 4)
       and (select count(*) from casino_cq_tiles z where z.q between x.q - 1 and x.q + 1 and z.r between x.r - 1 and x.r + 1
              and casino_cq_dist(x.q, x.r, z.q, z.r) = 1 and z.terrain not in ('eau', 'sommet')) >= 4
     limit 1;
  end if;
  if t.q is null then raise exception 'Plus de place sur la carte : demande à un admin d''agrandir le monde'; end if;
  select c into col from unnest(casino_cq_palette()) c where c not in (select color from casino_cq_players) order by random() limit 1;
  insert into casino_cq_players(player_id, color, shield_until, hq_q, hq_r)
    values (pl.id, coalesce(col, (casino_cq_palette())[1 + floor(random() * 20)::int]),
            now() + make_interval(hours => (casino_cq_conf()->>'shield_hours')::int), t.q, t.r);
  update casino_cq_tiles set owner = pl.id, building = 'qg', level = 1, units = '{"s":12}' where q = t.q and r = t.r;
  update casino_cq_tiles set owner = pl.id where q between t.q - 1 and t.q + 1 and r between t.r - 1 and t.r + 1 and casino_cq_dist(q, r, t.q, t.r) = 1
     and terrain not in ('eau', 'sommet') and owner is null and units = '{}';
  insert into casino_cq_events(kind, q, r, players, text) values ('info', t.q, t.r, array[pl.id], pl.pseudo || ' débarque sur la carte.');
  return jsonb_build_object('q', t.q, 'r', t.r);
end $$;

-- toutes les heures : camps de pillards et trésors (plus nombreux sur les grandes cartes), trésors expirés, raids des camps
create or replace function casino_cq_spawn() returns void language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world; c jsonb := casino_cq_conf(); dy numeric; n int; i int; t casino_cq_tiles; lv int; cp casino_cq_tiles; tg casino_cq_tiles; u jsonb; res text; amt int;
begin
  select * into w from casino_cq_world where id = 1 for update;
  if w.id is null or w.finished then return; end if;
  update casino_cq_world set spawn_at = now() where id = 1;
  update casino_cq_tiles set treasure = null, expires_at = null where treasure is not null and expires_at <= now();
  dy := extract(epoch from now() - w.started_at) / 86400;
  n := coalesce((c->'camps'->>'count')::int, 4) + w.radius / 15 + (select count(*) from casino_cq_players)::int / 4 - (select count(*) from casino_cq_tiles where building = 'camp')::int;
  for i in 1..greatest(n, 0) loop
    select x.* into t from (select * from casino_cq_tiles where terrain not in ('eau', 'sommet') and owner is null and building is null and deposit is null
                              and units = '{}' and treasure is null order by random() limit 300) x
     where not exists (select 1 from casino_cq_tiles y where y.owner is not null and y.q between x.q - 3 and x.q + 3 and y.r between x.r - 3 and x.r + 3
                         and casino_cq_dist(x.q, x.r, y.q, y.r) <= 3)
     limit 1;
    exit when t.q is null;
    lv := least(3, 1 + floor(dy / 4)::int + case when random() < .3 then 1 else 0 end);
    u := casino_cq_add('{}', jsonb_build_object('s', round((12 + 10 * lv) * (1 + dy / 5)), 'c', case when lv >= 2 then round(2 * lv * (1 + dy / 6)) else 0 end));
    update casino_cq_tiles set building = 'camp', level = lv, units = u,
           loot = jsonb_build_object('or', 300 * lv + round(dy * 40), 'acier', 120 * lv + round(dy * 15), 'petrole', 80 * lv + round(dy * 10))
     where q = t.q and r = t.r;
  end loop;
  for cp in select * from casino_cq_tiles where building = 'camp' loop
    continue when random() > coalesce((c->'camps'->>'raid_chance')::numeric, .35);
    select x.* into tg from casino_cq_tiles x join casino_cq_players p on p.player_id = x.owner
     where x.building is distinct from 'qg' and x.building is distinct from 'merveille' and (p.shield_until is null or p.shield_until < now())
       and x.q between cp.q - 5 and cp.q + 5 and x.r between cp.r - 5 and cp.r + 5 and casino_cq_dist(x.q, x.r, cp.q, cp.r) <= 5
     order by casino_cq_dist(x.q, x.r, cp.q, cp.r), random() limit 1;
    continue when tg.q is null;
    u := casino_cq_keep(casino_cq_pick(cp.units, '{sol}') - 'c' - 'l' - 'h', .6);
    continue when casino_cq_total(u) < 3;
    update casino_cq_tiles set units = casino_cq_add(units, (select jsonb_object_agg(key, -(value::int)) from jsonb_each_text(u))) where q = cp.q and r = cp.r;
    insert into casino_cq_moves(player_id, fq, fr, tq, tr, units, arrive)
      values (null, cp.q, cp.r, tg.q, tg.r, u, now() + make_interval(secs => casino_cq_dist(cp.q, cp.r, tg.q, tg.r) * 60 / (c->>'speed')::numeric));
  end loop;
  n := coalesce((c->'treasures'->>'count')::int, 3) + w.radius / 10 + (select count(*) from casino_cq_players)::int / 5 - (select count(*) from casino_cq_tiles where treasure is not null)::int;
  for i in 1..greatest(n, 0) loop
    select x.* into t from casino_cq_tiles x
     where x.terrain not in ('eau', 'sommet') and x.owner is null and x.building is null and x.units = '{}' and x.treasure is null
     order by random() limit 1;
    exit when t.q is null;
    res := (array['or', 'or', 'acier', 'petrole'])[1 + floor(random() * 4)::int];
    amt := round((200 + random() * 400) * case res when 'or' then 1 else .6 end * (1 + dy / 7));
    update casino_cq_tiles set treasure = jsonb_build_object(res, amt),
           expires_at = now() + make_interval(hours => coalesce((c->'treasures'->>'hours')::int, 24))
     where q = t.q and r = t.r;
  end loop;
end $$;

/* ------------------------------------------------------------------ vision : ses cases, celles de l'alliance, et ce qu'ont repéré les éclaireurs de l'alliance */
create or replace function casino_cq_vis(p uuid) returns table(q int, r int) language sql stable security definer set search_path to 'public' as $$
  with me as (select alliance_id al from casino_cq_players where player_id = p),
  team as (select p id union select x.player_id from casino_cq_players x, me where me.al is not null and x.alliance_id = me.al),
  own as (select t.q, t.r, 2 + coalesce(rs.level, 0) / 2 v
            from casino_cq_tiles t left join casino_cq_research rs on rs.player_id = t.owner and rs.tech = 'rens'
           where t.owner in (select id from team))
  select distinct o.q + dq, o.r + dr from own o, generate_series(-4, 4) dq, generate_series(-4, 4) dr
   where (abs(dq) + abs(dr) + abs(dq + dr)) / 2 <= o.v
  union
  select i.q, i.r from casino_cq_intel i where i.player_id in (select id from team) and i.until > now() $$;

/* ------------------------------------------------------------------ chat : alliance ('al') ou général ('gen', tous les joueurs de la carte) */
drop function if exists casino_cq_chat_send(text, text, int, int);
create or replace function casino_cq_chat_send(p_token text, p_text text, p_q int default null, p_r int default null, p_chan text default 'al') returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token, false); me casino_cq_players; tx text := btrim(coalesce(p_text, '')); mid bigint; al bigint;
begin
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is null then raise exception 'Rejoins d''abord la carte'; end if;
  al := case when coalesce(p_chan, 'al') = 'gen' then null else me.alliance_id end;
  if coalesce(p_chan, 'al') <> 'gen' and al is null then raise exception 'Le chat d''alliance est réservé aux membres d''une alliance : utilise le chat général'; end if;
  if length(tx) = 0 and p_q is null then raise exception 'Message vide'; end if;
  if length(tx) > 300 then raise exception 'Message trop long (300 caractères au maximum)'; end if;
  if me.chat_at > now() - interval '2 seconds' then raise exception 'Doucement : attends un peu avant le message suivant'; end if;
  if p_q is not null and not exists (select 1 from casino_cq_tiles where q = p_q and r = p_r) then raise exception 'Case introuvable'; end if;
  update casino_cq_players set chat_at = now() where player_id = pl.id;
  insert into casino_cq_chat(alliance_id, player_id, text, q, r) values (al, pl.id, tx, p_q, case when p_q is null then null else p_r end) returning id into mid;
  delete from casino_cq_chat where alliance_id is not distinct from al
     and id < (select min(id) from (select id from casino_cq_chat where alliance_id is not distinct from al order by id desc limit 300) z);
  return jsonb_build_object('id', mid);
end $$;

create or replace function casino_admin_cq_chat(p text, p_action text, p_id bigint default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if p_action = 'delete' then delete from casino_cq_chat where id = p_id; return jsonb_build_object('ok', true); end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', ch.id, 'at', ch.at, 'tag', coalesce(a.tag, 'TOUS'), 'alliance', coalesce(a.name, 'Chat général'),
                                                       'pseudo', casino_cq_pseudo(ch.player_id), 't', ch.text) order by ch.id desc)
                   from (select * from casino_cq_chat order by id desc limit 200) ch left join casino_cq_alliances a on a.id = ch.alliance_id), '[]');
end $$;

/* ------------------------------------------------------------------ état envoyé au joueur */
create or replace function casino_cq_state(p_token text, p_since bigint default 0) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token, false); me casino_cq_players := casino_cq_collect(pl.id); w casino_cq_world; v bigint; fog boolean;
        vis jsonb; seen jsonb; tl jsonb; mp jsonb;
begin
  select * into w from casino_cq_world;
  v := (select last_value from casino_cq_ver);
  fog := coalesce((casino_cq_conf()->>'fog')::boolean, true) and me.player_id is not null and not w.finished;
  create temp table if not exists cq_vis(q int, r int) on commit drop;
  truncate cq_vis;
  if fog then insert into cq_vis select * from casino_cq_vis(pl.id); end if;
  -- premier chargement : le relief de toute la carte en chaînes compactes (1 caractère par case, ordre q puis r),
  -- puis seulement les cases « vivantes » ; ensuite, les cases modifiées depuis p_since
  if coalesce(p_since, 0) = 0 then
    select jsonb_build_object('t', string_agg(case terrain when 'eau' then 'e' when 'sable' then 's' when 'plaine' then 'p' when 'foret' then 'f' when 'montagne' then 'm' else 'x' end, '' order by q, r),
                              'h', string_agg(substr('0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_', 1 + least(63, greatest(0, round((h - .2) / .016)::int)), 1), '' order by q, r),
                              'd', string_agg(case deposit when 'or' then 'o' when 'fer' then 'f' when 'petrole' then 'p' else '.' end, '' order by q, r),
                              'v', string_agg(case when river then '1' else '0' end, '' order by q, r))
      into mp from casino_cq_tiles;
  end if;
  tl := coalesce((select jsonb_agg(jsonb_build_array(q, r, terrain, round(h::numeric, 3), deposit, owner, building, level,
                                                      case when fog then null else units end, build_until, build_to, treasure, river, road))
                    from casino_cq_tiles where ver > coalesce(p_since, 0)
                     and (coalesce(p_since, 0) > 0 or owner is not null or building is not null or treasure is not null or road or (not fog and units <> '{}'))), '[]');
  if fog then
    vis := coalesce((select jsonb_agg(z.x) from (select unnest(array[q, r]) x from cq_vis) z), '[]');
    seen := coalesce((select jsonb_object_agg(t.q || ',' || t.r, case when casino_cq_friend(t.owner, pl.id) then t.units else casino_cq_nostealth(t.units) end)
                        from casino_cq_tiles t join cq_vis x on x.q = t.q and x.r = t.r where t.units <> '{}'), '{}');
  end if;
  return jsonb_build_object(
    'now', now(), 'ver', v, 'season', w.season, 'test', w.test, 'opens_at', case when w.opens_at > now() then w.opens_at end, 'radius', w.radius,
    'ends_at', w.ends_at, 'finished', w.finished, 'started_at', w.started_at,
    'results', case when w.finished then (select results from casino_cq_seasons where season = w.season) end,
    'conf', case when coalesce(p_since, 0) = 0 then casino_cq_conf() - 'enabled' end,
    'fog', fog, 'vis', vis, 'seen', seen,
    'map', mp, 'tiles', tl,
    'moves', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'p', player_id, 'k', kind, 'f', array[fq, fr], 't', array[tq, tr],
                                               'u', case when mv.player_id is null or casino_cq_friend(mv.player_id, pl.id) then units else casino_cq_nostealth(units) end,
                                               'd', depart, 'a', arrive, 'g', grp, 'gen', gen))
               from casino_cq_moves mv where not done
                and (mv.player_id is null or casino_cq_friend(mv.player_id, pl.id) or casino_cq_total(casino_cq_nostealth(mv.units)) > 0)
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
    'gchat', case when me.player_id is null then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id', ch.id, 'p', ch.player_id, 'at', ch.at, 't', ch.text, 'q', ch.q, 'r', ch.r) order by ch.id)
               from (select * from casino_cq_chat where alliance_id is null order by id desc limit 60) ch), '[]') end,
    'wars', coalesce((select jsonb_agg(jsonb_build_object('p', case when wa.a = pl.id then wa.b else wa.a end, 'by', wa.by_id, 'at', wa.at,
                                                          'ready', wa.at + make_interval(secs => casino_cq_warhours() * 3600),
                                                          'peace_me', pl.id = any(wa.peace), 'peace_them', cardinality(array_remove(wa.peace, pl.id)) > 0))
               from casino_cq_wars wa where pl.id in (wa.a, wa.b)), '[]'),
    'cedes', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'from', o.from_id, 'to', o.to_id, 'q', o.q, 'r', o.r, 'at', o.at) order by o.id)
               from casino_cq_cedes o where pl.id in (o.from_id, o.to_id)), '[]'),
    'chat', case when me.alliance_id is null then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id', ch.id, 'p', ch.player_id, 'at', ch.at, 't', ch.text, 'q', ch.q, 'r', ch.r) order by ch.id)
               from (select * from casino_cq_chat where alliance_id = me.alliance_id order by id desc limit 60) ch), '[]') end,
    'me', case when me.player_id is null then null else jsonb_build_object('id', pl.id, 'res', me.res, 'rates', casino_cq_rates(pl.id), 'cap', casino_cq_cap(pl.id),
            'shield', me.shield_until, 'hq', array[me.hq_q, me.hq_r], 'color', me.color, 'coins', pl.coins, 'al', me.alliance_id, 'missile_at', me.missile_at,
            'invites', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'tag', a.tag, 'by', casino_cq_pseudo(i.by_id)))
                                 from casino_cq_invites i join casino_cq_alliances a on a.id = i.alliance_id where i.player_id = pl.id), '[]'),
            'exch', case when me.exch_day = casino_today() then me.exch_jetons else 0 end,
            'qg', casino_cq_qglvl(pl.id), 'doctrine', me.doctrine, 'doctrine_at', me.doctrine_at, 'boatcap', casino_cq_boatcap(pl.id),
            'builders', casino_cq_builders(pl.id),
            'tech', coalesce((select jsonb_object_agg(tech, level) from casino_cq_research where player_id = pl.id), '{}'),
            'rs', case when me.research_until is not null then jsonb_build_object('k', me.research_tech, 'at', me.research_until) end,
            'gen', jsonb_build_object('q', me.gen_q, 'r', me.gen_r, 'xp', me.gen_xp, 'lvl', casino_cq_genlvl(me.gen_xp)),
            'wonder_pts', round(me.wonder_pts),
            'daily', case when not w.finished then casino_cq_daily_get(pl.id) end,
            'gift', case when me.gift_day = casino_today() then me.gift_sent else '{}' end,
            'intel', coalesce((select jsonb_agg(jsonb_build_array(q, r, until)) from casino_cq_intel where player_id = pl.id and until > now()), '[]')) end);
end $$;
create or replace function casino_admin_cq_new(p text, p_radius int, p_ends_at timestamptz default null, p_test boolean default false) returns void language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world;
begin
  perform casino_need_admin(p);
  if p_radius < 8 or p_radius > 150 then raise exception 'Taille du monde : entre 8 et 150'; end if;
  if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date de fin doit être dans le futur'; end if;
  perform casino_cq_tick();
  if exists (select 1 from casino_cq_world where not finished) and exists (select 1 from casino_cq_players) then perform casino_cq_finish(); end if;
  -- saison de test : pas de date de fin par défaut
  perform casino_cq_generate(p_radius, floor(random() * 100000)::int,
                             case when p_test then p_ends_at else coalesce(p_ends_at, now() + make_interval(days => coalesce((casino_cq_conf()->>'season_days')::int, 14))) end);
  -- numéro : le suivant des saisons qui ont vraiment compté
  update casino_cq_world set test = coalesce(p_test, false), season = coalesce((select max(season) from casino_cq_seasons), 0) + 1 where id = 1;
end $$;

/* ------------------------------------------------------------------ saison en cours */
-- couleurs proches du terrain (vert, gris, marron) : remplacées par une couleur vive de la palette
do $$ declare x record; col text;
begin
  for x in select player_id, color from casino_cq_players where not (color = any(casino_cq_palette())) order by joined_at loop
    select c into col from unnest(casino_cq_palette()) c where c not in (select color from casino_cq_players) limit 1;
    exit when col is null;
    update casino_cq_alliances set color = col where leader = x.player_id and color = x.color;
    update casino_cq_players set color = col where player_id = x.player_id;
  end loop;
end $$;

/* ------------------------------------------------------------------ droits */
revoke all on function casino_cq_pick(jsonb, text[]), casino_cq_ncls(jsonb, text[]), casino_cq_nostealth(jsonb), casino_cq_load(jsonb), casino_cq_docmul(text, text, text),
  casino_cq_line(int, int, int, int), casino_cq_travel(int, int, int, int), casino_cq_blocked(int, int, int, int), casino_cq_wet(int, int, int, int),
  casino_cq_warhours(), casino_cq_atwar(uuid, uuid), casino_cq_builders(uuid), casino_cq_palette(),
  casino_cq_total(jsonb), casino_cq_add(jsonb, jsonb), casino_cq_keep(jsonb, double precision), casino_cq_power(jsonb, text), casino_cq_units_txt(jsonb),
  casino_cq_fight(jsonb, text, text, uuid), casino_cq_speed(uuid, text), casino_cq_defense(casino_cq_tiles), casino_cq_back(uuid, int, int, int, int, jsonb),
  casino_cq_resolve(casino_cq_moves), casino_cq_generate(int, int, timestamptz), casino_cq_spawn(), casino_cq_vis(uuid), casino_cq_slot(uuid), casino_cq_conf()
  from public, anon, authenticated;
revoke all on function casino_cq_war(text, text, uuid), casino_cq_cede(text, text, jsonb), casino_cq_road(text, int, int, boolean),
  casino_cq_chat_send(text, text, int, int, text), casino_cq_send(text, int, int, int, int, jsonb, bigint, boolean), casino_cq_train(text, int, int, text, int),
  casino_cq_build(text, int, int, text), casino_cq_missile(text, int, int, int, int), casino_cq_join(text), casino_cq_state(text, bigint),
  casino_admin_cq_chat(text, text, bigint), casino_admin_cq_new(text, int, timestamptz, boolean) from public;
grant execute on function casino_cq_war(text, text, uuid), casino_cq_cede(text, text, jsonb), casino_cq_road(text, int, int, boolean),
  casino_cq_chat_send(text, text, int, int, text), casino_cq_send(text, int, int, int, int, jsonb, bigint, boolean), casino_cq_train(text, int, int, text, int),
  casino_cq_build(text, int, int, text), casino_cq_missile(text, int, int, int, int), casino_cq_join(text), casino_cq_state(text, bigint),
  casino_admin_cq_chat(text, text, bigint), casino_admin_cq_new(text, int, timestamptz, boolean) to anon, authenticated;
