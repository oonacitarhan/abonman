import type {
  Database,
  DominantFoot,
  GroupSettings,
  MatchRegistrationWithProfile,
  MatchStatus,
  MemberRole,
  PlayerCardRow,
  PlayerPosition,
} from "@/lib/supabase/database.types";
import type { BadgeVariant } from "@/components/ui";

export type MatchRow = Database["public"]["Tables"]["matches"]["Row"];
export type VenueRow = Database["public"]["Tables"]["venues"]["Row"];
export type SeasonRow = Database["public"]["Tables"]["seasons"]["Row"];
export type ActivityLogRow =
  Database["public"]["Tables"]["match_activity_log"]["Row"];

export interface GroupMemberOption {
  memberId: string;
  userId: string | null;
  displayName: string;
  username: string | null;
  avatarUrl: string | null;
  shirtNumber: number | null;
  primaryPosition: PlayerPosition;
  isGuest: boolean;
  role: MemberRole;
}

export interface HubMatchSummary {
  match: MatchRow;
  venue: VenueRow | null;
  seasonName: string | null;
  mainCount: number;
  gkMainCount: number;
  outfieldMainCount: number;
  waitlistCount: number;
  declinedCount: number;
  mvpDisplayName: string | null;
  myRegistration: {
    id: string;
    status: string;
    slotType: "outfield" | "gk";
    waitlistPosition: number | null;
    team: string | null;
  } | null;
  previewPlayers: {
    memberId: string;
    displayName: string;
    avatarUrl: string | null;
    slotType: "outfield" | "gk";
    primaryPosition: PlayerPosition;
  }[];
}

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

