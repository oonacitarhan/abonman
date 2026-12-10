"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { getCurrentContext } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";
import type {
  DominantFoot,
  LeaderboardPlayer,
  LeaderboardResult,
  MemberRole,
  PlayerCardRow,
  PlayerPosition,
  TeammateDuo,
} from "@/lib/supabase/database.types";

const attributeValueSchema = z
  .number()
  .int()
  .min(1, "Özellik puanı en az 1 olabilir.")
  .max(99, "Özellik puanı en fazla 99 olabilir.");

const upsertAttributeVoteSchema = z.object({
  groupId: z.string().uuid("Geçersiz grup kimliği."),
  targetMemberId: z.string().uuid("Geçersiz oyuncu kimliği."),
  pace: attributeValueSchema,
  shooting: attributeValueSchema,
  passing: attributeValueSchema,
  defending: attributeValueSchema,
  physical: attributeValueSchema,
});

export type UpsertAttributeVoteInput = z.infer<
  typeof upsertAttributeVoteSchema
>;

export type UpsertAttributeVoteResult =
  | {
      ok: true;
      updatedCard: PlayerCardRow | null;
      savedVote: {
        pace: number;
        shooting: number;
        passing: number;
        defending: number;
        physical: number;
      };
    }
  | { ok: false; error: string };

function normalizeCardRow(raw: {
  member_id: string;
  user_id: string | null;
  is_guest: boolean;
  role: string;
  display_name: string;
  username: string | null;
  avatar_url: string | null;
  shirt_number: number | null;
  primary_position: string;
  secondary_position: string | null;
  dominant_foot: string;
  pace: number;
  shooting: number;
  passing: number;
  defending: number;
  physical: number;
  overall: number;
  vote_count: number;
  is_trimmed: boolean;
}): PlayerCardRow {
  return {
    member_id: raw.member_id,
    user_id: raw.user_id,
    is_guest: raw.is_guest,
    role: (raw.role as MemberRole) ?? "member",
    display_name: raw.display_name,
    username: raw.username,
    avatar_url: raw.avatar_url,
    shirt_number: raw.shirt_number,
    primary_position: (raw.primary_position as PlayerPosition) ?? "ORT",
    secondary_position:
      (raw.secondary_position as PlayerPosition | null) ?? null,
    dominant_foot: (raw.dominant_foot as DominantFoot) ?? "Sağ",
    pace: raw.pace,
    shooting: raw.shooting,
    passing: raw.passing,
    defending: raw.defending,
    physical: raw.physical,
    overall: raw.overall,
    vote_count: raw.vote_count,
    is_trimmed: raw.is_trimmed,
  };
}

/**
 * Upserts a teammate's anonymous 5-attribute vote for another group member.
 * Individual votes remain strictly private under RLS; only aggregate averages
 * appear on the player's public FIFA-style card.
 */
