-- Conquête 5.7 : explorateurs et colons, cases prises sur le chemin, routes entre deux cases, plus rapide chez soi,
-- moins de gisements mais plus riches, lacs, cinq merveilles sur les grandes cartes, port de commerce.
-- Idempotent : rejoué à chaque mise à jour.

/* ------------------------------------------------------------------ trajets : plus rapide sur la route et chez soi */
create or replace function casino_cq_travel2(p uuid, p_fq int, p_fr int, p_tq int, p_tr int) returns double precision language sql stable security definer set search_path to 'public' as $$
  with l as (select x.i, coalesce(t.road, false) rd, t.owner is not null and casino_cq_friend(t.owner, p) mine
               from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x left join casino_cq_tiles t on t.q = x.q and t.r = x.r),
       s as (select coalesce((casino_cq_conf()->>'road_speed')::double precision, .25) rv, coalesce((casino_cq_conf()->>'own_speed')::double precision, .6) ov)
  select coalesce(sum(case when a.rd and b.rd then s.rv when a.mine and b.mine then s.ov else 1 end), 0) from l a join l b on b.i = a.i + 1, s $$;

/* ------------------------------------------------------------------ retour des troupes */
create or replace function casino_cq_back(p uuid, p_fq int, p_fr int, p_tq int, p_tr int, u jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := casino_cq_conf(); spd int := 0; k text; tr boolean; walk boolean := true; d double precision; cl text;
begin
  if casino_cq_total(u) = 0 or p is null or p_tq is null then return; end if;
  tr := casino_cq_ncls(u, '{transport}') > 0;
  for k in select jsonb_object_keys(u) loop
    continue when casino_cq_n(u, k) <= 0;
    cl := c->'units'->k->>'cls';
    if cl is null or cl not in ('sol', 'espion', 'explo', 'colon') then walk := false; end if;
    if not (cl = 'sol' and tr) then spd := greatest(spd, coalesce(casino_cq_speed(p, k), 60)); end if;
  end loop;
  d := case when walk then casino_cq_travel2(p, p_fq, p_fr, p_tq, p_tr) else casino_cq_dist(p_fq, p_fr, p_tq, p_tr) end;
  insert into casino_cq_moves(player_id, kind, fq, fr, tq, tr, units, arrive)
    values (p, 'retour', p_fq, p_fr, p_tq, p_tr, u, now() + make_interval(secs => d * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(p, 'logi'))));
end $$;

/* ------------------------------------------------------------------ envoi */
create or replace function casino_cq_send(p_token text, p_fq int, p_fr int, p_tq int, p_tr int, p_units jsonb, p_join bigint default null, p_gen boolean default false) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token); f casino_cq_tiles := casino_cq_mine(pl.id, p_fq, p_fr); t casino_cq_tiles; c jsonb := casino_cq_conf();
        u jsonb := '{}'; k text; n int; dist int; rng int := 999; spd int := 0; nsol int; nhel int; nair int; nmer int; ntr int; nesp int; need int;
        nexp int; ncol int; stp int; me casino_cq_players; lead casino_cq_moves; arr timestamptz; mid bigint; ku text; tk text; spy boolean; own boolean; dd double precision; carrier int; cl text;
