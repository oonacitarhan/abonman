-- Existing players keep their profile. Only newly created accounts need setup.
alter table public.profiles add column player_setup_complete boolean not null default true;
alter table public.profiles alter column player_setup_complete set default false;

-- Preserve the first season and its matches, changing only the generated label.
update public.seasons s set name = 'İlk sezon'
from public.groups g
where g.id = s.group_id and g.created_at = s.created_at
  and s.end_date is null and s.name = to_char(s.start_date,'YYYY') || ' Sezonu';

-- Group creation is independent of season planning. Preserve the RPC signatures and grants.
create or replace function public.rpc_create_group(p_name text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  gid uuid;
  mid uuid;
begin
  if uid is null then raise exception 'Önce giriş yap.'; end if;
  if coalesce(length(trim(p_name)),0) not between 2 and 48 then
    raise exception 'Grup adı 2–48 karakter olmalı.';
  end if;
  insert into public.groups(name,slug) values(trim(p_name),gen_random_uuid()::text)
    returning id into gid;
  insert into public.group_members(group_id,user_id,role) values(gid,uid,'owner')
    returning id into mid;
  return jsonb_build_object('group_id',gid,'member_id',mid,'role','owner','status','bootstrapped_owner');
end;
$$;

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
  IF NOT EXISTS (SELECT 1 FROM public.groups) THEN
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
    LIMIT 1;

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

    INSERT INTO public.group_members (group_id, user_id, is_guest, role)
    VALUES (v_group.id, v_uid, false, 'member')
    RETURNING id INTO v_new_member_id;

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

-- Include both local calendar dates, regardless of the server or device timezone.
-- An active season breaks ties only when the match falls within its dates.
create function abonman_private.season_for(p_group uuid, p_kickoff timestamptz)
returns uuid language sql stable set search_path = '' as $$
  select id from public.seasons
  where group_id = p_group
    and start_date <= (p_kickoff at time zone 'Europe/Istanbul')::date
    and (end_date is null or end_date >= (p_kickoff at time zone 'Europe/Istanbul')::date)
  order by is_active desc, start_date desc, id
  limit 1;
$$;
revoke all on function abonman_private.season_for(uuid, timestamptz) from public, anon, authenticated;

create function abonman_private.set_match_season()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.season_id := abonman_private.season_for(new.group_id, new.kickoff_at);
  return new;
end;
$$;
revoke all on function abonman_private.set_match_season() from public, anon, authenticated;

-- Deleting a season also fires this trigger via the foreign key's ON DELETE SET NULL.
create trigger trg_matches_set_season
  before insert or update of group_id, kickoff_at, season_id on public.matches
  for each row execute function abonman_private.set_match_season();

create function abonman_private.refresh_match_seasons()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if new.group_id <> old.group_id then
      raise exception 'Sezon başka bir gruba taşınamaz.';
    end if;
    if (new.start_date, new.end_date, new.is_active) is not distinct from
        (old.start_date, old.end_date, old.is_active) then
      return new;
    end if;
  end if;
  -- Re-evaluate historical results as well as future fixtures. Write only changed rows.
  update public.matches m
    set season_id = abonman_private.season_for(m.group_id, m.kickoff_at)
    where m.group_id = new.group_id
      and m.season_id is distinct from abonman_private.season_for(m.group_id, m.kickoff_at);
  return new;
end;
$$;
revoke all on function abonman_private.refresh_match_seasons() from public, anon, authenticated;
create trigger trg_seasons_refresh_matches
  after insert or update of group_id, start_date, end_date, is_active on public.seasons
  for each row execute function abonman_private.refresh_match_seasons();
