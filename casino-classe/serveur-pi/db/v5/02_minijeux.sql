-- ---------------------------------------------------------------- v5 / 2. Mini-jeux (hors casino)
-- Quelques parties par jour et par jeu, qui rapportent des jetons sans rien miser.
--   « Sushi express » : servir le plus de clients possible avant la fin du chrono.
--   « Bataille navale » : contre l'ordinateur ; la flotte adverse et ses tirs restent sur le serveur.
-- Réglages (Admin → Réglages, options.minigames) : {enabled, plays, sushi:{per_dish, max, seconds}, naval:{win, lose}}

create table if not exists casino_mini (
  id uuid primary key default gen_random_uuid(),
  player_id uuid not null references casino_players(id) on delete cascade,
  game text not null check (game in ('sushi', 'naval')),
  day date not null default casino_today(),
  state jsonb not null default '{}',
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  score int,
  reward int not null default 0
);
create index if not exists casino_mini_player_day on casino_mini(player_id, day);
alter table casino_mini enable row level security;

create or replace function casino_minigames_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('enabled', coalesce((o->>'enabled')::boolean, true),
    'plays', greatest(1, least(20, coalesce((o->>'plays')::int, 3))),
    'sushi', jsonb_build_object('per_dish', 6, 'max', 120, 'seconds', 75) || coalesce(o->'sushi', '{}'),
    'naval', jsonb_build_object('win', 120, 'lose', 15) || coalesce(o->'naval', '{}'))
  from (select casino_opt('minigames') o) z $$;

-- parties restantes aujourd'hui pour chaque jeu
create or replace function casino_mini_left(p_player uuid, p_game text) returns int language sql stable security definer set search_path to 'public' as $$
  select greatest(0, (casino_minigames_conf()->>'plays')::int - (select count(*)::int from casino_mini where player_id = p_player and game = p_game and day = casino_today())) $$;

create or replace function casino_mini_info(p_token text) returns jsonb
 language plpgsql stable security definer set search_path to 'public' as $$
declare pl uuid := (select player_id from casino_sessions where token = p_token);
begin
  if pl is null then raise exception 'Session expirée'; end if;
  return jsonb_build_object('conf', casino_minigames_conf(),
    'left', jsonb_build_object('sushi', casino_mini_left(pl, 'sushi'), 'naval', casino_mini_left(pl, 'naval')),
    'best', jsonb_build_object('sushi', (select max(score) from casino_mini where player_id = pl and game = 'sushi'),
                               'naval', (select count(*) from casino_mini where player_id = pl and game = 'naval' and (state->>'win')::boolean)),
    'today', coalesce((select sum(reward) from casino_mini where player_id = pl and day = casino_today()), 0));
end $$;

-- commence une partie : vérifie l'ouverture et le nombre de parties du jour
create or replace function casino_mini_begin(pl casino_players, p_game text, p_state jsonb) returns uuid
 language plpgsql security definer set search_path to 'public' as $$
declare id uuid;
begin
  if not (casino_minigames_conf()->>'enabled')::boolean then raise exception 'Les mini-jeux sont fermés pour le moment'; end if;
  if casino_mini_left(pl.id, p_game) < 1 then raise exception 'Plus de partie aujourd''hui pour ce jeu : reviens demain !'; end if;
  -- une partie laissée en plan est terminée (et compte dans les parties du jour)
  update casino_mini set ended_at = now(), score = coalesce(score, 0) where player_id = pl.id and game = p_game and ended_at is null;
  insert into casino_mini(player_id, game, state) values (pl.id, p_game, p_state) returning casino_mini.id into id;
  return id;
end $$;

/* ======================================================= Sushi express */
-- recettes : les ingrédients d'un plat, dans n'importe quel ordre. « lvl » : à partir de quel client il peut tomber.
create or replace function casino_sushi_recipes() returns jsonb language sql immutable as $$
  select '{
    "nigiri_saumon":  {"lvl":0,  "items":["riz","saumon"]},
    "nigiri_thon":    {"lvl":0,  "items":["riz","thon"]},
    "onigiri":        {"lvl":0,  "items":["riz","nori"]},
    "maki_saumon":    {"lvl":2,  "items":["riz","nori","saumon"]},
    "maki_thon":      {"lvl":2,  "items":["riz","nori","thon"]},
    "maki_concombre": {"lvl":3,  "items":["riz","nori","concombre"]},
    "nigiri_crevette":{"lvl":4,  "items":["riz","crevette"]},
    "tamago":         {"lvl":5,  "items":["riz","nori","omelette"]},
    "california":     {"lvl":7,  "items":["riz","nori","avocat","crevette"]},
    "poke_saumon":    {"lvl":9,  "items":["riz","saumon","avocat","concombre"]},
    "dragon":         {"lvl":12, "items":["riz","nori","crevette","avocat","thon"]}
  }'::jsonb $$;