begin
  select * into t from casino_cq_tiles where q = p_tq and r = p_tr;
  if t.q is null then raise exception 'Case introuvable'; end if;
  for k in select jsonb_object_keys(coalesce(p_units, '{}')) loop
    if not (c->'units' ? k) then raise exception 'Unité inconnue'; end if;
    n := greatest(0, coalesce((p_units->>k)::int, 0));
    if n > casino_cq_n(f.units, k) then raise exception 'Tu n''as que % % sur cette case', casino_cq_n(f.units, k), lower(c->'units'->k->>'name'); end if;
    if n > 0 then u := u || jsonb_build_object(k, n); end if;
  end loop;
  if casino_cq_total(u) = 0 then raise exception 'Choisis au moins une unité'; end if;
  nsol := casino_cq_ncls(u, '{sol}'); nhel := casino_cq_ncls(u, '{helico}'); nair := casino_cq_ncls(u, '{air}');
  nmer := casino_cq_ncls(u, '{mer}'); ntr := casino_cq_ncls(u, '{transport}'); nesp := casino_cq_ncls(u, '{espion}');
  nexp := casino_cq_ncls(u, '{explo}'); ncol := casino_cq_ncls(u, '{colon}');
  if nexp > 0 and casino_cq_total(u) > nexp then raise exception 'Les explorateurs partent seuls'; end if;
  if ncol > 0 and casino_cq_total(u) > ncol then raise exception 'Les colons partent seuls'; end if;
  -- explorateurs, colons, éclaireurs vers une case de son camp : simple déplacement
  if nexp + ncol + nesp > 0 and casino_cq_friend(t.owner, pl.id) then
    if casino_cq_wet(p_fq, p_fr, p_tq, p_tr) then raise exception 'Il y a de l''eau sur le chemin : ces unités ne traversent pas la mer'; end if;
    if casino_cq_blocked(p_fq, p_fr, p_tq, p_tr) then raise exception 'Une chaîne de sommets bloque le passage : contourne-la'; end if;
  end if;
  -- explorateurs : ils avancent en ligne droite et s'arrêtent devant l'eau, les sommets ou une frontière
  if nexp > 0 and not casino_cq_friend(t.owner, pl.id) then
    select min(x.i) into stp from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x join casino_cq_tiles y on y.q = x.q and y.r = x.r
     where x.i >= 1 and (y.terrain in ('eau', 'sommet') or (y.owner is not null and not casino_cq_friend(y.owner, pl.id)));
    if stp is not null then
      if stp <= 1 then raise exception 'Ton explorateur est bloqué dès la première case (eau, sommets ou frontière) : choisis une autre direction'; end if;
      select x.q, x.r into p_tq, p_tr from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x where x.i = stp - 1;
      select * into t from casino_cq_tiles where q = p_tq and r = p_tr;
    end if;
  end if;
  if ncol > 0 then
    if not (casino_cq_friend(t.owner, pl.id) or (t.owner is null and casino_cq_total(t.units) = 0 and t.building is null and t.terrain not in ('eau', 'sommet'))) then
      raise exception 'Les colons ne se battent pas : envoie-les sur une case libre (sans bandits ni bâtiment) ou sur une de tes cases'; end if;
    if casino_cq_wet(p_fq, p_fr, p_tq, p_tr) then raise exception 'Les colons ne traversent pas l''eau'; end if;
  end if;
  if nesp > 0 and casino_cq_total(u) > nesp then raise exception 'Les éclaireurs partent seuls'; end if;
  spy := nesp > 0 and not casino_cq_friend(t.owner, pl.id);
  if nexp > 0 and t.owner is not null and not casino_cq_friend(t.owner, pl.id) then raise exception 'Un explorateur ne passe pas les frontières'; end if;
  own := t.owner = pl.id;
  dist := casino_cq_dist(p_fq, p_fr, p_tq, p_tr);
  if dist = 0 then raise exception 'Choisis une autre case'; end if;
  if t.terrain = 'eau' then raise exception 'On ne s''arrête pas sur l''eau : choisis une case de terre'; end if;
  if t.terrain = 'sommet' then raise exception 'Ces sommets sont infranchissables : personne ne peut s''y poser'; end if;
  if ntr + nmer > 0 and not (casino_cq_coast(p_fq, p_fr) and casino_cq_coast(p_tq, p_tr)) then
    raise exception 'Les bateaux et les navires partent et arrivent au bord de la mer ou d''une rivière'; end if;
  if ntr > 0 and nsol + nhel + nair + nmer = 0 and not casino_cq_friend(t.owner, pl.id) then
    raise exception 'Les bateaux de transport ne se battent pas : ils portent des troupes (ajoute des navires pour bombarder)'; end if;
  -- à pied : jamais à travers les sommets ; la mer se traverse en bateau de transport
  if nsol + nesp + ncol > 0 and casino_cq_blocked(p_fq, p_fr, p_tq, p_tr) then
    raise exception 'Une chaîne de sommets bloque le passage : contourne-la, prends la mer ou envoie des hélicoptères'; end if;
  if nsol > 0 then
    need := ceil(casino_cq_load(u) / casino_cq_boatcap(pl.id));
    if ntr < need and casino_cq_wet(p_fq, p_fr, p_tq, p_tr) then
      raise exception 'Il y a de l''eau sur le chemin : il faut % bateau% de transport pour ces troupes (% places chacun)',
        need, case when need > 1 then 'x' else '' end, casino_cq_boatcap(pl.id); end if;
  end if;
  -- portée : la plus courte des unités envoyées (+ porte-avions pour les avions) ; illimitée vers ses propres cases
  carrier := coalesce((select max((c->'units'->x->>'carrier')::int) from jsonb_object_keys(f.units) x where casino_cq_n(f.units, x) > 0), 0);
  tk := (select x from jsonb_object_keys(u) x where c->'units'->x->>'cls' = 'transport' limit 1);
  for k in select jsonb_object_keys(u) loop
    cl := c->'units'->k->>'cls';
    ku := case when cl = 'sol' and tk is not null then tk else k end;
    rng := least(rng, (c->'units'->ku->>'range')::int + case when cl in ('air', 'helico') then carrier else 0 end);
    spd := greatest(spd, casino_cq_speed(pl.id, ku));
  end loop;
  if dist > rng and not own then raise exception 'Trop loin : % cases au maximum pour ces unités (pas de limite vers tes propres cases)', rng; end if;
  if not spy and nexp + ncol = 0 and t.owner is not null and t.owner <> pl.id and not casino_cq_friend(t.owner, pl.id) then
    select * into me from casino_cq_players where player_id = t.owner;
    if me.shield_until > now() then raise exception 'Ce joueur est encore protégé (nouveau sur la carte)'; end if;
    if not casino_cq_atwar(pl.id, t.owner) then
      if exists (select 1 from casino_cq_wars w where w.a = least(pl.id, t.owner) and w.b = greatest(pl.id, t.owner)) then
        raise exception 'La guerre contre % commence le %', casino_cq_pseudo(t.owner),
          (select to_char((w.at + make_interval(secs => casino_cq_warhours() * 3600)) at time zone 'Europe/Paris', 'DD/MM à HH24:MI')
             from casino_cq_wars w where w.a = least(pl.id, t.owner) and w.b = greatest(pl.id, t.owner));
      end if;
      raise exception 'Déclare d''abord la guerre à % : les combats commencent % h après', casino_cq_pseudo(t.owner), rtrim(rtrim(round(casino_cq_warhours(), 1)::text, '0'), '.');
    end if;
    update casino_cq_players set shield_until = null where player_id = pl.id and shield_until > now();
  end if;
  if p_gen then
    if nsol + nhel = 0 then raise exception 'Le général accompagne des troupes au sol ou des hélicoptères'; end if;
    if not exists (select 1 from casino_cq_players where player_id = pl.id and gen_q = p_fq and gen_r = p_fr) then raise exception 'Ton général n''est pas sur cette case'; end if;
  end if;
  dist := casino_cq_dist(p_fq, p_fr, p_tq, p_tr);
  dd := case when nsol + nesp + nexp + ncol = casino_cq_total(u) then casino_cq_travel2(pl.id, p_fq, p_fr, p_tq, p_tr) else dist end;
  arr := now() + make_interval(secs => dd * spd / (c->>'speed')::numeric / (1 + .08 * casino_cq_tech(pl.id, 'logi')));
  if p_join is not null then
    select * into lead from casino_cq_moves where id = p_join and not done and kind = 'aller' and grp is null for update;
    if lead.id is null then raise exception 'Cette attaque est déjà terminée'; end if;
    if not casino_cq_friend(lead.player_id, pl.id) then raise exception 'Tu ne peux rejoindre que les attaques de ton alliance'; end if;
    if lead.tq <> p_tq or lead.tr <> p_tr then raise exception 'Envoie tes troupes sur la case attaquée'; end if;
    if casino_cq_friend(t.owner, pl.id) then raise exception 'Cette case est déjà à ton camp'; end if;
    if spy or nexp + ncol > 0 then raise exception 'Ces unités ne rejoignent pas une attaque'; end if;
    if arr > lead.arrive then
      raise exception 'Trop tard : tes troupes arriveraient % s après l''attaque', ceil(extract(epoch from arr - lead.arrive)); end if;
    arr := lead.arrive;
  end if;
  update casino_cq_tiles set units = casino_cq_add(units, (select jsonb_object_agg(key, -(value::int)) from jsonb_each_text(u))) where q = p_fq and r = p_fr;
  insert into casino_cq_moves(player_id, fq, fr, tq, tr, units, arrive, grp, gen) values (pl.id, p_fq, p_fr, p_tq, p_tr, u, arr, p_join, p_gen) returning id into mid;
  if p_gen then update casino_cq_players set gen_q = null, gen_r = null where player_id = pl.id; end if;
  return jsonb_build_object('id', mid, 'arrive', arr, 'to', array[p_tq, p_tr]);
