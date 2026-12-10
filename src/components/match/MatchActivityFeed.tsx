"use client";

import * as React from "react";
import {
  AlertTriangle,
  ArrowUpCircle,
  CalendarPlus,
  ChevronDown,
  Clock,
  Lock,
  Shield,
  UserMinus,
  UserPlus,
  XCircle,
} from "lucide-react";
import { cn, formatMatchTime, formatRelativeTime } from "@/lib/utils";
import type { ActivityLogRow } from "@/components/match/match-helpers";

export interface MatchActivityFeedProps {
  logs: ActivityLogRow[];
}

function getActivityIcon(eventType: string): {
  icon: React.ComponentType<{ className?: string; "aria-hidden"?: boolean }>;
  toneClass: string;
} {
  switch (eventType) {
    case "promoted":
      return {
        icon: ArrowUpCircle,
        toneClass: "bg-accent-subtle text-accent border-accent-border",
      };
    case "joined_main":
      return {
        icon: UserPlus,
        toneClass: "bg-success-subtle text-success border-success-border",
      };
    case "joined_waitlist":
      return {
        icon: Clock,
        toneClass: "bg-waitlist-subtle text-waitlist border-waitlist-border",
      };
    case "late_cancelled":
      return {
        icon: AlertTriangle,
        toneClass: "bg-waitlist-subtle text-waitlist border-waitlist-border",
      };
    case "cancelled":
    case "admin_removed":
      return {
        icon: UserMinus,
        toneClass: "bg-danger-subtle text-danger border-danger-border",
      };
    case "declined":
      return {
        icon: XCircle,
        toneClass: "bg-surface-2 text-ink-muted border-hairline",
      };
    case "admin_added":
      return {
        icon: Shield,
        toneClass: "bg-info-subtle text-info border-info-border",
      };
    case "status_changed":
      return {
        icon: Lock,
        toneClass: "bg-surface-2 text-ink-secondary border-hairline",
      };
    default:
      return {
        icon: CalendarPlus,
        toneClass: "bg-surface-2 text-ink-secondary border-hairline",
      };
  }
}

const INITIAL_VISIBLE_COUNT = 8;

export function MatchActivityFeed({ logs }: MatchActivityFeedProps) {
  const [expanded, setExpanded] = React.useState(false);

  const visibleLogs = expanded ? logs : logs.slice(0, INITIAL_VISIBLE_COUNT);
  const hiddenCount = Math.max(0, logs.length - INITIAL_VISIBLE_COUNT);

  return (
    <section className="rounded-card border border-hairline bg-surface">
      <div className="flex items-center justify-between gap-3 border-b border-hairline px-4 py-3.5 sm:px-5">
        <h3 className="text-[15px] font-semibold text-ink">
          Değişiklik Geçmişi
        </h3>
        <span className="text-xs font-medium tabular-nums text-ink-muted">
          {logs.length} hareket
        </span>
      </div>

      {logs.length === 0 ? (
        <p className="px-4 py-6 text-center text-sm text-ink-muted sm:px-5">
          Henüz kayıt hareketi yok. İlk katılanlar burada kronolojik olarak
          görünecek.
        </p>
      ) : (
        <>
          <ol className="divide-y divide-hairline">
            {visibleLogs.map((entry) => {
              const { icon: Icon, toneClass } = getActivityIcon(
                entry.event_type
              );
              const isPromotion = entry.event_type === "promoted";
              return (
                <li
                  key={entry.id}
                  className={cn(
                    "flex items-start gap-3 px-4 py-3 sm:px-5",
                    isPromotion && "bg-accent-subtle/40"
                  )}
                >
                  <span
                    className={cn(
                      "mt-0.5 flex h-7 w-7 shrink-0 items-center justify-center rounded-full border",
                      toneClass
                    )}
                    aria-hidden="true"
                  >
                    <Icon className="h-3.5 w-3.5" aria-hidden />
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="text-sm leading-snug text-ink">
                      {entry.message_tr}
                    </p>
                    <p className="mt-0.5 text-xs tabular-nums text-ink-muted">
                      {formatMatchTime(entry.created_at)} ·{" "}
                      {formatRelativeTime(entry.created_at)}
                    </p>
                  </div>
                </li>
              );
            })}
          </ol>

          {hiddenCount > 0 && (
            <div className="border-t border-hairline px-4 py-2.5 sm:px-5">
              <button
                type="button"
                onClick={() => setExpanded((prev) => !prev)}
                className="pressable inline-flex items-center gap-1.5 text-xs font-medium text-ink-secondary hover:text-ink"
              >
                <span>
                  {expanded
                    ? "Daha az göster"
                    : `Tüm geçmişi göster (+${hiddenCount})`}
                </span>
                <ChevronDown
                  className={cn(
                    "h-3.5 w-3.5 transition-transform duration-150 ease-out",
                    expanded && "rotate-180"
                  )}
                  aria-hidden="true"
                />
              </button>
            </div>
          )}
        </>
      )}
    </section>
  );
}
