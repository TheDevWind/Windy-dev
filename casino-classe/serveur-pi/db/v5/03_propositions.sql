-- ---------------------------------------------------------------- v5 / 3. Propositions complètes
-- Les joueurs ont maintenant le même créateur que l'équipe : duo, stats, animation et son.
-- La proposition garde tout ; l'admin l'ouvre dans le créateur, l'ajuste et la valide (casino_admin_proposal_decide, inchangé).
alter table casino_proposals add column if not exists prof2 text;
alter table casino_proposals add column if not exists image2 text;
alter table casino_proposals add column if not exists stats jsonb;
alter table casino_proposals add column if not exists fx text;
alter table casino_proposals add column if not exists sound text;

create or replace function casino_proposal_submit(p_token text, p jsonb) returns bigint language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); nm text := btrim(coalesce(p->>'name', '')); img text := p->>'image'; img2 text := p->>'image2';
        snd text := nullif(p->>'sound', ''); fx text := nullif(p->>'fx', ''); duo boolean := coalesce((p->>'duo')::boolean, false);
        r text := nullif(p->>'rarity', ''); id bigint; maxp int := (casino_opt('proposals')->>'max_pending')::int; st jsonb := '[]'; x jsonb;
begin
  if length(nm) < 2 or length(nm) > 60 then raise exception 'Le nom de la carte doit faire entre 2 et 60 caractères'; end if;
  if length(coalesce(p->>'prof', '')) > 60 or length(coalesce(p->>'prof2', '')) > 60 then raise exception 'Nom du prof trop long (60 caractères max)'; end if;
  if length(coalesce(p->>'quote', '')) > 200 then raise exception 'Citation trop longue (200 caractères max)'; end if;
  if r is not null and r not in ('commune','rare','epique','legendaire','mythique','prismatique','secrete') then raise exception 'Rareté inconnue'; end if;
  if img is not null and (img not like 'data:image/%' or length(img) > 400000) then raise exception 'Image invalide ou trop lourde (400 ko max)'; end if;
  if img2 is not null and (img2 not like 'data:image/%' or length(img2) > 400000) then raise exception 'Deuxième image invalide ou trop lourde (400 ko max)'; end if;
  if snd is not null and (snd not like 'data:audio/%' or length(snd) > 1500000) then raise exception 'Son invalide ou trop lourd (1 Mo max)'; end if;
  if fx is not null and fx !~ '^[a-z0-9_-]{1,24}$' then raise exception 'Animation inconnue'; end if;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(p->'stats') = 'array' then p->'stats' else '[]' end) limit 3 loop
    continue when length(btrim(coalesce(x->>'label', ''))) = 0;
    st := st || jsonb_build_array(jsonb_build_object('label', left(btrim(x->>'label'), 18),
      'value', greatest(0, least(100, coalesce((x->>'value')::numeric, 0)))::int));
  end loop;
  if (select count(*) from casino_proposals where player_id = pl.id and status = 'pending') >= maxp then
    raise exception 'Tu as déjà % propositions en attente. Attends qu''un admin les regarde.', maxp; end if;
  insert into casino_proposals(player_id, name, prof, prof2, quote, rarity, image, image2, stats, fx, sound)
    values (pl.id, nm, nullif(btrim(p->>'prof'), ''), case when duo then nullif(btrim(p->>'prof2'), '') end, nullif(btrim(p->>'quote'), ''), r, img,
            case when duo then img2 end, st, fx, snd)
    returning casino_proposals.id into id;
  return id;
end $$;

create or replace function casino_my_proposals(p_token text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token);
begin
  if pid is null then raise exception 'Session expirée'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'prof', x.prof, 'prof2', x.prof2, 'quote', x.quote, 'rarity', x.rarity,
      'image', x.image, 'status', x.status, 'note', x.note, 'reward', x.reward, 'card_id', x.card_id, 'at', x.created_at) order by x.created_at desc)
    from casino_proposals x where x.player_id = pid), '[]');
end $$;

-- l'admin reçoit tout ; le son n'est envoyé que s'il existe (has_sound), et se lit avec casino_admin_proposal_sound
create or replace function casino_admin_proposals(p text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return jsonb_build_object('reward', (casino_opt('proposals')->>'reward')::int,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'pseudo', pl.pseudo, 'name', x.name, 'prof', x.prof, 'prof2', x.prof2, 'quote', x.quote,
      'rarity', x.rarity, 'image', x.image, 'image2', x.image2, 'stats', x.stats, 'fx', x.fx, 'has_sound', x.sound is not null,
      'status', x.status, 'note', x.note, 'reward', x.reward, 'card_id', x.card_id,
      'at', x.created_at, 'decided_at', x.decided_at) order by (x.status = 'pending') desc, x.created_at desc)
      from (select * from casino_proposals where status = 'pending' or decided_at > now() - interval '30 days') x
      join casino_players pl on pl.id = x.player_id), '[]'));
end $$;

create or replace function casino_admin_proposal_sound(p text, p_id bigint) returns text language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return (select sound from casino_proposals where id = p_id);
end $$;

-- une fois traitée, une proposition n'a plus besoin du son (il est copié dans la carte si l'admin l'a gardé)
update casino_proposals set sound = null where status <> 'pending' and sound is not null;

revoke all on function casino_proposal_submit(text, jsonb), casino_my_proposals(text), casino_admin_proposals(text), casino_admin_proposal_sound(text, bigint) from public;
grant execute on function casino_proposal_submit(text, jsonb), casino_my_proposals(text), casino_admin_proposals(text), casino_admin_proposal_sound(text, bigint) to anon, authenticated;