end $$;

/* ------------------------------------------------------------------ arrivées */
create or replace function casino_cq_arrive(m casino_cq_moves) returns void language plpgsql security definer set search_path to 'public' as $$
declare t0 casino_cq_tiles; t1 casino_cq_tiles; o text; g casino_cq_moves; hq record; xp int; dg casino_cq_players; nn int; cls text[];
begin
  select * into t0 from casino_cq_tiles where q = m.tq and r = m.tr;
  cls := (select array_agg(distinct casino_cq_conf()->'units'->k->>'cls') from jsonb_object_keys(m.units) k where casino_cq_n(m.units, k) > 0);
  -- explorateurs : ils découvrent tout à 2 cases de leur chemin, puis rentrent (ils ignorent les bandits)
  if m.kind = 'aller' and m.player_id is not null and cls = array['explo'] and not casino_cq_friend(t0.owner, m.player_id) then
    update casino_cq_moves set done = true where id = m.id and not done;
    if not found then return; end if;
    insert into casino_cq_explored(player_id, q, r, ver)
      select m.player_id, z.q, z.r, nextval('casino_cq_ver') from (select distinct y.q, y.r from casino_cq_line(m.fq, m.fr, m.tq, m.tr) x
        join casino_cq_tiles y on y.q between x.q - 3 and x.q + 3 and y.r between x.r - 3 and x.r + 3 and casino_cq_dist(x.q, x.r, y.q, y.r) <= 3) z
       where not exists (select 1 from casino_cq_explored e where e.player_id = m.player_id and e.q = z.q and e.r = z.r)
      on conflict do nothing;
    get diagnostics nn = row_count;
    perform casino_cq_back(m.player_id, m.tq, m.tr, m.fq, m.fr, m.units);
    insert into casino_cq_events(kind, q, r, players, private, text) values ('explo', m.tq, m.tr, array[m.player_id], true,
      case when nn > 0 then format('Ton explorateur a découvert %s case%s et rentre.', nn, case when nn > 1 then 's' else '' end)
           else 'Ton explorateur n''a rien trouvé de nouveau et rentre.' end);
    return;
  end if;
  -- colons : la case d'arrivée et les cases libres à 2 cases autour deviennent à toi (les colons s'installent)
  if m.kind = 'aller' and m.player_id is not null and cls = array['colon'] and not casino_cq_friend(t0.owner, m.player_id) then
    update casino_cq_moves set done = true where id = m.id and not done;
    if not found then return; end if;
    if not (t0.owner is null and casino_cq_total(t0.units) = 0 and t0.building is null) then
      perform casino_cq_back(m.player_id, m.tq, m.tr, m.fq, m.fr, m.units);
      insert into casino_cq_events(kind, q, r, players, private, text) values ('colon', m.tq, m.tr, array[m.player_id], true,
        'La case n''est plus libre : tes colons rentrent.');
      return;
    end if;
    update casino_cq_tiles y set owner = m.player_id
     where y.q between m.tq - 2 and m.tq + 2 and y.r between m.tr - 2 and m.tr + 2 and casino_cq_dist(y.q, y.r, m.tq, m.tr) <= 2
       and y.owner is null and y.terrain not in ('eau', 'sommet') and y.building is null and casino_cq_total(y.units) = 0;
    get diagnostics nn = row_count;
    -- un trésor sur les cases fondées est ramassé
    for hq in select q, r, treasure, terrain from casino_cq_tiles y where y.owner = m.player_id and y.treasure is not null
               and y.q between m.tq - 2 and m.tq + 2 and y.r between m.tr - 2 and m.tr + 2 and casino_cq_dist(y.q, y.r, m.tq, m.tr) <= 2 loop
      perform casino_cq_give(m.player_id, hq.treasure, true);
      update casino_cq_tiles set treasure = null, expires_at = null where q = hq.q and r = hq.r;
    end loop;
    insert into casino_cq_events(kind, q, r, players, text) values ('colon', m.tq, m.tr, array[m.player_id],
      format('%s fonde une colonie : %s case%s.', casino_cq_pseudo(m.player_id), nn, case when nn > 1 then 's' else '' end));
    return;
  end if;
  o := casino_cq_resolve(m);
  if o is null or m.player_id is null then return; end if;
  select * into t1 from casino_cq_tiles where q = m.tq and r = m.tr;
  -- les troupes au sol prennent au passage les cases vides et libres de leur chemin (pas à travers l'eau)
  if m.kind = 'aller' and o in ('claim', 'capture') and t1.owner = m.player_id and 'sol' = any(cls)
     and casino_cq_ncls(m.units, '{transport}') = 0 and not casino_cq_wet(m.fq, m.fr, m.tq, m.tr) then
    update casino_cq_tiles y set owner = m.player_id from casino_cq_line(m.fq, m.fr, m.tq, m.tr) x
     where y.q = x.q and y.r = x.r and x.i between 1 and casino_cq_dist(m.fq, m.fr, m.tq, m.tr) - 1
       and y.owner is null and y.terrain not in ('eau', 'sommet') and y.building is null and casino_cq_total(y.units) = 0 and y.treasure is null;
  end if;
  -- trésor : ramassé par celui qui arrive sur une case de son camp
  if t1.treasure is not null and m.kind = 'aller' and o in ('merge', 'claim', 'capture', 'renfort') then
    perform casino_cq_give(m.player_id, t1.treasure, true);
    update casino_cq_tiles set treasure = null, expires_at = null where q = t1.q and r = t1.r;
    insert into casino_cq_events(kind, q, r, players, text) values ('tresor', t1.q, t1.r, array[m.player_id],
      format('%s a trouvé %s : %s.', casino_cq_pseudo(m.player_id), case when t1.terrain = 'sable' then 'une épave' else 'un trésor' end, casino_cq_res_txt(t1.treasure)));
    perform casino_cq_progress(m.player_id, 'tresor');
  end if;
  -- camp de pillards pris : son butin, puis il disparaît
  if o = 'capture' and t0.building = 'camp' then
    perform casino_cq_give(m.player_id, t0.loot, true);
    update casino_cq_tiles set building = null, level = 0, loot = null where q = t1.q and r = t1.r;
    insert into casino_cq_events(kind, q, r, players, text) values ('camp', t1.q, t1.r, array[m.player_id],
      format('%s a détruit un camp de pillards et récupère son butin : %s.', casino_cq_pseudo(m.player_id), casino_cq_res_txt(t0.loot)));
    perform casino_cq_progress(m.player_id, 'camp');
  end if;
  if o = 'renfort' then perform casino_cq_progress(m.player_id, 'renfort'); end if;
  -- général du défenseur : chassé de la case prise, ou récompensé s'il a tenu
  if t0.owner is not null and o in ('capture', 'defeat') then
    select * into dg from casino_cq_players where player_id = t0.owner and gen_q = t0.q and gen_r = t0.r;
    if dg.player_id is not null then
      if o = 'capture' then update casino_cq_players set gen_q = hq_q, gen_r = hq_r where player_id = dg.player_id;
      else update casino_cq_players set gen_xp = gen_xp + 20 where player_id = dg.player_id; end if;
    end if;
  end if;
  -- généraux de l'attaque : expérience, puis ils restent sur la case prise ou rentrent
  for g in select * from casino_cq_moves where (id = m.id or (grp = m.id and done)) and gen loop
    xp := case o when 'capture' then 30 when 'pillage' then 30 when 'raid' then 10 when 'defeat' then 8 else 0 end;
    if (o in ('capture', 'merge', 'claim') and g.id = m.id) then
      update casino_cq_players set gen_q = t1.q, gen_r = t1.r, gen_xp = gen_xp + xp where player_id = g.player_id and t1.owner = g.player_id;
      if found then continue; end if;
    end if;
    select q, r into hq from casino_cq_tiles where q = g.fq and r = g.fr and owner = g.player_id;
    if hq.q is null then select hq_q q, hq_r r into hq from casino_cq_players where player_id = g.player_id; end if;
    update casino_cq_players set gen_q = hq.q, gen_r = hq.r, gen_xp = gen_xp + xp where player_id = g.player_id;
  end loop;
end $$;

/* ------------------------------------------------------------------ routes : une case, ou toute une ligne entre deux de tes cases (prix dégressif) */
create or replace function casino_cq_road_price(n int) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_object_agg(e.key, ceil(e.value::numeric * power(greatest(n, 0), .85))), '{}')
    from jsonb_each_text(coalesce(casino_cq_conf()->'road_cost', '{"or": 20}')) e $$;

