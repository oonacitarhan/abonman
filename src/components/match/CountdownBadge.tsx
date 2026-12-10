"use client";

import * as React from "react";
import { Clock } from "lucide-react";
import { cn, formatCountdown, type CountdownParts } from "@/lib/utils";

export interface CountdownBadgeProps {
  targetIso: string;
  initialNowIso?: string;
  onUnlock?: () => void;
  size?: "sm" | "md";
  prefix?: string;
  className?: string;
}

/**
 * Live 1-second countdown badge for scheduled signup openings.
 * Fires `onUnlock` the moment targetIso is reached so the join CTA unlocks live.
 */
export function CountdownBadge({
  targetIso,
  initialNowIso,
  onUnlock,
  size = "md",
  prefix = "Kayıt açılışına",
  className,
}: CountdownBadgeProps) {
  const [parts, setParts] = React.useState<CountdownParts>(() =>
    formatCountdown(
      targetIso,
      initialNowIso ? new Date(initialNowIso) : new Date()
    )
  );
  const unlockedRef = React.useRef(parts.isPast);
  const onUnlockRef = React.useRef(onUnlock);

  React.useEffect(() => {
    onUnlockRef.current = onUnlock;
  }, [onUnlock]);

  React.useEffect(() => {
    const initialCheck = formatCountdown(targetIso, new Date());
    setParts(initialCheck);

    if (initialCheck.isPast) {
      if (!unlockedRef.current) {
        unlockedRef.current = true;
        onUnlockRef.current?.();
      }
      return;
    }

    unlockedRef.current = false;
    const interval = setInterval(() => {
      const next = formatCountdown(targetIso, new Date());
      setParts(next);
      if (next.isPast) {
        clearInterval(interval);
        if (!unlockedRef.current) {
          unlockedRef.current = true;
          onUnlockRef.current?.();
        }
      }
    }, 1000);

    return () => clearInterval(interval);
  }, [targetIso]);

  if (parts.isPast) {
    return null;
  }

  return (
    <span
      role="timer"
      aria-live="off"
      className={cn(
        "inline-flex items-center gap-1.5 rounded-full border border-info-border bg-info-subtle text-info whitespace-nowrap",
        size === "sm" ? "h-6 px-2.5 text-xs" : "h-7 px-3 text-xs",
        className
      )}
    >
      <Clock className="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
      <span className="font-medium">{prefix}</span>
      <span className="font-scoreboard text-sm font-bold tracking-normal tabular-nums">
        {parts.formatted}
      </span>
    </span>
  );
}
