-- ---------------------------------------------------------------- 4. Propositions de cartes par les joueurs
create table if not exists casino_proposals(
  id bigserial primary key,
  player_id uuid not null references casino_players(id) on delete cascade,
  name text not null, prof text, quote text, rarity text, image text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  note text, card_id uuid references casino_cards(id) on delete set null, reward int not null default 0,
  created_at timestamptz not null default now(), decided_at timestamptz);
create index if not exists casino_proposals_status_idx on casino_proposals(status, created_at);
create index if not exists casino_proposals_player_idx on casino_proposals(player_id);
alter table casino_proposals enable row level security;

create or replace function casino_proposal_submit(p_token text, p jsonb) returns bigint language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); nm text := btrim(coalesce(p->>'name', '')); img text := p->>'image';
        r text := nullif(p->>'rarity', ''); id bigint; maxp int := (casino_opt('proposals')->>'max_pending')::int;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  if length(nm) < 2 or length(nm) > 60 then raise exception 'Le nom de la carte doit faire entre 2 et 60 caractères'; end if;
  if length(coalesce(p->>'prof', '')) > 60 then raise exception 'Nom du prof trop long (60 caractères max)'; end if;
  if length(coalesce(p->>'quote', '')) > 200 then raise exception 'Citation trop longue (200 caractères max)'; end if;
  if r is not null and r not in ('commune','rare','epique','legendaire','mythique','prismatique','secrete') then raise exception 'Rareté inconnue'; end if;
  if img is not null and (img not like 'data:image/%' or length(img) > 400000) then raise exception 'Image invalide ou trop lourde (400 ko max)'; end if;
  if (select count(*) from casino_proposals where player_id = pl.id and status = 'pending') >= maxp then
    raise exception 'Tu as déjà % propositions en attente. Attends qu''un admin les regarde.', maxp; end if;
  insert into casino_proposals(player_id, name, prof, quote, rarity, image)
    values (pl.id, nm, nullif(btrim(p->>'prof'), ''), nullif(btrim(p->>'quote'), ''), r, img) returning casino_proposals.id into id;
  return id;
end $$;

create or replace function casino_my_proposals(p_token text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token);
begin
  if pid is null then raise exception 'Session expirée'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'prof', x.prof, 'quote', x.quote, 'rarity', x.rarity,
      'image', x.image, 'status', x.status, 'note', x.note, 'reward', x.reward, 'card_id', x.card_id, 'at', x.created_at) order by x.created_at desc)
    from casino_proposals x where x.player_id = pid), '[]');
end $$;

create or replace function casino_proposal_cancel(p_token text, p_id bigint) returns void language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token);
begin
  if pid is null then raise exception 'Session expirée'; end if;
  delete from casino_proposals where id = p_id and player_id = pid and status = 'pending';
  if not found then raise exception 'Proposition introuvable ou déjà traitée'; end if;
end $$;

create or replace function casino_admin_proposals(p text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return jsonb_build_object('reward', (casino_opt('proposals')->>'reward')::int,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'pseudo', pl.pseudo, 'name', x.name, 'prof', x.prof, 'quote', x.quote,
      'rarity', x.rarity, 'image', x.image, 'status', x.status, 'note', x.note, 'reward', x.reward, 'card_id', x.card_id,
      'at', x.created_at, 'decided_at', x.decided_at) order by (x.status = 'pending') desc, x.created_at desc)
      from (select * from casino_proposals where status = 'pending' or decided_at > now() - interval '30 days') x
      join casino_players pl on pl.id = x.player_id), '[]'));
end $$;

-- Accepter : la carte a déjà été créée (et ajustée) dans le créateur ; on la relie et on paie l'auteur.
create or replace function casino_admin_proposal_decide(p text, p_id bigint, p_accept boolean, p_card uuid, p_reward int, p_note text)
 returns void language plpgsql security definer set search_path to 'public' as $$
declare x casino_proposals;
begin
  perform casino_need_admin(p);
  select * into x from casino_proposals where id = p_id for update;
  if x.id is null then raise exception 'Proposition introuvable'; end if;
  if x.status <> 'pending' then raise exception 'Cette proposition a déjà été traitée'; end if;
  if p_accept then
    if p_card is null or not exists (select 1 from casino_cards where id = p_card) then raise exception 'Crée d''abord la carte dans le créateur'; end if;
    if coalesce(p_reward, 0) < 0 or p_reward > 1000000 then raise exception 'Récompense invalide'; end if;
    update casino_proposals set status = 'approved', card_id = p_card, reward = coalesce(p_reward, 0), note = nullif(btrim(p_note), ''), decided_at = now() where id = p_id;
    if coalesce(p_reward, 0) > 0 then
      perform casino_add(x.player_id, p_reward, 'proposition', 'Carte proposée acceptée : ' || x.name);
    end if;
  else
    update casino_proposals set status = 'rejected', note = nullif(btrim(p_note), ''), decided_at = now() where id = p_id;
  end if;
end $$;

-- récompense par défaut (réglages)
create or replace function casino_admin_set_options(p text, k text, v jsonb) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  if k not in ('proposals','tabs','site','wheel','loans','wardrobe','minigames','conquete','doublons') then raise exception 'Réglage inconnu'; end if;
  if k = 'site' then perform casino_need_owner(p); end if;
  update casino_settings set options = jsonb_set(options, array[k], v) where id = 1;
end $$;

revoke all on function casino_proposal_submit(text, jsonb), casino_my_proposals(text), casino_proposal_cancel(text, bigint),
  casino_admin_proposals(text), casino_admin_proposal_decide(text, bigint, boolean, uuid, int, text), casino_admin_set_options(text, text, jsonb) from public;
grant execute on function casino_proposal_submit(text, jsonb), casino_my_proposals(text), casino_proposal_cancel(text, bigint),
  casino_admin_proposals(text), casino_admin_proposal_decide(text, bigint, boolean, uuid, int, text), casino_admin_set_options(text, text, jsonb) to anon, authenticated;
revoke all on function casino_opt(text), casino_sched_on(jsonb, timestamptz), casino_hidden_by(jsonb), casino_tab_hidden(text) from public, anon, authenticated;
