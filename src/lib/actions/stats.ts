"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import type {
  Database,
  FinalizeVotingResult,
  Json,
  LeaderboardResult,
  SubmitRatingsResult,
  VotingSummaryResult,
} from "@/lib/supabase/database.types";
import { createClient } from "@/lib/supabase/server";
import { sendPushToUsers } from "@/lib/push";

type MatchRow = Database["public"]["Tables"]["matches"]["Row"];
type MatchGoalRow = Database["public"]["Tables"]["match_goals"]["Row"];

export type ActionResult<T> =
  | { ok: true; data: T }
  | { ok: false; error: string };

const saveScoreSchema = z.object({
  matchId: z.string().uuid("Geçersiz maç kimliği."),
  scoreA: z.number().int().min(0, "Skor 0 veya daha büyük olmalı.").max(99),
  scoreB: z.number().int().min(0, "Skor 0 veya daha büyük olmalı.").max(99),
  markCompleted: z.boolean().optional(),
  votingRevealHours: z.number().min(1).max(168).optional(),
});

const addGoalSchema = z
  .object({
    matchId: z.string().uuid("Geçersiz maç kimliği."),
    team: z.enum(["A", "B"]),
    scorerMemberId: z.string().uuid("Gol atan oyuncu seçilmelidir."),
    assistMemberId: z.string().uuid().nullable().optional(),
  })
  .refine(
    (v) => !v.assistMemberId || v.assistMemberId !== v.scorerMemberId,
    { message: "Gol atan ve asist yapan aynı oyuncu olamaz." }
  );

const deleteGoalSchema = z.object({
  matchId: z.string().uuid(),
  goalId: z.string().uuid(),
});

const toggleNoShowSchema = z.object({
  matchId: z.string().uuid(),
  registrationId: z.string().uuid(),
  memberId: z.string().uuid(),
  displayName: z.string().min(1).max(120),
  markNoShow: z.boolean(),
});

const submitRatingsSchema = z.object({
  matchId: z.string().uuid(),
  ratings: z
    .array(
      z.object({
        target_member_id: z.string().uuid(),
        score: z.number().min(1).max(10),
        is_mvp_vote: z.boolean(),
      })
    )
    .min(1, "En az bir takım arkadaşını puanlamalısın."),
});

const leaderboardSchema = z.object({
  groupId: z.string().uuid(),
  seasonId: z.string().uuid().nullable(),
});

async function requireMatchAdmin(matchId: string) {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return {
      ok: false as const,
      error: "Bu işlem için giriş yapmalısınız.",
    };
  }

  const { data: match, error: matchError } = await supabase
    .from("matches")
    .select("*")
    .eq("id", matchId)
    .maybeSingle();

  if (matchError || !match) {
    return { ok: false as const, error: "Maç bulunamadı." };
  }

  const { data: member } = await supabase
    .from("group_members")
    .select("id, role")
    .eq("group_id", match.group_id)
    .eq("user_id", user.id)
    .is("merged_into_member_id", null)
    .maybeSingle();

  if (!member || (member.role !== "owner" && member.role !== "admin")) {
    return {
      ok: false as const,
      error: "Bu işlem için yönetici yetkisi gerekiyor.",
    };
  }

  return {
    ok: true as const,
    supabase,
    user,
    match,
    actorMemberId: member.id,
  };
}

