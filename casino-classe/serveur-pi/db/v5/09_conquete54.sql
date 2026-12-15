-- ---------------------------------------------------------------- v5.4 / Conquête : marine, rivières, spécialités, doctrines, cartes plus grandes
-- Rejouable. Remplace des fonctions de 06_conquete52.sql (copiées puis modifiées) :
--   navires de guerre (unité « d », formés au port) : bombardent les côtes, escortent les débarquements ;
--   rivières navigables (casino_cq_tiles.river) : bonus de production, ports et bateaux ;
--   spécialités des unités selon le terrain ; doctrine choisie par le joueur ; monde jusqu'au rayon 45.

alter table casino_cq_tiles add column if not exists river boolean not null default false;
alter table casino_cq_players add column if not exists doctrine text;
alter table casino_cq_players add column if not exists doctrine_at timestamptz;
-- saisons de test : pas de récompenses, pas d'historique, le numéro de saison n'avance pas
alter table casino_cq_world add column if not exists test boolean not null default false;
-- les saisons terminées sans aucun joueur ne comptent pas
delete from casino_cq_seasons where results is null or results = '[]'::jsonb;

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
      "e": {"name": "Éclaireurs", "atk": 0,  "def": 0,   "cost": {"or": 40},                   "train": 60,  "speed": 20, "range": 6, "from": "caserne"},
      "d": {"name": "Navires de guerre", "atk": 5, "def": 4, "cost": {"acier": 90, "petrole": 45}, "train": 280, "speed": 26, "range": 9, "from": "port"}
    }'::jsonb,
    'load', '{"s": 1, "c": 4}'::jsonb,
    -- spécialités : multiplicateurs d'attaque (atk) et de défense (def) selon le terrain de la case où se passe le combat
    'specs', '{
      "s": {"txt": "Fort en forêt et en montagne (+25 %)", "atk": {"foret": 1.25, "montagne": 1.25}, "def": {"foret": 1.25, "montagne": 1.25}},
      "c": {"txt": "Écrase tout en plaine et sur la plage (+30 %), peine en forêt et en montagne (−30 %)", "atk": {"plaine": 1.3, "sable": 1.3, "foret": 0.7, "montagne": 0.7}, "def": {"plaine": 1.2, "sable": 1.2}},
      "a": {"txt": "Frappe partout à grande distance, mais ne prend pas de case (raid). La DCA l''abat."},
      "b": {"txt": "Transporte les troupes sur l''eau et sur les rivières (20 places, un char en prend 4)."},
      "e": {"txt": "Espionne une case et ses voisines. Repérés plus souvent si la case a des éclaireurs."},
      "d": {"txt": "Bombarde les côtes et les rivières, escorte les débarquements (+20 % aux troupes débarquées), défend les ports.", "atk": {}, "def": {}}
    }'::jsonb,
    'doctrines', '{
      "infanterie": {"name": "Infanterie", "txt": "Soldats +15 % en combat, 20 % moins chers et plus rapides à former"},
      "blindes":    {"name": "Blindés",    "txt": "Chars +15 % en combat et 10 % moins chers"},
      "aviation":   {"name": "Aviation",   "txt": "Avions +20 % en raid, la DCA ennemie en abat moitié moins"},
      "marine":     {"name": "Marine",     "txt": "Navires de guerre +20 %, bateaux 50 % plus grands, flotte 25 % plus rapide"}
    }'::jsonb,
    'doctrine_days', 3,
    'river_bonus', 15,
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

create or replace function casino_cq_total(u jsonb) returns int language sql immutable as $$
  select casino_cq_n(u, 's') + casino_cq_n(u, 'c') + casino_cq_n(u, 'a') + casino_cq_n(u, 'b') + casino_cq_n(u, 'e') + casino_cq_n(u, 'd') $$;

