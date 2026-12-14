-- ---------------------------------------------------------------- 2. Réglages v4 (un seul jsonb)
-- options = {proposals:{reward,max_pending}, tabs:{<onglet>:{mode,weekly,periods}}, site:{mode,weekly,periods},
--            wheel:{enabled,segments:[…]}, loans:{bank:{…}, p2p:{…}}}
alter table casino_settings add column if not exists options jsonb not null default '{}';

create or replace function casino_opt(k text) returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce((select options->k from casino_settings where id = 1), '{}'::jsonb)
    || case k
         when 'proposals' then '{"reward":200,"max_pending":3}'::jsonb - array(select jsonb_object_keys(coalesce((select options->k from casino_settings where id = 1), '{}')))
         else '{}'::jsonb end
$$;

-- ---- calendrier : créneaux de chaque semaine et périodes précises, heure de Paris
-- weekly  : [{"days":[1..7] (1 = lundi), "from":"08:00", "to":"17:00"}]  (to < from : passe minuit)
-- periods : [{"from":"2026-12-20T08:00", "to":"2026-12-22T18:00"}]
create or replace function casino_sched_on(s jsonb, at timestamptz default now()) returns boolean
 language plpgsql stable set search_path to 'public' as $$
declare loc timestamp := at at time zone 'Europe/Paris'; dow int := extract(isodow from loc)::int; prev int; t time := loc::time;
        w jsonb; f time; e time; p jsonb;
begin
  prev := case when dow = 1 then 7 else dow - 1 end;
  for w in select * from jsonb_array_elements(coalesce(s->'weekly', '[]')) loop
    begin
      f := (w->>'from')::time; e := (w->>'to')::time;
    exception when others then continue; end;
    if f < e then
      if (w->'days') @> to_jsonb(dow) and t >= f and t < e then return true; end if;
    elsif f > e then
      if ((w->'days') @> to_jsonb(dow) and t >= f) or ((w->'days') @> to_jsonb(prev) and t < e) then return true; end if;
    elsif (w->'days') @> to_jsonb(dow) then
      return true;                         -- de 00:00 à 00:00 : toute la journée
    end if;
  end loop;
  for p in select * from jsonb_array_elements(coalesce(s->'periods', '[]')) loop
    begin
      if loc >= (p->>'from')::timestamp and loc < (p->>'to')::timestamp then return true; end if;
    exception when others then continue; end;
  end loop;
  return false;
end $$;

-- mode : auto (suit le calendrier), cache (toujours masqué), visible (toujours visible)
create or replace function casino_hidden_by(s jsonb) returns boolean language sql stable set search_path to 'public' as $$
  select case coalesce(s->>'mode', 'auto') when 'cache' then true when 'visible' then false else casino_sched_on(s) end $$;

create or replace function casino_tab_hidden(p_tab text) returns boolean language sql stable security definer set search_path to 'public' as $$
  select casino_hidden_by(casino_opt('tabs')->p_tab) $$;

create or replace function casino_tabs_state() returns jsonb language sql stable security definer set search_path to 'public' as $$
  select jsonb_object_agg(t, casino_tab_hidden(t))
    from unnest(array['caisses','jeux','minijeux','conquete','collection','marche','missions','classement','banque']) t $$;

-- Contrôle côté serveur : PostgREST appelle cette fonction avant chaque requête (db-pre-request).
-- Un onglet masqué refuse ses actions, même si quelqu'un appelle l'API à la main.
create or replace function casino_pre_request() returns void language plpgsql stable security definer set search_path to 'public' as $$
declare fn text := regexp_replace(coalesce(current_setting('request.path', true), ''), '^.*/rpc/', ''); tab text;
begin
  tab := case
    when fn in ('casino_open_case','casino_wardrobe_open') then 'caisses'
    when fn in ('casino_slots','casino_flip','casino_blackjack','casino_roulette','casino_horses') or fn like 'casino\_table\_%'
      or ((fn like 'casino\_mines\_%' or fn like 'casino\_crash\_%') and fn not similar to '%(cashout|peek|state|pick)')
      or (fn like 'casino\_room%' and fn not in ('casino_room_state', 'casino_room_leave')) then 'jeux'
    when fn in ('casino_sushi_start','casino_sushi_end','casino_naval_start','casino_naval_fire') then 'minijeux'
    when fn like 'casino\_cq\_%' and fn not in ('casino_cq_state') then 'conquete'
    when fn in ('casino_sell','casino_proposal_submit') then 'collection'
    when fn like 'casino\_market\_%' then 'marche'
    when fn in ('casino_claim','casino_missions_for') then 'missions'
    when fn = 'casino_leaderboard' then 'classement'
    when fn in ('casino_loan_take','casino_loan_offer','casino_loan_answer') then 'banque'
  end;
  if tab is not null and casino_tab_hidden(tab) then
    raise exception 'Cet onglet est fermé pour le moment' using hint = 'onglet_ferme:' || tab;
  end if;
end $$;

