"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import { getCurrentContext, parseGroupSettings } from "@/lib/auth/context";
import type {
  GroupSettings,
  Json,
  MemberRole,
  MergeGuestResult,
} from "@/lib/supabase/database.types";

export type GroupActionResult<T = undefined> =
  | { ok: true; message: string; data?: T }
  | { ok: false; error: string };

async function requireAdminContext(): Promise<
  | { ok: false; error: string }
  | {
      ok: true;
      ctx: Awaited<ReturnType<typeof getCurrentContext>> & {
        user: NonNullable<Awaited<ReturnType<typeof getCurrentContext>>["user"]>;
        group: NonNullable<Awaited<ReturnType<typeof getCurrentContext>>["group"]>;
        member: NonNullable<
          Awaited<ReturnType<typeof getCurrentContext>>["member"]
        >;
      };
    }
> {
  const ctx = await getCurrentContext();
  if (!ctx.user || !ctx.group || !ctx.member) {
    return { ok: false, error: "Bu işlem için aktif grup oturumu gerekir." };
  }
  if (!ctx.isAdmin) {
    return { ok: false, error: "Bu işlem için yönetici yetkisi gerekir." };
  }
  return {
    ok: true,
    ctx: {
      ...ctx,
      user: ctx.user,
      group: ctx.group,
      member: ctx.member,
    },
  };
}

function revalidateGroupRoutes() {
  revalidatePath("/", "layout");
  revalidatePath("/yonetim");
  revalidatePath("/profil");
  revalidatePath("/kadro");
  revalidatePath("/istatistik");
}

/* ============================================================================
 * Invite & Signups
 * ============================================================================ */

export async function toggleSignupsAction(
  enabled: boolean
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("groups")
      .update({ signups_enabled: enabled })
      .eq("id", ctx.group!.id);

    if (error) return { ok: false, error: error.message };

    revalidateGroupRoutes();
    return {
      ok: true,
      message: enabled
        ? "Gruba yeni üye alımı açıldı."
        : "Gruba yeni üye alımı kapatıldı.",
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Ayar güncellenemedi.",
    };
  }
}

export async function regenerateInviteCodeAction(): Promise<
  GroupActionResult<{ inviteCode: string }>
> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_regenerate_invite_code", {
      p_group_id: ctx.group!.id,
    });

    if (error || !data) {
      return {
        ok: false,
        error: error?.message ?? "Davet kodu yenilenemedi.",
      };
    }

    revalidateGroupRoutes();
    return {
      ok: true,
      message: "Davet kodu yenilendi. Eski bağlantı artık geçersiz.",
      data: { inviteCode: data },
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Davet kodu yenilenemedi.",
    };
  }
}

/* ============================================================================
 * Members, Roles & Guests
 * ============================================================================ */

export async function setMemberRoleAction(
  memberId: string,
  role: MemberRole
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  if (!ctx.isOwner) {
    return {
      ok: false,
      error: "Rol değişikliği yalnızca Grup Kurucusu tarafından yapılabilir.",
    };
  }

  try {
    const supabase = await createClient();
    const { error } = await supabase.rpc("rpc_set_member_role", {
      p_member_id: memberId,
      p_role: role,
    });

    if (error) return { ok: false, error: error.message };

    revalidateGroupRoutes();
    const label =
      role === "owner"
        ? "Kurucu yetkisi devredildi."
        : role === "admin"
          ? "Üye Yönetici olarak atandı."
          : "Yönetici yetkisi kaldırıldı.";

    return { ok: true, message: label };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Rol güncellenemedi.",
    };
  }
}

const createGuestSchema = z.object({
  guest_name: z
    .string()
    .trim()
    .min(2, "Misafir adı en az 2 karakter olmalıdır.")
    .max(50, "Misafir adı en fazla 50 karakter olabilir."),
  guest_position: z.enum(["KL", "DEF", "ORT", "FOR"]),
});

export async function createGuestAction(
  input: z.infer<typeof createGuestSchema>
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  const parsed = createGuestSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Misafir bilgilerini kontrol et.",
    };
  }

  try {
    const supabase = await createClient();
    const { error } = await supabase.from("group_members").insert({
      group_id: ctx.group!.id,
      user_id: null,
      is_guest: true,
      guest_name: parsed.data.guest_name,
      guest_position: parsed.data.guest_position,
      role: "member",
    });

    if (error) return { ok: false, error: error.message };

    revalidateGroupRoutes();
    return {
      ok: true,
      message: `${parsed.data.guest_name} misafir oyuncu olarak eklendi.`,
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Misafir eklenemedi.",
    };
  }
}

export async function deleteGuestAction(
  guestMemberId: string
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("group_members")
      .delete()
      .eq("id", guestMemberId)
      .eq("group_id", ctx.group!.id)
      .eq("is_guest", true);

    if (error) return { ok: false, error: error.message };

    revalidateGroupRoutes();
    return { ok: true, message: "Misafir oyuncu silindi." };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Misafir silinemedi.",
    };
  }
}

