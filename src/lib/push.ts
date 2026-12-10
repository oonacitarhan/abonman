import webpush from "web-push";
import type { PushPreferences } from "@/lib/supabase/database.types";
import { createAdminClient, createClient } from "@/lib/supabase/server";

export type PushPreferenceKey = keyof PushPreferences;

export interface PushNotificationPayload {
  title: string;
  body: string;
  url: string;
  tag?: string;
  preferenceKey: PushPreferenceKey;
}

export interface PushDispatchStats {
  configured: boolean;
  targetedSubscriptions: number;
  sent: number;
  failed: number;
  pruned: number;
}

export const DEFAULT_PUSH_PREFERENCES: PushPreferences = {
  new_match: true,
  waitlist_promoted: true,
  teams_ready: true,
  voting_open: true,
  match_reminder: true,
};

let vapidInitialized = false;
let warnedMissingVapid = false;

function isRealEnvValue(value: string | undefined): value is string {
  if (!value) return false;
  const trimmed = value.trim();
  if (!trimmed) return false;
  if (trimmed.startsWith("your-") || trimmed.includes("example")) return false;
  return true;
}

export function getVapidPublicKey(): string | null {
  const key = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
  return isRealEnvValue(key) ? key.trim() : null;
}

export function isPushConfigured(): boolean {
  return (
    isRealEnvValue(process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY) &&
    isRealEnvValue(process.env.VAPID_PRIVATE_KEY)
  );
}

function ensureVapidConfigured(): boolean {
  const publicKey = process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY;
  const privateKey = process.env.VAPID_PRIVATE_KEY;
  const subject =
    process.env.VAPID_SUBJECT?.trim() || "mailto:admin@abonman.app";

  if (!isRealEnvValue(publicKey) || !isRealEnvValue(privateKey)) {
    if (!warnedMissingVapid) {
      warnedMissingVapid = true;
      console.info(
        "[Abonman Push] VAPID anahtarları yapılandırılmadı; Web Push gönderimi atlandı."
      );
    }
    return false;
  }

  if (!vapidInitialized) {
    try {
      webpush.setVapidDetails(subject, publicKey.trim(), privateKey.trim());
      vapidInitialized = true;
    } catch (error) {
      console.warn(
        "[Abonman Push] VAPID yapılandırması geçersiz; bildirim gönderilemedi:",
        error instanceof Error ? error.message : String(error)
      );
      return false;
    }
  }

  return true;
}

export function normalizePushPreferences(raw: unknown): PushPreferences {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return { ...DEFAULT_PUSH_PREFERENCES };
  }
  const obj = raw as Record<string, unknown>;
  return {
    new_match:
      typeof obj.new_match === "boolean"
        ? obj.new_match
        : DEFAULT_PUSH_PREFERENCES.new_match,
    waitlist_promoted:
      typeof obj.waitlist_promoted === "boolean"
        ? obj.waitlist_promoted
        : DEFAULT_PUSH_PREFERENCES.waitlist_promoted,
    teams_ready:
      typeof obj.teams_ready === "boolean"
        ? obj.teams_ready
        : DEFAULT_PUSH_PREFERENCES.teams_ready,
    voting_open:
      typeof obj.voting_open === "boolean"
        ? obj.voting_open
        : DEFAULT_PUSH_PREFERENCES.voting_open,
    match_reminder:
      typeof obj.match_reminder === "boolean"
        ? obj.match_reminder
        : DEFAULT_PUSH_PREFERENCES.match_reminder,
  };
}

interface StoredSubscriptionRow {
  id: string;
  user_id: string;
  endpoint: string;
  p256dh: string;
  auth: string;
  preferences: unknown;
}

async function getPushDbClient() {
  const hasServiceRole =
    isRealEnvValue(process.env.NEXT_PUBLIC_SUPABASE_URL) &&
    isRealEnvValue(process.env.SUPABASE_SERVICE_ROLE_KEY);

  if (hasServiceRole) {
    return { client: createAdminClient(), isAdmin: true };
  }

  const client = await createClient();
  return { client, isAdmin: false };
}

