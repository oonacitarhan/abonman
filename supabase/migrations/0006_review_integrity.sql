-- Keep private lookups and membership mutations behind their intended interfaces.
REVOKE EXECUTE ON FUNCTION public.rpc_resolve_login_email(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_resolve_login_email(text) TO service_role;
REVOKE EXECUTE ON FUNCTION public.member_display_name(uuid) FROM PUBLIC, anon, authenticated;
DROP POLICY group_members_update_owner_or_admin_member ON public.group_members;

ALTER POLICY group_members_insert_guest_admin ON public.group_members
  WITH CHECK (
    public.is_group_admin(group_id) AND is_guest AND user_id IS NULL
    AND role = 'member' AND merged_into_member_id IS NULL
  );

CREATE OR REPLACE FUNCTION public.set_group_id_from_match()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_group_id uuid;
BEGIN
  SELECT group_id INTO v_group_id FROM public.matches WHERE id = NEW.match_id;
  IF NOT FOUND OR (NEW.group_id IS NOT NULL AND NEW.group_id <> v_group_id) THEN
    RAISE EXCEPTION 'Maç bu gruba ait değil.';
  END IF;
  NEW.group_id := v_group_id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_match_registrations_update_group_id
  BEFORE UPDATE OF group_id, match_id ON public.match_registrations
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();
CREATE TRIGGER trg_match_activity_log_update_group_id
  BEFORE UPDATE OF group_id, match_id ON public.match_activity_log
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();
CREATE TRIGGER trg_match_goals_update_group_id
  BEFORE UPDATE OF group_id, match_id ON public.match_goals
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();
CREATE TRIGGER trg_match_ratings_update_group_id
  BEFORE UPDATE OF group_id, match_id ON public.match_ratings
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

CREATE FUNCTION public.check_match_group_references()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF (TG_OP = 'UPDATE' AND OLD.group_id IS DISTINCT FROM NEW.group_id)
     OR (NEW.venue_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.venues WHERE id = NEW.venue_id AND group_id = NEW.group_id
     ))
     OR (NEW.season_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.seasons WHERE id = NEW.season_id AND group_id = NEW.group_id
     )) THEN
    RAISE EXCEPTION 'Maç, saha ve sezon aynı gruba ait olmalıdır.';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_matches_check_group_references
  BEFORE INSERT OR UPDATE OF group_id, venue_id, season_id ON public.matches
  FOR EACH ROW EXECUTE FUNCTION public.check_match_group_references();
REVOKE EXECUTE ON FUNCTION public.check_match_group_references() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.check_member_group_references()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_member_ids uuid[];
BEGIN
  CASE TG_TABLE_NAME
    WHEN 'match_registrations' THEN v_member_ids := ARRAY[NEW.member_id];
    WHEN 'match_activity_log' THEN v_member_ids := ARRAY[NEW.actor_member_id, NEW.target_member_id];
    WHEN 'match_goals' THEN v_member_ids := ARRAY[NEW.scorer_member_id, NEW.assist_member_id];
    WHEN 'matches' THEN v_member_ids := ARRAY[NEW.created_by, NEW.mvp_member_id];
    ELSE v_member_ids := ARRAY[NEW.voter_member_id, NEW.target_member_id];
  END CASE;

  IF EXISTS (
    SELECT 1 FROM unnest(v_member_ids) AS member_id
    WHERE member_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.group_members gm WHERE gm.id = member_id AND gm.group_id = NEW.group_id
    )
  ) THEN
    RAISE EXCEPTION 'Oyuncu bu gruba ait değil.';
  END IF;
  RETURN NEW;
END;
$$;

-- PostgreSQL runs triggers with the same timing in name order. Check member
-- references after the existing triggers populate group_id from the match.
CREATE TRIGGER trg_validate_match_members
  BEFORE INSERT OR UPDATE OF group_id, created_by, mvp_member_id ON public.matches
  FOR EACH ROW EXECUTE FUNCTION public.check_member_group_references();
CREATE TRIGGER trg_validate_registration_members
  BEFORE INSERT OR UPDATE OF group_id, member_id ON public.match_registrations
  FOR EACH ROW EXECUTE FUNCTION public.check_member_group_references();
