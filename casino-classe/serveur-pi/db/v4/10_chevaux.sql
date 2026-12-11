-- ---------------------------------------------------------------- 10. Courses de chevaux (solo)
-- 6 chevaux, du favori à l'outsider. Paris « gagnant » (1er) ou « placé » (dans les 3 premiers), plusieurs paris par course.
-- L'arrivée est tirée d'un coup : chaque cheval reçoit un temps -ln(u)/force, le plus petit gagne
-- (le 1er sort avec la probabilité de sa force, puis le 2e parmi les autres, etc.).
-- Cotes (mise comprise) = 0,95 / probabilité, arrondies vers le bas : le joueur récupère environ 95 % de ses mises.
-- Les tableaux HORSES du front doivent rester égaux à ceux-ci.
create or replace function casino_horses_conf() returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'names', jsonb_build_array('Éclair', 'Caramel', 'Tornade', 'Biscotte', 'Comète', 'Pistache'),
    'force', jsonb_build_array(0.30, 0.22, 0.17, 0.13, 0.10, 0.08),
    'gagnant', jsonb_build_array(3.16, 4.31, 5.58, 7.30, 9.50, 11.87),
    'place', jsonb_build_array(1.27, 1.49, 1.76, 2.16, 2.70, 3.29)) $$;

-- p_bets = [{horse: 0..5, type: 'gagnant' | 'place', amount}]
create or replace function casino_horses(p_token text, p_bets jsonb) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players; conf jsonb := casino_horses_conf(); b jsonb; h int; t text; a int; total bigint := 0; ret numeric := 0;
        arrivee int[]; temps jsonb; c int; net int;
begin
  pl := casino_player(p_token);
  if p_bets is null or jsonb_typeof(p_bets) <> 'array' or jsonb_array_length(p_bets) = 0 then raise exception 'Choisis au moins un cheval'; end if;
  if jsonb_array_length(p_bets) > 12 then raise exception 'Trop de paris'; end if;
  for b in select * from jsonb_array_elements(p_bets) loop
    h := (b->>'horse')::int; t := b->>'type'; a := (b->>'amount')::int;
    if h is null or h < 0 or h > 5 then raise exception 'Cheval inconnu'; end if;
    if t is null or t not in ('gagnant', 'place') then raise exception 'Pari inconnu'; end if;
    if a is null or a < 1 then raise exception 'Mise invalide'; end if;
    total := total + a;
  end loop;
  if total > 2147483647 then raise exception 'Mise trop grosse'; end if;
  perform casino_bet_ok(total::int);
  if pl.coins < total then raise exception 'Pas assez de jetons'; end if;

  select array_agg(i order by tm), jsonb_agg(jsonb_build_object('horse', i, 'time', round(tm::numeric, 4)) order by i)
    into arrivee, temps
    from (select i, -ln(1 - random()) / (conf->'force'->>i)::float8 as tm from generate_series(0, 5) i) x;

  for b in select * from jsonb_array_elements(p_bets) loop
    h := (b->>'horse')::int; t := b->>'type'; a := (b->>'amount')::int;
    if (t = 'gagnant' and arrivee[1] = h) or (t = 'place' and h = any(arrivee[1:3])) then
      ret := ret + floor(a * (conf->t->>h)::numeric);
    end if;
  end loop;
  net := (ret - total)::int;
  c := casino_add(pl.id, net, 'chevaux', 'Course : ' || (conf->'names'->>arrivee[1]) || ' gagne (mise ' || total || ')');
  return jsonb_build_object('order', to_jsonb(arrivee), 'times', temps, 'total', total, 'won', ret::bigint, 'net', net, 'coins', c);
end $$;

-- statistiques : une course = une partie (une seule ligne de journal)
create or replace function casino_game_of(k text) returns text language sql immutable as $$
  select case when k in ('machine','pileface','roulette','blackjack','flechettes','mines','crash','couleurs','grille','chevaux') then k end $$;

revoke all on function casino_horses_conf() from public, anon, authenticated;
revoke all on function casino_horses(text, jsonb) from public;
grant execute on function casino_horses(text, jsonb) to anon, authenticated;
