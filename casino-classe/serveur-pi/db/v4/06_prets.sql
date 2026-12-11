-- ---------------------------------------------------------------- 6. Prêts : banque du casino et entre joueurs
-- status : offre (proposée par le prêteur), demande (demandée par l'emprunteur), actif, rembourse, saisi, refuse, annule
create table if not exists casino_loans(
  id bigserial primary key,
  borrower uuid not null references casino_players(id) on delete cascade,
  lender uuid references casino_players(id) on delete cascade,          -- null = banque du casino
  principal int not null check (principal > 0),
  fee_pct numeric not null default 0,
  days int not null,
  due int not null,                -- total à rembourser (frais + intérêts de retard compris)
  repaid int not null default 0,
  late_pct numeric not null default 5,
  seize_days int not null default 7,
  status text not null check (status in ('offre','demande','actif','rembourse','saisi','refuse','annule')),
  note text,
  created_at timestamptz not null default now(),
  started_at timestamptz, due_at timestamptz, interest_until timestamptz, closed_at timestamptz,
  seized jsonb);
create index if not exists casino_loans_borrower_idx on casino_loans(borrower, status);
create index if not exists casino_loans_lender_idx on casino_loans(lender, status);
alter table casino_loans enable row level security;

create or replace function casino_loans_conf() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'bank', '{"enabled":true,"max":1000,"days":7,"fee_pct":10,"late_pct":5,"seize_days":7}'::jsonb || coalesce(casino_opt('loans')->'bank', '{}'),
    'p2p', '{"enabled":true,"max_days":14,"max_fee_pct":30,"late_pct":5,"seize_days":7}'::jsonb || coalesce(casino_opt('loans')->'p2p', '{}'))
$$;

create or replace function casino_loan_json(l casino_loans) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('id', l.id, 'principal', l.principal, 'fee_pct', l.fee_pct, 'days', l.days, 'due', l.due, 'repaid', l.repaid,
    'left', l.due - l.repaid, 'late_pct', l.late_pct, 'seize_days', l.seize_days, 'status', l.status, 'note', l.note,
    'created_at', l.created_at, 'due_at', l.due_at, 'closed_at', l.closed_at, 'seized', l.seized,
    'late', l.status = 'actif' and now() > l.due_at,
    'seize_at', case when l.due_at is not null then l.due_at + make_interval(days => l.seize_days) end,
    'borrower', (select pseudo from casino_players where id = l.borrower),
    'lender', (select pseudo from casino_players where id = l.lender))
$$;

