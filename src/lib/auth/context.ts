import { cache } from "react";
import type { User } from "@supabase/supabase-js";
import { createClient } from "@/lib/supabase/server";
import type {
  Database,
  GroupSettings,
  Json,
  MemberRole,
} from "@/lib/supabase/database.types";

export type ProfileRow = Database["public"]["Tables"]["profiles"]["Row"];
export type GroupMemberRow =
  Database["public"]["Tables"]["group_members"]["Row"];
export type GroupRow = Database["public"]["Tables"]["groups"]["Row"];

export const DEFAULT_GROUP_SETTINGS: GroupSettings = {
  players_per_side: 7,
  default_day: 2,
  default_time: "21:00",
  default_venue_id: null,
  late_cancel_hours: 3,
  lock_cancel_inside_threshold: false,
  voting_reveal_hours: 24,
  team_a_name: "Beyaz",
  team_a_color: "#F2F6F3",
  team_b_name: "Siyah",
  team_b_color: "#1C2420",
  mvp_weights: {
    rating: 1,
    goal: 1,
    assist: 0.5,
    win: 0.5,
    mvp_vote_share: 2,
  },
  feature_toggles: {
    voting: true,
    assists: true,
    attribute_cards: true,
    reliability: true,
  },
};

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * Safely merges partial JSONB group settings with all required defaults.
 */
export function parseGroupSettings(raw: Json | null | undefined): GroupSettings {
  if (!isRecord(raw)) return DEFAULT_GROUP_SETTINGS;

  const rawWeights = isRecord(raw.mvp_weights) ? raw.mvp_weights : {};
  const rawToggles = isRecord(raw.feature_toggles) ? raw.feature_toggles : {};

  return {
    players_per_side:
      typeof raw.players_per_side === "number" &&
      raw.players_per_side >= 3 &&
      raw.players_per_side <= 15
        ? raw.players_per_side
        : DEFAULT_GROUP_SETTINGS.players_per_side,
    default_day:
      typeof raw.default_day === "number" &&
      raw.default_day >= 0 &&
      raw.default_day <= 6
        ? raw.default_day
        : DEFAULT_GROUP_SETTINGS.default_day,
    default_time:
      typeof raw.default_time === "string" && /^\d{2}:\d{2}$/.test(raw.default_time)
        ? raw.default_time
        : DEFAULT_GROUP_SETTINGS.default_time,
    default_venue_id:
      typeof raw.default_venue_id === "string" && raw.default_venue_id.length > 0
        ? raw.default_venue_id
        : null,
    late_cancel_hours:
      typeof raw.late_cancel_hours === "number" && raw.late_cancel_hours >= 0
        ? raw.late_cancel_hours
        : DEFAULT_GROUP_SETTINGS.late_cancel_hours,
    lock_cancel_inside_threshold:
      typeof raw.lock_cancel_inside_threshold === "boolean"
        ? raw.lock_cancel_inside_threshold
        : DEFAULT_GROUP_SETTINGS.lock_cancel_inside_threshold,
    voting_reveal_hours:
      typeof raw.voting_reveal_hours === "number" && raw.voting_reveal_hours >= 1
        ? raw.voting_reveal_hours
        : DEFAULT_GROUP_SETTINGS.voting_reveal_hours,
    team_a_name:
      typeof raw.team_a_name === "string" && raw.team_a_name.trim().length > 0
        ? raw.team_a_name.trim()
        : DEFAULT_GROUP_SETTINGS.team_a_name,
    team_a_color:
      typeof raw.team_a_color === "string" && raw.team_a_color.trim().length > 0
        ? raw.team_a_color.trim()
        : DEFAULT_GROUP_SETTINGS.team_a_color,
    team_b_name:
      typeof raw.team_b_name === "string" && raw.team_b_name.trim().length > 0
        ? raw.team_b_name.trim()
        : DEFAULT_GROUP_SETTINGS.team_b_name,
    team_b_color:
      typeof raw.team_b_color === "string" && raw.team_b_color.trim().length > 0
        ? raw.team_b_color.trim()
        : DEFAULT_GROUP_SETTINGS.team_b_color,
    mvp_weights: {
      rating:
        typeof rawWeights.rating === "number"
          ? rawWeights.rating
          : DEFAULT_GROUP_SETTINGS.mvp_weights.rating,
      goal:
        typeof rawWeights.goal === "number"
          ? rawWeights.goal
          : DEFAULT_GROUP_SETTINGS.mvp_weights.goal,
      assist:
        typeof rawWeights.assist === "number"
          ? rawWeights.assist
          : DEFAULT_GROUP_SETTINGS.mvp_weights.assist,
      win:
        typeof rawWeights.win === "number"
          ? rawWeights.win
          : DEFAULT_GROUP_SETTINGS.mvp_weights.win,
      mvp_vote_share:
        typeof rawWeights.mvp_vote_share === "number"
          ? rawWeights.mvp_vote_share
          : DEFAULT_GROUP_SETTINGS.mvp_weights.mvp_vote_share,
    },
    feature_toggles: {
      voting:
        typeof rawToggles.voting === "boolean"
          ? rawToggles.voting
          : DEFAULT_GROUP_SETTINGS.feature_toggles.voting,
      assists:
        typeof rawToggles.assists === "boolean"
          ? rawToggles.assists
          : DEFAULT_GROUP_SETTINGS.feature_toggles.assists,
      attribute_cards:
        typeof rawToggles.attribute_cards === "boolean"
          ? rawToggles.attribute_cards
          : DEFAULT_GROUP_SETTINGS.feature_toggles.attribute_cards,
      reliability:
        typeof rawToggles.reliability === "boolean"
          ? rawToggles.reliability
          : DEFAULT_GROUP_SETTINGS.feature_toggles.reliability,
    },
  };
}