create or replace function casino_cq_add(a jsonb, b jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, casino_cq_n(a, k) + casino_cq_n(b, k)) filter (where casino_cq_n(a, k) + casino_cq_n(b, k) <> 0), '{}')
  from unnest(array['s', 'c', 'a', 'b', 'e', 'd']) k $$;

create or replace function casino_cq_keep(u jsonb, loss double precision) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, n) filter (where n > 0), '{}')
  from (select k, round(casino_cq_n(u, k) * (1 - least(1, greatest(0, loss))))::int n from unnest(array['s', 'c', 'a', 'b', 'e', 'd']) k) z $$;

create or replace function casino_cq_power(u jsonb, what text) returns double precision language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(casino_cq_n(u, k) * coalesce((casino_cq_conf()->'units'->k->>what)::double precision, 0)), 0) from unnest(array['s', 'c', 'a', 'b', 'e', 'd']) k $$;

create or replace function casino_cq_units_txt(u jsonb) returns text language sql immutable as $$
  select coalesce(nullif(concat_ws(', ', case when casino_cq_n(u, 's') > 0 then casino_cq_n(u, 's') || ' soldat' || case when casino_cq_n(u, 's') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'c') > 0 then casino_cq_n(u, 'c') || ' char' || case when casino_cq_n(u, 'c') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'a') > 0 then casino_cq_n(u, 'a') || ' avion' || case when casino_cq_n(u, 'a') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'b') > 0 then casino_cq_n(u, 'b') || ' bateau' || case when casino_cq_n(u, 'b') > 1 then 'x' else '' end end,
    case when casino_cq_n(u, 'e') > 0 then casino_cq_n(u, 'e') || ' éclaireur' || case when casino_cq_n(u, 'e') > 1 then 's' else '' end end,
    case when casino_cq_n(u, 'd') > 0 then casino_cq_n(u, 'd') || ' navire' || case when casino_cq_n(u, 'd') > 1 then 's' else '' end || ' de guerre' end), ''), 'personne') $$;

-- une case est « côtière » si elle touche la mer, ou si elle est sur une rivière ou à côté
create or replace function casino_cq_coast(p_q int, p_r int) returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from casino_cq_tiles x where casino_cq_dist(x.q, x.r, p_q, p_r) <= 1
                   and (x.river or (x.terrain = 'eau' and casino_cq_dist(x.q, x.r, p_q, p_r) = 1))) $$;

-- force d'une troupe avec les spécialités (terrain) et la doctrine du joueur
create or replace function casino_cq_fight(u jsonb, what text, p_terrain text, p uuid) returns double precision language sql stable security definer set search_path to 'public' as $$
  with c as (select casino_cq_conf() conf), d as (select doctrine from casino_cq_players where player_id = p)
  select coalesce(sum(casino_cq_n(u, k) * coalesce((c.conf->'units'->k->>what)::double precision, 0)
           * coalesce((c.conf->'specs'->k->what->>p_terrain)::double precision, 1)
           * case when (select doctrine from d) = 'infanterie' and k = 's' then 1.15 when (select doctrine from d) = 'blindes' and k = 'c' then 1.15
                  when (select doctrine from d) = 'aviation' and k = 'a' then 1.2 when (select doctrine from d) = 'marine' and k = 'd' then 1.2 else 1 end), 0)
  from c, unnest(array['s', 'c', 'a', 'b', 'e', 'd']) k $$;

-- vitesse (secondes par case) d'un type d'unité pour un joueur : la doctrine Marine accélère la flotte
create or replace function casino_cq_speed(p uuid, k text) returns int language sql stable security definer set search_path to 'public' as $$
  select ceil((casino_cq_conf()->'units'->k->>'speed')::numeric
              * case when k in ('b', 'd') and (select doctrine from casino_cq_players where player_id = p) = 'marine' then .75 else 1 end)::int $$;