CREATE TRIGGER trg_validate_activity_members
  BEFORE INSERT OR UPDATE OF group_id, actor_member_id, target_member_id ON public.match_activity_log
  FOR EACH ROW EXECUTE FUNCTION public.check_member_group_references();
CREATE TRIGGER trg_validate_goal_members
  BEFORE INSERT OR UPDATE OF group_id, scorer_member_id, assist_member_id ON public.match_goals
  FOR EACH ROW EXECUTE FUNCTION public.check_member_group_references();
CREATE TRIGGER trg_validate_rating_members
  BEFORE INSERT OR UPDATE OF group_id, voter_member_id, target_member_id ON public.match_ratings
  FOR EACH ROW EXECUTE FUNCTION public.check_member_group_references();
CREATE TRIGGER trg_validate_attribute_vote_members
  BEFORE INSERT OR UPDATE OF group_id, voter_member_id, target_member_id ON public.player_attribute_votes
  FOR EACH ROW EXECUTE FUNCTION public.check_member_group_references();
REVOKE EXECUTE ON FUNCTION public.check_member_group_references() FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.rpc_add_guest_to_match(
  p_match_id uuid, p_group_id uuid, p_name text, p_position text, p_slot_type text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_guest_id uuid;
BEGIN
  IF NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Misafir eklemek için yönetici yetkisi gerekir.';
  END IF;

  PERFORM 1 FROM public.matches WHERE id = p_match_id AND group_id = p_group_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF p_name IS NULL OR char_length(btrim(p_name)) NOT BETWEEN 2 AND 50
     OR p_position IS NULL OR p_position NOT IN ('KL', 'DEF', 'ORT', 'FOR')
     OR p_slot_type IS NULL OR p_slot_type NOT IN ('gk', 'outfield') THEN
    RAISE EXCEPTION 'Misafir bilgisi geçersiz.';
  END IF;

  INSERT INTO public.group_members (group_id, is_guest, guest_name, guest_position)
  VALUES (p_group_id, true, btrim(p_name), p_position)
  RETURNING id INTO v_guest_id;

  RETURN public.rpc_join_match(p_match_id, p_slot_type, v_guest_id);
END;
$$;

CREATE FUNCTION public.rpc_save_match_teams(
  p_match_id uuid, p_group_id uuid, p_team_a_name text, p_team_a_color text,
  p_team_b_name text, p_team_b_color text, p_publish boolean, p_assignments jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_updated integer;
  v_team_a_count integer;
  v_team_b_count integer;
  v_recipients uuid[];
BEGIN
  IF NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Takımları düzenlemek için yönetici yetkisi gerekir.';
  END IF;

  SELECT * INTO v_match FROM public.matches
  WHERE id = p_match_id AND group_id = p_group_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;
  IF v_match.status IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'Tamamlanan veya iptal edilen maçın takımları değiştirilemez.';
  END IF;
  IF p_publish IS NULL OR jsonb_typeof(p_assignments) IS DISTINCT FROM 'array'
     OR p_team_a_name IS NULL OR char_length(btrim(p_team_a_name)) NOT BETWEEN 1 AND 40
     OR p_team_b_name IS NULL OR char_length(btrim(p_team_b_name)) NOT BETWEEN 1 AND 40
     OR p_team_a_color IS NULL OR p_team_a_color !~ '^#[0-9a-fA-F]{6}$'
     OR p_team_b_color IS NULL OR p_team_b_color !~ '^#[0-9a-fA-F]{6}$' THEN
    RAISE EXCEPTION 'Takım bilgileri geçersiz.';
  END IF;

  UPDATE public.match_registrations AS r
  SET team = a.team, pitch_x = round(a."pitchX", 2), pitch_y = round(a."pitchY", 2)
  FROM jsonb_to_recordset(p_assignments) AS a(
    "registrationId" uuid, "memberId" uuid, team text, "pitchX" numeric, "pitchY" numeric
  )
  WHERE r.match_id = p_match_id AND r.group_id = p_group_id AND r.status = 'main'
    AND r.id = a."registrationId" AND r.member_id = a."memberId";
  GET DIAGNOSTICS v_updated = ROW_COUNT;

  IF v_updated <> jsonb_array_length(p_assignments) OR v_updated <> (
    SELECT count(*) FROM public.match_registrations
    WHERE match_id = p_match_id AND status = 'main'
  ) THEN
    RAISE EXCEPTION 'Kadro değişti. Takımları yenileyip tekrar deneyin.';
  END IF;

  SELECT count(*) FILTER (WHERE team = 'A'), count(*) FILTER (WHERE team = 'B'),
         array_agg(gm.user_id) FILTER (WHERE gm.user_id IS NOT NULL AND NOT gm.is_guest)
  INTO v_team_a_count, v_team_b_count, v_recipients
  FROM public.match_registrations r
  JOIN public.group_members gm ON gm.id = r.member_id AND gm.group_id = p_group_id
  WHERE r.match_id = p_match_id AND r.status = 'main';

  IF p_publish AND (v_team_a_count = 0 OR v_team_b_count = 0
     OR v_team_a_count + v_team_b_count <> v_updated
     OR greatest(v_team_a_count, v_team_b_count) > v_match.players_per_side) THEN
    RAISE EXCEPTION 'Yayınlamak için kadrodaki oyuncuları iki takıma yerleştirin.';
  END IF;

  UPDATE public.matches
  SET team_a_name = btrim(p_team_a_name), team_a_color = p_team_a_color,
      team_b_name = btrim(p_team_b_name), team_b_color = p_team_b_color,
      status = CASE WHEN p_publish THEN 'teams_ready' ELSE status END
  WHERE id = p_match_id RETURNING * INTO v_match;

  INSERT INTO public.match_activity_log (match_id, group_id, actor_member_id, event_type, message_tr, metadata)
  VALUES (p_match_id, p_group_id, public.current_member_id(p_group_id),
    CASE WHEN p_publish THEN 'teams_published' ELSE 'teams_updated' END,
    CASE WHEN p_publish THEN format('Takımlar yayınlandı: %s (%s) vs %s (%s)',
      v_match.team_a_name, v_team_a_count, v_match.team_b_name, v_team_b_count)
    ELSE format('Takım dizilişi güncellendi: %s vs %s', v_match.team_a_name, v_match.team_b_name) END,
    jsonb_build_object('team_a_name', v_match.team_a_name, 'team_b_name', v_match.team_b_name,
                       'team_a_count', v_team_a_count, 'team_b_count', v_team_b_count));

  RETURN jsonb_build_object('status', v_match.status, 'title', v_match.title,
    'user_ids', CASE WHEN p_publish THEN COALESCE(to_jsonb(v_recipients), '[]'::jsonb) ELSE '[]'::jsonb END);
END;
$$;

-- A shared browser can transfer its subscription using its existing key pair.
CREATE FUNCTION public.rpc_save_push_subscription(
  p_endpoint text, p_p256dh text, p_auth text, p_preferences jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_group_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT group_id INTO v_group_id FROM public.group_members
  WHERE user_id = v_user_id AND merged_into_member_id IS NULL
  ORDER BY joined_at LIMIT 1;

  INSERT INTO public.push_subscriptions AS current_sub (
    user_id, group_id, endpoint, p256dh, auth, preferences
  ) VALUES (v_user_id, v_group_id, p_endpoint, p_p256dh, p_auth, p_preferences)
  ON CONFLICT (endpoint) DO UPDATE SET
    user_id = EXCLUDED.user_id, group_id = EXCLUDED.group_id, p256dh = EXCLUDED.p256dh,
    auth = EXCLUDED.auth, preferences = EXCLUDED.preferences
  WHERE current_sub.user_id = EXCLUDED.user_id
     OR (current_sub.p256dh = EXCLUDED.p256dh AND current_sub.auth = EXCLUDED.auth);

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bildirim aboneliği doğrulanamadı.';
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_add_guest_to_match(uuid, uuid, text, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rpc_save_match_teams(uuid, uuid, text, text, text, text, boolean, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rpc_save_push_subscription(text, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_add_guest_to_match(uuid, uuid, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_save_match_teams(uuid, uuid, text, text, text, text, boolean, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_save_push_subscription(text, text, text, jsonb) TO authenticated;
