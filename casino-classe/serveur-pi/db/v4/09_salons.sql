-- ---------------------------------------------------------------- 9. Jeux à plusieurs : « Couleurs » et « Grille »
-- Un salon = un code de 4 lettres, 2 à 6 joueurs, même mise pour tous. Le gagnant prend le pot moins 5 %.
-- Chaque tour dure 30 s ; un joueur absent est joué automatiquement, puis exclu après 3 tours manqués.
create table if not exists casino_rooms(
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  game text not null check (game in ('couleurs','grille')),
  host uuid references casino_players(id) on delete set null,
  bet int not null,
  max_players int not null default 4,
  status text not null default 'lobby' check (status in ('lobby','playing','done')),
  players jsonb not null default '[]',      -- [{id, pseudo, out, strikes}]
  state jsonb not null default '{}',        -- visible par tous
  secret jsonb not null default '{}',       -- mains, grilles et pioche : jamais envoyées telles quelles
  version int not null default 0,
  deadline timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now());
create index if not exists casino_rooms_status_idx on casino_rooms(status, updated_at);
alter table casino_rooms enable row level security;

create or replace function casino_room_active(r casino_rooms) returns uuid[] language sql immutable as $$
  select coalesce(array_agg((p->>'id')::uuid order by o), '{}') from jsonb_array_elements(r.players) with ordinality x(p, o)
   where not coalesce((p->>'out')::boolean, false) $$;
create or replace function casino_shuffle(a jsonb) returns jsonb language sql volatile as $$
  select coalesce(jsonb_agg(x order by random()), '[]') from jsonb_array_elements(a) x $$;
-- prochain joueur encore en jeu (steps = combien on en avance)
create or replace function casino_room_next(r casino_rooms, steps int) returns int language plpgsql immutable as $$
declare n int := jsonb_array_length(r.players); i int := (r.state->>'turn')::int; d int := coalesce((r.state->>'dir')::int, 1); s int := 0; guard int := 0;
begin
  loop
    i := ((i + d) % n + n) % n; guard := guard + 1;
    if not coalesce((r.players->i->>'out')::boolean, false) then s := s + 1; exit when s >= steps; end if;
    exit when guard > 50;
  end loop;
  return i;
end $$;
-- pioche vide : on remélange la défausse (sauf la carte du dessus)
create or replace function casino_refill(sec jsonb) returns jsonb language sql volatile as $$
  select case when jsonb_array_length(sec->'deck') > 0 or jsonb_array_length(sec->'pile') <= 1 then sec
    else jsonb_set(jsonb_set(sec, '{deck}', casino_shuffle((sec->'pile') - (jsonb_array_length(sec->'pile') - 1))), '{pile}', jsonb_build_array(sec->'pile'->-1)) end $$;

-- ================================================= Couleurs
-- carte = "couleur:valeur" ; couleurs 0..3, 4 = caméléon ; valeurs 1..9, S (saute), R (inverse), D (pioche 2), W (caméléon), W4 (caméléon +4)
create or replace function casino_col_deck() returns jsonb language sql volatile as $$
  select casino_shuffle(jsonb_agg(c)) from (
    select c || ':' || v as c from generate_series(0, 3) c, generate_series(1, 9) v, generate_series(1, 2) k
    union all select c || ':' || v from generate_series(0, 3) c, unnest(array['S','R','D']) v, generate_series(1, 2) k
    union all select '4:W' from generate_series(1, 4) union all select '4:W4' from generate_series(1, 4)) x $$;

create or replace function casino_col_playable(card text, top text, col int) returns boolean language sql immutable as $$
  select split_part(card, ':', 1) = '4' or split_part(card, ':', 1)::int = col or split_part(card, ':', 2) = split_part(top, ':', 2) $$;

create or replace function casino_col_draw(sec jsonb, pid uuid, n int) returns jsonb language plpgsql volatile as $$
declare k int;
begin
  for k in 1..n loop
    sec := casino_refill(sec);
    exit when jsonb_array_length(sec->'deck') = 0;
    sec := jsonb_set(jsonb_set(sec, array['hands', pid::text], (sec->'hands'->pid::text) || jsonb_build_array(sec->'deck'->0)), '{deck}', (sec->'deck') - 0);
  end loop;
  return sec;
end $$;

