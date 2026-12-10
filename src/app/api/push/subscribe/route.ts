import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import type { Json, PushPreferences } from "@/lib/supabase/database.types";
import { createAdminClient, createClient } from "@/lib/supabase/server";
import {
  DEFAULT_PUSH_PREFERENCES,
  getVapidPublicKey,
  isPushConfigured,
  normalizePushPreferences,
} from "@/lib/push";

const preferencesPartialSchema = z
  .object({
    new_match: z.boolean().optional(),
    waitlist_promoted: z.boolean().optional(),
    teams_ready: z.boolean().optional(),
    voting_open: z.boolean().optional(),
    match_reminder: z.boolean().optional(),
  })
  .strict();

const subscribeSchema = z.object({
  endpoint: z.string().url("Geçersiz bildirim uç noktası."),
  keys: z.object({
    p256dh: z.string().min(1, "Eksik p256dh anahtarı."),
    auth: z.string().min(1, "Eksik auth anahtarı."),
  }),
  preferences: preferencesPartialSchema.optional(),
});

const patchPreferencesSchema = z.object({
  endpoint: z.string().url().optional(),
  preferences: preferencesPartialSchema,
});

const deleteSchema = z.object({
  endpoint: z.string().url().optional(),
});

function hasAdminEnv(): boolean {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL?.trim();
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  return Boolean(
    url &&
      key &&
      !key.startsWith("your-") &&
      !url.includes("your-project-ref")
  );
}

export async function GET(request: NextRequest) {
  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return NextResponse.json(
        { error: "Bildirim ayarlarını görmek için giriş yapmalısınız." },
        { status: 401 }
      );
    }

    const endpoint = request.nextUrl.searchParams.get("endpoint");
    const { data, error } = await supabase
      .from("push_subscriptions")
      .select("id, endpoint, preferences, updated_at")
      .eq("user_id", user.id)
      .order("updated_at", { ascending: false });

    if (error) {
      return NextResponse.json(
        { error: "Bildirim abonelikleri okunamadı." },
        { status: 500 }
      );
    }

    const rows = data ?? [];
    const matchingRow = endpoint
      ? rows.find((row) => row.endpoint === endpoint)
      : rows[0];

    const preferences: PushPreferences = matchingRow
      ? normalizePushPreferences(matchingRow.preferences)
      : rows[0]
        ? normalizePushPreferences(rows[0].preferences)
        : { ...DEFAULT_PUSH_PREFERENCES };

    return NextResponse.json({
      configured: isPushConfigured(),
      vapidPublicKey: getVapidPublicKey(),
      subscribed: endpoint ? Boolean(matchingRow) : rows.length > 0,
      subscriptionsCount: rows.length,
      preferences,
    });
  } catch (error) {
    console.warn(
      "[Push Subscribe GET]",
      error instanceof Error ? error.message : String(error)
    );
    return NextResponse.json(
      { error: "Bildirim durumu kontrol edilemedi." },
      { status: 500 }
    );
  }
}

export async function POST(request: NextRequest) {
  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return NextResponse.json(
        { error: "Bildirim açmak için giriş yapmalısınız." },
        { status: 401 }
      );
    }

    const rawBody = await request.json().catch(() => null);
    const parsed = subscribeSchema.safeParse(rawBody);
    if (!parsed.success) {
      return NextResponse.json(
        {
          error:
            parsed.error.issues[0]?.message ??
            "Geçersiz bildirim aboneliği verisi.",
        },
        { status: 400 }
      );
    }

    const { endpoint, keys, preferences: incomingPrefs } = parsed.data;

    // Resolve user's group and existing preferences if any
    const [{ data: memberRow }, { data: existingRows }] = await Promise.all([
      supabase
        .from("group_members")
        .select("group_id")
        .eq("user_id", user.id)
        .is("merged_into_member_id", null)
        .limit(1)
        .maybeSingle(),
      supabase
        .from("push_subscriptions")
        .select("preferences")
        .eq("user_id", user.id)
        .order("updated_at", { ascending: false })
        .limit(1),
    ]);

    const basePrefs = existingRows?.[0]
      ? normalizePushPreferences(existingRows[0].preferences)
      : { ...DEFAULT_PUSH_PREFERENCES };

    const mergedPrefs: PushPreferences = {
      ...basePrefs,
      ...incomingPrefs,
    };

    // If the same browser endpoint previously belonged to another user on a shared phone,
    // cleanly re-assign via service role when configured.
    if (hasAdminEnv()) {
      const admin = createAdminClient();
      await admin
        .from("push_subscriptions")
        .delete()
        .eq("endpoint", endpoint)
        .neq("user_id", user.id);
    }

    const { error: upsertError } = await supabase
      .from("push_subscriptions")
      .upsert(
        {
          user_id: user.id,
          group_id: memberRow?.group_id ?? null,
          endpoint,
          p256dh: keys.p256dh,
          auth: keys.auth,
          preferences: mergedPrefs as unknown as Json,
        },
        { onConflict: "endpoint" }
      );

    if (upsertError) {
      console.warn("[Push Subscribe POST]", upsertError.message);
      return NextResponse.json(
        { error: "Bildirim aboneliği kaydedilemedi." },
        { status: 500 }
      );
    }

    return NextResponse.json({
      ok: true,
      subscribed: true,
      preferences: mergedPrefs,
    });
  } catch (error) {
    console.warn(
      "[Push Subscribe POST]",
      error instanceof Error ? error.message : String(error)
    );
    return NextResponse.json(
      { error: "Bildirim aboneliği kaydedilirken bir hata oluştu." },
      { status: 500 }
    );
  }
}