create or replace function casino_cq_road_line(p_token text, p_fq int, p_fr int, p_tq int, p_tr int, p_go boolean default true) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_cq_need(p_token, coalesce(p_go, true)); n int; bad text; price jsonb;
begin
  if p_fq is null or p_fr is null or p_tq is null or p_tr is null then raise exception 'Case introuvable'; end if;
  if casino_cq_dist(p_fq, p_fr, p_tq, p_tr) > 30 then raise exception 'Trop long : 30 cases au maximum d''un coup'; end if;
  select case when y.q is null then 'Une case du trajet n''existe pas'
              when y.owner is distinct from pl.id then 'La route ne passe que sur tes cases'
              when y.terrain in ('eau', 'sommet') then 'Pas de route sur l''eau ni sur les sommets' end
    into bad from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x left join casino_cq_tiles y on y.q = x.q and y.r = x.r
   where y.q is null or y.owner is distinct from pl.id or y.terrain in ('eau', 'sommet') order by x.i limit 1;
  select count(*) into n from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x join casino_cq_tiles y on y.q = x.q and y.r = x.r where not y.road;
  price := casino_cq_road_price(n);
  if not coalesce(p_go, true) then return jsonb_build_object('n', n, 'cost', price, 'error', bad); end if;
  if bad is not null then raise exception '%', bad; end if;
  if n = 0 then raise exception 'Il y a déjà une route tout du long'; end if;
  perform casino_cq_pay(pl.id, price);
  update casino_cq_tiles y set road = true from casino_cq_line(p_fq, p_fr, p_tq, p_tr) x where y.q = x.q and y.r = x.r and not y.road;
  return jsonb_build_object('n', n, 'cost', price);
