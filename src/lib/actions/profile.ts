"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";

const positionEnum = z.enum(["KL", "DEF", "ORT", "FOR"]);
const footEnum = z.enum(["Sağ", "Sol", "İkisi"]);

const updateProfileSchema = z.object({
  display_name: z
    .string()
    .trim()
    .min(2, "Ad soyad en az 2 karakter olmalıdır.")
    .max(50, "Ad soyad en fazla 50 karakter olabilir."),
  username: z
    .string()
    .trim()
    .toLowerCase()
    .refine(
      (v) => v === "" || /^[a-z0-9._-]{3,32}$/.test(v),
      "Kullanıcı adı 3-32 karakter olmalı; yalnızca küçük harf, rakam, nokta, tire ve alt çizgi içerebilir."
    ),
  shirt_number: z
    .union([z.number().int().min(1).max(99), z.null()])
    .optional(),
  primary_position: positionEnum,
  secondary_position: z.union([positionEnum, z.null()]).optional(),
  dominant_foot: footEnum,
  avatar_url: z
    .string()
    .trim()
    .refine(
      (v) =>
        v === "" ||
        /^https?:\/\/[^\s/$.?#].[^\s]*$/i.test(v),
      "Profil görseli geçerli bir http/https bağlantısı olmalıdır."
    )
    .optional(),
});

export type UpdateProfileInput = z.infer<typeof updateProfileSchema>;

export type ProfileActionResult =
  | { ok: true; message: string }
  | { ok: false; error: string };

export async function updateProfileAction(
  input: UpdateProfileInput
): Promise<ProfileActionResult> {
  const parsed = updateProfileSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Profil bilgilerini kontrol et.",
    };
  }

  const data = parsed.data;
  const secondary =
    data.secondary_position && data.secondary_position !== data.primary_position
      ? data.secondary_position
      : null;

  try {
    const supabase = await createClient();
    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();

    if (authError || !user) {
      return { ok: false, error: "Oturumun kapalı görünüyor. Tekrar giriş yap." };
    }

    const { error } = await supabase
      .from("profiles")
      .update({
        display_name: data.display_name,
        username: data.username === "" ? null : data.username,
        shirt_number: data.shirt_number ?? null,
        primary_position: data.primary_position,
        secondary_position: secondary,
        dominant_foot: data.dominant_foot,
        avatar_url: data.avatar_url && data.avatar_url !== "" ? data.avatar_url : null,
      })
      .eq("id", user.id);

    if (error) {
      if (
        error.code === "23505" ||
        error.message.toLowerCase().includes("username")
      ) {
        return {
          ok: false,
          error: "Bu kullanıcı adı başka bir oyuncu tarafından kullanılıyor.",
        };
      }
      return { ok: false, error: error.message };
    }

    revalidatePath("/", "layout");
    revalidatePath("/profil");
    revalidatePath("/kadro");

    return { ok: true, message: "Profil bilgilerin güncellendi." };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? err.message
          : "Profil kaydedilirken bir hata oluştu.",
    };
  }
}
