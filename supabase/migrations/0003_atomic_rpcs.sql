-- ============================================================================
-- 0003_atomic_rpcs.sql
-- Pre-auth helpers, group bootstrap/join, role/invite management, guest merge,
-- and race-condition-proof atomic FIFO match queue RPCs
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. rpc_check_group_status (anon + authenticated)
-- Lets landing/auth/invite screens detect first-time Owner bootstrap vs invite join
-- without exposing invite_code or private tables.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_check_group_status(p_invite_code text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_group public.groups%ROWTYPE;
  v_any_group public.groups%ROWTYPE;
  v_clean_code text;
BEGIN
  SELECT * INTO v_any_group
  FROM public.groups
  ORDER BY created_at ASC
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'has_group', false,
      'requires_bootstrap', true,
      'invite_valid', false,
      'signups_enabled', true,
      'group', null
    );
  END IF;

  v_clean_code := NULLIF(upper(trim(COALESCE(p_invite_code, ''))), '');

  IF v_clean_code IS NOT NULL THEN
    SELECT * INTO v_group
    FROM public.groups g
    WHERE upper(g.invite_code) = v_clean_code
    LIMIT 1;

    IF NOT FOUND THEN
      RETURN jsonb_build_object(
        'has_group', true,
        'requires_bootstrap', false,
        'invite_valid', false,
        'signups_enabled', false,
        'group', null
      );
    END IF;

    RETURN jsonb_build_object(
      'has_group', true,
      'requires_bootstrap', false,
      'invite_valid', true,
      'signups_enabled', v_group.signups_enabled,
      'group', jsonb_build_object(
        'id', v_group.id,
        'name', v_group.name,
        'slug', v_group.slug,
        'emblem_url', v_group.emblem_url
      )
    );
  END IF;

  RETURN jsonb_build_object(
    'has_group', true,
    'requires_bootstrap', false,
    'invite_valid', null,
    'signups_enabled', v_any_group.signups_enabled,
    'group', jsonb_build_object(
      'id', v_any_group.id,
      'name', v_any_group.name,
      'slug', v_any_group.slug,
      'emblem_url', v_any_group.emblem_url
    )
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 2. rpc_resolve_login_email (anon + authenticated)
-- Supports Username OR Email login without exposing profiles/users broadly.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_resolve_login_email(p_identifier text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_clean text;
  v_email text;
BEGIN
  v_clean := lower(trim(COALESCE(p_identifier, '')));
  IF v_clean = '' THEN
    RETURN NULL;
  END IF;

  IF position('@' IN v_clean) > 0 THEN
    RETURN v_clean;
  END IF;

  SELECT u.email INTO v_email
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  WHERE lower(p.username) = v_clean
  LIMIT 1;

  RETURN v_email;
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. rpc_get_match_og_preview (anon + authenticated)
-- Safe non-PII summary for dynamic WhatsApp OpenGraph preview images
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_get_match_og_preview(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_group_name text;
  v_venue_name text;
  v_mvp_name text;
  v_main_count integer;
  v_waitlist_count integer;
BEGIN
  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT name INTO v_group_name FROM public.groups WHERE id = v_match.group_id;
  SELECT name INTO v_venue_name FROM public.venues WHERE id = v_match.venue_id;
  IF v_match.mvp_member_id IS NOT NULL THEN
    v_mvp_name := public.member_display_name(v_match.mvp_member_id);
  END IF;

  SELECT
    count(*) FILTER (WHERE status = 'main'),
    count(*) FILTER (WHERE status = 'waitlist')
  INTO v_main_count, v_waitlist_count
  FROM public.match_registrations
  WHERE match_id = p_match_id;

  RETURN jsonb_build_object(
    'match_id', v_match.id,
    'group_name', v_group_name,
    'title', v_match.title,
    'kickoff_at', v_match.kickoff_at,
    'venue_name', v_venue_name,
    'players_per_side', v_match.players_per_side,
    'capacity', v_match.players_per_side * 2,
    'main_count', COALESCE(v_main_count, 0),
    'waitlist_count', COALESCE(v_waitlist_count, 0),
    'status', v_match.status,
    'team_a_name', v_match.team_a_name,
    'team_a_color', v_match.team_a_color,
    'team_b_name', v_match.team_b_name,
    'team_b_color', v_match.team_b_color,
    'score_a', v_match.score_a,
    'score_b', v_match.score_b,
    'mvp_display_name', v_mvp_name
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. rpc_bootstrap_or_join_group (authenticated)
-- Creates default "Abonman" group + season & assigns first user as Owner,
-- OR validates invite_code + signups_enabled and joins user as Member.
-- ----------------------------------------------------------------------------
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
  v_season_name text;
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

    v_season_name := to_char(CURRENT_DATE, 'YYYY') || ' Sezonu';
    INSERT INTO public.seasons (group_id, name, start_date, is_active)
    VALUES (v_group.id, v_season_name, CURRENT_DATE, true);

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

-- ----------------------------------------------------------------------------
-- 5. rpc_regenerate_invite_code & rpc_set_member_role (authenticated)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_regenerate_invite_code(p_group_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_new_code text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Davet kodunu yenilemek için yönetici yetkisi gerekir.';
  END IF;

  v_new_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));

  UPDATE public.groups
  SET invite_code = v_new_code,
      updated_at = now()
  WHERE id = p_group_id;

  RETURN v_new_code;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_set_member_role(
  p_member_id uuid,
  p_role text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_target public.group_members%ROWTYPE;
  v_actor public.group_members%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_role NOT IN ('owner', 'admin', 'member') THEN
    RAISE EXCEPTION 'Geçersiz rol seçimi.';
  END IF;

  SELECT * INTO v_target
  FROM public.group_members
  WHERE id = p_member_id
  FOR UPDATE;

  IF NOT FOUND OR v_target.merged_into_member_id IS NOT NULL THEN
    RAISE EXCEPTION 'Üye bulunamadı.';
  END IF;

  IF v_target.is_guest THEN
    RAISE EXCEPTION 'Misafir oyunculara yönetici yetkisi verilemez.';
  END IF;

  SELECT * INTO v_actor
  FROM public.group_members
  WHERE group_id = v_target.group_id
    AND user_id = auth.uid()
    AND merged_into_member_id IS NULL
  FOR UPDATE;

  IF NOT FOUND OR v_actor.role <> 'owner' THEN
    RAISE EXCEPTION 'Rol değişikliği yalnızca Grup Kurucusu tarafından yapılabilir.';
  END IF;

  IF v_target.id = v_actor.id AND p_role <> 'owner' THEN
    RAISE EXCEPTION 'Kurucu kendi yetkisini doğrudan kaldıramaz; önce başka bir üyeye kuruculuğu devredin.';
  END IF;

  IF p_role = 'owner' AND v_target.id <> v_actor.id THEN
    -- Transfer ownership cleanly
    UPDATE public.group_members SET role = 'admin' WHERE id = v_actor.id;
    UPDATE public.group_members SET role = 'owner' WHERE id = v_target.id;
  ELSE
    UPDATE public.group_members SET role = p_role WHERE id = v_target.id;
  END IF;

  RETURN jsonb_build_object(
    'member_id', v_target.id,
    'group_id', v_target.group_id,
    'role', p_role
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. rpc_join_match (atomic FOR UPDATE FIFO queue)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_join_match(
  p_match_id uuid,
  p_slot_type text DEFAULT 'outfield',
  p_target_member_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_actor public.group_members%ROWTYPE;
  v_target public.group_members%ROWTYPE;
  v_is_admin boolean;
  v_existing public.match_registrations%ROWTYPE;
  v_has_existing boolean := false;
  v_total_cap integer;
  v_gk_cap integer;
  v_outfield_cap integer;
  v_main_total integer;
  v_main_gk integer;
  v_main_outfield integer;
  v_fits_main boolean;
  v_new_status text;
  v_queue_order bigint;
  v_reg_id uuid;
  v_waitlist_pos integer;
  v_waitlist_count integer;
  v_actor_name text;
  v_target_name text;
  v_message text;
  v_event_type text;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_slot_type NOT IN ('outfield', 'gk') THEN
    RAISE EXCEPTION 'Geçersiz mevki tipi.';
  END IF;

  -- Lock match row to serialize all concurrent joins/cancels for this match
  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  SELECT * INTO v_actor
  FROM public.group_members
  WHERE group_id = v_match.group_id
    AND user_id = v_uid
    AND merged_into_member_id IS NULL
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  v_is_admin := v_actor.role IN ('owner', 'admin');

  IF p_target_member_id IS NOT NULL AND p_target_member_id <> v_actor.id THEN
    IF NOT v_is_admin THEN
      RAISE EXCEPTION 'Başka bir oyuncuyu eklemek için yönetici yetkisi gerekir.';
    END IF;
    SELECT * INTO v_target
    FROM public.group_members
    WHERE id = p_target_member_id
      AND group_id = v_match.group_id
      AND merged_into_member_id IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Hedef oyuncu bu grupta bulunamadı.';
    END IF;
  ELSE
    v_target := v_actor;
  END IF;

  IF v_match.status IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'Tamamlanan veya iptal edilen maça katılım yapılamaz.';
  END IF;

  IF NOT v_is_admin THEN
    IF v_match.status IN ('locked', 'teams_ready') THEN
      RAISE EXCEPTION 'Bu maçın kadrosu kilitlendi.';
    END IF;
    IF v_match.signup_opens_at > now() THEN
      RAISE EXCEPTION 'Maç kaydı henüz açılmadı.';
    END IF;
  END IF;

  -- Auto-transition scheduled -> open once signup_opens_at has passed
  IF v_match.status = 'scheduled' AND v_match.signup_opens_at <= now() THEN
    UPDATE public.matches SET status = 'open', updated_at = now() WHERE id = v_match.id;
    v_match.status := 'open';
  END IF;

  SELECT * INTO v_existing
  FROM public.match_registrations
  WHERE match_id = p_match_id
    AND member_id = v_target.id;
  v_has_existing := FOUND;

  -- Compute current main counts
  v_total_cap := v_match.players_per_side * 2;

  SELECT
    count(*) FILTER (WHERE status = 'main'),
    count(*) FILTER (WHERE status = 'main' AND slot_type = 'gk'),
    count(*) FILTER (WHERE status = 'main' AND slot_type = 'outfield')
  INTO v_main_total, v_main_gk, v_main_outfield
  FROM public.match_registrations
  WHERE match_id = p_match_id;

  -- Already registered in main
  IF v_has_existing AND v_existing.status = 'main' THEN
    IF v_existing.slot_type = p_slot_type THEN
      SELECT count(*) INTO v_waitlist_count
      FROM public.match_registrations
      WHERE match_id = p_match_id AND status = 'waitlist';

      RETURN jsonb_build_object(
        'registration_id', v_existing.id,
        'match_id', p_match_id,
        'member_id', v_target.id,
        'status', 'main',
        'slot_type', v_existing.slot_type,
        'queue_order', v_existing.queue_order,
        'waitlist_position', null,
        'main_count', v_main_total,
        'waitlist_count', v_waitlist_count,
        'capacity', v_total_cap,
        'already_registered', true
      );
    END IF;

    IF NOT v_match.gk_quota_enabled THEN
      UPDATE public.match_registrations
      SET slot_type = p_slot_type
      WHERE id = v_existing.id;

      SELECT count(*) INTO v_waitlist_count
      FROM public.match_registrations
      WHERE match_id = p_match_id AND status = 'waitlist';

      RETURN jsonb_build_object(
        'registration_id', v_existing.id,
        'match_id', p_match_id,
        'member_id', v_target.id,
        'status', 'main',
        'slot_type', p_slot_type,
        'queue_order', v_existing.queue_order,
        'waitlist_position', null,
        'main_count', v_main_total,
        'waitlist_count', v_waitlist_count,
        'capacity', v_total_cap,
        'already_registered', true
      );
    ELSE
      v_gk_cap := LEAST(v_match.gk_quota_count, v_total_cap);
      v_outfield_cap := v_total_cap - v_gk_cap;
      IF p_slot_type = 'gk' AND v_main_gk >= v_gk_cap THEN
        RAISE EXCEPTION 'Kaleci kontenjanı dolu.';
      END IF;
      IF p_slot_type = 'outfield' AND v_main_outfield >= v_outfield_cap THEN
        RAISE EXCEPTION 'Saha oyuncusu kontenjanı dolu.';
      END IF;

      UPDATE public.match_registrations
      SET slot_type = p_slot_type
      WHERE id = v_existing.id;

      SELECT count(*) INTO v_waitlist_count
      FROM public.match_registrations
      WHERE match_id = p_match_id AND status = 'waitlist';

      RETURN jsonb_build_object(
        'registration_id', v_existing.id,
        'match_id', p_match_id,
        'member_id', v_target.id,
        'status', 'main',
        'slot_type', p_slot_type,
        'queue_order', v_existing.queue_order,
        'waitlist_position', null,
        'main_count', v_main_total,
        'waitlist_count', v_waitlist_count,
        'capacity', v_total_cap,
        'already_registered', true
      );
    END IF;
  END IF;

  -- Already on waitlist with same slot_type -> idempotent return
  IF v_has_existing AND v_existing.status = 'waitlist' AND v_existing.slot_type = p_slot_type THEN
    SELECT count(*) INTO v_waitlist_pos
    FROM public.match_registrations
    WHERE match_id = p_match_id
      AND status = 'waitlist'
      AND queue_order <= v_existing.queue_order;

    SELECT count(*) INTO v_waitlist_count
    FROM public.match_registrations
    WHERE match_id = p_match_id AND status = 'waitlist';

    RETURN jsonb_build_object(
      'registration_id', v_existing.id,
      'match_id', p_match_id,
      'member_id', v_target.id,
      'status', 'waitlist',
      'slot_type', v_existing.slot_type,
      'queue_order', v_existing.queue_order,
      'waitlist_position', v_waitlist_pos,
      'main_count', v_main_total,
      'waitlist_count', v_waitlist_count,
      'capacity', v_total_cap,
      'already_registered', true
    );
  END IF;

  -- Evaluate capacity
  IF v_match.gk_quota_enabled THEN
    v_gk_cap := LEAST(v_match.gk_quota_count, v_total_cap);
    v_outfield_cap := v_total_cap - v_gk_cap;
    IF p_slot_type = 'gk' THEN
      v_fits_main := (v_main_gk < v_gk_cap) AND (v_main_total < v_total_cap);
    ELSE
      v_fits_main := (v_main_outfield < v_outfield_cap) AND (v_main_total < v_total_cap);
    END IF;
  ELSE
    v_fits_main := (v_main_total < v_total_cap);
  END IF;

  v_new_status := CASE WHEN v_fits_main THEN 'main' ELSE 'waitlist' END;

  -- Preserve queue_order ONLY if switching slot_type while already waitlisted; otherwise allocate new monotonic order
  IF v_has_existing AND v_existing.status = 'waitlist' THEN
    v_queue_order := v_existing.queue_order;
  ELSE
    v_queue_order := nextval('public.match_registrations_queue_order_seq');
  END IF;

  INSERT INTO public.match_registrations (
    group_id,
    match_id,
    member_id,
    status,
    slot_type,
    queue_order,
    team,
    pitch_x,
    pitch_y,
    joined_at,
    cancelled_at,
    is_late_cancel,
    promoted_at
  )
  VALUES (
    v_match.group_id,
    p_match_id,
    v_target.id,
    v_new_status,
    p_slot_type,
    v_queue_order,
    NULL,
    NULL,
    NULL,
    now(),
    NULL,
    false,
    NULL
  )
  ON CONFLICT (match_id, member_id) DO UPDATE
    SET status = EXCLUDED.status,
        slot_type = EXCLUDED.slot_type,
        queue_order = EXCLUDED.queue_order,
        team = NULL,
        pitch_x = NULL,
        pitch_y = NULL,
        joined_at = now(),
        cancelled_at = NULL,
        is_late_cancel = false,
        promoted_at = NULL
  RETURNING id INTO v_reg_id;

  SELECT
    count(*) FILTER (WHERE status = 'main'),
    count(*) FILTER (WHERE status = 'waitlist')
  INTO v_main_total, v_waitlist_count
  FROM public.match_registrations
  WHERE match_id = p_match_id;

  IF v_new_status = 'waitlist' THEN
    SELECT count(*) INTO v_waitlist_pos
    FROM public.match_registrations
    WHERE match_id = p_match_id
      AND status = 'waitlist'
      AND queue_order <= v_queue_order;
  ELSE
    v_waitlist_pos := NULL;
  END IF;

  v_actor_name := public.member_display_name(v_actor.id);
  v_target_name := public.member_display_name(v_target.id);

  IF v_target.id <> v_actor.id THEN
    v_event_type := 'admin_added';
    v_message := format(
      '%s, %s oyuncusunu %s ekledi.',
      v_actor_name,
      v_target_name,
      CASE
        WHEN v_new_status = 'main' THEN CASE WHEN p_slot_type = 'gk' THEN 'Asil Kadroya (Kaleci)' ELSE 'Asil Kadroya' END
        ELSE format('Yedek #%s sırasına', v_waitlist_pos)
      END
    );
  ELSIF v_new_status = 'main' THEN
    v_event_type := 'joined_main';
    v_message := format(
      '%s%s Asil Kadroya katıldı.',
      v_target_name,
      CASE WHEN p_slot_type = 'gk' THEN ' (Kaleci)' ELSE '' END
    );
  ELSE
    v_event_type := 'joined_waitlist';
    v_message := format(
      '%s%s Yedek #%s sırasına yazıldı.',
      v_target_name,
      CASE WHEN p_slot_type = 'gk' THEN ' (Kaleci)' ELSE '' END,
      v_waitlist_pos
    );
  END IF;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id,
    v_match.group_id,
    v_actor.id,
    v_target.id,
    v_event_type,
    v_message,
    jsonb_build_object(
      'status', v_new_status,
      'slot_type', p_slot_type,
      'waitlist_position', v_waitlist_pos
    )
  );

  RETURN jsonb_build_object(
    'registration_id', v_reg_id,
    'match_id', p_match_id,
    'member_id', v_target.id,
    'status', v_new_status,
    'slot_type', p_slot_type,
    'queue_order', v_queue_order,
    'waitlist_position', v_waitlist_pos,
    'main_count', v_main_total,
    'waitlist_count', v_waitlist_count,
    'capacity', v_total_cap,
    'already_registered', false
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. rpc_cancel_registration (atomic FOR UPDATE cancel + Yedek #1 auto-promotion)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_cancel_registration(
  p_match_id uuid,
  p_target_member_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_group_settings jsonb;
  v_actor public.group_members%ROWTYPE;
  v_target public.group_members%ROWTYPE;
  v_is_admin boolean;
  v_reg public.match_registrations%ROWTYPE;
  v_late_hours numeric;
  v_lock_cancel boolean;
  v_was_main boolean;
  v_is_late_cancel boolean := false;
  v_freed_slot_type text;
  v_freed_team text;
  v_promoted public.match_registrations%ROWTYPE;
  v_promoted_member_id uuid := NULL;
  v_promoted_user_id uuid := NULL;
  v_promoted_name text := NULL;
  v_actor_name text;
  v_target_name text;
  v_message text;
  v_event_type text;
  v_waitlist_remaining integer;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  -- Lock match row for atomic swap
  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  SELECT settings INTO v_group_settings
  FROM public.groups
  WHERE id = v_match.group_id;

  SELECT * INTO v_actor
  FROM public.group_members
  WHERE group_id = v_match.group_id
    AND user_id = v_uid
    AND merged_into_member_id IS NULL
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  v_is_admin := v_actor.role IN ('owner', 'admin');

  IF p_target_member_id IS NOT NULL AND p_target_member_id <> v_actor.id THEN
    IF NOT v_is_admin THEN
      RAISE EXCEPTION 'Başka bir oyuncuyu çıkarmak için yönetici yetkisi gerekir.';
    END IF;
    SELECT * INTO v_target
    FROM public.group_members
    WHERE id = p_target_member_id
      AND group_id = v_match.group_id
      AND merged_into_member_id IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Hedef oyuncu bulunamadı.';
    END IF;
  ELSE
    v_target := v_actor;
  END IF;

  IF v_match.status IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'Tamamlanan veya iptal edilen maçta değişiklik yapılamaz.';
  END IF;

  IF v_match.status = 'locked' AND NOT v_is_admin THEN
    RAISE EXCEPTION 'Bu maçın kadrosu kilitlendi. İptal için yöneticiyle iletişime geçin.';
  END IF;

  SELECT * INTO v_reg
  FROM public.match_registrations
  WHERE match_id = p_match_id
    AND member_id = v_target.id
  FOR UPDATE;

  IF NOT FOUND OR v_reg.status NOT IN ('main', 'waitlist') THEN
    RAISE EXCEPTION 'Aktif bir maç kaydı bulunamadı.';
  END IF;

  v_was_main := (v_reg.status = 'main');
  v_freed_slot_type := v_reg.slot_type;
  v_freed_team := v_reg.team;

  v_late_hours := COALESCE((v_group_settings ->> 'late_cancel_hours')::numeric, 3);
  v_lock_cancel := COALESCE((v_group_settings ->> 'lock_cancel_inside_threshold')::boolean, false);

  IF v_was_main AND v_match.kickoff_at > now() AND (v_match.kickoff_at - now()) < make_interval(secs => (v_late_hours * 3600)::double precision) THEN
    v_is_late_cancel := true;
  END IF;

  IF v_is_late_cancel AND v_lock_cancel AND NOT v_is_admin THEN
    RAISE EXCEPTION 'Maça % saatten az kaldığı için kendi kaydınızı iptal edemezsiniz. Lütfen yöneticiyle iletişime geçin.', v_late_hours;
  END IF;

  UPDATE public.match_registrations
  SET status = 'cancelled',
      cancelled_at = now(),
      is_late_cancel = v_is_late_cancel,
      team = NULL,
      pitch_x = NULL,
      pitch_y = NULL
  WHERE id = v_reg.id;

  v_actor_name := public.member_display_name(v_actor.id);
  v_target_name := public.member_display_name(v_target.id);

  -- Atomically promote lowest queue_order compatible waitlist member if a main slot opened
  IF v_was_main THEN
    SELECT * INTO v_promoted
    FROM public.match_registrations
    WHERE match_id = p_match_id
      AND status = 'waitlist'
      AND (NOT v_match.gk_quota_enabled OR slot_type = v_freed_slot_type)
    ORDER BY queue_order ASC
    LIMIT 1
    FOR UPDATE;

    IF FOUND THEN
      v_promoted_member_id := v_promoted.member_id;

      UPDATE public.match_registrations
      SET status = 'main',
          promoted_at = now(),
          team = CASE WHEN v_match.status = 'teams_ready' THEN v_freed_team ELSE NULL END
      WHERE id = v_promoted.id;

      SELECT user_id INTO v_promoted_user_id
      FROM public.group_members
      WHERE id = v_promoted_member_id;

      v_promoted_name := public.member_display_name(v_promoted_member_id);
      v_event_type := 'promoted';

      IF v_target.id <> v_actor.id THEN
        v_message := format(
          '%s, %s oyuncusunu çıkardı → %s (Yedek #1) Asil Kadroya geçti.',
          v_actor_name,
          v_target_name,
          v_promoted_name
        );
      ELSIF v_is_late_cancel THEN
        v_message := format(
          '%s son dakika iptal etti → %s (Yedek #1) Asil Kadroya geçti.',
          v_target_name,
          v_promoted_name
        );
      ELSE
        v_message := format(
          '%s iptal etti → %s (Yedek #1) Asil Kadroya geçti.',
          v_target_name,
          v_promoted_name
        );
      END IF;
    ELSE
      IF v_target.id <> v_actor.id THEN
        v_event_type := 'admin_removed';
        v_message := format('%s, %s oyuncusunu kadrodan çıkardı.', v_actor_name, v_target_name);
      ELSIF v_is_late_cancel THEN
        v_event_type := 'late_cancelled';
        v_message := format('%s son dakika iptal etti.', v_target_name);
      ELSE
        v_event_type := 'cancelled';
        v_message := format('%s kadrodan ayrıldı.', v_target_name);
      END IF;
    END IF;
  ELSE
    IF v_target.id <> v_actor.id THEN
      v_event_type := 'admin_removed';
      v_message := format('%s, %s oyuncusunu yedek sırasından çıkardı.', v_actor_name, v_target_name);
    ELSE
      v_event_type := 'cancelled';
      v_message := format('%s yedek sırasından ayrıldı.', v_target_name);
    END IF;
  END IF;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id,
    v_match.group_id,
    v_actor.id,
    COALESCE(v_promoted_member_id, v_target.id),
    v_event_type,
    v_message,
    jsonb_build_object(
      'cancelled_member_id', v_target.id,
      'was_main', v_was_main,
      'is_late_cancel', v_is_late_cancel,
      'promoted_member_id', v_promoted_member_id
    )
  );

  SELECT count(*) INTO v_waitlist_remaining
  FROM public.match_registrations
  WHERE match_id = p_match_id AND status = 'waitlist';

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'cancelled_member_id', v_target.id,
    'was_main', v_was_main,
    'is_late_cancel', v_is_late_cancel,
    'promoted_member_id', v_promoted_member_id,
    'promoted_user_id', v_promoted_user_id,
    'promoted_display_name', v_promoted_name,
    'waitlist_remaining', v_waitlist_remaining,
    'message_tr', v_message
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. rpc_decline_match (marks 'declined'; if user was 'main', atomically promotes Yedek #1)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_decline_match(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_group_settings jsonb;
  v_actor public.group_members%ROWTYPE;
  v_is_admin boolean;
  v_reg public.match_registrations%ROWTYPE;
  v_late_hours numeric;
  v_lock_cancel boolean;
  v_was_main boolean := false;
  v_is_late_cancel boolean := false;
  v_freed_slot_type text;
  v_freed_team text;
  v_promoted public.match_registrations%ROWTYPE;
  v_promoted_member_id uuid := NULL;
  v_promoted_user_id uuid := NULL;
  v_promoted_name text := NULL;
  v_actor_name text;
  v_message text;
  v_event_type text := 'declined';
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF v_match.status IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'Tamamlanan veya iptal edilen maçta değişiklik yapılamaz.';
  END IF;

  SELECT settings INTO v_group_settings
  FROM public.groups
  WHERE id = v_match.group_id;

  SELECT * INTO v_actor
  FROM public.group_members
  WHERE group_id = v_match.group_id
    AND user_id = v_uid
    AND merged_into_member_id IS NULL
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  v_is_admin := v_actor.role IN ('owner', 'admin');

  SELECT * INTO v_reg
  FROM public.match_registrations
  WHERE match_id = p_match_id
    AND member_id = v_actor.id
  FOR UPDATE;

  IF FOUND AND v_reg.status = 'main' THEN
    IF v_match.status = 'locked' AND NOT v_is_admin THEN
      RAISE EXCEPTION 'Bu maçın kadrosu kilitlendi. İptal için yöneticiyle iletişime geçin.';
    END IF;

    v_was_main := true;
    v_freed_slot_type := v_reg.slot_type;
    v_freed_team := v_reg.team;

    v_late_hours := COALESCE((v_group_settings ->> 'late_cancel_hours')::numeric, 3);
    v_lock_cancel := COALESCE((v_group_settings ->> 'lock_cancel_inside_threshold')::boolean, false);

    IF v_match.kickoff_at > now() AND (v_match.kickoff_at - now()) < make_interval(secs => (v_late_hours * 3600)::double precision) THEN
      v_is_late_cancel := true;
    END IF;

    IF v_is_late_cancel AND v_lock_cancel AND NOT v_is_admin THEN
      RAISE EXCEPTION 'Maça % saatten az kaldığı için kendi kaydınızı iptal edemezsiniz. Lütfen yöneticiyle iletişime geçin.', v_late_hours;
    END IF;
  END IF;

  INSERT INTO public.match_registrations (
    group_id, match_id, member_id, status, slot_type, team, pitch_x, pitch_y, cancelled_at, is_late_cancel
  )
  VALUES (
    v_match.group_id, p_match_id, v_actor.id, 'declined', 'outfield', NULL, NULL, NULL,
    CASE WHEN v_was_main THEN now() ELSE NULL END,
    v_is_late_cancel
  )
  ON CONFLICT (match_id, member_id) DO UPDATE
    SET status = 'declined',
        team = NULL,
        pitch_x = NULL,
        pitch_y = NULL,
        cancelled_at = CASE WHEN v_was_main THEN now() ELSE public.match_registrations.cancelled_at END,
        is_late_cancel = CASE WHEN v_was_main THEN v_is_late_cancel ELSE public.match_registrations.is_late_cancel END;

  v_actor_name := public.member_display_name(v_actor.id);

  IF v_was_main THEN
    SELECT * INTO v_promoted
    FROM public.match_registrations
    WHERE match_id = p_match_id
      AND status = 'waitlist'
      AND (NOT v_match.gk_quota_enabled OR slot_type = v_freed_slot_type)
    ORDER BY queue_order ASC
    LIMIT 1
    FOR UPDATE;

    IF FOUND THEN
      v_promoted_member_id := v_promoted.member_id;

      UPDATE public.match_registrations
      SET status = 'main',
          promoted_at = now(),
          team = CASE WHEN v_match.status = 'teams_ready' THEN v_freed_team ELSE NULL END
      WHERE id = v_promoted.id;

      SELECT user_id INTO v_promoted_user_id
      FROM public.group_members
      WHERE id = v_promoted_member_id;

      v_promoted_name := public.member_display_name(v_promoted_member_id);
      v_event_type := 'promoted';
      v_message := format(
        '%s gelemiyorum dedi → %s (Yedek #1) Asil Kadroya geçti.',
        v_actor_name,
        v_promoted_name
      );
    ELSE
      v_event_type := CASE WHEN v_is_late_cancel THEN 'late_cancelled' ELSE 'declined' END;
      v_message := CASE
        WHEN v_is_late_cancel THEN format('%s son dakika gelemiyorum dedi.', v_actor_name)
        ELSE format('%s gelemiyorum dedi.', v_actor_name)
      END;
    END IF;
  ELSE
    v_message := format('%s gelemiyorum dedi.', v_actor_name);
  END IF;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id,
    v_match.group_id,
    v_actor.id,
    COALESCE(v_promoted_member_id, v_actor.id),
    v_event_type,
    v_message,
    jsonb_build_object(
      'declined_member_id', v_actor.id,
      'was_main', v_was_main,
      'is_late_cancel', v_is_late_cancel,
      'promoted_member_id', v_promoted_member_id
    )
  );

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'member_id', v_actor.id,
    'status', 'declined',
    'was_main', v_was_main,
    'is_late_cancel', v_is_late_cancel,
    'promoted_member_id', v_promoted_member_id,
    'promoted_user_id', v_promoted_user_id,
    'promoted_display_name', v_promoted_name,
    'message_tr', v_message
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 9. rpc_merge_guest (Owner/Admin atomic guest-to-registered-member merge)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_merge_guest(
  p_guest_member_id uuid,
  p_target_member_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_guest public.group_members%ROWTYPE;
  v_target public.group_members%ROWTYPE;
  v_regs_moved integer := 0;
  v_goals_moved integer := 0;
  v_ratings_moved integer := 0;
  v_attrs_moved integer := 0;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_guest_member_id = p_target_member_id THEN
    RAISE EXCEPTION 'Misafir ve hedef oyuncu aynı olamaz.';
  END IF;

  SELECT * INTO v_guest
  FROM public.group_members
  WHERE id = p_guest_member_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Misafir oyuncu bulunamadı.';
  END IF;

  IF NOT v_guest.is_guest OR v_guest.merged_into_member_id IS NOT NULL THEN
    RAISE EXCEPTION 'Seçilen kayıt birleştirilebilir bir misafir oyuncu değil.';
  END IF;

  IF NOT public.is_group_admin(v_guest.group_id) THEN
    RAISE EXCEPTION 'Misafir birleştirme için yönetici yetkisi gerekir.';
  END IF;

  SELECT * INTO v_target
  FROM public.group_members
  WHERE id = p_target_member_id
    AND group_id = v_guest.group_id
  FOR UPDATE;

  IF NOT FOUND OR v_target.is_guest OR v_target.merged_into_member_id IS NOT NULL THEN
    RAISE EXCEPTION 'Hedef kayıtlı üye bulunamadı.';
  END IF;

  -- 1. match_registrations conflict resolution
  -- If both played/registered in the same match: keep active target, else prefer active guest
  DELETE FROM public.match_registrations mr_guest
  WHERE mr_guest.member_id = p_guest_member_id
    AND EXISTS (
      SELECT 1 FROM public.match_registrations mr_target
      WHERE mr_target.match_id = mr_guest.match_id
        AND mr_target.member_id = p_target_member_id
        AND (mr_target.status IN ('main', 'waitlist') OR mr_guest.status NOT IN ('main', 'waitlist'))
    );

  DELETE FROM public.match_registrations mr_target
  WHERE mr_target.member_id = p_target_member_id
    AND EXISTS (
      SELECT 1 FROM public.match_registrations mr_guest
      WHERE mr_guest.match_id = mr_target.match_id
        AND mr_guest.member_id = p_guest_member_id
    );

  UPDATE public.match_registrations
  SET member_id = p_target_member_id
  WHERE member_id = p_guest_member_id;
  GET DIAGNOSTICS v_regs_moved = ROW_COUNT;

  -- 2. match_goals (avoid violating scorer <> assist check)
  UPDATE public.match_goals
  SET assist_member_id = NULL
  WHERE scorer_member_id = p_guest_member_id
    AND assist_member_id = p_target_member_id;

  UPDATE public.match_goals
  SET scorer_member_id = p_target_member_id
  WHERE scorer_member_id = p_guest_member_id;
  GET DIAGNOSTICS v_goals_moved = ROW_COUNT;

  UPDATE public.match_goals
  SET assist_member_id = NULL
  WHERE assist_member_id = p_guest_member_id
    AND scorer_member_id = p_target_member_id;

  UPDATE public.match_goals
  SET assist_member_id = p_target_member_id
  WHERE assist_member_id = p_guest_member_id;

  -- 3. match_ratings (as target and as voter)
  DELETE FROM public.match_ratings r_guest
  WHERE r_guest.target_member_id = p_guest_member_id
    AND (
      r_guest.voter_member_id = p_target_member_id
      OR EXISTS (
        SELECT 1 FROM public.match_ratings r_target
        WHERE r_target.match_id = r_guest.match_id
          AND r_target.voter_member_id = r_guest.voter_member_id
          AND r_target.target_member_id = p_target_member_id
      )
    );

  UPDATE public.match_ratings
  SET target_member_id = p_target_member_id
  WHERE target_member_id = p_guest_member_id;
  GET DIAGNOSTICS v_ratings_moved = ROW_COUNT;

  -- Clear conflicting MVP flag if guest ever voted (defensive)
  UPDATE public.match_ratings r_guest
  SET is_mvp_vote = false
  WHERE r_guest.voter_member_id = p_guest_member_id
    AND r_guest.is_mvp_vote = true
    AND EXISTS (
      SELECT 1 FROM public.match_ratings r_target
      WHERE r_target.match_id = r_guest.match_id
        AND r_target.voter_member_id = p_target_member_id
        AND r_target.is_mvp_vote = true
    );

  DELETE FROM public.match_ratings r_guest
  WHERE r_guest.voter_member_id = p_guest_member_id
    AND (
      r_guest.target_member_id = p_target_member_id
      OR EXISTS (
        SELECT 1 FROM public.match_ratings r_target
        WHERE r_target.match_id = r_guest.match_id
          AND r_target.voter_member_id = p_target_member_id
          AND r_target.target_member_id = r_guest.target_member_id
      )
    );

  UPDATE public.match_ratings
  SET voter_member_id = p_target_member_id
  WHERE voter_member_id = p_guest_member_id;

  -- 4. player_attribute_votes
  DELETE FROM public.player_attribute_votes a_guest
  WHERE a_guest.target_member_id = p_guest_member_id
    AND (
      a_guest.voter_member_id = p_target_member_id
      OR EXISTS (
        SELECT 1 FROM public.player_attribute_votes a_target
        WHERE a_target.group_id = a_guest.group_id
          AND a_target.voter_member_id = a_guest.voter_member_id
          AND a_target.target_member_id = p_target_member_id
      )
    );

  UPDATE public.player_attribute_votes
  SET target_member_id = p_target_member_id
  WHERE target_member_id = p_guest_member_id;
  GET DIAGNOSTICS v_attrs_moved = ROW_COUNT;

  DELETE FROM public.player_attribute_votes a_guest
  WHERE a_guest.voter_member_id = p_guest_member_id
    AND (
      a_guest.target_member_id = p_target_member_id
      OR EXISTS (
        SELECT 1 FROM public.player_attribute_votes a_target
        WHERE a_target.group_id = a_guest.group_id
          AND a_target.voter_member_id = p_target_member_id
          AND a_target.target_member_id = a_guest.target_member_id
      )
    );

  UPDATE public.player_attribute_votes
  SET voter_member_id = p_target_member_id
  WHERE voter_member_id = p_guest_member_id;

  -- 5. matches & match_activity_log references
  UPDATE public.matches SET mvp_member_id = p_target_member_id WHERE mvp_member_id = p_guest_member_id;
  UPDATE public.matches SET created_by = p_target_member_id WHERE created_by = p_guest_member_id;
  UPDATE public.match_activity_log SET actor_member_id = p_target_member_id WHERE actor_member_id = p_guest_member_id;
  UPDATE public.match_activity_log SET target_member_id = p_target_member_id WHERE target_member_id = p_guest_member_id;

  -- 6. Mark guest merged
  UPDATE public.group_members
  SET merged_into_member_id = p_target_member_id
  WHERE id = p_guest_member_id;

  RETURN jsonb_build_object(
    'merged', true,
    'guest_member_id', p_guest_member_id,
    'target_member_id', p_target_member_id,
    'registrations_moved', v_regs_moved,
    'goals_moved', v_goals_moved,
    'ratings_moved', v_ratings_moved,
    'attribute_votes_moved', v_attrs_moved
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- Explicit EXECUTE grants
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.rpc_check_group_status(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_resolve_login_email(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rpc_get_match_og_preview(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_check_group_status(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_resolve_login_email(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_match_og_preview(uuid) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.rpc_bootstrap_or_join_group(text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_regenerate_invite_code(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_set_member_role(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_join_match(uuid, text, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_cancel_registration(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_decline_match(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_merge_guest(uuid, uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_bootstrap_or_join_group(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_regenerate_invite_code(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_set_member_role(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_join_match(uuid, text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_cancel_registration(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_decline_match(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_merge_guest(uuid, uuid) TO authenticated;
