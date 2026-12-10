"use client";

import * as React from "react";
import { ShieldCheck, Users } from "lucide-react";
import { Badge, PositionBadge } from "@/components/ui";
import type { PlayerCardRow } from "@/lib/supabase/database.types";
import {
  ATTRIBUTE_LABELS,
  ROLE_LABELS,
  cn,
  getInitials,
  getPositionLabel,
  type PlayerAttributes,
} from "@/lib/utils";

export interface FifaPlayerCardProps {
  player: PlayerCardRow;
  className?: string;
}

const ATTRIBUTE_KEYS: readonly (keyof PlayerAttributes)[] = [
  "pace",
  "shooting",
  "passing",
  "defending",
  "physical",
] as const;

function getOverallAccentClass(overall: number): string {
  if (overall >= 82) return "text-accent";
  if (overall >= 72) return "text-success";
  return "text-ink";
}

function getTierBorderClass(overall: number): string {
  if (overall >= 82) return "border-accent-border";
  if (overall >= 72) return "border-success-border";
  return "border-hairline";
}

function getStatBarColorClass(value: number): string {
  if (value >= 82) return "bg-accent";
  if (value >= 70) return "bg-success";
  if (value >= 55) return "bg-ink-secondary";
  return "bg-waitlist";
}

/**
 * Architectural Night-Floodlight collectible sports card displaying
 * position-weighted GEN overall, identity metadata, and 5 peer-voted attributes.
 */