-- places dans un bateau
create or replace function casino_cq_boatcap(p uuid) returns int language sql stable security definer set search_path to 'public' as $$
  select ((casino_cq_conf()->'units'->'b'->>'cap')::numeric * case when (select doctrine from casino_cq_players where player_id = p) = 'marine' then 1.5 else 1 end)::int $$;

-- doctrine : au choix une fois, puis changeable tous les « doctrine_days » jours
create or replace function casino_cq_doctrine(p_token text, p_k text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); me casino_cq_players; c jsonb := casino_cq_conf(); dd int := coalesce((c->>'doctrine_days')::int, 3);
begin
  select * into me from casino_cq_players where player_id = pl.id for update;
  if me.player_id is null then raise exception 'Rejoins d''abord la carte'; end if;
  if not (c->'doctrines' ? p_k) then raise exception 'Doctrine inconnue'; end if;
  if me.doctrine = p_k then raise exception 'C''est déjà ta doctrine'; end if;
  if me.doctrine is not null and me.doctrine_at > now() - make_interval(days => dd) then
    raise exception 'Tu pourras changer de doctrine le %', to_char(me.doctrine_at + make_interval(days => dd), 'DD/MM à HH24:MI'); end if;
  update casino_cq_players set doctrine = p_k, doctrine_at = now() where player_id = pl.id;
  return jsonb_build_object('doctrine', p_k);
end $$;

create or replace function casino_cq_rates(p_player uuid) returns jsonb language sql stable security definer set search_path to 'public' as $$
  with c as (select casino_cq_conf() conf),
  b as (select e.key res, casino_cq_at(e.value, t.level) * case when t.river then 1 + coalesce((c.conf->>'river_bonus')::numeric, 15) / 100 else 1 end v
          from casino_cq_tiles t, c, jsonb_each(c.conf->'buildings'->t.building->'prod') e
         where t.owner = p_player and t.building is not null and t.level > 0),
  k as (select (1 + coalesce((select max(casino_cq_at(c.conf->'buildings'->'laboratoire'->'boost', t.level)) from casino_cq_tiles t
                              where t.owner = p_player and t.building = 'laboratoire' and t.level > 0), 0) / 100)
             * (1 + .06 * casino_cq_tech(p_player, 'eco')) m from c)
  select jsonb_build_object('or', round(coalesce(sum(v) filter (where res = 'or'), 0) * (select m from k)),
                            'acier', round(coalesce(sum(v) filter (where res = 'acier'), 0) * (select m from k)),
                            'petrole', round(coalesce(sum(v) filter (where res = 'petrole'), 0) * (select m from k))) from b $$;

