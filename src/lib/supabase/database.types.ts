export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[];

export type PlayerPosition = "KL" | "DEF" | "ORT" | "FOR";
export type DominantFoot = "Sağ" | "Sol" | "İkisi";
export type MemberRole = "owner" | "admin" | "member";
export type MatchStatus =
  | "scheduled"
  | "open"
  | "locked"
  | "teams_ready"
  | "completed"
  | "cancelled";
export type RegistrationStatus =
  | "main"
  | "waitlist"
  | "declined"
  | "cancelled"
  | "no_show";
export type SlotType = "outfield" | "gk";
export type TeamSide = "A" | "B";

export interface MvpWeights {
  rating: number;
  goal: number;
  assist: number;
  win: number;
  mvp_vote_share: number;
}

export interface FeatureToggles {
  voting: boolean;
  assists: boolean;
  attribute_cards: boolean;
  reliability: boolean;
}

export interface GroupSettings {
  players_per_side: number;
  default_day: number;
  default_time: string;
  default_venue_id: string | null;
  late_cancel_hours: number;
  lock_cancel_inside_threshold: boolean;
  voting_reveal_hours: number;
  team_a_name: string;
  team_a_color: string;
  team_b_name: string;
  team_b_color: string;
  mvp_weights: MvpWeights;
  feature_toggles: FeatureToggles;
}

export interface PushPreferences {
  new_match: boolean;
  waitlist_promoted: boolean;
  teams_ready: boolean;
  voting_open: boolean;
  match_reminder: boolean;
}

export interface GroupStatusResult {
  has_group: boolean;
  requires_bootstrap: boolean;
  invite_valid: boolean | null;
  signups_enabled: boolean;
  group: {
    id: string;
    name: string;
    slug: string;
    emblem_url: string | null;
  } | null;
}

export interface BootstrapOrJoinResult {
  status: "bootstrapped_owner" | "joined_member" | "already_member";
  group_id: string;
  group_name: string;
  member_id: string;
  role: MemberRole;
  invite_code?: string;
}

export interface JoinMatchResult {
  registration_id: string;
  match_id: string;
  member_id: string;
  status: "main" | "waitlist";
  slot_type: SlotType;
  queue_order: number;
  waitlist_position: number | null;
  main_count: number;
  waitlist_count: number;
  capacity: number;
  already_registered: boolean;
}

export interface CancelRegistrationResult {
  match_id: string;
  cancelled_member_id: string;
  was_main: boolean;
  is_late_cancel: boolean;
  promoted_member_id: string | null;
  promoted_user_id: string | null;
  promoted_display_name: string | null;
  waitlist_remaining: number;
  message_tr: string;
}

export interface DeclineMatchResult {
  match_id: string;
  member_id: string;
  status: "declined";
  was_main: boolean;
  is_late_cancel: boolean;
  promoted_member_id: string | null;
  promoted_user_id: string | null;
  promoted_display_name: string | null;
  message_tr: string;
}

export interface MergeGuestResult {
  merged: boolean;
  guest_member_id: string;
  target_member_id: string;
  registrations_moved: number;
  goals_moved: number;
  ratings_moved: number;
  attribute_votes_moved: number;
}

export interface SubmitRatingsResult {
  match_id: string;
  saved_count: number;
  voters_count: number;
  eligible_voters_count: number;
  auto_revealed: boolean;
}

export interface VotingPlayerBreakdown {
  member_id: string;
  display_name: string;
  avatar_url: string | null;
  position: PlayerPosition;
  team: TeamSide | null;
  avg_rating: number;
  rating_count: number;
  mvp_votes: number;
  mvp_vote_share: number;
  goals: number;
  assists: number;
  won: boolean;
  total_points: number;
  is_mvp: boolean;
}

export interface FinalizeVotingResult {
  match_id: string;
  mvp_member_id: string | null;
  voting_revealed_at: string;
  voters_count: number;
  eligible_voters_count: number;
  weights: MvpWeights;
  breakdown: VotingPlayerBreakdown[];
}

export interface VotingSummaryResult {
  match_id: string;
  is_revealed: boolean;
  eligible_voters_count: number;
  voters_count: number;
  has_caller_voted: boolean;
  voting_closes_at: string | null;
  voting_revealed_at: string | null;
  mvp_member_id: string | null;
  weights?: MvpWeights;
  players: VotingPlayerBreakdown[];
}

