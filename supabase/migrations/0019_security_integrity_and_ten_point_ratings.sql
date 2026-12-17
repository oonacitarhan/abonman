-- ============================================================================
-- 0019_security_integrity_and_ten_point_ratings.sql
-- P0/P1 security hardening, atomic account deletion cleanup, waitlist FIFO
-- slot-switch promotion, capacity invariants, match lifecycle RPCs,
-- 10-point skill ratings, M1 historical keeper/voter integrity, realtime & indexes.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. P0 Security & RLS Hardening
-- ----------------------------------------------------------------------------

-- Revoke legacy/service-only SECURITY DEFINER RPCs and trigger functions from
-- PUBLIC, anon, and authenticated. Keep service_role on rpc_check_group_status
-- because password-register calls it server-side.
REVOKE EXECUTE ON FUNCTION public.rpc_check_group_status(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_check_group_status(text) TO service_role;

REVOKE EXECUTE ON FUNCTION public.rpc_get_match_og_preview(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rpc_lookup_password_login(text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_profile_positions() FROM PUBLIC, anon, authenticated;

-- Hide groups.invite_code from regular members via column-level SELECT grants.
-- All non-invite_code columns remain readable under the existing RLS policy.
REVOKE SELECT ON public.groups FROM PUBLIC, anon, authenticated;
GRANT SELECT (
  id,
  name,
  slug,
  emblem_url,
  signups_enabled,
  settings,
  created_at,
  updated_at
) ON public.groups TO authenticated;

-- Admin-only RPC to read a group's invite code.
CREATE OR REPLACE FUNCTION public.rpc_get_group_invite_code(p_group_id uuid)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_code text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Davet kodunu yalnızca grup yöneticileri görüntüleyebilir.';
  END IF;

  SELECT g.invite_code INTO v_code
  FROM public.groups g
  WHERE g.id = p_group_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Grup bulunamadı.';
  END IF;

  RETURN v_code;
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_get_group_invite_code(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_get_group_invite_code(uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. Historical Keeper Snapshot (M1) & Last Position Preservation
-- ----------------------------------------------------------------------------

ALTER TABLE public.group_members
  ADD COLUMN IF NOT EXISTS last_position text
  CHECK (last_position IS NULL OR last_position IN ('KL', 'DEF', 'ORT', 'FOR'));

CREATE OR REPLACE FUNCTION abonman_private.is_keeper(p_member_id uuid, p_slot text DEFAULT NULL)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(p_slot = 'gk', false) OR EXISTS (
    SELECT 1
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE gm.id = p_member_id
      AND COALESCE(p.primary_position, gm.guest_position, gm.last_position) = 'KL'
  );
$$;
REVOKE ALL ON FUNCTION abonman_private.is_keeper(uuid, text) FROM PUBLIC, anon, authenticated;

ALTER TABLE public.match_registrations
  ADD COLUMN IF NOT EXISTS was_keeper boolean NOT NULL DEFAULT false;

-- Backfill existing registrations from slot_type or primary/guest position.
UPDATE public.match_registrations mr
SET was_keeper = (
  mr.slot_type = 'gk'
  OR EXISTS (
    SELECT 1
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE gm.id = mr.member_id
      AND COALESCE(p.primary_position, gm.guest_position, gm.last_position) = 'KL'
  )
);

CREATE OR REPLACE FUNCTION abonman_private.sync_registration_was_keeper()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.was_keeper := abonman_private.is_keeper(NEW.member_id, NEW.slot_type);
    RETURN NEW;
  END IF;

  SELECT m.status INTO v_match_status
  FROM public.matches m
  WHERE m.id = NEW.match_id;

  -- Freeze match-time keeper status once a match is completed so later
  -- position changes or departures never alter historical ratings/MVPs.
  IF v_match_status IS DISTINCT FROM 'completed' THEN
    NEW.was_keeper := abonman_private.is_keeper(NEW.member_id, NEW.slot_type);
  ELSE
    NEW.was_keeper := OLD.was_keeper;
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION abonman_private.sync_registration_was_keeper() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_sync_registration_was_keeper ON public.match_registrations;
CREATE TRIGGER trg_sync_registration_was_keeper
  BEFORE INSERT OR UPDATE OF slot_type, status, member_id ON public.match_registrations
  FOR EACH ROW EXECUTE FUNCTION abonman_private.sync_registration_was_keeper();

CREATE OR REPLACE FUNCTION abonman_private.snapshot_match_was_keeper()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.match_registrations mr
  SET was_keeper = abonman_private.is_keeper(mr.member_id, mr.slot_type)
  WHERE mr.match_id = NEW.id
    AND mr.was_keeper IS DISTINCT FROM abonman_private.is_keeper(mr.member_id, mr.slot_type);
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION abonman_private.snapshot_match_was_keeper() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_snapshot_match_was_keeper ON public.matches;
CREATE TRIGGER trg_snapshot_match_was_keeper
  AFTER UPDATE OF status ON public.matches
  FOR EACH ROW
  WHEN (NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed')
  EXECUTE FUNCTION abonman_private.snapshot_match_was_keeper();

-- ----------------------------------------------------------------------------
-- 3. Group Join & Departure Updates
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
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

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

  IF v_clean_code IS NULL AND NOT EXISTS (SELECT 1 FROM public.groups) THEN
    INSERT INTO public.groups (name, slug, signups_enabled)
    VALUES ('Abonman', 'abonman', true)
    RETURNING * INTO v_group;

    INSERT INTO public.group_members (group_id, user_id, is_guest, role)
    VALUES (v_group.id, v_uid, false, 'owner')
    RETURNING id INTO v_new_member_id;

    RETURN jsonb_build_object(
      'status', 'bootstrapped_owner',
      'already_member', false,
      'group_id', v_group.id,
      'group_name', v_group.name,
      'invite_code', v_group.invite_code,
      'member_id', v_new_member_id,
      'role', 'owner'
    );
  END IF;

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
        'already_member', true,
        'group_id', v_group.id,
        'group_name', v_group.name,
        'member_id', v_existing_member.id,
        'role', v_existing_member.role
      );
    END IF;

    IF NOT v_group.signups_enabled THEN
      RAISE EXCEPTION 'Bu gruba yeni üye alımı şu an kapalı.';
    END IF;

    DELETE FROM abonman_private.departed_members
    WHERE group_id = v_group.id AND user_id = v_uid
    RETURNING member_id INTO v_new_member_id;

    IF FOUND THEN
      UPDATE public.group_members
      SET user_id = v_uid, role = 'member', last_position = NULL, joined_at = now()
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
      'already_member', false,
      'group_id', v_group.id,
      'group_name', v_group.name,
      'member_id', v_new_member_id,
      'role', 'member'
    );
  END IF;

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
      'already_member', true,
      'group_id', v_group.id,
      'group_name', v_group.name,
      'member_id', v_existing_member.id,
      'role', v_existing_member.role
    );
  END IF;

  RAISE EXCEPTION 'Gruba katılmak için geçerli bir davet bağlantısı veya davet kodu gerekiyor.';
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_leave_group(p_group_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  member public.group_members%ROWTYPE;
  v_last_pos text;
  fixture record;
BEGIN
  IF uid IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsin.';
  END IF;
  PERFORM 1 FROM public.groups WHERE id = p_group_id FOR NO KEY UPDATE;
  PERFORM 1 FROM public.matches
   WHERE group_id = p_group_id AND status NOT IN ('completed', 'cancelled')
   ORDER BY id FOR UPDATE;
  SELECT * INTO member FROM public.group_members
   WHERE group_id = p_group_id AND user_id = uid AND merged_into_member_id IS NULL
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bu gruba üye değilsin.';
  END IF;
  IF member.role = 'owner' THEN
    RAISE EXCEPTION 'Ayrılmadan önce kuruculuğu başka bir üyeye devret.';
  END IF;

  FOR fixture IN
    SELECT m.id, m.kickoff_at FROM public.matches m
    JOIN public.match_registrations r ON r.match_id = m.id AND r.group_id = m.group_id
     WHERE m.group_id = p_group_id AND r.member_id = member.id
       AND r.status IN ('main', 'waitlist') AND m.status NOT IN ('completed', 'cancelled')
     ORDER BY m.id
  LOOP
    IF fixture.kickoff_at <= now() THEN
      RAISE EXCEPTION 'Başlamış bir maçta kaydın var. Maçın tamamlanmasını bekle veya yöneticiyle iletişime geç.';
    END IF;
    PERFORM public.rpc_cancel_registration(fixture.id);
  END LOOP;

  SELECT p.primary_position INTO v_last_pos FROM public.profiles p WHERE p.id = uid;

  INSERT INTO abonman_private.departed_members(group_id, user_id, member_id)
    VALUES (p_group_id, uid, member.id);
  UPDATE public.group_members
    SET user_id = NULL, role = 'member', last_position = COALESCE(v_last_pos, last_position)
    WHERE group_id = p_group_id AND id = member.id;
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. P0 Atomic Account Deletion Cleanup (No Ghost Registrations, Reset Role)
-- ----------------------------------------------------------------------------

-- Allow service_role / superuser / auth admin (e.g. account deletion trigger)
-- to bypass kickoff guard even if a session JWT claim lingers in test setups.
CREATE OR REPLACE FUNCTION abonman_private.guard_registration_after_kickoff()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  kickoff timestamptz;
  match_group uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL
     OR current_setting('role', true) IN ('none', '', 'service_role', 'supabase_auth_admin', 'supabase_admin', 'postgres') THEN
    RETURN NEW;
  END IF;
  SELECT m.kickoff_at, m.group_id INTO kickoff, match_group
    FROM public.matches m WHERE m.id = NEW.match_id;
  IF kickoff <= now() AND NOT public.is_group_admin(match_group) THEN
    RAISE EXCEPTION 'Maç başladı. Kadro değişikliğini yalnızca yöneticiler yapabilir.';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION abonman_private.guard_registration_after_kickoff() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION abonman_private.prepare_account_deletion(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_gid uuid;
  v_last_pos text;
  v_reg public.match_registrations%ROWTYPE;
  v_match public.matches%ROWTYPE;
  v_promoted public.match_registrations%ROWTYPE;
  v_was_main boolean;
  v_freed_slot_type text;
  v_freed_team text;
  v_target_name text;
  v_promoted_name text;
  v_fixture record;
BEGIN
  -- 1. Check sole-owner groups in deterministic order; close empty owned groups.
  FOR v_gid IN
    SELECT gm.group_id
    FROM public.group_members gm
    WHERE gm.user_id = p_user_id
      AND gm.role = 'owner'
      AND gm.merged_into_member_id IS NULL
    ORDER BY gm.group_id
  LOOP
    PERFORM 1 FROM public.groups WHERE id = v_gid FOR UPDATE;
    IF EXISTS (
      SELECT 1
      FROM public.group_members gm
      WHERE gm.group_id = v_gid
        AND gm.user_id IS NOT NULL
        AND gm.user_id <> p_user_id
        AND gm.merged_into_member_id IS NULL
    ) THEN
      RAISE EXCEPTION 'Hesabını silmeden önce grubu başka bir üyeye devret.';
    END IF;
    DELETE FROM public.groups WHERE id = v_gid;
  END LOOP;

  -- 2. Cancel all active (main/waitlist) registrations across surviving groups
  --    in non-completed/non-cancelled matches (even if locked or inside late-cancel)
  --    and promote the earliest compatible waitlisted player in FIFO order.
  FOR v_fixture IN
    SELECT mr.id AS reg_id, mr.match_id
    FROM public.match_registrations mr
    JOIN public.group_members gm ON gm.id = mr.member_id AND gm.group_id = mr.group_id
    JOIN public.matches m ON m.id = mr.match_id AND m.group_id = mr.group_id
    WHERE gm.user_id = p_user_id
      AND gm.merged_into_member_id IS NULL
      AND mr.status IN ('main', 'waitlist')
      AND m.status NOT IN ('completed', 'cancelled')
    ORDER BY mr.match_id, mr.id
  LOOP
    SELECT * INTO v_match
    FROM public.matches
    WHERE id = v_fixture.match_id
    FOR UPDATE;

    IF NOT FOUND OR v_match.status IN ('completed', 'cancelled') THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_reg
    FROM public.match_registrations
    WHERE id = v_fixture.reg_id
    FOR UPDATE;

    IF NOT FOUND OR v_reg.status NOT IN ('main', 'waitlist') THEN
      CONTINUE;
    END IF;

    v_was_main := (v_reg.status = 'main');
    v_freed_slot_type := v_reg.slot_type;
    v_freed_team := v_reg.team;
    v_target_name := public.member_display_name(v_reg.member_id);

    UPDATE public.match_registrations
    SET status = 'cancelled',
        cancelled_at = now(),
        team = NULL,
        pitch_x = NULL,
        pitch_y = NULL
    WHERE id = v_reg.id;

    IF v_was_main THEN
      SELECT * INTO v_promoted
      FROM public.match_registrations
      WHERE match_id = v_match.id
        AND status = 'waitlist'
        AND (NOT v_match.gk_quota_enabled OR slot_type = v_freed_slot_type)
      ORDER BY queue_order ASC
      LIMIT 1
      FOR UPDATE;

      IF FOUND THEN
        UPDATE public.match_registrations
        SET status = 'main',
            promoted_at = now(),
            team = CASE WHEN v_match.status = 'teams_ready' THEN v_freed_team ELSE NULL END
        WHERE id = v_promoted.id;

        v_promoted_name := public.member_display_name(v_promoted.member_id);

        INSERT INTO public.match_activity_log (
          match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
        ) VALUES (
          v_match.id,
          v_match.group_id,
          v_reg.member_id,
          v_promoted.member_id,
          'promoted',
          format('%s hesabını sildi → %s (Yedek #1) Asil Kadroya geçti.', v_target_name, v_promoted_name),
          jsonb_build_object(
            'reason', 'account_deleted',
            'cancelled_member_id', v_reg.member_id,
            'promoted_member_id', v_promoted.member_id
          )
        );
      ELSE
        INSERT INTO public.match_activity_log (
          match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
        ) VALUES (
          v_match.id,
          v_match.group_id,
          v_reg.member_id,
          v_reg.member_id,
          'cancelled',
          format('%s hesabını sildiği için kadrodan çıkarıldı.', v_target_name),
          jsonb_build_object(
            'reason', 'account_deleted',
            'cancelled_member_id', v_reg.member_id
          )
        );
      END IF;
    ELSE
      INSERT INTO public.match_activity_log (
        match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
      ) VALUES (
        v_match.id,
        v_match.group_id,
        v_reg.member_id,
        v_reg.member_id,
        'cancelled',
        format('%s hesabını sildiği için yedek sırasından çıkarıldı.', v_target_name),
        jsonb_build_object(
          'reason', 'account_deleted',
          'cancelled_member_id', v_reg.member_id
        )
      );
    END IF;
  END LOOP;

  -- 3. Preserve last position and demote role to 'member' before user_id becomes NULL.
  SELECT p.primary_position INTO v_last_pos
  FROM public.profiles p
  WHERE p.id = p_user_id;

  UPDATE public.group_members
  SET role = 'member',
      last_position = COALESCE(v_last_pos, last_position)
  WHERE user_id = p_user_id;
END;
$$;
REVOKE ALL ON FUNCTION abonman_private.prepare_account_deletion(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION abonman_private.close_empty_groups()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM abonman_private.prepare_account_deletion(OLD.id);
  RETURN OLD;
END;
$$;
REVOKE ALL ON FUNCTION abonman_private.close_empty_groups() FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 5. P0 Waitlist FIFO Queue-Jump Fix, Capacity Trigger & Match Lifecycle RPCs
-- ----------------------------------------------------------------------------

-- Enforce main squad total and GK/outfield quota invariants on every direct or
-- RPC insert/update to match_registrations. Named with 'z_' so member/active
-- validation triggers fire first.
CREATE OR REPLACE FUNCTION abonman_private.check_registration_capacity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_total_cap integer;
  v_gk_cap integer;
  v_outfield_cap integer;
  v_other_main_total integer;
  v_other_main_gk integer;
  v_new_main_total integer;
  v_new_main_gk integer;
  v_new_main_outfield integer;
BEGIN
  SELECT * INTO v_match
  FROM public.matches
  WHERE id = NEW.match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_total_cap := v_match.players_per_side * 2;
  v_gk_cap := CASE WHEN v_match.gk_quota_enabled
    THEN LEAST(v_match.gk_quota_count, v_total_cap) ELSE 0 END;
  v_outfield_cap := v_total_cap - v_gk_cap;

  SELECT
    count(*) FILTER (WHERE r.status = 'main' AND r.id IS DISTINCT FROM NEW.id),
    count(*) FILTER (WHERE r.status = 'main' AND r.slot_type = 'gk' AND r.id IS DISTINCT FROM NEW.id)
  INTO v_other_main_total, v_other_main_gk
  FROM public.match_registrations r
  WHERE r.match_id = NEW.match_id;

  v_new_main_total := v_other_main_total + 1;
  v_new_main_gk := v_other_main_gk + CASE WHEN NEW.slot_type = 'gk' THEN 1 ELSE 0 END;
  v_new_main_outfield := v_new_main_total - v_new_main_gk;

  IF v_new_main_total > v_total_cap THEN
    RAISE EXCEPTION 'Asil kadro kontenjanı dolu.';
  END IF;

  IF v_match.gk_quota_enabled THEN
    IF NEW.slot_type = 'gk' AND v_new_main_gk > v_gk_cap THEN
      RAISE EXCEPTION 'Kaleci kontenjanı dolu.';
    END IF;
    IF NEW.slot_type = 'outfield' AND v_new_main_outfield > v_outfield_cap THEN
      RAISE EXCEPTION 'Saha oyuncusu kontenjanı dolu.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION abonman_private.check_registration_capacity() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_z_check_registration_capacity ON public.match_registrations;
CREATE TRIGGER trg_z_check_registration_capacity
  BEFORE INSERT OR UPDATE OF status, slot_type, match_id ON public.match_registrations
  FOR EACH ROW
  WHEN (NEW.status = 'main')
  EXECUTE FUNCTION abonman_private.check_registration_capacity();

-- Update rpc_join_match so switching slot_type while already 'main' atomically
-- promotes the earliest compatible waitlisted player for the vacated slot_type.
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
  v_old_slot_type text;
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
  v_promoted public.match_registrations%ROWTYPE;
  v_promoted_member_id uuid := NULL;
  v_promoted_user_id uuid := NULL;
  v_promoted_name text := NULL;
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

  IF v_match.status = 'scheduled' AND v_match.signup_opens_at <= now() THEN
    UPDATE public.matches SET status = 'open', updated_at = now() WHERE id = v_match.id;
    v_match.status := 'open';
  END IF;

  SELECT * INTO v_existing
  FROM public.match_registrations
  WHERE match_id = p_match_id
    AND member_id = v_target.id;
  v_has_existing := FOUND;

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

    v_old_slot_type := v_existing.slot_type;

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

      -- Promote the earliest compatible waitlisted player for the vacated slot_type
      SELECT * INTO v_promoted
      FROM public.match_registrations
      WHERE match_id = p_match_id
        AND status = 'waitlist'
        AND slot_type = v_old_slot_type
      ORDER BY queue_order ASC
      LIMIT 1
      FOR UPDATE;

      IF FOUND THEN
        v_promoted_member_id := v_promoted.member_id;

        UPDATE public.match_registrations
        SET status = 'main',
            promoted_at = now(),
            team = NULL,
            pitch_x = NULL,
            pitch_y = NULL
        WHERE id = v_promoted.id;

        SELECT user_id INTO v_promoted_user_id
        FROM public.group_members
        WHERE id = v_promoted_member_id;

        v_target_name := public.member_display_name(v_target.id);
        v_promoted_name := public.member_display_name(v_promoted_member_id);

        INSERT INTO public.match_activity_log (
          match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
        ) VALUES (
          p_match_id,
          v_match.group_id,
          v_actor.id,
          v_promoted_member_id,
          'promoted',
          format('%s mevki değiştirdi → %s (Yedek #1) Asil Kadroya geçti.', v_target_name, v_promoted_name),
          jsonb_build_object(
            'reason', 'slot_switch',
            'switched_member_id', v_target.id,
            'from_slot_type', v_old_slot_type,
            'to_slot_type', p_slot_type,
            'promoted_member_id', v_promoted_member_id
          )
        );
      END IF;

      SELECT
        count(*) FILTER (WHERE status = 'main'),
        count(*) FILTER (WHERE status = 'waitlist')
      INTO v_main_total, v_waitlist_count
      FROM public.match_registrations
      WHERE match_id = p_match_id;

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
        'already_registered', true,
        'promoted_member_id', v_promoted_member_id,
        'promoted_user_id', v_promoted_user_id,
        'promoted_display_name', v_promoted_name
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

-- Admin-only atomic attendance toggle ('main' <-> 'no_show') with capacity check & activity log.
CREATE OR REPLACE FUNCTION public.rpc_set_match_attendance(
  p_match_id uuid,
  p_member_id uuid,
  p_status text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_reg public.match_registrations%ROWTYPE;
  v_actor_id uuid;
  v_target_name text;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('main', 'no_show') THEN
    RAISE EXCEPTION 'Geçersiz katılım durumu.';
  END IF;

  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Katılımı yalnızca grup yöneticileri düzenleyebilir.';
  END IF;

  IF v_match.status = 'cancelled' THEN
    RAISE EXCEPTION 'İptal edilen maçta katılım düzenlenemez.';
  END IF;

  SELECT * INTO v_reg
  FROM public.match_registrations
  WHERE match_id = p_match_id
    AND group_id = v_match.group_id
    AND member_id = p_member_id
  FOR UPDATE;

  IF NOT FOUND OR v_reg.status NOT IN ('main', 'no_show') THEN
    RAISE EXCEPTION 'Oyuncu bu maçın kadrosunda bulunamadı.';
  END IF;

  IF v_reg.status = p_status THEN
    RETURN jsonb_build_object(
      'registration_id', v_reg.id,
      'match_id', p_match_id,
      'member_id', p_member_id,
      'status', v_reg.status,
      'changed', false
    );
  END IF;

  -- trg_z_check_registration_capacity enforces capacity/GK quota when restoring no_show -> main.
  UPDATE public.match_registrations
  SET status = p_status
  WHERE id = v_reg.id;

  v_actor_id := public.current_member_id(v_match.group_id);
  v_target_name := public.member_display_name(p_member_id);

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id,
    v_match.group_id,
    v_actor_id,
    p_member_id,
    CASE WHEN p_status = 'no_show' THEN 'player_no_show' ELSE 'player_restored' END,
    format('%s %s.', v_target_name,
      CASE WHEN p_status = 'no_show' THEN 'gelmedi olarak işaretlendi' ELSE 'tekrar kadroya alındı' END),
    jsonb_build_object('status', p_status)
  );

  RETURN jsonb_build_object(
    'registration_id', v_reg.id,
    'match_id', p_match_id,
    'member_id', p_member_id,
    'status', p_status,
    'changed', true
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_set_match_attendance(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_match_attendance(uuid, uuid, text) TO authenticated;

-- Admin-only atomic match completion & score confirmation using server now().
CREATE OR REPLACE FUNCTION public.rpc_complete_match(
  p_match_id uuid,
  p_score_a integer,
  p_score_b integer,
  p_expected_updated_at timestamptz DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_settings jsonb;
  v_voting_enabled boolean;
  v_reveal_hours integer;
  v_was_completed boolean;
  v_voting_closes_at timestamptz;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_score_a IS NULL OR p_score_b IS NULL
     OR p_score_a NOT BETWEEN 0 AND 99
     OR p_score_b NOT BETWEEN 0 AND 99 THEN
    RAISE EXCEPTION 'Skor 0 ile 99 arasında olmalıdır.';
  END IF;

  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Maç skorunu yalnızca grup yöneticileri kaydedebilir.';
  END IF;

  IF v_match.status = 'cancelled' THEN
    RAISE EXCEPTION 'İptal edilen maç tamamlanamaz.';
  END IF;

  IF p_expected_updated_at IS NOT NULL AND v_match.updated_at IS DISTINCT FROM p_expected_updated_at THEN
    RAISE EXCEPTION 'Maç bilgileri değişti. Skoru kontrol edip yeniden dene.';
  END IF;

  SELECT settings INTO v_settings
  FROM public.groups
  WHERE id = v_match.group_id;

  v_voting_enabled := (v_settings #> '{feature_toggles,voting}') IS DISTINCT FROM 'false'::jsonb;
  v_reveal_hours := GREATEST(1, LEAST(168, COALESCE((v_settings ->> 'voting_reveal_hours')::integer, 24)));
  v_was_completed := (v_match.status = 'completed');

  IF v_was_completed THEN
    v_voting_closes_at := v_match.voting_closes_at;
  ELSE
    v_voting_closes_at := CASE WHEN v_voting_enabled
      THEN now() + make_interval(hours => v_reveal_hours)
      ELSE NULL
    END;
  END IF;

  UPDATE public.matches
  SET score_a = p_score_a,
      score_b = p_score_b,
      status = 'completed',
      voting_closes_at = v_voting_closes_at,
      updated_at = now()
  WHERE id = p_match_id
  RETURNING * INTO v_match;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id,
    v_match.group_id,
    public.current_member_id(v_match.group_id),
    CASE WHEN v_was_completed THEN 'score_updated' ELSE 'match_completed' END,
    format('%s: %s %s - %s %s.',
      CASE WHEN v_was_completed THEN 'Skor güncellendi' ELSE 'Maç tamamlandı' END,
      v_match.team_a_name, p_score_a, p_score_b, v_match.team_b_name),
    jsonb_build_object('score_a', p_score_a, 'score_b', p_score_b)
  );

  RETURN jsonb_build_object(
    'match_id', v_match.id,
    'status', v_match.status,
    'score_a', v_match.score_a,
    'score_b', v_match.score_b,
    'voting_closes_at', v_match.voting_closes_at,
    'updated_at', v_match.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_complete_match(uuid, integer, integer, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_complete_match(uuid, integer, integer, timestamptz) TO authenticated;

-- ----------------------------------------------------------------------------
-- 6. P0 10-Point Ratings Migration (1..10 Scale) & M1 Voting/Stats Functions
-- ----------------------------------------------------------------------------

-- Update validator to accept exact 5 outfield keys on the 1..10 (or 0..10) scale
-- and reject any extra unknown keys. Keep function name valid_player_stars for
-- existing CHECK constraints and expose valid_player_scores as an alias.
CREATE OR REPLACE FUNCTION abonman_private.valid_player_stars(p_ratings jsonb, p_minimum integer)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT jsonb_typeof(p_ratings) IS NOT DISTINCT FROM 'object'
    AND (SELECT count(*) FROM jsonb_object_keys(p_ratings)) = 5
    AND NOT EXISTS (
      SELECT 1 FROM unnest(ARRAY['pace', 'shooting', 'passing', 'defending', 'physical']) AS keys(key)
      WHERE jsonb_typeof(p_ratings -> key) IS DISTINCT FROM 'number'
        OR COALESCE(p_ratings ->> key, '') !~ CASE WHEN p_minimum = 0 THEN '^([0-9]|10)$' ELSE '^([1-9]|10)$' END
    );
$$;
REVOKE ALL ON FUNCTION abonman_private.valid_player_stars(jsonb, integer) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION abonman_private.valid_player_scores(p_ratings jsonb, p_minimum integer)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT abonman_private.valid_player_stars(p_ratings, p_minimum);
$$;
REVOKE ALL ON FUNCTION abonman_private.valid_player_scores(jsonb, integer) FROM PUBLIC, anon, authenticated;

-- Scale existing 1..5 attribute ratings and 0..5 initial ratings by x2 to the
-- native 1..10 / 0..10 scale, stripping any legacy extra keys (e.g. goalkeeping).
UPDATE public.match_ratings
SET attributes = jsonb_build_object(
  'pace', LEAST(10, GREATEST(1, ((attributes ->> 'pace')::integer * 2))),
  'shooting', LEAST(10, GREATEST(1, ((attributes ->> 'shooting')::integer * 2))),
  'passing', LEAST(10, GREATEST(1, ((attributes ->> 'passing')::integer * 2))),
  'defending', LEAST(10, GREATEST(1, ((attributes ->> 'defending')::integer * 2))),
  'physical', LEAST(10, GREATEST(1, ((attributes ->> 'physical')::integer * 2)))
)
WHERE attributes IS NOT NULL;

UPDATE abonman_private.initial_player_ratings
SET attributes = jsonb_build_object(
  'pace', LEAST(10, GREATEST(0, ((attributes ->> 'pace')::integer * 2))),
  'shooting', LEAST(10, GREATEST(0, ((attributes ->> 'shooting')::integer * 2))),
  'passing', LEAST(10, GREATEST(0, ((attributes ->> 'passing')::integer * 2))),
  'defending', LEAST(10, GREATEST(0, ((attributes ->> 'defending')::integer * 2))),
  'physical', LEAST(10, GREATEST(0, ((attributes ->> 'physical')::integer * 2)))
);

-- Native 1.00..10.00 field rating helper (no longer divides legacy_score by 2).
CREATE OR REPLACE FUNCTION abonman_private.field_stars(a jsonb, legacy_score numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN a IS NULL THEN legacy_score ELSE (
    (a ->> 'pace')::numeric + (a ->> 'shooting')::numeric + (a ->> 'passing')::numeric
    + (a ->> 'defending')::numeric + (a ->> 'physical')::numeric
  ) / 5 END;
$$;
REVOKE ALL ON FUNCTION abonman_private.field_stars(jsonb, numeric) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION abonman_private.field_score(a jsonb, legacy_score numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT abonman_private.field_stars(a, legacy_score);
$$;
REVOKE ALL ON FUNCTION abonman_private.field_score(jsonb, numeric) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.rpc_set_initial_player_ratings(p_member_id uuid, p_attributes jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_group_id uuid;
BEGIN
  SELECT group_id INTO v_group_id FROM public.group_members
  WHERE id = p_member_id AND merged_into_member_id IS NULL;
  IF NOT FOUND OR NOT public.is_group_admin(v_group_id) THEN
    RAISE EXCEPTION 'Başlangıç puanlarını yalnızca grup yöneticileri düzenleyebilir.';
  END IF;
  IF abonman_private.is_keeper(p_member_id) THEN
    RAISE EXCEPTION 'Kalecilere puan verilemez.';
  END IF;
  p_attributes := p_attributes - 'goalkeeping';
  IF NOT abonman_private.valid_player_scores(p_attributes, 0) THEN
    RAISE EXCEPTION 'Beş başlık için 0 ile 10 arasında puan seçin.';
  END IF;

  INSERT INTO abonman_private.initial_player_ratings (member_id, attributes)
  VALUES (p_member_id, p_attributes)
  ON CONFLICT (member_id) DO UPDATE SET attributes = EXCLUDED.attributes;
END;
$$;

-- Use snapshotted target.was_keeper so historical revealed ratings survive
-- future position switches or departures.
CREATE OR REPLACE VIEW abonman_private.revealed_match_ratings AS
SELECT r.match_id, r.group_id, r.target_member_id, r.score, r.attributes
FROM public.match_ratings r
JOIN public.matches m ON m.id = r.match_id AND m.group_id = r.group_id
JOIN public.match_registrations target ON target.match_id = r.match_id
  AND target.member_id = r.target_member_id AND target.status = 'main'
JOIN public.match_registrations voter ON voter.match_id = r.match_id
  AND voter.member_id = r.voter_member_id AND voter.status = 'main'
JOIN public.group_members gm ON gm.id = r.voter_member_id
  AND NOT gm.is_guest AND gm.merged_into_member_id IS NULL
WHERE NOT target.was_keeper
  AND m.status = 'completed'
  AND (m.voting_revealed_at IS NOT NULL OR m.voting_closes_at <= now());

CREATE OR REPLACE FUNCTION public.match_ballot_progress(p_match_id uuid, p_caller_id uuid)
RETURNS TABLE (eligible_voters integer, actual_voters integer, caller_voted boolean)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH participants AS (
    SELECT r.member_id, NOT r.was_keeper AS rateable,
      g.user_id IS NOT NULL AND NOT g.is_guest AND g.merged_into_member_id IS NULL AS can_vote
    FROM public.match_registrations r
    JOIN public.group_members g ON g.id = r.member_id AND g.group_id = r.group_id
    WHERE r.match_id = p_match_id AND r.status = 'main'
  ), voters AS (
    SELECT p.member_id,
      EXISTS (SELECT 1 FROM public.match_ratings r
        JOIN participants target ON target.member_id = r.target_member_id AND target.rateable
        WHERE r.match_id = p_match_id AND r.voter_member_id = p.member_id)
      OR EXISTS (SELECT 1 FROM abonman_private.match_abstentions a
        WHERE a.match_id = p_match_id AND a.member_id = p.member_id) AS responded
    FROM participants p
    WHERE p.can_vote AND EXISTS (
      SELECT 1 FROM participants other WHERE other.member_id <> p.member_id AND other.rateable
    )
  )
  SELECT count(*)::integer, (count(*) FILTER (WHERE responded))::integer,
    COALESCE(bool_or(responded AND member_id = p_caller_id), false)
  FROM voters;
$$;

CREATE OR REPLACE FUNCTION public.rpc_pending_match_rating(p_group_ids uuid[])
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object('id', m.id, 'group_id', m.group_id, 'group_name', g.name,
    'title', m.title, 'member_id', me.id, 'score_a', m.score_a, 'score_b', m.score_b,
    'team_a_name', m.team_a_name, 'team_b_name', m.team_b_name, 'voting_closes_at', m.voting_closes_at)
  FROM public.group_members me
  JOIN public.groups g ON g.id = me.group_id
  JOIN public.match_registrations r ON r.group_id = me.group_id AND r.member_id = me.id
  JOIN public.matches m ON m.id = r.match_id AND m.group_id = r.group_id
  WHERE me.user_id = auth.uid() AND me.group_id = ANY(p_group_ids)
    AND me.merged_into_member_id IS NULL AND r.status = 'main'
    AND m.status = 'completed' AND m.score_a IS NOT NULL AND m.score_b IS NOT NULL
    AND m.voting_revealed_at IS NULL AND m.voting_closes_at > now()
    AND g.settings #> '{feature_toggles,voting}' IS DISTINCT FROM 'false'::jsonb
    AND EXISTS (SELECT 1 FROM public.match_registrations t
      WHERE t.match_id = m.id AND t.group_id = m.group_id AND t.member_id <> me.id
        AND t.status = 'main' AND NOT t.was_keeper)
    AND NOT EXISTS (SELECT 1 FROM public.match_ballot_progress(m.id, me.id) b
                    WHERE b.caller_voted OR b.actual_voters >= b.eligible_voters)
  ORDER BY m.kickoff_at DESC, m.id DESC LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.rpc_submit_match_ratings(
  p_match_id uuid,
  p_ratings jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_voter_id uuid;
  v_item jsonb;
  v_target_id uuid;
  v_score numeric(3,1);
  v_attributes jsonb;
  v_is_mvp boolean;
  v_mvp_count integer := 0;
  v_target_ids uuid[] := ARRAY[]::uuid[];
  v_saved_count integer := 0;
  v_eligible_voters integer;
  v_actual_voters integer;
  v_auto_revealed boolean := false;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF jsonb_typeof(p_ratings) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Geçersiz oylama bilgisi.';
  END IF;

  IF jsonb_array_length(p_ratings) > 29 THEN
    RAISE EXCEPTION 'En fazla 29 oyuncu puanlayabilirsin.';
  END IF;

  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF v_match.status <> 'completed' OR v_match.voting_closes_at IS NULL
     OR EXISTS (
       SELECT 1 FROM public.groups g WHERE g.id = v_match.group_id
       AND g.settings #> '{feature_toggles,voting}' = 'false'::jsonb
     ) THEN
    RAISE EXCEPTION 'Oylama yalnızca tamamlanan maçlar için açıktır.';
  END IF;

  IF v_match.voting_revealed_at IS NOT NULL OR (v_match.voting_closes_at IS NOT NULL AND v_match.voting_closes_at <= now()) THEN
    RAISE EXCEPTION 'Bu maçın oylama süresi sona erdi.';
  END IF;

  v_voter_id := public.current_member_id(v_match.group_id);
  IF v_voter_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.match_registrations
    WHERE match_id = p_match_id
      AND member_id = v_voter_id
      AND status = 'main'
  ) THEN
    RAISE EXCEPTION 'Yalnızca bu maçta oynayan oyuncular oy kullanabilir.';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    v_target_id := (v_item ->> 'target_member_id')::uuid;
    v_attributes := (v_item -> 'attributes') - 'goalkeeping';
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    IF v_target_id IS NULL OR v_target_id = v_voter_id THEN
      RAISE EXCEPTION 'Kendinize oy veremezsiniz.';
    END IF;

    IF v_target_id = ANY(v_target_ids) THEN
      RAISE EXCEPTION 'Her oyuncu yalnızca bir kez puanlanabilir.';
    END IF;
    v_target_ids := array_append(v_target_ids, v_target_id);

    IF NOT abonman_private.valid_player_scores(v_attributes, 1) THEN
      RAISE EXCEPTION 'Beş başlık için 1 ile 10 arasında puan seçin.';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.match_registrations
      WHERE match_id = p_match_id
        AND group_id = v_match.group_id AND member_id = v_target_id
        AND status = 'main' AND NOT was_keeper
    ) THEN
      RAISE EXCEPTION 'Yalnızca maçta oynayan saha oyuncularını puanlayabilirsin.';
    END IF;

    IF v_is_mvp THEN
      v_mvp_count := v_mvp_count + 1;
    END IF;
  END LOOP;

  IF v_mvp_count > 1 THEN
    RAISE EXCEPTION 'Maçın oyuncusu olarak en fazla bir kişi seçebilirsin.';
  END IF;

  DELETE FROM abonman_private.match_abstentions
  WHERE match_id = p_match_id AND member_id = v_voter_id;
  IF cardinality(v_target_ids) = 0 THEN
    INSERT INTO abonman_private.match_abstentions(match_id, member_id)
    VALUES (p_match_id, v_voter_id);
  END IF;
  DELETE FROM public.match_ratings
  WHERE match_id = p_match_id AND voter_member_id = v_voter_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    v_target_id := (v_item ->> 'target_member_id')::uuid;
    v_attributes := (v_item -> 'attributes') - 'goalkeeping';
    v_score := round(abonman_private.field_score(v_attributes, NULL), 1);
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    INSERT INTO public.match_ratings (
      group_id, match_id, voter_member_id, target_member_id, score, is_mvp_vote, attributes
    ) VALUES (
      v_match.group_id, p_match_id, v_voter_id, v_target_id, v_score, v_is_mvp, v_attributes
    );

    v_saved_count := v_saved_count + 1;
  END LOOP;

  SELECT eligible_voters, actual_voters
  INTO v_eligible_voters, v_actual_voters
  FROM public.match_ballot_progress(p_match_id, NULL);

  IF v_eligible_voters > 0 AND v_actual_voters >= v_eligible_voters THEN
    PERFORM public.rpc_finalize_match_voting(p_match_id);
    v_auto_revealed := true;
  END IF;

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'saved_count', v_saved_count,
    'voters_count', v_actual_voters,
    'eligible_voters_count', v_eligible_voters,
    'auto_revealed', v_auto_revealed
  );
END;
$$;

-- Native 1.00..10.00 MVP breakdown: removes x2 multiplier, uses mr.was_keeper,
-- and drops voter.user_id IS NOT NULL so departed/deleted voters' ballots stay consistent.
CREATE OR REPLACE FUNCTION public.match_mvp_breakdown(p_match_id uuid, p_recorded_mvp_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_settings jsonb;
  v_weights jsonb;
  v_w_rating numeric;
  v_w_goal numeric;
  v_w_assist numeric;
  v_w_win numeric;
  v_w_mvp_share numeric;
  v_winning_team text;
  v_mvp_member_id uuid;
  v_breakdown jsonb;
BEGIN
  SELECT * INTO STRICT v_match FROM public.matches WHERE id = p_match_id;

  SELECT settings INTO v_settings FROM public.groups WHERE id = v_match.group_id;
  v_weights := COALESCE(v_settings -> 'mvp_weights', '{}'::jsonb);

  v_w_rating    := COALESCE((v_weights ->> 'rating')::numeric, 1);
  v_w_goal      := COALESCE((v_weights ->> 'goal')::numeric, 1);
  v_w_assist    := COALESCE((v_weights ->> 'assist')::numeric, 0.5);
  v_w_win       := COALESCE((v_weights ->> 'win')::numeric, 0.5);
  v_w_mvp_share := COALESCE((v_weights ->> 'mvp_vote_share')::numeric, 2);

  IF v_match.score_a IS NOT NULL AND v_match.score_b IS NOT NULL THEN
    IF v_match.score_a > v_match.score_b THEN
      v_winning_team := 'A';
    ELSIF v_match.score_b > v_match.score_a THEN
      v_winning_team := 'B';
    END IF;
  END IF;

  WITH participants AS (
    SELECT
      mr.member_id,
      mr.team,
      COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS display_name,
      p.avatar_url,
      COALESCE(p.primary_position, gm.guest_position, gm.last_position, 'ORT') AS position
    FROM public.match_registrations mr
    JOIN public.group_members gm ON gm.id = mr.member_id
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE mr.match_id = p_match_id
      AND mr.status = 'main'
      AND NOT mr.was_keeper
      AND gm.group_id = v_match.group_id
  ),
  valid_ratings AS (
    SELECT r.*
    FROM public.match_ratings r
    JOIN public.match_registrations p_voter ON p_voter.member_id = r.voter_member_id
      AND p_voter.match_id = r.match_id AND p_voter.group_id = r.group_id AND p_voter.status = 'main'
    JOIN participants p_target ON p_target.member_id = r.target_member_id
    JOIN public.group_members voter ON voter.id = r.voter_member_id
    WHERE r.match_id = p_match_id AND r.group_id = v_match.group_id
      AND NOT voter.is_guest
      AND voter.merged_into_member_id IS NULL
  ),
  rating_agg AS (
    SELECT
      r.target_member_id AS member_id,
      round(avg(abonman_private.field_score(r.attributes, r.score))::numeric, 2) AS avg_rating,
      count(*)::integer AS rating_count,
      count(*) FILTER (WHERE r.is_mvp_vote)::integer AS mvp_votes
    FROM valid_ratings r
    GROUP BY r.target_member_id
  ),
  total_mvp AS (
    SELECT GREATEST(count(*) FILTER (WHERE is_mvp_vote), 0)::numeric AS total_mvp_votes
    FROM valid_ratings
  ),
  goal_agg AS (
    SELECT scorer_member_id AS member_id, count(*)::integer AS goals
    FROM public.match_goals
    WHERE match_id = p_match_id
    GROUP BY scorer_member_id
  ),
  assist_agg AS (
    SELECT assist_member_id AS member_id, count(*)::integer AS assists
    FROM public.match_goals
    WHERE match_id = p_match_id
      AND assist_member_id IS NOT NULL
    GROUP BY assist_member_id
  ),
  scored AS (
    SELECT
      pt.member_id,
      pt.display_name,
      pt.avatar_url,
      pt.position,
      pt.team,
      COALESCE(ra.avg_rating, 0)::numeric AS avg_rating,
      COALESCE(ra.rating_count, 0) AS rating_count,
      COALESCE(ra.mvp_votes, 0) AS mvp_votes,
      CASE
        WHEN tm.total_mvp_votes > 0 THEN round(COALESCE(ra.mvp_votes, 0)::numeric / tm.total_mvp_votes, 4)
        ELSE 0::numeric
      END AS mvp_vote_share,
      COALESCE(ga.goals, 0) AS goals,
      COALESCE(aa.assists, 0) AS assists,
      CASE WHEN v_winning_team IS NOT NULL AND pt.team = v_winning_team THEN 1 ELSE 0 END AS won
    FROM participants pt
    CROSS JOIN total_mvp tm
    LEFT JOIN rating_agg ra ON ra.member_id = pt.member_id
    LEFT JOIN goal_agg ga ON ga.member_id = pt.member_id
    LEFT JOIN assist_agg aa ON aa.member_id = pt.member_id
  ),
  ranked AS (
    SELECT
      s.*,
      round(
        s.avg_rating * v_w_rating
        + s.goals * v_w_goal
        + s.assists * v_w_assist
        + s.won * v_w_win
        + s.mvp_vote_share * v_w_mvp_share,
        2
      ) AS total_points,
      row_number() OVER (
        ORDER BY
          (s.avg_rating * v_w_rating
            + s.goals * v_w_goal
            + s.assists * v_w_assist
            + s.won * v_w_win
            + s.mvp_vote_share * v_w_mvp_share) DESC,
          s.mvp_votes DESC,
          s.avg_rating DESC,
          s.goals DESC,
          s.assists DESC,
          s.display_name ASC,
          s.member_id ASC
      ) AS rn
    FROM scored s WHERE s.rating_count > 0
  )
  SELECT
    COALESCE((max(member_id::text) FILTER (WHERE member_id = p_recorded_mvp_id))::uuid,
      (max(member_id::text) FILTER (WHERE rn = 1 AND rating_count > 0))::uuid),
    COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'member_id', member_id,
          'display_name', display_name,
          'avatar_url', avatar_url,
          'position', position,
          'team', team,
          'avg_rating', avg_rating,
          'rating_count', rating_count,
          'mvp_votes', mvp_votes,
          'mvp_vote_share', mvp_vote_share,
          'goals', goals,
          'assists', assists,
          'won', won = 1,
          'total_points', total_points,
          'is_mvp', CASE WHEN EXISTS (SELECT 1 FROM ranked x WHERE x.member_id = p_recorded_mvp_id) THEN member_id = p_recorded_mvp_id ELSE rn = 1 END
        )
        ORDER BY rn ASC
      ),
      '[]'::jsonb
    )
  INTO v_mvp_member_id, v_breakdown
  FROM ranked;

  RETURN jsonb_build_object(
    'mvp_member_id', v_mvp_member_id,
    'weights', jsonb_build_object(
      'rating', v_w_rating,
      'goal', v_w_goal,
      'assist', v_w_assist,
      'win', v_w_win,
      'mvp_vote_share', v_w_mvp_share
    ),
    'breakdown', v_breakdown
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_get_field_cards(p_group_id uuid)
RETURNS TABLE (
  member_id uuid, user_id uuid, is_guest boolean, role text, display_name text, username text,
  avatar_url text, shirt_number integer, primary_position text, secondary_position text,
  positions text[], dominant_foot text, pace numeric, shooting numeric, passing numeric,
  defending numeric, physical numeric, overall numeric, vote_count integer,
  initial_ratings jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.is_group_member(p_group_id) THEN RAISE EXCEPTION 'Bu gruba üye değilsiniz.'; END IF;

  RETURN QUERY
  WITH peer AS (
    SELECT r.target_member_id AS player_id,
      round(avg((r.attributes ->> 'pace')::numeric), 2) AS pace,
      round(avg((r.attributes ->> 'shooting')::numeric), 2) AS shooting,
      round(avg((r.attributes ->> 'passing')::numeric), 2) AS passing,
      round(avg((r.attributes ->> 'defending')::numeric), 2) AS defending,
      round(avg((r.attributes ->> 'physical')::numeric), 2) AS physical,
      count(*)::integer AS votes
    FROM abonman_private.revealed_match_ratings r
    WHERE r.group_id = p_group_id AND r.attributes IS NOT NULL
    GROUP BY r.target_member_id
  ), cards AS (
    SELECT gm.id AS player_id, gm.user_id, gm.is_guest, gm.role,
      COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS name, p.username, p.avatar_url, p.shirt_number,
      COALESCE(p.primary_position, gm.guest_position, gm.last_position, 'ORT') AS main_position, p.secondary_position,
      COALESCE(p.positions, ARRAY[COALESCE(gm.guest_position, gm.last_position, 'ORT')]) AS positions,
      COALESCE(p.dominant_foot, 'Sağ') AS foot,
      COALESCE(a.pace, (i.attributes ->> 'pace')::numeric, 0) AS pace,
      COALESCE(a.shooting, (i.attributes ->> 'shooting')::numeric, 0) AS shooting,
      COALESCE(a.passing, (i.attributes ->> 'passing')::numeric, 0) AS passing,
      COALESCE(a.defending, (i.attributes ->> 'defending')::numeric, 0) AS defending,
      COALESCE(a.physical, (i.attributes ->> 'physical')::numeric, 0) AS physical,
      COALESCE(a.votes, 0) AS votes,
      CASE WHEN public.is_group_admin(p_group_id) THEN i.attributes - 'goalkeeping' END AS initial
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    LEFT JOIN peer a ON a.player_id = gm.id
    LEFT JOIN abonman_private.initial_player_ratings i ON i.member_id = gm.id
    WHERE gm.group_id = p_group_id AND gm.merged_into_member_id IS NULL
  )
  SELECT c.player_id, c.user_id, c.is_guest, c.role, c.name, c.username, c.avatar_url, c.shirt_number,
    c.main_position, c.secondary_position, c.positions, c.foot,
    CASE WHEN c.main_position <> 'KL' THEN c.pace END,
    CASE WHEN c.main_position <> 'KL' THEN c.shooting END,
    CASE WHEN c.main_position <> 'KL' THEN c.passing END,
    CASE WHEN c.main_position <> 'KL' THEN c.defending END,
    CASE WHEN c.main_position <> 'KL' THEN c.physical END,
    CASE WHEN c.main_position <> 'KL' THEN round((c.pace + c.shooting + c.passing + c.defending + c.physical) / 5, 2) END,
    c.votes, CASE WHEN c.main_position <> 'KL' THEN c.initial END
  FROM cards c ORDER BY c.name, c.player_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_get_roster_form(p_group_id uuid)
RETURNS TABLE (
  member_id uuid, is_guest boolean, role text, display_name text, username text,
  avatar_url text, shirt_number integer, positions text[],
  recent_form text[], avg_rating numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  RETURN QUERY
  WITH appearances AS (
    SELECT r.member_id AS player, m.id AS fixture,
      row_number() OVER (
        PARTITION BY r.member_id ORDER BY m.kickoff_at DESC, m.id
      ) AS recency,
      CASE
        WHEN m.score_a IS NULL OR m.score_b IS NULL OR r.team IS NULL THEN '—'
        WHEN m.score_a = m.score_b THEN 'B'
        WHEN (r.team = 'A') = (m.score_a > m.score_b) THEN 'G'
        ELSE 'M'
      END AS result
    FROM public.matches m
    JOIN public.match_registrations r ON r.match_id = m.id AND r.group_id = m.group_id
    WHERE m.group_id = p_group_id AND m.status = 'completed' AND r.status = 'main'
  ), last_three AS MATERIALIZED (
    SELECT * FROM appearances WHERE recency <= 3
  ), per_match AS (
    SELECT a.player, a.fixture,
      avg(abonman_private.field_score(v.attributes, v.score)) AS points
    FROM last_three a
    JOIN abonman_private.revealed_match_ratings v
      ON v.group_id = p_group_id AND v.match_id = a.fixture AND v.target_member_id = a.player
    GROUP BY a.player, a.fixture
  ), form AS (
    SELECT a.player, array_agg(a.result ORDER BY a.recency DESC) AS results,
           round(avg(p.points), 2) AS average
    FROM last_three a
    LEFT JOIN per_match p ON p.player = a.player AND p.fixture = a.fixture
    GROUP BY a.player
  )
  SELECT gm.id, gm.is_guest, gm.role, COALESCE(pr.display_name, gm.guest_name, 'Oyuncu'),
         pr.username, pr.avatar_url, pr.shirt_number,
         COALESCE(pr.positions, ARRAY[COALESCE(gm.guest_position, gm.last_position, 'ORT')]),
         COALESCE(f.results, ARRAY[]::text[]), f.average
  FROM public.group_members gm
  LEFT JOIN public.profiles pr ON pr.id = gm.user_id
  LEFT JOIN form f ON f.player = gm.id
  WHERE gm.group_id = p_group_id AND gm.merged_into_member_id IS NULL
    AND (gm.user_id IS NOT NULL OR gm.is_guest);
END;
$$;

-- Updated rpc_get_leaderboard: native 1.00..10.00 scores, preserves last_position,
-- and joins members directly for duos instead of N+1 member_display_name() calls.
CREATE OR REPLACE FUNCTION public.rpc_get_leaderboard(
  p_group_id uuid,
  p_season_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_completed_count integer;
  v_players jsonb;
  v_duos jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  SELECT count(*)::integer INTO v_completed_count
  FROM public.matches m
  WHERE m.group_id = p_group_id
    AND m.status = 'completed'
    AND (p_season_id IS NULL OR m.season_id = p_season_id);

  WITH scoped_matches AS (
    SELECT
      m.id,
      m.kickoff_at,
      m.status,
      m.score_a,
      m.score_b,
      CASE WHEN m.status = 'completed' AND m.voting_closes_at <= now()
        THEN COALESCE(m.mvp_member_id, (public.match_mvp_breakdown(m.id) ->> 'mvp_member_id')::uuid)
        ELSE m.mvp_member_id
      END AS mvp_member_id,
      (
        m.voting_revealed_at IS NOT NULL
        OR (m.voting_closes_at IS NOT NULL AND m.voting_closes_at <= now())
      ) AS is_voting_revealed
    FROM public.matches m
    WHERE m.group_id = p_group_id
      AND m.status <> 'cancelled'
      AND (p_season_id IS NULL OR m.season_id = p_season_id)
  ),
  members AS (
    SELECT
      gm.id AS member_id,
      gm.user_id,
      gm.is_guest,
      COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS display_name,
      p.username,
      p.avatar_url,
      COALESCE(p.primary_position, gm.guest_position, gm.last_position, 'ORT') AS primary_position,
      p.shirt_number
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE gm.group_id = p_group_id
      AND gm.merged_into_member_id IS NULL
  ),
  played AS (
    SELECT
      mr.member_id,
      sm.id AS match_id,
      sm.kickoff_at,
      mr.team,
      CASE
        WHEN sm.score_a IS NULL OR sm.score_b IS NULL OR mr.team IS NULL THEN NULL
        WHEN (mr.team = 'A' AND sm.score_a > sm.score_b) OR (mr.team = 'B' AND sm.score_b > sm.score_a) THEN 'G'
        WHEN sm.score_a = sm.score_b THEN 'B'
        ELSE 'M'
      END AS outcome
    FROM public.match_registrations mr
    JOIN scoped_matches sm ON sm.id = mr.match_id
    WHERE sm.status = 'completed'
      AND mr.status = 'main'
  ),
  match_agg AS (
    SELECT
      pl.member_id,
      count(*)::integer AS matches_played,
      count(*) FILTER (WHERE pl.outcome = 'G')::integer AS wins,
      count(*) FILTER (WHERE pl.outcome = 'B')::integer AS draws,
      count(*) FILTER (WHERE pl.outcome = 'M')::integer AS losses
    FROM played pl
    GROUP BY pl.member_id
  ),
  recent_five AS (
    SELECT
      sub.member_id,
      jsonb_agg(sub.outcome ORDER BY sub.kickoff_at ASC) AS recent_form
    FROM (
      SELECT
        pl.member_id,
        pl.outcome,
        pl.kickoff_at,
        row_number() OVER (PARTITION BY pl.member_id ORDER BY pl.kickoff_at DESC) AS rn
      FROM played pl
      WHERE pl.outcome IS NOT NULL
    ) sub
    WHERE sub.rn <= 5
    GROUP BY sub.member_id
  ),
  goals_agg AS (
    SELECT
      g.scorer_member_id AS member_id,
      count(*)::integer AS goals
    FROM public.match_goals g
    JOIN scoped_matches sm ON sm.id = g.match_id
    WHERE sm.status = 'completed'
      AND g.scorer_member_id IS NOT NULL
    GROUP BY g.scorer_member_id
  ),
  assists_agg AS (
    SELECT
      g.assist_member_id AS member_id,
      count(*)::integer AS assists
    FROM public.match_goals g
    JOIN scoped_matches sm ON sm.id = g.match_id
    WHERE sm.status = 'completed'
      AND g.assist_member_id IS NOT NULL
    GROUP BY g.assist_member_id
  ),
  mvp_agg AS (
    SELECT
      sm.mvp_member_id AS member_id,
      count(*)::integer AS mvps
    FROM scoped_matches sm
    WHERE sm.status = 'completed'
      AND sm.mvp_member_id IS NOT NULL
    GROUP BY sm.mvp_member_id
  ),
  match_ratings AS (
    SELECT r.target_member_id AS member_id, sm.id AS match_id, sm.kickoff_at,
      avg(abonman_private.field_score(r.attributes, r.score)) AS match_rating
    FROM abonman_private.revealed_match_ratings r
    JOIN scoped_matches sm ON sm.id = r.match_id
    GROUP BY r.target_member_id, sm.id, sm.kickoff_at
  ),
  ordered_ratings AS (
    SELECT mr.*,
      row_number() OVER (PARTITION BY member_id ORDER BY kickoff_at DESC, match_id DESC) AS rn
    FROM match_ratings mr
  ),
  rating_agg AS (
    SELECT member_id, round(avg(match_rating), 2) AS avg_rating,
      jsonb_agg(round(match_rating, 2) ORDER BY kickoff_at, match_id) FILTER (WHERE rn <= 5) AS rating_form
    FROM ordered_ratings
    GROUP BY member_id
  ),
  reliability_agg AS (
    SELECT
      mr.member_id,
      count(*) FILTER (WHERE mr.is_late_cancel = true)::integer AS late_cancels,
      count(*) FILTER (WHERE mr.status = 'no_show')::integer AS no_shows
    FROM public.match_registrations mr
    JOIN scoped_matches sm ON sm.id = mr.match_id
    GROUP BY mr.member_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'member_id', m.member_id,
        'user_id', m.user_id,
        'is_guest', m.is_guest,
        'display_name', m.display_name,
        'username', m.username,
        'avatar_url', m.avatar_url,
        'primary_position', m.primary_position,
        'shirt_number', m.shirt_number,
        'matches_played', COALESCE(ma.matches_played, 0),
        'wins', COALESCE(ma.wins, 0),
        'draws', COALESCE(ma.draws, 0),
        'losses', COALESCE(ma.losses, 0),
        'win_rate', CASE
          WHEN COALESCE(ma.wins, 0) + COALESCE(ma.draws, 0) + COALESCE(ma.losses, 0) > 0
          THEN round((COALESCE(ma.wins, 0)::numeric / (COALESCE(ma.wins, 0) + COALESCE(ma.draws, 0) + COALESCE(ma.losses, 0))) * 100, 1)
          ELSE 0
        END,
        'goals', COALESCE(ga.goals, 0),
        'assists', COALESCE(aa.assists, 0),
        'mvps', COALESCE(mv.mvps, 0),
        'avg_rating', ra.avg_rating,
        'rating_form', COALESCE(ra.rating_form, '[]'::jsonb),
        'recent_form', COALESCE(rf.recent_form, '[]'::jsonb),
        'late_cancels', COALESCE(rel.late_cancels, 0),
        'no_shows', COALESCE(rel.no_shows, 0),
        'attendance_rate', CASE
          WHEN (COALESCE(ma.matches_played, 0) + COALESCE(rel.late_cancels, 0) + COALESCE(rel.no_shows, 0)) > 0
          THEN round((COALESCE(ma.matches_played, 0)::numeric / (COALESCE(ma.matches_played, 0) + COALESCE(rel.late_cancels, 0) + COALESCE(rel.no_shows, 0))) * 100, 1)
          ELSE NULL
        END
      )
      ORDER BY
        COALESCE(ma.matches_played, 0) DESC,
        COALESCE(ma.wins, 0) DESC,
        COALESCE(ga.goals, 0) DESC,
        m.display_name ASC
    ),
    '[]'::jsonb
  )
  INTO v_players
  FROM members m
  LEFT JOIN match_agg ma ON ma.member_id = m.member_id
  LEFT JOIN recent_five rf ON rf.member_id = m.member_id
  LEFT JOIN goals_agg ga ON ga.member_id = m.member_id
  LEFT JOIN assists_agg aa ON aa.member_id = m.member_id
  LEFT JOIN mvp_agg mv ON mv.member_id = m.member_id
  LEFT JOIN rating_agg ra ON ra.member_id = m.member_id
  LEFT JOIN reliability_agg rel ON rel.member_id = m.member_id;

  -- Teammate duos joined directly to group_members + profiles (no N+1 member_display_name calls).
  WITH duo_matches AS (
    SELECT
      r1.member_id AS member_a_id,
      r2.member_id AS member_b_id,
      CASE
        WHEN (r1.team = 'A' AND m.score_a > m.score_b) OR (r1.team = 'B' AND m.score_b > m.score_a) THEN 'G'
        WHEN m.score_a = m.score_b THEN 'B'
        ELSE 'M'
      END AS outcome
    FROM public.matches m
    JOIN public.match_registrations r1
      ON r1.match_id = m.id
     AND r1.status = 'main'
     AND r1.team IS NOT NULL
    JOIN public.match_registrations r2
      ON r2.match_id = m.id
     AND r2.status = 'main'
     AND r2.team = r1.team
     AND r1.member_id < r2.member_id
    WHERE m.group_id = p_group_id
      AND m.status = 'completed'
      AND m.score_a IS NOT NULL
      AND m.score_b IS NOT NULL
      AND (p_season_id IS NULL OR m.season_id = p_season_id)
  ),
  duo_agg AS (
    SELECT
      dm.member_a_id,
      dm.member_b_id,
      count(*)::integer AS matches_together,
      count(*) FILTER (WHERE dm.outcome = 'G')::integer AS wins,
      count(*) FILTER (WHERE dm.outcome = 'B')::integer AS draws,
      count(*) FILTER (WHERE dm.outcome = 'M')::integer AS losses,
      round((count(*) FILTER (WHERE dm.outcome = 'G')::numeric / count(*)) * 100, 1) AS win_rate
    FROM duo_matches dm
    GROUP BY dm.member_a_id, dm.member_b_id
    HAVING count(*) >= 2
    ORDER BY win_rate DESC, wins DESC, matches_together DESC
    LIMIT 200
  ),
  member_names AS (
    SELECT
      gm.id AS member_id,
      COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS display_name
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE gm.group_id = p_group_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'member_a_id', da.member_a_id,
        'member_a_name', COALESCE(ma.display_name, 'Oyuncu'),
        'member_b_id', da.member_b_id,
        'member_b_name', COALESCE(mb.display_name, 'Oyuncu'),
        'matches_together', da.matches_together,
        'wins', da.wins,
        'draws', da.draws,
        'losses', da.losses,
        'win_rate', da.win_rate
      )
      ORDER BY da.win_rate DESC, da.wins DESC, da.matches_together DESC
    ),
    '[]'::jsonb
  )
  INTO v_duos
  FROM duo_agg da
  LEFT JOIN member_names ma ON ma.member_id = da.member_a_id
  LEFT JOIN member_names mb ON mb.member_id = da.member_b_id;

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'season_id', p_season_id,
    'completed_matches_count', v_completed_count,
    'players', v_players,
    'duos', v_duos
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. P1 Backend Fixes: rpc_merge_guest, rpc_finalize_expired_voting,
--    rpc_save_match_totals, Realtime & Indexes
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
  v_actor_id uuid;
  v_conflict record;
  v_promoted public.match_registrations%ROWTYPE;
  v_promoted_name text;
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

  IF NOT FOUND
     OR v_target.is_guest
     OR v_target.user_id IS NULL
     OR v_target.merged_into_member_id IS NOT NULL THEN
    RAISE EXCEPTION 'Hedef kayıtlı üye bulunamadı.';
  END IF;

  v_actor_id := public.current_member_id(v_guest.group_id);

  -- Lock all active matches where the guest is registered in deterministic order
  PERFORM 1
  FROM public.matches m
  WHERE m.group_id = v_guest.group_id
    AND m.status NOT IN ('completed', 'cancelled')
    AND EXISTS (
      SELECT 1 FROM public.match_registrations mr
      WHERE mr.match_id = m.id AND mr.member_id = p_guest_member_id
    )
  ORDER BY m.id
  FOR UPDATE;

  -- 1. match_registrations conflict resolution with waitlist promotion when a
  --    conflicting active 'main' guest slot is freed.
  FOR v_conflict IN
    SELECT
      mr_guest.id AS guest_reg_id,
      mr_guest.match_id,
      mr_guest.status AS guest_status,
      mr_guest.slot_type AS guest_slot_type,
      mr_guest.team AS guest_team,
      mr_target.status AS target_status,
      m.status AS match_status,
      m.gk_quota_enabled
    FROM public.match_registrations mr_guest
    JOIN public.match_registrations mr_target
      ON mr_target.match_id = mr_guest.match_id
     AND mr_target.member_id = p_target_member_id
    JOIN public.matches m ON m.id = mr_guest.match_id
    WHERE mr_guest.member_id = p_guest_member_id
      AND (mr_target.status IN ('main', 'waitlist') OR mr_guest.status NOT IN ('main', 'waitlist'))
    ORDER BY mr_guest.match_id
  LOOP
    DELETE FROM public.match_registrations WHERE id = v_conflict.guest_reg_id;

    IF v_conflict.guest_status = 'main'
       AND v_conflict.match_status NOT IN ('completed', 'cancelled') THEN
      SELECT * INTO v_promoted
      FROM public.match_registrations
      WHERE match_id = v_conflict.match_id
        AND status = 'waitlist'
        AND (NOT v_conflict.gk_quota_enabled OR slot_type = v_conflict.guest_slot_type)
      ORDER BY queue_order ASC
      LIMIT 1
      FOR UPDATE;

      IF FOUND THEN
        UPDATE public.match_registrations
        SET status = 'main',
            promoted_at = now(),
            team = CASE WHEN v_conflict.match_status = 'teams_ready' THEN v_conflict.guest_team ELSE NULL END
        WHERE id = v_promoted.id;

        v_promoted_name := public.member_display_name(v_promoted.member_id);
        INSERT INTO public.match_activity_log (
          match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
        ) VALUES (
          v_conflict.match_id,
          v_guest.group_id,
          v_actor_id,
          v_promoted.member_id,
          'promoted',
          format('Misafir kaydı birleştirildi → %s (Yedek #1) Asil Kadroya geçti.', v_promoted_name),
          jsonb_build_object(
            'reason', 'guest_merged',
            'guest_member_id', p_guest_member_id,
            'target_member_id', p_target_member_id,
            'promoted_member_id', v_promoted.member_id
          )
        );
      END IF;
    END IF;
  END LOOP;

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

  -- 5. Migrate initial_player_ratings when target lacks one and is not a primary keeper
  IF NOT abonman_private.is_keeper(p_target_member_id) THEN
    INSERT INTO abonman_private.initial_player_ratings (member_id, attributes)
    SELECT p_target_member_id, attributes
    FROM abonman_private.initial_player_ratings
    WHERE member_id = p_guest_member_id
    ON CONFLICT (member_id) DO NOTHING;
  END IF;

  DELETE FROM abonman_private.initial_player_ratings
  WHERE member_id = p_guest_member_id;

  -- 6. matches & match_activity_log references
  UPDATE public.matches SET mvp_member_id = p_target_member_id WHERE mvp_member_id = p_guest_member_id;
  UPDATE public.matches SET created_by = p_target_member_id WHERE created_by = p_guest_member_id;
  UPDATE public.match_activity_log SET actor_member_id = p_target_member_id WHERE actor_member_id = p_guest_member_id;
  UPDATE public.match_activity_log SET target_member_id = p_target_member_id WHERE target_member_id = p_guest_member_id;

  -- 7. Mark guest merged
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

-- Finalize expired voting windows (callable per-group by authenticated members
-- or globally by service_role / pg_cron).
CREATE OR REPLACE FUNCTION public.rpc_finalize_expired_voting(p_group_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_result jsonb;
  v_mvp_member_id uuid;
  v_mvp_name text;
  v_actual_voters integer;
  v_finalized_count integer := 0;
  v_match_ids uuid[] := ARRAY[]::uuid[];
BEGIN
  IF v_uid IS NOT NULL THEN
    IF p_group_id IS NULL OR NOT public.is_group_member(p_group_id) THEN
      RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
    END IF;
  END IF;

  FOR v_match IN
    SELECT *
    FROM public.matches
    WHERE status = 'completed'
      AND voting_closes_at IS NOT NULL
      AND voting_closes_at <= now()
      AND voting_revealed_at IS NULL
      AND (p_group_id IS NULL OR group_id = p_group_id)
    ORDER BY id
    FOR UPDATE SKIP LOCKED
  LOOP
    v_result := public.match_mvp_breakdown(v_match.id);
    v_mvp_member_id := (v_result ->> 'mvp_member_id')::uuid;

    SELECT actual_voters INTO v_actual_voters
    FROM public.match_ballot_progress(v_match.id, NULL);

    UPDATE public.matches
    SET mvp_member_id = v_mvp_member_id,
        voting_revealed_at = now(),
        updated_at = now()
    WHERE id = v_match.id;

    IF v_mvp_member_id IS NOT NULL THEN
      v_mvp_name := public.member_display_name(v_mvp_member_id);
      INSERT INTO public.match_activity_log (
        match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
      ) VALUES (
        v_match.id,
        v_match.group_id,
        NULL,
        v_mvp_member_id,
        'voting_finalized',
        format('Maç oylaması sonuçlandı. Maçın Oyuncusu: %s', v_mvp_name),
        jsonb_build_object(
          'mvp_member_id', v_mvp_member_id,
          'voters_count', COALESCE(v_actual_voters, 0),
          'reason', 'expired'
        )
      );
    END IF;

    v_finalized_count := v_finalized_count + 1;
    v_match_ids := array_append(v_match_ids, v_match.id);
  END LOOP;

  RETURN jsonb_build_object(
    'finalized_count', v_finalized_count,
    'match_ids', to_jsonb(v_match_ids)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_finalize_expired_voting(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_finalize_expired_voting(uuid) TO authenticated, service_role;

-- Touch matches.updated_at in rpc_save_match_totals so realtime viewers refresh.
CREATE OR REPLACE FUNCTION public.rpc_save_match_totals(p_group_id uuid, p_match_id uuid, p_changes jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  fixture public.matches%ROWTYPE;
  assists_enabled boolean;
  item record;
  g integer;
  a integer;
  assigned text;
  playing boolean;
  entry record;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Golleri ve asistleri yalnızca yöneticiler düzenleyebilir.';
  END IF;
  SELECT * INTO fixture FROM public.matches
    WHERE id = p_match_id AND group_id = p_group_id FOR UPDATE;
  IF NOT FOUND OR fixture.status = 'cancelled' THEN
    RAISE EXCEPTION 'Bu maçın istatistikleri düzenlenemiyor.';
  END IF;
  IF jsonb_typeof(p_changes) IS DISTINCT FROM 'array' OR jsonb_array_length(p_changes) NOT BETWEEN 1 AND 100
      OR EXISTS (SELECT 1 FROM jsonb_array_elements(p_changes) x
        GROUP BY x ->> 'team', (x ->> 'member_id')::uuid HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'Oyuncu listesini kontrol et.';
  END IF;
  SELECT settings #> '{feature_toggles,assists}' IS DISTINCT FROM 'false'::jsonb
    INTO assists_enabled FROM public.groups WHERE id = p_group_id;
  PERFORM 1 FROM public.match_goals WHERE match_id = p_match_id AND group_id = p_group_id FOR UPDATE;

  FOR item IN SELECT * FROM jsonb_to_recordset(p_changes) AS c(
    member_id uuid, team text, goals int, assists int, old_goals int, old_assists int
  ) LOOP
    IF item.team IS NULL OR item.team NOT IN ('A', 'B') OR item.member_id IS NULL
        OR item.goals IS NULL OR item.goals NOT BETWEEN 0 AND 99
        OR item.assists IS NULL OR item.assists NOT BETWEEN 0 AND 99 THEN
      RAISE EXCEPTION 'Gol ve asist sayıları 0 ile 99 arasında olmalı.';
    END IF;
    SELECT count(*) FILTER (WHERE scorer_member_id = item.member_id),
           count(*) FILTER (WHERE assist_member_id = item.member_id)
      INTO g, a FROM public.match_goals
      WHERE match_id = p_match_id AND group_id = p_group_id AND team = item.team;
    IF item.old_goals IS DISTINCT FROM g OR item.old_assists IS DISTINCT FROM a THEN
      RAISE EXCEPTION 'Kayıtlar değişti. Sayfayı yenileyip tekrar dene.';
    END IF;
    IF NOT assists_enabled AND item.assists <> a THEN
      RAISE EXCEPTION 'Bu grupta asist kaydı kapalı.';
    END IF;
    SELECT team, status = 'main' INTO assigned, playing
      FROM public.match_registrations
      WHERE match_id = p_match_id AND group_id = p_group_id AND member_id = item.member_id;
    IF (NOT COALESCE(playing, false) OR (assigned IS NOT NULL AND assigned <> item.team))
       AND (item.goals > g OR item.assists > a) THEN
      RAISE EXCEPTION 'Oyuncu bu takımın kadrosunda değil. Kadroyu yenileyip tekrar dene.';
    END IF;

    INSERT INTO public.match_goals (group_id, match_id, team, scorer_member_id)
      SELECT p_group_id, p_match_id, item.team, item.member_id FROM generate_series(1, item.goals - g);
    INSERT INTO public.match_goals (group_id, match_id, team, assist_member_id)
      SELECT p_group_id, p_match_id, item.team, item.member_id FROM generate_series(1, item.assists - a);

    FOR entry IN
      SELECT id, assist_member_id FROM public.match_goals
      WHERE match_id = p_match_id AND group_id = p_group_id AND team = item.team
        AND scorer_member_id = item.member_id
      ORDER BY assist_member_id IS NULL DESC, created_at DESC, id LIMIT greatest(0, g - item.goals)
    LOOP
      IF entry.assist_member_id IS NULL THEN
        DELETE FROM public.match_goals WHERE id = entry.id AND group_id = p_group_id;
      ELSE
        UPDATE public.match_goals SET scorer_member_id = NULL WHERE id = entry.id AND group_id = p_group_id;
      END IF;
    END LOOP;
    FOR entry IN
      SELECT id, scorer_member_id FROM public.match_goals
      WHERE match_id = p_match_id AND group_id = p_group_id AND team = item.team
        AND assist_member_id = item.member_id
      ORDER BY scorer_member_id IS NULL DESC, created_at DESC, id LIMIT greatest(0, a - item.assists)
    LOOP
      IF entry.scorer_member_id IS NULL THEN
        DELETE FROM public.match_goals WHERE id = entry.id AND group_id = p_group_id;
      ELSE
        UPDATE public.match_goals SET assist_member_id = NULL WHERE id = entry.id AND group_id = p_group_id;
      END IF;
    END LOOP;
  END LOOP;

  UPDATE public.matches
  SET updated_at = now()
  WHERE id = p_match_id AND group_id = p_group_id;
END;
$$;

-- Realtime DELETE event delivery on filtered subscriptions + match_goals publication.
ALTER TABLE public.matches REPLICA IDENTITY FULL;
ALTER TABLE public.match_registrations REPLICA IDENTITY FULL;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'match_goals'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.match_goals;
    END IF;
  END IF;
END;
$$;

-- Missing performance & lookup indexes.
CREATE INDEX IF NOT EXISTS auth_windows_started_idx
  ON abonman_private.auth_windows (started);

CREATE INDEX IF NOT EXISTS groups_invite_code_upper_idx
  ON public.groups (upper(invite_code));

CREATE INDEX IF NOT EXISTS match_ratings_match_target_idx
  ON public.match_ratings (match_id, target_member_id);

CREATE INDEX IF NOT EXISTS match_ratings_group_target_idx
  ON public.match_ratings (group_id, target_member_id);

CREATE INDEX IF NOT EXISTS matches_group_completed_kickoff_idx
  ON public.matches (group_id, kickoff_at DESC)
  WHERE status = 'completed';

CREATE INDEX IF NOT EXISTS matches_group_active_idx
  ON public.matches (group_id, id)
  WHERE status NOT IN ('completed', 'cancelled');

CREATE INDEX IF NOT EXISTS match_registrations_group_member_status_idx
  ON public.match_registrations (group_id, member_id, status);

CREATE INDEX IF NOT EXISTS match_goals_group_match_team_idx
  ON public.match_goals (group_id, match_id, team);

CREATE INDEX IF NOT EXISTS departed_members_user_id_idx
  ON abonman_private.departed_members (user_id);

CREATE INDEX IF NOT EXISTS match_abstentions_member_id_idx
  ON abonman_private.match_abstentions (member_id);