create or replace function casino_cq_defense(t casino_cq_tiles) returns double precision language sql stable security definer set search_path to 'public' as $$
  select (casino_cq_fight(t.units - 'a' - 'e' - case when casino_cq_coast(t.q, t.r) then '' else 'd' end, 'def', t.terrain, t.owner)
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

create or replace function casino_cq_back(p uuid, p_fq int, p_fr int, p_tq int, p_tr int, u jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := casino_cq_conf(); spd int := 0; k text;
begin
  if casino_cq_total(u) = 0 or p is null then return; end if;
  foreach k in array array['s', 'c', 'a', 'b', 'e', 'd'] loop
    if casino_cq_n(u, k) > 0 and not (k in ('s', 'c') and casino_cq_n(u, 'b') > 0) then spd := greatest(spd, casino_cq_speed(p, k)); end if;
  end loop;
  insert into casino_cq_moves(player_id, kind, fq, fr, tq, tr, units, arrive)
    values (p, 'retour', p_fq, p_fr, p_tq, p_tr, u,
            now() + make_interval(secs => casino_cq_dist(p_fq, p_fr, p_tq, p_tr) * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(p, 'logi'))));
end $$;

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
    tot := casino_cq_add(tot, j.units - 'b' - 'e');
    jp := casino_cq_fight(j.units - 'b' - 'e', 'atk', t.terrain, j.player_id) * (1 + .06 * casino_cq_tech(j.player_id, 'arme'))
          * (1 + case when casino_cq_n(j.units, 'd') > 0 and casino_cq_n(j.units, 's') + casino_cq_n(j.units, 'c') > 0 then .2 else 0 end)
          * (1 + case when j.gen then .04 * casino_cq_genlvl((select gen_xp from casino_cq_players where player_id = j.player_id)) else 0 end);
    a := a + jp;
  end loop;
  if array_length(parts, 1) > 1 then
    who := (select string_agg(distinct casino_cq_pseudo(x.player_id), ', ') from unnest(parts) x);
  end if;
  air := casino_cq_total(tot - 'a' - 'd') = 0;
  d := casino_cq_defense(t);
  if air then
    dca := coalesce((select max(level) from casino_cq_tiles x where x.building = 'dca' and x.owner = foe and foe is not null and casino_cq_dist(x.q, x.r, t.q, t.r) <= 2), 0);
    if casino_cq_n(tot, 'a') = 0 then dca := 0; end if;   -- bombardement naval : la DCA ne tire pas sur les navires
    loss := least(.7, a / greatest(d + a, 1));
    update casino_cq_tiles set units = casino_cq_keep(units, loss) where q = t.q and r = t.r;
    foreach j in array parts loop
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_add(casino_cq_keep(jsonb_build_object('a', casino_cq_n(j.units, 'a')), least(.8, .1 + .25 * dca) * case when (select doctrine from casino_cq_players where player_id = j.player_id) = 'aviation' then .5 else 1 end),
        casino_cq_keep(jsonb_build_object('d', casino_cq_n(j.units, 'd')), case when exists (select 1 from casino_cq_tiles x where x.q = t.q and x.r = t.r and x.building in ('port', 'tour', 'forteresse')) then .15 else .05 end)), j.units - 's' - 'c' - 'a' - 'd'));
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('raid', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
      format('%s de %s sur %s : %s %% de la garnison détruite%s.', case when casino_cq_n(tot, 'a') = 0 then 'Bombardement naval' when casino_cq_n(tot, 'd') > 0 then 'Attaque aéronavale' else 'Raid aérien' end, who, coalesce(casino_cq_pseudo(foe), 'les bandits'), round(loss * 100),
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
        perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b' - 'e', loss), j.units - 's' - 'c' - 'a' - 'd'));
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
      perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(casino_cq_keep(j.units - 'b' - 'e', loss), j.units - 's' - 'c' - 'a' - 'd'));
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
    perform casino_cq_back(j.player_id, t.q, t.r, j.fq, j.fr, casino_cq_add(j.units - 's' - 'c' - 'a' - 'e' - 'd', casino_cq_keep(jsonb_build_object('d', casino_cq_n(j.units, 'd')), .5)));
  end loop;
  insert into casino_cq_events(kind, q, r, players, text) values ('defense', t.q, t.r, array_remove(array(select distinct x.player_id from unnest(parts) x) || foe, null),
    format('%s repoussé l''attaque de %s (%s).', case when foe is null then 'Les bandits ont' else casino_cq_pseudo(foe) || ' a' end, who, casino_cq_units_txt(tot)));
  return 'defeat';
end $$;

create or replace function casino_cq_generate(p_radius int, p_seed int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
declare q int; r int; src record; cq int; cr int; nq int; nr int; nh real; k2 int; n_riv int; pq int[]; pr int[]; ok boolean; x double precision; y double precision; h double precision; d double precision; t text; dep text; u jsonb; k double precision;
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
  -- rivières : elles partent des hauteurs et descendent vers la mer (ou rejoignent une autre rivière), case par case
  n_riv := greatest(3, p_radius / 3);
  for src in select tt.q sq, tt.r sr from casino_cq_tiles tt where tt.terrain in ('montagne', 'foret') and tt.h > .62 and tt.building is null
             order by casino_cq_hash(tt.q, tt.r, p_seed + 41) limit n_riv * 4 loop
    exit when n_riv <= 0;
    continue when exists (select 1 from casino_cq_tiles y where y.river and casino_cq_dist(y.q, y.r, src.sq, src.sr) <= 5);
    cq := src.sq; cr := src.sr; k2 := 0; pq := array[cq]; pr := array[cr]; ok := false;
    loop
      nq := null;
      select tt.q, tt.r, tt.h, tt.terrain = 'eau' or tt.river into nq, nr, nh, ok from casino_cq_tiles tt
        where casino_cq_dist(tt.q, tt.r, cq, cr) = 1 and not exists (select 1 from unnest(pq, pr) v(a, b) where v.a = tt.q and v.b = tt.r)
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

create or replace function casino_cq_train(p_token text, p_q int, p_r int, p_unit text, p_n int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); t casino_cq_tiles := casino_cq_mine(pl.id, p_q, p_r); u jsonb := casino_cq_conf()->'units'->p_unit;
        doc text := (select doctrine from casino_cq_players where player_id = pl.id);
        dc numeric := case when doc = 'infanterie' and p_unit = 's' then .8 when doc = 'blindes' and p_unit = 'c' then .9 else 1 end;
        start timestamptz; ready timestamptz;
begin
  if u is null then raise exception 'Unité inconnue'; end if;
  if t.building is distinct from u->>'from' then raise exception 'Il faut un bâtiment « % » pour former des %', casino_cq_conf()->'buildings'->(u->>'from')->>'name', lower(u->>'name'); end if;
  if t.level < 1 then raise exception 'Ce bâtiment est encore en chantier'; end if;
  if p_n is null or p_n < 1 or p_n > 200 then raise exception 'Entre 1 et 200 unités à la fois'; end if;
  perform casino_cq_pay(pl.id, u->'cost', p_n * dc);
  start := greatest(now(), coalesce((select max(ready_at) from casino_cq_train where q = p_q and r = p_r and not done), now()));
  ready := start + make_interval(secs => p_n * (u->>'train')::numeric / t.level * (1 - .08 * casino_cq_tech(pl.id, 'forma')) * case when doc = 'infanterie' and p_unit = 's' then .8 else 1 end / (casino_cq_conf()->>'speed')::numeric);
  insert into casino_cq_train(player_id, q, r, unit, n, ready_at) values (pl.id, p_q, p_r, p_unit, p_n, ready);
  perform casino_cq_progress(pl.id, 'train', p_n);
  return jsonb_build_object('ready_at', ready);
end $$;

create or replace function casino_cq_send(p_token text, p_fq int, p_fr int, p_tq int, p_tr int, p_units jsonb, p_join bigint default null, p_gen boolean default false) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; c jsonb := casino_cq_conf();
        u jsonb := '{}'; k text; n int; dist int; rng int := 99; spd int := 0; ground boolean; water boolean := false; boats int; need int; i int;
        lq double precision; lr double precision; me casino_cq_players; lead casino_cq_moves; arr timestamptz; mid bigint; ku text; spy boolean;
begin
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr;
  if t.q is null then raise exception 'Case introuvable'; end if;
  foreach k in array array['s', 'c', 'a', 'b', 'e', 'd'] loop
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
  if (ground or boats > 0 or casino_cq_n(u, 'd') > 0) and t.terrain = 'eau' then raise exception 'On ne s''arrête pas sur l''eau : choisis une case de terre'; end if;
  if boats + casino_cq_n(u, 'd') > 0 and not (casino_cq_coast(p_fq, p_fr) and casino_cq_coast(p_tq, p_tr)) then
    raise exception 'Les bateaux et les navires partent et arrivent au bord de la mer ou d''une rivière'; end if;
  if boats > 0 and not ground and casino_cq_n(u, 'a') + casino_cq_n(u, 'd') = 0 and not casino_cq_friend(t.owner, pl.id) then
    raise exception 'Les bateaux ne se battent pas : ils transportent des troupes (ajoute des navires de guerre pour bombarder)'; end if;
  if casino_cq_n(u, 's') + casino_cq_n(u, 'c') > 0 then
    for i in 1..dist - 1 loop
      lq := p_fq + (p_tq - p_fq) * i::double precision / dist + 1e-6; lr := p_fr + (p_tr - p_fr) * i::double precision / dist + 1e-6;
      if (select x.terrain from casino_cq_tiles x, casino_cq_hexround(lq, lr) hx where x.q = hx.q and x.r = hx.r) = 'eau' then water := true; exit; end if;
    end loop;
    need := ceil((casino_cq_n(u, 's') * (c->'load'->>'s')::numeric + casino_cq_n(u, 'c') * (c->'load'->>'c')::numeric) / casino_cq_boatcap(pl.id));
    if water and boats < need then
      raise exception 'Il y a de l''eau sur le chemin : il faut % bateau% pour ces troupes (un bateau porte % soldats, un char en vaut %)',
        need, case when need > 1 then 'x' else '' end, casino_cq_boatcap(pl.id), c->'load'->>'c'; end if;
  end if;
  foreach k in array array['s', 'c', 'a', 'b', 'e', 'd'] loop
    if casino_cq_n(u, k) > 0 then
      ku := case when k in ('s', 'c') and boats > 0 then 'b' else k end;
      rng := least(rng, (c->'units'->ku->>'range')::int); spd := greatest(spd, casino_cq_speed(pl.id, ku));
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
                                                      case when fog then null else units end, build_until, build_to, treasure, river))
                    from casino_cq_tiles where ver > coalesce(p_since, 0)), '[]');
  if fog then
    vis := coalesce((select jsonb_agg(z.x) from (select unnest(array[q, r]) x from cq_vis) z), '[]');
    seen := coalesce((select jsonb_object_agg(t.q || ',' || t.r, t.units) from casino_cq_tiles t join cq_vis x on x.q = t.q and x.r = t.r
                       where t.units <> '{}'), '{}');
  end if;
  return jsonb_build_object(
    'now', now(), 'ver', v, 'season', w.season, 'test', w.test, 'radius', w.radius,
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
            'qg', casino_cq_qglvl(pl.id), 'doctrine', me.doctrine, 'doctrine_at', me.doctrine_at, 'boatcap', casino_cq_boatcap(pl.id),
            'builders', 1 + case when casino_cq_tech(pl.id, 'inge') >= 3 then 1 else 0 end,
            'tech', coalesce((select jsonb_object_agg(tech, level) from casino_cq_research where player_id = pl.id), '{}'),
            'rs', case when me.research_until is not null then jsonb_build_object('k', me.research_tech, 'at', me.research_until) end,
            'gen', jsonb_build_object('q', me.gen_q, 'r', me.gen_r, 'xp', me.gen_xp, 'lvl', casino_cq_genlvl(me.gen_xp)),
            'wonder_pts', round(me.wonder_pts),
            'daily', case when not w.finished then casino_cq_daily_get(pl.id) end,
            'gift', case when me.gift_day = casino_today() then me.gift_sent else '{}' end,
            'intel', coalesce((select jsonb_agg(jsonb_build_array(q, r, until)) from casino_cq_intel where player_id = pl.id and until > now()), '[]')) end);