create or replace function casino_sushi_start(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); c jsonb := casino_minigames_conf(); R jsonb := casino_sushi_recipes();
        orders jsonb := '[]'; i int; k text; id uuid;
begin
  for i in 0..199 loop
    select key into k from jsonb_each(R) where (value->>'lvl')::int <= i order by random() limit 1;
    orders := orders || to_jsonb(k);
  end loop;
  id := casino_mini_begin(pl, 'sushi', jsonb_build_object('orders', orders));
  return jsonb_build_object('id', id, 'orders', orders, 'seconds', (c->'sushi'->>'seconds')::int, 'left', casino_mini_left(pl.id, 'sushi'));
end $$;

-- fin de partie : p_served = [{i: numéro du client, items: [...], t: millisecondes depuis le début}]
-- Le serveur recompte : bon plat pour le bon client, chaque client servi une fois, temps cohérents, pas plus vite qu'un humain.
create or replace function casino_sushi_end(p_token text, p_id uuid, p_served jsonb) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); c jsonb := casino_minigames_conf(); g casino_mini; R jsonb := casino_sushi_recipes();
        secs int := (c->'sushi'->>'seconds')::int; el numeric; x jsonb; seen int[] := '{}'; last_t int := -1; ok int := 0; t int; k text;
        rw int; coins int;
begin
  select * into g from casino_mini where id = p_id and player_id = pl.id and game = 'sushi' for update;
  if g.id is null then raise exception 'Partie introuvable'; end if;
  if g.ended_at is not null then raise exception 'Cette partie est déjà terminée'; end if;
  el := extract(epoch from now() - g.started_at);
  for x in select * from jsonb_array_elements(coalesce(p_served, '[]')) limit 200 loop
    begin
      t := (x->>'t')::int;
      exit when (x->>'i')::int = any(seen) or (x->>'i')::int < 0 or t < last_t or t > (secs + 2) * 1000 or t > (el + 3) * 1000;
      continue when last_t >= 0 and t - last_t < 350;               -- pas plus vite qu'un humain : 0,35 s au moins entre deux plats
      k := g.state->'orders'->>((x->>'i')::int);
      if k is not null and (select array_agg(v order by v) from jsonb_array_elements_text(x->'items') v)
                         = (select array_agg(v order by v) from jsonb_array_elements_text(R->k->'items') v) then ok := ok + 1; end if;
      seen := seen || (x->>'i')::int; last_t := t;
    exception when others then exit; end;
  end loop;
  rw := least((c->'sushi'->>'max')::int, ok * (c->'sushi'->>'per_dish')::int);
  update casino_mini set ended_at = now(), score = ok, reward = rw where id = g.id;
  coins := case when rw > 0 then casino_add(pl.id, rw, 'mini', 'Sushi express : ' || ok || ' plats servis') else pl.coins end;
  return jsonb_build_object('served', ok, 'reward', rw, 'coins', coins, 'left', casino_mini_left(pl.id, 'sushi'),
    'best', (select max(score) from casino_mini where player_id = pl.id and game = 'sushi'));
end $$;

/* ======================================================= Bataille navale */
-- grille 10 × 10, case = ligne * 10 + colonne ; flotte = 5, 4, 3, 3, 2
create or replace function casino_naval_fleet_ok(f jsonb) returns boolean language plpgsql immutable as $$
declare s jsonb; cells int[]; all_c int[] := '{}'; lens int[] := '{}'; n int; d int; i int;
begin
  if jsonb_typeof(f) <> 'array' or jsonb_array_length(f) <> 5 then return false; end if;
  for s in select * from jsonb_array_elements(f) loop
    select array_agg(v::int order by v::int) into cells from jsonb_array_elements_text(s) v;
    n := coalesce(array_length(cells, 1), 0);
    if n < 2 or n > 5 then return false; end if;
    if cells[1] < 0 or cells[n] > 99 then return false; end if;
    d := case when n > 1 and cells[2] - cells[1] = 1 then 1 else 10 end;
    for i in 2..n loop if cells[i] - cells[i - 1] <> d then return false; end if; end loop;
    if d = 1 and cells[1] / 10 <> cells[n] / 10 then return false; end if;   -- pas de bateau à cheval sur deux lignes
    if cells && all_c then return false; end if;
    all_c := all_c || cells; lens := lens || n;
  end loop;
  return (select array_agg(x order by x) from unnest(lens) x) = '{2,3,3,4,5}';