export async function saveMatchScoreAction(input: {
  matchId: string;
  scoreA: number;
  scoreB: number;
  markCompleted?: boolean;
  votingRevealHours?: number;
}): Promise<ActionResult<{ match: MatchRow; completedNow: boolean }>> {
  const parsed = saveScoreSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Geçersiz skor bilgisi.",
    };
  }

  const { matchId, scoreA, scoreB, markCompleted, votingRevealHours } =
    parsed.data;

  const auth = await requireMatchAdmin(matchId);
  if (!auth.ok) return auth;

  const { supabase, match, actorMemberId } = auth;
  const shouldCompleteNow = Boolean(markCompleted && match.status !== "completed");

  const updatePayload: Database["public"]["Tables"]["matches"]["Update"] = {
    score_a: scoreA,
    score_b: scoreB,
  };

  if (shouldCompleteNow) {
    const revealHours = votingRevealHours ?? 24;
    updatePayload.status = "completed";
    updatePayload.voting_closes_at = new Date(
      Date.now() + revealHours * 60 * 60 * 1000
    ).toISOString();
  }

  const { data: updatedMatch, error: updateError } = await supabase
    .from("matches")
    .update(updatePayload)
    .eq("id", matchId)
    .select("*")
    .single();

  if (updateError || !updatedMatch) {
    return {
      ok: false,
      error: updateError?.message || "Skor kaydedilemedi.",
    };
  }

  // Record transparent match activity
  await supabase.from("match_activity_log").insert({
    match_id: matchId,
    group_id: match.group_id,
    actor_member_id: actorMemberId,
    event_type: shouldCompleteNow ? "match_completed" : "score_updated",
    message_tr: shouldCompleteNow
      ? `Maç tamamlandı: ${match.team_a_name} ${scoreA} - ${scoreB} ${match.team_b_name}. Oylama açıldı.`
      : `Maç skoru güncellendi: ${match.team_a_name} ${scoreA} - ${scoreB} ${match.team_b_name}.`,
    metadata: { score_a: scoreA, score_b: scoreB } as unknown as Json,
  });

  // If voting was already revealed earlier and score changed, recompute MVP win bonus cleanly
  if (!shouldCompleteNow && updatedMatch.voting_revealed_at) {
    await supabase.rpc("rpc_finalize_match_voting", { p_match_id: matchId });
  }

  // Dispatch voting_open Web Push when transitioning into completed
  if (shouldCompleteNow) {
    const { data: mainRegs } = await supabase
      .from("match_registrations")
      .select("member_id")
      .eq("match_id", matchId)
      .eq("status", "main");

    const memberIds = (mainRegs ?? []).map((r) => r.member_id);
    if (memberIds.length > 0) {
      const { data: members } = await supabase
        .from("group_members")
        .select("user_id")
        .in("id", memberIds)
        .eq("is_guest", false);

      const userIds = (members ?? [])
        .map((m) => m.user_id)
        .filter((id): id is string => Boolean(id));

      if (userIds.length > 0) {
        await sendPushToUsers(userIds, {
          title: "Maç Tamamlandı — Oylama Açıldı",
          body: `${match.team_a_name} ${scoreA}-${scoreB} ${match.team_b_name}. Takım arkadaşlarını puanla ve Maçın Oyuncusunu seç.`,
          url: `/mac/${matchId}`,
          tag: `voting-open-${matchId}`,
          preferenceKey: "voting_open",
        });
      }
    }
  }

  revalidatePath(`/mac/${matchId}`);
  revalidatePath("/");
  revalidatePath("/istatistik");

  return {
    ok: true,
    data: { match: updatedMatch, completedNow: shouldCompleteNow },
  };
}

export async function addMatchGoalAction(input: {
  matchId: string;
  team: "A" | "B";
  scorerMemberId: string;
  assistMemberId?: string | null;
}): Promise<ActionResult<{ goal: MatchGoalRow }>> {
  const parsed = addGoalSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Gol bilgisi geçersiz.",
    };
  }

  const { matchId, team, scorerMemberId, assistMemberId } = parsed.data;
  const auth = await requireMatchAdmin(matchId);
  if (!auth.ok) return auth;

  const { supabase, match } = auth;

  const { data: inserted, error } = await supabase
    .from("match_goals")
    .insert({
      group_id: match.group_id,
      match_id: matchId,
      team,
      scorer_member_id: scorerMemberId,
      assist_member_id: assistMemberId ?? null,
    })
    .select("*")
    .single();

  if (error || !inserted) {
    return {
      ok: false,
      error: error?.message || "Gol kaydı eklenemedi.",
    };
  }

  // If voting was already finalized, refresh MVP points for goal/assist bonuses
  if (match.voting_revealed_at) {
    await supabase.rpc("rpc_finalize_match_voting", { p_match_id: matchId });
  }

  revalidatePath(`/mac/${matchId}`);
  revalidatePath("/istatistik");

  return { ok: true, data: { goal: inserted } };
}

export async function deleteMatchGoalAction(input: {
  matchId: string;
  goalId: string;
}): Promise<ActionResult<{ deletedId: string }>> {
  const parsed = deleteGoalSchema.safeParse(input);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz gol kaydı." };
  }

  const { matchId, goalId } = parsed.data;
  const auth = await requireMatchAdmin(matchId);
  if (!auth.ok) return auth;

  const { supabase, match } = auth;

  const { error } = await supabase
    .from("match_goals")
    .delete()
    .eq("id", goalId)
    .eq("match_id", matchId);

  if (error) {
    return { ok: false, error: error.message || "Gol kaydı silinemedi." };
  }

  if (match.voting_revealed_at) {
    await supabase.rpc("rpc_finalize_match_voting", { p_match_id: matchId });
  }

  revalidatePath(`/mac/${matchId}`);
  revalidatePath("/istatistik");

  return { ok: true, data: { deletedId: goalId } };
}

export async function togglePlayerNoShowAction(input: {
  matchId: string;
  registrationId: string;
  memberId: string;
  displayName: string;
  markNoShow: boolean;
}): Promise<ActionResult<{ status: "main" | "no_show" }>> {
  const parsed = toggleNoShowSchema.safeParse(input);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz oyuncu durumu." };
  }

  const { matchId, registrationId, memberId, displayName, markNoShow } =
    parsed.data;

  const auth = await requireMatchAdmin(matchId);
  if (!auth.ok) return auth;

  const { supabase, match, actorMemberId } = auth;
  const nextStatus = markNoShow ? "no_show" : "main";

  const { error } = await supabase
    .from("match_registrations")
    .update({ status: nextStatus })
    .eq("id", registrationId)
    .eq("match_id", matchId);

  if (error) {
    return {
      ok: false,
      error: error.message || "Oyuncu katılım durumu güncellenemedi.",
    };
  }

  await supabase.from("match_activity_log").insert({
    match_id: matchId,
    group_id: match.group_id,
    actor_member_id: actorMemberId,
    target_member_id: memberId,
    event_type: markNoShow ? "player_no_show" : "player_restored",
    message_tr: markNoShow
      ? `${displayName} gelmedi olarak işaretlendi.`
      : `${displayName} tekrar oynayan kadroya alındı.`,
    metadata: { status: nextStatus } as unknown as Json,
  });

  revalidatePath(`/mac/${matchId}`);
  revalidatePath("/istatistik");

  return { ok: true, data: { status: nextStatus } };
}

