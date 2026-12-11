-- Configuration publique pour le site (onglets visibles, roue, banque, propositions)
create or replace function casino_config() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'tabs', casino_tabs_state(),
    'wheel', jsonb_build_object('enabled', coalesce((casino_opt('wheel')->>'enabled')::boolean, false),
      'segments', coalesce((select jsonb_agg(jsonb_build_object('label', s->>'label', 'kind', s->>'kind', 'color', s->>'color') order by o)
                             from jsonb_array_elements(casino_opt('wheel')->'segments') with ordinality x(s, o)), '[]')),
    'loans', casino_loans_conf(),
    'proposals', jsonb_build_object('reward', (casino_opt('proposals')->>'reward')::int, 'max_pending', (casino_opt('proposals')->>'max_pending')::int))
$$;