export interface PlayerCardRow {
  member_id: string;
  user_id: string | null;
  is_guest: boolean;
  role: MemberRole;
  display_name: string;
  username: string | null;
  avatar_url: string | null;
  shirt_number: number | null;
  primary_position: PlayerPosition;
  secondary_position: PlayerPosition | null;
  dominant_foot: DominantFoot;
  pace: number;
  shooting: number;
  passing: number;
  defending: number;
  physical: number;
  overall: number;
  vote_count: number;
  is_trimmed: boolean;
}

export interface LeaderboardPlayer {
  member_id: string;
  user_id: string | null;
  is_guest: boolean;
  display_name: string;
  username: string | null;
  avatar_url: string | null;
  primary_position: PlayerPosition;
  shirt_number: number | null;
  matches_played: number;
  wins: number;
  draws: number;
  losses: number;
  win_rate: number;
  goals: number;
  assists: number;
  mvps: number;
  avg_rating: number | null;
  recent_form: ("G" | "B" | "M")[];
  late_cancels: number;
  no_shows: number;
  attendance_rate: number | null;
}

export interface TeammateDuo {
  member_a_id: string;
  member_a_name: string;
  member_b_id: string;
  member_b_name: string;
  matches_together: number;
  wins: number;
  draws: number;
  losses: number;
  win_rate: number;
}

export interface LeaderboardResult {
  group_id: string;
  season_id: string | null;
  completed_matches_count: number;
  players: LeaderboardPlayer[];
  duos: TeammateDuo[];
}

export interface MatchOgPreview {
  match_id: string;
  group_name: string | null;
  title: string;
  kickoff_at: string;
  venue_name: string | null;
  players_per_side: number;
  capacity: number;
  main_count: number;
  waitlist_count: number;
  status: MatchStatus;
  team_a_name: string;
  team_a_color: string;
  team_b_name: string;
  team_b_color: string;
  score_a: number | null;
  score_b: number | null;
  mvp_display_name: string | null;
}