end $$;

/* ------------------------------------------------------------------ le monde avance (plusieurs merveilles) */
create or replace function casino_cq_tick() returns void language plpgsql security definer set search_path to 'public' as $$
declare m casino_cq_moves; tr casino_cq_train; w casino_cq_world; x record; secs numeric; ho uuid; al bigint; c jsonb;
begin
  if not pg_try_advisory_xact_lock(424242) then return; end if;
  select * into w from casino_cq_world where id = 1;
  if w.id is null or w.finished then return; end if;
  for tr in select * from casino_cq_train where not done and ready_at <= now() order by ready_at, id loop
    update casino_cq_train set done = true where id = tr.id;
    update casino_cq_tiles set units = casino_cq_add(units, jsonb_build_object(tr.unit, tr.n)) where q = tr.q and r = tr.r and owner = tr.player_id;
  end loop;
  -- chantiers terminés
  for x in update casino_cq_tiles set level = build_to, build_until = null, build_to = null
            where build_until is not null and build_until <= now() returning owner, building, level, q, r loop
    insert into casino_cq_events(kind, q, r, players, private, text) values ('chantier', x.q, x.r, array[x.owner], true,
      format('Chantier terminé : %s niveau %s.', (casino_cq_conf()->'buildings'->x.building->>'name'), x.level));
  end loop;
  -- recherches terminées
  for x in select player_id, research_tech from casino_cq_players where research_until is not null and research_until <= now() loop
    insert into casino_cq_research(player_id, tech, level) values (x.player_id, x.research_tech, 1)
      on conflict (player_id, tech) do update set level = casino_cq_research.level + 1;
    update casino_cq_players set research_tech = null, research_until = null where player_id = x.player_id;
    insert into casino_cq_events(kind, players, private, text) values ('recherche', array[x.player_id], true,
      format('Recherche terminée : %s niveau %s.', casino_cq_conf()->'techs'->x.research_tech->>'name', casino_cq_tech(x.player_id, x.research_tech)));
  end loop;
  for m in select * from casino_cq_moves where not done and arrive <= now() order by arrive, id loop
    perform casino_cq_arrive(m);
  end loop;
  -- merveille : points pour celui qui la tient
  if w.wonder_at is null then update casino_cq_world set wonder_at = now() where id = 1;
  else
    secs := extract(epoch from now() - w.wonder_at);
    if secs >= 30 then
      c := casino_cq_conf();
      for x in select owner, greatest(1, level) lv from casino_cq_tiles where building = 'merveille' and owner is not null loop
        ho := x.owner;
        update casino_cq_players set wonder_pts = wonder_pts + secs / 3600 * coalesce((c->'wonder'->>'pts_h')::numeric, 12) * x.lv where player_id = ho returning alliance_id into al;
        insert into casino_cq_wonder(holder, alliance_id, player_id, secs)
          values (coalesce('a' || al, 'p' || ho), al, case when al is null then ho end, secs * x.lv)
          on conflict (holder) do update set secs = casino_cq_wonder.secs + excluded.secs;
      end loop;
      update casino_cq_world set wonder_at = now() where id = 1;
    end if;
  end if;
  if w.spawn_at is null or w.spawn_at < now() - interval '1 hour' then perform casino_cq_spawn(); end if;
  if exists (select 1 from casino_cq_world where ends_at <= now()) then perform casino_cq_finish(); end if;
