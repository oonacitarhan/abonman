"use server";

import { revalidatePath } from "next/cache";
import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { createClient } from "@/lib/supabase/server";
import type {
  BootstrapOrJoinResult,
  GroupStatusResult,
} from "@/lib/supabase/database.types";

const INVITE_COOKIE_NAME = "abonman_invite_code";

export type AuthActionResult =
  | {
      ok: true;
      redirectTo?: string;
      needsEmailVerification?: boolean;
      email?: string;
      message?: string;
      bootstrapStatus?: BootstrapOrJoinResult["status"];
    }
  | {
      ok: false;
      error: string;
    };

function sanitizeNextPath(next?: string | null): string {
  if (!next) return "/";
  const trimmed = next.trim();
  if (!trimmed.startsWith("/") || trimmed.startsWith("//")) return "/";
  return trimmed;
}

async function getAppOrigin(): Promise<string> {
  try {
    const hdrs = await headers();
    const originHeader = hdrs.get("origin");
    if (originHeader && /^https?:\/\//i.test(originHeader)) {
      return originHeader.replace(/\/$/, "");
    }
    const forwardedHost = hdrs.get("x-forwarded-host") ?? hdrs.get("host");
    if (forwardedHost) {
      const proto =
        hdrs.get("x-forwarded-proto") ??
        (forwardedHost.startsWith("localhost") ||
        forwardedHost.startsWith("127.0.0.1")
          ? "http"
          : "https");
      return `${proto}://${forwardedHost}`.replace(/\/$/, "");
    }
  } catch {
    // Fall back to environment configuration when headers() is unavailable
  }

  const configured = process.env.NEXT_PUBLIC_APP_URL?.trim();
  if (configured) return configured.replace(/\/$/, "");

  const vercelUrl = process.env.VERCEL_URL?.trim();
  if (vercelUrl) {
    return (
      vercelUrl.startsWith("http") ? vercelUrl : `https://${vercelUrl}`
    ).replace(/\/$/, "");
  }

  return "http://localhost:3000";
}

function mapAuthErrorToTurkish(message: string): string {
  const lower = message.toLowerCase();
  if (lower.includes("invalid login credentials")) {
    return "Kullanıcı adı, e-posta veya şifre hatalı.";
  }
  if (lower.includes("email not confirmed")) {
    return "E-posta adresin henüz doğrulanmamış. Gelen kutunu kontrol et.";
  }
  if (lower.includes("user already registered")) {
    return "Bu e-posta adresi ile zaten bir hesap bulunuyor. Giriş yapmayı dene.";
  }
  if (lower.includes("password should be at least")) {
    return "Şifre en az 6 karakter olmalıdır.";
  }
  if (lower.includes("rate limit") || lower.includes("too many requests")) {
    return "Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar dene.";
  }
  if (lower.includes("signup is disabled")) {
    return "E-posta ile kayıt şu an sistemde kapalı.";
  }
  return message;
}

const loginSchema = z.object({
  identifier: z
    .string()
    .trim()
    .min(2, "Kullanıcı adı veya e-posta adresini gir."),
  password: z.string().min(1, "Şifreni gir."),
  next: z.string().optional(),
  inviteCode: z.string().optional(),
});

const signUpSchema = z.object({
  displayName: z
    .string()
    .trim()
    .min(2, "Ad soyad en az 2 karakter olmalıdır.")
    .max(50, "Ad soyad en fazla 50 karakter olabilir."),
  username: z
    .string()
    .trim()
    .toLowerCase()
    .refine(
      (val) => val === "" || /^[a-z0-9._-]{3,32}$/.test(val),
      "Kullanıcı adı 3-32 karakter olmalı; sadece küçük harf, rakam, nokta, tire ve alt çizgi kullanılabilir."
    )
    .optional(),
  email: z.string().trim().email("Geçerli bir e-posta adresi gir."),
  password: z
    .string()
    .min(6, "Şifre en az 6 karakter olmalıdır.")
    .max(128, "Şifre en fazla 128 karakter olabilir."),
  inviteCode: z.string().trim().optional(),
});