-- Intérêts de retard et saisies. Appelée par les fonctions de prêt et toutes les heures par le gardien.
create or replace function casino_loans_tick() returns int language plpgsql security definer set search_path to 'public' as $$
declare l casino_loans; d int; add_ int; left_ int; take int; vals jsonb; c record; got jsonb; n int := 0; who text;
begin
  vals := (select rarity_values from casino_settings where id = 1);
  for l in select * from casino_loans where status = 'actif' and due_at < now() for update skip locked loop
    -- intérêts : un jour de retard entamé = un intérêt, calculé sur ce qui reste à payer
    d := floor(extract(epoch from now() - coalesce(l.interest_until, l.due_at)) / 86400)::int + case when l.interest_until is null then 1 else 0 end;
    if d > 0 and l.late_pct > 0 then
      left_ := l.due - l.repaid;
      for i in 1..d loop add_ := ceil(left_ * l.late_pct / 100.0); left_ := left_ + add_; end loop;
      update casino_loans set due = repaid + left_, interest_until = coalesce(l.interest_until, l.due_at) + make_interval(days => d) where id = l.id returning * into l;
      n := n + 1;
    end if;
    -- saisie
    if now() >= l.due_at + make_interval(days => l.seize_days) then
      left_ := l.due - l.repaid; got := jsonb_build_object('coins', 0, 'cards', '[]'::jsonb);
      who := coalesce((select pseudo from casino_players where id = l.lender), 'la banque');
      select least(coins, left_) into take from casino_players where id = l.borrower for update;
      if take > 0 then
        perform casino_add(l.borrower, -take, 'saisie', 'Saisie pour le prêt de ' || who);
        if l.lender is not null then perform casino_add(l.lender, take, 'saisie', 'Saisie sur le prêt non remboursé'); end if;
        left_ := left_ - take; got := jsonb_set(got, '{coins}', to_jsonb(take));
      end if;
      -- puis les cartes : d'abord les doublons, les moins précieuses d'abord, jusqu'à couvrir la dette
      for c in select i.id inv_id, i.card_id, k.name, k.rarity, coalesce((vals->>k.rarity)::int, 10) v,
                      row_number() over (partition by i.card_id order by i.obtained_at desc) dup
                 from casino_inventory i join casino_cards k on k.id = i.card_id where i.player_id = l.borrower
                order by (row_number() over (partition by i.card_id order by i.obtained_at desc)) = 1, coalesce((vals->>k.rarity)::int, 10) loop
        exit when left_ <= 0;
        if l.lender is not null then
          update casino_inventory set player_id = l.lender, source = 'saisie', obtained_at = now() where id = c.inv_id;
        else
          delete from casino_inventory where id = c.inv_id;
        end if;
        left_ := left_ - c.v;
        got := jsonb_set(got, '{cards}', (got->'cards') || jsonb_build_object('name', c.name, 'rarity', c.rarity, 'value', c.v));
      end loop;
      update casino_loans set status = 'saisi', closed_at = now(), seized = got || jsonb_build_object('unpaid', greatest(left_, 0)),
        repaid = due - greatest(left_, 0) where id = l.id;
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

create or replace function casino_loan_take(p_token text, p_amount int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); b jsonb := casino_loans_conf()->'bank'; l casino_loans;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  perform casino_loans_tick();
  if not (b->>'enabled')::boolean then raise exception 'La banque ne prête pas pour le moment'; end if;
  if p_amount is null or p_amount < 10 or p_amount > (b->>'max')::int then raise exception 'Tu peux emprunter entre 10 et % jetons', (b->>'max')::int; end if;
  if exists (select 1 from casino_loans where borrower = pl.id and lender is null and status = 'actif') then
    raise exception 'Rembourse d''abord ton prêt en cours à la banque'; end if;
  if exists (select 1 from casino_loans where borrower = pl.id and status = 'saisi' and closed_at > now() - interval '7 days') then
    raise exception 'La banque ne te prête plus pendant 7 jours après une saisie'; end if;
  insert into casino_loans(borrower, lender, principal, fee_pct, days, due, late_pct, seize_days, status, started_at, due_at)
    values (pl.id, null, p_amount, (b->>'fee_pct')::numeric, (b->>'days')::int, ceil(p_amount * (1 + (b->>'fee_pct')::numeric / 100)),
            (b->>'late_pct')::numeric, (b->>'seize_days')::int, 'actif', now(), now() + make_interval(days => (b->>'days')::int)) returning * into l;
  perform casino_add(pl.id, p_amount, 'pret', 'Prêt de la banque (à rendre : ' || l.due || ')');
  return casino_loan_json(l);
end $$;

