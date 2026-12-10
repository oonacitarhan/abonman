"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { sendPushToUsers } from "@/lib/push";
import { formatMatchDateTime } from "@/lib/utils";
import type {
  CancelRegistrationResult,
  Database,
  DeclineMatchResult,
  JoinMatchResult,
  PlayerPosition,
  SlotType,
} from "@/lib/supabase/database.types";

type MatchRow = Database["public"]["Tables"]["matches"]["Row"];

export type ActionResult<T = undefined> =
  | { ok: true; data: T; message: string }
  | { ok: false; error: string };

function extractErrorMessage(error: unknown, fallback: string): string {
  if (error && typeof error === "object" && "message" in error) {
    const msg = String((error as { message: unknown }).message ?? "").trim();
    if (msg.length > 0) return msg;
  }
  return fallback;
}

const uuidSchema = z.string().uuid("Geçersiz kayıt kimliği.");

const joinMatchSchema = z.object({
  matchId: uuidSchema,
  slotType: z.enum(["outfield", "gk"]).optional().default("outfield"),
  targetMemberId: uuidSchema.nullable().optional(),
});

export async function joinMatchAction(input: {
  matchId: string;
  slotType?: SlotType;
  targetMemberId?: string | null;
}): Promise<ActionResult<JoinMatchResult>> {
  const parsed = joinMatchSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Geçersiz katılım isteği.",
    };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_join_match", {
      p_match_id: parsed.data.matchId,
      p_slot_type: parsed.data.slotType,
      p_target_member_id: parsed.data.targetMemberId ?? null,
    });

    if (error) {
      return {
        ok: false,
        error: extractErrorMessage(error, "Maça katılım sırasında bir hata oluştu."),
      };
    }

    const result = data as unknown as JoinMatchResult;
    const isAdminTarget = Boolean(parsed.data.targetMemberId);

    let message: string;
    if (isAdminTarget) {
      message =
        result.status === "main"
          ? result.slot_type === "gk"
            ? "Oyuncu kaleci olarak asil kadroya eklendi."
            : "Oyuncu asil kadroya eklendi."
          : `Oyuncu Yedek #${result.waitlist_position ?? "?"} sırasına eklendi.`;
    } else if (result.already_registered) {
      message =
        result.status === "main"
          ? result.slot_type === "gk"
            ? "Kaleci olarak asil kadrodasın."
            : "Asil kadrodasın."
          : `Yedek #${result.waitlist_position ?? "?"} sırasındasın.`;
    } else if (result.status === "main") {
      message =
        result.slot_type === "gk"
          ? "Kaleci olarak asil kadroya katıldın!"
          : "Asil kadroya katıldın!";
    } else {
      message = `Kadro dolu — Yedek #${result.waitlist_position ?? "?"} sırasındasın.`;
    }

    revalidatePath("/");
    revalidatePath(`/mac/${parsed.data.matchId}`);

    return { ok: true, data: result, message };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Maça katılırken beklenmeyen bir hata oluştu."),
    };
  }
}

async function notifyPromotedPlayer(params: {
  matchId: string;
  promotedUserId: string | null;
}) {
  if (!params.promotedUserId) return;

  try {
    const supabase = await createClient();
    const { data: matchData } = await supabase
      .from("matches")
      .select("title, kickoff_at")
      .eq("id", params.matchId)
      .maybeSingle();

    const match = matchData as Pick<MatchRow, "title" | "kickoff_at"> | null;
    const body = match
      ? `${match.title} (${formatMatchDateTime(match.kickoff_at)}) maçında boşalan yer senin oldu.`
      : "Maçta açılan kontenjana otomatik olarak asil kadrodan yerleştin.";

    await sendPushToUsers([params.promotedUserId], {
      title: "Asil Kadroya Yükseldin!",
      body,
      url: `/mac/${params.matchId}`,
      tag: `waitlist-promoted-${params.matchId}`,
      preferenceKey: "waitlist_promoted",
    });
  } catch {
    // Push failure must never block or roll back an atomic queue promotion.
  }
}

const cancelRegistrationSchema = z.object({
  matchId: uuidSchema,
  targetMemberId: uuidSchema.nullable().optional(),
});

