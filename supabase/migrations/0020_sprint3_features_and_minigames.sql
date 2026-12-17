-- ============================================================================
-- 0020_sprint3_features_and_minigames.sql
-- Sprint 3 backend: Kaptan Draftı, Maç İddiası (Tahmin Ligi), Kim Bu? &
-- Hangisi Daha Yüksek?, Gizli Görev, H2H & Rivalries, Sezon Özeti (Wrapped),
-- Rozetler & Seriler, Saha Hesabı, Hava Durumu coords, Yol Üstü (Carpool),
-- Taktik Tahtası+ & Kenardan Canlı Skor, Saat Anketi, Push & Outbox, pg_cron.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Kaptan Draftı (Live Snake Draft)
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_drafts (
  match_id uuid PRIMARY KEY REFERENCES public.matches(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  captain_a_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  captain_b_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'completed', 'cancelled')),
  turn_team text NOT NULL DEFAULT 'A' CHECK (turn_team IN ('A', 'B')),
  pick_index integer NOT NULL DEFAULT 0 CHECK (pick_index >= 0),
  turn_seconds integer NOT NULL DEFAULT 20 CHECK (turn_seconds BETWEEN 10 AND 120),
  turn_deadline_at timestamptz NOT NULL,
  picks jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_by uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_drafts_distinct_captains_chk CHECK (captain_a_member_id <> captain_b_member_id)
);

CREATE INDEX match_drafts_group_status_idx ON public.match_drafts (group_id, status);

CREATE TRIGGER trg_match_drafts_updated_at
  BEFORE UPDATE ON public.match_drafts
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_match_drafts_group_id
  BEFORE INSERT OR UPDATE OF group_id, match_id ON public.match_drafts
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

ALTER TABLE public.match_drafts ENABLE ROW LEVEL SECURITY;

CREATE POLICY match_drafts_select_member ON public.match_drafts
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

ALTER TABLE public.match_drafts REPLICA IDENTITY FULL;

