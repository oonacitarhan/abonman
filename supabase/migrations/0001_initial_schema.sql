-- ============================================================================
-- 0001_initial_schema.sql
-- Abonman — Multi-group-ready PostgreSQL schema (12 core tables + indexes + triggers)
-- ============================================================================

-- Monotonic sequence for atomic FIFO squad & waitlist queue ordering
CREATE SEQUENCE IF NOT EXISTS public.match_registrations_queue_order_seq;

-- ----------------------------------------------------------------------------
-- 1. groups
-- ----------------------------------------------------------------------------
CREATE TABLE public.groups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL DEFAULT 'Abonman',
  slug text NOT NULL UNIQUE,
  emblem_url text,
  invite_code text NOT NULL UNIQUE DEFAULT upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)),
  signups_enabled boolean NOT NULL DEFAULT true,
  settings jsonb NOT NULL DEFAULT '{
    "players_per_side": 7,
    "default_day": 2,
    "default_time": "21:00",
    "default_venue_id": null,
    "late_cancel_hours": 3,
    "lock_cancel_inside_threshold": false,
    "voting_reveal_hours": 24,
    "team_a_name": "Beyaz",
    "team_a_color": "#F2F6F3",
    "team_b_name": "Siyah",
    "team_b_color": "#1C2420",
    "mvp_weights": {
      "rating": 1,
      "goal": 1,
      "assist": 0.5,
      "win": 0.5,
      "mvp_vote_share": 2
    },
    "feature_toggles": {
      "voting": true,
      "assists": true,
      "attribute_cards": true,
      "reliability": true
    }
  }'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 2. profiles
-- ----------------------------------------------------------------------------
CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username text UNIQUE,
  display_name text NOT NULL,
  avatar_url text,
  shirt_number integer CHECK (shirt_number IS NULL OR (shirt_number >= 1 AND shirt_number <= 99)),
  primary_position text NOT NULL DEFAULT 'ORT' CHECK (primary_position IN ('KL', 'DEF', 'ORT', 'FOR')),
  secondary_position text CHECK (secondary_position IS NULL OR secondary_position IN ('KL', 'DEF', 'ORT', 'FOR')),
  dominant_foot text NOT NULL DEFAULT 'Sağ' CHECK (dominant_foot IN ('Sağ', 'Sol', 'İkisi')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT profiles_username_format_chk CHECK (
    username IS NULL OR username ~ '^[a-z0-9._-]{3,32}$'
  )
);

CREATE UNIQUE INDEX profiles_username_lower_uidx
  ON public.profiles (lower(username))
  WHERE username IS NOT NULL;

-- ----------------------------------------------------------------------------
-- 3. group_members
-- ----------------------------------------------------------------------------
CREATE TABLE public.group_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  is_guest boolean NOT NULL DEFAULT false,
  guest_name text,
  guest_position text CHECK (guest_position IS NULL OR guest_position IN ('KL', 'DEF', 'ORT', 'FOR')),
  role text NOT NULL DEFAULT 'member' CHECK (role IN ('owner', 'admin', 'member')),
  merged_into_member_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  joined_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT group_members_guest_name_chk CHECK (
    (is_guest = true AND guest_name IS NOT NULL AND length(trim(guest_name)) > 0)
    OR (is_guest = false)
  ),
  CONSTRAINT group_members_no_self_merge_chk CHECK (
    merged_into_member_id IS NULL OR merged_into_member_id <> id
  )
);

CREATE UNIQUE INDEX group_members_group_user_uidx
  ON public.group_members (group_id, user_id)
  WHERE user_id IS NOT NULL;

CREATE INDEX group_members_group_id_idx ON public.group_members (group_id);
CREATE INDEX group_members_user_id_idx ON public.group_members (user_id) WHERE user_id IS NOT NULL;
CREATE INDEX group_members_merged_into_idx ON public.group_members (merged_into_member_id) WHERE merged_into_member_id IS NOT NULL;

-- ----------------------------------------------------------------------------
-- 4. venues
-- ----------------------------------------------------------------------------
CREATE TABLE public.venues (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  name text NOT NULL,
  maps_url text,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX venues_group_id_idx ON public.venues (group_id);

-- ----------------------------------------------------------------------------
-- 5. seasons
-- ----------------------------------------------------------------------------
CREATE TABLE public.seasons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  name text NOT NULL,
  start_date date NOT NULL DEFAULT CURRENT_DATE,
  end_date date,
  is_active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT seasons_date_order_chk CHECK (end_date IS NULL OR end_date >= start_date)
);

CREATE UNIQUE INDEX seasons_one_active_per_group_uidx
  ON public.seasons (group_id)
  WHERE is_active = true;

CREATE INDEX seasons_group_id_idx ON public.seasons (group_id);

