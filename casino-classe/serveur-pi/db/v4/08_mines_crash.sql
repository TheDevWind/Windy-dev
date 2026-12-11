-- ---------------------------------------------------------------- 8. Jeux solo : Mines et Crash (retour joueur 97 %)
-- ===== Mines : grille 5×5, le joueur choisit le nombre de mines, encaisse quand il veut
create table if not exists casino_mines(
  player_id uuid primary key references casino_players(id) on delete cascade,
  bet int not null, n_mines int not null, mines int[] not null, revealed int[] not null default '{}',
  started_at timestamptz not null default now());
alter table casino_mines enable row level security;

-- multiplicateur après k cases sûres avec m mines : 0,97 / P(k cases sûres d'affilée)
create or replace function casino_mines_mult(m int, k int) returns numeric language plpgsql immutable as $$
declare p numeric := 1;
begin
  for i in 0 .. k - 1 loop p := p * (25 - m - i)::numeric / (25 - i); end loop;
  return floor(0.97 / p * 100) / 100;
end $$;

create or replace function casino_mines_json(g casino_mines, reveal boolean) returns jsonb language sql stable as $$
  select jsonb_build_object('bet', g.bet, 'mines', g.n_mines, 'revealed', to_jsonb(g.revealed),
    'mult', case when cardinality(g.revealed) = 0 then 1 else casino_mines_mult(g.n_mines, cardinality(g.revealed)) end,
    'next', casino_mines_mult(g.n_mines, cardinality(g.revealed) + 1),
    'cashout', floor(g.bet * case when cardinality(g.revealed) = 0 then 1 else casino_mines_mult(g.n_mines, cardinality(g.revealed)) end),
    'grid', case when reveal then to_jsonb(g.mines) end)
$$;

create or replace function casino_mines_state(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); g casino_mines;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  select * into g from casino_mines where player_id = pid;
  return case when g.player_id is null then null else casino_mines_json(g, false) end;
end $$;

create or replace function casino_mines_start(p_token text, p_bet int, p_mines int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); g casino_mines;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  perform casino_bet_ok(p_bet);
  if p_mines is null or p_mines < 1 or p_mines > 24 then raise exception 'Entre 1 et 24 mines'; end if;
  if exists (select 1 from casino_mines where player_id = pl.id) then raise exception 'Termine d''abord ta partie en cours'; end if;
  if pl.coins < p_bet then raise exception 'Pas assez de jetons'; end if;
  perform casino_add(pl.id, -p_bet, 'mines', 'Mines (mise ' || p_bet || ', ' || p_mines || ' mines)');
  insert into casino_mines(player_id, bet, n_mines, mines)
    values (pl.id, p_bet, p_mines, (select array_agg(c order by c) from (select c from generate_series(0, 24) c order by random() limit p_mines) x))
    returning * into g;
  return casino_mines_json(g, false) || jsonb_build_object('coins', pl.coins - p_bet);
end $$;

create or replace function casino_mines_cashout(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); g casino_mines; pay int; c int;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  select * into g from casino_mines where player_id = pl.id for update;
  if g.player_id is null then raise exception 'Aucune partie en cours'; end if;
  if cardinality(g.revealed) = 0 then raise exception 'Découvre au moins une case avant d''encaisser'; end if;
  pay := floor(g.bet * casino_mines_mult(g.n_mines, cardinality(g.revealed)));
  c := casino_add(pl.id, pay, 'mines', 'Mines : encaissé ×' || casino_mines_mult(g.n_mines, cardinality(g.revealed)));
  delete from casino_mines where player_id = pl.id;
  return casino_mines_json(g, true) || jsonb_build_object('over', true, 'won', pay, 'net', pay - g.bet, 'coins', c);
end $$;

create or replace function casino_mines_pick(p_token text, p_cell int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); g casino_mines;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  select * into g from casino_mines where player_id = pl.id for update;
  if g.player_id is null then raise exception 'Aucune partie en cours'; end if;
  if p_cell is null or p_cell < 0 or p_cell > 24 then raise exception 'Case invalide'; end if;
  if p_cell = any(g.revealed) then return casino_mines_json(g, false); end if;
  if p_cell = any(g.mines) then
    perform casino_add(pl.id, 0, 'mines', 'Mines : perdu (mise ' || g.bet || ')');
    delete from casino_mines where player_id = pl.id;
    return casino_mines_json(g, true) || jsonb_build_object('over', true, 'boom', p_cell, 'won', 0, 'net', -g.bet, 'coins', pl.coins);
  end if;
  update casino_mines set revealed = revealed || p_cell where player_id = pl.id returning * into g;
  if cardinality(g.revealed) = 25 - g.n_mines then   -- toutes les cases sûres : encaissement automatique
    return casino_mines_cashout(p_token);
  end if;
  return casino_mines_json(g, false);
end $$;

-- ===== Crash : le multiplicateur monte (×e^(0,1·t)) jusqu'au crash tiré d'avance par le serveur
create table if not exists casino_crash(
  player_id uuid primary key references casino_players(id) on delete cascade,
  bet int not null, target numeric, crash numeric not null, started_at timestamptz not null default clock_timestamp());
alter table casino_crash enable row level security;

create or replace function casino_crash_at(g casino_crash) returns numeric language sql volatile as $$
  select floor(exp(0.1 * extract(epoch from clock_timestamp() - g.started_at)) * 100) / 100 $$;

-- termine la partie : gagnée au multiplicateur m (ou à la cible si elle a été atteinte avant le crash), sinon perdue
create or replace function casino_crash_end(g casino_crash, m numeric) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare at_ numeric; pay int := 0; c int;
begin
  at_ := case when g.target is not null and g.target <= g.crash and (m is null or m >= g.target) then g.target
              when m is not null and m < g.crash then m end;
  if at_ is not null then
    pay := floor(g.bet * at_);
    c := casino_add(g.player_id, pay, 'crash', 'Crash : encaissé à ×' || at_);
  else
    c := casino_add(g.player_id, 0, 'crash', 'Crash : perdu à ×' || g.crash || ' (mise ' || g.bet || ')');
  end if;
  delete from casino_crash where player_id = g.player_id;
  return jsonb_build_object('over', true, 'crash', g.crash, 'at', at_, 'won', pay, 'net', pay - g.bet, 'coins', c);
end $$;

create or replace function casino_crash_start(p_token text, p_bet int, p_target numeric) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); g casino_crash; old jsonb;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  perform casino_bet_ok(p_bet);
  if p_target is not null and (p_target < 1.01 or p_target > 1000) then raise exception 'Encaissement auto entre ×1,01 et ×1000'; end if;
  select * into g from casino_crash where player_id = pl.id for update;
  if g.player_id is not null then old := casino_crash_end(g, casino_crash_at(g)); select * into pl from casino_players where id = pl.id; end if;
  if pl.coins < p_bet then raise exception 'Pas assez de jetons'; end if;
  perform casino_add(pl.id, -p_bet, 'crash', 'Crash (mise ' || p_bet || ')');
  insert into casino_crash(player_id, bet, target, crash)
    values (pl.id, p_bet, p_target, least(1000, greatest(1, floor(97 / (1 - random())) / 100.0))) returning * into g;
  return jsonb_build_object('bet', p_bet, 'target', p_target, 'coins', pl.coins - p_bet, 'previous', old);
