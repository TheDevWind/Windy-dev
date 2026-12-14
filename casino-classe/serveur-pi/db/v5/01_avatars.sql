-- ---------------------------------------------------------------- v5 / 1. Avatars
-- L'avatar est un buste dessiné par le site à partir de pièces : {body, skin, face, eyes, ec, brows, mouth, cheeks, hair, hc, mask, acc, top, tc, bg, extra} (style anime).
-- Les nombres sont des choix gratuits. Les textes sont des pièces spéciales : un cosmétique de type « avatar » dont le style vaut
-- « emplacement:clé » (ex. « skin:metal »). Ils tombent des boosters comme les cadres et les badges (pack_rate, case_ids, daily_rate).
alter table casino_players add column if not exists avatar jsonb;

alter table casino_cosmetics drop constraint if exists casino_cosmetics_kind_check;
alter table casino_cosmetics add constraint casino_cosmetics_kind_check check (kind in ('badge', 'cadre', 'avatar'));

-- emplacements qui acceptent une pièce spéciale
create or replace function casino_av_slot_ok(s text) returns boolean language sql immutable as $$
  select s ~ '^(skin|eyes|hair|hc|mask|top|acc|extra|bg):[a-z0-9]{1,20}$' $$;

-- pièces livrées avec la mise à jour (l'admin règle ensuite leurs chances, leurs boosters et leur nom)
insert into casino_cosmetics(kind, name, rarity, style, color, pack_rate, daily_rate)
select 'avatar', n, r, s, '#d6b67a', rate, 0 from (values
  ('skin:metal', 'Peau de métal', 'epique', .7), ('skin:holo', 'Peau holographique', 'prismatique', .08), ('skin:ombre', 'Ombre vivante', 'mythique', .15),
  ('skin:robot', 'Tête de robot', 'secrete', .04), ('eyes:lueur', 'Yeux lumineux', 'rare', 1.5), ('eyes:etoiles', 'Yeux étoilés', 'epique', .7),
  ('eyes:laser', 'Yeux laser', 'legendaire', .3), ('hair:feu', 'Cheveux de feu', 'legendaire', .3), ('hc:arc', 'Cheveux arc-en-ciel', 'mythique', .15),
  ('hc:or', 'Cheveux dorés', 'rare', 1.5), ('top:ciel', 'Sweat BTS CIEL', 'rare', 1.5), ('top:croupier', 'Tenue de croupier', 'epique', .7),
  ('top:or', 'Veste en or', 'legendaire', .3), ('top:armure', 'Armure', 'mythique', .15), ('acc:vr', 'Casque de réalité virtuelle', 'epique', .7),
  ('acc:couronne', 'Couronne', 'legendaire', .3), ('extra:cornes', 'Cornes', 'epique', .7), ('extra:aureole', 'Auréole', 'legendaire', .3),
  ('extra:aura', 'Aura', 'secrete', .04), ('bg:etoiles', 'Ciel étoilé', 'rare', 1.5), ('bg:jetons', 'Pluie de jetons', 'epique', .7), ('bg:circuit', 'Circuit', 'mythique', .15),
  ('skin:bleu', 'Peau bleue', 'rare', 1.5), ('skin:vert', 'Peau verte', 'rare', 1.5), ('eyes:vide', 'Regard vide', 'mythique', .15),
  ('eyes:hetero', 'Yeux vairons', 'epique', .7), ('hc:galaxie', 'Cheveux galaxie', 'prismatique', .08), ('mask:dragon', 'Masque de dragon', 'legendaire', .3),
  ('mask:crane', 'Masque de crâne', 'epique', .7), ('mask:cyber', 'Masque cyber', 'mythique', .15), ('extra:ailes', 'Ailes', 'mythique', .15),
  ('bg:sakura', 'Pétales de cerisier', 'legendaire', .3)
) v(s, n, r, rate)
where not exists (select 1 from casino_cosmetics c where c.kind = 'avatar' and c.style = v.s);

-- l'éditeur admin accepte maintenant les pièces d'avatar
create or replace function casino_admin_save_cosmetic(p text, d jsonb) returns uuid
 language plpgsql security definer set search_path to 'public' as $$
declare cid uuid := nullif(d->>'id','')::uuid; a timestamptz := nullif(d->>'starts_at','')::timestamptz; b timestamptz := nullif(d->>'ends_at','')::timestamptz;
        pr numeric := greatest(0, least(100, coalesce(nullif(d->>'pack_rate','')::numeric, 0)));
        dr numeric := greatest(0, least(100, coalesce(nullif(d->>'daily_rate','')::numeric, 0)));
        cids uuid[] := coalesce((select array_agg(x::uuid) from jsonb_array_elements_text(coalesce(d->'case_ids','[]')) x), '{}');
begin
  perform casino_need_admin(p);
  if length(trim(coalesce(d->>'name',''))) < 1 then raise exception 'Donne un nom à l''objet'; end if;
  if coalesce(d->>'kind','') not in ('badge','cadre','avatar') then raise exception 'Choisis badge, cadre ou pièce d''avatar'; end if;
  if d->>'kind' = 'avatar' and not casino_av_slot_ok(coalesce(d->>'style', '')) then raise exception 'Pièce d''avatar inconnue'; end if;
  if a is not null and b is not null and b <= a then raise exception 'La fin de l''événement doit être après son début'; end if;
  if cid is null then
    insert into casino_cosmetics(kind, name, description, rarity, style, color, pack_rate, case_ids, daily_rate, starts_at, ends_at, active)
    values (d->>'kind', left(trim(d->>'name'),40), left(nullif(trim(coalesce(d->>'description','')),''),140), coalesce(nullif(d->>'rarity',''),'legendaire'),
      coalesce(nullif(d->>'style',''),'or'), coalesce(nullif(d->>'color',''),'#d6b67a'), pr, cids, dr, a, b, coalesce((d->>'active')::boolean, true))
    returning id into cid;
  else
    update casino_cosmetics set kind = d->>'kind', name = left(trim(d->>'name'),40), description = left(nullif(trim(coalesce(d->>'description','')),''),140),
      rarity = coalesce(nullif(d->>'rarity',''),'legendaire'), style = coalesce(nullif(d->>'style',''),'or'), color = coalesce(nullif(d->>'color',''),'#d6b67a'),
      pack_rate = pr, case_ids = cids, daily_rate = dr, starts_at = a, ends_at = b, active = coalesce((d->>'active')::boolean, true)
    where id = cid;
  end if;
  return cid;
end $$;

-- enregistre l'avatar du joueur ; refuse une pièce spéciale qu'il ne possède pas
create or replace function casino_avatar_save(p_token text, p_avatar jsonb) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); k text; v jsonb; out jsonb := '{}';
begin
  if p_avatar is null or jsonb_typeof(p_avatar) <> 'object' then raise exception 'Avatar invalide'; end if;
  for k, v in select * from jsonb_each(p_avatar) loop
    continue when k not in ('body','skin','face','eyes','ec','brows','mouth','cheeks','hair','hc','mask','acc','top','tc','bg','extra');
    if jsonb_typeof(v) = 'number' then
      out := out || jsonb_build_object(k, greatest(0, least(40, floor((v #>> '{}')::numeric)::int)));
    elsif jsonb_typeof(v) = 'string' then
      if not casino_av_slot_ok(k || ':' || (v #>> '{}')) or not exists (select 1 from casino_player_cosmetics o join casino_cosmetics c on c.id = o.cosmetic_id
          where o.player_id = pl.id and c.kind = 'avatar' and c.style = k || ':' || (v #>> '{}')) then
        raise exception 'Tu ne possèdes pas cette pièce d''avatar';
      end if;
      out := out || jsonb_build_object(k, v);
    end if;
  end loop;
  update casino_players set avatar = out where id = pl.id;
  return out;
end $$;

-- avatars (et cadres) de plusieurs joueurs, pour les afficher partout : {pseudo: {a, frame}}
create or replace function casino_avatars(p_token text, p_pseudos text[]) returns jsonb
 language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from casino_sessions where token = p_token) then raise exception 'Session expirée'; end if;
  return coalesce((select jsonb_object_agg(p.pseudo, jsonb_build_object('a', p.avatar,
      'frame', (select casino_cos_json(c) from casino_cosmetics c where c.id = p.frame_id)))
    from casino_players p where p.pseudo = any(p_pseudos[1:200])), '{}');
end $$;

-- booster « Garde-robe » : une pièce d'avatar que le joueur n'a pas encore, tirée selon sa rareté
create or replace function casino_wardrobe_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('enabled', true, 'price', 400) || coalesce(casino_opt('wardrobe'), '{}') $$;

create or replace function casino_wardrobe_open(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); conf jsonb := casino_wardrobe_conf(); price int := (conf->>'price')::int; c casino_cosmetics; coins int;
begin
  if not (conf->>'enabled')::boolean then raise exception 'La garde-robe est fermée pour le moment'; end if;
  if pl.coins < price then raise exception 'Pas assez de jetons'; end if;
  select x.* into c from casino_cosmetics x where x.kind = 'avatar' and casino_cos_live(x)
     and not exists (select 1 from casino_player_cosmetics o where o.player_id = pl.id and o.cosmetic_id = x.id)
   order by -ln(1 - random()) / (case x.rarity when 'commune' then 80 when 'rare' then 50 when 'epique' then 25 when 'legendaire' then 12
                                 when 'mythique' then 6 when 'prismatique' then 4 else 3 end) limit 1;
  if c.id is null then raise exception 'Tu as déjà toutes les pièces d''avatar !'; end if;
  coins := casino_add(pl.id, -price, 'caisse', 'Garde-robe : ' || c.name);
  insert into casino_player_cosmetics(player_id, cosmetic_id, source, seen) values (pl.id, c.id, 'Garde-robe', false) on conflict do nothing;
  return casino_cos_json(c) || jsonb_build_object('coins', coins);
end $$;

revoke all on function casino_av_slot_ok(text), casino_wardrobe_conf() from public, anon, authenticated;
revoke all on function casino_admin_save_cosmetic(text, jsonb), casino_avatar_save(text, jsonb), casino_avatars(text, text[]), casino_wardrobe_open(text) from public;
grant execute on function casino_admin_save_cosmetic(text, jsonb), casino_avatar_save(text, jsonb), casino_avatars(text, text[]), casino_wardrobe_open(text) to anon, authenticated;
