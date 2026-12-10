import { clsx, type ClassValue } from "clsx";
import { twMerge } from "tailwind-merge";

/**
 * Merge Tailwind classes cleanly with deterministic conflict resolution.
 */
export function cn(...inputs: ClassValue[]): string {
  return twMerge(clsx(inputs));
}

/* ============================================================================
 * Football Positions & Player Metadata (Turkish)
 * ============================================================================ */

export type PlayerPosition = "KL" | "DEF" | "ORT" | "FOR";
export type DominantFoot = "Sağ" | "Sol" | "İkisi";
export type MemberRole = "owner" | "admin" | "member";

export const POSITION_LIST: readonly PlayerPosition[] = [
  "KL",
  "DEF",
  "ORT",
  "FOR",
] as const;

export const POSITION_LABELS: Record<PlayerPosition, string> = {
  KL: "Kaleci",
  DEF: "Defans",
  ORT: "Orta Saha",
  FOR: "Forvet",
};

export const POSITION_SHORT_LABELS: Record<PlayerPosition, string> = {
  KL: "KL",
  DEF: "DEF",
  ORT: "ORT",
  FOR: "FOR",
};

export const DOMINANT_FEET: readonly DominantFoot[] = [
  "Sağ",
  "Sol",
  "İkisi",
] as const;

export const ROLE_LABELS: Record<MemberRole, string> = {
  owner: "Kurucu",
  admin: "Yönetici",
  member: "Oyuncu",
};

export function getPositionLabel(
  position: string | null | undefined,
  short = false
): string {
  if (!position) return short ? "ORT" : "Orta Saha";
  const key = position.toUpperCase() as PlayerPosition;
  if (key in POSITION_LABELS) {
    return short ? POSITION_SHORT_LABELS[key] : POSITION_LABELS[key];
  }
  return position;
}

/* ============================================================================
 * FIFA-Style Attribute Weights & GEN Overall Calculator
 * ============================================================================ */

export interface PlayerAttributes {
  pace: number;      // HIZ
  shooting: number;  // ŞUT
  passing: number;   // PAS
  defending: number; // DEF
  physical: number;  // FİZ
}

export const ATTRIBUTE_LABELS = {
  pace: { short: "HIZ", full: "Hız" },
  shooting: { short: "ŞUT", full: "Şut" },
  passing: { short: "PAS", full: "Pas" },
  defending: { short: "DEF", full: "Defans" },
  physical: { short: "FİZ", full: "Fizik" },
} as const;

const POSITION_WEIGHTS: Record<PlayerPosition, PlayerAttributes> = {
  KL: {
    defending: 0.36,
    physical: 0.24,
    passing: 0.2,
    pace: 0.14,
    shooting: 0.06,
  },
  DEF: {
    defending: 0.34,
    physical: 0.24,
    pace: 0.18,
    passing: 0.18,
    shooting: 0.06,
  },
  ORT: {
    passing: 0.32,
    pace: 0.2,
    physical: 0.18,
    defending: 0.16,
    shooting: 0.14,
  },
  FOR: {
    shooting: 0.34,
    pace: 0.26,
    physical: 0.16,
    passing: 0.16,
    defending: 0.08,
  },
};

/**
 * Computes position-weighted FIFA-style GEN overall rating (1–99).
 */
export function calculateGenOverall(
  attrs: PlayerAttributes,
  position: PlayerPosition = "ORT"
): number {
  const weights = POSITION_WEIGHTS[position] ?? POSITION_WEIGHTS.ORT;
  const weighted =
    attrs.pace * weights.pace +
    attrs.shooting * weights.shooting +
    attrs.passing * weights.passing +
    attrs.defending * weights.defending +
    attrs.physical * weights.physical;

  return Math.max(1, Math.min(99, Math.round(weighted)));
}

/* ============================================================================
 * Turkish Date, Time & Countdown Formatters (Intl.DateTimeFormat 'tr-TR')
 * ============================================================================ */

const DEFAULT_LOCALE = "tr-TR";
const DEFAULT_TIMEZONE = "Europe/Istanbul";

function toDate(value: Date | string | number): Date {
  return value instanceof Date ? value : new Date(value);
}

