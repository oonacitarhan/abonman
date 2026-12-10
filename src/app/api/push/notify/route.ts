import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { sendPushToUsersWithStats } from "@/lib/push";

const testSelfSchema = z.object({
  testSelf: z.literal(true),
});

const adminNotifySchema = z.object({
  testSelf: z.literal(false).optional(),
  groupId: z.string().uuid("Geçersiz grup kimliği."),
  userIds: z.array(z.string().uuid()).optional(),
  matchId: z.string().uuid().optional(),
  title: z.string().trim().min(1, "Başlık gerekli.").max(120),
  body: z.string().trim().min(1, "Bildirim metni gerekli.").max(320),
  url: z.string().trim().min(1).max(300).default("/"),
  tag: z.string().trim().max(80).optional(),
  preferenceKey: z.enum([
    "new_match",
    "waitlist_promoted",
    "teams_ready",
    "voting_open",
    "match_reminder",
  ]),
});

const notifyBodySchema = z.union([testSelfSchema, adminNotifySchema]);

export async function POST(request: NextRequest) {
  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return NextResponse.json(
        { error: "Bildirim göndermek için giriş yapmalısınız." },
        { status: 401 }
      );
    }

    const rawBody = await request.json().catch(() => null);
    const parsed = notifyBodySchema.safeParse(rawBody);
    if (!parsed.success) {
      return NextResponse.json(
        {
          error:
            parsed.error.issues[0]?.message ?? "Geçersiz bildirim isteği.",
        },
        { status: 400 }
      );
    }

    // 1. Self test notification (any authenticated user)
    if (parsed.data.testSelf === true) {
      const stats = await sendPushToUsersWithStats([user.id], {
        title: "Abonman Bildirimleri Aktif",
        body: "Maç duyuruları, yedek yükselmeleri ve oylama hatırlatmaları bu cihaza ulaşacak.",
        url: "/profil",
        tag: "abonman-test",
        preferenceKey: "match_reminder",
      });

      if (!stats.configured) {
        return NextResponse.json(
          {
            ok: false,
            error: "Sunucuda VAPID bildirim anahtarları henüz yapılandırılmadı.",
            ...stats,
          },
          { status: 503 }
        );
      }

      if (stats.targetedSubscriptions === 0) {
        return NextResponse.json(
          {
            ok: false,
            error:
              "Bu hesap için aktif bir bildirim aboneliği bulunamadı veya maç hatırlatması kapalı.",
            ...stats,
          },
          { status: 400 }
        );
      }

      return NextResponse.json({ ok: true, ...stats });
    }

    // 2. Group Admin broadcast / targeted match notification
    const { groupId, userIds, matchId, title, body, url, tag, preferenceKey } =
      parsed.data;

    const { data: callerMember, error: roleError } = await supabase
      .from("group_members")
      .select("role")
      .eq("group_id", groupId)
      .eq("user_id", user.id)
      .is("merged_into_member_id", null)
      .maybeSingle();

    if (
      roleError ||
      !callerMember ||
      (callerMember.role !== "owner" && callerMember.role !== "admin")
    ) {
      return NextResponse.json(
        { error: "Grup bildirimi göndermek için yönetici yetkisi gerekir." },
        { status: 403 }
      );
    }

    let targetUserIds: string[] = [];

    if (userIds && userIds.length > 0) {
      // Ensure target userIds actually belong to this group
      const { data: groupMembers } = await supabase
        .from("group_members")
        .select("user_id")
        .eq("group_id", groupId)
        .in("user_id", userIds)
        .is("merged_into_member_id", null);

      targetUserIds = (groupMembers ?? [])
        .map((m) => m.user_id)
        .filter((id): id is string => Boolean(id));
    } else if (matchId) {
      const { data: regs } = await supabase
        .from("match_registrations")
        .select("member_id")
        .eq("match_id", matchId)
        .eq("group_id", groupId)
        .eq("status", "main");

      const memberIds = (regs ?? []).map((r) => r.member_id);
      if (memberIds.length > 0) {
        const { data: members } = await supabase
          .from("group_members")
          .select("user_id")
          .eq("group_id", groupId)
          .in("id", memberIds)
          .eq("is_guest", false);

        targetUserIds = (members ?? [])
          .map((m) => m.user_id)
          .filter((id): id is string => Boolean(id));
      }
    } else {
      const { data: members } = await supabase
        .from("group_members")
        .select("user_id")
        .eq("group_id", groupId)
        .eq("is_guest", false)
        .is("merged_into_member_id", null);

      targetUserIds = (members ?? [])
        .map((m) => m.user_id)
        .filter((id): id is string => Boolean(id));
    }

    const stats = await sendPushToUsersWithStats(targetUserIds, {
      title,
      body,
      url: url.startsWith("/") ? url : "/",
      tag,
      preferenceKey,
    });

    return NextResponse.json({
      ok: true,
      recipientUsers: targetUserIds.length,
      ...stats,
    });
  } catch (error) {
    console.warn(
      "[Push Notify POST]",
      error instanceof Error ? error.message : String(error)
    );
    return NextResponse.json(
      { error: "Bildirim gönderilirken bir hata oluştu." },
      { status: 500 }
    );
  }
}