end $$;

/* ------------------------------------------------------------------ merveilles : au centre (vaut double), et aux 4 points cardinaux sur les grandes cartes */
create or replace function casino_cq_place_wonders(p_radius int) returns void language plpgsql security definer set search_path to 'public' as $$
declare t casino_cq_tiles; pt record; far int := round(p_radius * .55); big boolean := p_radius >= 60;
begin
  if exists (select 1 from casino_cq_tiles where building = 'merveille') then return; end if;
  for pt in select * from (values (0, 0, 2), (0, -far, 1), (0, far, 1), (far, 0, 1), (-far, 0, 1)) v(x, y, lv) where big or (x = 0 and y = 0) loop
    -- (x, y) en coordonnées « carte » : q = x - y/2, r = y
    select * into t from casino_cq_tiles where terrain in ('plaine', 'foret', 'sable') and owner is null and building is null
       and not exists (select 1 from casino_cq_tiles z where z.building = 'merveille' and casino_cq_dist(z.q, z.r, casino_cq_tiles.q, casino_cq_tiles.r) < 10)
     order by casino_cq_dist(q, r, pt.x - pt.y / 2, pt.y), random() limit 1;
    continue when t.q is null;
    update casino_cq_tiles set building = 'merveille', level = case when big then pt.lv else 1 end, deposit = null, treasure = null,
           units = casino_cq_add('{}', coalesce(casino_cq_conf()->'wonder'->'guard', '{"s": 160, "c": 25}'))
     where q = t.q and r = t.r;
  end loop;
  update casino_cq_world set wonder_at = now() where id = 1;