export async function checkGroupStatus(
  inviteCode?: string | null
): Promise<GroupStatusResult | null> {
  if (
    !process.env.NEXT_PUBLIC_SUPABASE_URL ||
    !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  ) {
    return null;
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("rpc_check_group_status", {
      p_invite_code: inviteCode?.trim() || null,
    });
    if (error || !data) return null;
    return data as unknown as GroupStatusResult;
  } catch {
    return null;
  }
}

export async function loginWithPasswordAction(
  input: z.infer<typeof loginSchema>
): Promise<AuthActionResult> {
  const parsed = loginSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Bilgileri kontrol et.",
    };
  }

  try {
    const supabase = await createClient();
    const rawIdentifier = parsed.data.identifier.trim().toLowerCase();

    let resolvedEmail = rawIdentifier;
    if (!rawIdentifier.includes("@")) {
      const { data: emailFromRpc, error: rpcError } = await supabase.rpc(
        "rpc_resolve_login_email",
        { p_identifier: rawIdentifier }
      );

      if (rpcError || !emailFromRpc) {
        return {
          ok: false,
          error: "Kullanıcı adı, e-posta veya şifre hatalı.",
        };
      }
      resolvedEmail = emailFromRpc;
    }

    const { error: signInError } = await supabase.auth.signInWithPassword({
      email: resolvedEmail,
      password: parsed.data.password,
    });

    if (signInError) {
      return {
        ok: false,
        error: mapAuthErrorToTurkish(signInError.message),
      };
    }

    // If an invite code was provided (or saved in cookie), complete group join cleanly
    const cookieStore = await cookies();
    const inviteCode =
      parsed.data.inviteCode?.trim() ||
      cookieStore.get(INVITE_COOKIE_NAME)?.value?.trim() ||
      null;

    if (inviteCode) {
      await supabase.rpc("rpc_bootstrap_or_join_group", {
        p_invite_code: inviteCode,
      });
      try {
        cookieStore.delete(INVITE_COOKIE_NAME);
      } catch {
        // Ignore cookie delete failures
      }
    }

    revalidatePath("/", "layout");
    return {
      ok: true,
      redirectTo: sanitizeNextPath(parsed.data.next),
    };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? mapAuthErrorToTurkish(err.message)
          : "Giriş yapılırken beklenmeyen bir hata oluştu.",
    };
  }
}