export function FifaPlayerCard({ player, className }: FifaPlayerCardProps) {
  const [imgFailed, setImgFailed] = React.useState(false);

  const showAvatar = Boolean(player.avatar_url && !imgFailed);
  const roleLabel =
    player.role === "owner" || player.role === "admin"
      ? ROLE_LABELS[player.role]
      : null;

  return (
    <article
      aria-label={`${player.display_name} oyuncu kartı`}
      className={cn(
        "relative overflow-hidden rounded-card border bg-surface",
        getTierBorderClass(player.overall),
        className
      )}
    >
      {/* Subtle Architectural Pitch Geometry Backdrop (pure crisp vector lines) */}
      <svg
        viewBox="0 0 340 160"
        fill="none"
        aria-hidden="true"
        className="pointer-events-none absolute right-0 top-0 h-40 w-full opacity-45"
        preserveAspectRatio="xMaxYMin slice"
      >
        <circle
          cx="300"
          cy="28"
          r="94"
          className="stroke-hairline"
          strokeWidth="1"
        />
        <circle
          cx="300"
          cy="28"
          r="54"
          className="stroke-hairline"
          strokeWidth="1"
        />
        <line
          x1="180"
          y1="0"
          x2="180"
          y2="160"
          className="stroke-hairline"
          strokeWidth="1"
        />
      </svg>

      {/* Top Asymmetric Rating & Portrait Band */}
      <div className="relative flex items-start justify-between gap-4 px-5 pb-4 pt-5">
        {/* Left: Giant Scoreboard GEN + Position + Jersey # */}
        <div className="flex flex-col items-start">
          <div className="flex items-baseline gap-1.5">
            <span
              className={cn(
                "font-scoreboard text-[64px] font-extrabold leading-[0.88] tabular-nums",
                getOverallAccentClass(player.overall)
              )}
            >
              {player.overall}
            </span>
            <span className="text-[11px] font-semibold uppercase tracking-[0.08em] text-ink-muted">
              GEN
            </span>
          </div>

          <div className="mt-3 flex flex-wrap items-center gap-1.5">
            <PositionBadge position={player.primary_position} size="md" />
            {player.secondary_position && (
              <span className="inline-flex h-6 items-center rounded-full border border-hairline bg-surface-2 px-2 text-[11px] font-semibold text-ink-secondary">
                +{getPositionLabel(player.secondary_position, true)}
              </span>
            )}
          </div>

          <div className="mt-2.5 flex items-center gap-2.5 text-xs text-ink-secondary tabular-nums">
            {player.shirt_number !== null && (
              <span className="font-scoreboard text-base font-bold text-ink">
                #{player.shirt_number}
              </span>
            )}
            <span>Ayak: {player.dominant_foot}</span>
          </div>
        </div>

        {/* Right: Framed Portrait / Initials Crest */}
        <div className="relative shrink-0">
          <div className="flex h-28 w-28 items-center justify-center overflow-hidden rounded-[12px] border border-hairline bg-surface-2">
            {showAvatar ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img
                src={player.avatar_url!}
                alt={player.display_name}
                onError={() => setImgFailed(true)}
                className="h-full w-full object-cover"
              />
            ) : (
              <span className="font-scoreboard text-4xl font-bold tracking-tight text-ink-secondary">
                {getInitials(player.display_name)}
              </span>
            )}
          </div>
        </div>
      </div>

      {/* Player Identity Band */}
      <div className="relative border-t border-hairline px-5 py-3.5">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="min-w-0">
            <h2 className="truncate text-xl font-bold leading-snug tracking-[-0.01em] text-ink">
              {player.display_name}
            </h2>
            {player.username && (
              <p className="text-xs text-ink-muted">@{player.username}</p>
            )}
          </div>
          <div className="flex items-center gap-1.5">
            {player.is_guest && (
              <Badge variant="waitlist" size="sm">
                Misafir
              </Badge>
            )}
            {roleLabel && (
              <Badge
                variant={player.role === "owner" ? "accent" : "neutral"}
                size="sm"
              >
                {roleLabel}
              </Badge>
            )}
          </div>
        </div>
      </div>

      {/* 5-Attribute Stadium Meter Matrix */}
      <div className="border-t border-hairline px-5 py-4">
        <dl className="space-y-3">
          {ATTRIBUTE_KEYS.map((key) => {
            const value = player[key];
            const meta = ATTRIBUTE_LABELS[key];
            return (
              <div key={key} className="space-y-1.5">
                <div className="flex items-baseline justify-between gap-2">
                  <dt className="flex items-center gap-2">
                    <span className="w-8 font-scoreboard text-sm font-bold tracking-wide text-ink-secondary">
                      {meta.short}
                    </span>
                    <span className="text-xs text-ink-muted">{meta.full}</span>
                  </dt>
                  <dd className="font-scoreboard text-lg font-bold leading-none text-ink tabular-nums">
                    {value}
                  </dd>
                </div>
                <div
                  className="h-1.5 w-full overflow-hidden rounded-full bg-surface-2"
                  role="progressbar"
                  aria-label={`${meta.full} puanı`}
                  aria-valuenow={value}
                  aria-valuemin={1}
                  aria-valuemax={99}
                >
                  <div
                    className={cn(
                      "h-full rounded-full transition-[width] duration-200 ease-out",
                      getStatBarColorClass(value)
                    )}
                    style={{ width: `${Math.max(2, Math.min(100, value))}%` }}
                  />
                </div>
              </div>
            );
          })}
        </dl>
      </div>

      {/* Vote Count & Outlier-Dampening Footer */}
      <div className="flex flex-wrap items-center justify-between gap-2 border-t border-hairline bg-surface-2/50 px-5 py-3 text-xs text-ink-secondary">
        <span className="inline-flex items-center gap-1.5 tabular-nums">
          <Users className="h-3.5 w-3.5 text-ink-muted" aria-hidden="true" />
          {player.vote_count > 0 ? (
            <span>
              <strong className="font-semibold text-ink">
                {player.vote_count} oy
              </strong>{" "}
              ortalaması
            </span>
          ) : (
            <span>Henüz oy yok · Varsayılan 65</span>
          )}
        </span>

        {player.is_trimmed && (
          <span
            className="inline-flex items-center gap-1 text-success"
            title="5 veya daha fazla oyda en yüksek ve en düşük uç değerler filtrelenir"
          >
            <ShieldCheck className="h-3.5 w-3.5" aria-hidden="true" />
            <span>Uç değer dengeli</span>
          </span>
        )}
      </div>
    </article>
  );
}