-- ----------------------------------------------------------------------------
-- 6. matches
-- ----------------------------------------------------------------------------
CREATE TABLE public.matches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  season_id uuid REFERENCES public.seasons(id) ON DELETE SET NULL,
  venue_id uuid REFERENCES public.venues(id) ON DELETE SET NULL,
  title text NOT NULL,
  kickoff_at timestamptz NOT NULL,
  signup_opens_at timestamptz NOT NULL DEFAULT now(),
  players_per_side integer NOT NULL DEFAULT 7 CHECK (players_per_side >= 3 AND players_per_side <= 15),
  gk_quota_enabled boolean NOT NULL DEFAULT false,
  gk_quota_count integer NOT NULL DEFAULT 2 CHECK (gk_quota_count >= 0 AND gk_quota_count <= 4),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('scheduled', 'open', 'locked', 'teams_ready', 'completed', 'cancelled')),
  team_a_name text NOT NULL DEFAULT 'Beyaz',
  team_a_color text NOT NULL DEFAULT '#F2F6F3',
  team_b_name text NOT NULL DEFAULT 'Siyah',
  team_b_color text NOT NULL DEFAULT '#1C2420',
  score_a integer CHECK (score_a IS NULL OR score_a >= 0),
  score_b integer CHECK (score_b IS NULL OR score_b >= 0),
  voting_closes_at timestamptz,
  voting_revealed_at timestamptz,
  mvp_member_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  created_by uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX matches_group_kickoff_idx ON public.matches (group_id, kickoff_at DESC);
CREATE INDEX matches_season_id_idx ON public.matches (season_id);
CREATE INDEX matches_venue_id_idx ON public.matches (venue_id);
CREATE INDEX matches_mvp_member_id_idx ON public.matches (mvp_member_id);
CREATE INDEX matches_created_by_idx ON public.matches (created_by);

-- ----------------------------------------------------------------------------
-- 7. match_registrations
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_registrations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'main' CHECK (status IN ('main', 'waitlist', 'declined', 'cancelled', 'no_show')),
  slot_type text NOT NULL DEFAULT 'outfield' CHECK (slot_type IN ('outfield', 'gk')),
  queue_order bigint NOT NULL DEFAULT nextval('public.match_registrations_queue_order_seq'),
  team text CHECK (team IS NULL OR team IN ('A', 'B')),
  pitch_x numeric(5,2) CHECK (pitch_x IS NULL OR (pitch_x >= 0 AND pitch_x <= 100)),
  pitch_y numeric(5,2) CHECK (pitch_y IS NULL OR (pitch_y >= 0 AND pitch_y <= 100)),
  joined_at timestamptz NOT NULL DEFAULT now(),
  cancelled_at timestamptz,
  is_late_cancel boolean NOT NULL DEFAULT false,
  promoted_at timestamptz,
  CONSTRAINT match_registrations_match_member_uidx UNIQUE (match_id, member_id)
);

CREATE INDEX match_registrations_match_status_queue_idx
  ON public.match_registrations (match_id, status, queue_order);
CREATE INDEX match_registrations_member_id_idx ON public.match_registrations (member_id);
CREATE INDEX match_registrations_group_id_idx ON public.match_registrations (group_id);

-- ----------------------------------------------------------------------------
-- 8. match_activity_log
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_activity_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  actor_member_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  target_member_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  event_type text NOT NULL,
  message_tr text NOT NULL,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX match_activity_log_match_created_idx ON public.match_activity_log (match_id, created_at DESC);
CREATE INDEX match_activity_log_group_id_idx ON public.match_activity_log (group_id);
CREATE INDEX match_activity_log_actor_idx ON public.match_activity_log (actor_member_id);
CREATE INDEX match_activity_log_target_idx ON public.match_activity_log (target_member_id);

-- ----------------------------------------------------------------------------
-- 9. match_goals
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_goals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  team text NOT NULL CHECK (team IN ('A', 'B')),
  scorer_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  assist_member_id uuid REFERENCES public.group_members(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_goals_no_self_assist_chk CHECK (
    assist_member_id IS NULL OR assist_member_id <> scorer_member_id
  )
);

CREATE INDEX match_goals_match_id_idx ON public.match_goals (match_id);
CREATE INDEX match_goals_group_id_idx ON public.match_goals (group_id);
CREATE INDEX match_goals_scorer_id_idx ON public.match_goals (scorer_member_id);
CREATE INDEX match_goals_assist_id_idx ON public.match_goals (assist_member_id);

-- ----------------------------------------------------------------------------
-- 10. match_ratings
-- ----------------------------------------------------------------------------
CREATE TABLE public.match_ratings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  match_id uuid NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  voter_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  target_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  score numeric(3,1) NOT NULL CHECK (score >= 1.0 AND score <= 10.0),
  is_mvp_vote boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_ratings_match_voter_target_uidx UNIQUE (match_id, voter_member_id, target_member_id),
  CONSTRAINT match_ratings_no_self_vote_chk CHECK (voter_member_id <> target_member_id)
);

CREATE UNIQUE INDEX match_ratings_one_mvp_per_voter_uidx
  ON public.match_ratings (match_id, voter_member_id)
  WHERE is_mvp_vote = true;

CREATE INDEX match_ratings_group_id_idx ON public.match_ratings (group_id);
CREATE INDEX match_ratings_voter_id_idx ON public.match_ratings (voter_member_id);
CREATE INDEX match_ratings_target_id_idx ON public.match_ratings (target_member_id);

