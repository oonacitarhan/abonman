CREATE FUNCTION abonman_private.valid_player_stars(p_ratings jsonb, p_minimum integer)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT jsonb_typeof(p_ratings) IS NOT DISTINCT FROM 'object'
    AND NOT EXISTS (
      SELECT 1 FROM unnest(ARRAY['pace', 'shooting', 'passing', 'defending', 'physical', 'goalkeeping']) AS keys(key)
      WHERE jsonb_typeof(p_ratings -> key) IS DISTINCT FROM 'number'
        OR COALESCE(p_ratings ->> key, '') !~ CASE WHEN p_minimum = 0 THEN '^[0-5]$' ELSE '^[1-5]$' END
    );
$$;

ALTER TABLE public.match_ratings ADD COLUMN attributes jsonb
  CHECK (attributes IS NULL OR abonman_private.valid_player_stars(attributes, 1));

CREATE TABLE abonman_private.initial_player_ratings (
  member_id uuid PRIMARY KEY REFERENCES public.group_members(id) ON DELETE CASCADE,
  attributes jsonb NOT NULL CHECK (abonman_private.valid_player_stars(attributes, 0))
);

CREATE FUNCTION public.rpc_set_initial_player_ratings(p_member_id uuid, p_attributes jsonb)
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
  IF NOT abonman_private.valid_player_stars(p_attributes, 0) THEN
    RAISE EXCEPTION 'Altı başlık için 0 ile 5 arasında puan seçin.';
  END IF;

  INSERT INTO abonman_private.initial_player_ratings (member_id, attributes)
  VALUES (p_member_id, p_attributes)
  ON CONFLICT (member_id) DO UPDATE SET attributes = EXCLUDED.attributes;
END;
$$;

CREATE VIEW abonman_private.revealed_match_ratings AS
SELECT r.match_id, r.group_id, r.target_member_id, r.score, r.attributes
FROM public.match_ratings r
JOIN public.matches m ON m.id = r.match_id AND m.group_id = r.group_id
JOIN public.match_registrations target ON target.match_id = r.match_id
  AND target.member_id = r.target_member_id AND target.status = 'main'
JOIN public.match_registrations voter ON voter.match_id = r.match_id
  AND voter.member_id = r.voter_member_id AND voter.status = 'main'
JOIN public.group_members gm ON gm.id = r.voter_member_id AND NOT gm.is_guest
WHERE m.status = 'completed'
  AND (m.voting_revealed_at IS NOT NULL OR m.voting_closes_at <= now());

CREATE FUNCTION public.rpc_get_player_star_cards(p_group_id uuid)
RETURNS TABLE (
  member_id uuid, user_id uuid, is_guest boolean, role text, display_name text, username text,
  avatar_url text, shirt_number integer, primary_position text, secondary_position text,
  positions text[], dominant_foot text, pace numeric, shooting numeric, passing numeric,
  defending numeric, physical numeric, goalkeeping numeric, overall numeric, vote_count integer,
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
      round(avg((r.attributes ->> 'goalkeeping')::numeric), 2) AS goalkeeping,
      count(*)::integer AS votes
    FROM abonman_private.revealed_match_ratings r
    WHERE r.group_id = p_group_id AND r.attributes IS NOT NULL
    GROUP BY r.target_member_id
  ), cards AS (
    SELECT gm.id AS player_id, gm.user_id, gm.is_guest, gm.role,
      COALESCE(p.display_name, gm.guest_name, 'Oyuncu') AS name, p.username, p.avatar_url, p.shirt_number,
      COALESCE(p.primary_position, gm.guest_position, 'ORT') AS main_position, p.secondary_position,
      COALESCE(p.positions, ARRAY[COALESCE(gm.guest_position, 'ORT')]) AS positions,
      COALESCE(p.dominant_foot, 'Sağ') AS foot,
      COALESCE(a.pace, (i.attributes ->> 'pace')::numeric, 0) AS pace,
      COALESCE(a.shooting, (i.attributes ->> 'shooting')::numeric, 0) AS shooting,
      COALESCE(a.passing, (i.attributes ->> 'passing')::numeric, 0) AS passing,
      COALESCE(a.defending, (i.attributes ->> 'defending')::numeric, 0) AS defending,
      COALESCE(a.physical, (i.attributes ->> 'physical')::numeric, 0) AS physical,
      COALESCE(a.goalkeeping, (i.attributes ->> 'goalkeeping')::numeric, 0) AS goalkeeping,
      COALESCE(a.votes, 0) AS votes,
      CASE WHEN public.is_group_admin(p_group_id) THEN i.attributes END AS initial
    FROM public.group_members gm
    LEFT JOIN public.profiles p ON p.id = gm.user_id
    LEFT JOIN peer a ON a.player_id = gm.id
    LEFT JOIN abonman_private.initial_player_ratings i ON i.member_id = gm.id
    WHERE gm.group_id = p_group_id AND gm.merged_into_member_id IS NULL
  )
  SELECT c.player_id, c.user_id, c.is_guest, c.role, c.name, c.username, c.avatar_url, c.shirt_number,
    c.main_position, c.secondary_position, c.positions, c.foot, c.pace, c.shooting,
    c.passing, c.defending, c.physical, c.goalkeeping,
    round((c.pace + c.shooting + c.passing + c.defending + c.physical + c.goalkeeping) / 6, 2),
    c.votes, c.initial
  FROM cards c ORDER BY c.name, c.player_id;
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_get_player_star_cards(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_get_player_star_cards(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.rpc_set_initial_player_ratings(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_set_initial_player_ratings(uuid, jsonb) TO authenticated;


-- Preserve historical 10-point scores and calculate new scores from six stars.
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
    v_attributes := v_item -> 'attributes';
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    IF v_target_id IS NULL OR v_target_id = v_voter_id THEN
      RAISE EXCEPTION 'Kendinize oy veremezsiniz.';
    END IF;

    IF v_target_id = ANY(v_target_ids) THEN
      RAISE EXCEPTION 'Her oyuncu yalnızca bir kez puanlanabilir.';
    END IF;
    v_target_ids := array_append(v_target_ids, v_target_id);

    IF NOT abonman_private.valid_player_stars(v_attributes, 1) THEN
      RAISE EXCEPTION 'Altı başlık için 1 ile 5 arasında yıldız seçin.';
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
    v_attributes := v_item -> 'attributes';
    v_score := (
      (v_attributes ->> 'pace')::numeric + (v_attributes ->> 'shooting')::numeric
      + (v_attributes ->> 'passing')::numeric + (v_attributes ->> 'defending')::numeric
      + (v_attributes ->> 'physical')::numeric + (v_attributes ->> 'goalkeeping')::numeric
    ) / 3;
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

-- Use the revealed per-match averages for both the season rating and rating form.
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
  match_ratings AS (
    SELECT r.target_member_id AS member_id, sm.id AS match_id, sm.kickoff_at,
      avg(CASE WHEN r.attributes IS NULL THEN r.score / 2
        ELSE ((r.attributes ->> 'pace')::numeric + (r.attributes ->> 'shooting')::numeric
          + (r.attributes ->> 'passing')::numeric + (r.attributes ->> 'defending')::numeric
          + (r.attributes ->> 'physical')::numeric + (r.attributes ->> 'goalkeeping')::numeric) / 6
      END) AS match_rating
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
