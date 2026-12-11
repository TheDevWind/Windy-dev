-- ---------------------------------------------------------------- 1. Jeux : plus de plafond de mise
-- La mise minimale reste 10 jetons ; la seule limite est le solde du joueur.
-- (garde-fou technique à 10 millions : au-delà, les gains ne tiendraient plus dans un entier)

create or replace function casino_bet_ok(p_bet integer) returns void language plpgsql immutable as $$
begin
  if p_bet is null or p_bet < 10 then raise exception 'Mise : 10 jetons minimum'; end if;
  if p_bet > 10000000 then raise exception 'Mise trop grosse : 10 millions de jetons maximum'; end if;
end $$;

create or replace function casino_slots(p_token text, p_bet integer) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players; mult numeric[] := array[5,8,10,12,15,22];
        a int; b int; d int; win int := 0; c int;
begin
  pl := casino_player(p_token);
  perform casino_bet_ok(p_bet);
  if pl.coins < p_bet then raise exception 'Pas assez de jetons'; end if;
  a := 1 + floor(random() * 6)::int; b := 1 + floor(random() * 6)::int; d := 1 + floor(random() * 6)::int;
  if a = b and b = d then win := floor(p_bet * mult[a]);
  elsif a = b or b = d or a = d then win := floor(p_bet * 1.5); end if;
  c := casino_add(pl.id, win - p_bet, 'machine', 'Machine à sous (mise ' || p_bet || ')');
  return jsonb_build_object('reels', jsonb_build_array(a - 1, b - 1, d - 1), 'win', win, 'net', win - p_bet, 'coins', c);
end $$;

