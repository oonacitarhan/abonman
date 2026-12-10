import type {
  Database,
  MatchGoalWithNames,
  MatchRegistrationWithProfile,
} from "@/lib/supabase/database.types";
import {
  formatMatchDate,
  formatMatchTime,
  getPositionLabel,
} from "@/lib/utils";

type MatchRow = Database["public"]["Tables"]["matches"]["Row"];

function formatMatchHeader(match: MatchRow, venueName?: string | null): string[] {
  const dateText = formatMatchDate(match.kickoff_at, { longWeekday: true });
  const timeText = formatMatchTime(match.kickoff_at);
  const formatLabel = `${match.players_per_side}v${match.players_per_side}`;
  const lines: string[] = [
    `*${match.title}* (${formatLabel})`,
    `Tarih: ${dateText} · ${timeText}`,
  ];
  if (venueName && venueName.trim()) {
    lines.push(`Saha: ${venueName.trim()}`);
  }
  return lines;
}

function formatPlayerLine(
  reg: MatchRegistrationWithProfile,
  index: number
): string {
  const posTag = `[${getPositionLabel(reg.primary_position, true)}]`;
  const gkTag = reg.slot_type === "gk" && reg.primary_position !== "KL" ? " · Kaleci" : "";
  const guestTag = reg.is_guest ? " (Misafir)" : "";
  return `${index + 1}. ${reg.display_name} ${posTag}${gkTag}${guestTag}`;
}

function sortByQueue(
  list: MatchRegistrationWithProfile[]
): MatchRegistrationWithProfile[] {
  return [...list].sort((a, b) => a.queue_order - b.queue_order);
}

/**
 * Formats a concise Turkish WhatsApp match announcement message.
 */
export function formatWhatsAppMatchAnnouncement(params: {
  match: MatchRow;
  venueName?: string | null;
  mapsUrl?: string | null;
  mainCount: number;
  waitlistCount: number;
  url: string;
}): string {
  const { match, venueName, mapsUrl, mainCount, waitlistCount, url } = params;
  const capacity = match.players_per_side * 2;
  const lines = formatMatchHeader(match, venueName);

  if (mapsUrl && mapsUrl.trim()) {
    lines.push(`Konum: ${mapsUrl.trim()}`);
  }

  const fillParts = [`Asil Kadro: ${mainCount}/${capacity}`];
  if (waitlistCount > 0) {
    fillParts.push(`Yedek: ${waitlistCount}`);
  }
  lines.push(fillParts.join(" · "));

  if (match.status === "scheduled" && match.signup_opens_at) {
    const opensDate = formatMatchDate(match.signup_opens_at);
    const opensTime = formatMatchTime(match.signup_opens_at);
    lines.push(`Kayıt Açılışı: ${opensDate} · ${opensTime}`);
  }

  lines.push("");
  lines.push(`Katılmak için: ${url}`);

  return lines.join("\n");
}

/**
 * Formats the live numbered main squad + waitlist roster for WhatsApp.
 */
export function formatWhatsAppRoster(params: {
  match: MatchRow;
  registrations: MatchRegistrationWithProfile[];
  venueName?: string | null;
  url: string;
}): string;
export function formatWhatsAppRoster(
  match: MatchRow,
  registrations: MatchRegistrationWithProfile[],
  venueName?: string | null,
  url?: string
): string;
export function formatWhatsAppRoster(
  paramsOrMatch:
    | {
        match: MatchRow;
        registrations: MatchRegistrationWithProfile[];
        venueName?: string | null;
        url: string;
      }
    | MatchRow,
  registrationsArg?: MatchRegistrationWithProfile[],
  venueNameArg?: string | null,
  urlArg?: string
): string {
  const isObjectParam =
    typeof paramsOrMatch === "object" &&
    paramsOrMatch !== null &&
    "match" in paramsOrMatch;

  const match = isObjectParam ? paramsOrMatch.match : paramsOrMatch;
  const registrations = isObjectParam
    ? paramsOrMatch.registrations
    : registrationsArg ?? [];
  const venueName = isObjectParam ? paramsOrMatch.venueName : venueNameArg;
  const url = isObjectParam ? paramsOrMatch.url : urlArg;

  const capacity = match.players_per_side * 2;
  const mainList = sortByQueue(
    registrations.filter((r) => r.status === "main")
  );
  const waitlist = sortByQueue(
    registrations.filter((r) => r.status === "waitlist")
  );
  const declined = registrations.filter((r) => r.status === "declined");

  const lines = formatMatchHeader(match, venueName);
  lines.push("");
  lines.push(`*Asil Kadro (${mainList.length}/${capacity})*`);

  if (mainList.length === 0) {
    lines.push("Henüz kayıt olan yok.");
  } else {
    mainList.forEach((reg, idx) => {
      lines.push(formatPlayerLine(reg, idx));
    });
  }

  if (waitlist.length > 0) {
    lines.push("");
    lines.push(`*Yedek Sırası (${waitlist.length})*`);
    waitlist.forEach((reg, idx) => {
      lines.push(`#${idx + 1} ${reg.display_name} [${getPositionLabel(reg.primary_position, true)}]${reg.is_guest ? " (Misafir)" : ""}`);
    });
  }

  if (declined.length > 0) {
    lines.push("");
    lines.push(
      `Gelemeyenler (${declined.length}): ${declined.map((d) => d.display_name).join(", ")}`
    );
  }

  if (url) {
    lines.push("");
    lines.push(`Canlı kadro: ${url}`);
  }

  return lines.join("\n");
}

