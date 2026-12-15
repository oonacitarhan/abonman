-- Keep the queue rules in PostgreSQL rather than the client:
-- 1. After kickoff only owners and admins can change a match roster.
-- 2. A capacity or goalkeeper quota change must fit the current squad and
--    promotes eligible substitutes in queue order when places open up.
-- 3. The waitlist position is computed by the database for every client.

-- 1. Roster changes after kickoff -------------------------------------------
create function abonman_private.guard_registration_after_kickoff()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  kickoff timestamptz;
  match_group uuid;
begin
  -- Service role and migrations have no end-user identity.
  if (select auth.uid()) is null then
    return new;
  end if;
  select m.kickoff_at, m.group_id into kickoff, match_group
    from public.matches m where m.id = new.match_id;
  if kickoff <= now() and not public.is_group_admin(match_group) then
    raise exception 'Maç başladı. Kadro değişikliğini yalnızca yöneticiler yapabilir.';
  end if;
  return new;
end;
$$;
revoke all on function abonman_private.guard_registration_after_kickoff()
  from public, anon, authenticated;

create trigger trg_guard_registration_after_kickoff
  before insert or update of status, slot_type, queue_order on public.match_registrations
  for each row execute function abonman_private.guard_registration_after_kickoff();

-- 2. Capacity changes ----------------------------------------------------------
create function abonman_private.check_match_capacity()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  total_cap int := new.players_per_side * 2;
  gk_cap int := case when new.gk_quota_enabled
    then least(new.gk_quota_count, new.players_per_side * 2) else 0 end;
  main_total int;
  main_gk int;
begin
  select count(*) filter (where r.status = 'main'),
         count(*) filter (where r.status = 'main' and r.slot_type = 'gk')
    into main_total, main_gk
    from public.match_registrations r
   where r.match_id = new.id;
  if main_total > total_cap or (
    new.gk_quota_enabled and (main_gk > gk_cap or main_total - main_gk > total_cap - gk_cap)
  ) then
    raise exception 'Seçilen kontenjan mevcut kadro için yetersiz.';
  end if;
  return new;
end;
$$;

create function abonman_private.promote_after_capacity_change()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  total_cap int := new.players_per_side * 2;
  gk_cap int := case when new.gk_quota_enabled
    then least(new.gk_quota_count, new.players_per_side * 2) else 0 end;
  main_total int;
  main_gk int;
  actor uuid;
  candidate public.match_registrations%rowtype;
begin
  if new.status in ('completed', 'cancelled') then
    return null;
  end if;
  select gm.id into actor from public.group_members gm
   where gm.group_id = new.group_id and gm.user_id = (select auth.uid())
     and gm.merged_into_member_id is null
   limit 1;
  for candidate in
    select * from public.match_registrations r
     where r.match_id = new.id and r.status = 'waitlist'
     order by r.queue_order
     for update
  loop
    select count(*) filter (where r.status = 'main'),
           count(*) filter (where r.status = 'main' and r.slot_type = 'gk')
      into main_total, main_gk
      from public.match_registrations r
     where r.match_id = new.id;
    exit when main_total >= total_cap;
    continue when new.gk_quota_enabled and (
      (candidate.slot_type = 'gk' and main_gk >= gk_cap) or
      (candidate.slot_type = 'outfield' and main_total - main_gk >= total_cap - gk_cap)
    );
    update public.match_registrations
       set status = 'main', promoted_at = now(), team = null, pitch_x = null, pitch_y = null
     where id = candidate.id;
    insert into public.match_activity_log (
      match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
    ) values (
      new.id, new.group_id, actor, candidate.member_id, 'promoted',
      format('Kontenjan arttı → %s Asil Kadroya geçti.',
        public.member_display_name(candidate.member_id)),
      jsonb_build_object('reason', 'capacity', 'slot_type', candidate.slot_type)
    );
  end loop;
  return null;
end;
$$;
revoke all on function abonman_private.check_match_capacity() from public, anon, authenticated;
revoke all on function abonman_private.promote_after_capacity_change()
  from public, anon, authenticated;

create trigger trg_check_match_capacity
  before update of players_per_side, gk_quota_enabled, gk_quota_count on public.matches
  for each row
  when (old.players_per_side is distinct from new.players_per_side
     or old.gk_quota_enabled is distinct from new.gk_quota_enabled
     or old.gk_quota_count is distinct from new.gk_quota_count)
  execute function abonman_private.check_match_capacity();

create trigger trg_promote_after_capacity_change
  after update of players_per_side, gk_quota_enabled, gk_quota_count on public.matches
  for each row
  when (old.players_per_side is distinct from new.players_per_side
     or old.gk_quota_enabled is distinct from new.gk_quota_enabled
     or old.gk_quota_count is distinct from new.gk_quota_count)
  execute function abonman_private.promote_after_capacity_change();

-- 3. Waitlist position as a PostgREST computed field ----------------------------
-- Select it with match_registrations(*,waitlist_position). RLS of the caller applies.
create function public.waitlist_position(r public.match_registrations)
returns int language sql stable set search_path = '' as $$
  select case when r.status = 'waitlist' then (
    select count(*)::int from public.match_registrations w
     where w.match_id = r.match_id and w.status = 'waitlist' and w.queue_order <= r.queue_order
  ) end;
$$;
revoke all on function public.waitlist_position(public.match_registrations) from public, anon;
grant execute on function public.waitlist_position(public.match_registrations) to authenticated;