export function parseGroupSettings(raw: unknown): GroupSettings {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return DEFAULT_GROUP_SETTINGS;
  }
  const obj = raw as Record<string, unknown>;
  const rawWeights =
    obj.mvp_weights && typeof obj.mvp_weights === "object"
      ? (obj.mvp_weights as Record<string, unknown>)
      : {};
  const rawToggles =
    obj.feature_toggles && typeof obj.feature_toggles === "object"
      ? (obj.feature_toggles as Record<string, unknown>)
      : {};

  return {
    players_per_side:
      typeof obj.players_per_side === "number" &&
      obj.players_per_side >= 3 &&
      obj.players_per_side <= 15
        ? Math.round(obj.players_per_side)
        : DEFAULT_GROUP_SETTINGS.players_per_side,
    default_day:
      typeof obj.default_day === "number" &&
      obj.default_day >= 0 &&
      obj.default_day <= 6
        ? Math.round(obj.default_day)
        : DEFAULT_GROUP_SETTINGS.default_day,
    default_time:
      typeof obj.default_time === "string" && /^\d{2}:\d{2}$/.test(obj.default_time)
        ? obj.default_time
        : DEFAULT_GROUP_SETTINGS.default_time,
    default_venue_id:
      typeof obj.default_venue_id === "string" && obj.default_venue_id.length > 0
        ? obj.default_venue_id
        : null,
    late_cancel_hours:
      typeof obj.late_cancel_hours === "number" && obj.late_cancel_hours >= 0
        ? obj.late_cancel_hours
        : DEFAULT_GROUP_SETTINGS.late_cancel_hours,
    lock_cancel_inside_threshold:
      typeof obj.lock_cancel_inside_threshold === "boolean"
        ? obj.lock_cancel_inside_threshold
        : DEFAULT_GROUP_SETTINGS.lock_cancel_inside_threshold,
    voting_reveal_hours:
      typeof obj.voting_reveal_hours === "number" && obj.voting_reveal_hours >= 1
        ? obj.voting_reveal_hours
        : DEFAULT_GROUP_SETTINGS.voting_reveal_hours,
    team_a_name:
      typeof obj.team_a_name === "string" && obj.team_a_name.trim().length > 0
        ? obj.team_a_name.trim()
        : DEFAULT_GROUP_SETTINGS.team_a_name,
    team_a_color:
      typeof obj.team_a_color === "string" && obj.team_a_color.trim().length > 0
        ? obj.team_a_color.trim()
        : DEFAULT_GROUP_SETTINGS.team_a_color,
    team_b_name:
      typeof obj.team_b_name === "string" && obj.team_b_name.trim().length > 0
        ? obj.team_b_name.trim()
        : DEFAULT_GROUP_SETTINGS.team_b_name,
    team_b_color:
      typeof obj.team_b_color === "string" && obj.team_b_color.trim().length > 0
        ? obj.team_b_color.trim()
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

export function normalizePosition(
  value: string | null | undefined
): PlayerPosition {
  const upper = value?.toUpperCase();
  if (upper === "KL" || upper === "DEF" || upper === "ORT" || upper === "FOR") {
    return upper;
  }
  return "ORT";
}

export function normalizeRole(value: string | null | undefined): MemberRole {
  if (value === "owner" || value === "admin") return value;
  return "member";
}

export function normalizeDominantFoot(
  value: string | null | undefined
): DominantFoot {
  if (value === "Sol" || value === "İkisi") return value;
  return "Sağ";
}

export function normalizePlayerCards(rows: unknown): PlayerCardRow[] {
  if (!Array.isArray(rows)) return [];
  return rows.map((item) => {
    const r = item as Record<string, unknown>;
    return {
      member_id: String(r.member_id ?? ""),
      user_id: typeof r.user_id === "string" ? r.user_id : null,
      is_guest: Boolean(r.is_guest),
      role: normalizeRole(typeof r.role === "string" ? r.role : null),
      display_name: String(r.display_name ?? "Oyuncu"),
      username: typeof r.username === "string" ? r.username : null,
      avatar_url: typeof r.avatar_url === "string" ? r.avatar_url : null,
      shirt_number: typeof r.shirt_number === "number" ? r.shirt_number : null,
      primary_position: normalizePosition(
        typeof r.primary_position === "string" ? r.primary_position : null
      ),
      secondary_position:
        typeof r.secondary_position === "string"
          ? normalizePosition(r.secondary_position)
          : null,
      dominant_foot: normalizeDominantFoot(
        typeof r.dominant_foot === "string" ? r.dominant_foot : null
      ),
      pace: Number(r.pace ?? 65),
      shooting: Number(r.shooting ?? 65),
      passing: Number(r.passing ?? 65),
      defending: Number(r.defending ?? 65),
      physical: Number(r.physical ?? 65),
      overall: Number(r.overall ?? 65),
      vote_count: Number(r.vote_count ?? 0),
      is_trimmed: Boolean(r.is_trimmed),
    };
  });
}

export const MATCH_STATUS_META: Record<
  MatchStatus,
  { label: string; variant: BadgeVariant; dot?: boolean }
> = {
  scheduled: { label: "Planlandı", variant: "info", dot: true },
  open: { label: "Kayıt Açık", variant: "accent", dot: true },
  locked: { label: "Kadro Kilitli", variant: "waitlist" },
  teams_ready: { label: "Takımlar Hazır", variant: "success", dot: true },
  completed: { label: "Tamamlandı", variant: "neutral" },
  cancelled: { label: "İptal Edildi", variant: "danger" },
};

export function getMatchStatusMeta(status: string): {
  label: string;
  variant: BadgeVariant;
  dot?: boolean;
} {
  if (status in MATCH_STATUS_META) {
    return MATCH_STATUS_META[status as MatchStatus];
  }
  return { label: status, variant: "neutral" };
}

export const BIB_COLOR_PRESETS = [
  { name: "Beyaz", color: "#F2F6F3" },
  { name: "Siyah", color: "#1C2420" },
  { name: "Yeşil", color: "#22C55E" },
  { name: "Turuncu", color: "#F97316" },
  { name: "Kırmızı", color: "#EF4444" },
  { name: "Mavi", color: "#3B82F6" },
  { name: "Sarı", color: "#EAB308" },
  { name: "Bordo", color: "#991B1B" },
] as const;

export const FORMAT_PRESETS = [5, 6, 7, 8, 9, 10, 11] as const;

export const ISTANBUL_TZ = "Europe/Istanbul";

/**
 * Formats an ISO date string into YYYY-MM-DD and HH:mm in Europe/Istanbul (UTC+3).
 */
export function toIstanbulDateTimeInputs(iso: string | Date): {
  date: string;
  time: string;
} {
  const d = iso instanceof Date ? iso : new Date(iso);
  if (Number.isNaN(d.getTime())) {
    return { date: "", time: "21:00" };
  }

  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: ISTANBUL_TZ,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).formatToParts(d);

  const map = Object.fromEntries(parts.map((p) => [p.type, p.value]));
  const hour = map.hour === "24" ? "00" : map.hour ?? "21";
  return {
    date: `${map.year}-${map.month}-${map.day}`,
    time: `${hour}:${map.minute ?? "00"}`,
  };
}

/**
 * Parses YYYY-MM-DD and HH:mm entered in Turkey time (permanent UTC+3) into an ISO string.
 */
export function istanbulInputsToIso(dateStr: string, timeStr: string): string {
  const safeTime = /^\d{2}:\d{2}$/.test(timeStr) ? timeStr : "21:00";
  const candidate = new Date(`${dateStr}T${safeTime}:00+03:00`);
  if (Number.isNaN(candidate.getTime())) {
    return new Date().toISOString();
  }
  return candidate.toISOString();
}