export interface CurrentContext {
  user: User | null;
  profile: ProfileRow | null;
  member: GroupMemberRow | null;
  group: GroupRow | null;
  settings: GroupSettings;
  role: MemberRole | null;
  isAdmin: boolean;
  isOwner: boolean;
}

const EMPTY_CONTEXT: CurrentContext = {
  user: null,
  profile: null,
  member: null,
  group: null,
  settings: DEFAULT_GROUP_SETTINGS,
  role: null,
  isAdmin: false,
  isOwner: false,
};

/**
 * Request-memoized server helper returning the authenticated user, profile,
 * active group membership, group row, and parsed settings without throwing
 * for unauthenticated, unjoined, or unconfigured environments.
 */
export const getCurrentContext = cache(async (): Promise<CurrentContext> => {
  if (
    !process.env.NEXT_PUBLIC_SUPABASE_URL ||
    !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  ) {
    return EMPTY_CONTEXT;
  }

  try {
    const supabase = await createClient();
    const {
      data: { user },
      error: userError,
    } = await supabase.auth.getUser();

    if (userError || !user) {
      return EMPTY_CONTEXT;
    }

    const [{ data: profile }, { data: membership }] = await Promise.all([
      supabase.from("profiles").select("*").eq("id", user.id).maybeSingle(),
      supabase
        .from("group_members")
        .select("*")
        .eq("user_id", user.id)
        .is("merged_into_member_id", null)
        .order("joined_at", { ascending: true })
        .limit(1)
        .maybeSingle(),
    ]);

    if (!membership) {
      return {
        user,
        profile: profile ?? null,
        member: null,
        group: null,
        settings: DEFAULT_GROUP_SETTINGS,
        role: null,
        isAdmin: false,
        isOwner: false,
      };
    }

    const { data: group } = await supabase
      .from("groups")
      .select("*")
      .eq("id", membership.group_id)
      .maybeSingle();

    const role = (membership.role as MemberRole) ?? "member";
    const settings = parseGroupSettings(group?.settings);

    return {
      user,
      profile: profile ?? null,
      member: membership,
      group: group ?? null,
      settings,
      role,
      isAdmin: role === "owner" || role === "admin",
      isOwner: role === "owner",
    };
  } catch {
    return EMPTY_CONTEXT;
  }
});