-- p_as = 'preteur' : je propose de prêter à p_pseudo ; 'emprunteur' : je demande un prêt à p_pseudo
create or replace function casino_loan_offer(p_token text, p_pseudo text, p_amount int, p_fee_pct numeric, p_days int, p_as text, p_note text)
 returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); o casino_players; c jsonb := casino_loans_conf()->'p2p'; l casino_loans;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  if not (c->>'enabled')::boolean then raise exception 'Les prêts entre joueurs sont fermés'; end if;
  select * into o from casino_players where lower(pseudo) = lower(btrim(p_pseudo)) and not banned;
  if o.id is null then raise exception 'Joueur introuvable'; end if;
  if o.id = pl.id then raise exception 'Tu ne peux pas te prêter à toi-même'; end if;
  if p_amount is null or p_amount < 10 or p_amount > 1000000 then raise exception 'Montant entre 10 et 1 000 000 jetons'; end if;
  if p_days is null or p_days < 1 or p_days > (c->>'max_days')::int then raise exception 'Durée entre 1 et % jours', (c->>'max_days')::int; end if;
  if p_fee_pct is null or p_fee_pct < 0 or p_fee_pct > (c->>'max_fee_pct')::numeric then raise exception 'Intérêt entre 0 et % %%', (c->>'max_fee_pct')::numeric; end if;
  if p_as not in ('preteur','emprunteur') then raise exception 'Rôle inconnu'; end if;
  if (select count(*) from casino_loans where status in ('offre','demande') and (borrower = pl.id or lender = pl.id)) >= 5 then
    raise exception 'Tu as déjà 5 propositions de prêt en attente'; end if;
  insert into casino_loans(borrower, lender, principal, fee_pct, days, due, late_pct, seize_days, status, note)
    values (case when p_as = 'preteur' then o.id else pl.id end, case when p_as = 'preteur' then pl.id else o.id end,
            p_amount, p_fee_pct, p_days, ceil(p_amount * (1 + p_fee_pct / 100)), (c->>'late_pct')::numeric, (c->>'seize_days')::int,
            case when p_as = 'preteur' then 'offre' else 'demande' end, nullif(left(btrim(p_note), 140), '')) returning * into l;
  if p_as = 'preteur' then   -- les jetons du prêteur sont mis de côté jusqu'à la réponse
    perform casino_add(pl.id, -p_amount, 'pret', 'Prêt proposé à ' || o.pseudo || ' (mis de côté)');
  end if;
  return casino_loan_json(l);
end $$;

-- répondre à une offre (emprunteur) ou à une demande (prêteur) ; l'auteur peut aussi annuler (p_accept = false)
create or replace function casino_loan_answer(p_token text, p_id bigint, p_accept boolean) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); l casino_loans; author uuid; other uuid;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  select * into l from casino_loans where id = p_id and status in ('offre','demande') for update;
  if l.id is null then raise exception 'Proposition introuvable ou déjà traitée'; end if;
  author := case when l.status = 'offre' then l.lender else l.borrower end;
  other := case when l.status = 'offre' then l.borrower else l.lender end;
  if pl.id not in (author, other) then raise exception 'Ce prêt ne te concerne pas'; end if;
  if pl.id = author and p_accept then raise exception 'C''est à l''autre joueur de répondre'; end if;
  if not p_accept then
    if l.status = 'offre' then perform casino_add(l.lender, l.principal, 'pret', 'Prêt non conclu : jetons rendus'); end if;
    update casino_loans set status = case when pl.id = author then 'annule' else 'refuse' end, closed_at = now() where id = l.id returning * into l;
    return casino_loan_json(l);
  end if;
  if l.status = 'demande' then   -- le prêteur accepte : ses jetons partent maintenant
    perform casino_add(l.lender, -l.principal, 'pret', 'Prêt accordé à ' || (select pseudo from casino_players where id = l.borrower));
  end if;
  perform casino_add(l.borrower, l.principal, 'pret', 'Prêt reçu de ' || (select pseudo from casino_players where id = l.lender) || ' (à rendre : ' || l.due || ')');
  update casino_loans set status = 'actif', started_at = now(), due_at = now() + make_interval(days => l.days) where id = l.id returning * into l;
  return casino_loan_json(l);
end $$;