-- ----------------------------------------------------------------------------
-- 11. player_attribute_votes
-- ----------------------------------------------------------------------------
CREATE TABLE public.player_attribute_votes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES public.groups(id) ON DELETE CASCADE,
  voter_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  target_member_id uuid NOT NULL REFERENCES public.group_members(id) ON DELETE CASCADE,
  pace integer NOT NULL CHECK (pace >= 1 AND pace <= 99),
  shooting integer NOT NULL CHECK (shooting >= 1 AND shooting <= 99),
  passing integer NOT NULL CHECK (passing >= 1 AND passing <= 99),
  defending integer NOT NULL CHECK (defending >= 1 AND defending <= 99),
  physical integer NOT NULL CHECK (physical >= 1 AND physical <= 99),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT player_attribute_votes_uidx UNIQUE (group_id, voter_member_id, target_member_id),
  CONSTRAINT player_attribute_votes_no_self_vote_chk CHECK (voter_member_id <> target_member_id)
);

CREATE INDEX player_attribute_votes_voter_id_idx ON public.player_attribute_votes (voter_member_id);
CREATE INDEX player_attribute_votes_target_id_idx ON public.player_attribute_votes (target_member_id);

-- ----------------------------------------------------------------------------
-- 12. push_subscriptions
-- ----------------------------------------------------------------------------
CREATE TABLE public.push_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  group_id uuid REFERENCES public.groups(id) ON DELETE CASCADE,
  endpoint text NOT NULL UNIQUE,
  p256dh text NOT NULL,
  auth text NOT NULL,
  preferences jsonb NOT NULL DEFAULT '{
    "new_match": true,
    "waitlist_promoted": true,
    "teams_ready": true,
    "voting_open": true,
    "match_reminder": true
  }'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX push_subscriptions_user_id_idx ON public.push_subscriptions (user_id);
CREATE INDEX push_subscriptions_group_id_idx ON public.push_subscriptions (group_id);

-- ----------------------------------------------------------------------------
-- Trigger helpers (strict search_path = '')
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_group_id_from_match()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.group_id IS NULL THEN
    SELECT m.group_id INTO NEW.group_id
    FROM public.matches m
    WHERE m.id = NEW.match_id;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.normalize_profile_username()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.username IS NOT NULL THEN
    NEW.username := lower(trim(NEW.username));
    IF NEW.username = '' THEN
      NEW.username := NULL;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_display_name text;
  v_raw_username text;
  v_clean_username text;
  v_avatar_url text;
BEGIN
  v_display_name := COALESCE(
    NULLIF(trim(NEW.raw_user_meta_data ->> 'display_name'), ''),
    NULLIF(trim(NEW.raw_user_meta_data ->> 'full_name'), ''),
    NULLIF(trim(NEW.raw_user_meta_data ->> 'name'), ''),
    NULLIF(split_part(COALESCE(NEW.email, ''), '@', 1), ''),
    'Oyuncu'
  );

  v_raw_username := lower(trim(COALESCE(NEW.raw_user_meta_data ->> 'username', '')));
  IF v_raw_username ~ '^[a-z0-9._-]{3,32}$' THEN
    IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE lower(p.username) = v_raw_username) THEN
      v_clean_username := v_raw_username;
    END IF;
  END IF;

  v_avatar_url := COALESCE(
    NULLIF(trim(NEW.raw_user_meta_data ->> 'avatar_url'), ''),
    NULLIF(trim(NEW.raw_user_meta_data ->> 'picture'), '')
  );

  INSERT INTO public.profiles (id, display_name, username, avatar_url)
  VALUES (NEW.id, v_display_name, v_clean_username, v_avatar_url)
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.ensure_single_active_season()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.is_active = true THEN
    UPDATE public.seasons
    SET is_active = false
    WHERE group_id = NEW.group_id
      AND is_active = true
      AND id IS DISTINCT FROM NEW.id;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_groups_updated_at
  BEFORE UPDATE ON public.groups
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_seasons_single_active
  BEFORE INSERT OR UPDATE OF is_active ON public.seasons
  FOR EACH ROW EXECUTE FUNCTION public.ensure_single_active_season();

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_profiles_normalize_username
  BEFORE INSERT OR UPDATE OF username ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.normalize_profile_username();

CREATE TRIGGER trg_matches_updated_at
  BEFORE UPDATE ON public.matches
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_match_ratings_updated_at
  BEFORE UPDATE ON public.match_ratings
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_player_attribute_votes_updated_at
  BEFORE UPDATE ON public.player_attribute_votes
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_push_subscriptions_updated_at
  BEFORE UPDATE ON public.push_subscriptions
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

CREATE TRIGGER trg_match_registrations_group_id
  BEFORE INSERT ON public.match_registrations
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

CREATE TRIGGER trg_match_activity_log_group_id
  BEFORE INSERT ON public.match_activity_log
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

CREATE TRIGGER trg_match_goals_group_id
  BEFORE INSERT ON public.match_goals
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

CREATE TRIGGER trg_match_ratings_group_id
  BEFORE INSERT ON public.match_ratings
  FOR EACH ROW EXECUTE FUNCTION public.set_group_id_from_match();

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();