export async function PATCH(request: NextRequest) {
  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return NextResponse.json(
        { error: "Bildirim tercihlerini güncellemek için giriş yapmalısınız." },
        { status: 401 }
      );
    }

    const rawBody = await request.json().catch(() => null);
    const parsed = patchPreferencesSchema.safeParse(rawBody);
    if (!parsed.success) {
      return NextResponse.json(
        { error: "Geçersiz bildirim tercihi." },
        { status: 400 }
      );
    }

    const { endpoint, preferences: incomingPrefs } = parsed.data;

    const { data: existingRows, error: fetchError } = await supabase
      .from("push_subscriptions")
      .select("id, endpoint, preferences")
      .eq("user_id", user.id);

    if (fetchError) {
      return NextResponse.json(
        { error: "Mevcut tercihler okunamadı." },
        { status: 500 }
      );
    }

    if (!existingRows || existingRows.length === 0) {
      return NextResponse.json(
        { error: "Aktif bildirim aboneliği bulunamadı." },
        { status: 404 }
      );
    }

    const baseRow =
      (endpoint
        ? existingRows.find((r) => r.endpoint === endpoint)
        : existingRows[0]) ?? existingRows[0];

    const mergedPrefs: PushPreferences = {
      ...normalizePushPreferences(baseRow?.preferences),
      ...incomingPrefs,
    };

    const updateQuery = supabase
      .from("push_subscriptions")
      .update({
        preferences: mergedPrefs as unknown as Json,
      })
      .eq("user_id", user.id);

    const { error: updateError } = await updateQuery;
    if (updateError) {
      return NextResponse.json(
        { error: "Bildirim tercihleri güncellenemedi." },
        { status: 500 }
      );
    }

    return NextResponse.json({
      ok: true,
      preferences: mergedPrefs,
    });
  } catch (error) {
    console.warn(
      "[Push Subscribe PATCH]",
      error instanceof Error ? error.message : String(error)
    );
    return NextResponse.json(
      { error: "Bildirim tercihleri kaydedilemedi." },
      { status: 500 }
    );
  }
}

export async function DELETE(request: NextRequest) {
  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return NextResponse.json(
        { error: "İşlem için giriş yapmalısınız." },
        { status: 401 }
      );
    }

    let endpoint = request.nextUrl.searchParams.get("endpoint") ?? undefined;
    if (!endpoint) {
      const rawBody = await request.json().catch(() => null);
      const parsed = deleteSchema.safeParse(rawBody ?? {});
      if (parsed.success) {
        endpoint = parsed.data.endpoint;
      }
    }

    let deleteQuery = supabase
      .from("push_subscriptions")
      .delete()
      .eq("user_id", user.id);

    if (endpoint) {
      deleteQuery = deleteQuery.eq("endpoint", endpoint);
    }

    const { error } = await deleteQuery;
    if (error) {
      return NextResponse.json(
        { error: "Bildirim aboneliği kaldırılamadı." },
        { status: 500 }
      );
    }

    return NextResponse.json({ ok: true, subscribed: false });
  } catch (error) {
    console.warn(
      "[Push Subscribe DELETE]",
      error instanceof Error ? error.message : String(error)
    );
    return NextResponse.json(
      { error: "Bildirim aboneliği silinirken hata oluştu." },
      { status: 500 }
    );
  }
}
