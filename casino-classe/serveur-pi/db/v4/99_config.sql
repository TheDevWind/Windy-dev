-- Configuration publique pour le site (onglets visibles, roue, banque, propositions)
create or replace function casino_config() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'tabs', casino_tabs_state(),
    'wheel', (select jsonb_build_object('enabled', (w->>'enabled')::boolean,
      'segments', coalesce((select jsonb_agg(jsonb_build_object('label', x->>'label', 'kind', x->>'kind', 'color', x->>'color', 'amount', (x->>'amount')::int,
          'chance', round(greatest(coalesce((x->>'weight')::numeric, 0), 0) * 100 / nullif((select sum(greatest(coalesce((y->>'weight')::numeric, 0), 0)) from jsonb_array_elements(w->'segments') y), 0), 1)) order by o)
        from jsonb_array_elements(w->'segments') with ordinality t(x, o)), '[]')) from (select casino_wheel_conf() w) z),
    'loans', casino_loans_conf(),
    'proposals', jsonb_build_object('reward', (casino_opt('proposals')->>'reward')::int, 'max_pending', (casino_opt('proposals')->>'max_pending')::int))
$$;

-- droits : explicites, pour ne pas dépendre du droit par défaut de PUBLIC
revoke all on function casino_config(), casino_tabs_state() from public;
grant execute on function casino_config(), casino_tabs_state() to anon, authenticated;
revoke all on function casino_bet_ok(int) from public, anon, authenticated;