export async function cancelRegistrationAction(input: {
  matchId: string;
  targetMemberId?: string | null;
}): Promise<ActionResult<CancelRegistrationResult>> {
  const parsed = cancelRegistrationSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Geçersiz iptal isteği.",
    };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_cancel_registration", {
      p_match_id: parsed.data.matchId,
      p_target_member_id: parsed.data.targetMemberId ?? null,
    });

    if (error) {
      return {
        ok: false,
        error: extractErrorMessage(error, "Kayıt iptal edilirken bir hata oluştu."),
      };
    }

    const result = data as unknown as CancelRegistrationResult;

    if (result.promoted_user_id) {
      await notifyPromotedPlayer({
        matchId: parsed.data.matchId,
        promotedUserId: result.promoted_user_id,
      });
    }

    const isAdminTarget = Boolean(parsed.data.targetMemberId);
    let message: string;
    if (isAdminTarget) {
      message = result.promoted_display_name
        ? `Oyuncu çıkarıldı — ${result.promoted_display_name} asil kadroya geçti.`
        : "Oyuncu kadrodan çıkarıldı.";
    } else if (result.is_late_cancel) {
      message = result.promoted_display_name
        ? `Son dakika iptali kaydedildi. ${result.promoted_display_name} yerine geçti.`
        : "Son dakika iptali kaydedildi.";
    } else if (result.promoted_display_name) {
      message = `Kadrodan ayrıldın. ${result.promoted_display_name} asil kadroya geçti.`;
    } else {
      message = result.was_main
        ? "Asil kadrodan ayrıldın."
        : "Yedek sırasından ayrıldın.";
    }

    revalidatePath("/");
    revalidatePath(`/mac/${parsed.data.matchId}`);

    return { ok: true, data: result, message };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "İptal işlemi tamamlanamadı."),
    };
  }
}

export async function declineMatchAction(input: {
  matchId: string;
}): Promise<ActionResult<DeclineMatchResult>> {
  const parsed = z.object({ matchId: uuidSchema }).safeParse(input);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz maç kimliği." };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_decline_match", {
      p_match_id: parsed.data.matchId,
    });

    if (error) {
      return {
        ok: false,
        error: extractErrorMessage(error, "İşlem sırasında bir hata oluştu."),
      };
    }

    const result = data as unknown as DeclineMatchResult;

    if (result.promoted_user_id) {
      await notifyPromotedPlayer({
        matchId: parsed.data.matchId,
        promotedUserId: result.promoted_user_id,
      });
    }

    let message = "Gelemiyorum olarak işaretlendi.";
    if (result.is_late_cancel) {
      message = result.promoted_display_name
        ? `Son dakika iptali kaydedildi. ${result.promoted_display_name} asil kadroya geçti.`
        : "Son dakika iptali olarak işaretlendi.";
    } else if (result.promoted_display_name) {
      message = `Gelemiyorum işaretlendi — ${result.promoted_display_name} asil kadroya geçti.`;
    }

    revalidatePath("/");
    revalidatePath(`/mac/${parsed.data.matchId}`);

    return { ok: true, data: result, message };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Durum güncellenemedi."),
    };
  }
}

const matchPayloadSchema = z.object({
  title: z
    .string()
    .trim()
    .min(2, "Maç başlığı en az 2 karakter olmalıdır.")
    .max(80, "Maç başlığı en fazla 80 karakter olabilir."),
  kickoffAt: z.string().datetime("Geçerli bir maç tarihi ve saati seçin."),
  signupOpensAt: z.string().datetime("Geçerli bir kayıt açılış zamanı seçin."),
  venueId: uuidSchema.nullable().optional(),
  seasonId: uuidSchema.nullable().optional(),
  playersPerSide: z
    .number()
    .int()
    .min(3, "Takım başı oyuncu sayısı en az 3 olabilir.")
    .max(15, "Takım başı oyuncu sayısı en fazla 15 olabilir."),
  gkQuotaEnabled: z.boolean(),
  gkQuotaCount: z.number().int().min(0).max(4),
  teamAName: z.string().trim().min(1, "A takımı adı boş olamaz.").max(32),
  teamAColor: z.string().trim().min(4).max(20),
  teamBName: z.string().trim().min(1, "B takımı adı boş olamaz.").max(32),
  teamBColor: z.string().trim().min(4).max(20),
});

const createMatchSchema = matchPayloadSchema.extend({
  groupId: uuidSchema,
  notifyMembers: z.boolean().optional().default(true),
});

