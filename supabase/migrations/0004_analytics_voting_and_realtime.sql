-- ============================================================================
-- 0004_analytics_voting_and_realtime.sql
-- Post-match voting & MVP breakdown, FIFA player cards (trimmed mean + GEN),
-- season/all-time leaderboards & teammate duos (Uyum), and Supabase Realtime
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. rpc_finalize_match_voting
-- Computes transparent MVP breakdown from ratings + goals + assists + win + MVP share
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_finalize_match_voting(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_settings jsonb;
  v_weights jsonb;
  v_w_rating numeric;
  v_w_goal numeric;
  v_w_assist numeric;
  v_w_win numeric;
  v_w_mvp_share numeric;
  v_winning_team text;
  v_eligible_voters integer;
  v_actual_voters integer;
  v_is_admin boolean;
  v_mvp_member_id uuid;
  v_mvp_name text;
  v_breakdown jsonb;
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

  IF v_match.status <> 'completed' THEN
    RAISE EXCEPTION 'Oylama yalnızca tamamlanan maçlarda sonuçlandırılabilir.';
  END IF;

  v_is_admin := public.is_group_admin(v_match.group_id);

  SELECT count(*) INTO v_eligible_voters
  FROM public.match_registrations mr
  JOIN public.group_members gm ON gm.id = mr.member_id
  WHERE mr.match_id = p_match_id
    AND mr.status = 'main'
    AND gm.is_guest = false
    AND gm.user_id IS NOT NULL;

  SELECT count(DISTINCT voter_member_id) INTO v_actual_voters
  FROM public.match_ratings
  WHERE match_id = p_match_id;

  IF NOT v_is_admin
     AND v_match.voting_revealed_at IS NULL
     AND NOT (v_match.voting_closes_at IS NOT NULL AND v_match.voting_closes_at <= now())
     AND NOT (v_eligible_voters > 0 AND v_actual_voters >= v_eligible_voters)
  THEN
    RAISE EXCEPTION 'Oylama henüz tamamlanmadı. Erken sonuçlandırma için yönetici yetkisi gerekir.';
  END IF;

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
      COALESCE(p.primary_position, gm.guest_position, 'ORT') AS position
    FROM public.match_registrations mr
    JOIN public.group_members gm ON gm.id = mr.member_id
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE mr.match_id = p_match_id
      AND mr.status = 'main'
  ),
  rating_agg AS (
    SELECT
      r.target_member_id AS member_id,
      round(avg(r.score)::numeric, 2) AS avg_rating,
      count(*)::integer AS rating_count,
      count(*) FILTER (WHERE r.is_mvp_vote)::integer AS mvp_votes
    FROM public.match_ratings r
    WHERE r.match_id = p_match_id
    GROUP BY r.target_member_id
  ),
  total_mvp AS (
    SELECT GREATEST(count(*) FILTER (WHERE is_mvp_vote), 0)::numeric AS total_mvp_votes
    FROM public.match_ratings
    WHERE match_id = p_match_id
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
          s.display_name ASC
      ) AS rn
    FROM scored s
  )
  SELECT
    (max(member_id::text) FILTER (WHERE rn = 1))::uuid,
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
          'is_mvp', rn = 1
        )
        ORDER BY rn ASC
      ),
      '[]'::jsonb
    )
  INTO v_mvp_member_id, v_breakdown
  FROM ranked;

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

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'mvp_member_id', v_mvp_member_id,
    'voting_revealed_at', v_revealed_at,
    'voters_count', v_actual_voters,
    'eligible_voters_count', v_eligible_voters,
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