end $$;

-- le site demande régulièrement où on en est ; le crash n'est révélé qu'une fois atteint
create or replace function casino_crash_peek(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); g casino_crash; m numeric;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  select * into g from casino_crash where player_id = pid for update;
  if g.player_id is null then return jsonb_build_object('over', true, 'none', true); end if;
  m := casino_crash_at(g);
  if m >= g.crash or (g.target is not null and m >= g.target) then return casino_crash_end(g, null); end if;
  return jsonb_build_object('over', false, 'm', m);
end $$;

create or replace function casino_crash_cashout(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); g casino_crash;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  perform casino_player(p_token);
  select * into g from casino_crash where player_id = pid for update;
  if g.player_id is null then raise exception 'Aucune partie en cours'; end if;
  return casino_crash_end(g, casino_crash_at(g));
end $$;

-- stats : Mines et Crash écrivent la mise puis le gain, comme le blackjack
create or replace function casino_is_play(k text, amt int, d text) returns boolean language sql immutable as $$
  select case when k in ('blackjack','flechettes','couleurs','grille','mines','crash') then amt < 0 and coalesce(d, '') not ilike '%doubl%'
              else casino_game_of(k) is not null end $$;

revoke all on function casino_mines_mult(int, int), casino_mines_json(casino_mines, boolean), casino_crash_at(casino_crash), casino_crash_end(casino_crash, numeric) from public, anon, authenticated;
revoke all on function casino_mines_state(text), casino_mines_start(text, int, int), casino_mines_pick(text, int), casino_mines_cashout(text),
  casino_crash_start(text, int, numeric), casino_crash_peek(text), casino_crash_cashout(text) from public;
grant execute on function casino_mines_state(text), casino_mines_start(text, int, int), casino_mines_pick(text, int), casino_mines_cashout(text),
  casino_crash_start(text, int, numeric), casino_crash_peek(text), casino_crash_cashout(text) to anon, authenticated;
