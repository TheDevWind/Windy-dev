-- ---------------------------------------------------------------- v5.3 / pièces d'avatar créées par l'admin, outil « Offrir »
-- Rejouable. Une pièce personnalisée est un cosmétique « avatar » dont le style vaut « emplacement:c<code> »
-- et dont la colonne def décrit le dessin : gabarit, couleurs, forme de base, image importée.

alter table casino_cosmetics add column if not exists def jsonb;

-- vérifie et nettoie la description d'une pièce : ne garde que des valeurs sûres à mettre dans un SVG
create or replace function casino_av_def_clean(p_slot text, d jsonb) returns jsonb
 language plpgsql immutable set search_path to 'public' as $$
declare t text := coalesce(d->>'tpl', ''); o jsonb; img text := d->>'img';
        ok text[] := case
          when p_slot in ('skin', 'hc') then array['uni', 'degrade', 'anime', 'brillant']
          when p_slot in ('hair', 'eyes', 'top') then array['uni', 'degrade', 'anime', 'brillant']
          when p_slot = 'bg' then array['uni', 'degrade', 'anime', 'particules', 'rayons', 'image']
          else array['lunettes', 'chapeau', 'bandeau', 'casque', 'bandana', 'loup', 'aureole', 'cornes', 'particules', 'image'] end;
  hex text := '^#[0-9a-fA-F]{6}$';
  num numeric;
begin
  if d is null or jsonb_typeof(d) <> 'object' then raise exception 'Dessin de la pièce manquant'; end if;
  if not t = any(ok) then raise exception 'Gabarit inconnu pour cet emplacement'; end if;
  o := jsonb_build_object('tpl', t,
    'c1', case when coalesce(d->>'c1', '') ~ hex then lower(d->>'c1') else '#d6b67a' end,
    'c2', case when coalesce(d->>'c2', '') ~ hex then lower(d->>'c2') else '#8e5cd8' end);
  if p_slot in ('hair', 'eyes', 'top') then
    o := o || jsonb_build_object('base', greatest(0, least(40, coalesce(floor((d->>'base')::numeric)::int, 0))));
  end if;
  if t = 'image' then
    if img is null or img !~ '^data:image/(png|webp|jpeg);base64,[A-Za-z0-9+/=]+$' then raise exception 'Image invalide : importe un PNG, un WebP ou un JPEG'; end if;
    if length(img) > 160000 then raise exception 'Image trop lourde (120 ko au plus)'; end if;
    o := o || jsonb_build_object('img', img);
  end if;
  -- position, taille, rotation, plan (devant / derrière) : pour les gabarits posés sur l'avatar
  if p_slot not in ('skin', 'hc', 'hair', 'eyes', 'top') then
    num := coalesce((d->>'x')::numeric, 50); o := o || jsonb_build_object('x', greatest(-20, least(120, round(num, 1))));
    num := coalesce((d->>'y')::numeric, 50); o := o || jsonb_build_object('y', greatest(-20, least(120, round(num, 1))));
    num := coalesce((d->>'s')::numeric, 100); o := o || jsonb_build_object('s', greatest(10, least(300, round(num))));
    num := coalesce((d->>'r')::numeric, 0); o := o || jsonb_build_object('r', greatest(-180, least(180, round(num))));
    o := o || jsonb_build_object('back', coalesce((d->>'back')::boolean, false));
  end if;
  return o;
end $$;

create or replace function casino_admin_save_cosmetic(p text, d jsonb) returns uuid
 language plpgsql security definer set search_path to 'public' as $$
declare cid uuid := nullif(d->>'id','')::uuid; a timestamptz := nullif(d->>'starts_at','')::timestamptz; b timestamptz := nullif(d->>'ends_at','')::timestamptz;
        pr numeric := greatest(0, least(100, coalesce(nullif(d->>'pack_rate','')::numeric, 0)));
        dr numeric := greatest(0, least(100, coalesce(nullif(d->>'daily_rate','')::numeric, 0)));
        cids uuid[] := coalesce((select array_agg(x::uuid) from jsonb_array_elements_text(coalesce(d->'case_ids','[]')) x), '{}');
        sty text := coalesce(nullif(d->>'style',''),'or'); df jsonb := null; slot text; old casino_cosmetics;
