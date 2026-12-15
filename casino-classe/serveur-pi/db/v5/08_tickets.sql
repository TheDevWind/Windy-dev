-- ---------------------------------------------------------------- v5.4 / tickets : idées et bugs envoyés par les joueurs
-- Rejouable. Chaque ticket garde le contexte de l'envoi (page, écran, version, dernières erreurs, case de Conquête)
-- pour qu'on puisse le reproduire. L'admin répond et change le statut ; il peut tout exporter.

create table if not exists casino_tickets (
  id bigserial primary key,
  player_id uuid references casino_players(id) on delete set null,
  pseudo text,                                   -- gardé si le joueur est supprimé
  kind text not null check (kind in ('bug', 'idee', 'autre')),
  area text not null default 'general',
  title text not null,
  body text not null,
  context jsonb not null default '{}',
  status text not null default 'ouvert' check (status in ('ouvert', 'en_cours', 'fait', 'refuse')),
  reply text,
  seen boolean not null default true,            -- le joueur a vu la dernière réponse
  votes int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists casino_tickets_player on casino_tickets(player_id);
create index if not exists casino_tickets_status on casino_tickets(status, created_at desc);
alter table casino_tickets enable row level security;

create table if not exists casino_ticket_votes (
  ticket_id bigint references casino_tickets(id) on delete cascade,
  player_id uuid references casino_players(id) on delete cascade,
  primary key (ticket_id, player_id)
);
alter table casino_ticket_votes enable row level security;

-- zones connues (le front affiche leur nom)
create or replace function casino_ticket_area_ok(a text) returns boolean language sql immutable as $$
  select a in ('general', 'conquete', 'jeux', 'boosters', 'marche', 'avatar', 'minijeux', 'admin', 'autre') $$;

create or replace function casino_ticket_json(t casino_tickets, p_admin boolean) returns jsonb language sql stable as $$
  select jsonb_build_object('id', t.id, 'pseudo', t.pseudo, 'kind', t.kind, 'area', t.area, 'title', t.title, 'body', t.body,
    'status', t.status, 'reply', t.reply, 'seen', t.seen, 'votes', t.votes, 'created_at', t.created_at, 'updated_at', t.updated_at)
    || case when p_admin then jsonb_build_object('context', t.context) else '{}' end $$;

create or replace function casino_ticket_send(p_token text, p_kind text, p_area text, p_title text, p_body text, p_context jsonb default '{}') returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); n int; id bigint; ctx jsonb := coalesce(p_context, '{}');
begin
  if p_kind not in ('bug', 'idee', 'autre') then raise exception 'Choisis bug, idée ou autre'; end if;
  if not casino_ticket_area_ok(coalesce(p_area, '')) then p_area := 'general'; end if;
  if length(trim(coalesce(p_title, ''))) < 4 then raise exception 'Donne un titre (4 caractères au moins)'; end if;
  if length(trim(coalesce(p_body, ''))) < 10 then raise exception 'Explique un peu plus (10 caractères au moins)'; end if;
  select count(*) into n from casino_tickets where player_id = pl.id and created_at > now() - interval '1 day';
  if n >= 8 then raise exception 'Tu as déjà envoyé 8 tickets aujourd''hui, merci ! Reviens demain.'; end if;
  if jsonb_typeof(ctx) <> 'object' or length(ctx::text) > 6000 then ctx := '{}'; end if;
  insert into casino_tickets(player_id, pseudo, kind, area, title, body, context)
  values (pl.id, pl.pseudo, p_kind, p_area, left(trim(p_title), 90), left(trim(p_body), 3000), ctx) returning casino_tickets.id into id;
  return jsonb_build_object('id', id);
end $$;

-- mes tickets, plus les idées des autres (pour voter « moi aussi »)
create or replace function casino_tickets_for(p_token text) returns jsonb
 language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token);
begin
  return jsonb_build_object(
    'mine', coalesce((select jsonb_agg(casino_ticket_json(t, false) order by t.created_at desc) from casino_tickets t where t.player_id = pl.id), '[]'),
    'ideas', coalesce((select jsonb_agg(casino_ticket_json(t, false) || jsonb_build_object('voted', exists (select 1 from casino_ticket_votes v where v.ticket_id = t.id and v.player_id = pl.id))
        order by t.votes desc, t.created_at desc)
      from (select * from casino_tickets where kind = 'idee' and status in ('ouvert', 'en_cours') and player_id is distinct from pl.id order by votes desc, created_at desc limit 40) t), '[]'),
    'unseen', (select count(*) from casino_tickets where player_id = pl.id and not seen));
end $$;

create or replace function casino_ticket_seen(p_token text) returns void language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token);
begin update casino_tickets set seen = true where player_id = pl.id and not seen; end $$;

create or replace function casino_ticket_vote(p_token text, p_id bigint) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); on_ boolean;
begin
  if not exists (select 1 from casino_tickets where id = p_id and kind = 'idee') then raise exception 'Idée introuvable'; end if;
  if exists (select 1 from casino_ticket_votes where ticket_id = p_id and player_id = pl.id) then
    delete from casino_ticket_votes where ticket_id = p_id and player_id = pl.id; on_ := false;
  else insert into casino_ticket_votes values (p_id, pl.id); on_ := true; end if;
  update casino_tickets set votes = (select count(*) from casino_ticket_votes where ticket_id = p_id) where id = p_id;
  return jsonb_build_object('voted', on_, 'votes', (select votes from casino_tickets where id = p_id));
end $$;

create or replace function casino_admin_tickets(p text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  return coalesce((select jsonb_agg(casino_ticket_json(t, true) order by case t.status when 'ouvert' then 0 when 'en_cours' then 1 else 2 end, t.created_at desc)
    from casino_tickets t), '[]');
end $$;

create or replace function casino_admin_ticket_set(p text, p_id bigint, p_status text, p_reply text) returns void
 language plpgsql security definer set search_path to 'public' as $$
declare t casino_tickets;
begin
  perform casino_need_admin(p);
  select * into t from casino_tickets where id = p_id;
  if t.id is null then raise exception 'Ticket introuvable'; end if;
  if p_status not in ('ouvert', 'en_cours', 'fait', 'refuse') then raise exception 'Statut inconnu'; end if;
  update casino_tickets set status = p_status, reply = nullif(left(trim(coalesce(p_reply, '')), 1000), ''), updated_at = now(),
    seen = case when t.status = p_status and t.reply is not distinct from nullif(left(trim(coalesce(p_reply, '')), 1000), '') then t.seen else false end
  where id = p_id;
end $$;

create or replace function casino_admin_ticket_delete(p text, p_id bigint) returns void language plpgsql security definer set search_path to 'public' as $$
begin perform casino_need_admin(p); delete from casino_tickets where id = p_id; end $$;

revoke all on function casino_ticket_area_ok(text), casino_ticket_json(casino_tickets, boolean) from public, anon, authenticated;
revoke all on function casino_ticket_send(text, text, text, text, text, jsonb), casino_tickets_for(text), casino_ticket_seen(text), casino_ticket_vote(text, bigint),
  casino_admin_tickets(text), casino_admin_ticket_set(text, bigint, text, text), casino_admin_ticket_delete(text, bigint) from public;
grant execute on function casino_ticket_send(text, text, text, text, text, jsonb), casino_tickets_for(text), casino_ticket_seen(text), casino_ticket_vote(text, bigint),
  casino_admin_tickets(text), casino_admin_ticket_set(text, bigint, text, text), casino_admin_ticket_delete(text, bigint) to anon, authenticated;
