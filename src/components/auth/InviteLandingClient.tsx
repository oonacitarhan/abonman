"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  ArrowRight,
  CheckCircle2,
  ShieldAlert,
  UserPlus,
  XCircle,
} from "lucide-react";
import { toast } from "sonner";
import { joinGroupWithCodeAction } from "@/lib/actions/auth";
import { Badge, Button } from "@/components/ui";
import { OAuthButtons } from "@/components/auth/OAuthButtons";

export interface InviteLandingClientProps {
  code: string;
  groupName: string | null;
  requiresBootstrap: boolean;
  inviteValid: boolean;
  signupsEnabled: boolean;
  isLoggedIn: boolean;
  isAlreadyMember: boolean;
  initialError?: string | null;
}

export function InviteLandingClient({
  code,
  groupName,
  requiresBootstrap,
  inviteValid,
  signupsEnabled,
  isLoggedIn,
  isAlreadyMember,
  initialError,
}: InviteLandingClientProps) {
  const router = useRouter();
  const [error, setError] = React.useState<string | null>(initialError ?? null);
  const [isJoining, setIsJoining] = React.useState(false);

  const handleJoinNow = async () => {
    setError(null);
    setIsJoining(true);
    const result = await joinGroupWithCodeAction({ inviteCode: code });
    if (!result.ok) {
      setError(result.error);
      setIsJoining(false);
      return;
    }

    toast.success(result.message ?? "Gruba katıldın.");
    router.push("/");
    router.refresh();
  };

  // Case 1: User is already a member
  if (isAlreadyMember) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-5 text-center">
        <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-control border border-success-border bg-success-subtle text-success">
          <CheckCircle2 className="h-6 w-6" aria-hidden="true" />
        </div>
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase text-ink">
            {groupName ?? "Abonman"} Üyesisin
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            Zaten grubun aktif bir üyesisin. Yaklaşan maça katılmak için maçlar
            ekranına geçebilirsin.
          </p>
        </div>
        <Link
          href="/"
          className="pressable inline-flex h-11 w-full items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
        >
          <span>Maçlara Git</span>
          <ArrowRight className="h-4 w-4" aria-hidden="true" />
        </Link>
      </div>
    );
  }

  // Case 2: No group bootstrapped yet
  if (requiresBootstrap) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-5">
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase text-ink">
            Grup Kurulumu Hazır
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            Henüz bir grup oluşturulmamış. İlk kurucu hesabını açarak Abonman
            grubunu hemen başlatabilirsin.
          </p>
        </div>
        <Link
          href="/kayit"
          className="pressable inline-flex h-11 w-full items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
        >
          <span>Kurucu Hesabı Oluştur</span>
          <ArrowRight className="h-4 w-4" aria-hidden="true" />
        </Link>
      </div>
    );
  }

  // Case 3: Invalid invite code
  if (!inviteValid) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-5">
        <div className="flex h-11 w-11 items-center justify-center rounded-control border border-danger-border bg-danger-subtle text-danger">
          <XCircle className="h-5 w-5" aria-hidden="true" />
        </div>
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase text-ink">
            Geçersiz Davet Bağlantısı
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            Bu davet kodu bulunamadı veya yönetici tarafından yenilenmiş
            olabilir. WhatsApp grubundaki güncel bağlantıyı isteyebilirsin.
          </p>
        </div>
        <Link
          href="/giris"
          className="pressable inline-flex h-11 w-full items-center justify-center rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong"
        >
          Mevcut Hesapla Giriş Yap
        </Link>
      </div>
    );
  }

  // Case 4: Valid code, but admin closed signups
  if (!signupsEnabled) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-5">
        <div className="flex h-11 w-11 items-center justify-center rounded-control border border-waitlist-border bg-waitlist-subtle text-waitlist">
          <ShieldAlert className="h-5 w-5" aria-hidden="true" />
        </div>
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase text-ink">
            Üye Alımı Kapalı
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            <span className="font-medium text-ink">
              {groupName ?? "Abonman"}
            </span>{" "}
            için üye alımı şu an yönetici tarafından kapatıldı.
          </p>
        </div>
        <Link
          href="/giris"
          className="pressable inline-flex h-11 w-full items-center justify-center rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
        >
          Mevcut Hesabınla Giriş Yap
        </Link>
      </div>
    );
  }

  // Case 5: Valid & open invite
  return (
    <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-5">
      <div className="flex items-start justify-between gap-3">
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink">
            {groupName ?? "Abonman"} Daveti
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            Haftalık halı saha kadrosuna, otomatik yedek sırasına ve sezon
            istatistiklerine katılmak üzeresin.
          </p>
        </div>
        <Badge variant="accent" dot>
          Açık
        </Badge>
      </div>

      {error && (
        <div
          role="alert"
          className="-mx-6 sm:-mx-7 border-y border-danger-border bg-danger-subtle px-6 sm:px-7 py-3 text-sm text-danger"
        >
          {error}
        </div>
      )}

      {isLoggedIn ? (
        <div className="space-y-3">
          <Button
            type="button"
            fullWidth
            size="lg"
            loading={isJoining}
            loadingText="Gruba katılınıyor..."
            onClick={handleJoinNow}
          >
            <UserPlus className="h-4.5 w-4.5" aria-hidden="true" />
            <span>Gruba Katıl</span>
          </Button>
          <p className="text-center text-xs text-ink-muted">
            Oturumun açık; tek dokunuşla üye listesine ekleneceksin.
          </p>
        </div>
      ) : (
        <div className="space-y-3">
          <OAuthButtons inviteCode={code} mode="invite" />

          <Link
            href={`/kayit?davet=${encodeURIComponent(code)}`}
            className="pressable inline-flex h-11 w-full items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
          >
            <span>E-posta ile Kayıt Ol</span>
            <ArrowRight className="h-4 w-4" aria-hidden="true" />
          </Link>

          <div className="pt-2 text-center text-sm text-ink-secondary">
            <span>Zaten hesabın var mı? </span>
            <Link
              href={`/giris?davet=${encodeURIComponent(code)}`}
              className="font-semibold text-accent hover:underline"
            >
              Giriş Yap
            </Link>
          </div>
        </div>
      )}
    </div>
  );
}
