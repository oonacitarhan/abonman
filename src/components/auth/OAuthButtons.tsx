"use client";

import * as React from "react";
import { toast } from "sonner";
import { createClient } from "@/lib/supabase/client";
import { Button } from "@/components/ui";

const INVITE_COOKIE_NAME = "abonman_invite_code";
const APPLE_AUTH_ENABLED = process.env.NEXT_PUBLIC_ENABLE_APPLE_AUTH === "true";

function GoogleMark() {
  return (
    <svg viewBox="0 0 24 24" className="h-4.5 w-4.5 shrink-0" aria-hidden="true">
      <path
        fill="#EA4335"
        d="M12 5.04c1.66 0 3.15.57 4.32 1.69l3.24-3.24C17.6 1.66 15.04.6 12 .6 7.39.6 3.4 3.25 1.46 7.11l3.77 2.93C6.13 7.18 8.82 5.04 12 5.04Z"
      />
      <path
        fill="#4285F4"
        d="M23.49 12.27c0-.82-.07-1.61-.21-2.37H12v4.49h6.44c-.28 1.49-1.12 2.75-2.38 3.6l3.67 2.85c2.15-1.98 3.76-4.9 3.76-8.57Z"
      />
      <path
        fill="#FBBC05"
        d="M5.23 14.96A6.89 6.89 0 0 1 4.86 12c0-1.03.18-2.02.37-2.96L1.46 6.11A11.37 11.37 0 0 0 .6 12c0 1.85.44 3.6 1.22 5.14l3.41-2.18Z"
      />
      <path
        fill="#34A853"
        d="M12 23.4c3.04 0 5.59-1.01 7.45-2.73l-3.67-2.85c-1.01.68-2.31 1.09-3.78 1.09-3.18 0-5.87-2.14-6.77-5.04l-3.77 2.93C3.4 20.75 7.39 23.4 12 23.4Z"
      />
    </svg>
  );
}

function AppleMark() {
  return (
    <svg viewBox="0 0 24 24" className="h-4.5 w-4.5 shrink-0 fill-current" aria-hidden="true">
      <path d="M16.37 12.63c-.02-2.04 1.66-3.03 1.74-3.08-.95-1.39-2.43-1.58-2.95-1.6-1.24-.13-2.45.74-3.08.74-.64 0-1.62-.72-2.66-.7-1.36.02-2.63.8-3.33 2.02-1.43 2.48-.36 6.14 1.02 8.15.68.98 1.48 2.09 2.54 2.05 1.02-.04 1.41-.66 2.65-.66 1.24 0 1.59.66 2.67.64 1.1-.02 1.8-.99 2.47-1.98.78-1.14 1.1-2.25 1.12-2.31-.02-.01-2.17-.83-2.19-3.27ZM14.33 6.6c.56-.69.95-1.63.84-2.58-.81.03-1.81.54-2.39 1.22-.52.6-.98 1.57-.86 2.49.91.07 1.84-.46 2.41-1.13Z" />
    </svg>
  );
}

export interface OAuthButtonsProps {
  inviteCode?: string | null;
  nextPath?: string | null;
  mode?: "login" | "signup" | "invite";
  disabled?: boolean;
}

export function OAuthButtons({
  inviteCode,
  nextPath,
  mode = "login",
  disabled = false,
}: OAuthButtonsProps) {
  const [loadingProvider, setLoadingProvider] = React.useState<
    "google" | "apple" | null
  >(null);

  const handleOAuth = async (provider: "google" | "apple") => {
    setLoadingProvider(provider);
    try {
      const cleanCode = inviteCode?.trim().toUpperCase();
      if (cleanCode) {
        document.cookie = `${INVITE_COOKIE_NAME}=${encodeURIComponent(cleanCode)}; Path=/; Max-Age=1800; SameSite=Lax`;
      }

      const supabase = createClient();
      const callbackUrl = new URL("/auth/callback", window.location.origin);
      if (cleanCode) {
        callbackUrl.searchParams.set("davet", cleanCode);
      }
      if (nextPath && nextPath.startsWith("/") && !nextPath.startsWith("//")) {
        callbackUrl.searchParams.set("next", nextPath);
      }

      const { error } = await supabase.auth.signInWithOAuth({
        provider,
        options: {
          redirectTo: callbackUrl.toString(),
        },
      });

      if (error) {
        toast.error(error.message || "Sosyal giriş başlatılamadı.");
        setLoadingProvider(null);
      }
    } catch {
      toast.error("Bağlantı kurulamadı. Ortam ayarlarını kontrol et.");
      setLoadingProvider(null);
    }
  };

  const googleLabel =
    mode === "invite"
      ? "Google ile Gruba Katıl"
      : mode === "signup"
        ? "Google ile Devam Et"
        : "Google ile Giriş Yap";

  const appleLabel =
    mode === "invite"
      ? "Apple ile Gruba Katıl"
      : mode === "signup"
        ? "Apple ile Devam Et"
        : "Apple ile Giriş Yap";

  return (
    <div className="space-y-2.5">
      <Button
        type="button"
        variant="secondary"
        fullWidth
        disabled={disabled || loadingProvider !== null}
        loading={loadingProvider === "google"}
        loadingText="Yönlendiriliyor..."
        onClick={() => handleOAuth("google")}
      >
        <GoogleMark />
        <span>{googleLabel}</span>
      </Button>

      {APPLE_AUTH_ENABLED && (
        <Button
          type="button"
          variant="secondary"
          fullWidth
          disabled={disabled || loadingProvider !== null}
          loading={loadingProvider === "apple"}
          loadingText="Yönlendiriliyor..."
          onClick={() => handleOAuth("apple")}
        >
          <AppleMark />
          <span>{appleLabel}</span>
        </Button>
      )}
    </div>
  );
}