export interface MyMatchRatingRow {
  target_member_id: string;
  score: number;
  is_mvp_vote: boolean;
}

export async function getMatchVotingStateAction(matchId: string): Promise<
  ActionResult<{
    summary: VotingSummaryResult;
    myRatings: MyMatchRatingRow[];
  }>
> {
  if (!z.string().uuid().safeParse(matchId).success) {
    return { ok: false, error: "Geçersiz maç kimliği." };
  }

  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return { ok: false, error: "Oylamayı görmek için giriş yapmalısınız." };
    }

    const [{ data: summaryRaw, error: summaryError }, { data: myRows }] =
      await Promise.all([
        supabase.rpc("rpc_get_match_voting_summary", { p_match_id: matchId }),
        supabase
          .from("match_ratings")
          .select("target_member_id, score, is_mvp_vote")
          .eq("match_id", matchId),
      ]);

    if (summaryError || !summaryRaw) {
      return {
        ok: false,
        error: summaryError?.message || "Oylama özeti yüklenemedi.",
      };
    }

    const summary = summaryRaw as unknown as VotingSummaryResult;
    const myRatings: MyMatchRatingRow[] = (myRows ?? []).map((row) => ({
      target_member_id: row.target_member_id,
      score: Number(row.score),
      is_mvp_vote: Boolean(row.is_mvp_vote),
    }));

    return { ok: true, data: { summary, myRatings } };
  } catch (error) {
    return {
      ok: false,
      error:
        error instanceof Error ? error.message : "Oylama bilgisi alınamadı.",
    };
  }
}

export async function submitMatchRatingsAction(input: {
  matchId: string;
  ratings: Array<{
    target_member_id: string;
    score: number;
    is_mvp_vote: boolean;
  }>;
}): Promise<ActionResult<SubmitRatingsResult>> {
  const parsed = submitRatingsSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Oylama verisi geçersiz.",
    };
  }

  const mvpVotes = parsed.data.ratings.filter((r) => r.is_mvp_vote).length;
  if (mvpVotes !== 1) {
    return {
      ok: false,
      error: "Maçın Oyuncusu (MVP) için tam olarak 1 kişi seçmelisin.",
    };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_submit_match_ratings", {
      p_match_id: parsed.data.matchId,
      p_ratings: parsed.data.ratings.map((r) => ({
        target_member_id: r.target_member_id,
        score: Math.round(r.score * 2) / 2,
        is_mvp_vote: r.is_mvp_vote,
      })) as unknown as Json,
    });

    if (error || !data) {
      return {
        ok: false,
        error: error?.message || "Oylama kaydedilemedi.",
      };
    }

    revalidatePath(`/mac/${parsed.data.matchId}`);
    revalidatePath("/istatistik");

    return { ok: true, data: data as unknown as SubmitRatingsResult };
  } catch (error) {
    return {
      ok: false,
      error: error instanceof Error ? error.message : "Oylama gönderilemedi.",
    };
  }
}

export async function finalizeMatchVotingAction(
  matchId: string
): Promise<ActionResult<FinalizeVotingResult>> {
  if (!z.string().uuid().safeParse(matchId).success) {
    return { ok: false, error: "Geçersiz maç kimliği." };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_finalize_match_voting", {
      p_match_id: matchId,
    });

    if (error || !data) {
      return {
        ok: false,
        error: error?.message || "Oylama sonuçlandırılamadı.",
      };
    }

    revalidatePath(`/mac/${matchId}`);
    revalidatePath("/");
    revalidatePath("/istatistik");

    return { ok: true, data: data as unknown as FinalizeVotingResult };
  } catch (error) {
    return {
      ok: false,
      error:
        error instanceof Error
          ? error.message
          : "Oylama sonuçlandırılırken hata oluştu.",
    };
  }
}

export async function getLeaderboardAction(input: {
  groupId: string;
  seasonId: string | null;
}): Promise<ActionResult<LeaderboardResult>> {
  const parsed = leaderboardSchema.safeParse(input);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz istatistik filtresi." };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_get_leaderboard", {
      p_group_id: parsed.data.groupId,
      p_season_id: parsed.data.seasonId,
    });

    if (error || !data) {
      return {
        ok: false,
        error: error?.message || "İstatistikler yüklenemedi.",
      };
    }

    return { ok: true, data: data as unknown as LeaderboardResult };
  } catch (error) {
    return {
      ok: false,
      error:
        error instanceof Error
          ? error.message
          : "İstatistik verisi alınamadı.",
    };
  }
}