export type CreateMatchInput = z.infer<typeof createMatchSchema>;

export async function createMatchAction(
  input: CreateMatchInput
): Promise<ActionResult<{ id: string }>> {
  const parsed = createMatchSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Maç bilgileri eksik veya hatalı.",
    };
  }

  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return { ok: false, error: "Giriş yapmanız gerekiyor." };
    }

    const { data: actorData, error: actorError } = await supabase
      .from("group_members")
      .select("id, role")
      .eq("group_id", parsed.data.groupId)
      .eq("user_id", user.id)
      .is("merged_into_member_id", null)
      .maybeSingle();

    const actor = actorData as { id: string; role: string } | null;
    if (actorError || !actor || !["owner", "admin"].includes(actor.role)) {
      return {
        ok: false,
        error: "Yeni maç açmak için yönetici yetkisi gerekir.",
      };
    }

    const signupMs = new Date(parsed.data.signupOpensAt).getTime();
    const initialStatus = signupMs > Date.now() + 15_000 ? "scheduled" : "open";

    const { data: createdData, error: insertError } = await supabase
      .from("matches")
      .insert({
        group_id: parsed.data.groupId,
        season_id: parsed.data.seasonId ?? null,
        venue_id: parsed.data.venueId ?? null,
        title: parsed.data.title,
        kickoff_at: parsed.data.kickoffAt,
        signup_opens_at: parsed.data.signupOpensAt,
        players_per_side: parsed.data.playersPerSide,
        gk_quota_enabled: parsed.data.gkQuotaEnabled,
        gk_quota_count: parsed.data.gkQuotaEnabled
          ? Math.max(1, parsed.data.gkQuotaCount)
          : 2,
        status: initialStatus,
        team_a_name: parsed.data.teamAName,
        team_a_color: parsed.data.teamAColor,
        team_b_name: parsed.data.teamBName,
        team_b_color: parsed.data.teamBColor,
        created_by: actor.id,
      })
      .select("id, title, kickoff_at")
      .single();

    if (insertError || !createdData) {
      return {
        ok: false,
        error: extractErrorMessage(insertError, "Maç oluşturulamadı."),
      };
    }

    const created = createdData as Pick<MatchRow, "id" | "title" | "kickoff_at">;

    // Write transparent activity entry
    const { data: profileData } = await supabase
      .from("profiles")
      .select("display_name")
      .eq("id", user.id)
      .maybeSingle();

    const actorName =
      (profileData as { display_name?: string } | null)?.display_name ?? "Yönetici";

    await supabase.from("match_activity_log").insert({
      match_id: created.id,
      group_id: parsed.data.groupId,
      actor_member_id: actor.id,
      target_member_id: null,
      event_type: "match_created",
      message_tr:
        initialStatus === "scheduled"
          ? `${actorName} maçı planladı.`
          : `${actorName} maçı oluşturdu ve kayıtları açtı.`,
      metadata: {
        players_per_side: parsed.data.playersPerSide,
        status: initialStatus,
      },
    });

    // Notify all registered group members via Web Push
    if (parsed.data.notifyMembers) {
      try {
        const { data: membersData } = await supabase
          .from("group_members")
          .select("user_id")
          .eq("group_id", parsed.data.groupId)
          .eq("is_guest", false)
          .is("merged_into_member_id", null)
          .not("user_id", "is", null);

        const userIds = Array.from(
          new Set(
            ((membersData ?? []) as { user_id: string | null }[])
              .map((m) => m.user_id)
              .filter((id): id is string => Boolean(id))
          )
        );

        if (userIds.length > 0) {
          const formatStr = `${parsed.data.playersPerSide}v${parsed.data.playersPerSide}`;
          await sendPushToUsers(userIds, {
            title:
              initialStatus === "scheduled"
                ? "Yeni Maç Planlandı"
                : "Yeni Maç Açıldı!",
            body: `${created.title} · ${formatMatchDateTime(created.kickoff_at)} (${formatStr})`,
            url: `/mac/${created.id}`,
            tag: `new-match-${created.id}`,
            preferenceKey: "new_match",
          });
        }
      } catch {
        // Non-fatal if push env vars are not configured yet
      }
    }

    revalidatePath("/");
    revalidatePath(`/mac/${created.id}`);

    return {
      ok: true,
      data: { id: created.id },
      message:
        initialStatus === "scheduled"
          ? "Maç planlandı! Kayıt zamanı gelince otomatik açılacak."
          : "Maç oluşturuldu ve kayıtlar açıldı!",
    };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Maç oluşturulurken bir hata oluştu."),
    };
  }
}

