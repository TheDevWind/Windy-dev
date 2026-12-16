-- ---------------------------------------------------------------- v5 / config publique
-- Remplace la version v4 : ajoute la garde-robe et les mini-jeux.
create or replace function casino_config() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'tabs', casino_tabs_state(),
    'wheel', (select jsonb_build_object('enabled', (w->>'enabled')::boolean,
      'segments', coalesce((select jsonb_agg(jsonb_build_object('label', x->>'label', 'kind', x->>'kind', 'color', x->>'color', 'amount', (x->>'amount')::int,
          'chance', round(greatest(coalesce((x->>'weight')::numeric, 0), 0) * 100 / nullif((select sum(greatest(coalesce((y->>'weight')::numeric, 0), 0)) from jsonb_array_elements(w->'segments') y), 0), 1)) order by o)
        from jsonb_array_elements(w->'segments') with ordinality t(x, o)), '[]')) from (select casino_wheel_conf() w) z),
    'loans', casino_loans_conf(),
    'proposals', jsonb_build_object('reward', (casino_opt('proposals')->>'reward')::int, 'max_pending', (casino_opt('proposals')->>'max_pending')::int),
    'wardrobe', casino_wardrobe_conf(),
    'avpieces', casino_av_pieces(),
    'minigames', casino_minigames_conf(),
    'conquete', jsonb_build_object('enabled', coalesce((casino_cq_conf()->>'enabled')::boolean, true),
      'opens_at', (select opens_at from casino_cq_world where id = 1 and not opened and not finished and opens_at > now()),
      'season', (select case when test then 'test' else season::text end from casino_cq_world where id = 1)))
$$;

revoke all on function casino_config() from public;
grant execute on function casino_config() to anon, authenticated;