end $$;

-- flotte de l'ordinateur, au hasard, sans bateaux qui se touchent
create or replace function casino_naval_random_fleet() returns jsonb language plpgsql volatile as $$
declare lens int[] := '{5,4,3,3,2}'; L int; f jsonb := '[]'; used int[] := '{}'; zone int[]; cells int[]; r int; c int; h boolean; tries int; i int; ok boolean;
begin
  foreach L in array lens loop
    tries := 0;
    loop
      tries := tries + 1; h := random() < .5;
      r := floor(random() * case when h then 10 else 11 - L end); c := floor(random() * case when h then 11 - L else 10 end);
      cells := array(select (r + case when h then 0 else k end) * 10 + c + case when h then k else 0 end from generate_series(0, L - 1) k);
      zone := array(select distinct (x / 10 + dr) * 10 + x % 10 + dc from unnest(cells) x, generate_series(-1, 1) dr, generate_series(-1, 1) dc
                    where x / 10 + dr between 0 and 9 and x % 10 + dc between 0 and 9);
      ok := not (zone && used);
      exit when ok or tries > 300;
    end loop;
    used := used || cells; f := f || jsonb_build_array(to_jsonb(cells));
  end loop;
  return f;
end $$;

create or replace function casino_naval_sunk(fleet jsonb, shots int[], cell int) returns jsonb language sql immutable as $$
  select s from jsonb_array_elements(fleet) s
   where s @> to_jsonb(cell) and not exists (select 1 from jsonb_array_elements_text(s) v where not (v::int = any(shots))) limit 1 $$;

-- tir de l'ordinateur : « chasse » en damier, puis « cible » autour des touches, dans l'axe si deux touches se suivent
create or replace function casino_naval_ai_pick(fleet jsonb, shots int[]) returns int language plpgsql volatile as $$
declare hits int[]; h int; d int; n int; best int := -1; best_s numeric := -1; s numeric;
begin
  hits := array(select x from unnest(shots) x where exists (select 1 from jsonb_array_elements(fleet) sh where sh @> to_jsonb(x)
                  and exists (select 1 from jsonb_array_elements_text(sh) v where not (v::int = any(shots)))));
  foreach h in array coalesce(hits, '{}') loop
    foreach d in array array[1, -1, 10, -10] loop
      n := h + d;
      continue when n < 0 or n > 99 or (abs(d) = 1 and n / 10 <> h / 10) or n = any(shots);
      s := 1 + random() * .5;
      if (h - d) = any(hits) and (abs(d) <> 1 or (h - d) / 10 = h / 10) then s := s + 2; end if;
      if s > best_s then best_s := s; best := n; end if;
    end loop;
  end loop;
  if best >= 0 and random() < .8 then return best; end if;   -- de temps en temps, l'ordinateur « oublie » sa cible : il reste battable
  select x into best from generate_series(0, 99) x where not (x = any(shots))
   order by case when random() < .6 then (x / 10 + x % 10) % 2 else 0 end, random() limit 1;
  return best;
end $$;

create or replace function casino_naval_public(g casino_mini) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('id', g.id, 'me', g.state->'me', 'my_shots', g.state->'my_shots', 'ai_shots', g.state->'ai_shots',
    'hits', (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(g.state->'my_shots') x
              where exists (select 1 from jsonb_array_elements(g.state->'ai') s where s @> x)),
    'sunk', (select coalesce(jsonb_agg(s), '[]') from jsonb_array_elements(g.state->'ai') s
              where not exists (select 1 from jsonb_array_elements(s) v where not (g.state->'my_shots') @> v)),
    'over', g.ended_at is not null, 'win', coalesce((g.state->>'win')::boolean, false),
    'ai', case when g.ended_at is not null then g.state->'ai' end) $$;

create or replace function casino_naval_state(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); g casino_mini;
begin
  select * into g from casino_mini where player_id = pl.id and game = 'naval' and ended_at is null and day = casino_today() order by started_at desc limit 1;
  return jsonb_build_object('game', case when g.id is null then null else casino_naval_public(g) end, 'left', casino_mini_left(pl.id, 'naval'));
end $$;

create or replace function casino_naval_start(p_token text, p_fleet jsonb) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); nid uuid; g casino_mini;
begin
  if not casino_naval_fleet_ok(p_fleet) then raise exception 'Place tes 5 bateaux (5, 4, 3, 3 et 2 cases) en ligne droite, sans qu''ils se chevauchent'; end if;
  nid := casino_mini_begin(pl, 'naval', jsonb_build_object('me', p_fleet, 'ai', casino_naval_random_fleet(), 'my_shots', '[]'::jsonb, 'ai_shots', '[]'::jsonb));
  select * into g from casino_mini where casino_mini.id = nid;
  return casino_naval_public(g) || jsonb_build_object('left', casino_mini_left(pl.id, 'naval'));
