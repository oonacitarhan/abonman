-- Submit ballots through one transaction and share MVP calculation across match and season views.

CREATE FUNCTION public.match_mvp_breakdown(p_match_id uuid, p_recorded_mvp_id uuid DEFAULT NULL)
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
      COALESCE(p.primary_position, gm.guest_position, 'ORT') AS position
    FROM public.match_registrations mr
    JOIN public.group_members gm ON gm.id = mr.member_id
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    WHERE mr.match_id = p_match_id
      AND mr.status = 'main'
      AND gm.group_id = v_match.group_id
  ),
  valid_ratings AS (
    SELECT r.*
    FROM public.match_ratings r
    JOIN participants p_voter ON p_voter.member_id = r.voter_member_id
    JOIN participants p_target ON p_target.member_id = r.target_member_id
    JOIN public.group_members voter ON voter.id = r.voter_member_id
    WHERE r.match_id = p_match_id AND r.group_id = v_match.group_id
      AND NOT voter.is_guest AND voter.user_id IS NOT NULL
      AND voter.merged_into_member_id IS NULL
  ),
  rating_agg AS (
    SELECT
      r.target_member_id AS member_id,
      round(avg(r.score)::numeric, 2) AS avg_rating,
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
    FROM scored s
  )
  SELECT
    COALESCE(p_recorded_mvp_id, (max(member_id::text) FILTER (WHERE rn = 1))::uuid),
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
          'is_mvp', COALESCE(member_id = p_recorded_mvp_id, rn = 1)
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

CREATE FUNCTION public.match_ballot_progress(p_match_id uuid, p_caller_id uuid)
RETURNS TABLE (eligible_voters integer, actual_voters integer, caller_voted boolean)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH participants AS (
    SELECT r.member_id, g.user_id IS NOT NULL AND NOT g.is_guest
           AND g.merged_into_member_id IS NULL AS can_vote
    FROM public.match_registrations r
    JOIN public.matches m ON m.id = r.match_id AND m.group_id = r.group_id
    JOIN public.group_members g ON g.id = r.member_id AND g.group_id = r.group_id
    WHERE r.match_id = p_match_id AND r.status = 'main'
  ),
  complete_ballots AS (
    SELECT r.voter_member_id
    FROM public.match_ratings r
    JOIN participants voter ON voter.member_id = r.voter_member_id AND voter.can_vote
    JOIN participants target ON target.member_id = r.target_member_id
    WHERE r.match_id = p_match_id
    GROUP BY r.voter_member_id
    HAVING count(*) = (SELECT count(*) - 1 FROM participants)
      AND count(*) FILTER (WHERE r.is_mvp_vote) = 1
  )
  SELECT (SELECT count(*)::integer FROM participants WHERE can_vote),
         count(*)::integer, COALESCE(bool_or(voter_member_id = p_caller_id), false)
  FROM complete_ballots;
$$;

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

  RETURN v_result || jsonb_build_object(
    'match_id', p_match_id,
    'mvp_member_id', v_mvp_member_id,
    'voting_revealed_at', v_revealed_at,
    'voters_count', v_actual_voters,
    'eligible_voters_count', v_eligible_voters
  );
END;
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
  v_score numeric;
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

  IF jsonb_array_length(p_ratings) NOT BETWEEN 1 AND 29 THEN
    RAISE EXCEPTION 'En az bir oyuncu puanlaması göndermelisiniz.';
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

  -- Validate payload before mutating
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    v_target_id := (v_item ->> 'target_member_id')::uuid;
    v_score := (v_item ->> 'score')::numeric;
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    IF v_target_id IS NULL OR v_target_id = v_voter_id THEN
      RAISE EXCEPTION 'Kendinize oy veremezsiniz.';
    END IF;

    IF v_target_id = ANY(v_target_ids) THEN
      RAISE EXCEPTION 'Her oyuncu yalnızca bir kez puanlanabilir.';
    END IF;
    v_target_ids := array_append(v_target_ids, v_target_id);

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

  IF v_mvp_count <> 1 THEN
    RAISE EXCEPTION 'Maçın Oyuncusu (MVP) için 1 kişi seçmelisiniz.';
  END IF;

  IF cardinality(v_target_ids) <> (
    SELECT count(*) FROM public.match_registrations
    WHERE match_id = p_match_id AND status = 'main' AND member_id <> v_voter_id
  ) THEN
    RAISE EXCEPTION 'Oy kullanmak için tüm takım arkadaşlarınızı puanlayın.';
  END IF;

  DELETE FROM public.match_ratings
  WHERE match_id = p_match_id AND voter_member_id = v_voter_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_ratings)
  LOOP
    v_target_id := (v_item ->> 'target_member_id')::uuid;
    v_score := (v_item ->> 'score')::numeric;
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    INSERT INTO public.match_ratings (
      group_id, match_id, voter_member_id, target_member_id, score, is_mvp_vote
    ) VALUES (
      v_match.group_id, p_match_id, v_voter_id, v_target_id, v_score, v_is_mvp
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
  v_result jsonb;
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

  SELECT eligible_voters, actual_voters, caller_voted
  INTO v_eligible_voters, v_actual_voters, v_has_caller_voted
  FROM public.match_ballot_progress(p_match_id, v_caller_member_id);

  v_is_revealed := v_match.status = 'completed' AND (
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

  v_result := public.match_mvp_breakdown(p_match_id, v_match.mvp_member_id);

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'is_revealed', true,
    'eligible_voters_count', v_eligible_voters,
    'voters_count', v_actual_voters,
    'has_caller_voted', v_has_caller_voted,
    'voting_closes_at', v_match.voting_closes_at,
    'voting_revealed_at', v_match.voting_revealed_at,
    'mvp_member_id', (v_result ->> 'mvp_member_id')::uuid,
    'weights', v_result -> 'weights',
    'players', v_result -> 'breakdown'
  );
END;
$$;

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

REVOKE INSERT, UPDATE, DELETE ON public.match_ratings FROM PUBLIC, anon, authenticated;
DROP POLICY match_ratings_insert_voter ON public.match_ratings;
DROP POLICY match_ratings_update_voter ON public.match_ratings;
DROP POLICY match_ratings_delete_voter ON public.match_ratings;
REVOKE EXECUTE ON FUNCTION public.can_vote_in_match(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION public.match_mvp_breakdown(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.match_ballot_progress(uuid, uuid) FROM PUBLIC, anon, authenticated;
