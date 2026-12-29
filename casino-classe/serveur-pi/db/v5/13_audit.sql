-- Audit 5.10 : gains énormes et reprise du Crash. Rejouable.
--  - les gains des Mines et du Crash sont plafonnés à 100 millions de jetons par partie
--    (avant : au-delà de 2,1 milliards, la partie plantait et le Crash restait bloqué) ;
--  - casino_add calcule en grand nombre et plafonne le solde à 2 milliards ;
--  - casino_crash_resume : reprend une partie de Crash après un rechargement de la page.

create or replace function casino_win_cap() returns int language sql immutable as $$ select 100000000 $$;

create or replace function casino_add(p_player uuid, p_amount integer, p_kind text, p_detail text) returns integer
 language plpgsql security definer set search_path to 'public' as $$
declare c int;
begin
  update casino_players set coins = least(coins::bigint + p_amount, 2000000000)::int
   where id = p_player and coins::bigint + p_amount >= 0 returning coins into c;
  if c is null then raise exception 'Pas assez de jetons'; end if;
  insert into casino_log(player_id, kind, amount, detail) values (p_player, p_kind, p_amount, p_detail);
  return c;
end $$;

create or replace function casino_mines_json(g casino_mines, reveal boolean) returns jsonb
 language sql stable as $$
  select jsonb_build_object('bet', g.bet, 'mines', g.n_mines, 'revealed', to_jsonb(g.revealed),
    'mult', case when cardinality(g.revealed) = 0 then 1 else casino_mines_mult(g.n_mines, cardinality(g.revealed)) end,
    'next', casino_mines_mult(g.n_mines, cardinality(g.revealed) + 1),
    'cashout', least(floor(g.bet * case when cardinality(g.revealed) = 0 then 1 else casino_mines_mult(g.n_mines, cardinality(g.revealed)) end), casino_win_cap()),
    'cap', casino_win_cap(),
    'grid', case when reveal then to_jsonb(g.mines) end)
$$;

create or replace function casino_mines_cashout(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); g casino_mines; pay int; c int; m numeric;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  select * into g from casino_mines where player_id = pl.id for update;
  if g.player_id is null then raise exception 'Aucune partie en cours'; end if;
  if cardinality(g.revealed) = 0 then raise exception 'Découvre au moins une case avant d''encaisser'; end if;
  m := casino_mines_mult(g.n_mines, cardinality(g.revealed));
  pay := least(floor(g.bet * m), casino_win_cap());
  c := casino_add(pl.id, pay, 'mines', 'Mines : encaissé ×' || m || case when pay = casino_win_cap() then ' (gain plafonné)' else '' end);
  delete from casino_mines where player_id = pl.id;
  return casino_mines_json(g, true) || jsonb_build_object('over', true, 'won', pay, 'net', pay - g.bet, 'coins', c);
end $$;

create or replace function casino_crash_end(g casino_crash, m numeric) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare at_ numeric; pay int := 0; c int;
begin
  at_ := case when g.target is not null and g.target <= g.crash and (m is null or m >= g.target) then g.target
              when m is not null and m < g.crash then m end;
  if at_ is not null then
    pay := least(floor(g.bet * at_), casino_win_cap());
    c := casino_add(g.player_id, pay, 'crash', 'Crash : encaissé à ×' || at_ || case when pay = casino_win_cap() then ' (gain plafonné)' else '' end);
  else
    c := casino_add(g.player_id, 0, 'crash', 'Crash : perdu à ×' || g.crash || ' (mise ' || g.bet || ')');
  end if;
  delete from casino_crash where player_id = g.player_id;
  return jsonb_build_object('over', true, 'crash', g.crash, 'at', at_, 'won', pay, 'net', pay - g.bet, 'coins', c, 'bet', g.bet);
end $$;

-- vérification pendant la partie : renvoie aussi le temps écoulé côté serveur, pour caler l'affichage
create or replace function casino_crash_peek(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); g casino_crash; m numeric;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  select * into g from casino_crash where player_id = pid for update;
  if g.player_id is null then return jsonb_build_object('over', true, 'none', true); end if;
  m := casino_crash_at(g);
  if m >= g.crash or (g.target is not null and m >= g.target) then return casino_crash_end(g, null); end if;
  return jsonb_build_object('over', false, 'm', m, 'elapsed', extract(epoch from clock_timestamp() - g.started_at));
end $$;

-- reprise après un rechargement : la partie en cours (mise, encaissement auto, temps écoulé), ou son résultat si elle est finie
create or replace function casino_crash_resume(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token); g casino_crash; m numeric;
begin
  if pid is null then raise exception 'Session expirée'; end if;
  perform casino_player(p_token);
  select * into g from casino_crash where player_id = pid for update;
  if g.player_id is null then return null; end if;
  m := casino_crash_at(g);
  if m >= g.crash or (g.target is not null and m >= g.target) then return casino_crash_end(g, null); end if;
  return jsonb_build_object('over', false, 'bet', g.bet, 'target', g.target, 'm', m, 'elapsed', extract(epoch from clock_timestamp() - g.started_at));
end $$;

revoke all on function casino_win_cap(), casino_add(uuid, integer, text, text), casino_mines_json(casino_mines, boolean), casino_crash_end(casino_crash, numeric)
  from public, anon, authenticated;
revoke all on function casino_mines_cashout(text), casino_crash_peek(text), casino_crash_resume(text) from public;
grant execute on function casino_mines_cashout(text), casino_crash_peek(text), casino_crash_resume(text) to anon, authenticated;

-- cotes des courses lues par le site (au lieu d'une copie dans index.html) ; la force des chevaux reste privée
create or replace function casino_horses_odds() returns jsonb language sql stable security definer set search_path = public as $$
  select casino_horses_conf() - 'force' $$;
revoke all on function casino_horses_odds() from public;
grant execute on function casino_horses_odds() to anon, authenticated;
