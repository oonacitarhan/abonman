"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { getCurrentContext } from "@/lib/auth/context";
import { sendPushToUsers } from "@/lib/push";
import { createClient } from "@/lib/supabase/server";
import type { MatchStatus } from "@/lib/supabase/database.types";

const assignmentSchema = z.object({
  registrationId: z.string().uuid(),
  memberId: z.string().uuid(),
  team: z.enum(["A", "B"]).nullable(),
  pitchX: z.number().min(0).max(100).nullable(),
  pitchY: z.number().min(0).max(100).nullable(),
});

const saveMatchTeamsSchema = z.object({
  matchId: z.string().uuid("Geçersiz maç kimliği."),
  teamAName: z
    .string()
    .trim()
    .min(1, "1. takım adı boş olamaz.")
    .max(40, "Takım adı en fazla 40 karakter olabilir."),
  teamAColor: z
    .string()
    .trim()
    .regex(/^#[0-9a-fA-F]{6}$/, "Geçerli bir renk kodu seçin."),
  teamBName: z
    .string()
    .trim()
    .min(1, "2. takım adı boş olamaz.")
    .max(40, "Takım adı en fazla 40 karakter olabilir."),
  teamBColor: z
    .string()
    .trim()
    .regex(/^#[0-9a-fA-F]{6}$/, "Geçerli bir renk kodu seçin."),
  publish: z.boolean().default(true),
  assignments: z.array(assignmentSchema),
});

export type SaveMatchTeamsInput = z.infer<typeof saveMatchTeamsSchema>;

export type SaveMatchTeamsResult =
  | { ok: true; status: MatchStatus; notifiedCount: number }
  | { ok: false; error: string };

export async function saveMatchTeamsAction(
  rawInput: SaveMatchTeamsInput
): Promise<SaveMatchTeamsResult> {
  const parsed = saveMatchTeamsSchema.safeParse(rawInput);
  if (!parsed.success) {
    const firstIssue = parsed.error.issues[0];
    return {
      ok: false,
      error: firstIssue?.message ?? "Takım bilgileri doğrulanamadı.",
    };
  }

  const input = parsed.data;
  const ctx = await getCurrentContext();

  if (!ctx.user || !ctx.member || !ctx.group) {
    return { ok: false, error: "Bu işlem için giriş yapmanız gerekiyor." };
  }

  if (!ctx.isAdmin) {
    return {
      ok: false,
      error: "Takımları düzenleme yetkisi yalnızca yöneticilere aittir.",
    };
  }

  try {
    const supabase = await createClient();

    const { data: match, error: matchFetchError } = await supabase
      .from("matches")
      .select("id, group_id, title, status")
      .eq("id", input.matchId)
      .eq("group_id", ctx.group.id)
      .maybeSingle();

    if (matchFetchError || !match) {
      return { ok: false, error: "Maç bulunamadı veya erişim yetkiniz yok." };
    }

    const canTransitionToReady =
      input.publish &&
      match.status !== "completed" &&
      match.status !== "cancelled";
    const nextStatus = (
      canTransitionToReady ? "teams_ready" : match.status
    ) as MatchStatus;

    const { error: matchUpdateError } = await supabase
      .from("matches")
      .update({
        team_a_name: input.teamAName,
        team_a_color: input.teamAColor,
        team_b_name: input.teamBName,
        team_b_color: input.teamBColor,
        status: nextStatus,
      })
      .eq("id", match.id)
      .eq("group_id", ctx.group.id);

    if (matchUpdateError) {
      return {
        ok: false,
        error: "Maç takım bilgileri güncellenemedi. Lütfen tekrar deneyin.",
      };
    }

    // Persist each player's team assignment and 2D tactical pitch coordinates
    if (input.assignments.length > 0) {
      const updateResults = await Promise.all(
        input.assignments.map((item) =>
          supabase
            .from("match_registrations")
            .update({
              team: item.team,
              pitch_x:
                item.pitchX !== null
                  ? Math.round(item.pitchX * 100) / 100
                  : null,
              pitch_y:
                item.pitchY !== null
                  ? Math.round(item.pitchY * 100) / 100
                  : null,
            })
            .eq("id", item.registrationId)
            .eq("match_id", match.id)
        )
      );

      const failedUpdate = updateResults.find((res) => res.error);
      if (failedUpdate?.error) {
        return {
          ok: false,
          error:
            "Bazı oyuncuların takım ve saha konumları kaydedilemedi. Lütfen tekrar deneyin.",
        };
      }
    }

    const teamACount = input.assignments.filter((a) => a.team === "A").length;
    const teamBCount = input.assignments.filter((a) => a.team === "B").length;

    // Record transparent match activity log entry
    await supabase.from("match_activity_log").insert({
      match_id: match.id,
      group_id: ctx.group.id,
      actor_member_id: ctx.member.id,
      event_type: input.publish ? "teams_published" : "teams_updated",
      message_tr: input.publish
        ? `Takımlar yayınlandı: ${input.teamAName} (${teamACount}) vs ${input.teamBName} (${teamBCount})`
        : `Takım dizilişi güncellendi: ${input.teamAName} vs ${input.teamBName}`,
      metadata: {
        team_a_name: input.teamAName,
        team_b_name: input.teamBName,
        team_a_count: teamACount,
        team_b_count: teamBCount,
      },
    });

    // Notify main squad players via Web Push when teams are published
    let notifiedCount = 0;
    if (input.publish) {
      const { data: squadRows } = await supabase
        .from("match_registrations")
        .select("member_id, group_members(user_id, is_guest)")
        .eq("match_id", match.id)
        .eq("status", "main");

      const userIds: string[] = [];
      if (Array.isArray(squadRows)) {
        for (const row of squadRows) {
          const gm = row.group_members as
            | { user_id: string | null; is_guest: boolean }
            | { user_id: string | null; is_guest: boolean }[]
            | null;
          const memberObj = Array.isArray(gm) ? gm[0] : gm;
          if (memberObj && !memberObj.is_guest && memberObj.user_id) {
            userIds.push(memberObj.user_id);
          }
        }
      }

      const uniqueUserIds = Array.from(new Set(userIds));
      notifiedCount = uniqueUserIds.length;

      if (uniqueUserIds.length > 0) {
        await sendPushToUsers(uniqueUserIds, {
          title: "Takımlar Belli Oldu",
          body: `${match.title} · ${input.teamAName} vs ${input.teamBName} kadroları ve saha dizilişi hazır.`,
          url: `/mac/${match.id}`,
          tag: `teams-ready-${match.id}`,
          preferenceKey: "teams_ready",
        });
      }
    }

    revalidatePath(`/mac/${match.id}`);
    revalidatePath("/");

    return { ok: true, status: nextStatus, notifiedCount };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? err.message
          : "Takımlar kaydedilirken beklenmeyen bir hata oluştu.",
    };
  }
}