/**
 * Formats balanced Team A vs Team B lineups for WhatsApp.
 * Supports both object parameter and positional arguments for cross-module convenience.
 */
export function formatWhatsAppTeams(params: {
  match: MatchRow;
  registrations: MatchRegistrationWithProfile[];
  venueName?: string | null;
  url?: string;
}): string;
export function formatWhatsAppTeams(
  match: MatchRow,
  registrations: MatchRegistrationWithProfile[],
  venueName?: string | null,
  url?: string
): string;
export function formatWhatsAppTeams(
  paramsOrMatch:
    | {
        match: MatchRow;
        registrations: MatchRegistrationWithProfile[];
        venueName?: string | null;
        url?: string;
      }
    | MatchRow,
  registrationsArg?: MatchRegistrationWithProfile[],
  venueNameArg?: string | null,
  urlArg?: string
): string {
  const isObjectParam =
    typeof paramsOrMatch === "object" &&
    paramsOrMatch !== null &&
    "match" in paramsOrMatch;

  const match = isObjectParam ? paramsOrMatch.match : paramsOrMatch;
  const registrations = isObjectParam
    ? paramsOrMatch.registrations
    : registrationsArg ?? [];
  const venueName = isObjectParam ? paramsOrMatch.venueName : venueNameArg;
  const url = isObjectParam ? paramsOrMatch.url : urlArg;

  const posOrder: Record<string, number> = { KL: 0, DEF: 1, ORT: 2, FOR: 3 };
  const sortTeam = (list: MatchRegistrationWithProfile[]) =>
    [...list].sort((a, b) => {
      const pa = posOrder[a.primary_position] ?? 2;
      const pb = posOrder[b.primary_position] ?? 2;
      if (pa !== pb) return pa - pb;
      return a.display_name.localeCompare(b.display_name, "tr-TR");
    });

  const mainPlayers = registrations.filter((r) => r.status === "main");
  const teamA = sortTeam(mainPlayers.filter((r) => r.team === "A"));
  const teamB = sortTeam(mainPlayers.filter((r) => r.team === "B"));
  const unassigned = sortByQueue(mainPlayers.filter((r) => !r.team));

  const lines = formatMatchHeader(match, venueName);
  lines.push("");

  lines.push(`*${match.team_a_name} (${teamA.length})*`);
  if (teamA.length === 0) {
    lines.push("Oyuncu atanmadı.");
  } else {
    teamA.forEach((reg, idx) => lines.push(formatPlayerLine(reg, idx)));
  }

  lines.push("");
  lines.push(`*${match.team_b_name} (${teamB.length})*`);
  if (teamB.length === 0) {
    lines.push("Oyuncu atanmadı.");
  } else {
    teamB.forEach((reg, idx) => lines.push(formatPlayerLine(reg, idx)));
  }

  if (unassigned.length > 0) {
    lines.push("");
    lines.push(
      `Takımsız (${unassigned.length}): ${unassigned.map((u) => u.display_name).join(", ")}`
    );
  }

  if (url) {
    lines.push("");
    lines.push(`Saha dizilişi: ${url}`);
  }

  return lines.join("\n");
}

/**
 * Formats the post-match final score, goal scorers/assists, and MVP summary for WhatsApp.
 */
export function formatWhatsAppResult(params: {
  match: MatchRow;
  goals: MatchGoalWithNames[];
  mvpName?: string | null;
  venueName?: string | null;
  url?: string;
}): string {
  const { match, goals, mvpName, venueName, url } = params;
  const lines = formatMatchHeader(match, venueName);

  const scoreA = match.score_a ?? 0;
  const scoreB = match.score_b ?? 0;
  const hasScore = match.score_a !== null && match.score_b !== null;

  lines.push("");
  if (hasScore) {
    lines.push(`*MAÇ SONUCU: ${match.team_a_name} ${scoreA} — ${scoreB} ${match.team_b_name}*`);
  } else {
    lines.push(`*${match.team_a_name} vs ${match.team_b_name}* (Skor bekleniyor)`);
  }

  const goalsA = goals.filter((g) => g.team === "A");
  const goalsB = goals.filter((g) => g.team === "B");

  const formatTeamGoals = (teamName: string, teamGoals: MatchGoalWithNames[]) => {
    if (teamGoals.length === 0) return;
    lines.push("");
    lines.push(`*${teamName} Golleri*`);
    const grouped = new Map<
      string,
      { name: string; count: number; assists: string[] }
    >();
    for (const g of teamGoals) {
      const existing = grouped.get(g.scorer_member_id);
      if (existing) {
        existing.count += 1;
        if (g.assist_name) existing.assists.push(g.assist_name);
      } else {
        grouped.set(g.scorer_member_id, {
          name: g.scorer_name,
          count: 1,
          assists: g.assist_name ? [g.assist_name] : [],
        });
      }
    }
    for (const entry of grouped.values()) {
      const countPart = entry.count > 1 ? ` (${entry.count})` : "";
      const assistPart =
        entry.assists.length > 0
          ? ` — Asist: ${entry.assists.join(", ")}`
          : "";
      lines.push(`• ${entry.name}${countPart}${assistPart}`);
    }
  };

  formatTeamGoals(match.team_a_name, goalsA);
  formatTeamGoals(match.team_b_name, goalsB);

  if (mvpName && mvpName.trim()) {
    lines.push("");
    lines.push(`*Maçın Oyuncusu (MVP):* ${mvpName.trim()}`);
  }

  if (url) {
    lines.push("");
    lines.push(`Detaylar & oylama: ${url}`);
  }

  return lines.join("\n");
}