-- ----------------------------------------------------------------------------
-- 2. rpc_submit_match_ratings
-- Atomic ballot submit (prevents partial MVP unique index collisions) + auto-reveal
-- when all non-guest main participants have voted!
-- ----------------------------------------------------------------------------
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
  v_is_mvp boolean;
  v_mvp_count integer := 0;
  v_saved_count integer := 0;
  v_eligible_voters integer;
  v_actual_voters integer;
  v_auto_revealed boolean := false;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF p_ratings IS NULL OR jsonb_typeof(p_ratings) <> 'array' OR jsonb_array_length(p_ratings) = 0 THEN
    RAISE EXCEPTION 'En az bir oyuncu puanlaması göndermelisiniz.';
  END IF;

  SELECT * INTO v_match
  FROM public.matches
  WHERE id = p_match_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  IF v_match.status <> 'completed' THEN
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

  -- Validate payload before mutating
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    v_target_id := (v_item ->> 'target_member_id')::uuid;
    v_score := (v_item ->> 'score')::numeric(3,1);
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    IF v_target_id IS NULL OR v_target_id = v_voter_id THEN
      RAISE EXCEPTION 'Kendinize oy veremezsiniz.';
    END IF;

    IF v_score IS NULL OR v_score < 1.0 OR v_score > 10.0 THEN
      RAISE EXCEPTION 'Oyuncu puanı 1 ile 10 arasında olmalıdır.';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM public.match_registrations
      WHERE match_id = p_match_id
        AND member_id = v_target_id
        AND status = 'main'
    ) THEN
      RAISE EXCEPTION 'Yalnızca maçta oynayan oyuncular puanlanabilir.';
    END IF;

    IF v_is_mvp THEN
      v_mvp_count := v_mvp_count + 1;
    END IF;
  END LOOP;

  IF v_mvp_count > 1 THEN
    RAISE EXCEPTION 'Maçın Oyuncusu (MVP) için yalnızca 1 kişi seçebilirsiniz.';
  END IF;

  -- Clear prior MVP flag for this voter before upserting so swapping MVP never collides
  UPDATE public.match_ratings
  SET is_mvp_vote = false
  WHERE match_id = p_match_id
    AND voter_member_id = v_voter_id
    AND is_mvp_vote = true;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    v_target_id := (v_item ->> 'target_member_id')::uuid;
    v_score := (v_item ->> 'score')::numeric(3,1);
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    INSERT INTO public.match_ratings (
      group_id, match_id, voter_member_id, target_member_id, score, is_mvp_vote
    ) VALUES (
      v_match.group_id, p_match_id, v_voter_id, v_target_id, v_score, v_is_mvp
    )
    ON CONFLICT (match_id, voter_member_id, target_member_id) DO UPDATE
      SET score = EXCLUDED.score,
          is_mvp_vote = EXCLUDED.is_mvp_vote,
          updated_at = now();

    v_saved_count := v_saved_count + 1;
  END LOOP;

  SELECT count(*) INTO v_eligible_voters
  FROM public.match_registrations mr
  JOIN public.group_members gm ON gm.id = mr.member_id
  WHERE mr.match_id = p_match_id
    AND mr.status = 'main'
    AND gm.is_guest = false
    AND gm.user_id IS NOT NULL;

  SELECT count(DISTINCT voter_member_id) INTO v_actual_voters
  FROM public.match_ratings
  WHERE match_id = p_match_id;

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