export type Database = {
  public: {
    Tables: {
      groups: {
        Row: {
          id: string;
          name: string;
          slug: string;
          emblem_url: string | null;
          invite_code: string;
          signups_enabled: boolean;
          settings: Json;
          created_at: string;
          updated_at: string;
        };
        Insert: {
          id?: string;
          name?: string;
          slug: string;
          emblem_url?: string | null;
          invite_code?: string;
          signups_enabled?: boolean;
          settings?: Json;
          created_at?: string;
          updated_at?: string;
        };
        Update: {
          id?: string;
          name?: string;
          slug?: string;
          emblem_url?: string | null;
          invite_code?: string;
          signups_enabled?: boolean;
          settings?: Json;
          created_at?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      profiles: {
        Row: {
          id: string;
          username: string | null;
          display_name: string;
          avatar_url: string | null;
          shirt_number: number | null;
          primary_position: string;
          secondary_position: string | null;
          dominant_foot: string;
          created_at: string;
          updated_at: string;
        };
        Insert: {
          id: string;
          username?: string | null;
          display_name: string;
          avatar_url?: string | null;
          shirt_number?: number | null;
          primary_position?: string;
          secondary_position?: string | null;
          dominant_foot?: string;
          created_at?: string;
          updated_at?: string;
        };
        Update: {
          id?: string;
          username?: string | null;
          display_name?: string;
          avatar_url?: string | null;
          shirt_number?: number | null;
          primary_position?: string;
          secondary_position?: string | null;
          dominant_foot?: string;
          created_at?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      group_members: {
        Row: {
          id: string;
          group_id: string;
          user_id: string | null;
          is_guest: boolean;
          guest_name: string | null;
          guest_position: string | null;
          role: string;
          merged_into_member_id: string | null;
          joined_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          user_id?: string | null;
          is_guest?: boolean;
          guest_name?: string | null;
          guest_position?: string | null;
          role?: string;
          merged_into_member_id?: string | null;
          joined_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          user_id?: string | null;
          is_guest?: boolean;
          guest_name?: string | null;
          guest_position?: string | null;
          role?: string;
          merged_into_member_id?: string | null;
          joined_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "group_members_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "group_members_user_id_fkey";
            columns: ["user_id"];
            isOneToOne: false;
            referencedRelation: "profiles";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "group_members_merged_into_member_id_fkey";
            columns: ["merged_into_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      venues: {
        Row: {
          id: string;
          group_id: string;
          name: string;
          maps_url: string | null;
          notes: string | null;
          created_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          name: string;
          maps_url?: string | null;
          notes?: string | null;
          created_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          name?: string;
          maps_url?: string | null;
          notes?: string | null;
          created_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "venues_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          }
        ];
      };
      seasons: {
        Row: {
          id: string;
          group_id: string;
          name: string;
          start_date: string;
          end_date: string | null;
          is_active: boolean;
          created_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          name: string;
          start_date?: string;
          end_date?: string | null;
          is_active?: boolean;
          created_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          name?: string;
          start_date?: string;
          end_date?: string | null;
          is_active?: boolean;
          created_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "seasons_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          }
        ];
      };
      matches: {
        Row: {
          id: string;
          group_id: string;
          season_id: string | null;
          venue_id: string | null;
          title: string;
          kickoff_at: string;
          signup_opens_at: string;
          players_per_side: number;
          gk_quota_enabled: boolean;
          gk_quota_count: number;
          status: string;
          team_a_name: string;
          team_a_color: string;
          team_b_name: string;
          team_b_color: string;
          score_a: number | null;
          score_b: number | null;
          voting_closes_at: string | null;
          voting_revealed_at: string | null;
          mvp_member_id: string | null;
          created_by: string | null;
          created_at: string;
          updated_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          season_id?: string | null;
          venue_id?: string | null;
          title: string;
          kickoff_at: string;
          signup_opens_at?: string;
          players_per_side?: number;
          gk_quota_enabled?: boolean;
          gk_quota_count?: number;
          status?: string;
          team_a_name?: string;
          team_a_color?: string;
          team_b_name?: string;
          team_b_color?: string;
          score_a?: number | null;
          score_b?: number | null;
          voting_closes_at?: string | null;
          voting_revealed_at?: string | null;
          mvp_member_id?: string | null;
          created_by?: string | null;
          created_at?: string;
          updated_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          season_id?: string | null;
          venue_id?: string | null;
          title?: string;
          kickoff_at?: string;
          signup_opens_at?: string;
          players_per_side?: number;
          gk_quota_enabled?: boolean;
          gk_quota_count?: number;
          status?: string;
          team_a_name?: string;
          team_a_color?: string;
          team_b_name?: string;
          team_b_color?: string;
          score_a?: number | null;
          score_b?: number | null;
          voting_closes_at?: string | null;
          voting_revealed_at?: string | null;
          mvp_member_id?: string | null;
          created_by?: string | null;
          created_at?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "matches_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "matches_season_id_fkey";
            columns: ["season_id"];
            isOneToOne: false;
            referencedRelation: "seasons";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "matches_venue_id_fkey";
            columns: ["venue_id"];
            isOneToOne: false;
            referencedRelation: "venues";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "matches_mvp_member_id_fkey";
            columns: ["mvp_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "matches_created_by_fkey";
            columns: ["created_by"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      match_registrations: {
        Row: {
          id: string;
          group_id: string;
          match_id: string;
          member_id: string;
          status: string;
          slot_type: string;
          queue_order: number;
          team: string | null;
          pitch_x: number | null;
          pitch_y: number | null;
          joined_at: string;
          cancelled_at: string | null;
          is_late_cancel: boolean;
          promoted_at: string | null;
        };
        Insert: {
          id?: string;
          group_id: string;
          match_id: string;
          member_id: string;
          status?: string;
          slot_type?: string;
          queue_order?: number;
          team?: string | null;
          pitch_x?: number | null;
          pitch_y?: number | null;
          joined_at?: string;
          cancelled_at?: string | null;
          is_late_cancel?: boolean;
          promoted_at?: string | null;
        };
        Update: {
          id?: string;
          group_id?: string;
          match_id?: string;
          member_id?: string;
          status?: string;
          slot_type?: string;
          queue_order?: number;
          team?: string | null;
          pitch_x?: number | null;
          pitch_y?: number | null;
          joined_at?: string;
          cancelled_at?: string | null;
          is_late_cancel?: boolean;
          promoted_at?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "match_registrations_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_registrations_match_id_fkey";
            columns: ["match_id"];
            isOneToOne: false;
            referencedRelation: "matches";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_registrations_member_id_fkey";
            columns: ["member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      match_activity_log: {
        Row: {
          id: string;
          match_id: string;
          group_id: string;
          actor_member_id: string | null;
          target_member_id: string | null;
          event_type: string;
          message_tr: string;
          metadata: Json;
          created_at: string;
        };
        Insert: {
          id?: string;
          match_id: string;
          group_id: string;
          actor_member_id?: string | null;
          target_member_id?: string | null;
          event_type: string;
          message_tr: string;
          metadata?: Json;
          created_at?: string;
        };
        Update: {
          id?: string;
          match_id?: string;
          group_id?: string;
          actor_member_id?: string | null;
          target_member_id?: string | null;
          event_type?: string;
          message_tr?: string;
          metadata?: Json;
          created_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "match_activity_log_match_id_fkey";
            columns: ["match_id"];
            isOneToOne: false;
            referencedRelation: "matches";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_activity_log_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_activity_log_actor_member_id_fkey";
            columns: ["actor_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_activity_log_target_member_id_fkey";
            columns: ["target_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      match_goals: {
        Row: {
          id: string;
          group_id: string;
          match_id: string;
          team: string;
          scorer_member_id: string;
          assist_member_id: string | null;
          created_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          match_id: string;
          team: string;
          scorer_member_id: string;
          assist_member_id?: string | null;
          created_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          match_id?: string;
          team?: string;
          scorer_member_id?: string;
          assist_member_id?: string | null;
          created_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "match_goals_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_goals_match_id_fkey";
            columns: ["match_id"];
            isOneToOne: false;
            referencedRelation: "matches";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_goals_scorer_member_id_fkey";
            columns: ["scorer_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_goals_assist_member_id_fkey";
            columns: ["assist_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      match_ratings: {
        Row: {
          id: string;
          group_id: string;
          match_id: string;
          voter_member_id: string;
          target_member_id: string;
          score: number;
          is_mvp_vote: boolean;
          created_at: string;
          updated_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          match_id: string;
          voter_member_id: string;
          target_member_id: string;
          score: number;
          is_mvp_vote?: boolean;
          created_at?: string;
          updated_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          match_id?: string;
          voter_member_id?: string;
          target_member_id?: string;
          score?: number;
          is_mvp_vote?: boolean;
          created_at?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "match_ratings_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_ratings_match_id_fkey";
            columns: ["match_id"];
            isOneToOne: false;
            referencedRelation: "matches";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_ratings_voter_member_id_fkey";
            columns: ["voter_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "match_ratings_target_member_id_fkey";
            columns: ["target_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      player_attribute_votes: {
        Row: {
          id: string;
          group_id: string;
          voter_member_id: string;
          target_member_id: string;
          pace: number;
          shooting: number;
          passing: number;
          defending: number;
          physical: number;
          updated_at: string;
        };
        Insert: {
          id?: string;
          group_id: string;
          voter_member_id: string;
          target_member_id: string;
          pace: number;
          shooting: number;
          passing: number;
          defending: number;
          physical: number;
          updated_at?: string;
        };
        Update: {
          id?: string;
          group_id?: string;
          voter_member_id?: string;
          target_member_id?: string;
          pace?: number;
          shooting?: number;
          passing?: number;
          defending?: number;
          physical?: number;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "player_attribute_votes_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "player_attribute_votes_voter_member_id_fkey";
            columns: ["voter_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "player_attribute_votes_target_member_id_fkey";
            columns: ["target_member_id"];
            isOneToOne: false;
            referencedRelation: "group_members";
            referencedColumns: ["id"];
          }
        ];
      };
      push_subscriptions: {
        Row: {
          id: string;
          user_id: string;
          group_id: string | null;
          endpoint: string;
          p256dh: string;
          auth: string;
          preferences: Json;
          created_at: string;
          updated_at: string;
        };
        Insert: {
          id?: string;
          user_id: string;
          group_id?: string | null;
          endpoint: string;
          p256dh: string;
          auth: string;
          preferences?: Json;
          created_at?: string;
          updated_at?: string;
        };
        Update: {
          id?: string;
          user_id?: string;
          group_id?: string | null;
          endpoint?: string;
          p256dh?: string;
          auth?: string;
          preferences?: Json;
          created_at?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "push_subscriptions_user_id_fkey";
            columns: ["user_id"];
            isOneToOne: false;
            referencedRelation: "profiles";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "push_subscriptions_group_id_fkey";
            columns: ["group_id"];
            isOneToOne: false;
            referencedRelation: "groups";
            referencedColumns: ["id"];
          }
        ];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      is_group_member: {
        Args: { p_group_id: string };
        Returns: boolean;
      };
      is_group_admin: {
        Args: { p_group_id: string };
        Returns: boolean;
      };
      is_group_owner: {
        Args: { p_group_id: string };
        Returns: boolean;
      };
      current_member_id: {
        Args: { p_group_id: string };
        Returns: string;
      };
      shares_group_with_user: {
        Args: { p_target_user_id: string };
        Returns: boolean;
      };
      member_display_name: {
        Args: { p_member_id: string };
        Returns: string;
      };
      can_vote_in_match: {
        Args: {
          p_match_id: string;
          p_voter_member_id: string;
          p_target_member_id: string;
        };
        Returns: boolean;
      };
      rpc_check_group_status: {
        Args: { p_invite_code?: string | null };
        Returns: Json;
      };
      rpc_resolve_login_email: {
        Args: { p_identifier: string };
        Returns: string | null;
      };
      rpc_get_match_og_preview: {
        Args: { p_match_id: string };
        Returns: Json;
      };
      rpc_bootstrap_or_join_group: {
        Args: {
          p_invite_code?: string | null;
          p_display_name?: string | null;
          p_username?: string | null;
        };
        Returns: Json;
      };
      rpc_regenerate_invite_code: {
        Args: { p_group_id: string };
        Returns: string;
      };
      rpc_set_member_role: {
        Args: { p_member_id: string; p_role: string };
        Returns: Json;
      };
      rpc_join_match: {
        Args: {
          p_match_id: string;
          p_slot_type?: string;
          p_target_member_id?: string | null;
        };
        Returns: Json;
      };
      rpc_cancel_registration: {
        Args: {
          p_match_id: string;
          p_target_member_id?: string | null;
        };
        Returns: Json;
      };
      rpc_decline_match: {
        Args: { p_match_id: string };
        Returns: Json;
      };
      rpc_merge_guest: {
        Args: {
          p_guest_member_id: string;
          p_target_member_id: string;
        };
        Returns: Json;
      };
      rpc_submit_match_ratings: {
        Args: {
          p_match_id: string;
          p_ratings: Json;
        };
        Returns: Json;
      };
      rpc_finalize_match_voting: {
        Args: { p_match_id: string };
        Returns: Json;
      };
      rpc_get_match_voting_summary: {
        Args: { p_match_id: string };
        Returns: Json;
      };
      rpc_get_group_player_cards: {
        Args: { p_group_id: string };
        Returns: {
          member_id: string;
          user_id: string | null;
          is_guest: boolean;
          role: string;
          display_name: string;
          username: string | null;
          avatar_url: string | null;
          shirt_number: number | null;
          primary_position: string;
          secondary_position: string | null;
          dominant_foot: string;
          pace: number;
          shooting: number;
          passing: number;
          defending: number;
          physical: number;
          overall: number;
          vote_count: number;
          is_trimmed: boolean;
        }[];
      };
      rpc_get_leaderboard: {
        Args: {
          p_group_id: string;
          p_season_id?: string | null;
        };
        Returns: Json;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
};

type PublicSchema = Database["public"];

export type Tables<T extends keyof PublicSchema["Tables"]> =
  PublicSchema["Tables"][T]["Row"];

export type TablesInsert<T extends keyof PublicSchema["Tables"]> =
  PublicSchema["Tables"][T]["Insert"];

export type TablesUpdate<T extends keyof PublicSchema["Tables"]> =
  PublicSchema["Tables"][T]["Update"];

export type MatchRegistrationWithProfile =
  Database["public"]["Tables"]["match_registrations"]["Row"] & {
    display_name: string;
    username: string | null;
    avatar_url: string | null;
    shirt_number: number | null;
    primary_position: PlayerPosition;
    is_guest: boolean;
    user_id: string | null;
  };

export type MatchGoalWithNames =
  Database["public"]["Tables"]["match_goals"]["Row"] & {
    scorer_name: string;
    assist_name: string | null;
  };
