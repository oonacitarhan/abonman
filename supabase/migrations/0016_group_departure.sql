-- A former player's match rows keep their original member ID. Only the private
-- mapping can reconnect that ID after a valid invitation. Deleting the account
-- or group also deletes the mapping.
create table abonman_private.departed_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  member_id uuid not null unique references public.group_members(id) on delete cascade,
  primary key (group_id, user_id)
);
revoke all on abonman_private.departed_members from public, anon, authenticated;

-- A client must not bypass confirmation or delete an owner's membership.
drop policy groups_delete_owner on public.groups;
alter policy group_members_delete_owner_or_guest_admin on public.group_members
  using (is_guest and public.is_group_admin(group_id));

create function public.rpc_leave_group(p_group_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  member public.group_members%rowtype;
  fixture record;
begin
  if uid is null or not public.is_group_member(p_group_id) then
    raise exception 'Bu gruba üye değilsin.';
  end if;
  -- Serialize departures with admission and deletion. Lock open matches in
  -- deterministic order before reading the roster, just like the signup RPCs.
  perform 1 from public.groups where id = p_group_id for no key update;
  perform 1 from public.matches
   where group_id = p_group_id and status not in ('completed', 'cancelled')
   order by id for update;
  select * into member from public.group_members
   where group_id = p_group_id and user_id = uid and merged_into_member_id is null
   for update;
  if not found then
    raise exception 'Bu gruba üye değilsin.';
  end if;
  if member.role = 'owner' then
    raise exception 'Ayrılmadan önce kuruculuğu başka bir üyeye devret.';
  end if;

  for fixture in
    select m.id, m.kickoff_at from public.matches m
    join public.match_registrations r on r.match_id = m.id and r.group_id = m.group_id
     where m.group_id = p_group_id and r.member_id = member.id
       and r.status in ('main', 'waitlist') and m.status not in ('completed', 'cancelled')
     order by m.id
  loop
    if fixture.kickoff_at <= now() then
      raise exception 'Başlamış bir maçta kaydın var. Maçın tamamlanmasını bekle veya yöneticiyle iletişime geç.';
    end if;
    -- Existing late/locked rules, goalkeeper quotas, promotion and activity log
    -- apply. Any failed cancellation rolls back the entire departure.
    perform public.rpc_cancel_registration(fixture.id);
  end loop;

  insert into abonman_private.departed_members(group_id, user_id, member_id)
    values (p_group_id, uid, member.id);
  update public.group_members set user_id = null, role = 'member'
    where group_id = p_group_id and id = member.id;
end;
$$;

create function public.rpc_delete_group(p_group_id uuid, p_confirm_name text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  current_name text;
begin
  if auth.uid() is null or not public.is_group_owner(p_group_id) then
    raise exception 'Grubu yalnızca kurucu silebilir.';
  end if;
  select name into current_name from public.groups where id = p_group_id for update;
  perform 1 from public.group_members
   where group_id = p_group_id and user_id = auth.uid() and role = 'owner'
     and merged_into_member_id is null for update;
  if not found then
    raise exception 'Grubu yalnızca kurucu silebilir.';
  end if;
  if current_name is null or trim(p_confirm_name) is distinct from trim(current_name) then
    raise exception 'Grup adı eşleşmiyor. Güncel grup adını kontrol et.';
  end if;
  delete from public.groups where id = p_group_id;
end;
$$;

revoke all on function public.rpc_leave_group(uuid) from public, anon;
revoke all on function public.rpc_delete_group(uuid,text) from public, anon;
grant execute on function public.rpc_leave_group(uuid) to authenticated;
grant execute on function public.rpc_delete_group(uuid,text) to authenticated;

-- Reject stale admin screens targeting a former player. Historical match
-- records and their ratings remain readable to the group.
create function abonman_private.require_active_player()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.group_members
   where id = new.member_id and group_id = new.group_id
     and (user_id is not null or is_guest) and merged_into_member_id is null
   for key share;
  if not found then
    raise exception 'Oyuncu artık grupta değil.';
  end if;
  return new;
end;
$$;
revoke all on function abonman_private.require_active_player() from public, anon, authenticated;
create trigger trg_validate_active_player
  before insert or update of member_id, status on public.match_registrations
  for each row when (new.status in ('main', 'waitlist'))
  execute function abonman_private.require_active_player();

create function abonman_private.guard_former_member_role()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.user_id is null and new.role <> 'member' then
    raise exception 'Oyuncu artık grupta değil.';
  end if;
  return new;
end;
$$;
revoke all on function abonman_private.guard_former_member_role() from public, anon, authenticated;
create trigger trg_require_account_for_role before update of role on public.group_members
  for each row execute function abonman_private.guard_former_member_role();

-- Preserve 0013 admission rules, including the original no-code bootstrap only.
CREATE OR REPLACE FUNCTION public.rpc_bootstrap_or_join_group(
  p_invite_code text DEFAULT NULL,
  p_display_name text DEFAULT NULL,
  p_username text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_email text;
  v_clean_username text;
  v_clean_name text;
  v_clean_code text;
  v_group public.groups%ROWTYPE;
  v_existing_member public.group_members%ROWTYPE;
  v_new_member_id uuid;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  -- Prevent race condition on simultaneous first-user signups
  PERFORM pg_advisory_xact_lock(hashtext('abonman_group_bootstrap'));

  SELECT u.email INTO v_email
  FROM auth.users u
  WHERE u.id = v_uid;

  v_clean_username := NULLIF(lower(trim(COALESCE(p_username, ''))), '');
  IF v_clean_username IS NOT NULL THEN
    IF v_clean_username !~ '^[a-z0-9._-]{3,32}$' THEN
      RAISE EXCEPTION 'Kullanıcı adı 3-32 karakter olmalı ve sadece küçük harf, rakam, nokta, tire veya alt çizgi içermelidir.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE lower(p.username) = v_clean_username
        AND p.id <> v_uid
    ) THEN
      RAISE EXCEPTION 'Bu kullanıcı adı zaten alınmış.';
    END IF;
  END IF;

  v_clean_name := COALESCE(
    NULLIF(trim(COALESCE(p_display_name, '')), ''),
    (SELECT NULLIF(trim(p.display_name), '') FROM public.profiles p WHERE p.id = v_uid),
    NULLIF(split_part(COALESCE(v_email, ''), '@', 1), ''),
    'Oyuncu'
  );

  INSERT INTO public.profiles (id, display_name, username)
  VALUES (v_uid, v_clean_name, v_clean_username)
  ON CONFLICT (id) DO UPDATE
    SET display_name = COALESCE(NULLIF(trim(COALESCE(p_display_name, '')), ''), public.profiles.display_name),
        username = COALESCE(v_clean_username, public.profiles.username),
        updated_at = now();

  v_clean_code := NULLIF(upper(trim(COALESCE(p_invite_code, ''))), '');

  -- Check if ANY group already exists
  IF v_clean_code IS NULL AND NOT EXISTS (SELECT 1 FROM public.groups) THEN
    INSERT INTO public.groups (name, slug, signups_enabled)
    VALUES ('Abonman', 'abonman', true)
    RETURNING * INTO v_group;

    INSERT INTO public.group_members (group_id, user_id, is_guest, role)
    VALUES (v_group.id, v_uid, false, 'owner')
    RETURNING id INTO v_new_member_id;

    RETURN jsonb_build_object(
      'status', 'bootstrapped_owner',
      'group_id', v_group.id,
      'group_name', v_group.name,
      'invite_code', v_group.invite_code,
      'member_id', v_new_member_id,
      'role', 'owner'
    );
  END IF;

  -- If user is already an active member of a matching group (or any group when no code passed)
  IF v_clean_code IS NOT NULL THEN
    SELECT * INTO v_group
    FROM public.groups g
    WHERE upper(g.invite_code) = v_clean_code
    LIMIT 1 FOR SHARE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Geçersiz davet kodu.';
    END IF;

    SELECT * INTO v_existing_member
    FROM public.group_members gm
    WHERE gm.group_id = v_group.id
      AND gm.user_id = v_uid
      AND gm.merged_into_member_id IS NULL
    LIMIT 1;

    IF FOUND THEN
      RETURN jsonb_build_object(
        'status', 'already_member',
        'group_id', v_group.id,
        'group_name', v_group.name,
        'member_id', v_existing_member.id,
        'role', v_existing_member.role
      );
    END IF;

    IF NOT v_group.signups_enabled THEN
      RAISE EXCEPTION 'Bu gruba yeni üye alımı şu an kapalı.';
    END IF;

    -- Only an enabled, current invitation permits a returning player to
    -- reclaim the same match history. Administrative roles never carry over.
    DELETE FROM abonman_private.departed_members
    WHERE group_id = v_group.id AND user_id = v_uid
    RETURNING member_id INTO v_new_member_id;

    IF FOUND THEN
      UPDATE public.group_members
      SET user_id = v_uid, role = 'member', joined_at = now()
      WHERE group_id = v_group.id AND id = v_new_member_id
        AND user_id IS NULL AND NOT is_guest AND merged_into_member_id IS NULL;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Üyelik geri yüklenemedi. Grup yöneticisiyle iletişime geç.';
      END IF;
    ELSE
      INSERT INTO public.group_members (group_id, user_id, is_guest, role)
      VALUES (v_group.id, v_uid, false, 'member')
      RETURNING id INTO v_new_member_id;
    END IF;

    RETURN jsonb_build_object(
      'status', 'joined_member',
      'group_id', v_group.id,
      'group_name', v_group.name,
      'member_id', v_new_member_id,
      'role', 'member'
    );
  END IF;

  -- No invite code supplied, check if already a member of an existing group
  SELECT gm.* INTO v_existing_member
  FROM public.group_members gm
  WHERE gm.user_id = v_uid
    AND gm.merged_into_member_id IS NULL
  ORDER BY gm.joined_at ASC
  LIMIT 1;

  IF FOUND THEN
    SELECT * INTO v_group FROM public.groups WHERE id = v_existing_member.group_id;
    RETURN jsonb_build_object(
      'status', 'already_member',
      'group_id', v_group.id,
      'group_name', v_group.name,
      'member_id', v_existing_member.id,
      'role', v_existing_member.role
    );
  END IF;

  RAISE EXCEPTION 'Gruba katılmak için geçerli bir davet bağlantısı veya davet kodu gerekiyor.';
END;
$$;

-- As in 0014, restricted to current players and guests.
-- Take the last three appearances first. A pending ballot must not pull an
-- older performance into the average or reveal scores before voting closes.
create or replace function public.rpc_get_roster_form(p_group_id uuid)
returns table (
  member_id uuid, is_guest boolean, role text, display_name text, username text,
  avatar_url text, shirt_number integer, positions text[],
  recent_form text[], avg_rating numeric
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_group_member(p_group_id) then
    raise exception 'Bu gruba üye değilsiniz.';
  end if;

  return query
  with appearances as (
    select r.member_id as player, m.id as fixture,
      row_number() over (
        partition by r.member_id order by m.kickoff_at desc, m.id
      ) as recency,
      case
        when m.score_a is null or m.score_b is null or r.team is null then '—'
        when m.score_a = m.score_b then 'B'
        when (r.team = 'A') = (m.score_a > m.score_b) then 'G'
        else 'M'
      end as result
    from public.matches m
    join public.match_registrations r on r.match_id = m.id and r.group_id = m.group_id
    where m.group_id = p_group_id and m.status = 'completed' and r.status = 'main'
  ), last_three as materialized (
    select * from appearances where recency <= 3
  ), per_match as (
    select a.player, a.fixture,
      avg(case when v.attributes is null then v.score / 2
        else ((v.attributes ->> 'pace')::numeric + (v.attributes ->> 'shooting')::numeric
            + (v.attributes ->> 'passing')::numeric + (v.attributes ->> 'defending')::numeric
            + (v.attributes ->> 'physical')::numeric + (v.attributes ->> 'goalkeeping')::numeric) / 6
        end) as stars
    from last_three a
    join abonman_private.revealed_match_ratings v
      on v.group_id = p_group_id and v.match_id = a.fixture and v.target_member_id = a.player
    group by a.player, a.fixture
  ), form as (
    select a.player, array_agg(a.result order by a.recency desc) as results,
           round(avg(p.stars), 2) as average
    from last_three a
    left join per_match p on p.player = a.player and p.fixture = a.fixture
    group by a.player
  )
  select gm.id, gm.is_guest, gm.role, coalesce(pr.display_name, gm.guest_name, 'Oyuncu'),
         pr.username, pr.avatar_url, pr.shirt_number,
         coalesce(pr.positions, array[coalesce(gm.guest_position, 'ORT')]),
         coalesce(f.results, array[]::text[]), f.average
  from public.group_members gm
  left join public.profiles pr on pr.id = gm.user_id
  left join form f on f.player = gm.id
  where gm.group_id = p_group_id and gm.merged_into_member_id is null
    and (gm.user_id is not null or gm.is_guest);
end;
$$;