create or replace function casino_col_start(r casino_rooms) returns casino_rooms language plpgsql volatile as $$
declare p uuid; top text;
begin
  r.secret := jsonb_build_object('deck', casino_col_deck(), 'pile', '[]'::jsonb, 'hands', '{}'::jsonb);
  foreach p in array casino_room_active(r) loop
    r.secret := casino_col_draw(jsonb_set(r.secret, array['hands', p::text], '[]'), p, 7);
  end loop;
  select x into top from jsonb_array_elements_text(r.secret->'deck') with ordinality t(x, o) where x ~ '^[0-3]:[1-9]$' order by o limit 1;
  r.secret := jsonb_set(jsonb_set(r.secret, '{deck}', (r.secret->'deck') - (select (o - 1)::int from jsonb_array_elements_text(r.secret->'deck') with ordinality t(x, o) where x = top order by o limit 1)),
                        '{pile}', jsonb_build_array(top));
  r.state := jsonb_build_object('top', top, 'color', split_part(top, ':', 1)::int, 'dir', 1, 'turn', 0, 'drawn', false, 'last', 'La partie commence');
  return r;
end $$;

-- {type: play|draw|pass, card, color}
create or replace function casino_col_act(r casino_rooms, pid uuid, a jsonb) returns casino_rooms language plpgsql volatile as $$
declare me int := (r.state->>'turn')::int; hand jsonb := r.secret->'hands'->pid::text; who text := r.players->me->>'pseudo';
        card text; v text; nx int; idx int; col int; victim int; n int;
begin
  if a->>'type' = 'draw' then
    if (r.state->>'drawn')::boolean then raise exception 'Tu as déjà pioché : pose la carte ou passe'; end if;
    r.secret := casino_col_draw(r.secret, pid, 1);
    if casino_col_playable(r.secret->'hands'->pid::text->>-1, r.state->>'top', (r.state->>'color')::int) then
      r.state := r.state || jsonb_build_object('drawn', true, 'last', who || ' pioche');
    else
      r.state := r.state || jsonb_build_object('turn', casino_room_next(r, 1), 'drawn', false, 'last', who || ' pioche et passe');
    end if;
    return r;
  end if;
  if a->>'type' = 'pass' then
    if not (r.state->>'drawn')::boolean then raise exception 'Pioche d''abord'; end if;
    r.state := r.state || jsonb_build_object('turn', casino_room_next(r, 1), 'drawn', false, 'last', who || ' passe');
    return r;
  end if;
  if a->>'type' <> 'play' then raise exception 'Action inconnue'; end if;
  card := a->>'card';
  select (o - 1)::int into idx from jsonb_array_elements_text(hand) with ordinality x(c, o) where c = card order by o desc limit 1;
  if idx is null then raise exception 'Tu n''as pas cette carte'; end if;
  if (r.state->>'drawn')::boolean and idx <> jsonb_array_length(hand) - 1 then raise exception 'Après la pioche, tu ne peux poser que la carte piochée'; end if;
  if not casino_col_playable(card, r.state->>'top', (r.state->>'color')::int) then raise exception 'Cette carte ne se pose pas ici'; end if;
  v := split_part(card, ':', 2);
  col := case when v in ('W','W4') then coalesce((a->>'color')::int, -1) else split_part(card, ':', 1)::int end;
  if col < 0 or col > 3 then raise exception 'Choisis une couleur'; end if;
  r.secret := jsonb_set(jsonb_set(r.secret, array['hands', pid::text], hand - idx), '{pile}', (r.secret->'pile') || to_jsonb(card));
  r.state := r.state || jsonb_build_object('top', card, 'color', col, 'drawn', false, 'last', who || ' pose une carte');
  if jsonb_array_length(r.secret->'hands'->pid::text) = 0 then
    r.state := r.state || jsonb_build_object('winners', jsonb_build_array(pid), 'last', who || ' n''a plus de cartes !');
    return r;
  end if;
  if v = 'R' then
    r.state := jsonb_set(r.state, '{dir}', to_jsonb(-(r.state->>'dir')::int));
    nx := casino_room_next(r, case when cardinality(casino_room_active(r)) = 2 then 2 else 1 end);
    r.state := r.state || jsonb_build_object('last', who || ' inverse le sens');
  elsif v = 'S' then
    nx := casino_room_next(r, 2);
    r.state := r.state || jsonb_build_object('last', who || ' fait sauter ' || (r.players->casino_room_next(r, 1)->>'pseudo'));
  elsif v in ('D','W4') then
    victim := casino_room_next(r, 1); n := case when v = 'D' then 2 else 4 end;
    r.secret := casino_col_draw(r.secret, (r.players->victim->>'id')::uuid, n);
    r.state := r.state || jsonb_build_object('last', who || ' fait piocher ' || n || ' cartes à ' || (r.players->victim->>'pseudo'));
    nx := casino_room_next(r, 2);
  else nx := casino_room_next(r, 1);
  end if;
  r.state := jsonb_set(r.state, '{turn}', to_jsonb(nx));
  return r;
