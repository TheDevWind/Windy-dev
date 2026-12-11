-- ---------------------------------------------------------------- 7. Roue du jour (remplace le bonus quotidien fixe)
-- segments : [{label, kind: jetons|booster|rien|cosmetique, amount, case_id, weight, color}]
create or replace function casino_wheel_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'enabled', coalesce((casino_opt('wheel')->>'enabled')::boolean, true),
    'segments', coalesce(nullif(casino_opt('wheel')->'segments', '[]'::jsonb), '[
      {"label":"50","kind":"jetons","amount":50,"weight":25,"color":"#2a2a2f"},
      {"label":"200","kind":"jetons","amount":200,"weight":12,"color":"#d6b67a"},
      {"label":"75","kind":"jetons","amount":75,"weight":17,"color":"#2a2a2f"},
      {"label":"Booster","kind":"booster","amount":0,"weight":6,"color":"#4f8ff7"},
      {"label":"100","kind":"jetons","amount":100,"weight":20,"color":"#3a3a40"},
      {"label":"Rien","kind":"rien","amount":0,"weight":13,"color":"#151517"},
      {"label":"500","kind":"jetons","amount":500,"weight":4,"color":"#f0506e"},
      {"label":"Objet rare","kind":"cosmetique","amount":0,"weight":2,"color":"#a46cf5"},
      {"label":"1000","kind":"jetons","amount":1000,"weight":1,"color":"#e5c07b"}]'::jsonb))
$$;

-- tirage d'une carte d'un booster (mêmes règles que casino_open_case, sans payer)
create or replace function casino_case_draw(p_case uuid) returns uuid language plpgsql volatile security definer set search_path to 'public' as $$
declare cs casino_cases; tot numeric; roll numeric; acc numeric := 0; k text; w numeric; r text; cid uuid;
begin
  select * into cs from casino_cases where id = p_case;
  select coalesce(sum((cs.weights->>x.rarity)::numeric), 0) into tot
    from (select distinct rarity from casino_pool(cs.id)) x where coalesce((cs.weights->>x.rarity)::numeric, 0) > 0;
  if tot = 0 then return null; end if;
  roll := random() * tot;
  for k, w in select x.rarity, (cs.weights->>x.rarity)::numeric from (select distinct rarity from casino_pool(cs.id)) x
     where coalesce((cs.weights->>x.rarity)::numeric, 0) > 0 order by 1 loop
    acc := acc + w; r := k; exit when roll < acc;
  end loop;
  select id into cid from casino_pool(cs.id) where rarity = r order by random() limit 1;
  return cid;
end $$;

create or replace function casino_wheel_spin(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); conf jsonb := casino_wheel_conf(); segs jsonb := conf->'segments';
        tot numeric; roll numeric; acc numeric := 0; i int; s jsonb; idx int; cs casino_cases; cid uuid; isnew boolean;
        cos jsonb; won int := 0; res jsonb;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  if not (conf->>'enabled')::boolean then raise exception 'La roue est désactivée : prends le bonus du jour'; end if;
  if pl.last_daily = casino_today() then raise exception 'Tu as déjà tourné la roue aujourd''hui. Reviens demain !'; end if;
  select sum(greatest(coalesce((x->>'weight')::numeric, 0), 0)) into tot from jsonb_array_elements(segs) x;
  if coalesce(tot, 0) <= 0 then raise exception 'La roue n''est pas réglée'; end if;
  roll := random() * tot;
  for i in 0 .. jsonb_array_length(segs) - 1 loop
    s := segs->i; acc := acc + greatest(coalesce((s->>'weight')::numeric, 0), 0); idx := i;
    exit when roll < acc and coalesce((s->>'weight')::numeric, 0) > 0;
  end loop;
  s := segs->idx;
  update casino_players set last_daily = casino_today() where id = pl.id;
  res := jsonb_build_object('index', idx, 'label', s->>'label', 'kind', s->>'kind');
  case s->>'kind'
    when 'jetons' then
      won := greatest(0, least(coalesce((s->>'amount')::int, 0), 1000000));
      if won > 0 then perform casino_add(pl.id, won, 'quotidien', 'Roue du jour : ' || won || ' jetons'); end if;
    when 'booster' then
      select * into cs from casino_cases c where c.active and casino_case_live(c)
        and (coalesce(s->>'case_id', '') = '' or c.id::text = s->>'case_id')
        order by c.price, c.position limit 1;
      cid := case when cs.id is not null then casino_case_draw(cs.id) end;
      if cid is null then
        won := 100; perform casino_add(pl.id, won, 'quotidien', 'Roue du jour : booster indisponible, 100 jetons');
        res := res || jsonb_build_object('fallback', true);
      else
        isnew := not exists (select 1 from casino_inventory where player_id = pl.id and card_id = cid);
        insert into casino_inventory(player_id, card_id, source) values (pl.id, cid, 'Roue du jour');
        perform casino_add(pl.id, 0, 'quotidien', 'Roue du jour : booster ' || cs.name || ' offert');
        res := res || jsonb_build_object('case_id', cs.id, 'card_id', cid, 'new', isnew);
      end if;
    when 'cosmetique' then
      select casino_cos_json(c) into cos from casino_cosmetics c where casino_cos_live(c)
        and not exists (select 1 from casino_player_cosmetics o where o.player_id = pl.id and o.cosmetic_id = c.id) order by random() limit 1;
      if cos is null then
        won := 300; perform casino_add(pl.id, won, 'quotidien', 'Roue du jour : tu as déjà tous les objets, 300 jetons');
        res := res || jsonb_build_object('fallback', true);
      else
        insert into casino_player_cosmetics(player_id, cosmetic_id, source) values (pl.id, (cos->>'id')::uuid, 'Roue du jour') on conflict do nothing;
        res := res || jsonb_build_object('cosmetic', cos);
      end if;
    else null;  -- rien
  end case;
  return res || jsonb_build_object('won', won, 'coins', (select coins from casino_players where id = pl.id));
end $$;

-- l'ancien bonus fixe n'est plus disponible quand la roue est active (sinon on pourrait contourner la roue)
create or replace function casino_daily(p_token text) returns integer language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players; st casino_settings; n int;
begin
  pl := casino_player(p_token);
  if (casino_wheel_conf()->>'enabled')::boolean then raise exception 'Le bonus du jour est maintenant une roue : recharge la page'; end if;
  if pl.last_daily = casino_today() then raise exception 'Déjà récupéré aujourd''hui, reviens demain !'; end if;
  select * into st from casino_settings;
  update casino_players set last_daily = casino_today() where id = pl.id;
  n := casino_add(pl.id, st.daily_amount, 'quotidien', 'Bonus quotidien');
  perform casino_cos_roll(pl.id, 'daily', null, 'Bonus du jour');
  return n;
end $$;

revoke all on function casino_wheel_conf(), casino_case_draw(uuid) from public, anon, authenticated;
revoke all on function casino_wheel_spin(text) from public;
grant execute on function casino_wheel_spin(text) to anon, authenticated;