/**
 * Example: "14 Mayıs Per" (compact) or "14 Mayıs Perşembe" (long)
 */
export function formatMatchDate(
  value: Date | string | number,
  options?: { longWeekday?: boolean; timeZone?: string }
): string {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return "—";

  return new Intl.DateTimeFormat(DEFAULT_LOCALE, {
    day: "numeric",
    month: "long",
    weekday: options?.longWeekday ? "long" : "short",
    timeZone: options?.timeZone ?? DEFAULT_TIMEZONE,
  }).format(date);
}

/**
 * Example: "21:00"
 */
export function formatMatchTime(
  value: Date | string | number,
  options?: { timeZone?: string }
): string {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return "—";

  return new Intl.DateTimeFormat(DEFAULT_LOCALE, {
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
    timeZone: options?.timeZone ?? DEFAULT_TIMEZONE,
  }).format(date);
}

/**
 * Example: "14 Mayıs Per · 21:00"
 */
export function formatMatchDateTime(
  value: Date | string | number,
  options?: { longWeekday?: boolean; timeZone?: string }
): string {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return "—";
  return `${formatMatchDate(date, options)} · ${formatMatchTime(date, options)}`;
}

/**
 * Example: "14 May 2026"
 */
export function formatShortDate(
  value: Date | string | number,
  options?: { timeZone?: string }
): string {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return "—";

  return new Intl.DateTimeFormat(DEFAULT_LOCALE, {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: options?.timeZone ?? DEFAULT_TIMEZONE,
  }).format(date);
}

/**
 * Turkish relative timestamp for activity logs (e.g. "Az önce", "12 dk önce", "3 sa önce").
 */
export function formatRelativeTime(
  value: Date | string | number,
  now: Date = new Date()
): string {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return "—";

  const diffSeconds = Math.round((now.getTime() - date.getTime()) / 1000);
  if (Math.abs(diffSeconds) < 45) return "Az önce";

  const absMinutes = Math.round(Math.abs(diffSeconds) / 60);
  if (absMinutes < 60) {
    return diffSeconds >= 0 ? `${absMinutes} dk önce` : `${absMinutes} dk sonra`;
  }

  const absHours = Math.round(absMinutes / 60);
  if (absHours < 24) {
    return diffSeconds >= 0 ? `${absHours} sa önce` : `${absHours} sa sonra`;
  }

  const absDays = Math.round(absHours / 24);
  if (absDays < 7) {
    return diffSeconds >= 0 ? `${absDays} gün önce` : `${absDays} gün sonra`;
  }

  return formatShortDate(date);
}

export interface CountdownParts {
  days: number;
  hours: number;
  minutes: number;
  seconds: number;
  isPast: boolean;
  formatted: string;
}

/**
 * Formats a countdown timer for scheduled match signup openings.
 */
export function formatCountdown(
  target: Date | string | number,
  now: Date = new Date()
): CountdownParts {
  const targetDate = toDate(target);
  const diffMs = targetDate.getTime() - now.getTime();

  if (Number.isNaN(diffMs) || diffMs <= 0) {
    return {
      days: 0,
      hours: 0,
      minutes: 0,
      seconds: 0,
      isPast: true,
      formatted: "00:00:00",
    };
  }

  const totalSeconds = Math.floor(diffMs / 1000);
  const days = Math.floor(totalSeconds / 86400);
  const hours = Math.floor((totalSeconds % 86400) / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;

  const pad = (n: number) => String(n).padStart(2, "0");
  const clock = `${pad(hours)}:${pad(minutes)}:${pad(seconds)}`;
  const formatted = days > 0 ? `${days}g ${clock}` : clock;

  return { days, hours, minutes, seconds, isPast: false, formatted };
}

/**
 * Turkish-aware initials generator (properly uppercases 'i' -> 'İ').
 */
export function getInitials(name: string | null | undefined): string {
  if (!name) return "?";
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "?";
  if (parts.length === 1) {
    return parts[0]!.slice(0, 2).toLocaleUpperCase(DEFAULT_LOCALE);
  }
  return `${parts[0]![0] ?? ""}${parts[parts.length - 1]![0] ?? ""}`.toLocaleUpperCase(
    DEFAULT_LOCALE
  );
}
