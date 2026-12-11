-- ---------------------------------------------------------------- 3. Statistiques publiques et temps de jeu
alter table casino_players add column if not exists play_seconds bigint not null default 0;
alter table casino_players add column if not exists last_ping timestamptz;

-- Appelée par le site toutes les 60 s quand l'onglet est visible. Un écart de plus de 150 s = nouvelle session.
create or replace function casino_ping(p_token text) returns bigint language plpgsql security definer set search_path to 'public' as $$
declare pid uuid; lp timestamptz; total bigint;
begin
  select s.player_id into pid from casino_sessions s where s.token = p_token;
  if pid is null then return null; end if;
  select last_ping into lp from casino_players where id = pid;
  update casino_players set
    play_seconds = play_seconds + case when lp is not null and now() - lp < interval '150 seconds'
                                       then least(extract(epoch from now() - lp)::bigint, 90) else 0 end,
    last_ping = now()
  where id = pid returning play_seconds into total;
  return total;
end $$;

create or replace function casino_game_of(k text) returns text language sql immutable as $$
  select case when k in ('machine','pileface','roulette','blackjack','flechettes','mines','crash','couleurs','grille') then k end $$;

-- blackjack, fléchettes et jeux à plusieurs écrivent la mise puis le gain : une partie = une mise (hors doublement)
create or replace function casino_is_play(k text, amt int, d text) returns boolean language sql immutable as $$
  select case when k in ('blackjack','flechettes','couleurs','grille') then amt < 0 and coalesce(d, '') not ilike '%doubl%'
              else casino_game_of(k) is not null end $$;

-- Résumé de tous les joueurs (page Stats)
create or replace function casino_stats_all(p_token text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from casino_sessions where token = p_token) then raise exception 'Session expirée'; end if;
  return coalesce((select jsonb_agg(x order by x->>'pseudo') from (
    select jsonb_build_object('pseudo', p.pseudo, 'coins', p.coins, 'play', p.play_seconds,
      'online', coalesce(p.last_ping > now() - interval '150 seconds', false),
      'cards', (select count(distinct card_id) from casino_inventory i where i.player_id = p.id),
      'games', (select count(*) from casino_log l where l.player_id = p.id and casino_is_play(l.kind, l.amount, l.detail))) x
    from casino_players p where not p.banned) t), '[]');
end $$;

-- Fiche détaillée d'un joueur, visible par toute la classe
create or replace function casino_player_stats(p_token text, p_pseudo text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare p casino_players; total_cards int;
begin
  if not exists (select 1 from casino_sessions where token = p_token) then raise exception 'Session expirée'; end if;
  select * into p from casino_players where lower(pseudo) = lower(p_pseudo) and not banned;
  if p.id is null then raise exception 'Joueur introuvable'; end if;
  select count(*) into total_cards from casino_cards where active;
  return jsonb_build_object(
    'pseudo', p.pseudo, 'since', p.created_at, 'coins', p.coins, 'play', p.play_seconds,
    'online', coalesce(p.last_ping > now() - interval '150 seconds', false),
    'rank', (select count(*) + 1 from casino_players o where o.coins > p.coins and not o.banned),
    'cards', jsonb_build_object(
      'unique', (select count(distinct card_id) from casino_inventory where player_id = p.id),
      'total', (select count(*) from casino_inventory where player_id = p.id),
      'catalog', total_cards,
      'by_rarity', coalesce((select jsonb_object_agg(rarity, n) from (select c.rarity, count(*) n from casino_inventory i
                     join casino_cards c on c.id = i.card_id where i.player_id = p.id group by c.rarity) r), '{}'),
      'best', (select jsonb_build_object('name', c.name, 'rarity', c.rarity, 'num', c.num) from casino_inventory i join casino_cards c on c.id = i.card_id
                where i.player_id = p.id order by array_position(array['commune','rare','epique','legendaire','mythique','prismatique','secrete'], c.rarity) desc, c.num limit 1)),
    'games', coalesce((select jsonb_object_agg(g, jsonb_build_object('plays', plays, 'wins', wins, 'net', net, 'best', best)) from (
                select casino_game_of(kind) g, count(*) filter (where casino_is_play(kind, amount, detail)) plays, count(*) filter (where amount > 0) wins,
                       sum(amount) net, max(amount) best
                  from casino_log where player_id = p.id and casino_game_of(kind) is not null group by 1) s), '{}'),
    'cases_opened', (select count(*) from casino_log where player_id = p.id and kind = 'caisse'),
    'missions', (select count(*) from casino_claims where player_id = p.id and status = 'approved'),
    'biggest_win', (select max(amount) from casino_log where player_id = p.id and casino_game_of(kind) is not null));
end $$;

revoke all on function casino_ping(text), casino_stats_all(text), casino_player_stats(text, text) from public;
grant execute on function casino_ping(text), casino_stats_all(text), casino_player_stats(text, text) to anon, authenticated;
revoke all on function casino_game_of(text), casino_is_play(text, int, text) from public;