end $$;

create or replace function casino_naval_fire(p_token text, p_id uuid, p_cell int) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); c jsonb := casino_minigames_conf(); g casino_mini;
        mine int[]; theirs int[]; hit boolean; sunk jsonb; ai_cell int; ai_hit boolean := false; ai_sunk jsonb; win boolean; lose boolean;
        rw int := 0; coins int := pl.coins; total int := 17;
begin
  select * into g from casino_mini where id = p_id and player_id = pl.id and game = 'naval' for update;
  if g.id is null then raise exception 'Partie introuvable'; end if;
  if g.ended_at is not null then raise exception 'Cette partie est terminée'; end if;
  if p_cell is null or p_cell < 0 or p_cell > 99 then raise exception 'Case invalide'; end if;
  mine := array(select v::int from jsonb_array_elements_text(g.state->'my_shots') v);
  theirs := array(select v::int from jsonb_array_elements_text(g.state->'ai_shots') v);
  if p_cell = any(mine) then raise exception 'Tu as déjà tiré sur cette case'; end if;
  mine := mine || p_cell;
  hit := exists (select 1 from jsonb_array_elements(g.state->'ai') s where s @> to_jsonb(p_cell));
  sunk := case when hit then casino_naval_sunk(g.state->'ai', mine, p_cell) end;
  win := (select count(*) from jsonb_array_elements(g.state->'ai') s, jsonb_array_elements_text(s) v where v::int = any(mine)) >= total;
  if not win then
    ai_cell := casino_naval_ai_pick(g.state->'me', theirs);
    theirs := theirs || ai_cell;
    ai_hit := exists (select 1 from jsonb_array_elements(g.state->'me') s where s @> to_jsonb(ai_cell));
    ai_sunk := case when ai_hit then casino_naval_sunk(g.state->'me', theirs, ai_cell) end;
  end if;
  lose := not win and (select count(*) from jsonb_array_elements(g.state->'me') s, jsonb_array_elements_text(s) v where v::int = any(theirs)) >= total;
  g.state := g.state || jsonb_build_object('my_shots', to_jsonb(mine), 'ai_shots', to_jsonb(theirs));
  if win or lose then
    rw := (c->'naval'->>case when win then 'win' else 'lose' end)::int;
    g.state := g.state || jsonb_build_object('win', win);
    update casino_mini set state = g.state, ended_at = now(), score = array_length(mine, 1), reward = rw where id = g.id;
    if rw > 0 then coins := casino_add(pl.id, rw, 'mini', case when win then 'Bataille navale gagnée en ' || array_length(mine, 1) || ' tirs' else 'Bataille navale perdue' end); end if;
  else
    update casino_mini set state = g.state where id = g.id;
  end if;
  return jsonb_build_object('hit', hit, 'sunk', sunk, 'ai_cell', ai_cell, 'ai_hit', ai_hit, 'ai_sunk', ai_sunk,
    'over', win or lose, 'win', win, 'reward', rw, 'coins', coins,
    'ai', case when win or lose then g.state->'ai' end, 'left', casino_mini_left(pl.id, 'naval'));
end $$;

create or replace function casino_naval_quit(p_token text, p_id uuid) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token);
begin
  update casino_mini set ended_at = now(), score = 0, state = state || '{"win":false}' where id = p_id and player_id = pl.id and ended_at is null;
  return jsonb_build_object('left', casino_mini_left(pl.id, 'naval'));
end $$;

-- droits
revoke all on function casino_minigames_conf(), casino_mini_left(uuid, text), casino_mini_begin(casino_players, text, jsonb), casino_sushi_recipes(),
  casino_naval_fleet_ok(jsonb), casino_naval_random_fleet(), casino_naval_sunk(jsonb, int[], int), casino_naval_ai_pick(jsonb, int[]), casino_naval_public(casino_mini)
  from public, anon, authenticated;
revoke all on function casino_mini_info(text), casino_sushi_start(text), casino_sushi_end(text, uuid, jsonb),
  casino_naval_state(text), casino_naval_start(text, jsonb), casino_naval_fire(text, uuid, int), casino_naval_quit(text, uuid) from public;
grant execute on function casino_mini_info(text), casino_sushi_start(text), casino_sushi_end(text, uuid, jsonb),
  casino_naval_state(text), casino_naval_start(text, jsonb), casino_naval_fire(text, uuid, int), casino_naval_quit(text, uuid) to anon, authenticated;