export async function mergeGuestAction(
  guestMemberId: string,
  targetMemberId: string
): Promise<GroupActionResult<MergeGuestResult>> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };

  if (!guestMemberId || !targetMemberId || guestMemberId === targetMemberId) {
    return { ok: false, error: "Birleştirilecek geçerli bir üye seç." };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_merge_guest", {
      p_guest_member_id: guestMemberId,
      p_target_member_id: targetMemberId,
    });

    if (error) return { ok: false, error: error.message };

    const result = data as unknown as MergeGuestResult;
    revalidateGroupRoutes();

    return {
      ok: true,
      message: `Misafir geçmişi birleştirildi (${result.registrations_moved} maç, ${result.goals_moved} gol, ${result.ratings_moved} oy aktarıldı).`,
      data: result,
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Birleştirme başarısız oldu.",
    };
  }
}

/* ============================================================================
 * Group Name & Settings Defaults
 * ============================================================================ */

const groupSettingsSchema = z.object({
  groupName: z
    .string()
    .trim()
    .min(2, "Grup adı en az 2 karakter olmalıdır.")
    .max(48, "Grup adı en fazla 48 karakter olabilir."),
  players_per_side: z.number().int().min(3).max(15),
  default_day: z.number().int().min(0).max(6),
  default_time: z
    .string()
    .regex(/^\d{2}:\d{2}$/, "Saat formatı SS:DD olmalıdır."),
  default_venue_id: z.string().uuid().nullable(),
  late_cancel_hours: z.number().min(0).max(72),
  lock_cancel_inside_threshold: z.boolean(),
  voting_reveal_hours: z.number().int().min(1).max(168),
  team_a_name: z.string().trim().min(1, "Takım A adı boş olamaz.").max(24),
  team_a_color: z.string().trim().min(4).max(20),
  team_b_name: z.string().trim().min(1, "Takım B adı boş olamaz.").max(24),
  team_b_color: z.string().trim().min(4).max(20),
  mvp_weights: z.object({
    rating: z.number().min(0).max(10),
    goal: z.number().min(0).max(10),
    assist: z.number().min(0).max(10),
    win: z.number().min(0).max(10),
    mvp_vote_share: z.number().min(0).max(10),
  }),
  feature_toggles: z.object({
    voting: z.boolean(),
    assists: z.boolean(),
    attribute_cards: z.boolean(),
    reliability: z.boolean(),
  }),
});

export type UpdateGroupSettingsInput = z.infer<typeof groupSettingsSchema>;

export async function updateGroupSettingsAction(
  input: UpdateGroupSettingsInput
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  const parsed = groupSettingsSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Grup ayarlarını kontrol et.",
    };
  }

  const { groupName, ...nextSettings } = parsed.data;
  const settingsPayload: GroupSettings = nextSettings;

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("groups")
      .update({
        name: groupName,
        settings: settingsPayload as unknown as Json,
      })
      .eq("id", ctx.group!.id);

    if (error) return { ok: false, error: error.message };

    revalidateGroupRoutes();
    return { ok: true, message: "Grup varsayılanları kaydedildi." };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Ayarlar kaydedilemedi.",
    };
  }
}

export async function setDefaultVenueAction(
  venueId: string | null
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  const currentSettings = parseGroupSettings(ctx.group!.settings);
  const updated: GroupSettings = {
    ...currentSettings,
    default_venue_id: venueId,
  };

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("groups")
      .update({ settings: updated as unknown as Json })
      .eq("id", ctx.group!.id);

    if (error) return { ok: false, error: error.message };

    revalidateGroupRoutes();
    return {
      ok: true,
      message: venueId
        ? "Varsayılan halı saha güncellendi."
        : "Varsayılan saha seçimi kaldırıldı.",
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Varsayılan saha güncellenemedi.",
    };
  }
}

/* ============================================================================
 * Venues CRUD
 * ============================================================================ */