export async function signUpWithPasswordAction(
  input: z.infer<typeof signUpSchema>
): Promise<AuthActionResult> {
  const parsed = signUpSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      error: parsed.error.issues[0]?.message ?? "Form bilgilerini kontrol et.",
    };
  }

  try {
    const supabase = await createClient();
    const inviteCode = parsed.data.inviteCode?.trim().toUpperCase() || null;

    // Pre-check group bootstrap / invite validity before creating an auth user
    const status = await checkGroupStatus(inviteCode);
    if (status && !status.requires_bootstrap) {
      if (!inviteCode) {
        return {
          ok: false,
          error:
            "Gruba katılmak için yöneticiden aldığın davet kodu veya davet bağlantısı gerekiyor.",
        };
      }
      if (status.invite_valid === false) {
        return {
          ok: false,
          error: "Girilen davet kodu geçersiz. Bağlantıyı kontrol et.",
        };
      }
      if (!status.signups_enabled) {
        return {
          ok: false,
          error: "Üye alımı şu an yönetici tarafından kapatıldı.",
        };
      }
    }

    const cleanUsername = parsed.data.username?.trim() || undefined;
    const appOrigin = await getAppOrigin();
    const callbackUrl = new URL("/auth/callback", appOrigin);
    if (inviteCode) {
      callbackUrl.searchParams.set("davet", inviteCode);
    }

    const { data, error: signUpError } = await supabase.auth.signUp({
      email: parsed.data.email,
      password: parsed.data.password,
      options: {
        emailRedirectTo: callbackUrl.toString(),
        data: {
          display_name: parsed.data.displayName,
          ...(cleanUsername ? { username: cleanUsername } : {}),
        },
      },
    });

    if (signUpError) {
      return {
        ok: false,
        error: mapAuthErrorToTurkish(signUpError.message),
      };
    }

    // Supabase returns an obfuscated user with empty identities array when email is already registered
    if (
      !data.session &&
      data.user &&
      Array.isArray(data.user.identities) &&
      data.user.identities.length === 0
    ) {
      return {
        ok: false,
        error:
          "Bu e-posta adresi ile zaten bir hesap bulunuyor. Giriş yapmayı dene.",
      };
    }

    // If email verification is enabled and no session was returned yet
    if (!data.session) {
      return {
        ok: true,
        needsEmailVerification: true,
        email: parsed.data.email,
        message:
          "Doğrulama bağlantısı e-posta adresine gönderildi. Bağlantıya tıklayınca gruba otomatik katılacaksın.",
      };
    }

    // Immediately bootstrap first Owner or join via invite code
    const { data: joinData, error: joinError } = await supabase.rpc(
      "rpc_bootstrap_or_join_group",
      {
        p_invite_code: inviteCode,
        p_display_name: parsed.data.displayName,
        p_username: cleanUsername ?? null,
      }
    );

    if (joinError) {
      return {
        ok: false,
        error: joinError.message,
      };
    }

    try {
      const cookieStore = await cookies();
      cookieStore.delete(INVITE_COOKIE_NAME);
    } catch {
      // Ignore cookie delete errors
    }

    const result = joinData as unknown as BootstrapOrJoinResult | null;
    revalidatePath("/", "layout");

    return {
      ok: true,
      bootstrapStatus: result?.status,
      redirectTo: "/",
    };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? mapAuthErrorToTurkish(err.message)
          : "Kayıt tamamlanırken bir hata oluştu.",
    };
  }
}

export async function joinGroupWithCodeAction(input: {
  inviteCode?: string | null;
  displayName?: string | null;
  username?: string | null;
}): Promise<AuthActionResult> {
  try {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (!user) {
      return { ok: false, error: "Devam etmek için önce giriş yapmalısın." };
    }

    const cleanCode = input.inviteCode?.trim().toUpperCase() || null;
    const { data, error } = await supabase.rpc("rpc_bootstrap_or_join_group", {
      p_invite_code: cleanCode,
      p_display_name: input.displayName?.trim() || null,
      p_username: input.username?.trim().toLowerCase() || null,
    });

    if (error) {
      return { ok: false, error: error.message };
    }

    try {
      const cookieStore = await cookies();
      cookieStore.delete(INVITE_COOKIE_NAME);
    } catch {
      // Ignore
    }

    const result = data as unknown as BootstrapOrJoinResult | null;
    revalidatePath("/", "layout");

    return {
      ok: true,
      bootstrapStatus: result?.status,
      redirectTo: "/",
      message:
        result?.status === "bootstrapped_owner"
          ? "Grup kuruldu ve Kurucu olarak eklendin."
          : result?.status === "already_member"
            ? "Zaten grubun bir üyesisin."
            : `${result?.group_name ?? "Gruba"} katıldın.`,
    };
  } catch (err) {
    return {
      ok: false,
      error:
        err instanceof Error
          ? err.message
          : "Gruba katılırken bir hata oluştu.",
    };
  }
}

export async function signOutAction(): Promise<never> {
  try {
    const supabase = await createClient();
    await supabase.auth.signOut();
  } catch {
    // Proceed to redirect even if signOut fails
  }
  revalidatePath("/", "layout");
  redirect("/giris");
}