create or replace function casino_loan_repay(p_token text, p_id bigint, p_amount int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pl casino_players := casino_player(p_token); l casino_loans; pay int;
begin
  if pl.id is null then raise exception 'Session expirée'; end if;
  perform casino_loans_tick();
  select * into l from casino_loans where id = p_id and borrower = pl.id and status = 'actif' for update;
  if l.id is null then raise exception 'Prêt introuvable ou déjà soldé'; end if;
  pay := least(coalesce(p_amount, l.due - l.repaid), l.due - l.repaid, pl.coins);
  if pay < 1 then raise exception 'Pas assez de jetons pour rembourser'; end if;
  perform casino_add(pl.id, -pay, 'remboursement', 'Remboursement à ' || coalesce((select pseudo from casino_players where id = l.lender), 'la banque'));
  if l.lender is not null then perform casino_add(l.lender, pay, 'remboursement', 'Remboursement de ' || pl.pseudo); end if;
  update casino_loans set repaid = repaid + pay, status = case when repaid + pay >= due then 'rembourse' else status end,
    closed_at = case when repaid + pay >= due then now() end where id = l.id returning * into l;
  return casino_loan_json(l);
end $$;

create or replace function casino_my_loans(p_token text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare pid uuid := (select player_id from casino_sessions where token = p_token);
begin
  if pid is null then raise exception 'Session expirée'; end if;
  perform casino_loans_tick();
  return jsonb_build_object('conf', casino_loans_conf(),
    'loans', coalesce((select jsonb_agg(casino_loan_json(l) || jsonb_build_object('me', case when l.borrower = pid then 'emprunteur' else 'preteur' end)
               order by l.status in ('offre','demande','actif') desc, coalesce(l.due_at, l.created_at) desc)
      from casino_loans l where (l.borrower = pid or l.lender = pid)
        and (l.status in ('offre','demande','actif') or l.closed_at > now() - interval '30 days')), '[]'));
end $$;

-- ---- admin
create or replace function casino_admin_loans(p text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  perform casino_need_admin(p);
  perform casino_loans_tick();
  return jsonb_build_object('conf', casino_loans_conf(),
    'loans', coalesce((select jsonb_agg(casino_loan_json(l) order by l.status = 'actif' desc, l.due_at nulls last)
      from casino_loans l where l.status = 'actif' or l.closed_at > now() - interval '30 days'), '[]'),
    'out', (select coalesce(sum(due - repaid), 0) from casino_loans where status = 'actif' and lender is null));
end $$;

-- effacer la dette (geste de l'admin) : le prêt est clos sans saisie
create or replace function casino_admin_loan_forgive(p text, p_id bigint) returns void language plpgsql security definer set search_path to 'public' as $$
declare l casino_loans;
begin
  perform casino_need_admin(p);
  select * into l from casino_loans where id = p_id and status in ('actif','offre','demande') for update;
  if l.id is null then raise exception 'Prêt introuvable ou déjà clos'; end if;
  if l.status = 'offre' then perform casino_add(l.lender, l.principal, 'pret', 'Prêt annulé par un admin : jetons rendus'); end if;
  update casino_loans set status = 'annule', closed_at = now(), note = coalesce(note || ' · ', '') || 'Dette effacée par un admin' where id = l.id;
end $$;

revoke all on function casino_loans_conf(), casino_loan_json(casino_loans), casino_loans_tick() from public, anon, authenticated;
revoke all on function casino_loan_take(text, int), casino_loan_offer(text, text, int, numeric, int, text, text), casino_loan_answer(text, bigint, boolean),
  casino_loan_repay(text, bigint, int), casino_my_loans(text), casino_admin_loans(text), casino_admin_loan_forgive(text, bigint) from public;
grant execute on function casino_loan_take(text, int), casino_loan_offer(text, text, int, numeric, int, text, text), casino_loan_answer(text, bigint, boolean),
  casino_loan_repay(text, bigint, int), casino_my_loans(text), casino_admin_loans(text), casino_admin_loan_forgive(text, bigint) to anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'gardien') then grant execute on function casino_loans_tick() to gardien; end if;
end $$;