const venueSchema = z.object({
  id: z.string().uuid().optional(),
  name: z
    .string()
    .trim()
    .min(2, "Saha adı en az 2 karakter olmalıdır.")
    .max(80, "Saha adı en fazla 80 karakter olabilir."),
  maps_url: z
    .string()
    .trim()
    .refine(
      (v) => v === "" || /^https?:\/\/[^\s/$.?#].[^\s]*$/i.test(v),
      "Harita bağlantısı geçerli bir http/https adresi olmalıdır."
    )
    .optional(),
  notes: z.string().trim().max(240, "Notlar en fazla 240 karakter olabilir.").optional(),
});

export async function upsertVenueAction(
  input: z.infer<typeof venueSchema>
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  const parsed = venueSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Saha bilgilerini kontrol et.",
    };
  }

  const payload = {
    name: parsed.data.name,
    maps_url:
      parsed.data.maps_url && parsed.data.maps_url !== ""
        ? parsed.data.maps_url
        : null,
    notes:
      parsed.data.notes && parsed.data.notes !== "" ? parsed.data.notes : null,
  };

  try {
    const supabase = await createClient();
    if (parsed.data.id) {
      const { error } = await supabase
        .from("venues")
        .update(payload)
        .eq("id", parsed.data.id)
        .eq("group_id", ctx.group!.id);

      if (error) return { ok: false, error: error.message };
      revalidateGroupRoutes();
      return { ok: true, message: "Saha bilgileri güncellendi." };
    }

    const { error } = await supabase.from("venues").insert({
      group_id: ctx.group!.id,
      ...payload,
    });

    if (error) return { ok: false, error: error.message };
    revalidateGroupRoutes();
    return { ok: true, message: `${payload.name} kaydedildi.` };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Saha kaydedilemedi.",
    };
  }
}

export async function deleteVenueAction(
  venueId: string
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("venues")
      .delete()
      .eq("id", venueId)
      .eq("group_id", ctx.group!.id);

    if (error) return { ok: false, error: error.message };

    // If this was the default venue, clear it in group settings
    const currentSettings = parseGroupSettings(ctx.group!.settings);
    if (currentSettings.default_venue_id === venueId) {
      await supabase
        .from("groups")
        .update({
          settings: {
            ...currentSettings,
            default_venue_id: null,
          } as unknown as Json,
        })
        .eq("id", ctx.group!.id);
    }

    revalidateGroupRoutes();
    return { ok: true, message: "Saha silindi." };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Saha silinemedi.",
    };
  }
}

/* ============================================================================
 * Seasons CRUD
 * ============================================================================ */

const seasonSchema = z
  .object({
    id: z.string().uuid().optional(),
    name: z
      .string()
      .trim()
      .min(2, "Sezon adı en az 2 karakter olmalıdır.")
      .max(60, "Sezon adı en fazla 60 karakter olabilir."),
    start_date: z
      .string()
      .regex(/^\d{4}-\d{2}-\d{2}$/, "Başlangıç tarihi geçerli olmalıdır."),
    end_date: z
      .string()
      .refine(
        (v) => v === "" || /^\d{4}-\d{2}-\d{2}$/.test(v),
        "Bitiş tarihi geçerli olmalıdır."
      )
      .optional(),
    is_active: z.boolean(),
  })
  .refine(
    (d) => !d.end_date || d.end_date === "" || d.end_date >= d.start_date,
    { message: "Bitiş tarihi başlangıç tarihinden önce olamaz." }
  );

export async function upsertSeasonAction(
  input: z.infer<typeof seasonSchema>
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  const parsed = seasonSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Sezon bilgilerini kontrol et.",
    };
  }

  const payload = {
    name: parsed.data.name,
    start_date: parsed.data.start_date,
    end_date:
      parsed.data.end_date && parsed.data.end_date !== ""
        ? parsed.data.end_date
        : null,
    is_active: parsed.data.is_active,
  };

  try {
    const supabase = await createClient();
    if (parsed.data.id) {
      const { error } = await supabase
        .from("seasons")
        .update(payload)
        .eq("id", parsed.data.id)
        .eq("group_id", ctx.group!.id);

      if (error) return { ok: false, error: error.message };
      revalidateGroupRoutes();
      return { ok: true, message: "Sezon güncellendi." };
    }

    const { error } = await supabase.from("seasons").insert({
      group_id: ctx.group!.id,
      ...payload,
    });

    if (error) return { ok: false, error: error.message };
    revalidateGroupRoutes();
    return { ok: true, message: `${payload.name} oluşturuldu.` };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Sezon kaydedilemedi.",
    };
  }
}

export async function setSeasonActiveAction(
  seasonId: string,
  isActive: boolean
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("seasons")
      .update({ is_active: isActive })
      .eq("id", seasonId)
      .eq("group_id", ctx.group!.id);

    if (error) return { ok: false, error: error.message };
    revalidateGroupRoutes();
    return {
      ok: true,
      message: isActive
        ? "Sezon aktif olarak ayarlandı."
        : "Sezon pasife alındı.",
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Sezon durumu değiştirilemedi.",
    };
  }
}

export async function deleteSeasonAction(
  seasonId: string
): Promise<GroupActionResult> {
  const guard = await requireAdminContext();
  if (!guard.ok) return { ok: false, error: guard.error };
  const { ctx } = guard;

  try {
    const supabase = await createClient();
    const { error } = await supabase
      .from("seasons")
      .delete()
      .eq("id", seasonId)
      .eq("group_id", ctx.group!.id);

    if (error) return { ok: false, error: error.message };
    revalidateGroupRoutes();
    return { ok: true, message: "Sezon silindi." };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : "Sezon silinemedi.",
    };
  }
}
