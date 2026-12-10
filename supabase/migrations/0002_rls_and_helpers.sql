-- ============================================================================
-- 0002_rls_and_helpers.sql
-- Security Definer RLS helpers & strict single-policy-per-action RLS policies
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Non-recursive SECURITY DEFINER helper functions
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_group_member(p_group_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = (SELECT auth.uid())
      AND gm.merged_into_member_id IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION public.is_group_admin(p_group_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = (SELECT auth.uid())
      AND gm.role IN ('owner', 'admin')
      AND gm.merged_into_member_id IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION public.is_group_owner(p_group_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members gm
    WHERE gm.group_id = p_group_id
      AND gm.user_id = (SELECT auth.uid())
      AND gm.role = 'owner'
      AND gm.merged_into_member_id IS NULL
  );
$$;

CREATE OR REPLACE FUNCTION public.current_member_id(p_group_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT gm.id
  FROM public.group_members gm
  WHERE gm.group_id = p_group_id
    AND gm.user_id = (SELECT auth.uid())
    AND gm.merged_into_member_id IS NULL
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.shares_group_with_user(p_target_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.group_members gm_self
    JOIN public.group_members gm_other
      ON gm_other.group_id = gm_self.group_id
    WHERE gm_self.user_id = (SELECT auth.uid())
      AND gm_self.merged_into_member_id IS NULL
      AND gm_other.user_id = p_target_user_id
  );
$$;

CREATE OR REPLACE FUNCTION public.member_display_name(p_member_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(p.display_name, gm.guest_name, 'Oyuncu')
  FROM public.group_members gm
  LEFT JOIN public.profiles p ON p.id = gm.user_id
  WHERE gm.id = p_member_id;
$$;

CREATE OR REPLACE FUNCTION public.can_vote_in_match(
  p_match_id uuid,
  p_voter_member_id uuid,
  p_target_member_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.matches m
    JOIN public.match_registrations r_voter
      ON r_voter.match_id = m.id
     AND r_voter.member_id = p_voter_member_id
     AND r_voter.status = 'main'
    JOIN public.match_registrations r_target
      ON r_target.match_id = m.id
     AND r_target.member_id = p_target_member_id
     AND r_target.status = 'main'
    WHERE m.id = p_match_id
      AND m.status = 'completed'
      AND m.voting_revealed_at IS NULL
      AND (m.voting_closes_at IS NULL OR m.voting_closes_at > now())
  );
$$;

REVOKE ALL ON FUNCTION public.is_group_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_group_admin(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_group_owner(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.current_member_id(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.shares_group_with_user(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.member_display_name(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.can_vote_in_match(uuid, uuid, uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.is_group_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_group_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_group_owner(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_member_id(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shares_group_with_user(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.member_display_name(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_vote_in_match(uuid, uuid, uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. Enable RLS on all 12 tables
-- ----------------------------------------------------------------------------
ALTER TABLE public.groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.venues ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.seasons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.matches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_activity_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.match_ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.player_attribute_votes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;

-- ----------------------------------------------------------------------------
-- 3. RLS Policies (max 1 permissive policy per action, TO authenticated)
-- ----------------------------------------------------------------------------

-- groups (creation happens via rpc_bootstrap_or_join_group)
CREATE POLICY groups_select_member ON public.groups
  FOR SELECT TO authenticated
  USING (public.is_group_member(id));

CREATE POLICY groups_update_admin ON public.groups
  FOR UPDATE TO authenticated
  USING (public.is_group_admin(id))
  WITH CHECK (public.is_group_admin(id));

CREATE POLICY groups_delete_owner ON public.groups
  FOR DELETE TO authenticated
  USING (public.is_group_owner(id));

-- profiles
CREATE POLICY profiles_select_group_or_self ON public.profiles
  FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = id OR public.shares_group_with_user(id));

CREATE POLICY profiles_insert_self ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT auth.uid()) = id);

CREATE POLICY profiles_update_self ON public.profiles
  FOR UPDATE TO authenticated
  USING ((SELECT auth.uid()) = id)
  WITH CHECK ((SELECT auth.uid()) = id);

-- group_members
CREATE POLICY group_members_select_member ON public.group_members
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY group_members_insert_guest_admin ON public.group_members
  FOR INSERT TO authenticated
  WITH CHECK (
    public.is_group_admin(group_id)
    AND is_guest = true
    AND user_id IS NULL
    AND role = 'member'
  );

CREATE POLICY group_members_update_owner_or_admin_member ON public.group_members
  FOR UPDATE TO authenticated
  USING (
    public.is_group_owner(group_id)
    OR (public.is_group_admin(group_id) AND role = 'member')
  )
  WITH CHECK (
    public.is_group_owner(group_id)
    OR (public.is_group_admin(group_id) AND role = 'member')
  );

CREATE POLICY group_members_delete_owner_or_guest_admin ON public.group_members
  FOR DELETE TO authenticated
  USING (
    public.is_group_owner(group_id)
    OR (public.is_group_admin(group_id) AND is_guest = true)
  );

-- venues
CREATE POLICY venues_select_member ON public.venues
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY venues_insert_admin ON public.venues
  FOR INSERT TO authenticated
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY venues_update_admin ON public.venues
  FOR UPDATE TO authenticated
  USING (public.is_group_admin(group_id))
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY venues_delete_admin ON public.venues
  FOR DELETE TO authenticated
  USING (public.is_group_admin(group_id));

-- seasons
CREATE POLICY seasons_select_member ON public.seasons
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY seasons_insert_admin ON public.seasons
  FOR INSERT TO authenticated
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY seasons_update_admin ON public.seasons
  FOR UPDATE TO authenticated
  USING (public.is_group_admin(group_id))
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY seasons_delete_admin ON public.seasons
  FOR DELETE TO authenticated
  USING (public.is_group_admin(group_id));

-- matches
CREATE POLICY matches_select_member ON public.matches
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY matches_insert_admin ON public.matches
  FOR INSERT TO authenticated
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY matches_update_admin ON public.matches
  FOR UPDATE TO authenticated
  USING (public.is_group_admin(group_id))
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY matches_delete_admin ON public.matches
  FOR DELETE TO authenticated
  USING (public.is_group_admin(group_id));

-- match_registrations (players mutate ONLY via atomic FIFO RPCs; admins may update teams/pitch/no_show)
CREATE POLICY match_registrations_select_member ON public.match_registrations
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY match_registrations_insert_admin ON public.match_registrations
  FOR INSERT TO authenticated
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY match_registrations_update_admin ON public.match_registrations
  FOR UPDATE TO authenticated
  USING (public.is_group_admin(group_id))
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY match_registrations_delete_admin ON public.match_registrations
  FOR DELETE TO authenticated
  USING (public.is_group_admin(group_id));

-- match_activity_log
CREATE POLICY match_activity_log_select_member ON public.match_activity_log
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY match_activity_log_insert_admin ON public.match_activity_log
  FOR INSERT TO authenticated
  WITH CHECK (public.is_group_admin(group_id));

-- match_goals
CREATE POLICY match_goals_select_member ON public.match_goals
  FOR SELECT TO authenticated
  USING (public.is_group_member(group_id));

CREATE POLICY match_goals_insert_admin ON public.match_goals
  FOR INSERT TO authenticated
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY match_goals_update_admin ON public.match_goals
  FOR UPDATE TO authenticated
  USING (public.is_group_admin(group_id))
  WITH CHECK (public.is_group_admin(group_id));

CREATE POLICY match_goals_delete_admin ON public.match_goals
  FOR DELETE TO authenticated
  USING (public.is_group_admin(group_id));

-- match_ratings (STRICT ANONYMITY: ONLY the voter can ever see their own rows!)
CREATE POLICY match_ratings_select_voter_only ON public.match_ratings
  FOR SELECT TO authenticated
  USING (voter_member_id = public.current_member_id(group_id));

CREATE POLICY match_ratings_insert_voter ON public.match_ratings
  FOR INSERT TO authenticated
  WITH CHECK (
    voter_member_id = public.current_member_id(group_id)
    AND voter_member_id <> target_member_id
    AND public.can_vote_in_match(match_id, voter_member_id, target_member_id)
  );

CREATE POLICY match_ratings_update_voter ON public.match_ratings
  FOR UPDATE TO authenticated
  USING (
    voter_member_id = public.current_member_id(group_id)
    AND public.can_vote_in_match(match_id, voter_member_id, target_member_id)
  )
  WITH CHECK (
    voter_member_id = public.current_member_id(group_id)
    AND voter_member_id <> target_member_id
    AND public.can_vote_in_match(match_id, voter_member_id, target_member_id)
  );

CREATE POLICY match_ratings_delete_voter ON public.match_ratings
  FOR DELETE TO authenticated
  USING (
    voter_member_id = public.current_member_id(group_id)
    AND public.can_vote_in_match(match_id, voter_member_id, target_member_id)
  );

-- player_attribute_votes (STRICT ANONYMITY: ONLY the voter can ever see their own rows!)
CREATE POLICY player_attribute_votes_select_voter_only ON public.player_attribute_votes
  FOR SELECT TO authenticated
  USING (voter_member_id = public.current_member_id(group_id));

CREATE POLICY player_attribute_votes_insert_voter ON public.player_attribute_votes
  FOR INSERT TO authenticated
  WITH CHECK (
    voter_member_id = public.current_member_id(group_id)
    AND voter_member_id <> target_member_id
    AND public.is_group_member(group_id)
  );

CREATE POLICY player_attribute_votes_update_voter ON public.player_attribute_votes
  FOR UPDATE TO authenticated
  USING (voter_member_id = public.current_member_id(group_id))
  WITH CHECK (
    voter_member_id = public.current_member_id(group_id)
    AND voter_member_id <> target_member_id
    AND public.is_group_member(group_id)
  );

CREATE POLICY player_attribute_votes_delete_voter ON public.player_attribute_votes
  FOR DELETE TO authenticated
  USING (voter_member_id = public.current_member_id(group_id));

-- push_subscriptions (strictly self-owned)
CREATE POLICY push_subscriptions_select_self ON public.push_subscriptions
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

CREATE POLICY push_subscriptions_insert_self ON public.push_subscriptions
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));

CREATE POLICY push_subscriptions_update_self ON public.push_subscriptions
  FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));

CREATE POLICY push_subscriptions_delete_self ON public.push_subscriptions
  FOR DELETE TO authenticated
  USING (user_id = (SELECT auth.uid()));