end $$;

/* ------------------------------------------------------------------ génération : moins de gisements, lacs, merveilles */
/* ------------------------------------------------------------------ haute mer : eau à plus de 3 cases de toute terre */
create or replace function casino_cq_mark_deep() returns void language sql security definer set search_path to 'public' as $$
  update casino_cq_tiles t set deep = t.terrain = 'eau' and not exists (
    select 1 from casino_cq_tiles y where y.q between t.q - 3 and t.q + 3 and y.r between t.r - 3 and t.r + 3
      and y.terrain <> 'eau' and casino_cq_dist(y.q, y.r, t.q, t.r) <= 3)
   where t.deep is distinct from (t.terrain = 'eau' and not exists (
    select 1 from casino_cq_tiles y where y.q between t.q - 3 and t.q + 3 and y.r between t.r - 3 and t.r + 3
      and y.terrain <> 'eau' and casino_cq_dist(y.q, y.r, t.q, t.r) <= 3)) $$;
revoke all on function casino_cq_mark_deep() from public, anon, authenticated;

create or replace function casino_cq_generate(p_radius int, p_seed int, p_ends_at timestamptz default null) returns void language plpgsql security definer set search_path to 'public' as $$
declare q int; r int; src record; cq int; cr int; nq int; nr int; nh real; k2 int; n_riv int; pq int[]; pr int[]; ok boolean; x double precision; y double precision;
        h double precision; d double precision; t text; dep text; u jsonb; k double precision; rn double precision;
