"use client";

import * as React from "react";
import { createClient } from "@/lib/supabase/client";

export type RealtimeConnectionStatus =
  | "idle"
  | "connecting"
  | "connected"
  | "disconnected"
  | "error";

export interface UseMatchRealtimeOptions {
  onChange?: () => void;
  debounceMs?: number;
  enabled?: boolean;
}

/**
 * Subscribes to live Postgres changes on matches, match_registrations,
 * and match_activity_log for a specific match so joins, cancels, and
 * automatic waitlist promotions reflect instantaneously across all phones.
 */
export function useMatchRealtime(
  matchId: string | null,
  options: UseMatchRealtimeOptions = {}
): { connectionStatus: RealtimeConnectionStatus; lastEventAt: number | null } {
  const { onChange, debounceMs = 180, enabled = true } = options;
  const [connectionStatus, setConnectionStatus] =
    React.useState<RealtimeConnectionStatus>("idle");
  const [lastEventAt, setLastEventAt] = React.useState<number | null>(null);

  const onChangeRef = React.useRef(onChange);
  React.useEffect(() => {
    onChangeRef.current = onChange;
  }, [onChange]);

  React.useEffect(() => {
    if (!enabled || !matchId) {
      setConnectionStatus("idle");
      return;
    }

    let supabase: ReturnType<typeof createClient>;
    try {
      supabase = createClient();
    } catch {
      setConnectionStatus("disconnected");
      return;
    }

    setConnectionStatus("connecting");
    let debounceTimer: ReturnType<typeof setTimeout> | null = null;

    const triggerRefresh = () => {
      setLastEventAt(Date.now());
      if (debounceTimer) clearTimeout(debounceTimer);
      debounceTimer = setTimeout(() => {
        onChangeRef.current?.();
      }, debounceMs);
    };

    const channel = supabase
      .channel(`match-live-${matchId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "matches",
          filter: `id=eq.${matchId}`,
        },
        triggerRefresh
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "match_registrations",
          filter: `match_id=eq.${matchId}`,
        },
        triggerRefresh
      )
      .on(
        "postgres_changes",
        {
          event: "INSERT",
          schema: "public",
          table: "match_activity_log",
          filter: `match_id=eq.${matchId}`,
        },
        triggerRefresh
      )
      .subscribe((status) => {
        if (status === "SUBSCRIBED") {
          setConnectionStatus("connected");
        } else if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
          setConnectionStatus("error");
        } else if (status === "CLOSED") {
          setConnectionStatus("disconnected");
        }
      });

    return () => {
      if (debounceTimer) clearTimeout(debounceTimer);
      void supabase.removeChannel(channel);
    };
  }, [matchId, debounceMs, enabled]);

  return { connectionStatus, lastEventAt };
}

/**
 * Group-wide match & registration realtime listener for the Matchday Hub.
 */
export function useGroupMatchesRealtime(
  groupId: string | null,
  options: UseMatchRealtimeOptions = {}
): { connectionStatus: RealtimeConnectionStatus } {
  const { onChange, debounceMs = 250, enabled = true } = options;
  const [connectionStatus, setConnectionStatus] =
    React.useState<RealtimeConnectionStatus>("idle");

  const onChangeRef = React.useRef(onChange);
  React.useEffect(() => {
    onChangeRef.current = onChange;
  }, [onChange]);

  React.useEffect(() => {
    if (!enabled || !groupId) {
      setConnectionStatus("idle");
      return;
    }

    let supabase: ReturnType<typeof createClient>;
    try {
      supabase = createClient();
    } catch {
      setConnectionStatus("disconnected");
      return;
    }

    setConnectionStatus("connecting");
    let debounceTimer: ReturnType<typeof setTimeout> | null = null;

    const triggerRefresh = () => {
      if (debounceTimer) clearTimeout(debounceTimer);
      debounceTimer = setTimeout(() => {
        onChangeRef.current?.();
      }, debounceMs);
    };

    const channel = supabase
      .channel(`group-hub-${groupId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "matches",
          filter: `group_id=eq.${groupId}`,
        },
        triggerRefresh
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "match_registrations",
          filter: `group_id=eq.${groupId}`,
        },
        triggerRefresh
      )
      .subscribe((status) => {
        if (status === "SUBSCRIBED") {
          setConnectionStatus("connected");
        } else if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
          setConnectionStatus("error");
        } else if (status === "CLOSED") {
          setConnectionStatus("disconnected");
        }
      });

    return () => {
      if (debounceTimer) clearTimeout(debounceTimer);
      void supabase.removeChannel(channel);
    };
  }, [groupId, debounceMs, enabled]);

  return { connectionStatus };
}
