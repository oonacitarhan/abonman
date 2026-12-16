-- Scorekeepers know the totals even when they don't know who assisted
-- which goal. Keep historical pairs, and store new assists independently.
alter table public.match_goals alter column scorer_member_id drop not null;
alter table public.match_goals add constraint match_goals_contribution
  check (scorer_member_id is not null or assist_member_id is not null);

-- The existing assist FK nulls the assist when a member is removed. Remove
-- standalone contributions first so a paired goal can still survive.
create function abonman_private.remove_standalone_assists()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.match_goals
    where group_id = old.group_id and assist_member_id = old.id and scorer_member_id is null;
  return old;
end;
$$;
revoke all on function abonman_private.remove_standalone_assists() from public, anon, authenticated;
create trigger trg_clean_standalone_assists before delete on public.group_members
for each row execute function abonman_private.remove_standalone_assists();

-- Apply only changed counters. A concurrent edit to the same player's totals
-- rejects the entire batch. No scoreline or voting deadline is changed.
create function public.rpc_save_match_totals(p_group_id uuid, p_match_id uuid, p_changes jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  fixture public.matches%rowtype;
  assists_enabled boolean;
  item record;
  g integer;
  a integer;
  assigned text;
  playing boolean;
  entry record;
begin
  if auth.uid() is null or not public.is_group_admin(p_group_id) then
    raise exception 'Golleri ve asistleri yalnızca yöneticiler düzenleyebilir.';
  end if;
  select * into fixture from public.matches
    where id = p_match_id and group_id = p_group_id for update;
  if not found or fixture.status = 'cancelled' then
    raise exception 'Bu maçın istatistikleri düzenlenemiyor.';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'array' or jsonb_array_length(p_changes) not between 1 and 100
      or exists (select 1 from jsonb_array_elements(p_changes) x
        group by x->>'team', (x->>'member_id')::uuid having count(*) > 1) then
    raise exception 'Oyuncu listesini kontrol et.';
  end if;
  select settings #> '{feature_toggles,assists}' is distinct from 'false'::jsonb
    into assists_enabled from public.groups where id = p_group_id;
  perform 1 from public.match_goals where match_id = p_match_id and group_id = p_group_id for update;

  for item in select * from jsonb_to_recordset(p_changes) as c(
    member_id uuid, team text, goals int, assists int, old_goals int, old_assists int
  ) loop
    if item.team is null or item.team not in ('A','B') or item.member_id is null
        or item.goals is null or item.goals not between 0 and 99
        or item.assists is null or item.assists not between 0 and 99 then
      raise exception 'Gol ve asist sayıları 0 ile 99 arasında olmalı.';
    end if;
    select count(*) filter(where scorer_member_id = item.member_id),
           count(*) filter(where assist_member_id = item.member_id)
      into g, a from public.match_goals
      where match_id = p_match_id and group_id = p_group_id and team = item.team;
    if item.old_goals is distinct from g or item.old_assists is distinct from a then
      raise exception 'Kayıtlar değişti. Sayfayı yenileyip tekrar dene.';
    end if;
    if not assists_enabled and item.assists <> a then
      raise exception 'Bu grupta asist kaydı kapalı.';
    end if;
    select team, status = 'main' into assigned, playing
      from public.match_registrations
      where match_id = p_match_id and group_id = p_group_id and member_id = item.member_id;
    -- Old entries can be corrected downwards after attendance or team edits.
    if (not coalesce(playing,false) or (assigned is not null and assigned <> item.team))
       and (item.goals > g or item.assists > a) then
      raise exception 'Oyuncu bu takımın kadrosunda değil. Kadroyu yenileyip tekrar dene.';
    end if;

    insert into public.match_goals (group_id,match_id,team,scorer_member_id)
      select p_group_id,p_match_id,item.team,item.member_id from generate_series(1,item.goals-g);
    insert into public.match_goals (group_id,match_id,team,assist_member_id)
      select p_group_id,p_match_id,item.team,item.member_id from generate_series(1,item.assists-a);

    -- Remove standalone events first, preserving the other half of a legacy
    -- goal/assist pair if only one counter is reduced.
    for entry in
      select id, assist_member_id from public.match_goals
      where match_id = p_match_id and group_id = p_group_id and team = item.team
        and scorer_member_id = item.member_id
      order by assist_member_id is null desc, created_at desc, id limit greatest(0,g-item.goals)
    loop
      if entry.assist_member_id is null then
        delete from public.match_goals where id = entry.id and group_id = p_group_id;
      else
        update public.match_goals set scorer_member_id = null where id = entry.id and group_id = p_group_id;
      end if;
    end loop;
    for entry in
      select id, scorer_member_id from public.match_goals
      where match_id = p_match_id and group_id = p_group_id and team = item.team
        and assist_member_id = item.member_id
      order by scorer_member_id is null desc, created_at desc, id limit greatest(0,a-item.assists)
    loop
      if entry.scorer_member_id is null then
        delete from public.match_goals where id = entry.id and group_id = p_group_id;
      else
        update public.match_goals set assist_member_id = null where id = entry.id and group_id = p_group_id;
      end if;
    end loop;
  end loop;
end;
$$;
revoke all on function public.rpc_save_match_totals(uuid,uuid,jsonb) from public, anon;
grant execute on function public.rpc_save_match_totals(uuid,uuid,jsonb) to authenticated;