end $$;

create or replace function casino_col_auto(r casino_rooms) returns casino_rooms language plpgsql volatile as $$
declare me int := (r.state->>'turn')::int; pid uuid := (r.players->me->>'id')::uuid;
begin
  if not (r.state->>'drawn')::boolean then r.secret := casino_col_draw(r.secret, pid, 1); end if;
  r.state := r.state || jsonb_build_object('turn', casino_room_next(r, 1), 'drawn', false, 'last', (r.players->me->>'pseudo') || ' n''a pas joué à temps : pioche');
  return r;
end $$;

-- ================================================= Grille
-- 12 cartes par joueur (3 lignes × 4 colonnes, index = ligne*4 + colonne) ; null = colonne retirée
create or replace function casino_gr_deck() returns jsonb language sql volatile as $$
  select casino_shuffle(jsonb_agg(v)) from (
    select -2 v from generate_series(1, 4) union all select -1 from generate_series(1, 8) union all select 0 from generate_series(1, 12)
    union all select v from generate_series(1, 12) v, generate_series(1, 8) k) x $$;

create or replace function casino_gr_score(g jsonb) returns int language sql immutable as $$
  select coalesce(sum((x #>> '{}')::int), 0)::int from jsonb_array_elements(g) x where jsonb_typeof(x) = 'number' $$;

-- retire les colonnes de 3 cartes identiques retournées
create or replace function casino_gr_columns(r casino_rooms, pid uuid) returns casino_rooms language plpgsql volatile as $$
declare g jsonb := r.secret->'grids'->pid::text; up jsonb := r.state->'up'->pid::text; c int;
begin
  for c in 0..3 loop
    if jsonb_typeof(g->c) = 'number' and g->c = g->(c + 4) and g->c = g->(c + 8)
       and (up->>c)::boolean and (up->>(c + 4))::boolean and (up->>(c + 8))::boolean then
      r.secret := jsonb_set(r.secret, '{pile}', (r.secret->'pile') || jsonb_build_array(g->c, g->(c + 4), g->(c + 8)));
      r.state := r.state || jsonb_build_object('last', (r.state->>'last') || ' · colonne de ' || (g->>c) || ' retirée');
      g := jsonb_set(jsonb_set(jsonb_set(g, array[c::text], 'null'), array[(c + 4)::text], 'null'), array[(c + 8)::text], 'null');
    end if;
  end loop;
  r.secret := jsonb_set(r.secret, array['grids', pid::text], g);
  return r;
end $$;

create or replace function casino_gr_start(r casino_rooms) returns casino_rooms language plpgsql volatile as $$
declare p uuid; up jsonb; a int; b int;
begin
  r.secret := jsonb_build_object('deck', casino_gr_deck(), 'pile', '[]'::jsonb, 'grids', '{}'::jsonb);
  r.state := jsonb_build_object('up', '{}'::jsonb, 'turn', 0, 'dir', 1, 'phase', 'draw', 'hold', null, 'from', null, 'ender', null, 'left', null,
    'last', 'La partie commence : deux cartes de chaque grille sont retournées');
  foreach p in array casino_room_active(r) loop
    r.secret := jsonb_set(jsonb_set(r.secret, array['grids', p::text], (select jsonb_agg(x order by o) from jsonb_array_elements(r.secret->'deck') with ordinality t(x, o) where o <= 12)),
                          '{deck}', (select coalesce(jsonb_agg(x order by o), '[]') from jsonb_array_elements(r.secret->'deck') with ordinality t(x, o) where o > 12));
    a := floor(random() * 12); b := (a + 1 + floor(random() * 11)::int) % 12;
    up := (select jsonb_agg(i in (a, b) order by i) from generate_series(0, 11) i);
    r.state := jsonb_set(r.state, array['up', p::text], up);
  end loop;
  r.secret := jsonb_set(jsonb_set(r.secret, '{pile}', jsonb_build_array(r.secret->'deck'->0)), '{deck}', (r.secret->'deck') - 0);
  return r;
end $$;

-- fin du tour d'un joueur : colonnes, dernier tour, fin de partie
create or replace function casino_gr_endturn(r casino_rooms, pid uuid) returns casino_rooms language plpgsql volatile as $$
declare up jsonb; g jsonb; allup boolean; best int; p uuid; sc jsonb := '{}';
begin
  r := casino_gr_columns(r, pid);
  g := r.secret->'grids'->pid::text; up := r.state->'up'->pid::text;
  select bool_and(jsonb_typeof(g->i) = 'null' or (up->>i)::boolean) into allup from generate_series(0, 11) i;
  r.state := r.state || jsonb_build_object('phase', 'draw', 'hold', null, 'from', null);
  if r.state->>'ender' is not null then
    r.state := jsonb_set(r.state, '{left}', to_jsonb((r.state->>'left')::int - 1));
  elsif allup then
    r.state := r.state || jsonb_build_object('ender', pid, 'left', cardinality(casino_room_active(r)) - 1,
      'last', (r.state->>'last') || ' · ' || (select p2->>'pseudo' from jsonb_array_elements(r.players) p2 where (p2->>'id')::uuid = pid) || ' a tout retourné : dernier tour !');
  end if;
  if r.state->>'ender' is not null and (r.state->>'left')::int <= 0 then
    foreach p in array casino_room_active(r) loop   -- tout le monde retourne ses cartes
      r.state := jsonb_set(r.state, array['up', p::text], (select jsonb_agg(true) from generate_series(0, 11)));
      r := casino_gr_columns(r, p);
      sc := sc || jsonb_build_object(p::text, casino_gr_score(r.secret->'grids'->p::text));
    end loop;
    select min((v #>> '{}')::int) into best from jsonb_each(sc) e(k, v);
    r.state := r.state || jsonb_build_object('scores', sc,
      'winners', (select jsonb_agg(k) from jsonb_each(sc) e(k, v) where (v #>> '{}')::int = best), 'last', 'Fin de la partie');
    return r;
  end if;
  r.state := jsonb_set(r.state, '{turn}', to_jsonb(casino_room_next(r, 1)));
  return r;
end $$;

-- {type: draw (pioche) | take (défausse) | swap i | discard | flip i}
create or replace function casino_gr_act(r casino_rooms, pid uuid, a jsonb) returns casino_rooms language plpgsql volatile as $$
declare who text := r.players->((r.state->>'turn')::int)->>'pseudo'; ph text := r.state->>'phase'; i int; old jsonb; hv jsonb;
begin
  if ph = 'draw' then
    if a->>'type' = 'draw' then
      r.secret := casino_refill(r.secret);
      r.state := r.state || jsonb_build_object('phase', 'place', 'hold', r.secret->'deck'->0, 'from', 'pioche', 'last', who || ' pioche un ' || (r.secret->'deck'->>0));
      r.secret := jsonb_set(r.secret, '{deck}', (r.secret->'deck') - 0);
    elsif a->>'type' = 'take' then
      if jsonb_array_length(r.secret->'pile') = 0 then raise exception 'La défausse est vide'; end if;
      r.state := r.state || jsonb_build_object('phase', 'place', 'hold', r.secret->'pile'->-1, 'from', 'defausse', 'last', who || ' prend le ' || (r.secret->'pile'->>-1) || ' de la défausse');
      r.secret := jsonb_set(r.secret, '{pile}', (r.secret->'pile') - (-1));
    else raise exception 'Pioche ou prends la carte de la défausse'; end if;
    return r;
  end if;
  i := (a->>'i')::int;
  if ph = 'place' then
    hv := r.state->'hold';
    if a->>'type' = 'swap' then
      if i is null or i < 0 or i > 11 or jsonb_typeof(r.secret->'grids'->pid::text->i) = 'null' then raise exception 'Case invalide'; end if;
      old := r.secret->'grids'->pid::text->i;
      r.secret := jsonb_set(jsonb_set(r.secret, array['grids', pid::text, i::text], hv), '{pile}', (r.secret->'pile') || old);
      r.state := jsonb_set(r.state, array['up', pid::text, i::text], 'true') || jsonb_build_object('last', who || ' place un ' || hv || ' et défausse un ' || old);
      return casino_gr_endturn(r, pid);
    elsif a->>'type' = 'discard' then
      if r.state->>'from' <> 'pioche' then raise exception 'Une carte prise dans la défausse doit être placée'; end if;
      if not exists (select 1 from generate_series(0, 11) k where jsonb_typeof(r.secret->'grids'->pid::text->k) = 'number' and not (r.state->'up'->pid::text->>k)::boolean) then
        raise exception 'Toutes tes cartes sont retournées : place la carte dans ta grille'; end if;
      r.secret := jsonb_set(r.secret, '{pile}', (r.secret->'pile') || hv);
      r.state := r.state || jsonb_build_object('phase', 'flip', 'hold', null, 'from', null, 'last', who || ' défausse le ' || hv);
      return r;
    end if;
    raise exception 'Place la carte dans ta grille ou défausse-la';
  end if;
  if ph = 'flip' then
    if a->>'type' <> 'flip' or i is null or i < 0 or i > 11 or jsonb_typeof(r.secret->'grids'->pid::text->i) = 'null'
       or (r.state->'up'->pid::text->>i)::boolean then raise exception 'Retourne une carte cachée'; end if;
    r.state := jsonb_set(r.state, array['up', pid::text, i::text], 'true') || jsonb_build_object('last', who || ' retourne un ' || (r.secret->'grids'->pid::text->>i));
    return casino_gr_endturn(r, pid);
  end if;
  raise exception 'Action inconnue';
end $$;

-- temps écoulé : pioche, défausse et retourne une carte cachée (ou place sur la plus forte si tout est retourné)
create or replace function casino_gr_auto(r casino_rooms) returns casino_rooms language plpgsql volatile as $$
declare pid uuid := (r.players->((r.state->>'turn')::int)->>'id')::uuid; i int; g jsonb; up jsonb;
begin
  if r.state->>'phase' = 'draw' then r := casino_gr_act(r, pid, '{"type":"draw"}'); end if;
  g := r.secret->'grids'->pid::text; up := r.state->'up'->pid::text;
  select k into i from generate_series(0, 11) k where jsonb_typeof(g->k) = 'number' and not (up->>k)::boolean order by random() limit 1;
  if r.state->>'phase' = 'place' then
    if i is not null and r.state->>'from' = 'pioche' then r := casino_gr_act(r, pid, '{"type":"discard"}');
    else
      select k into i from generate_series(0, 11) k where jsonb_typeof(g->k) = 'number' order by (up->>k)::boolean, (g->>k)::int desc limit 1;
      return casino_gr_act(r, pid, jsonb_build_object('type', 'swap', 'i', i));
    end if;
  end if;
  r := casino_gr_act(r, pid, jsonb_build_object('type', 'flip', 'i', i));
  r.state := r.state || jsonb_build_object('last', (r.state->>'last') || ' (joué automatiquement)');
  return r;
end $$;

-- ================================================= salons (commun aux deux jeux)
create or replace function casino_room_finish(r casino_rooms) returns casino_rooms language plpgsql volatile as $$
declare w jsonb := r.state->'winners'; pot int := r.bet * jsonb_array_length(r.players); share int; p text;
begin
  share := floor(pot * 0.95 / greatest(jsonb_array_length(w), 1));
  for p in select jsonb_array_elements_text(w) loop
    perform casino_add(p::uuid, share, r.game, 'Salon ' || r.code || ' : partie gagnée (pot ' || pot || ')');
  end loop;
  r.status := 'done'; r.deadline := null;
  r.state := r.state || jsonb_build_object('pot', pot, 'share', share);
  return r;
end $$;

-- applique les tours expirés (appelée à chaque lecture et action)
create or replace function casino_room_tick(r casino_rooms) returns casino_rooms language plpgsql volatile as $$
declare me int; guard int := 0; strikes int;
begin
  while r.status = 'playing' and r.deadline < now() and guard < 12 loop
    guard := guard + 1; me := (r.state->>'turn')::int;
    strikes := coalesce((r.players->me->>'strikes')::int, 0) + 1;
    r.players := jsonb_set(r.players, array[me::text, 'strikes'], to_jsonb(strikes));
    if strikes >= 3 then
      r.players := jsonb_set(r.players, array[me::text, 'out'], 'true');
      r.state := r.state || jsonb_build_object('last', (r.players->me->>'pseudo') || ' est exclu (3 tours sans jouer)');
      if r.game = 'grille' and r.state->>'phase' <> 'draw' then r.state := r.state || jsonb_build_object('phase', 'draw', 'hold', null, 'from', null); end if;
      if cardinality(casino_room_active(r)) = 1 then
        r.state := r.state || jsonb_build_object('winners', jsonb_build_array((casino_room_active(r))[1]));
      else
        r.state := jsonb_set(r.state, '{turn}', to_jsonb(casino_room_next(r, 1)));
        if r.game = 'grille' and r.state->>'ender' is not null then r.state := jsonb_set(r.state, '{left}', to_jsonb((r.state->>'left')::int - 1)); end if;
      end if;
    else
      r := case when r.game = 'couleurs' then casino_col_auto(r) else casino_gr_auto(r) end;
    end if;
    if r.state ? 'winners' then r := casino_room_finish(r); else r.deadline := now() + interval '30 seconds'; end if;
    r.version := r.version + 1;
  end loop;
  return r;
end $$;

create or replace function casino_room_save(r casino_rooms) returns void language sql volatile as $$
  update casino_rooms set players = r.players, state = r.state, secret = r.secret, status = r.status, host = r.host,
    deadline = r.deadline, version = r.version, updated_at = now() where id = r.id $$;

create or replace function casino_room_get(p_code text) returns casino_rooms language plpgsql volatile as $$
declare r casino_rooms;
begin
  select * into r from casino_rooms where code = upper(btrim(p_code)) for update;
  if r.id is null then raise exception 'Salon introuvable'; end if;
  r := casino_room_tick(r);
  return r;
end $$;

-- vue d'un joueur : l'état public, sa propre main (Couleurs) et les cartes retournées (Grille)
create or replace function casino_room_view(r casino_rooms, pid uuid) returns jsonb language plpgsql stable as $$
declare pl jsonb;
begin
  select jsonb_agg(p - 'strikes' || jsonb_build_object('me', (p->>'id')::uuid = pid,
      'cards', case when r.game = 'couleurs' and r.status <> 'lobby' then jsonb_array_length(r.secret->'hands'->(p->>'id')) end,
      'grid', case when r.game = 'grille' and r.status <> 'lobby' then
        (select jsonb_agg(case when jsonb_typeof(r.secret->'grids'->(p->>'id')->i) = 'null' then '"x"'::jsonb
                               when (r.state->'up'->(p->>'id')->>i)::boolean then r.secret->'grids'->(p->>'id')->i else 'null'::jsonb end order by i)
           from generate_series(0, 11) i) end,
      'score', case when r.game = 'grille' and r.status <> 'lobby' then
        (select coalesce(sum((r.secret->'grids'->(p->>'id')->>i)::int), 0) from generate_series(0, 11) i
          where jsonb_typeof(r.secret->'grids'->(p->>'id')->i) = 'number' and (r.state->'up'->(p->>'id')->>i)::boolean) end) order by o)
    into pl from jsonb_array_elements(r.players) with ordinality x(p, o);
  return jsonb_build_object('code', r.code, 'game', r.game, 'bet', r.bet, 'max', r.max_players, 'status', r.status, 'version', r.version,
    'host', r.host = pid, 'players', pl, 'state', r.state - 'up',
    'pile', case when r.game = 'grille' then r.secret->'pile'->-1 end,
    'deck', jsonb_array_length(coalesce(r.secret->'deck', '[]')),
    'hand', case when r.game = 'couleurs' then r.secret->'hands'->pid::text end,
    'left_ms', case when r.deadline is not null then greatest(0, floor(extract(epoch from r.deadline - now()) * 1000)) end);
end $$;

create or replace function casino_room_me(p_token text) returns casino_players language plpgsql volatile as $$
declare pl casino_players := casino_player(p_token);
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  return pl;
end $$;

create or replace function casino_rooms_list(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); r casino_rooms;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  -- ménage : salons d'attente abandonnés depuis 2 h (remboursés), parties finies depuis 1 jour
  for r in select * from casino_rooms where status = 'lobby' and updated_at < now() - interval '2 hours' for update skip locked loop
    perform casino_add((p->>'id')::uuid, r.bet, r.game, 'Salon ' || r.code || ' fermé : mise rendue') from jsonb_array_elements(r.players) p;
    delete from casino_rooms where id = r.id;
  end loop;
  delete from casino_rooms where status = 'done' and updated_at < now() - interval '1 day';
  return jsonb_build_object(
    'mine', (select code from casino_rooms x where x.status in ('lobby','playing') and x.players @> jsonb_build_array(jsonb_build_object('id', pid)) limit 1),
    'open', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'game', game, 'bet', bet, 'max', max_players, 'n', jsonb_array_length(players),
       'host', players->0->>'pseudo') order by created_at desc) from casino_rooms where status = 'lobby' and jsonb_array_length(players) < max_players), '[]'));
end $$;

create or replace function casino_room_create(p_token text, p_game text, p_bet int, p_max int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_room_me(p_token); v_code text; r casino_rooms;
begin
  if p_game not in ('couleurs','grille') then raise exception 'Jeu inconnu'; end if;
  perform casino_bet_ok(p_bet);
  if p_max is null or p_max < 2 or p_max > 6 then raise exception 'Entre 2 et 6 joueurs'; end if;
  if pl.coins < p_bet then raise exception 'Pas assez de jetons'; end if;
  if exists (select 1 from casino_rooms where status in ('lobby','playing') and players @> jsonb_build_array(jsonb_build_object('id', pl.id))) then
    raise exception 'Tu es déjà dans un salon'; end if;
  loop
    v_code := (select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ', 1 + floor(random() * 24)::int, 1), '') from generate_series(1, 4));
    exit when not exists (select 1 from casino_rooms where casino_rooms.code = v_code);
  end loop;
  perform casino_add(pl.id, -p_bet, p_game, 'Salon ' || v_code || ' : mise de ' || p_bet);
  insert into casino_rooms(code, game, host, bet, max_players, players)
    values (v_code, p_game, pl.id, p_bet, p_max, jsonb_build_array(jsonb_build_object('id', pl.id, 'pseudo', pl.pseudo, 'strikes', 0))) returning * into r;
  return casino_room_view(r, pl.id);
end $$;

create or replace function casino_room_join(p_token text, p_code text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_room_me(p_token); r casino_rooms := casino_room_get(p_code);
begin
  if r.players @> jsonb_build_array(jsonb_build_object('id', pl.id)) then return casino_room_view(r, pl.id); end if;
  if r.status <> 'lobby' then raise exception 'La partie a déjà commencé'; end if;
  if jsonb_array_length(r.players) >= r.max_players then raise exception 'Le salon est complet'; end if;
  if pl.coins < r.bet then raise exception 'Il faut % jetons pour rejoindre', r.bet; end if;
  if exists (select 1 from casino_rooms where status in ('lobby','playing') and players @> jsonb_build_array(jsonb_build_object('id', pl.id))) then
    raise exception 'Tu es déjà dans un autre salon'; end if;
  perform casino_add(pl.id, -r.bet, r.game, 'Salon ' || r.code || ' : mise de ' || r.bet);
  r.players := r.players || jsonb_build_array(jsonb_build_object('id', pl.id, 'pseudo', pl.pseudo, 'strikes', 0));
  r.version := r.version + 1; perform casino_room_save(r);
  return casino_room_view(r, pl.id);
end $$;

create or replace function casino_room_leave(p_token text, p_code text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_room_me(p_token); r casino_rooms := casino_room_get(p_code); i int; me int;
begin
  select (o - 1)::int into i from jsonb_array_elements(r.players) with ordinality x(p, o) where (p->>'id')::uuid = pl.id;
  if i is null then return null; end if;
  if r.status = 'lobby' then
    perform casino_add(pl.id, r.bet, r.game, 'Salon ' || r.code || ' quitté : mise rendue');
    r.players := r.players - i;
    if jsonb_array_length(r.players) = 0 then delete from casino_rooms where id = r.id; return null; end if;
    if r.host = pl.id then r.host := (r.players->0->>'id')::uuid; end if;
  elsif r.status = 'playing' then        -- abandon : la mise reste dans le pot
    me := (r.state->>'turn')::int;
    r.players := jsonb_set(r.players, array[i::text, 'out'], 'true');
    r.state := r.state || jsonb_build_object('last', pl.pseudo || ' abandonne');
    if cardinality(casino_room_active(r)) = 1 then
      r.state := r.state || jsonb_build_object('winners', jsonb_build_array((casino_room_active(r))[1])); r := casino_room_finish(r);
    elsif me = i then
      if r.game = 'grille' then r.state := r.state || jsonb_build_object('phase', 'draw', 'hold', null, 'from', null); end if;
      r.state := jsonb_set(r.state, '{turn}', to_jsonb(casino_room_next(r, 1))); r.deadline := now() + interval '30 seconds';
    end if;
  end if;
  r.version := r.version + 1; perform casino_room_save(r);
  return null;
end $$;

create or replace function casino_room_start(p_token text, p_code text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_room_me(p_token); r casino_rooms := casino_room_get(p_code);
begin
  if r.host <> pl.id then raise exception 'Seul l''hôte lance la partie'; end if;
  if r.status <> 'lobby' then raise exception 'La partie a déjà commencé'; end if;
  if jsonb_array_length(r.players) < 2 then raise exception 'Il faut au moins 2 joueurs'; end if;
  r.players := (select jsonb_agg(p order by random()) from jsonb_array_elements(r.players) p);   -- ordre de jeu au hasard
  r := case when r.game = 'couleurs' then casino_col_start(r) else casino_gr_start(r) end;
  r.status := 'playing'; r.deadline := now() + interval '30 seconds'; r.version := r.version + 1;
  perform casino_room_save(r);
  return casino_room_view(r, pl.id);
end $$;

create or replace function casino_room_act(p_token text, p_code text, p_action jsonb) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_room_me(p_token); r casino_rooms := casino_room_get(p_code); me int;
begin
  if r.status <> 'playing' then perform casino_room_save(r); raise exception 'La partie n''est pas en cours'; end if;
  me := (r.state->>'turn')::int;
  if (r.players->me->>'id')::uuid <> pl.id then perform casino_room_save(r); raise exception 'Ce n''est pas ton tour'; end if;
  r := case when r.game = 'couleurs' then casino_col_act(r, pl.id, p_action) else casino_gr_act(r, pl.id, p_action) end;
  r.players := jsonb_set(r.players, array[me::text, 'strikes'], '0');
  if r.state ? 'winners' then r := casino_room_finish(r);
  elsif (r.state->>'turn')::int <> me or r.game = 'grille' then r.deadline := now() + interval '30 seconds'; end if;
  r.version := r.version + 1;
  perform casino_room_save(r);
  return casino_room_view(r, pl.id);
end $$;

-- lecture régulière (toutes les ~1,2 s) ; renvoie {same:true} si rien n'a changé
create or replace function casino_room_state(p_token text, p_code text, p_version int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); r casino_rooms; v0 int;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  select version into v0 from casino_rooms where code = upper(btrim(p_code));
  if v0 is null then raise exception 'Salon introuvable'; end if;
  r := casino_room_get(p_code);
  if r.version <> v0 then perform casino_room_save(r); end if;
  if p_version is not null and r.version = p_version then return jsonb_build_object('same', true, 'left_ms', greatest(0, floor(extract(epoch from r.deadline - now()) * 1000))); end if;
  return casino_room_view(r, pid);
end $$;

-- stats : la mise de salon compte comme une partie ; le remboursement d'un salon quitté corrige le résultat net
revoke all on function casino_room_active(casino_rooms), casino_shuffle(jsonb), casino_room_next(casino_rooms, int), casino_refill(jsonb),
  casino_col_deck(), casino_col_playable(text, text, int), casino_col_draw(jsonb, uuid, int), casino_col_start(casino_rooms), casino_col_act(casino_rooms, uuid, jsonb),
  casino_col_auto(casino_rooms), casino_gr_deck(), casino_gr_score(jsonb), casino_gr_columns(casino_rooms, uuid), casino_gr_start(casino_rooms),
  casino_gr_endturn(casino_rooms, uuid), casino_gr_act(casino_rooms, uuid, jsonb), casino_gr_auto(casino_rooms), casino_room_finish(casino_rooms),
  casino_room_tick(casino_rooms), casino_room_save(casino_rooms), casino_room_get(text), casino_room_view(casino_rooms, uuid), casino_room_me(text)
  from public, anon, authenticated;
revoke all on function casino_rooms_list(text), casino_room_create(text, text, int, int), casino_room_join(text, text), casino_room_leave(text, text),
  casino_room_start(text, text), casino_room_act(text, text, jsonb), casino_room_state(text, text, int) from public;
grant execute on function casino_rooms_list(text), casino_room_create(text, text, int, int), casino_room_join(text, text), casino_room_leave(text, text),
  casino_room_start(text, text), casino_room_act(text, text, jsonb), casino_room_state(text, text, int) to anon, authenticated;