export async function upsertPlayerAttributeVoteAction(
  rawInput: UpsertAttributeVoteInput
): Promise<UpsertAttributeVoteResult> {
  const parsed = upsertAttributeVoteSchema.safeParse(rawInput);
  if (!parsed.success) {
    return {
      ok: false,
      error:
        parsed.error.issues[0]?.message ?? "Oy değerleri doğrulanamadı.",
    };
  }

  const input = parsed.data;
  const ctx = await getCurrentContext();

  if (!ctx.user || !ctx.member || !ctx.group) {
    return { ok: false, error: "Oy kullanmak için giriş yapmanız gerekiyor." };
  }

  if (ctx.group.id !== input.groupId) {
    return { ok: false, error: "Bu grupta oy kullanma yetkiniz bulunmuyor." };
  }

  if (ctx.settings.feature_toggles.attribute_cards === false) {
    return {
      ok: false,
      error: "Özellik kartı oylaması grup yöneticisi tarafından kapatıldı.",
    };
  }

  if (ctx.member.id === input.targetMemberId) {
    return { ok: false, error: "Kendi oyuncu kartına oy veremezsin." };
  }

  try {
    const supabase = await createClient();

    const { data: targetMember, error: targetError } = await supabase
      .from("group_members")
      .select("id, is_guest, merged_into_member_id")
      .eq("id", input.targetMemberId)
      .eq("group_id", ctx.group.id)
      .maybeSingle();

    if (targetError || !targetMember || targetMember.merged_into_member_id) {
      return { ok: false, error: "Oyuncu bulunamadı." };
    }

    if (targetMember.is_guest) {
      return {
        ok: false,
        error: "Misafir oyuncular için özellik oylaması kapalıdır.",
      };
    }

    const { error: upsertError } = await supabase
      .from("player_attribute_votes")
      .upsert(
        {
          group_id: ctx.group.id,
          voter_member_id: ctx.member.id,
          target_member_id: input.targetMemberId,
          pace: input.pace,
          shooting: input.shooting,
          passing: input.passing,
          defending: input.defending,
          physical: input.physical,
        },
        {
          onConflict: "group_id,voter_member_id,target_member_id",
        }
      );

    if (upsertError) {
      return {
        ok: false,
        error: "Oy kaydedilemedi. Lütfen tekrar deneyin.",
      };
    }

    const { data: cards } = await supabase.rpc("rpc_get_group_player_cards", {
      p_group_id: ctx.group.id,
    });

    const updatedRaw = Array.isArray(cards)
      ? cards.find((c) => c.member_id === input.targetMemberId)
      : undefined;

    revalidatePath(`/oyuncu/${input.targetMemberId}`);
    revalidatePath("/kadro");

    return {
      ok: true,
      updatedCard: updatedRaw ? normalizeCardRow(updatedRaw) : null,
      savedVote: {
        pace: input.pace,
        shooting: input.shooting,
        passing: input.passing,
        defending: input.defending,
        physical: input.physical,
      },
    };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? err.message
          : "Oy gönderilirken beklenmeyen bir hata oluştu.",
    };
  }
}

const seasonAnalyticsSchema = z.object({
  groupId: z.string().uuid(),
  memberId: z.string().uuid(),
  seasonId: z.string().uuid().nullable(),
});

export interface PlayerSeasonAnalytics {
  seasonId: string | null;
  completedMatchesCount: number;
  stats: LeaderboardPlayer | null;
  duos: TeammateDuo[];
}

export type FetchPlayerSeasonAnalyticsResult =
  | { ok: true; data: PlayerSeasonAnalytics }
  | { ok: false; error: string };

/**
 * Fetches season or all-time analytics (matches, win rate, goals, assists,
 * MVPs, rating, recent form, reliability, and top teammate duos) for a player.
 */
export async function getPlayerSeasonAnalyticsAction(rawInput: {
  groupId: string;
  memberId: string;
  seasonId: string | null;
}): Promise<FetchPlayerSeasonAnalyticsResult> {
  const parsed = seasonAnalyticsSchema.safeParse(rawInput);
  if (!parsed.success) {
    return { ok: false, error: "Geçersiz istatistik sorgusu." };
  }

  const input = parsed.data;
  const ctx = await getCurrentContext();

  if (!ctx.user || !ctx.group || ctx.group.id !== input.groupId) {
    return { ok: false, error: "Bu istatistikleri görüntüleme yetkiniz yok." };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_get_leaderboard", {
      p_group_id: input.groupId,
      p_season_id: input.seasonId ?? undefined,
    });

    if (error || !data) {
      return {
        ok: false,
        error: "Sezon istatistikleri yüklenemedi.",
      };
    }

    const result = data as unknown as LeaderboardResult;
    const players = Array.isArray(result.players) ? result.players : [];
    const allDuos = Array.isArray(result.duos) ? result.duos : [];

    const stats =
      players.find((p) => p.member_id === input.memberId) ?? null;
    const duos = allDuos
      .filter(
        (d) =>
          d.member_a_id === input.memberId || d.member_b_id === input.memberId
      )
      .sort(
        (a, b) =>
          b.win_rate - a.win_rate ||
          b.wins - a.wins ||
          b.matches_together - a.matches_together
      );

    return {
      ok: true,
      data: {
        seasonId: input.seasonId,
        completedMatchesCount: result.completed_matches_count ?? 0,
        stats,
        duos,
      },
    };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? err.message
          : "İstatistikler alınırken bir hata oluştu.",
    };
  }
}