const updateMatchSchema = matchPayloadSchema.extend({
  matchId: uuidSchema,
});

export type UpdateMatchInput = z.infer<typeof updateMatchSchema>;

export async function updateMatchAction(
  input: UpdateMatchInput
): Promise<ActionResult<{ id: string }>> {
  const parsed = updateMatchSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Maç bilgileri eksik veya hatalı.",
    };
  }

  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();
    if (!user) return { ok: false, error: "Giriş yapmanız gerekiyor." };

    const { data: existingData } = await supabase
      .from("matches")
      .select("id, group_id, status")
      .eq("id", parsed.data.matchId)
      .maybeSingle();

    const existing = existingData as Pick<
      MatchRow,
      "id" | "group_id" | "status"
    > | null;
    if (!existing) {
      return { ok: false, error: "Maç bulunamadı." };
    }

    let nextStatus = existing.status;
    const signupMs = new Date(parsed.data.signupOpensAt).getTime();
    if (existing.status === "scheduled" && signupMs <= Date.now()) {
      nextStatus = "open";
    } else if (existing.status === "open" && signupMs > Date.now() + 15_000) {
      nextStatus = "scheduled";
    }

    const { error } = await supabase
      .from("matches")
      .update({
        title: parsed.data.title,
        kickoff_at: parsed.data.kickoffAt,
        signup_opens_at: parsed.data.signupOpensAt,
        venue_id: parsed.data.venueId ?? null,
        season_id: parsed.data.seasonId ?? null,
        players_per_side: parsed.data.playersPerSide,
        gk_quota_enabled: parsed.data.gkQuotaEnabled,
        gk_quota_count: parsed.data.gkQuotaEnabled
          ? Math.max(1, parsed.data.gkQuotaCount)
          : 2,
        status: nextStatus,
        team_a_name: parsed.data.teamAName,
        team_a_color: parsed.data.teamAColor,
        team_b_name: parsed.data.teamBName,
        team_b_color: parsed.data.teamBColor,
      })
      .eq("id", parsed.data.matchId);

    if (error) {
      return {
        ok: false,
        error: extractErrorMessage(error, "Maç güncellenemedi."),
      };
    }

    revalidatePath("/");
    revalidatePath(`/mac/${parsed.data.matchId}`);

    return {
      ok: true,
      data: { id: parsed.data.matchId },
      message: "Maç bilgileri güncellendi.",
    };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Maç güncellenirken bir hata oluştu."),
    };
  }
}

const statusUpdateSchema = z.object({
  matchId: uuidSchema,
  status: z.enum(["scheduled", "open", "locked", "teams_ready", "cancelled"]),
});

const STATUS_LOG_MESSAGES: Record<
  z.infer<typeof statusUpdateSchema>["status"],
  string
> = {
  scheduled: "Maç tekrar planlandı durumuna alındı.",
  open: "Maç kayıtları açıldı.",
  locked: "Maç kadrosu kilitlendi.",
  teams_ready: "Takımlar hazır olarak işaretlendi.",
  cancelled: "Maç iptal edildi.",
};

