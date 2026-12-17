-- Overall match rating ("Genel puan").
--
-- Players now give each teammate a single 1..10 overall rating after a match.
-- The five skill scores become an optional breakdown that only feeds the
-- player cards. match_ratings.score is the authoritative overall rating, so
-- every average, ranking and MVP calculation built on field_score() follows it.

-- 1. Make existing rows consistent before score becomes authoritative: rows
--    with a skill breakdown keep the average they already produced.
UPDATE public.match_ratings
SET score = round((
  (attributes ->> 'pace')::numeric + (attributes ->> 'shooting')::numeric
  + (attributes ->> 'passing')::numeric + (attributes ->> 'defending')::numeric
  + (attributes ->> 'physical')::numeric
) / 5, 1)
WHERE attributes IS NOT NULL;

-- 2. The stored overall rating wins; initial ratings (no score) still use the
--    skill average.
CREATE OR REPLACE FUNCTION abonman_private.field_stars(a jsonb, legacy_score numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN legacy_score IS NOT NULL THEN legacy_score
    WHEN a IS NULL THEN NULL
    ELSE (
      (a ->> 'pace')::numeric + (a ->> 'shooting')::numeric + (a ->> 'passing')::numeric
      + (a ->> 'defending')::numeric + (a ->> 'physical')::numeric
    ) / 5
  END;
$$;
REVOKE ALL ON FUNCTION abonman_private.field_stars(jsonb, numeric) FROM PUBLIC, anon, authenticated;

-- 3. Ballot items: { target_member_id, overall (1..10), attributes?, is_mvp_vote }.
--    Clients from before this change send only attributes; their overall is
--    the skill average.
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
    v_attributes := NULLIF(v_item -> 'attributes', 'null'::jsonb);
    v_is_mvp := COALESCE((v_item ->> 'is_mvp_vote')::boolean, false);

    IF v_target_id IS NULL OR v_target_id = v_voter_id THEN
      RAISE EXCEPTION 'Kendinize oy veremezsiniz.';
    END IF;

    IF v_target_id = ANY(v_target_ids) THEN
      RAISE EXCEPTION 'Her oyuncu yalnızca bir kez puanlanabilir.';
    END IF;
    v_target_ids := array_append(v_target_ids, v_target_id);

    IF v_item ? 'overall' AND NULLIF(v_item -> 'overall', 'null'::jsonb) IS NOT NULL THEN
      IF jsonb_typeof(v_item -> 'overall') IS DISTINCT FROM 'number'
         OR (v_item ->> 'overall') !~ '^([1-9]|10)$' THEN
        RAISE EXCEPTION 'Genel puan 1 ile 10 arasında olmalı.';
      END IF;
    ELSIF v_attributes IS NULL THEN
      RAISE EXCEPTION 'Her oyuncu için 1 ile 10 arasında genel puan seçin.';
    END IF;

    IF v_attributes IS NOT NULL THEN
      v_attributes := v_attributes - 'goalkeeping';
      IF NOT abonman_private.valid_player_scores(v_attributes, 1) THEN
        RAISE EXCEPTION 'Beş başlık için 1 ile 10 arasında puan seçin.';
      END IF;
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
    v_attributes := NULLIF(v_item -> 'attributes', 'null'::jsonb);
    IF v_attributes IS NOT NULL THEN
      v_attributes := v_attributes - 'goalkeeping';
    END IF;
    v_score := CASE
      WHEN NULLIF(v_item -> 'overall', 'null'::jsonb) IS NOT NULL
        THEN (v_item ->> 'overall')::numeric
      ELSE round(abonman_private.field_stars(v_attributes, NULL), 1)
    END;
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

REVOKE ALL ON FUNCTION public.rpc_submit_match_ratings(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_submit_match_ratings(uuid, jsonb) TO authenticated;