CREATE OR REPLACE FUNCTION public.rpc_start_captain_draft(
  p_match_id uuid,
  p_captain_a_member_id uuid,
  p_captain_b_member_id uuid,
  p_turn_seconds integer DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_actor_id uuid;
  v_turn_secs integer;
  v_remaining integer;
  v_status text;
  v_draft public.match_drafts%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_captain_a_member_id IS NULL OR p_captain_b_member_id IS NULL
     OR p_captain_a_member_id = p_captain_b_member_id THEN
    RAISE EXCEPTION 'İki farklı kaptan seçmelisin.';
  END IF;

  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Kaptan draftını yalnızca yöneticiler başlatabilir.';
  END IF;

  IF v_match.status IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'Tamamlanan veya iptal edilen maçta draft başlatılamaz.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.match_registrations
    WHERE match_id = p_match_id AND member_id = p_captain_a_member_id AND status = 'main'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.match_registrations
    WHERE match_id = p_match_id AND member_id = p_captain_b_member_id AND status = 'main'
  ) THEN
    RAISE EXCEPTION 'Her iki kaptan da asil kadroda olmalıdır.';
  END IF;

  v_actor_id := public.current_member_id(v_match.group_id);
  v_turn_secs := LEAST(120, GREATEST(10, COALESCE(p_turn_seconds, 20)));

  -- Seed captains to teams A & B and clear remaining main players
  UPDATE public.match_registrations
  SET team = CASE
        WHEN member_id = p_captain_a_member_id THEN 'A'
        WHEN member_id = p_captain_b_member_id THEN 'B'
        ELSE NULL
      END,
      pitch_x = NULL,
      pitch_y = NULL
  WHERE match_id = p_match_id
    AND status = 'main';

  SELECT count(*)::integer INTO v_remaining
  FROM public.match_registrations
  WHERE match_id = p_match_id AND status = 'main' AND team IS NULL;

  v_status := CASE WHEN v_remaining = 0 THEN 'completed' ELSE 'active' END;

  INSERT INTO public.match_drafts (
    match_id, group_id, captain_a_member_id, captain_b_member_id,
    status, turn_team, pick_index, turn_seconds, turn_deadline_at,
    picks, created_by
  ) VALUES (
    p_match_id, v_match.group_id, p_captain_a_member_id, p_captain_b_member_id,
    v_status, 'A', 0, v_turn_secs, now() + make_interval(secs => v_turn_secs),
    '[]'::jsonb, v_actor_id
  )
  ON CONFLICT (match_id) DO UPDATE SET
    captain_a_member_id = EXCLUDED.captain_a_member_id,
    captain_b_member_id = EXCLUDED.captain_b_member_id,
    status = EXCLUDED.status,
    turn_team = 'A',
    pick_index = 0,
    turn_seconds = EXCLUDED.turn_seconds,
    turn_deadline_at = EXCLUDED.turn_deadline_at,
    picks = '[]'::jsonb,
    created_by = EXCLUDED.created_by,
    updated_at = now()
  RETURNING * INTO v_draft;

  IF v_status = 'completed' THEN
    UPDATE public.matches SET status = 'teams_ready', updated_at = now() WHERE id = p_match_id;
  END IF;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id, v_match.group_id, v_actor_id, 'captain_draft_started',
    format('Kaptan draftı başladı: %s vs %s.',
      public.member_display_name(p_captain_a_member_id),
      public.member_display_name(p_captain_b_member_id)),
    jsonb_build_object(
      'captain_a_member_id', p_captain_a_member_id,
      'captain_b_member_id', p_captain_b_member_id,
      'turn_seconds', v_turn_secs
    )
  );

  RETURN jsonb_build_object(
    'match_id', v_draft.match_id,
    'group_id', v_draft.group_id,
    'captain_a_member_id', v_draft.captain_a_member_id,
    'captain_b_member_id', v_draft.captain_b_member_id,
    'status', v_draft.status,
    'turn_team', v_draft.turn_team,
    'pick_index', v_draft.pick_index,
    'turn_seconds', v_draft.turn_seconds,
    'turn_deadline_at', v_draft.turn_deadline_at,
    'picks', v_draft.picks,
    'remaining_count', v_remaining
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_draft_pick(
  p_match_id uuid,
  p_member_id uuid DEFAULT NULL,
  p_auto boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_draft public.match_drafts%ROWTYPE;
  v_caller_id uuid;
  v_is_admin boolean;
  v_is_turn_captain boolean;
  v_picked_id uuid;
  v_pick_entry jsonb;
  v_next_picks jsonb;
  v_next_index integer;
  v_next_team text;
  v_remaining integer;
  v_new_status text;
  v_team_a_count integer;
  v_team_b_count integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_caller_id := public.current_member_id(v_match.group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  SELECT * INTO v_draft FROM public.match_drafts WHERE match_id = p_match_id FOR UPDATE;
  IF NOT FOUND OR v_draft.status <> 'active' THEN
    RAISE EXCEPTION 'Bu maç için aktif bir kaptan draftı yok.';
  END IF;

  v_is_admin := public.is_group_admin(v_match.group_id);
  v_is_turn_captain := (
    (v_draft.turn_team = 'A' AND v_caller_id = v_draft.captain_a_member_id)
    OR (v_draft.turn_team = 'B' AND v_caller_id = v_draft.captain_b_member_id)
  );

  IF NOT v_is_admin AND NOT v_is_turn_captain THEN
    IF NOT (COALESCE(p_auto, false) AND now() >= v_draft.turn_deadline_at) THEN
      RAISE EXCEPTION 'Seçim sırası diğer kaptanda.';
    END IF;
  END IF;

  IF p_member_id IS NOT NULL THEN
    SELECT r.member_id INTO v_picked_id
    FROM public.match_registrations r
    WHERE r.match_id = p_match_id
      AND r.member_id = p_member_id
      AND r.status = 'main'
      AND r.team IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Seçilen oyuncu draft havuzunda değil.';
    END IF;
  ELSE
    -- Auto-pick highest-rated available main player (falling back to queue order)
    SELECT r.member_id INTO v_picked_id
    FROM public.match_registrations r
    LEFT JOIN LATERAL (
      SELECT avg(abonman_private.field_score(rm.attributes, rm.score)) AS avg_pts
      FROM abonman_private.revealed_match_ratings rm
      WHERE rm.group_id = v_match.group_id AND rm.target_member_id = r.member_id
    ) peer ON true
    LEFT JOIN abonman_private.initial_player_ratings init ON init.member_id = r.member_id
    WHERE r.match_id = p_match_id
      AND r.status = 'main'
      AND r.team IS NULL
    ORDER BY
      COALESCE(peer.avg_pts, abonman_private.field_score(init.attributes, NULL), 0) DESC,
      r.queue_order ASC
    LIMIT 1
    FOR UPDATE OF r;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Draft havuzunda oyuncu kalmadı.';
    END IF;
  END IF;

  UPDATE public.match_registrations
  SET team = v_draft.turn_team
  WHERE match_id = p_match_id AND member_id = v_picked_id;

  v_pick_entry := jsonb_build_object(
    'pick_index', v_draft.pick_index,
    'team', v_draft.turn_team,
    'member_id', v_picked_id,
    'display_name', public.member_display_name(v_picked_id),
    'auto', COALESCE(p_auto, false),
    'picked_at', now()
  );

  v_next_picks := v_draft.picks || jsonb_build_array(v_pick_entry);
  v_next_index := v_draft.pick_index + 1;

  SELECT count(*)::integer INTO v_remaining
  FROM public.match_registrations
  WHERE match_id = p_match_id AND status = 'main' AND team IS NULL;

  IF v_remaining = 0 THEN
    v_new_status := 'completed';
    v_next_team := v_draft.turn_team;
  ELSE
    v_new_status := 'active';
    -- Snake order: 0:A, 1:B, 2:B, 3:A, 4:A, 5:B, 6:B, 7:A ...
    v_next_team := CASE WHEN ((v_next_index + 1) / 2) % 2 = 0 THEN 'A' ELSE 'B' END;
  END IF;

  UPDATE public.match_drafts
  SET status = v_new_status,
      turn_team = v_next_team,
      pick_index = v_next_index,
      turn_deadline_at = now() + make_interval(secs => v_draft.turn_seconds),
      picks = v_next_picks,
      updated_at = now()
  WHERE match_id = p_match_id
  RETURNING * INTO v_draft;

  IF v_new_status = 'completed' THEN
    UPDATE public.matches
    SET status = 'teams_ready', updated_at = now()
    WHERE id = p_match_id;

    SELECT
      count(*) FILTER (WHERE team = 'A'),
      count(*) FILTER (WHERE team = 'B')
    INTO v_team_a_count, v_team_b_count
    FROM public.match_registrations
    WHERE match_id = p_match_id AND status = 'main';

    INSERT INTO public.match_activity_log (
      match_id, group_id, actor_member_id, event_type, message_tr, metadata
    ) VALUES (
      p_match_id, v_match.group_id, v_caller_id, 'teams_published',
      format('Kaptan draftı tamamlandı: %s (%s) vs %s (%s).',
        v_match.team_a_name, v_team_a_count, v_match.team_b_name, v_team_b_count),
      jsonb_build_object(
        'reason', 'captain_draft',
        'team_a_count', v_team_a_count,
        'team_b_count', v_team_b_count
      )
    );
  END IF;

  RETURN jsonb_build_object(
    'match_id', v_draft.match_id,
    'group_id', v_draft.group_id,
    'captain_a_member_id', v_draft.captain_a_member_id,
    'captain_b_member_id', v_draft.captain_b_member_id,
    'status', v_draft.status,
    'turn_team', v_draft.turn_team,
    'pick_index', v_draft.pick_index,
    'turn_seconds', v_draft.turn_seconds,
    'turn_deadline_at', v_draft.turn_deadline_at,
    'picks', v_draft.picks,
    'picked_member_id', v_picked_id,
    'remaining_count', v_remaining
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_cancel_captain_draft(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Kaptan draftını yalnızca yöneticiler iptal edebilir.';
  END IF;

  UPDATE public.match_drafts
  SET status = 'cancelled', updated_at = now()
  WHERE match_id = p_match_id AND status = 'active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'İptal edilecek aktif draft bulunamadı.';
  END IF;

  IF v_match.status NOT IN ('teams_ready', 'completed') THEN
    UPDATE public.match_registrations
    SET team = NULL, pitch_x = NULL, pitch_y = NULL
    WHERE match_id = p_match_id AND status = 'main';
  END IF;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id, v_match.group_id, public.current_member_id(v_match.group_id),
    'captain_draft_cancelled', 'Kaptan draftı iptal edildi.', '{}'::jsonb
  );

  RETURN jsonb_build_object('match_id', p_match_id, 'status', 'cancelled');
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_start_captain_draft(uuid, uuid, uuid, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_draft_pick(uuid, uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_cancel_captain_draft(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_start_captain_draft(uuid, uuid, uuid, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_draft_pick(uuid, uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_cancel_captain_draft(uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. Maç İddiası (Tahmin Ligi)
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_predictions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  pred_score_a integer NOT NULL CHECK (pred_score_a BETWEEN 0 AND 50),
  pred_score_b integer NOT NULL CHECK (pred_score_b BETWEEN 0 AND 50),
  pred_mvp_member_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  pred_top_scorer_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  points_awarded integer,
  breakdown jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_predictions_match_member_uidx UNIQUE (match_id, member_id)
);

CREATE INDEX match_predictions_group_member_idx ON public.match_predictions (group_id, member_id);
CREATE INDEX match_predictions_match_idx ON public.match_predictions (match_id);

CREATE TRIGGER trg_match_predictions_updated_at
  BEFORE UPDATE ON public.match_predictions
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_match_predictions_group_id
  BEFORE INSERT OR UPDATE OF group_id, match_id ON public.match_predictions
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

ALTER TABLE public.match_predictions ENABLE ROW LEVEL SECURITY;

CREATE POLICY match_predictions_select_member ON public.match_predictions
  FOR SELECT TO authenticated
  USING (
    public.is_group_member(group_id) AND (
      member_id = public.current_member_id(group_id)
      OR EXISTS (
        SELECT 1 FROM public.matches m
        WHERE m.id = match_id
          AND (m.kickoff_at <= now() OR m.status = 'completed')
      )
    )
  );

CREATE OR REPLACE FUNCTION public.rpc_upsert_match_prediction(
  p_match_id uuid,
  p_score_a integer,
  p_score_b integer,
  p_mvp_member_id uuid DEFAULT NULL,
  p_top_scorer_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_member_id uuid;
  v_row public.match_predictions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_score_a IS NULL OR p_score_b IS NULL
     OR p_score_a NOT BETWEEN 0 AND 50
     OR p_score_b NOT BETWEEN 0 AND 50 THEN
    RAISE EXCEPTION 'Tahmin skoru 0 ile 50 arasında olmalıdır.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_member_id := public.current_member_id(v_match.group_id);
  IF v_member_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF v_match.status IN ('completed', 'cancelled') OR v_match.kickoff_at <= now() THEN
    RAISE EXCEPTION 'Maç başladı veya kapandı, tahminler kilitlendi.';
  END IF;

  IF p_mvp_member_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.group_members
    WHERE id = p_mvp_member_id AND group_id = v_match.group_id AND merged_into_member_id IS NULL
  ) THEN
    RAISE EXCEPTION 'Seçilen MVP adayı bu grupta bulunamadı.';
  END IF;

  IF p_top_scorer_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.group_members
    WHERE id = p_top_scorer_id AND group_id = v_match.group_id AND merged_into_member_id IS NULL
  ) THEN
    RAISE EXCEPTION 'Seçilen gol kralı adayı bu grupta bulunamadı.';
  END IF;

  INSERT INTO public.match_predictions (
    group_id, match_id, member_id, pred_score_a, pred_score_b,
    pred_mvp_member_id, pred_top_scorer_id
  ) VALUES (
    v_match.group_id, p_match_id, v_member_id, p_score_a, p_score_b,
    p_mvp_member_id, p_top_scorer_id
  )
  ON CONFLICT (match_id, member_id) DO UPDATE SET
    pred_score_a = EXCLUDED.pred_score_a,
    pred_score_b = EXCLUDED.pred_score_b,
    pred_mvp_member_id = EXCLUDED.pred_mvp_member_id,
    pred_top_scorer_id = EXCLUDED.pred_top_scorer_id,
    updated_at = now()
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'match_id', v_row.match_id,
    'group_id', v_row.group_id,
    'member_id', v_row.member_id,
    'pred_score_a', v_row.pred_score_a,
    'pred_score_b', v_row.pred_score_b,
    'pred_mvp_member_id', v_row.pred_mvp_member_id,
    'pred_top_scorer_id', v_row.pred_top_scorer_id,
    'points_awarded', v_row.points_awarded,
    'breakdown', v_row.breakdown,
    'updated_at', v_row.updated_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_score_match_predictions(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_top_scorers uuid[] := ARRAY[]::uuid[];
  v_pred public.match_predictions%ROWTYPE;
  v_score_pts integer;
  v_mvp_pts integer;
  v_scorer_pts integer;
  v_total integer;
  v_score_reason text;
  v_scored_count integer := 0;
BEGIN
  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF v_uid IS NOT NULL AND NOT public.is_group_member(v_match.group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF v_match.status <> 'completed' OR v_match.score_a IS NULL OR v_match.score_b IS NULL THEN
    RETURN jsonb_build_object('match_id', p_match_id, 'scored_count', 0);
  END IF;

  -- Top scorer(s) with at least 1 goal (ties all count)
  WITH scorer_counts AS (
    SELECT scorer_member_id, count(*)::integer AS goals
    FROM public.match_goals
    WHERE match_id = p_match_id AND scorer_member_id IS NOT NULL
    GROUP BY scorer_member_id
  ), max_goals AS (
    SELECT max(goals) AS top_g FROM scorer_counts
  )
  SELECT COALESCE(array_agg(sc.scorer_member_id), ARRAY[]::uuid[])
  INTO v_top_scorers
  FROM scorer_counts sc, max_goals mg
  WHERE mg.top_g > 0 AND sc.goals = mg.top_g;

  FOR v_pred IN
    SELECT * FROM public.match_predictions
    WHERE match_id = p_match_id
    FOR UPDATE
  LOOP
    IF v_pred.pred_score_a = v_match.score_a AND v_pred.pred_score_b = v_match.score_b THEN
      v_score_pts := 5;
      v_score_reason := 'exact';
    ELSIF v_match.score_a <> v_match.score_b
          AND sign(v_pred.pred_score_a - v_pred.pred_score_b) = sign(v_match.score_a - v_match.score_b)
          AND (v_pred.pred_score_a - v_pred.pred_score_b) = (v_match.score_a - v_match.score_b) THEN
      v_score_pts := 3;
      v_score_reason := 'winner_diff';
    ELSIF sign(v_pred.pred_score_a - v_pred.pred_score_b) = sign(v_match.score_a - v_match.score_b) THEN
      v_score_pts := 2;
      v_score_reason := 'outcome';
    ELSE
      v_score_pts := 0;
      v_score_reason := 'miss';
    END IF;

    v_mvp_pts := CASE
      WHEN v_match.mvp_member_id IS NOT NULL AND v_pred.pred_mvp_member_id = v_match.mvp_member_id THEN 3
      ELSE 0
    END;

    v_scorer_pts := CASE
      WHEN v_pred.pred_top_scorer_id IS NOT NULL AND v_pred.pred_top_scorer_id = ANY(v_top_scorers) THEN 2
      ELSE 0
    END;

    v_total := v_score_pts + v_mvp_pts + v_scorer_pts;

    UPDATE public.match_predictions
    SET points_awarded = v_total,
        breakdown = jsonb_build_object(
          'score', v_score_pts,
          'score_reason', v_score_reason,
          'mvp', v_mvp_pts,
          'top_scorer', v_scorer_pts,
          'exact', v_score_pts = 5
        ),
        updated_at = now()
    WHERE id = v_pred.id;

    v_scored_count := v_scored_count + 1;
  END LOOP;

  RETURN jsonb_build_object('match_id', p_match_id, 'scored_count', v_scored_count);
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_get_prediction_leaderboard(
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
  v_leaders jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  WITH agg AS (
    SELECT
      mp.member_id,
      COALESCE(sum(mp.points_awarded), 0)::integer AS total_points,
      count(*)::integer AS predictions_count,
      count(*) FILTER (WHERE (mp.breakdown ->> 'exact')::boolean = true)::integer AS exact_scores,
      count(*) FILTER (WHERE COALESCE((mp.breakdown ->> 'mvp')::integer, 0) > 0)::integer AS mvp_hits,
      count(*) FILTER (WHERE COALESCE((mp.breakdown ->> 'top_scorer')::integer, 0) > 0)::integer AS top_scorer_hits,
      round(avg(mp.points_awarded)::numeric, 2) AS avg_points
    FROM public.match_predictions mp
    JOIN public.matches m ON m.id = mp.match_id AND m.group_id = mp.group_id
    WHERE mp.group_id = p_group_id
      AND m.status = 'completed'
      AND mp.points_awarded IS NOT NULL
      AND (p_season_id IS NULL OR m.season_id = p_season_id)
    GROUP BY mp.member_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'member_id', a.member_id,
        'display_name', COALESCE(p.display_name, gm.guest_name, 'Oyuncu'),
        'avatar_url', p.avatar_url,
        'total_points', a.total_points,
        'predictions_count', a.predictions_count,
        'exact_scores', a.exact_scores,
        'mvp_hits', a.mvp_hits,
        'top_scorer_hits', a.top_scorer_hits,
        'avg_points', a.avg_points
      )
      ORDER BY a.total_points DESC, a.exact_scores DESC, a.avg_points DESC, a.member_id
    ),
    '[]'::jsonb
  )
  INTO v_leaders
  FROM agg a
  JOIN public.group_members gm ON gm.id = a.member_id
  LEFT JOIN public.profiles p ON p.id = gm.user_id;

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'season_id', p_season_id,
    'leaders', v_leaders
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_upsert_match_prediction(uuid, integer, integer, uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_score_match_predictions(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_get_prediction_leaderboard(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_upsert_match_prediction(uuid, integer, integer, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_score_match_predictions(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rpc_get_prediction_leaderboard(uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 3. Kim Bu? (Kadro Bilmece) & Hangisi Daha Yüksek? (Kadro Düellosu)
-- ----------------------------------------------------------------------------
CREATE TABLE public.minigame_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  game_key text NOT NULL CHECK (game_key IN ('kim_bu', 'hangisi_yuksek')),
  period_key text NOT NULL CHECK (char_length(btrim(period_key)) BETWEEN 1 AND 32),
  attempts integer NOT NULL DEFAULT 1 CHECK (attempts BETWEEN 1 AND 100),
  won boolean NOT NULL DEFAULT false,
  score integer NOT NULL DEFAULT 0 CHECK (score BETWEEN 0 AND 10000),
  guesses jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT minigame_results_uidx UNIQUE (group_id, member_id, game_key, period_key)
);

CREATE INDEX minigame_results_group_game_period_idx
  ON public.minigame_results (group_id, game_key, period_key);

CREATE TRIGGER trg_minigame_results_updated_at
  BEFORE UPDATE ON public.minigame_results
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

ALTER TABLE public.minigame_results ENABLE ROW LEVEL SECURITY;

-- Keep individual guesses private to the caller (leaderboards go via RPC) so
-- nobody can spoil Kim Bu? by reading another member's guesses.
CREATE POLICY minigame_results_select_self ON public.minigame_results
  FOR SELECT TO authenticated
  USING (
    public.is_group_member(group_id)
    AND member_id = public.current_member_id(group_id)
  );

CREATE OR REPLACE FUNCTION abonman_private.kim_bu_player_facts(p_group_id uuid)
RETURNS TABLE (
  member_id uuid,
  display_name text,
  avatar_url text,
  primary_position text,
  dominant_foot text,
  shirt_number integer,
  overall numeric,
  matches_played integer,
  recent_form text[],
  recent_wins integer
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH peer AS (
    SELECT r.target_member_id AS pid,
      round(avg((r.attributes ->> 'pace')::numeric), 2) AS pace,
      round(avg((r.attributes ->> 'shooting')::numeric), 2) AS shooting,
      round(avg((r.attributes ->> 'passing')::numeric), 2) AS passing,
      round(avg((r.attributes ->> 'defending')::numeric), 2) AS defending,
      round(avg((r.attributes ->> 'physical')::numeric), 2) AS physical
    FROM abonman_private.revealed_match_ratings r
    WHERE r.group_id = p_group_id AND r.attributes IS NOT NULL
    GROUP BY r.target_member_id
  ),
  played AS (
    SELECT
      r.member_id AS pid,
      m.id AS mid,
      m.kickoff_at,
      row_number() OVER (PARTITION BY r.member_id ORDER BY m.kickoff_at DESC, m.id DESC) AS rn,
      CASE
        WHEN m.score_a IS NULL OR m.score_b IS NULL OR r.team IS NULL THEN '—'
        WHEN m.score_a = m.score_b THEN 'B'
        WHEN (r.team = 'A') = (m.score_a > m.score_b) THEN 'G'
        ELSE 'M'
      END AS outcome
    FROM public.matches m
    JOIN public.match_registrations r ON r.match_id = m.id AND r.group_id = m.group_id
    WHERE m.group_id = p_group_id AND m.status = 'completed' AND r.status = 'main'
  ),
  match_stats AS (
    SELECT
      pid,
      count(*)::integer AS played_cnt,
      COALESCE(array_agg(outcome ORDER BY rn DESC) FILTER (WHERE rn <= 3), ARRAY[]::text[]) AS rform,
      (count(*) FILTER (WHERE rn <= 3 AND outcome = 'G'))::integer AS rwins
    FROM played
    GROUP BY pid
  )
  SELECT
    gm.id,
    COALESCE(p.display_name, gm.guest_name, 'Oyuncu'),
    p.avatar_url,
    COALESCE(p.primary_position, gm.guest_position, gm.last_position, 'ORT') AS pos,
    COALESCE(p.dominant_foot, 'Sağ'),
    p.shirt_number,
    CASE WHEN COALESCE(p.primary_position, gm.guest_position, gm.last_position, 'ORT') <> 'KL' THEN
      round((
        COALESCE(a.pace, (i.attributes ->> 'pace')::numeric, 0) +
        COALESCE(a.shooting, (i.attributes ->> 'shooting')::numeric, 0) +
        COALESCE(a.passing, (i.attributes ->> 'passing')::numeric, 0) +
        COALESCE(a.defending, (i.attributes ->> 'defending')::numeric, 0) +
        COALESCE(a.physical, (i.attributes ->> 'physical')::numeric, 0)
      ) / 5, 2)
    END,
    COALESCE(ms.played_cnt, 0),
    COALESCE(ms.rform, ARRAY[]::text[]),
    COALESCE(ms.rwins, 0)
  FROM public.group_members gm
  LEFT JOIN public.profiles p ON p.id = gm.user_id
  LEFT JOIN peer a ON a.pid = gm.id
  LEFT JOIN abonman_private.initial_player_ratings i ON i.member_id = gm.id
  LEFT JOIN match_stats ms ON ms.pid = gm.id
  WHERE gm.group_id = p_group_id
    AND gm.merged_into_member_id IS NULL
    AND (gm.user_id IS NOT NULL OR gm.is_guest);
$$;
REVOKE ALL ON FUNCTION abonman_private.kim_bu_player_facts(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.rpc_kim_bu_guess(
  p_group_id uuid,
  p_period_key text,
  p_guess_member_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_caller_id uuid;
  v_clean_period text;
  v_existing public.minigame_results%ROWTYPE;
  v_has_existing boolean := false;
  v_target record;
  v_guess record;
  v_prev_guesses jsonb := '[]'::jsonb;
  v_attempts integer;
  v_won boolean;
  v_finished boolean;
  v_score integer;
  v_entry jsonb;
  v_all_guesses jsonb;
  v_target_json jsonb := NULL;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  v_caller_id := public.current_member_id(p_group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  v_clean_period := NULLIF(btrim(COALESCE(p_period_key, '')), '');
  IF v_clean_period IS NULL OR char_length(v_clean_period) > 32 THEN
    RAISE EXCEPTION 'Geçersiz dönem anahtarı.';
  END IF;

  SELECT * INTO v_existing
  FROM public.minigame_results
  WHERE group_id = p_group_id
    AND member_id = v_caller_id
    AND game_key = 'kim_bu'
    AND period_key = v_clean_period
  FOR UPDATE;
  v_has_existing := FOUND;

  IF v_has_existing THEN
    v_prev_guesses := v_existing.guesses;
    IF v_existing.won OR jsonb_array_length(v_prev_guesses) >= 6 THEN
      RAISE EXCEPTION 'Bu bulmaca zaten tamamlandı.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM jsonb_array_elements(v_prev_guesses) e
      WHERE (e ->> 'member_id')::uuid = p_guess_member_id
    ) THEN
      RAISE EXCEPTION 'Bu oyuncuyu zaten tahmin ettin.';
    END IF;
  END IF;

  -- Deterministic target selection for (group_id, period_key)
  SELECT * INTO v_target
  FROM abonman_private.kim_bu_player_facts(p_group_id)
  ORDER BY md5(p_group_id::text || ':' || v_clean_period || ':' || member_id::text)
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Grupta aktif oyuncu bulunamadı.';
  END IF;

  SELECT * INTO v_guess
  FROM abonman_private.kim_bu_player_facts(p_group_id)
  WHERE member_id = p_guess_member_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tahmin edilen oyuncu grupta bulunamadı.';
  END IF;

  v_attempts := jsonb_array_length(v_prev_guesses) + 1;
  v_won := (v_guess.member_id = v_target.member_id);
  v_finished := v_won OR v_attempts >= 6;
  v_score := CASE WHEN v_won THEN GREATEST(10, (7 - v_attempts) * 20) ELSE 0 END;

  v_entry := jsonb_build_object(
    'attempt', v_attempts,
    'member_id', v_guess.member_id,
    'display_name', v_guess.display_name,
    'avatar_url', v_guess.avatar_url,
    'values', jsonb_build_object(
      'primary_position', v_guess.primary_position,
      'dominant_foot', v_guess.dominant_foot,
      'shirt_number', v_guess.shirt_number,
      'overall', v_guess.overall,
      'matches_played', v_guess.matches_played,
      'recent_form', to_jsonb(v_guess.recent_form)
    ),
    'clues', jsonb_build_object(
      'primary_position', CASE WHEN v_guess.primary_position = v_target.primary_position THEN 'exact' ELSE 'miss' END,
      'dominant_foot', CASE WHEN v_guess.dominant_foot = v_target.dominant_foot THEN 'exact' ELSE 'miss' END,
      'shirt_number', CASE
        WHEN v_guess.shirt_number IS NOT DISTINCT FROM v_target.shirt_number THEN 'exact'
        WHEN v_guess.shirt_number IS NULL OR v_target.shirt_number IS NULL THEN 'miss'
        WHEN v_target.shirt_number > v_guess.shirt_number THEN 'higher'
        ELSE 'lower'
      END,
      'overall', CASE
        WHEN v_guess.overall IS NULL AND v_target.overall IS NULL THEN 'exact'
        WHEN v_guess.overall IS NULL OR v_target.overall IS NULL THEN 'miss'
        WHEN abs(v_target.overall - v_guess.overall) < 0.25 THEN 'exact'
        WHEN abs(v_target.overall - v_guess.overall) <= 0.75 THEN 'close'
        WHEN v_target.overall > v_guess.overall THEN 'higher'
        ELSE 'lower'
      END,
      'matches_played', CASE
        WHEN v_guess.matches_played = v_target.matches_played THEN 'exact'
        WHEN v_target.matches_played > v_guess.matches_played THEN 'higher'
        ELSE 'lower'
      END,
      'recent_form', CASE
        WHEN v_guess.recent_form = v_target.recent_form THEN 'exact'
        WHEN v_guess.recent_wins = v_target.recent_wins THEN 'close'
        WHEN v_target.recent_wins > v_guess.recent_wins THEN 'higher'
        ELSE 'lower'
      END
    )
  );

  v_all_guesses := v_prev_guesses || jsonb_build_array(v_entry);

  INSERT INTO public.minigame_results (
    group_id, member_id, game_key, period_key, attempts, won, score, guesses
  ) VALUES (
    p_group_id, v_caller_id, 'kim_bu', v_clean_period, v_attempts, v_won, v_score, v_all_guesses
  )
  ON CONFLICT (group_id, member_id, game_key, period_key) DO UPDATE SET
    attempts = EXCLUDED.attempts,
    won = EXCLUDED.won,
    score = EXCLUDED.score,
    guesses = EXCLUDED.guesses,
    updated_at = now();

  IF v_finished THEN
    v_target_json := jsonb_build_object(
      'member_id', v_target.member_id,
      'display_name', v_target.display_name,
      'avatar_url', v_target.avatar_url,
      'primary_position', v_target.primary_position,
      'dominant_foot', v_target.dominant_foot,
      'shirt_number', v_target.shirt_number,
      'overall', v_target.overall,
      'matches_played', v_target.matches_played,
      'recent_form', to_jsonb(v_target.recent_form)
    );
  END IF;

  RETURN jsonb_build_object(
    'period_key', v_clean_period,
    'attempts', v_attempts,
    'max_attempts', 6,
    'won', v_won,
    'finished', v_finished,
    'score', v_score,
    'guess', v_entry,
    'guesses', v_all_guesses,
    'target', v_target_json
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_kim_bu_status(
  p_group_id uuid,
  p_period_key text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id uuid;
  v_clean_period text;
  v_row public.minigame_results%ROWTYPE;
  v_has_row boolean := false;
  v_attempts integer := 0;
  v_won boolean := false;
  v_finished boolean := false;
  v_score integer := 0;
  v_guesses jsonb := '[]'::jsonb;
  v_target record;
  v_target_json jsonb := NULL;
  v_streak integer := 0;
  v_rec record;
  v_tried integer;
  v_solved integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  v_caller_id := public.current_member_id(p_group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  v_clean_period := NULLIF(btrim(COALESCE(p_period_key, '')), '');
  IF v_clean_period IS NULL THEN
    RAISE EXCEPTION 'Geçersiz dönem anahtarı.';
  END IF;

  SELECT * INTO v_row
  FROM public.minigame_results
  WHERE group_id = p_group_id
    AND member_id = v_caller_id
    AND game_key = 'kim_bu'
    AND period_key = v_clean_period;
  v_has_row := FOUND;

  IF v_has_row THEN
    v_guesses := v_row.guesses;
    v_attempts := jsonb_array_length(v_guesses);
    v_won := v_row.won;
    v_finished := v_won OR v_attempts >= 6;
    v_score := v_row.score;
  END IF;

  IF v_finished THEN
    SELECT * INTO v_target
    FROM abonman_private.kim_bu_player_facts(p_group_id)
    ORDER BY md5(p_group_id::text || ':' || v_clean_period || ':' || member_id::text)
    LIMIT 1;

    IF FOUND THEN
      v_target_json := jsonb_build_object(
        'member_id', v_target.member_id,
        'display_name', v_target.display_name,
        'avatar_url', v_target.avatar_url,
        'primary_position', v_target.primary_position,
        'dominant_foot', v_target.dominant_foot,
        'shirt_number', v_target.shirt_number,
        'overall', v_target.overall,
        'matches_played', v_target.matches_played,
        'recent_form', to_jsonb(v_target.recent_form)
      );
    END IF;
  END IF;

  FOR v_rec IN
    SELECT won FROM public.minigame_results
    WHERE group_id = p_group_id AND member_id = v_caller_id AND game_key = 'kim_bu'
    ORDER BY period_key DESC
  LOOP
    EXIT WHEN NOT v_rec.won;
    v_streak := v_streak + 1;
  END LOOP;

  SELECT
    count(*)::integer,
    (count(*) FILTER (WHERE won))::integer
  INTO v_tried, v_solved
  FROM public.minigame_results
  WHERE group_id = p_group_id AND game_key = 'kim_bu' AND period_key = v_clean_period;

  RETURN jsonb_build_object(
    'period_key', v_clean_period,
    'attempts', v_attempts,
    'max_attempts', 6,
    'won', v_won,
    'finished', v_finished,
    'score', v_score,
    'guesses', v_guesses,
    'target', v_target_json,
    'streak', v_streak,
    'players_tried', COALESCE(v_tried, 0),
    'players_solved', COALESCE(v_solved, 0),
    'solve_rate', CASE WHEN COALESCE(v_tried, 0) > 0 THEN round((v_solved::numeric / v_tried) * 100, 1) ELSE 0 END
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_submit_minigame_score(
  p_group_id uuid,
  p_game_key text,
  p_period_key text,
  p_score integer,
  p_attempts integer DEFAULT 1,
  p_won boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller_id uuid;
  v_clean_period text;
  v_prev_best integer := -1;
  v_row public.minigame_results%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  v_caller_id := public.current_member_id(p_group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF p_game_key IS DISTINCT FROM 'hangisi_yuksek' THEN
    RAISE EXCEPTION 'Bu oyun için skor doğrudan gönderilemez.';
  END IF;

  v_clean_period := NULLIF(btrim(COALESCE(p_period_key, '')), '');
  IF v_clean_period IS NULL OR char_length(v_clean_period) > 32 THEN
    RAISE EXCEPTION 'Geçersiz dönem anahtarı.';
  END IF;

  IF p_score IS NULL OR p_score NOT BETWEEN 0 AND 10000 THEN
    RAISE EXCEPTION 'Geçersiz skor.';
  END IF;

  SELECT score INTO v_prev_best
  FROM public.minigame_results
  WHERE group_id = p_group_id AND member_id = v_caller_id
    AND game_key = p_game_key AND period_key = v_clean_period;
  IF NOT FOUND THEN
    v_prev_best := -1;
  END IF;

  INSERT INTO public.minigame_results (
    group_id, member_id, game_key, period_key, attempts, won, score
  ) VALUES (
    p_group_id, v_caller_id, p_game_key, v_clean_period,
    LEAST(100, GREATEST(1, COALESCE(p_attempts, 1))),
    COALESCE(p_won, true), p_score
  )
  ON CONFLICT (group_id, member_id, game_key, period_key) DO UPDATE SET
    score = GREATEST(public.minigame_results.score, EXCLUDED.score),
    attempts = LEAST(100, public.minigame_results.attempts + 1),
    won = public.minigame_results.won OR EXCLUDED.won,
    updated_at = now()
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'game_key', p_game_key,
    'period_key', v_clean_period,
    'best_score', v_row.score,
    'attempts', v_row.attempts,
    'is_new_best', p_score > v_prev_best
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_get_minigame_leaderboard(
  p_group_id uuid,
  p_game_key text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_leaders jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF p_game_key NOT IN ('kim_bu', 'hangisi_yuksek') THEN
    RAISE EXCEPTION 'Geçersiz oyun anahtarı.';
  END IF;

  WITH ordered AS (
    SELECT
      r.member_id,
      r.score,
      r.won,
      r.period_key,
      row_number() OVER (PARTITION BY r.member_id ORDER BY r.period_key DESC) AS rn
    FROM public.minigame_results r
    WHERE r.group_id = p_group_id AND r.game_key = p_game_key
  ),
  first_loss AS (
    SELECT member_id, min(rn) AS first_loss_rn
    FROM ordered
    WHERE NOT won
    GROUP BY member_id
  ),
  agg AS (
    SELECT
      o.member_id,
      max(o.score)::integer AS best_score,
      sum(o.score)::integer AS total_score,
      count(*)::integer AS games_played,
      (count(*) FILTER (WHERE o.won))::integer AS wins,
      (count(*) FILTER (WHERE o.won AND (fl.first_loss_rn IS NULL OR o.rn < fl.first_loss_rn)))::integer AS current_streak
    FROM ordered o
    LEFT JOIN first_loss fl ON fl.member_id = o.member_id
    GROUP BY o.member_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'member_id', a.member_id,
        'display_name', COALESCE(p.display_name, gm.guest_name, 'Oyuncu'),
        'avatar_url', p.avatar_url,
        'best_score', a.best_score,
        'total_score', a.total_score,
        'games_played', a.games_played,
        'wins', a.wins,
        'current_streak', a.current_streak
      )
      ORDER BY
        CASE WHEN p_game_key = 'hangisi_yuksek' THEN a.best_score ELSE a.total_score END DESC,
        a.wins DESC,
        a.current_streak DESC,
        a.member_id
    ),
    '[]'::jsonb
  )
  INTO v_leaders
  FROM agg a
  JOIN public.group_members gm ON gm.id = a.member_id
  LEFT JOIN public.profiles p ON p.id = gm.user_id;

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'game_key', p_game_key,
    'leaders', v_leaders
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_kim_bu_guess(uuid, text, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_kim_bu_status(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_submit_minigame_score(uuid, text, text, integer, integer, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_get_minigame_leaderboard(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_kim_bu_guess(uuid, text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_kim_bu_status(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_submit_minigame_score(uuid, text, text, integer, integer, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_minigame_leaderboard(uuid, text) TO authenticated;

-- ----------------------------------------------------------------------------
-- 4. Gizli Görev (Maç Kartı)
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_missions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  mission_code text NOT NULL,
  title text NOT NULL,
  description text NOT NULL,
  rerolled boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'achieved', 'missed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_missions_match_member_uidx UNIQUE (match_id, member_id)
);

CREATE INDEX match_missions_match_idx ON public.match_missions (match_id);

CREATE TRIGGER trg_match_missions_updated_at
  BEFORE UPDATE ON public.match_missions
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_match_missions_group_id
  BEFORE INSERT OR UPDATE OF group_id, match_id ON public.match_missions
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

ALTER TABLE public.match_missions ENABLE ROW LEVEL SECURITY;

CREATE POLICY match_missions_select_member ON public.match_missions
  FOR SELECT TO authenticated
  USING (
    public.is_group_member(group_id) AND (
      member_id = public.current_member_id(group_id)
      OR EXISTS (
        SELECT 1 FROM public.matches m
        WHERE m.id = match_id
          AND m.status = 'completed'
          AND m.voting_revealed_at IS NOT NULL
      )
    )
  );

CREATE OR REPLACE FUNCTION public.rpc_draw_match_mission(
  p_match_id uuid,
  p_reroll boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_member_id uuid;
  v_reg public.match_registrations%ROWTYPE;
  v_existing public.match_missions%ROWTYPE;
  v_has_existing boolean := false;
  v_pos text;
  v_picked record;
  v_row public.match_missions%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_member_id := public.current_member_id(v_match.group_id);
  IF v_member_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  SELECT * INTO v_reg
  FROM public.match_registrations
  WHERE match_id = p_match_id AND member_id = v_member_id AND status = 'main';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Gizli görev yalnızca asil kadrodaki oyuncular için açılır.';
  END IF;

  SELECT * INTO v_existing
  FROM public.match_missions
  WHERE match_id = p_match_id AND member_id = v_member_id
  FOR UPDATE;
  v_has_existing := FOUND;

  IF v_has_existing AND NOT COALESCE(p_reroll, false) THEN
    RETURN jsonb_build_object(
      'id', v_existing.id,
      'match_id', v_existing.match_id,
      'member_id', v_existing.member_id,
      'mission_code', v_existing.mission_code,
      'title', v_existing.title,
      'description', v_existing.description,
      'rerolled', v_existing.rerolled,
      'status', v_existing.status
    );
  END IF;

  IF v_match.status IN ('completed', 'cancelled') OR v_match.kickoff_at <= now() THEN
    RAISE EXCEPTION 'Maç başladı, gizli görev artık değiştirilemez.';
  END IF;

  IF v_has_existing AND v_existing.rerolled THEN
    RAISE EXCEPTION 'Görev değiştirme hakkını zaten kullandın.';
  END IF;

  SELECT COALESCE(p.primary_position, gm.guest_position, 'ORT') INTO v_pos
  FROM public.group_members gm
  LEFT JOIN public.profiles p ON p.id = gm.user_id
  WHERE gm.id = v_member_id;

  WITH pool(code, title, description, keeper_only, field_only, def_pref) AS (
    VALUES
      ('gk_fortress', 'Kalede Duvar', 'Maçta en fazla 3 gol ye.', true, false, false),
      ('gk_win', 'Kazanan Eldiven', 'Takımınla bu maçtan galibiyetle ayrıl.', true, false, false),
      ('gk_clean_half', 'Az Gol, Çok Güven', 'En fazla 4 gol yiyerek galibiyet al.', true, false, false),
      ('score_goal', 'Ağları Havalandır', 'Bu maçta en az 1 gol at.', false, true, false),
      ('assist_king', 'Asist Ustası', 'Bu maçta en az 1 asist yap.', false, true, false),
      ('goal_or_assist', 'Skora Katkı', 'Bu maçta en az 1 gol veya asist yap.', false, true, false),
      ('team_win', 'Galibiyet Yemini', 'Takımınla bu maçtan galibiyetle ayrıl.', false, true, false),
      ('high_rating', 'Sahanın Yıldızı', 'Maç oylamasında 7,50 veya üzeri puan al.', false, true, false),
      ('mvp_vote', 'Gözde Oyuncu', 'Maç oylamasında en az 1 MVP oyu al.', false, true, false),
      ('iron_defense', 'Çelik Duvar', 'Takımınla en fazla 3 gol yiyerek maçı bitir.', false, true, true)
  )
  SELECT code, title, description INTO v_picked
  FROM pool
  WHERE (
      (v_reg.was_keeper AND keeper_only)
      OR (NOT v_reg.was_keeper AND field_only AND (NOT def_pref OR v_pos IN ('DEF', 'ORT')))
    )
    AND (NOT v_has_existing OR code <> v_existing.mission_code)
  ORDER BY md5(p_match_id::text || ':' || v_member_id::text || ':' || CASE WHEN v_has_existing THEN 'reroll' ELSE 'init' END || ':' || code)
  LIMIT 1;

  IF v_has_existing THEN
    UPDATE public.match_missions
    SET mission_code = v_picked.code,
        title = v_picked.title,
        description = v_picked.description,
        rerolled = true,
        updated_at = now()
    WHERE id = v_existing.id
    RETURNING * INTO v_row;
  ELSE
    INSERT INTO public.match_missions (
      group_id, match_id, member_id, mission_code, title, description, rerolled, status
    ) VALUES (
      v_match.group_id, p_match_id, v_member_id, v_picked.code, v_picked.title, v_picked.description, false, 'pending'
    )
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'match_id', v_row.match_id,
    'member_id', v_row.member_id,
    'mission_code', v_row.mission_code,
    'title', v_row.title,
    'description', v_row.description,
    'rerolled', v_row.rerolled,
    'status', v_row.status
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_evaluate_match_missions(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_match public.matches%ROWTYPE;
  v_mission public.match_missions%ROWTYPE;
  v_team text;
  v_goals integer;
  v_assists integer;
  v_won boolean;
  v_conceded integer;
  v_avg_rating numeric;
  v_mvp_votes integer;
  v_achieved boolean;
  v_evaluated integer := 0;
  v_achieved_cnt integer := 0;
BEGIN
  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF v_uid IS NOT NULL AND NOT public.is_group_member(v_match.group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF v_match.status <> 'completed' THEN
    RETURN jsonb_build_object('match_id', p_match_id, 'evaluated_count', 0, 'achieved_count', 0);
  END IF;

  FOR v_mission IN
    SELECT * FROM public.match_missions WHERE match_id = p_match_id FOR UPDATE
  LOOP
    SELECT r.team INTO v_team
    FROM public.match_registrations r
    WHERE r.match_id = p_match_id AND r.member_id = v_mission.member_id AND r.status = 'main';

    SELECT count(*)::integer INTO v_goals
    FROM public.match_goals WHERE match_id = p_match_id AND scorer_member_id = v_mission.member_id;

    SELECT count(*)::integer INTO v_assists
    FROM public.match_goals WHERE match_id = p_match_id AND assist_member_id = v_mission.member_id;

    v_won := (
      v_team IS NOT NULL AND v_match.score_a IS NOT NULL AND v_match.score_b IS NOT NULL
      AND ((v_team = 'A' AND v_match.score_a > v_match.score_b)
        OR (v_team = 'B' AND v_match.score_b > v_match.score_a))
    );

    v_conceded := CASE
      WHEN v_team = 'A' THEN v_match.score_b
      WHEN v_team = 'B' THEN v_match.score_a
      ELSE NULL
    END;

    SELECT
      round(avg(abonman_private.field_score(r.attributes, r.score))::numeric, 2),
      (count(*) FILTER (WHERE r.is_mvp_vote))::integer
    INTO v_avg_rating, v_mvp_votes
    FROM public.match_ratings r
    WHERE r.match_id = p_match_id AND r.target_member_id = v_mission.member_id;

    v_achieved := CASE v_mission.mission_code
      WHEN 'score_goal' THEN v_goals >= 1
      WHEN 'brace' THEN v_goals >= 2
      WHEN 'assist_king' THEN v_assists >= 1
      WHEN 'goal_or_assist' THEN (v_goals + v_assists) >= 1
      WHEN 'team_win' THEN v_won
      WHEN 'gk_win' THEN v_won
      WHEN 'gk_fortress' THEN v_conceded IS NOT NULL AND v_conceded <= 3
      WHEN 'iron_defense' THEN v_conceded IS NOT NULL AND v_conceded <= 3
      WHEN 'gk_clean_half' THEN v_won AND v_conceded IS NOT NULL AND v_conceded <= 4
      WHEN 'high_rating' THEN COALESCE(v_avg_rating, 0) >= 7.5
      WHEN 'mvp_vote' THEN COALESCE(v_mvp_votes, 0) >= 1
      ELSE false
    END;

    UPDATE public.match_missions
    SET status = CASE WHEN v_achieved THEN 'achieved' ELSE 'missed' END,
        updated_at = now()
    WHERE id = v_mission.id;

    v_evaluated := v_evaluated + 1;
    IF v_achieved THEN
      v_achieved_cnt := v_achieved_cnt + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'evaluated_count', v_evaluated,
    'achieved_count', v_achieved_cnt
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_draw_match_mission(uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_evaluate_match_missions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_draw_match_mission(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_evaluate_match_missions(uuid) TO authenticated, service_role;

-- Hook prediction scoring & mission evaluation into voting finalization RPCs
-- and match completion (when voting is disabled).
CREATE OR REPLACE FUNCTION public.rpc_finalize_match_voting(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_result jsonb;
  v_eligible_voters integer;
  v_actual_voters integer;
  v_is_admin boolean;
  v_mvp_member_id uuid;
  v_mvp_name text;
  v_revealed_at timestamptz;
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

  IF NOT public.is_group_member(v_match.group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF v_match.status <> 'completed'
     OR (v_match.voting_closes_at IS NULL AND v_match.voting_revealed_at IS NULL) THEN
    RAISE EXCEPTION 'Oylama yalnızca tamamlanan maçlarda sonuçlandırılabilir.';
  END IF;

  v_is_admin := public.is_group_admin(v_match.group_id);

  SELECT eligible_voters, actual_voters
  INTO v_eligible_voters, v_actual_voters
  FROM public.match_ballot_progress(p_match_id, NULL);

  IF NOT v_is_admin
     AND v_match.voting_revealed_at IS NULL
     AND NOT (v_match.voting_closes_at IS NOT NULL AND v_match.voting_closes_at <= now())
     AND NOT (v_eligible_voters > 0 AND v_actual_voters >= v_eligible_voters)
  THEN
    RAISE EXCEPTION 'Oylama henüz tamamlanmadı. Erken sonuçlandırma için yönetici yetkisi gerekir.';
  END IF;

  v_result := public.match_mvp_breakdown(p_match_id);
  v_mvp_member_id := (v_result ->> 'mvp_member_id')::uuid;

  v_revealed_at := COALESCE(v_match.voting_revealed_at, now());

  UPDATE public.matches
  SET mvp_member_id = v_mvp_member_id,
      voting_revealed_at = v_revealed_at,
      updated_at = now()
  WHERE id = p_match_id;

  IF v_match.voting_revealed_at IS NULL AND v_mvp_member_id IS NOT NULL THEN
    v_mvp_name := public.member_display_name(v_mvp_member_id);
    INSERT INTO public.match_activity_log (
      match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
    ) VALUES (
      p_match_id,
      v_match.group_id,
      public.current_member_id(v_match.group_id),
      v_mvp_member_id,
      'voting_finalized',
      format('Maç oylaması sonuçlandı. Maçın Oyuncusu: %s', v_mvp_name),
      jsonb_build_object('mvp_member_id', v_mvp_member_id, 'voters_count', v_actual_voters)
    );
  END IF;

  PERFORM public.rpc_score_match_predictions(p_match_id);
  PERFORM public.rpc_evaluate_match_missions(p_match_id);

  RETURN v_result || jsonb_build_object(
    'match_id', p_match_id,
    'mvp_member_id', v_mvp_member_id,
    'voting_revealed_at', v_revealed_at,
    'voters_count', v_actual_voters,
    'eligible_voters_count', v_eligible_voters
  );
END;
$$;

-- Also evaluate predictions & missions inside rpc_complete_match when voting is disabled.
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

  IF v_voting_closes_at IS NULL THEN
    PERFORM public.rpc_score_match_predictions(p_match_id);
    PERFORM public.rpc_evaluate_match_missions(p_match_id);
  END IF;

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

    PERFORM public.rpc_score_match_predictions(v_match.id);
    PERFORM public.rpc_evaluate_match_missions(v_match.id);

    v_finalized_count := v_finalized_count + 1;
    v_match_ids := array_append(v_match_ids, v_match.id);
  END LOOP;

  RETURN jsonb_build_object(
    'finalized_count', v_finalized_count,
    'match_ids', to_jsonb(v_match_ids)
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 5A. H2H & Rivalries
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_get_h2h_stats(
  p_group_id uuid,
  p_member_a uuid,
  p_member_b uuid,
  p_season_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_together jsonb;
  v_against jsonb;
  v_recent jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF p_member_a IS NULL OR p_member_b IS NULL OR p_member_a = p_member_b THEN
    RAISE EXCEPTION 'Karşılaştırmak için iki farklı oyuncu seçmelisin.';
  END IF;

  WITH shared AS (
    SELECT
      m.id AS match_id,
      m.title,
      m.kickoff_at,
      m.score_a,
      m.score_b,
      ra.team AS team_a,
      rb.team AS team_b,
      (ra.team = rb.team) AS same_team,
      CASE
        WHEN m.score_a = m.score_b THEN 'B'
        WHEN (ra.team = 'A' AND m.score_a > m.score_b) OR (ra.team = 'B' AND m.score_b > m.score_a) THEN 'G'
        ELSE 'M'
      END AS a_outcome
    FROM public.matches m
    JOIN public.match_registrations ra ON ra.match_id = m.id AND ra.member_id = p_member_a AND ra.status = 'main' AND ra.team IS NOT NULL
    JOIN public.match_registrations rb ON rb.match_id = m.id AND rb.member_id = p_member_b AND rb.status = 'main' AND rb.team IS NOT NULL
    WHERE m.group_id = p_group_id
      AND m.status = 'completed'
      AND m.score_a IS NOT NULL AND m.score_b IS NOT NULL
      AND (p_season_id IS NULL OR m.season_id = p_season_id)
  ),
  against_goals AS (
    SELECT
      count(*) FILTER (WHERE g.scorer_member_id = p_member_a)::integer AS a_goals,
      count(*) FILTER (WHERE g.scorer_member_id = p_member_b)::integer AS b_goals
    FROM public.match_goals g
    JOIN shared s ON s.match_id = g.match_id AND NOT s.same_team
  )
  SELECT
    jsonb_build_object(
      'matches', count(*) FILTER (WHERE same_team),
      'wins', count(*) FILTER (WHERE same_team AND a_outcome = 'G'),
      'draws', count(*) FILTER (WHERE same_team AND a_outcome = 'B'),
      'losses', count(*) FILTER (WHERE same_team AND a_outcome = 'M'),
      'win_rate', CASE WHEN count(*) FILTER (WHERE same_team) > 0
        THEN round((count(*) FILTER (WHERE same_team AND a_outcome = 'G')::numeric / count(*) FILTER (WHERE same_team)) * 100, 1)
        ELSE 0 END
    ),
    jsonb_build_object(
      'matches', count(*) FILTER (WHERE NOT same_team),
      'a_wins', count(*) FILTER (WHERE NOT same_team AND a_outcome = 'G'),
      'b_wins', count(*) FILTER (WHERE NOT same_team AND a_outcome = 'M'),
      'draws', count(*) FILTER (WHERE NOT same_team AND a_outcome = 'B'),
      'a_goals', COALESCE((SELECT a_goals FROM against_goals), 0),
      'b_goals', COALESCE((SELECT b_goals FROM against_goals), 0)
    ),
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'match_id', sub.match_id,
          'title', sub.title,
          'kickoff_at', sub.kickoff_at,
          'score_a', sub.score_a,
          'score_b', sub.score_b,
          'team_a', sub.team_a,
          'team_b', sub.team_b,
          'mode', CASE WHEN sub.same_team THEN 'together' ELSE 'against' END,
          'a_outcome', sub.a_outcome
        )
        ORDER BY sub.kickoff_at DESC
      )
      FROM (SELECT * FROM shared ORDER BY kickoff_at DESC LIMIT 5) sub
    ), '[]'::jsonb)
  INTO v_together, v_against, v_recent
  FROM shared;

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'season_id', p_season_id,
    'member_a_id', p_member_a,
    'member_a_name', public.member_display_name(p_member_a),
    'member_b_id', p_member_b,
    'member_b_name', public.member_display_name(p_member_b),
    'together', v_together,
    'against', v_against,
    'recent_matches', v_recent
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_get_player_rivalries(
  p_group_id uuid,
  p_member_id uuid,
  p_season_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_partners jsonb;
  v_rivals jsonb;
  v_best_partner jsonb;
  v_toughest_rival jsonb;
  v_favorite_opponent jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  WITH pairs AS (
    SELECT
      r2.member_id AS other_id,
      (r1.team = r2.team) AS same_team,
      CASE
        WHEN m.score_a = m.score_b THEN 'B'
        WHEN (r1.team = 'A' AND m.score_a > m.score_b) OR (r1.team = 'B' AND m.score_b > m.score_a) THEN 'G'
        ELSE 'M'
      END AS outcome
    FROM public.matches m
    JOIN public.match_registrations r1 ON r1.match_id = m.id AND r1.member_id = p_member_id AND r1.status = 'main' AND r1.team IS NOT NULL
    JOIN public.match_registrations r2 ON r2.match_id = m.id AND r2.member_id <> p_member_id AND r2.status = 'main' AND r2.team IS NOT NULL
    WHERE m.group_id = p_group_id
      AND m.status = 'completed'
      AND m.score_a IS NOT NULL AND m.score_b IS NOT NULL
      AND (p_season_id IS NULL OR m.season_id = p_season_id)
  ),
  names AS (
    SELECT gm.id, COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS display_name, p.avatar_url
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE gm.group_id = p_group_id
  ),
  partner_agg AS (
    SELECT
      p.other_id, n.display_name, n.avatar_url,
      count(*)::integer AS matches,
      (count(*) FILTER (WHERE p.outcome = 'G'))::integer AS wins,
      (count(*) FILTER (WHERE p.outcome = 'B'))::integer AS draws,
      (count(*) FILTER (WHERE p.outcome = 'M'))::integer AS losses,
      round((count(*) FILTER (WHERE p.outcome = 'G')::numeric / count(*)) * 100, 1) AS win_rate
    FROM pairs p
    JOIN names n ON n.id = p.other_id
    WHERE p.same_team
    GROUP BY p.other_id, n.display_name, n.avatar_url
    HAVING count(*) >= 2
  ),
  rival_agg AS (
    SELECT
      p.other_id, n.display_name, n.avatar_url,
      count(*)::integer AS matches,
      (count(*) FILTER (WHERE p.outcome = 'G'))::integer AS wins,
      (count(*) FILTER (WHERE p.outcome = 'B'))::integer AS draws,
      (count(*) FILTER (WHERE p.outcome = 'M'))::integer AS losses,
      round((count(*) FILTER (WHERE p.outcome = 'G')::numeric / count(*)) * 100, 1) AS win_rate
    FROM pairs p
    JOIN names n ON n.id = p.other_id
    WHERE NOT p.same_team
    GROUP BY p.other_id, n.display_name, n.avatar_url
    HAVING count(*) >= 2
  )
  SELECT
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'member_id', other_id, 'display_name', display_name, 'avatar_url', avatar_url,
        'matches', matches, 'wins', wins, 'draws', draws, 'losses', losses, 'win_rate', win_rate
      ) ORDER BY win_rate DESC, wins DESC, matches DESC)
      FROM (SELECT * FROM partner_agg ORDER BY win_rate DESC, wins DESC, matches DESC LIMIT 5) s
    ), '[]'::jsonb),
    COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'member_id', other_id, 'display_name', display_name, 'avatar_url', avatar_url,
        'matches', matches, 'wins', wins, 'draws', draws, 'losses', losses, 'win_rate', win_rate
      ) ORDER BY losses DESC, win_rate ASC, matches DESC)
      FROM (SELECT * FROM rival_agg ORDER BY losses DESC, win_rate ASC, matches DESC LIMIT 5) s
    ), '[]'::jsonb),
    (SELECT jsonb_build_object(
      'member_id', other_id, 'display_name', display_name, 'avatar_url', avatar_url,
      'matches', matches, 'wins', wins, 'draws', draws, 'losses', losses, 'win_rate', win_rate
    ) FROM partner_agg ORDER BY win_rate DESC, wins DESC, matches DESC LIMIT 1),
    (SELECT jsonb_build_object(
      'member_id', other_id, 'display_name', display_name, 'avatar_url', avatar_url,
      'matches', matches, 'wins', wins, 'draws', draws, 'losses', losses, 'win_rate', win_rate
    ) FROM rival_agg ORDER BY win_rate ASC, losses DESC, matches DESC LIMIT 1),
    (SELECT jsonb_build_object(
      'member_id', other_id, 'display_name', display_name, 'avatar_url', avatar_url,
      'matches', matches, 'wins', wins, 'draws', draws, 'losses', losses, 'win_rate', win_rate
    ) FROM rival_agg ORDER BY win_rate DESC, wins DESC, matches DESC LIMIT 1)
  INTO v_partners, v_rivals, v_best_partner, v_toughest_rival, v_favorite_opponent;

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'member_id', p_member_id,
    'season_id', p_season_id,
    'best_partner', v_best_partner,
    'toughest_rival', v_toughest_rival,
    'favorite_opponent', v_favorite_opponent,
    'partners', v_partners,
    'rivals', v_rivals
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_get_h2h_stats(uuid, uuid, uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_get_player_rivalries(uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_get_h2h_stats(uuid, uuid, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_player_rivalries(uuid, uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5B. Sezon Özeti (Wrapped)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_get_season_wrapped(
  p_group_id uuid,
  p_season_id uuid DEFAULT NULL,
  p_member_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_member_id uuid;
  v_season_name text;
  v_lb jsonb;
  v_total_matches integer;
  v_total_goals integer;
  v_top_scorer jsonb;
  v_top_assister jsonb;
  v_top_mvp jsonb;
  v_best_rated jsonb;
  v_iron_man jsonb;
  v_personal jsonb;
  v_best_match jsonb;
  v_rivalries jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  v_member_id := COALESCE(p_member_id, public.current_member_id(p_group_id));

  IF p_season_id IS NOT NULL THEN
    SELECT name INTO v_season_name FROM public.seasons WHERE id = p_season_id AND group_id = p_group_id;
  END IF;
  v_season_name := COALESCE(v_season_name, 'Tüm Zamanlar');

  v_lb := public.rpc_get_leaderboard(p_group_id, p_season_id);
  v_total_matches := COALESCE((v_lb ->> 'completed_matches_count')::integer, 0);

  SELECT COALESCE(sum(COALESCE(score_a, 0) + COALESCE(score_b, 0)), 0)::integer
  INTO v_total_goals
  FROM public.matches
  WHERE group_id = p_group_id AND status = 'completed'
    AND (p_season_id IS NULL OR season_id = p_season_id);

  SELECT p INTO v_top_scorer FROM jsonb_array_elements(v_lb -> 'players') p
  WHERE (p ->> 'goals')::integer > 0
  ORDER BY (p ->> 'goals')::integer DESC, (p ->> 'matches_played')::integer ASC LIMIT 1;

  SELECT p INTO v_top_assister FROM jsonb_array_elements(v_lb -> 'players') p
  WHERE (p ->> 'assists')::integer > 0
  ORDER BY (p ->> 'assists')::integer DESC, (p ->> 'matches_played')::integer ASC LIMIT 1;

  SELECT p INTO v_top_mvp FROM jsonb_array_elements(v_lb -> 'players') p
  WHERE (p ->> 'mvps')::integer > 0
  ORDER BY (p ->> 'mvps')::integer DESC, COALESCE((p ->> 'avg_rating')::numeric, 0) DESC LIMIT 1;

  SELECT p INTO v_best_rated FROM jsonb_array_elements(v_lb -> 'players') p
  WHERE (p ->> 'avg_rating') IS NOT NULL
  ORDER BY (p ->> 'avg_rating')::numeric DESC, (p ->> 'matches_played')::integer DESC LIMIT 1;

  SELECT p INTO v_iron_man FROM jsonb_array_elements(v_lb -> 'players') p
  WHERE (p ->> 'matches_played')::integer > 0
  ORDER BY (p ->> 'matches_played')::integer DESC, COALESCE((p ->> 'attendance_rate')::numeric, 0) DESC LIMIT 1;

  SELECT p INTO v_personal FROM jsonb_array_elements(v_lb -> 'players') p
  WHERE (p ->> 'member_id')::uuid = v_member_id LIMIT 1;

  SELECT jsonb_build_object(
    'match_id', m.id,
    'title', m.title,
    'kickoff_at', m.kickoff_at,
    'score_a', m.score_a,
    'score_b', m.score_b,
    'avg_rating', round(avg(abonman_private.field_score(r.attributes, r.score))::numeric, 2)
  ) INTO v_best_match
  FROM abonman_private.revealed_match_ratings r
  JOIN public.matches m ON m.id = r.match_id
  WHERE r.group_id = p_group_id
    AND r.target_member_id = v_member_id
    AND (p_season_id IS NULL OR m.season_id = p_season_id)
  GROUP BY m.id, m.title, m.kickoff_at, m.score_a, m.score_b
  ORDER BY avg(abonman_private.field_score(r.attributes, r.score)) DESC, m.kickoff_at DESC
  LIMIT 1;

  v_rivalries := public.rpc_get_player_rivalries(p_group_id, v_member_id, p_season_id);

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'season_id', p_season_id,
    'season_name', v_season_name,
    'group_summary', jsonb_build_object(
      'total_matches', v_total_matches,
      'total_goals', v_total_goals,
      'avg_goals_per_match', CASE WHEN v_total_matches > 0 THEN round(v_total_goals::numeric / v_total_matches, 2) ELSE 0 END,
      'top_scorer', v_top_scorer,
      'top_assister', v_top_assister,
      'top_mvp', v_top_mvp,
      'best_rated', v_best_rated,
      'iron_man', v_iron_man
    ),
    'personal', COALESCE(v_personal, '{}'::jsonb) || jsonb_build_object(
      'best_match', v_best_match,
      'best_partner', v_rivalries -> 'best_partner',
      'toughest_rival', v_rivalries -> 'toughest_rival'
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_get_season_wrapped(uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_get_season_wrapped(uuid, uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5C. Rozetler ve Seriler
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_get_player_badges(
  p_group_id uuid,
  p_member_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cur_win integer := 0;
  v_max_win integer := 0;
  v_run_win integer := 0;
  v_cur_unbeaten integer := 0;
  v_max_unbeaten integer := 0;
  v_run_unbeaten integer := 0;
  v_cur_attendance integer := 0;
  v_max_attendance integer := 0;
  v_run_attendance integer := 0;
  v_rec record;
  v_matches_played integer := 0;
  v_late_or_noshow integer := 0;
  v_attendance_rate numeric := 0;
  v_max_match_goals integer := 0;
  v_max_match_assists integer := 0;
  v_total_assists integer := 0;
  v_promoted_played integer := 0;
  v_mvps integer := 0;
  v_rated_matches integer := 0;
  v_avg_rating numeric := 0;
  v_exact_preds integer := 0;
  v_pred_points integer := 0;
  v_badges jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  -- Attendance streak across completed group matches (chronological)
  FOR v_rec IN
    SELECT
      m.id,
      EXISTS (
        SELECT 1 FROM public.match_registrations r
        WHERE r.match_id = m.id AND r.member_id = p_member_id AND r.status = 'main'
      ) AS attended
    FROM public.matches m
    WHERE m.group_id = p_group_id AND m.status = 'completed'
    ORDER BY m.kickoff_at ASC, m.id ASC
  LOOP
    IF v_rec.attended THEN
      v_run_attendance := v_run_attendance + 1;
      v_max_attendance := GREATEST(v_max_attendance, v_run_attendance);
    ELSE
      v_run_attendance := 0;
    END IF;
  END LOOP;
  v_cur_attendance := v_run_attendance;

  -- Win & unbeaten streaks across player's scored completed appearances
  FOR v_rec IN
    SELECT
      CASE
        WHEN m.score_a = m.score_b THEN 'B'
        WHEN (r.team = 'A' AND m.score_a > m.score_b) OR (r.team = 'B' AND m.score_b > m.score_a) THEN 'G'
        ELSE 'M'
      END AS outcome
    FROM public.matches m
    JOIN public.match_registrations r ON r.match_id = m.id AND r.member_id = p_member_id
    WHERE m.group_id = p_group_id AND m.status = 'completed' AND r.status = 'main'
      AND r.team IS NOT NULL AND m.score_a IS NOT NULL AND m.score_b IS NOT NULL
    ORDER BY m.kickoff_at ASC, m.id ASC
  LOOP
    IF v_rec.outcome = 'G' THEN
      v_run_win := v_run_win + 1;
      v_max_win := GREATEST(v_max_win, v_run_win);
      v_run_unbeaten := v_run_unbeaten + 1;
      v_max_unbeaten := GREATEST(v_max_unbeaten, v_run_unbeaten);
    ELSIF v_rec.outcome = 'B' THEN
      v_run_win := 0;
      v_run_unbeaten := v_run_unbeaten + 1;
      v_max_unbeaten := GREATEST(v_max_unbeaten, v_run_unbeaten);
    ELSE
      v_run_win := 0;
      v_run_unbeaten := 0;
    END IF;
  END LOOP;
  v_cur_win := v_run_win;
  v_cur_unbeaten := v_run_unbeaten;

  SELECT
    count(*) FILTER (WHERE r.status = 'main' AND m.status = 'completed'),
    count(*) FILTER (WHERE r.is_late_cancel OR r.status = 'no_show'),
    count(*) FILTER (WHERE r.status = 'main' AND m.status = 'completed' AND r.promoted_at IS NOT NULL)
  INTO v_matches_played, v_late_or_noshow, v_promoted_played
  FROM public.match_registrations r
  JOIN public.matches m ON m.id = r.match_id
  WHERE r.group_id = p_group_id AND r.member_id = p_member_id AND m.status <> 'cancelled';

  v_attendance_rate := CASE
    WHEN (v_matches_played + v_late_or_noshow) > 0
    THEN round((v_matches_played::numeric / (v_matches_played + v_late_or_noshow)) * 100, 1)
    ELSE 0
  END;

  SELECT COALESCE(max(cnt), 0)::integer INTO v_max_match_goals
  FROM (
    SELECT count(*) AS cnt FROM public.match_goals g
    JOIN public.matches m ON m.id = g.match_id
    WHERE g.group_id = p_group_id AND g.scorer_member_id = p_member_id AND m.status = 'completed'
    GROUP BY g.match_id
  ) s;

  SELECT COALESCE(max(cnt), 0)::integer, COALESCE(sum(cnt), 0)::integer
  INTO v_max_match_assists, v_total_assists
  FROM (
    SELECT count(*) AS cnt FROM public.match_goals g
    JOIN public.matches m ON m.id = g.match_id
    WHERE g.group_id = p_group_id AND g.assist_member_id = p_member_id AND m.status = 'completed'
    GROUP BY g.match_id
  ) s;

  SELECT count(*)::integer INTO v_mvps
  FROM public.matches
  WHERE group_id = p_group_id AND status = 'completed' AND mvp_member_id = p_member_id;

  SELECT count(*)::integer, COALESCE(round(avg(match_avg)::numeric, 2), 0)
  INTO v_rated_matches, v_avg_rating
  FROM (
    SELECT r.match_id, avg(abonman_private.field_score(r.attributes, r.score)) AS match_avg
    FROM abonman_private.revealed_match_ratings r
    WHERE r.group_id = p_group_id AND r.target_member_id = p_member_id
    GROUP BY r.match_id
  ) s;

  SELECT
    COALESCE(count(*) FILTER (WHERE (breakdown ->> 'exact')::boolean = true), 0)::integer,
    COALESCE(sum(points_awarded), 0)::integer
  INTO v_exact_preds, v_pred_points
  FROM public.match_predictions
  WHERE group_id = p_group_id AND member_id = p_member_id AND points_awarded IS NOT NULL;

  v_badges := jsonb_build_array(
    jsonb_build_object('code', 'demir_adam', 'title', 'Demir Adam', 'description', 'Üst üste 5 grup maçına katıl.', 'earned', v_max_attendance >= 5, 'progress', LEAST(v_max_attendance, 5), 'target', 5),
    jsonb_build_object('code', 'yenilmez', 'title', 'Yenilmez', 'description', 'Üst üste 5 maç yenilgi yüzü görme.', 'earned', v_max_unbeaten >= 5, 'progress', LEAST(v_max_unbeaten, 5), 'target', 5),
    jsonb_build_object('code', 'hat_trick', 'title', 'Hat-trick', 'description', 'Tek maçta 3 veya daha fazla gol at.', 'earned', v_max_match_goals >= 3, 'progress', LEAST(v_max_match_goals, 3), 'target', 3),
    jsonb_build_object('code', 'asist_krali', 'title', 'Asist Kralı', 'description', 'Tek maçta 3 asist yap veya toplamda 10 asiste ulaş.', 'earned', v_max_match_assists >= 3 OR v_total_assists >= 10, 'progress', LEAST(GREATEST(v_max_match_assists * 3, v_total_assists), 10), 'target', 10),
    jsonb_build_object('code', 'sadik_abonman', 'title', 'Sadık Abonman', 'description', 'En az 10 maça çık ve %90+ katılım oranını koru.', 'earned', v_matches_played >= 10 AND v_attendance_rate >= 90, 'progress', LEAST(v_matches_played, 10), 'target', 10),
    jsonb_build_object('code', 'nobetci_kurtarici', 'title', 'Nöbetçi Kurtarıcı', 'description', 'Yedekten asil kadroya yükselip en az 2 maça çık.', 'earned', v_promoted_played >= 2, 'progress', LEAST(v_promoted_played, 2), 'target', 2),
    jsonb_build_object('code', 'yildiz', 'title', 'Yıldız', 'description', '3 kez MVP seçil veya 3+ maçta 8,00+ ortalama yakala.', 'earned', v_mvps >= 3 OR (v_rated_matches >= 3 AND v_avg_rating >= 8.0), 'progress', LEAST(v_mvps, 3), 'target', 3),
    jsonb_build_object('code', 'kahin', 'title', 'Kâhin', 'description', 'Tahmin Liginde 2 tam skor bil veya 25 puana ulaş.', 'earned', v_exact_preds >= 2 OR v_pred_points >= 25, 'progress', LEAST(v_pred_points, 25), 'target', 25)
  );

  RETURN jsonb_build_object(
    'group_id', p_group_id,
    'member_id', p_member_id,
    'streaks', jsonb_build_object(
      'current_win', v_cur_win,
      'longest_win', v_max_win,
      'current_unbeaten', v_cur_unbeaten,
      'longest_unbeaten', v_max_unbeaten,
      'current_attendance', v_cur_attendance,
      'longest_attendance', v_max_attendance
    ),
    'badges', v_badges
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_get_player_badges(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_get_player_badges(uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5D. Saha Hesabı (Offline Split Ledger)
-- ----------------------------------------------------------------------------
ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS fee_total numeric(10,2) CHECK (fee_total IS NULL OR fee_total >= 0),
  ADD COLUMN IF NOT EXISTS gk_fee_exempt boolean NOT NULL DEFAULT false;

ALTER TABLE public.match_registrations
  ADD COLUMN IF NOT EXISTS fee_paid boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS fee_paid_at timestamptz;

CREATE OR REPLACE FUNCTION public.rpc_set_match_fee(
  p_match_id uuid,
  p_fee_total numeric,
  p_gk_fee_exempt boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_paying_count integer;
  v_per_player numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_fee_total IS NOT NULL AND p_fee_total < 0 THEN
    RAISE EXCEPTION 'Saha ücreti negatif olamaz.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Saha ücretini yalnızca yöneticiler düzenleyebilir.';
  END IF;

  UPDATE public.matches
  SET fee_total = CASE WHEN p_fee_total IS NULL THEN NULL ELSE round(p_fee_total, 2) END,
      gk_fee_exempt = COALESCE(p_gk_fee_exempt, false),
      updated_at = now()
  WHERE id = p_match_id
  RETURNING * INTO v_match;

  SELECT count(*)::integer INTO v_paying_count
  FROM public.match_registrations r
  WHERE r.match_id = p_match_id
    AND r.status = 'main'
    AND (NOT v_match.gk_fee_exempt OR NOT r.was_keeper);

  v_per_player := CASE
    WHEN v_match.fee_total IS NOT NULL AND v_paying_count > 0
    THEN round(v_match.fee_total / v_paying_count, 2)
    ELSE NULL
  END;

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'fee_total', v_match.fee_total,
    'gk_fee_exempt', v_match.gk_fee_exempt,
    'paying_count', v_paying_count,
    'per_player_fee', v_per_player
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_toggle_fee_paid(
  p_match_id uuid,
  p_member_id uuid,
  p_paid boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_reg public.match_registrations%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Ödeme durumunu yalnızca yöneticiler güncelleyebilir.';
  END IF;

  UPDATE public.match_registrations
  SET fee_paid = COALESCE(p_paid, false),
      fee_paid_at = CASE WHEN COALESCE(p_paid, false) THEN now() ELSE NULL END
  WHERE match_id = p_match_id AND group_id = v_match.group_id AND member_id = p_member_id
  RETURNING * INTO v_reg;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Oyuncu bu maçın kaydında bulunamadı.';
  END IF;

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'member_id', p_member_id,
    'fee_paid', v_reg.fee_paid,
    'fee_paid_at', v_reg.fee_paid_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_set_match_fee(uuid, numeric, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_toggle_fee_paid(uuid, uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_match_fee(uuid, numeric, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_toggle_fee_paid(uuid, uuid, boolean) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5E. Hava Durumu Coordinates on Venues
-- ----------------------------------------------------------------------------
ALTER TABLE public.venues
  ADD COLUMN IF NOT EXISTS latitude double precision CHECK (latitude IS NULL OR (latitude >= -90 AND latitude <= 90)),
  ADD COLUMN IF NOT EXISTS longitude double precision CHECK (longitude IS NULL OR (longitude >= -180 AND longitude <= 180));

-- ----------------------------------------------------------------------------
-- 5F. Yol Üstü (Carpool)
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_carpools (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  driver_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  origin_area text NOT NULL CHECK (char_length(btrim(origin_area)) BETWEEN 2 AND 80),
  total_seats integer NOT NULL CHECK (total_seats BETWEEN 1 AND 8),
  notes text CHECK (notes IS NULL OR char_length(notes) <= 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_carpools_match_driver_uidx UNIQUE (match_id, driver_member_id)
);

CREATE TABLE public.match_carpool_riders (
  carpool_id uuid NOT NULL REFERENCES public.match_carpools(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  joined_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (carpool_id, member_id)
);

CREATE INDEX match_carpools_match_idx ON public.match_carpools (match_id);
CREATE INDEX match_carpool_riders_member_idx ON public.match_carpool_riders (member_id);

CREATE TRIGGER trg_match_carpools_updated_at
  BEFORE UPDATE ON public.match_carpools
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_match_carpools_group_id
  BEFORE INSERT OR UPDATE OF group_id, match_id ON public.match_carpools
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

ALTER TABLE public.match_carpools ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_carpool_riders ENABLE ROW LEVEL SECURITY;

CREATE POLICY match_carpools_select_member ON public.match_carpools
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY match_carpool_riders_select_member ON public.match_carpool_riders
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE OR REPLACE FUNCTION public.rpc_upsert_carpool(
  p_match_id uuid,
  p_origin_area text,
  p_total_seats integer,
  p_notes text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_caller_id uuid;
  v_existing_id uuid;
  v_occupied integer := 0;
  v_row public.match_carpools%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_caller_id := public.current_member_id(v_match.group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF v_match.status IN ('completed', 'cancelled') THEN
    RAISE EXCEPTION 'Tamamlanan veya iptal edilen maç için araç paylaşımı açılamaz.';
  END IF;

  IF p_origin_area IS NULL OR char_length(btrim(p_origin_area)) NOT BETWEEN 2 AND 80 THEN
    RAISE EXCEPTION 'Kalkış bölgesi 2-80 karakter olmalıdır.';
  END IF;

  IF p_total_seats IS NULL OR p_total_seats NOT BETWEEN 1 AND 8 THEN
    RAISE EXCEPTION 'Koltuk sayısı 1 ile 8 arasında olmalıdır.';
  END IF;

  IF p_notes IS NOT NULL AND char_length(p_notes) > 200 THEN
    RAISE EXCEPTION 'Not en fazla 200 karakter olabilir.';
  END IF;

  SELECT id INTO v_existing_id
  FROM public.match_carpools
  WHERE match_id = p_match_id AND driver_member_id = v_caller_id
  FOR UPDATE;

  IF FOUND THEN
    SELECT count(*)::integer INTO v_occupied
    FROM public.match_carpool_riders WHERE carpool_id = v_existing_id;
    IF p_total_seats < v_occupied THEN
      RAISE EXCEPTION 'Mevcut yolcu sayısından (%s) daha az koltuk belirleyemezsin.', v_occupied;
    END IF;
  END IF;

  INSERT INTO public.match_carpools (
    group_id, match_id, driver_member_id, origin_area, total_seats, notes
  ) VALUES (
    v_match.group_id, p_match_id, v_caller_id, btrim(p_origin_area), p_total_seats, NULLIF(btrim(COALESCE(p_notes, '')), '')
  )
  ON CONFLICT (match_id, driver_member_id) DO UPDATE SET
    origin_area = EXCLUDED.origin_area,
    total_seats = EXCLUDED.total_seats,
    notes = EXCLUDED.notes,
    updated_at = now()
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'match_id', v_row.match_id,
    'group_id', v_row.group_id,
    'driver_member_id', v_row.driver_member_id,
    'origin_area', v_row.origin_area,
    'total_seats', v_row.total_seats,
    'occupied_seats', v_occupied,
    'notes', v_row.notes
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_delete_carpool(p_carpool_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_carpool public.match_carpools%ROWTYPE;
  v_caller_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_carpool FROM public.match_carpools WHERE id = p_carpool_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Araç paylaşımı bulunamadı.';
  END IF;

  v_caller_id := public.current_member_id(v_carpool.group_id);
  IF v_caller_id IS NULL OR (v_caller_id <> v_carpool.driver_member_id AND NOT public.is_group_admin(v_carpool.group_id)) THEN
    RAISE EXCEPTION 'Bu araç paylaşımını yalnızca sürücü veya yönetici silebilir.';
  END IF;

  DELETE FROM public.match_carpools WHERE id = p_carpool_id;
  RETURN jsonb_build_object('deleted', true, 'carpool_id', p_carpool_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_toggle_carpool_seat(p_carpool_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_carpool public.match_carpools%ROWTYPE;
  v_caller_id uuid;
  v_occupied integer;
  v_joined boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_carpool FROM public.match_carpools WHERE id = p_carpool_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Araç paylaşımı bulunamadı.';
  END IF;

  v_caller_id := public.current_member_id(v_carpool.group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF v_caller_id = v_carpool.driver_member_id THEN
    RAISE EXCEPTION 'Kendi aracında yolcu koltuğu alamazsın.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.match_carpool_riders
    WHERE carpool_id = p_carpool_id AND member_id = v_caller_id
  ) THEN
    DELETE FROM public.match_carpool_riders
    WHERE carpool_id = p_carpool_id AND member_id = v_caller_id;
    v_joined := false;
  ELSE
    SELECT count(*)::integer INTO v_occupied
    FROM public.match_carpool_riders WHERE carpool_id = p_carpool_id;
    IF v_occupied >= v_carpool.total_seats THEN
      RAISE EXCEPTION 'Bu araçta boş koltuk kalmadı.';
    END IF;

    -- Leave any other carpool in the same match first
    DELETE FROM public.match_carpool_riders r
    USING public.match_carpools c
    WHERE r.carpool_id = c.id AND c.match_id = v_carpool.match_id AND r.member_id = v_caller_id;

    INSERT INTO public.match_carpool_riders (carpool_id, group_id, member_id)
    VALUES (p_carpool_id, v_carpool.group_id, v_caller_id);
    v_joined := true;
  END IF;

  SELECT count(*)::integer INTO v_occupied
  FROM public.match_carpool_riders WHERE carpool_id = p_carpool_id;

  RETURN jsonb_build_object(
    'carpool_id', p_carpool_id,
    'match_id', v_carpool.match_id,
    'member_id', v_caller_id,
    'joined', v_joined,
    'occupied_seats', v_occupied,
    'total_seats', v_carpool.total_seats
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_upsert_carpool(uuid, text, integer, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_delete_carpool(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_toggle_carpool_seat(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_upsert_carpool(uuid, text, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_delete_carpool(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_toggle_carpool_seat(uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5G. Taktik Tahtası+ & Kenardan Canlı Skor
-- ----------------------------------------------------------------------------
ALTER TABLE public.matches
  ADD COLUMN IF NOT EXISTS team_a_note text CHECK (team_a_note IS NULL OR char_length(team_a_note) <= 240),
  ADD COLUMN IF NOT EXISTS team_b_note text CHECK (team_b_note IS NULL OR char_length(team_b_note) <= 240),
  ADD COLUMN IF NOT EXISTS team_a_formation text CHECK (team_a_formation IS NULL OR char_length(team_a_formation) <= 32),
  ADD COLUMN IF NOT EXISTS team_b_formation text CHECK (team_b_formation IS NULL OR char_length(team_b_formation) <= 32),
  ADD COLUMN IF NOT EXISTS live_started_at timestamptz;

ALTER TABLE public.match_goals
  ADD COLUMN IF NOT EXISTS minute integer CHECK (minute IS NULL OR (minute >= 0 AND minute <= 180));

CREATE OR REPLACE FUNCTION public.rpc_save_match_tactics(
  p_match_id uuid,
  p_team_a_note text,
  p_team_b_note text,
  p_team_a_formation text DEFAULT NULL,
  p_team_b_formation text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Taktik notlarını yalnızca yöneticiler düzenleyebilir.';
  END IF;

  IF v_match.status = 'cancelled' THEN
    RAISE EXCEPTION 'İptal edilen maçta taktik notu düzenlenemez.';
  END IF;

  UPDATE public.matches
  SET team_a_note = NULLIF(btrim(COALESCE(p_team_a_note, '')), ''),
      team_b_note = NULLIF(btrim(COALESCE(p_team_b_note, '')), ''),
      team_a_formation = NULLIF(btrim(COALESCE(p_team_a_formation, '')), ''),
      team_b_formation = NULLIF(btrim(COALESCE(p_team_b_formation, '')), ''),
      updated_at = now()
  WHERE id = p_match_id
  RETURNING * INTO v_match;

  RETURN jsonb_build_object(
    'match_id', v_match.id,
    'team_a_note', v_match.team_a_note,
    'team_b_note', v_match.team_b_note,
    'team_a_formation', v_match.team_a_formation,
    'team_b_formation', v_match.team_b_formation,
    'updated_at', v_match.updated_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_record_live_goal(
  p_match_id uuid,
  p_team text,
  p_scorer_member_id uuid DEFAULT NULL,
  p_assister_member_id uuid DEFAULT NULL,
  p_minute integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_goal_id uuid := NULL;
  v_team_name text;
  v_message text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_team IS NULL OR p_team NOT IN ('A', 'B') THEN
    RAISE EXCEPTION 'Geçersiz takım seçimi.';
  END IF;

  IF p_minute IS NOT NULL AND p_minute NOT BETWEEN 0 AND 180 THEN
    RAISE EXCEPTION 'Dakika 0 ile 180 arasında olmalıdır.';
  END IF;

  IF p_scorer_member_id IS NOT NULL AND p_assister_member_id IS NOT NULL
     AND p_scorer_member_id = p_assister_member_id THEN
    RAISE EXCEPTION 'Gol ve asist aynı oyuncuya yazılamaz.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Canlı gol kaydını yalnızca yöneticiler girebilir.';
  END IF;

  IF v_match.status = 'cancelled' THEN
    RAISE EXCEPTION 'İptal edilen maça gol eklenemez.';
  END IF;

  IF p_scorer_member_id IS NOT NULL OR p_assister_member_id IS NOT NULL THEN
    INSERT INTO public.match_goals (
      group_id, match_id, team, scorer_member_id, assist_member_id, minute
    ) VALUES (
      v_match.group_id, p_match_id, p_team, p_scorer_member_id, p_assister_member_id, p_minute
    )
    RETURNING id INTO v_goal_id;
  END IF;

  UPDATE public.matches
  SET score_a = CASE WHEN p_team = 'A' THEN COALESCE(score_a, 0) + 1 ELSE COALESCE(score_a, 0) END,
      score_b = CASE WHEN p_team = 'B' THEN COALESCE(score_b, 0) + 1 ELSE COALESCE(score_b, 0) END,
      live_started_at = COALESCE(live_started_at, now()),
      updated_at = now()
  WHERE id = p_match_id
  RETURNING * INTO v_match;

  v_team_name := CASE WHEN p_team = 'A' THEN v_match.team_a_name ELSE v_match.team_b_name END;
  v_message := format('Gol! %s%s (%s %s - %s %s)',
    COALESCE(public.member_display_name(p_scorer_member_id), v_team_name),
    CASE WHEN p_minute IS NOT NULL THEN format(' %s''', p_minute) ELSE '' END,
    v_match.team_a_name, v_match.score_a, v_match.score_b, v_match.team_b_name
  );

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, target_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id, v_match.group_id, public.current_member_id(v_match.group_id),
    p_scorer_member_id, 'live_goal', v_message,
    jsonb_build_object(
      'goal_id', v_goal_id,
      'team', p_team,
      'scorer_member_id', p_scorer_member_id,
      'assist_member_id', p_assister_member_id,
      'minute', p_minute
    )
  );

  RETURN jsonb_build_object(
    'match_id', v_match.id,
    'goal_id', v_goal_id,
    'team', p_team,
    'score_a', v_match.score_a,
    'score_b', v_match.score_b,
    'minute', p_minute,
    'live_started_at', v_match.live_started_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_undo_last_live_goal(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_log record;
  v_goal_id uuid;
  v_team text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_match.group_id) THEN
    RAISE EXCEPTION 'Gol geri alma işlemini yalnızca yöneticiler yapabilir.';
  END IF;

  -- Find most recent live_goal log entry that has not yet been undone
  SELECT l.id, l.metadata INTO v_log
  FROM public.match_activity_log l
  WHERE l.match_id = p_match_id
    AND l.event_type = 'live_goal'
    AND NOT EXISTS (
      SELECT 1 FROM public.match_activity_log u
      WHERE u.match_id = p_match_id
        AND u.event_type = 'live_goal_undone'
        AND (u.metadata ->> 'undone_log_id')::uuid = l.id
    )
  ORDER BY l.created_at DESC, l.id DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Geri alınacak canlı gol bulunamadı.';
  END IF;

  v_goal_id := NULLIF(v_log.metadata ->> 'goal_id', '')::uuid;
  v_team := v_log.metadata ->> 'team';

  IF v_goal_id IS NOT NULL THEN
    DELETE FROM public.match_goals WHERE id = v_goal_id AND match_id = p_match_id;
  END IF;

  UPDATE public.matches
  SET score_a = CASE WHEN v_team = 'A' THEN GREATEST(0, COALESCE(score_a, 0) - 1) ELSE COALESCE(score_a, 0) END,
      score_b = CASE WHEN v_team = 'B' THEN GREATEST(0, COALESCE(score_b, 0) - 1) ELSE COALESCE(score_b, 0) END,
      updated_at = now()
  WHERE id = p_match_id
  RETURNING * INTO v_match;

  INSERT INTO public.match_activity_log (
    match_id, group_id, actor_member_id, event_type, message_tr, metadata
  ) VALUES (
    p_match_id, v_match.group_id, public.current_member_id(v_match.group_id),
    'live_goal_undone',
    format('Son gol geri alındı (%s %s - %s %s).',
      v_match.team_a_name, v_match.score_a, v_match.score_b, v_match.team_b_name),
    jsonb_build_object('undone_log_id', v_log.id, 'undone_goal_id', v_goal_id, 'team', v_team)
  );

  RETURN jsonb_build_object(
    'match_id', v_match.id,
    'undone_goal_id', v_goal_id,
    'team', v_team,
    'score_a', v_match.score_a,
    'score_b', v_match.score_b
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_save_match_tactics(uuid, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_record_live_goal(uuid, text, uuid, uuid, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_undo_last_live_goal(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_save_match_tactics(uuid, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_record_live_goal(uuid, text, uuid, uuid, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_undo_last_live_goal(uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5H. Saat Anketi (Availability Polls)
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_polls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 2 AND 80),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
  converted_match_id uuid REFERENCES public.matches(id) ON DELETE SET NULL,
  created_by uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.match_poll_options (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  poll_id uuid NOT NULL REFERENCES public.match_polls(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  label text NOT NULL CHECK (char_length(btrim(label)) BETWEEN 1 AND 80),
  kickoff_at timestamptz,
  venue_id uuid REFERENCES public.venues(id) ON DELETE SET NULL,
  sort_order integer NOT NULL DEFAULT 0
);

CREATE TABLE public.match_poll_votes (
  option_id uuid NOT NULL REFERENCES public.match_poll_options(id) ON DELETE CASCADE,
  poll_id uuid NOT NULL REFERENCES public.match_polls(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (option_id, member_id)
);

CREATE INDEX match_polls_group_status_idx ON public.match_polls (group_id, status, created_at DESC);
CREATE INDEX match_poll_options_poll_idx ON public.match_poll_options (poll_id, sort_order);
CREATE INDEX match_poll_votes_poll_idx ON public.match_poll_votes (poll_id, member_id);

CREATE TRIGGER trg_match_polls_updated_at
  BEFORE UPDATE ON public.match_polls
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

ALTER TABLE public.match_polls ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_poll_options ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_poll_votes ENABLE ROW LEVEL SECURITY;

CREATE POLICY match_polls_select_member ON public.match_polls
  FOR SELECT TO authenticated USING (public.is_group_member(group_id));
CREATE POLICY match_poll_options_select_member ON public.match_poll_options
  FOR SELECT TO authenticated USING (public.is_group_member(group_id));
CREATE POLICY match_poll_votes_select_member ON public.match_poll_votes
  FOR SELECT TO authenticated USING (public.is_group_member(group_id));

CREATE OR REPLACE FUNCTION public.rpc_create_match_poll(
  p_group_id uuid,
  p_title text,
  p_options jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_poll_id uuid;
  v_item jsonb;
  v_idx integer := 0;
  v_label text;
  v_kickoff timestamptz;
  v_venue_id uuid;
  v_opt_id uuid;
  v_opts jsonb := '[]'::jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_admin(p_group_id) THEN
    RAISE EXCEPTION 'Saat anketini yalnızca yöneticiler oluşturabilir.';
  END IF;

  IF p_title IS NULL OR char_length(btrim(p_title)) NOT BETWEEN 2 AND 80 THEN
    RAISE EXCEPTION 'Anket başlığı 2-80 karakter olmalıdır.';
  END IF;

  IF jsonb_typeof(p_options) IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_options) NOT BETWEEN 2 AND 10 THEN
    RAISE EXCEPTION 'En az 2, en fazla 10 saat seçeneği eklemelisin.';
  END IF;

  INSERT INTO public.match_polls (group_id, title, created_by)
  VALUES (p_group_id, btrim(p_title), public.current_member_id(p_group_id))
  RETURNING id INTO v_poll_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_options)
  LOOP
    v_label := btrim(COALESCE(v_item ->> 'label', ''));
    IF char_length(v_label) NOT BETWEEN 1 AND 80 THEN
      RAISE EXCEPTION 'Her seçenek 1-80 karakter arasında olmalıdır.';
    END IF;
    v_kickoff := NULLIF(v_item ->> 'kickoff_at', '')::timestamptz;
    v_venue_id := NULLIF(v_item ->> 'venue_id', '')::uuid;

    IF v_venue_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.venues WHERE id = v_venue_id AND group_id = p_group_id
    ) THEN
      RAISE EXCEPTION 'Seçilen saha bu gruba ait değil.';
    END IF;

    INSERT INTO public.match_poll_options (poll_id, group_id, label, kickoff_at, venue_id, sort_order)
    VALUES (v_poll_id, p_group_id, v_label, v_kickoff, v_venue_id, v_idx)
    RETURNING id INTO v_opt_id;

    v_opts := v_opts || jsonb_build_array(jsonb_build_object(
      'id', v_opt_id, 'label', v_label, 'kickoff_at', v_kickoff, 'venue_id', v_venue_id, 'sort_order', v_idx
    ));
    v_idx := v_idx + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'poll_id', v_poll_id,
    'group_id', p_group_id,
    'title', btrim(p_title),
    'status', 'open',
    'options', v_opts
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_toggle_poll_vote(p_option_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_opt public.match_poll_options%ROWTYPE;
  v_poll public.match_polls%ROWTYPE;
  v_caller_id uuid;
  v_voted boolean;
  v_count integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_opt FROM public.match_poll_options WHERE id = p_option_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Anket seçeneği bulunamadı.';
  END IF;

  SELECT * INTO v_poll FROM public.match_polls WHERE id = v_opt.poll_id FOR SHARE;
  IF NOT FOUND OR v_poll.status <> 'open' THEN
    RAISE EXCEPTION 'Bu anket artık kapalı.';
  END IF;

  v_caller_id := public.current_member_id(v_poll.group_id);
  IF v_caller_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.match_poll_votes
    WHERE option_id = p_option_id AND member_id = v_caller_id
  ) THEN
    DELETE FROM public.match_poll_votes
    WHERE option_id = p_option_id AND member_id = v_caller_id;
    v_voted := false;
  ELSE
    INSERT INTO public.match_poll_votes (option_id, poll_id, group_id, member_id)
    VALUES (p_option_id, v_poll.id, v_poll.group_id, v_caller_id);
    v_voted := true;
  END IF;

  SELECT count(*)::integer INTO v_count
  FROM public.match_poll_votes WHERE option_id = p_option_id;

  RETURN jsonb_build_object(
    'poll_id', v_poll.id,
    'option_id', p_option_id,
    'voted', v_voted,
    'vote_count', v_count
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_close_match_poll(
  p_poll_id uuid,
  p_converted_match_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_poll public.match_polls%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_poll FROM public.match_polls WHERE id = p_poll_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Anket bulunamadı.';
  END IF;

  IF NOT public.is_group_admin(v_poll.group_id) THEN
    RAISE EXCEPTION 'Anketi yalnızca yöneticiler kapatabilir.';
  END IF;

  IF p_converted_match_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.matches WHERE id = p_converted_match_id AND group_id = v_poll.group_id
  ) THEN
    RAISE EXCEPTION 'Seçilen maç bu gruba ait değil.';
  END IF;

  UPDATE public.match_polls
  SET status = 'closed',
      converted_match_id = COALESCE(p_converted_match_id, converted_match_id),
      updated_at = now()
  WHERE id = p_poll_id
  RETURNING * INTO v_poll;

  RETURN jsonb_build_object(
    'poll_id', v_poll.id,
    'status', v_poll.status,
    'converted_match_id', v_poll.converted_match_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_create_match_poll(uuid, text, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_toggle_poll_vote(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_close_match_poll(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_create_match_poll(uuid, text, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_toggle_poll_vote(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_close_match_poll(uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5I. Native Push Tokens, Notification Outbox, Realtime & Safe pg_cron Guard
-- ----------------------------------------------------------------------------
CREATE TABLE public.device_push_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  platform text NOT NULL CHECK (platform IN ('ios', 'android', 'web')),
  token text NOT NULL UNIQUE CHECK (char_length(btrim(token)) BETWEEN 10 AND 512),
  device_id text CHECK (device_id IS NULL OR char_length(device_id) <= 128),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX device_push_tokens_user_idx ON public.device_push_tokens (user_id);

CREATE TRIGGER trg_device_push_tokens_updated_at
  BEFORE UPDATE ON public.device_push_tokens
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

ALTER TABLE public.device_push_tokens ENABLE ROW LEVEL SECURITY;

CREATE POLICY device_push_tokens_select_self ON public.device_push_tokens
  FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
CREATE POLICY device_push_tokens_insert_self ON public.device_push_tokens
  FOR INSERT TO authenticated WITH CHECK (user_id = (SELECT auth.uid()));
CREATE POLICY device_push_tokens_update_self ON public.device_push_tokens
  FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));
CREATE POLICY device_push_tokens_delete_self ON public.device_push_tokens
  FOR DELETE TO authenticated USING (user_id = (SELECT auth.uid()));

CREATE TABLE public.notification_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid REFERENCES public.matches(id) ON DELETE CASCADE,
  recipient_user_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  event_type text NOT NULL,
  title text NOT NULL,
  body text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'sent', 'failed')),
  attempts integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz
);

CREATE INDEX notification_outbox_pending_idx
  ON public.notification_outbox (created_at ASC)
  WHERE status = 'pending';

ALTER TABLE public.notification_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notification_outbox FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.rpc_register_push_token(
  p_platform text,
  p_token text,
  p_device_id text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.device_push_tokens%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_platform IS NULL OR p_platform NOT IN ('ios', 'android', 'web') THEN
    RAISE EXCEPTION 'Geçersiz platform.';
  END IF;

  IF p_token IS NULL OR char_length(btrim(p_token)) NOT BETWEEN 10 AND 512 THEN
    RAISE EXCEPTION 'Geçersiz bildirim anahtarı.';
  END IF;

  INSERT INTO public.device_push_tokens (user_id, platform, token, device_id, last_seen_at)
  VALUES (v_uid, p_platform, btrim(p_token), NULLIF(btrim(COALESCE(p_device_id, '')), ''), now())
  ON CONFLICT (token) DO UPDATE SET
    user_id = EXCLUDED.user_id,
    platform = EXCLUDED.platform,
    device_id = COALESCE(EXCLUDED.device_id, public.device_push_tokens.device_id),
    last_seen_at = now(),
    updated_at = now()
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'id', v_row.id,
    'platform', v_row.platform,
    'device_id', v_row.device_id,
    'registered', true
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_register_push_token(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_register_push_token(text, text, text) TO authenticated;

-- Safely add Sprint 3 live tables to supabase_realtime publication.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'match_drafts'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.match_drafts;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'match_carpools'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.match_carpools;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'match_polls'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.match_polls;
    END IF;
  END IF;
END;
$$;

-- Safely register pg_cron jobs only when pg_cron extension is installed.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND to_regprocedure('cron.schedule(text,text,text)') IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'abonman-finalize-expired-voting') THEN
      PERFORM cron.schedule(
        'abonman-finalize-expired-voting',
        '*/15 * * * *',
        'SELECT public.rpc_finalize_expired_voting(NULL);'
      );
    END IF;

    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'abonman-prune-auth-windows') THEN
      PERFORM cron.schedule(
        'abonman-prune-auth-windows',
        '0 * * * *',
        'DELETE FROM abonman_private.auth_windows WHERE started < now() - interval ''1 hour'';'
      );
    END IF;
  END IF;
END;
$$;