-- ----------------------------------------------------------------------------
-- 3. rpc_get_match_voting_summary
-- Returns ONLY reveal progress before reveal, and ONLY anonymous aggregates after reveal!
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_get_match_voting_summary(p_match_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_match public.matches%ROWTYPE;
  v_caller_member_id uuid;
  v_eligible_voters integer;
  v_actual_voters integer;
  v_has_caller_voted boolean;
  v_is_revealed boolean;
  v_settings jsonb;
  v_weights jsonb;
  v_w_rating numeric;
  v_w_goal numeric;
  v_w_assist numeric;
  v_w_win numeric;
  v_w_mvp_share numeric;
  v_winning_team text;
  v_computed_mvp_id uuid;
  v_players jsonb;
BEGIN
  v_uid := auth.uid();
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO v_match FROM public.matches WHERE id = p_match_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_caller_member_id := public.current_member_id(v_match.group_id);
  IF v_caller_member_id IS NULL THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  SELECT count(*) INTO v_eligible_voters
  FROM public.match_registrations mr
  JOIN public.group_members gm ON gm.id = mr.member_id
  WHERE mr.match_id = p_match_id
    AND mr.status = 'main'
    AND gm.is_guest = false
    AND gm.user_id IS NOT NULL;

  SELECT count(DISTINCT voter_member_id) INTO v_actual_voters
  FROM public.match_ratings
  WHERE match_id = p_match_id;

  SELECT EXISTS (
    SELECT 1 FROM public.match_ratings
    WHERE match_id = p_match_id
      AND voter_member_id = v_caller_member_id
  ) INTO v_has_caller_voted;

  v_is_revealed := (
    v_match.voting_revealed_at IS NOT NULL
    OR (v_match.voting_closes_at IS NOT NULL AND v_match.voting_closes_at <= now())
    OR (v_eligible_voters > 0 AND v_actual_voters >= v_eligible_voters)
  );

  IF NOT v_is_revealed THEN
    RETURN jsonb_build_object(
      'match_id', p_match_id,
      'is_revealed', false,
      'eligible_voters_count', v_eligible_voters,
      'voters_count', v_actual_voters,
      'has_caller_voted', v_has_caller_voted,
      'voting_closes_at', v_match.voting_closes_at,
      'voting_revealed_at', null,
      'mvp_member_id', null,
      'players', '[]'::jsonb
    );
  END IF;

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
      COALESCE(p.primary_position, gm.guest_position, 'ORT') AS position
    FROM public.match_registrations mr
    JOIN public.group_members gm ON gm.id = mr.member_id
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE mr.match_id = p_match_id
      AND mr.status = 'main'
  ),
  rating_agg AS (
    SELECT
      r.target_member_id AS member_id,
      round(avg(r.score)::numeric, 2) AS avg_rating,
      count(*)::integer AS rating_count,
      count(*) FILTER (WHERE r.is_mvp_vote)::integer AS mvp_votes
    FROM public.match_ratings r
    WHERE r.match_id = p_match_id
    GROUP BY r.target_member_id
  ),
  total_mvp AS (
    SELECT GREATEST(count(*) FILTER (WHERE is_mvp_vote), 0)::numeric AS total_mvp_votes
    FROM public.match_ratings
    WHERE match_id = p_match_id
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
          s.display_name ASC
      ) AS rn
    FROM scored s
  )
  SELECT
    (max(member_id::text) FILTER (WHERE rn = 1))::uuid,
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
          'is_mvp', CASE
            WHEN v_match.mvp_member_id IS NOT NULL THEN (member_id = v_match.mvp_member_id)
            ELSE (rn = 1)
          END
        )
        ORDER BY rn ASC
      ),
      '[]'::jsonb
    )
  INTO v_computed_mvp_id, v_players
  FROM ranked;

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'is_revealed', true,
    'eligible_voters_count', v_eligible_voters,
    'voters_count', v_actual_voters,
    'has_caller_voted', v_has_caller_voted,
    'voting_closes_at', v_match.voting_closes_at,
    'voting_revealed_at', v_match.voting_revealed_at,
    'mvp_member_id', COALESCE(v_match.mvp_member_id, v_computed_mvp_id),
    'weights', jsonb_build_object(
      'rating', v_w_rating,
      'goal', v_w_goal,
      'assist', v_w_assist,
      'win', v_w_win,
      'mvp_vote_share', v_w_mvp_share
    ),
    'players', v_players
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. rpc_get_group_player_cards
-- Public averaged FIFA card stats with outlier-dampened trimmed mean (>= 5 votes)
-- and position-weighted GEN overall (individual voter rows stay strictly private)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rpc_get_group_player_cards(p_group_id uuid)
RETURNS TABLE (
  member_id uuid,
  user_id uuid,
  is_guest boolean,
  role text,
  display_name text,
  username text,
  avatar_url text,
  shirt_number integer,
  primary_position text,
  secondary_position text,
  dominant_foot text,
  pace integer,
  shooting integer,
  passing integer,
  defending integer,
  physical integer,
  overall integer,
  vote_count integer,
  is_trimmed boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  IF NOT public.is_group_member(p_group_id) THEN
    RAISE EXCEPTION 'Bu gruba üye değilsiniz.';
  END IF;

  RETURN QUERY
  WITH base_members AS (
    SELECT
      gm.id AS m_id,
      gm.user_id AS u_id,
      gm.is_guest AS m_is_guest,
      gm.role AS m_role,
      COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS m_display_name,
      p.username AS m_username,
      p.avatar_url AS m_avatar_url,
      p.shirt_number AS m_shirt_number,
      COALESCE(p.primary_position, gm.guest_position, 'ORT') AS m_primary_pos,
      p.secondary_position AS m_secondary_pos,
      COALESCE(p.dominant_foot, 'Sağ') AS m_dominant_foot
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE gm.group_id = p_group_id
      AND gm.merged_into_member_id IS NULL
  ),
  ranked_votes AS (
    SELECT
      v.target_member_id,
      v.pace,
      v.shooting,
      v.passing,
      v.defending,
      v.physical,
      count(*) OVER (PARTITION BY v.target_member_id) AS cnt,
      row_number() OVER (PARTITION BY v.target_member_id ORDER BY v.pace ASC, v.id ASC) AS rn_pace,
      row_number() OVER (PARTITION BY v.target_member_id ORDER BY v.shooting ASC, v.id ASC) AS rn_shooting,
      row_number() OVER (PARTITION BY v.target_member_id ORDER BY v.passing ASC, v.id ASC) AS rn_passing,
      row_number() OVER (PARTITION BY v.target_member_id ORDER BY v.defending ASC, v.id ASC) AS rn_defending,
      row_number() OVER (PARTITION BY v.target_member_id ORDER BY v.physical ASC, v.id ASC) AS rn_physical
    FROM public.player_attribute_votes v
    WHERE v.group_id = p_group_id
  ),
  agg_votes AS (
    SELECT
      rv.target_member_id,
      max(rv.cnt)::integer AS v_count,
      (max(rv.cnt) >= 5) AS v_trimmed,
      round(avg(rv.pace) FILTER (WHERE rv.cnt < 5 OR (rv.rn_pace > 1 AND rv.rn_pace < rv.cnt)))::integer AS avg_pace,
      round(avg(rv.shooting) FILTER (WHERE rv.cnt < 5 OR (rv.rn_shooting > 1 AND rv.rn_shooting < rv.cnt)))::integer AS avg_shooting,
      round(avg(rv.passing) FILTER (WHERE rv.cnt < 5 OR (rv.rn_passing > 1 AND rv.rn_passing < rv.cnt)))::integer AS avg_passing,
      round(avg(rv.defending) FILTER (WHERE rv.cnt < 5 OR (rv.rn_defending > 1 AND rv.rn_defending < rv.cnt)))::integer AS avg_defending,
      round(avg(rv.physical) FILTER (WHERE rv.cnt < 5 OR (rv.rn_physical > 1 AND rv.rn_physical < rv.cnt)))::integer AS avg_physical
    FROM ranked_votes rv
    GROUP BY rv.target_member_id
  ),
  assembled AS (
    SELECT
      bm.*,
      COALESCE(av.avg_pace, 65) AS c_pace,
      COALESCE(av.avg_shooting, 65) AS c_shooting,
      COALESCE(av.avg_passing, 65) AS c_passing,
      COALESCE(av.avg_defending, 65) AS c_defending,
      COALESCE(av.avg_physical, 65) AS c_physical,
      COALESCE(av.v_count, 0) AS c_vote_count,
      COALESCE(av.v_trimmed, false) AS c_is_trimmed
    FROM base_members bm
    LEFT JOIN agg_votes av ON av.target_member_id = bm.m_id
  ),
  final_cards AS (
    SELECT
      a.*,
      round(
        CASE a.m_primary_pos
          WHEN 'FOR' THEN a.c_pace * 0.26 + a.c_shooting * 0.34 + a.c_passing * 0.16 + a.c_defending * 0.08 + a.c_physical * 0.16
          WHEN 'DEF' THEN a.c_pace * 0.18 + a.c_shooting * 0.06 + a.c_passing * 0.18 + a.c_defending * 0.34 + a.c_physical * 0.24
          WHEN 'KL'  THEN a.c_pace * 0.14 + a.c_shooting * 0.06 + a.c_passing * 0.20 + a.c_defending * 0.36 + a.c_physical * 0.24
          ELSE            a.c_pace * 0.20 + a.c_shooting * 0.14 + a.c_passing * 0.32 + a.c_defending * 0.16 + a.c_physical * 0.18
        END
      )::integer AS c_overall
    FROM assembled a
  )
  SELECT
    fc.m_id AS member_id,
    fc.u_id AS user_id,
    fc.m_is_guest AS is_guest,
    fc.m_role AS role,
    fc.m_display_name AS display_name,
    fc.m_username AS username,
    fc.m_avatar_url AS avatar_url,
    fc.m_shirt_number AS shirt_number,
    fc.m_primary_pos AS primary_position,
    fc.m_secondary_pos AS secondary_position,
    fc.m_dominant_foot AS dominant_foot,
    fc.c_pace AS pace,
    fc.c_shooting AS shooting,
    fc.c_passing AS passing,
    fc.c_defending AS defending,
    fc.c_physical AS physical,
    fc.c_overall AS overall,
    fc.c_vote_count AS vote_count,
    fc.c_is_trimmed AS is_trimmed
  FROM final_cards fc
  ORDER BY fc.c_overall DESC, fc.m_display_name ASC;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. rpc_get_leaderboard
-- Season or All-Time stats + recent form (G/B/M) + reliability + teammate duos (Uyum)
-- ----------------------------------------------------------------------------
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
      m.mvp_member_id,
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
      COALESCE(p.primary_position, gm.guest_position, 'ORT') AS primary_position,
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
  rating_agg AS (
    SELECT
      r.target_member_id AS member_id,
      round(avg(r.score)::numeric, 2) AS avg_rating
    FROM public.match_ratings r
    JOIN scoped_matches sm ON sm.id = r.match_id
    WHERE sm.status = 'completed'
      AND sm.is_voting_revealed = true
    GROUP BY r.target_member_id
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

  -- Teammate duos (En İyi İkili / Uyum): pairs on same team in >= 2 completed matches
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
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'member_a_id', da.member_a_id,
        'member_a_name', public.member_display_name(da.member_a_id),
        'member_b_id', da.member_b_id,
        'member_b_name', public.member_display_name(da.member_b_id),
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
  FROM duo_agg da;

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
-- Explicit EXECUTE grants
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.rpc_finalize_match_voting(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_submit_match_ratings(uuid, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_get_match_voting_summary(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_get_group_player_cards(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_get_leaderboard(uuid, uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.rpc_finalize_match_voting(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_submit_match_ratings(uuid, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_match_voting_summary(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_group_player_cards(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_get_leaderboard(uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- Enable Supabase Realtime publication for live matchday tables
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'matches'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.matches;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'match_registrations'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.match_registrations;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'match_activity_log'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.match_activity_log;
    END IF;
  END IF;
END;
$$;