/**
 * Dispatches a Web Push notification to all eligible subscriptions of `userIds`,
 * respects per-event preferences, and prunes expired 404/410 endpoints.
 * Never throws so primary matchday mutations stay resilient.
 */
export async function sendPushToUsersWithStats(
  userIds: string[],
  payload: PushNotificationPayload
): Promise<PushDispatchStats> {
  const emptyStats: PushDispatchStats = {
    configured: false,
    targetedSubscriptions: 0,
    sent: 0,
    failed: 0,
    pruned: 0,
  };

  const uniqueUserIds = Array.from(
    new Set(userIds.filter((id): id is string => typeof id === "string" && id.length > 0))
  );

  if (uniqueUserIds.length === 0) {
    return { ...emptyStats, configured: isPushConfigured() };
  }

  if (!ensureVapidConfigured()) {
    return emptyStats;
  }

  try {
    const { client, isAdmin } = await getPushDbClient();

    if (!isAdmin && uniqueUserIds.length > 1) {
      console.info(
        "[Abonman Push] SUPABASE_SERVICE_ROLE_KEY tanımlı değil; yalnızca mevcut oturumun abonelikleri okunabilir."
      );
    }

    const { data, error } = await client
      .from("push_subscriptions")
      .select("id, user_id, endpoint, p256dh, auth, preferences")
      .in("user_id", uniqueUserIds);

    if (error) {
      console.warn(
        "[Abonman Push] Abonelikler sorgulanamadı:",
        error.message
      );
      return { ...emptyStats, configured: true };
    }

    const rows = (data ?? []) as StoredSubscriptionRow[];
    const eligible = rows.filter((row) => {
      const prefs = normalizePushPreferences(row.preferences);
      return prefs[payload.preferenceKey] !== false;
    });

    if (eligible.length === 0) {
      return {
        configured: true,
        targetedSubscriptions: 0,
        sent: 0,
        failed: 0,
        pruned: 0,
      };
    }

    const notificationBody = JSON.stringify({
      title: payload.title,
      body: payload.body,
      url: payload.url || "/",
      tag: payload.tag ?? `abonman-${payload.preferenceKey}`,
    });

    const expiredIds: string[] = [];
    let sent = 0;
    let failed = 0;

    const results = await Promise.allSettled(
      eligible.map((sub) =>
        webpush.sendNotification(
          {
            endpoint: sub.endpoint,
            keys: {
              p256dh: sub.p256dh,
              auth: sub.auth,
            },
          },
          notificationBody,
          { TTL: 60 * 60 * 6 }
        )
      )
    );

    results.forEach((result, index) => {
      const sub = eligible[index];
      if (result.status === "fulfilled") {
        sent += 1;
        return;
      }

      failed += 1;
      const err = result.reason as { statusCode?: number; message?: string };
      if (err?.statusCode === 404 || err?.statusCode === 410) {
        if (sub?.id) {
          expiredIds.push(sub.id);
        }
      } else {
        console.warn(
          "[Abonman Push] Gönderim hatası:",
          err?.statusCode ?? "unknown",
          err?.message ?? String(err)
        );
      }
    });

    let pruned = 0;
    if (expiredIds.length > 0) {
      const { error: deleteError } = await client
        .from("push_subscriptions")
        .delete()
        .in("id", expiredIds);

      if (deleteError) {
        console.warn(
          "[Abonman Push] Süresi dolan abonelikler silinemedi:",
          deleteError.message
        );
      } else {
        pruned = expiredIds.length;
      }
    }

    return {
      configured: true,
      targetedSubscriptions: eligible.length,
      sent,
      failed,
      pruned,
    };
  } catch (error) {
    console.warn(
      "[Abonman Push] Beklenmeyen bildirim gönderim hatası:",
      error instanceof Error ? error.message : String(error)
    );
    return { ...emptyStats, configured: true };
  }
}

/**
 * Standard cross-worker contract for triggering Web Push notifications.
 */
export async function sendPushToUsers(
  userIds: string[],
  payload: PushNotificationPayload
): Promise<void> {
  await sendPushToUsersWithStats(userIds, payload);
}
