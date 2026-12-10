import { NextResponse, type NextRequest } from "next/server";
import type { EmailOtpType } from "@supabase/supabase-js";
import { createClient } from "@/lib/supabase/server";

const INVITE_COOKIE_NAME = "abonman_invite_code";

const VALID_OTP_TYPES = new Set<EmailOtpType>([
  "signup",
  "invite",
  "magiclink",
  "recovery",
  "email_change",
  "email",
]);

function sanitizeNext(next: string | null): string {
  if (!next) return "/";
  const trimmed = next.trim();
  if (!trimmed.startsWith("/") || trimmed.startsWith("//")) return "/";
  return trimmed;
}

export async function GET(request: NextRequest) {
  const { searchParams, origin } = new URL(request.url);
  const code = searchParams.get("code");
  const tokenHash = searchParams.get("token_hash");
  const rawType = searchParams.get("type");
  const nextPath = sanitizeNext(searchParams.get("next"));
  const inviteFromQuery =
    searchParams.get("davet")?.trim().toUpperCase() || null;
  const inviteFromCookie =
    request.cookies.get(INVITE_COOKIE_NAME)?.value?.trim().toUpperCase() || null;
  const inviteCode = inviteFromQuery || inviteFromCookie;

  const hasPkceCode = Boolean(code);
  const hasTokenHash = Boolean(
    tokenHash && rawType && VALID_OTP_TYPES.has(rawType as EmailOtpType)
  );

  if (!hasPkceCode && !hasTokenHash) {
    const fallbackUrl = new URL("/giris", origin);
    fallbackUrl.searchParams.set(
      "hata",
      "Doğrulama kodu bulunamadı. Tekrar giriş yap."
    );
    return NextResponse.redirect(fallbackUrl);
  }

  try {
    const supabase = await createClient();

    if (hasPkceCode && code) {
      const { error: exchangeError } =
        await supabase.auth.exchangeCodeForSession(code);

      if (exchangeError) {
        const errorUrl = new URL("/giris", origin);
        errorUrl.searchParams.set(
          "hata",
          "Oturum doğrulanamadı veya bağlantının süresi doldu. Tekrar dene."
        );
        return NextResponse.redirect(errorUrl);
      }
    } else if (hasTokenHash && tokenHash && rawType) {
      const { error: otpError } = await supabase.auth.verifyOtp({
        token_hash: tokenHash,
        type: rawType as EmailOtpType,
      });

      if (otpError) {
        const errorUrl = new URL("/giris", origin);
        errorUrl.searchParams.set(
          "hata",
          "E-posta doğrulama bağlantısı geçersiz veya süresi dolmuş. Tekrar dene."
        );
        return NextResponse.redirect(errorUrl);
      }
    }

    // Attempt first-user Owner bootstrap, invite join, or existing member confirmation
    const { error: joinError } = await supabase.rpc(
      "rpc_bootstrap_or_join_group",
      {
        p_invite_code: inviteCode,
      }
    );

    if (joinError) {
      const targetUrl = inviteCode
        ? new URL(`/davet/${encodeURIComponent(inviteCode)}`, origin)
        : new URL("/kayit", origin);
      targetUrl.searchParams.set("hata", joinError.message);
      const res = NextResponse.redirect(targetUrl);
      res.cookies.delete(INVITE_COOKIE_NAME);
      return res;
    }

    const successRes = NextResponse.redirect(new URL(nextPath, origin));
    successRes.cookies.delete(INVITE_COOKIE_NAME);
    return successRes;
  } catch {
    const errorUrl = new URL("/giris", origin);
    errorUrl.searchParams.set(
      "hata",
      "Giriş tamamlanırken beklenmeyen bir hata oluştu."
    );
    return NextResponse.redirect(errorUrl);
  }
}