create or replace function casino_flip(p_token text, p_bet integer, p_side text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players; res text; net int; c int;
begin
  pl := casino_player(p_token);
  if p_side not in ('pile','face') then raise exception 'Choisis pile ou face'; end if;
  perform casino_bet_ok(p_bet);
  if pl.coins < p_bet then raise exception 'Pas assez de jetons'; end if;
  res := case when random() < 0.5 then 'pile' else 'face' end;
  net := case when res = p_side then floor(p_bet * 0.9)::int else -p_bet end;
  c := casino_add(pl.id, net, 'pileface', 'Pile ou face (mise ' || p_bet || ')');
  return jsonb_build_object('result', res, 'won', res = p_side, 'net', net, 'coins', c);
end $$;

create or replace function casino_roulette(p_token text, p_bets jsonb) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare
  pl casino_players; b jsonb; t text; v int; a int; total bigint := 0; ret bigint := 0; n int; hit boolean;
  reds int[] := array[1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36]; red boolean; c int;
begin
  pl := casino_player(p_token);
  if p_bets is null or jsonb_typeof(p_bets) <> 'array' or jsonb_array_length(p_bets) = 0 then raise exception 'Place au moins une mise'; end if;
  if jsonb_array_length(p_bets) > 60 then raise exception 'Trop de mises'; end if;
  for b in select * from jsonb_array_elements(p_bets) loop
    t := b->>'type'; v := nullif(b->>'value','')::int; a := (b->>'amount')::int;
    if a is null or a < 1 then raise exception 'Mise invalide'; end if;
    if t not in ('num','rouge','noir','pair','impair','manque','passe','douzaine','colonne') then raise exception 'Type de mise inconnu'; end if;
    if t = 'num' and (v is null or v < 0 or v > 36) then raise exception 'Numéro invalide'; end if;
    if t in ('douzaine','colonne') and (v is null or v < 1 or v > 3) then raise exception 'Mise invalide'; end if;
    total := total + a;
  end loop;
  if total < 10 then raise exception 'Mise totale : 10 jetons minimum'; end if;
  if total > 10000000 then raise exception 'Mise trop grosse : 10 millions de jetons maximum'; end if;
  if pl.coins < total then raise exception 'Pas assez de jetons'; end if;

  n := floor(random() * 37)::int;
  red := n = any(reds);
  for b in select * from jsonb_array_elements(p_bets) loop
    t := b->>'type'; v := nullif(b->>'value','')::int; a := (b->>'amount')::int;
    hit := case t
      when 'num' then n = v
      when 'rouge' then n > 0 and red
      when 'noir' then n > 0 and not red
      when 'pair' then n > 0 and n % 2 = 0
      when 'impair' then n % 2 = 1
      when 'manque' then n between 1 and 18
      when 'passe' then n between 19 and 36
      when 'douzaine' then n > 0 and (n - 1) / 12 + 1 = v
      when 'colonne' then n > 0 and (n - 1) % 3 + 1 = v
    end;
    if hit then ret := ret + a::bigint * case when t = 'num' then 36 when t in ('douzaine','colonne') then 3 else 2 end; end if;
  end loop;

  c := casino_add(pl.id, (ret - total)::int, 'roulette', 'Roulette : le ' || n || ' est sorti (mise ' || total || ')');
  return jsonb_build_object('n', n, 'color', case when n = 0 then 'vert' when red then 'rouge' else 'noir' end,
    'total', total, 'win', ret, 'net', ret - total, 'coins', c);
end $$;

create or replace function casino_blackjack(p_token text, p_action text, p_bet integer default null) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare
  pl casino_players; g casino_bj; pv int; dv int;
  pbj boolean; dbj boolean; outcome text; payout int := 0; done boolean := false;
begin
  pl := casino_player(p_token);
  select * into g from casino_bj where player_id = pl.id;

  if p_action = 'state' then
    if g.player_id is null then return null; end if;
    return jsonb_build_object('state','play','bet',g.bet,'player',to_jsonb(g.player),'dealer',jsonb_build_array(g.dealer[1]),
      'pv',casino_bj_value(g.player),'dv',casino_bj_value(array[g.dealer[1]]),'can_double',array_length(g.player,1) = 2 and pl.coins >= g.bet,'coins',pl.coins);
  end if;

  if p_action = 'deal' then
    if g.player_id is not null then raise exception 'Une main est déjà en cours'; end if;
    perform casino_bet_ok(p_bet);
    if pl.coins < p_bet then raise exception 'Pas assez de jetons'; end if;
    perform casino_add(pl.id, -p_bet, 'blackjack', 'Blackjack (mise ' || p_bet || ')');
    insert into casino_bj(player_id, bet, player, dealer)
      values (pl.id, p_bet, array[casino_bj_card(), casino_bj_card()], array[casino_bj_card(), casino_bj_card()])
      returning * into g;
    if casino_bj_value(g.player) = 21 or casino_bj_value(g.dealer) = 21 then done := true; end if;
  elsif g.player_id is null then
    raise exception 'Aucune main en cours';
  elsif p_action = 'hit' then
    g.player := g.player || casino_bj_card();
    if casino_bj_value(g.player) >= 21 then done := true; end if;
  elsif p_action = 'double' then
    if array_length(g.player,1) <> 2 then raise exception 'On ne peut doubler que sur les deux premières cartes'; end if;
    perform casino_add(pl.id, -g.bet, 'blackjack', 'Blackjack : mise doublée');
    g.bet := g.bet * 2;
    g.player := g.player || casino_bj_card();
    done := true;
  elsif p_action = 'stand' then
    done := true;
  else
    raise exception 'Action inconnue';
  end if;

  if not done then
    update casino_bj set player = g.player, bet = g.bet where player_id = pl.id;
    select coins into pl.coins from casino_players where id = pl.id;
    return jsonb_build_object('state','play','bet',g.bet,'player',to_jsonb(g.player),'dealer',jsonb_build_array(g.dealer[1]),
      'pv',casino_bj_value(g.player),'dv',casino_bj_value(array[g.dealer[1]]),'can_double',array_length(g.player,1) = 2 and pl.coins >= g.bet,'coins',pl.coins);
  end if;

  pv := casino_bj_value(g.player);
  pbj := pv = 21 and array_length(g.player,1) = 2;
  dbj := casino_bj_value(g.dealer) = 21;
  if pv <= 21 and not pbj and not dbj then
    while casino_bj_value(g.dealer) < 17 loop g.dealer := g.dealer || casino_bj_card(); end loop;
  end if;
  dv := casino_bj_value(g.dealer);

  if pv > 21 then outcome := 'bust';
  elsif pbj and dbj then outcome := 'push'; payout := g.bet;
  elsif pbj then outcome := 'blackjack'; payout := g.bet + floor(g.bet * 1.5)::int;
  elsif dbj then outcome := 'lose';
  elsif dv > 21 or pv > dv then outcome := 'win'; payout := g.bet * 2;
  elsif pv = dv then outcome := 'push'; payout := g.bet;
  else outcome := 'lose'; end if;

  delete from casino_bj where player_id = pl.id;
  if payout > 0 then
    pl.coins := casino_add(pl.id, payout, 'blackjack',
      case outcome when 'push' then 'Blackjack : égalité, mise rendue' when 'blackjack' then 'Blackjack naturel' else 'Blackjack gagné' end);
  else
    select coins into pl.coins from casino_players where id = pl.id;
  end if;

  return jsonb_build_object('state','done','bet',g.bet,'player',to_jsonb(g.player),'dealer',to_jsonb(g.dealer),
    'pv',pv,'dv',dv,'outcome',outcome,'payout',payout,'net',payout - g.bet,'coins',pl.coins);
end $$;

-- Tables de blackjack et de fléchettes : même règle, par remplacement dans la définition en place
do $$
declare f text; d text; n text;
begin
  foreach f in array array['casino_table_create(text,text,text,integer)', 'casino_bj_act(casino_tables,integer,text,jsonb)'] loop
    if to_regprocedure(f) is null then continue; end if;
    d := pg_get_functiondef(to_regprocedure(f));
    n := replace(replace(replace(d,
      '(p_bet is null or p_bet < 10 or p_bet > 500) then raise exception ''Mise entre 10 et 500 jetons''',
      '(p_bet is null or p_bet < 10 or p_bet > 10000000) then raise exception ''Mise : 10 jetons minimum'''),
      'if amt < 10 or amt > 500 then raise exception ''Mise entre 10 et 500 jetons''',
      'if amt < 10 or amt > 10000000 then raise exception ''Mise : 10 jetons minimum'''),
      'Mise entre 10 et 500 jetons', 'Mise : 10 jetons minimum');
    if n <> d then execute n; raise notice 'plafond de mise retiré : %', f; end if;
  end loop;
end $$;