end $$;

drop function if exists casino_admin_cq_new(text, int, timestamptz);
create or replace function casino_admin_cq_new(p text, p_radius int, p_ends_at timestamptz default null, p_test boolean default false) returns void language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world;
begin
  perform casino_need_admin(p);
  if p_radius < 8 or p_radius > 45 then raise exception 'Taille du monde : entre 8 et 45'; end if;
  if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date de fin doit être dans le futur'; end if;
  perform casino_cq_tick();
  if exists (select 1 from casino_cq_world where not finished) and exists (select 1 from casino_cq_players) then perform casino_cq_finish(); end if;
  -- saison de test : pas de date de fin par défaut
  perform casino_cq_generate(p_radius, floor(random() * 100000)::int,
                             case when p_test then p_ends_at else coalesce(p_ends_at, now() + make_interval(days => coalesce((casino_cq_conf()->>'season_days')::int, 14))) end);
  -- numéro : le suivant des saisons qui ont vraiment compté
  update casino_cq_world set test = coalesce(p_test, false), season = coalesce((select max(season) from casino_cq_seasons), 0) + 1 where id = 1;
end $$;

-- saison en cours ou terminée :
--   'end' la termine (récompenses, sauf en test), 'date' change la date de fin (null = pas de fin),
--   'reopen' rouvre une saison terminée (même carte, mêmes joueurs), 'test' / 'real' la passe en test ou en vraie saison
create or replace function casino_admin_cq_season(p text, p_action text, p_ends_at timestamptz default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare w casino_cq_world;
begin
  perform casino_need_admin(p);
  select * into w from casino_cq_world where id = 1;
  if w.id is null then raise exception 'Aucun monde'; end if;
  if p_ends_at is not null and p_ends_at <= now() then raise exception 'La date de fin doit être dans le futur'; end if;
  if p_action = 'reopen' then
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
    if w.test then gift := 0; end if;   -- saison de test : aucun jeton
    if gift > 0 then perform casino_add(x.player_id, gift, 'conquete', format('Conquête : fin de la saison %s (%s%s)', w.season, i, case when i = 1 then 'er' else 'e' end)); end if;
    res := res || jsonb_build_object('rank', i, 'id', x.player_id, 'pseudo', x.pseudo, 'score', x.score, 'tiles', x.tiles, 'wins', x.wins, 'reward', gift,
                                     'wonder', x.player_id = any(keepers));
  end loop;
  update casino_cq_world set finished = true, ends_at = least(coalesce(ends_at, now()), now()) where id = 1;
  -- une saison de test, ou une saison où personne n'a joué, ne compte pas : pas d'historique, son numéro resservira
  if not w.test and jsonb_array_length(res) > 0 then
    insert into casino_cq_seasons(season, ended_at, results) values (w.season, now(), res)
      on conflict (season) do update set ended_at = excluded.ended_at, results = excluded.results;
  end if;
  delete from casino_cq_moves where not done; delete from casino_cq_train where not done; delete from casino_cq_invites; delete from casino_cq_offers;
  update casino_cq_tiles set build_until = null, build_to = null where build_until is not null;
  update casino_cq_players set research_tech = null, research_until = null where research_until is not null;
  insert into casino_cq_events(kind, players, text) values ('info', '{}',
    format('Fin de la %s ! %s%s', case when w.test then 'saison de test' else 'saison ' || w.season end, coalesce('Victoire de ' || (res->0->>'pseudo') || '.', 'Personne n''a joué.'),
           case when wname is not null then ' La merveille revient à ' || wname || '.' else '' end));
  return res;
end $$;


revoke all on function casino_cq_fight(jsonb, text, text, uuid), casino_cq_speed(uuid, text), casino_cq_boatcap(uuid) from public, anon, authenticated;
revoke all on function casino_cq_doctrine(text, text) from public;
revoke all on function casino_admin_cq_new(text, int, timestamptz, boolean), casino_admin_cq_season(text, text, timestamptz) from public;
grant execute on function casino_admin_cq_new(text, int, timestamptz, boolean), casino_admin_cq_season(text, text, timestamptz) to anon, authenticated;
revoke all on function casino_cq_finish() from public, anon, authenticated;
grant execute on function casino_cq_doctrine(text, text) to anon, authenticated;