const TURKISH_WEEKDAY_TITLES = [
  "Pazar Halı Saha",
  "Pazartesi Halı Saha",
  "Salı Halı Saha",
  "Çarşamba Halı Saha",
  "Perşembe Halı Saha",
  "Cuma Halı Saha",
  "Cumartesi Halı Saha",
] as const;

export function getSuggestedTitleForDate(dateStr: string): string {
  const d = new Date(`${dateStr}T12:00:00+03:00`);
  if (Number.isNaN(d.getTime())) return "Haftalık Halı Saha";
  const day = d.getUTCDay();
  return TURKISH_WEEKDAY_TITLES[day] ?? "Haftalık Halı Saha";
}

export function incrementMatchTitle(previousTitle: string, nextDateStr: string): string {
  const trimmed = previousTitle.trim();
  const numberMatch = trimmed.match(/^(.*?#)(\d+)$/);
  if (numberMatch) {
    const prefix = numberMatch[1]!;
    const num = Number.parseInt(numberMatch[2]!, 10);
    if (!Number.isNaN(num)) {
      return `${prefix}${num + 1}`;
    }
  }
  const haftaMatch = trimmed.match(/^(.*?)(\d+)(\.\s*Hafta)$/i);
  if (haftaMatch) {
    const num = Number.parseInt(haftaMatch[2]!, 10);
    if (!Number.isNaN(num)) {
      return `${haftaMatch[1]}${num + 1}${haftaMatch[3]}`;
    }
  }
  return trimmed.length > 0 ? trimmed : getSuggestedTitleForDate(nextDateStr);
}

/**
 * Computes next occurrence of default_day (0=Sun..6=Sat) at default_time in Istanbul time.
 */
export function getNextDefaultKickoff(
  defaultDay: number,
  defaultTime: string,
  now: Date = new Date()
): { date: string; time: string } {
  const { date: todayDate } = toIstanbulDateTimeInputs(now);
  const baseNoon = new Date(`${todayDate}T12:00:00+03:00`);
  const todayDow = baseNoon.getUTCDay();
  let daysAhead = (defaultDay - todayDow + 7) % 7;
  if (daysAhead === 0) {
    const candidateToday = new Date(
      `${todayDate}T${defaultTime || "21:00"}:00+03:00`
    );
    if (candidateToday.getTime() <= now.getTime() + 60 * 60 * 1000) {
      daysAhead = 7;
    }
  }
  const target = new Date(baseNoon.getTime() + daysAhead * 86400 * 1000);
  const { date } = toIstanbulDateTimeInputs(target);
  return { date, time: defaultTime || "21:00" };
}

export interface MatchFormDefaults {
  title: string;
  kickoffDate: string;
  kickoffTime: string;
  venueId: string;
  seasonId: string;
  playersPerSide: number;
  gkQuotaEnabled: boolean;
  gkQuotaCount: number;
  scheduleSignup: boolean;
  signupDate: string;
  signupTime: string;
  teamAName: string;
  teamAColor: string;
  teamBName: string;
  teamBColor: string;
}

export function buildMatchFormDefaults(params: {
  mode: "create" | "repeat" | "edit";
  settings: GroupSettings;
  venues: VenueRow[];
  seasons: SeasonRow[];
  sourceMatch?: MatchRow | null;
}): MatchFormDefaults {
  const { mode, settings, venues, seasons, sourceMatch } = params;
  const activeSeason = seasons.find((s) => s.is_active) ?? seasons[0] ?? null;

  if (mode === "edit" && sourceMatch) {
    const kickoff = toIstanbulDateTimeInputs(sourceMatch.kickoff_at);
    const signup = toIstanbulDateTimeInputs(sourceMatch.signup_opens_at);
    const isFutureSignup =
      new Date(sourceMatch.signup_opens_at).getTime() > Date.now() + 60_000;

    return {
      title: sourceMatch.title,
      kickoffDate: kickoff.date,
      kickoffTime: kickoff.time,
      venueId: sourceMatch.venue_id ?? "",
      seasonId: sourceMatch.season_id ?? activeSeason?.id ?? "",
      playersPerSide: sourceMatch.players_per_side,
      gkQuotaEnabled: sourceMatch.gk_quota_enabled,
      gkQuotaCount: sourceMatch.gk_quota_count,
      scheduleSignup: isFutureSignup,
      signupDate: signup.date,
      signupTime: signup.time,
      teamAName: sourceMatch.team_a_name,
      teamAColor: sourceMatch.team_a_color,
      teamBName: sourceMatch.team_b_name,
      teamBColor: sourceMatch.team_b_color,
    };
  }

  if (mode === "repeat" && sourceMatch) {
    const nextKickoffDateObj = new Date(
      new Date(sourceMatch.kickoff_at).getTime() + 7 * 86400 * 1000
    );
    const kickoff = toIstanbulDateTimeInputs(nextKickoffDateObj);
    const defaultSignup = toIstanbulDateTimeInputs(new Date());

    return {
      title: incrementMatchTitle(sourceMatch.title, kickoff.date),
      kickoffDate: kickoff.date,
      kickoffTime: kickoff.time,
      venueId:
        sourceMatch.venue_id ??
        settings.default_venue_id ??
        venues[0]?.id ??
        "",
      seasonId: activeSeason?.id ?? sourceMatch.season_id ?? "",
      playersPerSide: sourceMatch.players_per_side,
      gkQuotaEnabled: sourceMatch.gk_quota_enabled,
      gkQuotaCount: sourceMatch.gk_quota_count,
      scheduleSignup: false,
      signupDate: defaultSignup.date,
      signupTime: "21:00",
      teamAName: sourceMatch.team_a_name,
      teamAColor: sourceMatch.team_a_color,
      teamBName: sourceMatch.team_b_name,
      teamBColor: sourceMatch.team_b_color,
    };
  }

  const nextKickoff = getNextDefaultKickoff(
    settings.default_day,
    settings.default_time
  );
  const nowInputs = toIstanbulDateTimeInputs(new Date());

  return {
    title: getSuggestedTitleForDate(nextKickoff.date),
    kickoffDate: nextKickoff.date,
    kickoffTime: nextKickoff.time,
    venueId: settings.default_venue_id ?? venues[0]?.id ?? "",
    seasonId: activeSeason?.id ?? "",
    playersPerSide: settings.players_per_side,
    gkQuotaEnabled: false,
    gkQuotaCount: 2,
    scheduleSignup: false,
    signupDate: nowInputs.date,
    signupTime: "21:00",
    teamAName: settings.team_a_name,
    teamAColor: settings.team_a_color,
    teamBName: settings.team_b_name,
    teamBColor: settings.team_b_color,
  };
}

export function isInsideLateCancelWindow(
  kickoffAt: string,
  lateCancelHours: number,
  nowMs: number = Date.now()
): boolean {
  const kickoffMs = new Date(kickoffAt).getTime();
  if (Number.isNaN(kickoffMs)) return false;
  const remainingMs = kickoffMs - nowMs;
  return remainingMs > 0 && remainingMs < lateCancelHours * 3600 * 1000;
}

export function getWaitlistPosition(
  registrations: MatchRegistrationWithProfile[],
  memberId: string
): number | null {
  const waitlist = registrations
    .filter((r) => r.status === "waitlist")
    .sort((a, b) => a.queue_order - b.queue_order);
  const idx = waitlist.findIndex((r) => r.member_id === memberId);
  return idx === -1 ? null : idx + 1;
}

export function computeCapacityStats(
  match: MatchRow,
  registrations: MatchRegistrationWithProfile[]
) {
  const capacity = match.players_per_side * 2;
  const main = registrations
    .filter((r) => r.status === "main")
    .sort((a, b) => a.queue_order - b.queue_order);
  const waitlist = registrations
    .filter((r) => r.status === "waitlist")
    .sort((a, b) => a.queue_order - b.queue_order);
  const declined = registrations.filter((r) => r.status === "declined");
  const cancelled = registrations.filter((r) => r.status === "cancelled");
  const noShows = registrations.filter((r) => r.status === "no_show");

  const gkCap = match.gk_quota_enabled
    ? Math.min(match.gk_quota_count, capacity)
    : 0;
  const outfieldCap = capacity - gkCap;
  const gkMainCount = main.filter((r) => r.slot_type === "gk").length;
  const outfieldMainCount = main.filter((r) => r.slot_type !== "gk").length;

  return {
    capacity,
    main,
    waitlist,
    declined,
    cancelled,
    noShows,
    gkCap,
    outfieldCap,
    gkMainCount,
    outfieldMainCount,
    isFull: main.length >= capacity,
    isGkFull: match.gk_quota_enabled ? gkMainCount >= gkCap : main.length >= capacity,
    isOutfieldFull: match.gk_quota_enabled
      ? outfieldMainCount >= outfieldCap
      : main.length >= capacity,
  };
}

export const ACTIVE_MATCH_STATUSES: readonly string[] = [
  "scheduled",
  "open",
  "locked",
  "teams_ready",
];

export function isMatchActiveStatus(status: string): boolean {
  return ACTIVE_MATCH_STATUSES.includes(status);
}