begin
  delete from casino_cq_moves; delete from casino_cq_train; delete from casino_cq_events; delete from casino_cq_invites;
  delete from casino_cq_offers; delete from casino_cq_intel; delete from casino_cq_wonder; delete from casino_cq_research; delete from casino_cq_daily;
  delete from casino_cq_chat; delete from casino_cq_wars; delete from casino_cq_cedes;
  delete from casino_cq_players; delete from casino_cq_alliances; delete from casino_cq_tiles;
  insert into casino_cq_world(id, seed, radius, ends_at) values (1, p_seed, p_radius, p_ends_at)
    on conflict (id) do update set seed = excluded.seed, radius = excluded.radius, season = casino_cq_world.season + 1, started_at = now(),
                                   ends_at = excluded.ends_at, finished = false, wonder_at = now(), spawn_at = null;
  for q in -p_radius..p_radius loop
    for r in greatest(-p_radius, -q - p_radius)..least(p_radius, -q + p_radius) loop
      x := q + r / 2.0; y := r * 0.866;
      h := casino_cq_noise(x / 5.5, y / 5.5, p_seed) * .55 + casino_cq_noise(x / 2.6, y / 2.6, p_seed + 7) * .3 + casino_cq_noise(x / 1.2, y / 1.2, p_seed + 13) * .15;
      -- grandes cartes : des continents en plus du relief local
      if p_radius > 40 then h := h * .7 + casino_cq_noise(x / 22, y / 22, p_seed + 3) * .3 + .02; end if;
      d := casino_cq_dist(0, 0, q, r)::double precision / p_radius;
      h := h + .28 - d * d * .75;
      -- lacs : un grand près du centre (grandes cartes), et de petits lacs semés au hasard
      if p_radius > 40 and d < .1 and casino_cq_noise(x / 4, y / 4, p_seed + 211) > .52 then h := .26; end if;
      if d > .12 and casino_cq_noise(x / 3.2, y / 3.2, p_seed + 223) > .83 and h > .34 and h < .75 then h := .27; end if;
      t := case when h < .30 then 'eau' when h < .34 then 'sable' when h < .58 then 'plaine' when h < .79 then 'foret' else 'montagne' end;
      -- chaînes de sommets infranchissables : les lignes de crête d'un bruit lent (avec des cols)
      rn := 1 - abs(casino_cq_noise(x / 7.5, y / 7.5, p_seed + 71) * 2 - 1);
      if t in ('plaine', 'foret', 'montagne') and rn > .945 and d > .07 and casino_cq_hash(q, r, p_seed + 73) > .12 then t := 'sommet'; h := greatest(h, .9); end if;
      k := casino_cq_hash(q, r, p_seed + 99); dep := null; u := '{}';
      if t not in ('eau', 'sommet') and k < .04 then
        dep := case when t = 'montagne' or (t = 'foret' and k < .018) then 'fer' when t = 'sable' or k < .015 then 'petrole' else 'or' end;
        u := jsonb_build_object('s', 4 + floor(casino_cq_hash(q, r, p_seed + 5) * 9)::int);
      end if;
      insert into casino_cq_tiles(q, r, terrain, h, deposit, units) values (q, r, t, greatest(h, .24), dep, u);
    end loop;
  end loop;
  -- rivières : elles partent des hauteurs et descendent vers la mer (ou rejoignent une autre rivière), case par case
  n_riv := greatest(3, p_radius / 3);
  for src in select tt.q sq, tt.r sr from casino_cq_tiles tt where tt.terrain in ('montagne', 'foret') and tt.h > .62 and tt.building is null
             order by casino_cq_hash(tt.q, tt.r, p_seed + 41) limit n_riv * 4 loop
    exit when n_riv <= 0;
    continue when exists (select 1 from casino_cq_tiles y where y.river and y.q between src.sq - 5 and src.sq + 5 and y.r between src.sr - 5 and src.sr + 5
                                                     and casino_cq_dist(y.q, y.r, src.sq, src.sr) <= 5);
    cq := src.sq; cr := src.sr; k2 := 0; pq := array[cq]; pr := array[cr]; ok := false;
    loop
      nq := null;
      select tt.q, tt.r, tt.h, tt.terrain = 'eau' or tt.river into nq, nr, nh, ok from casino_cq_tiles tt
        where tt.q between cq - 1 and cq + 1 and tt.r between cr - 1 and cr + 1 and casino_cq_dist(tt.q, tt.r, cq, cr) = 1 and tt.terrain <> 'sommet'
          and not exists (select 1 from unnest(pq, pr) v(a, b) where v.a = tt.q and v.b = tt.r)
        order by (tt.terrain = 'eau') desc, tt.river desc, tt.h + casino_cq_hash(tt.q, tt.r, p_seed + k2) * .06 limit 1;
      exit when nq is null or ok or k2 > p_radius * 2;
      cq := nq; cr := nr; k2 := k2 + 1; pq := pq || cq; pr := pr || cr;
    end loop;
    if ok and k2 >= 3 then
      update casino_cq_tiles tt set river = true from unnest(pq, pr) v(a, b) where tt.q = v.a and tt.r = v.b;
      n_riv := n_riv - 1;
    end if;
  end loop;
  perform casino_cq_mark_deep();
  perform casino_cq_place_wonders(p_radius);
end $$;

/* ------------------------------------------------------------------ droits */
revoke all on function casino_cq_travel2(uuid, int, int, int, int), casino_cq_road_price(int), casino_cq_place_wonders(int) from public, anon, authenticated;
revoke all on function casino_cq_road_line(text, int, int, int, int, boolean) from public;
grant execute on function casino_cq_road_line(text, int, int, int, int, boolean) to anon, authenticated;

-- carte en cours : marque la haute mer une fois (les saisons suivantes le font à la génération)
do $$ begin
  if exists (select 1 from casino_cq_tiles) and not exists (select 1 from casino_cq_tiles where deep) then perform casino_cq_mark_deep(); end if;
end $$;