export async function updateMatchStatusAction(input: {
  matchId: string;
  status: "scheduled" | "open" | "locked" | "teams_ready" | "cancelled";
}): Promise<ActionResult<{ status: string }>> {
  const parsed = statusUpdateSchema.safeParse(input);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz maç durumu." };
  }

  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();
    if (!user) return { ok: false, error: "Giriş yapmanız gerekiyor." };

    const { data: matchData } = await supabase
      .from("matches")
      .select("id, group_id, signup_opens_at")
      .eq("id", parsed.data.matchId)
      .maybeSingle();

    const match = matchData as Pick<
      MatchRow,
      "id" | "group_id" | "signup_opens_at"
    > | null;
    if (!match) return { ok: false, error: "Maç bulunamadı." };

    const updateFields: Database["public"]["Tables"]["matches"]["Update"] = {
      status: parsed.data.status,
    };
    // If admin explicitly opens a scheduled match early, bring signup_opens_at to now
    if (
      parsed.data.status === "open" &&
      new Date(match.signup_opens_at).getTime() > Date.now()
    ) {
      updateFields.signup_opens_at = new Date().toISOString();
    }

    const { error } = await supabase
      .from("matches")
      .update(updateFields)
      .eq("id", parsed.data.matchId);

    if (error) {
      return {
        ok: false,
        error: extractErrorMessage(error, "Maç durumu değiştirilemedi."),
      };
    }

    const { data: actorData } = await supabase
      .from("group_members")
      .select("id")
      .eq("group_id", match.group_id)
      .eq("user_id", user.id)
      .is("merged_into_member_id", null)
      .maybeSingle();

    const actor = actorData as { id: string } | null;

    await supabase.from("match_activity_log").insert({
      match_id: match.id,
      group_id: match.group_id,
      actor_member_id: actor?.id ?? null,
      target_member_id: null,
      event_type: "status_changed",
      message_tr: STATUS_LOG_MESSAGES[parsed.data.status],
      metadata: { status: parsed.data.status },
    });

    revalidatePath("/");
    revalidatePath(`/mac/${parsed.data.matchId}`);

    return {
      ok: true,
      data: { status: parsed.data.status },
      message: STATUS_LOG_MESSAGES[parsed.data.status],
    };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Durum güncellenemedi."),
    };
  }
}

export async function deleteMatchAction(input: {
  matchId: string;
}): Promise<ActionResult<{ deleted: true }>> {
  const parsed = z.object({ matchId: uuidSchema }).safeParse(input);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz maç kimliği." };
  }

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("matches")
      .delete()
      .eq("id", parsed.data.matchId);

    if (error) {
      return {
        ok: false,
        error: extractErrorMessage(error, "Maç silinemedi."),
      };
    }

    revalidatePath("/");
    return {
      ok: true,
      data: { deleted: true },
      message: "Maç kalıcı olarak silindi.",
    };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Maç silinirken bir hata oluştu."),
    };
  }
}

const addGuestSchema = z.object({
  matchId: uuidSchema,
  groupId: uuidSchema,
  guestName: z
    .string()
    .trim()
    .min(2, "Misafir adı en az 2 karakter olmalıdır.")
    .max(50, "Misafir adı en fazla 50 karakter olabilir."),
  guestPosition: z.enum(["KL", "DEF", "ORT", "FOR"]).default("ORT"),
  slotType: z.enum(["outfield", "gk"]).default("outfield"),
});

export async function addGuestAndJoinMatchAction(input: {
  matchId: string;
  groupId: string;
  guestName: string;
  guestPosition: PlayerPosition;
  slotType?: SlotType;
}): Promise<ActionResult<JoinMatchResult>> {
  const parsed = addGuestSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Misafir bilgisi geçersiz.",
    };
  }

  try {
    const supabase = await createClient();

    const { data: guestData, error: guestError } = await supabase
      .from("group_members")
      .insert({
        group_id: parsed.data.groupId,
        user_id: null,
        is_guest: true,
        guest_name: parsed.data.guestName,
        guest_position: parsed.data.guestPosition,
        role: "member",
      })
      .select("id")
      .single();

    if (guestError || !guestData) {
      return {
        ok: false,
        error: extractErrorMessage(guestError, "Misafir oyuncu oluşturulamadı."),
      };
    }

    const guestId = (guestData as { id: string }).id;

    const { data: joinData, error: joinError } = await supabase.rpc(
      "rpc_join_match",
      {
        p_match_id: parsed.data.matchId,
        p_slot_type: parsed.data.slotType,
        p_target_member_id: guestId,
      }
    );

    if (joinError) {
      return {
        ok: false,
        error: extractErrorMessage(
          joinError,
          "Misafir oluşturuldu ancak maça eklenemedi."
        ),
      };
    }

    const result = joinData as unknown as JoinMatchResult;

    revalidatePath("/");
    revalidatePath(`/mac/${parsed.data.matchId}`);
    revalidatePath("/kadro");

    return {
      ok: true,
      data: result,
      message:
        result.status === "main"
          ? `${parsed.data.guestName} (Misafir) asil kadroya eklendi.`
          : `${parsed.data.guestName} (Misafir) Yedek #${result.waitlist_position ?? "?"} sırasına eklendi.`,
    };
  } catch (err) {
    return {
      ok: false,
      error: extractErrorMessage(err, "Misafir eklenirken bir hata oluştu."),
    };
  }
}