begin
  perform casino_need_admin(p);
  if length(trim(coalesce(d->>'name',''))) < 1 then raise exception 'Donne un nom à l''objet'; end if;
  if coalesce(d->>'kind','') not in ('badge','cadre','avatar') then raise exception 'Choisis badge, cadre ou pièce d''avatar'; end if;
  if a is not null and b is not null and b <= a then raise exception 'La fin de l''événement doit être après son début'; end if;
  if cid is not null then select * into old from casino_cosmetics where id = cid; end if;
  if d->>'kind' = 'avatar' and d->'def' is not null and jsonb_typeof(d->'def') = 'object' then
    -- pièce personnalisée : l'emplacement vient de d.slot, le style est généré (et gardé tant que l'emplacement ne change pas)
    slot := coalesce(d->>'slot', '');
    if slot not in ('skin','eyes','hair','hc','mask','top','acc','extra','bg') then raise exception 'Emplacement de pièce inconnu'; end if;
    df := casino_av_def_clean(slot, d->'def');
    if old.id is not null and old.def is not null and split_part(old.style, ':', 1) = slot then sty := old.style;
    else sty := slot || ':c' || substr(md5(random()::text || clock_timestamp()::text), 1, 10); end if;
  elsif d->>'kind' = 'avatar' and not casino_av_slot_ok(sty) then raise exception 'Pièce d''avatar inconnue';
  end if;
  if cid is null then
    insert into casino_cosmetics(kind, name, description, rarity, style, color, pack_rate, case_ids, daily_rate, starts_at, ends_at, active, def)
    values (d->>'kind', left(trim(d->>'name'),40), left(nullif(trim(coalesce(d->>'description','')),''),140), coalesce(nullif(d->>'rarity',''),'legendaire'),
      sty, coalesce(nullif(d->>'color',''),'#d6b67a'), pr, cids, dr, a, b, coalesce((d->>'active')::boolean, true), df)
    returning id into cid;
  else
    update casino_cosmetics set kind = d->>'kind', name = left(trim(d->>'name'),40), description = left(nullif(trim(coalesce(d->>'description','')),''),140),
      rarity = coalesce(nullif(d->>'rarity',''),'legendaire'), style = sty, color = coalesce(nullif(d->>'color',''),'#d6b67a'),
      pack_rate = pr, case_ids = cids, daily_rate = dr, starts_at = a, ends_at = b, active = coalesce((d->>'active')::boolean, true), def = df
    where id = cid;
    -- l'emplacement a changé : la pièce n'est plus portée par ceux qui l'avaient équipée
    if old.style is distinct from sty and old.kind = 'avatar' then
      update casino_players set avatar = avatar - split_part(old.style, ':', 1)
      where avatar ->> split_part(old.style, ':', 1) = split_part(old.style, ':', 2);
    end if;
  end if;
  return cid;
end $$;

create or replace function casino_admin_cosmetics(p text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return coalesce((select jsonb_agg(casino_cos_json(c) || jsonb_build_object('active', c.active, 'case_ids', c.case_ids, 'def', c.def,
      'holders', (select count(*) from casino_player_cosmetics h where h.cosmetic_id = c.id)) order by c.created_at desc)
    from casino_cosmetics c), '[]');
end $$;

-- suppression : retire aussi la pièce des avatars qui la portaient
create or replace function casino_admin_delete_cosmetic(p text, p_id uuid) returns void
 language plpgsql security definer set search_path to 'public' as $$
declare c casino_cosmetics;
begin
  perform casino_need_admin(p);
  select * into c from casino_cosmetics where id = p_id;
  if c.kind = 'avatar' then
    update casino_players set avatar = avatar - split_part(c.style, ':', 1) where avatar ->> split_part(c.style, ':', 1) = split_part(c.style, ':', 2);
  end if;
  delete from casino_cosmetics where id = p_id;
end $$;

create or replace function casino_admin_give_cosmetic(p text, p_player uuid, p_id uuid) returns void
 language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  insert into casino_player_cosmetics(player_id, cosmetic_id, source)
  select p_player, p_id, 'Cadeau de l''admin' where not exists (select 1 from casino_player_cosmetics where player_id = p_player and cosmetic_id = p_id);
end $$;

-- avatars de tous les joueurs pour la page admin (l'admin n'a pas forcément de session joueur)
create or replace function casino_admin_avatars(p text) returns jsonb
 language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return coalesce((select jsonb_object_agg(pl.pseudo, jsonb_build_object('a', pl.avatar,
      'frame', (select casino_cos_json(c) from casino_cosmetics c where c.id = pl.frame_id))) from casino_players pl), '{}');
end $$;

-- pièces personnalisées, envoyées à tous les clients par casino_config pour qu'ils sachent les dessiner
create or replace function casino_av_pieces() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('style', c.style, 'name', c.name, 'rarity', c.rarity, 'def', c.def) order by c.created_at), '[]')
  from casino_cosmetics c where c.kind = 'avatar' and c.def is not null $$;

revoke all on function casino_av_def_clean(text, jsonb), casino_av_pieces() from public, anon, authenticated;
revoke all on function casino_admin_save_cosmetic(text, jsonb), casino_admin_cosmetics(text), casino_admin_delete_cosmetic(text, uuid),
  casino_admin_give_cosmetic(text, uuid, uuid), casino_admin_avatars(text) from public;
grant execute on function casino_admin_save_cosmetic(text, jsonb), casino_admin_cosmetics(text), casino_admin_delete_cosmetic(text, uuid),
  casino_admin_give_cosmetic(text, uuid, uuid), casino_admin_avatars(text) to anon, authenticated;
