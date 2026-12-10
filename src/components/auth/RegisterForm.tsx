"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  AtSign,
  CheckCircle2,
  Eye,
  EyeOff,
  KeyRound,
  Lock,
  Mail,
  ShieldAlert,
  User,
} from "lucide-react";
import { toast } from "sonner";
import {
  joinGroupWithCodeAction,
  signUpWithPasswordAction,
} from "@/lib/actions/auth";
import { Badge, Button, Input } from "@/components/ui";
import { OAuthButtons } from "@/components/auth/OAuthButtons";

export interface RegisterFormProps {
  initialInviteCode?: string | null;
  initialError?: string | null;
  requiresBootstrap: boolean;
  signupsEnabled: boolean;
  inviteValid: boolean | null;
  groupName?: string | null;
  isAuthenticatedWithoutGroup?: boolean;
  defaultDisplayName?: string;
}

export function RegisterForm({
  initialInviteCode,
  initialError,
  requiresBootstrap,
  signupsEnabled,
  inviteValid,
  groupName,
  isAuthenticatedWithoutGroup = false,
  defaultDisplayName = "",
}: RegisterFormProps) {
  const router = useRouter();
  const [displayName, setDisplayName] = React.useState(defaultDisplayName);
  const [username, setUsername] = React.useState("");
  const [email, setEmail] = React.useState("");
  const [password, setPassword] = React.useState("");
  const [inviteCode, setInviteCode] = React.useState(
    initialInviteCode?.toUpperCase() ?? ""
  );
  const [showPassword, setShowPassword] = React.useState(false);
  const [error, setError] = React.useState<string | null>(initialError ?? null);
  const [emailSentTo, setEmailSentTo] = React.useState<string | null>(null);
  const [isPending, setIsPending] = React.useState(false);

  const isBlockedByClosedSignups = !requiresBootstrap && !signupsEnabled;

  const handleJoinLoggedIn = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setIsPending(true);

    const result = await joinGroupWithCodeAction({
      inviteCode: requiresBootstrap ? null : inviteCode,
      displayName: displayName || undefined,
      username: username || undefined,
    });

    if (!result.ok) {
      setError(result.error);
      setIsPending(false);
      return;
    }

    toast.success(result.message ?? "Gruba katıldın.");
    router.push(result.redirectTo ?? "/");
    router.refresh();
  };

  const handleSignUp = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setIsPending(true);

    const result = await signUpWithPasswordAction({
      displayName,
      username: username || undefined,
      email,
      password,
      inviteCode: requiresBootstrap ? undefined : inviteCode,
    });

    if (!result.ok) {
      setError(result.error);
      setIsPending(false);
      return;
    }

    if (result.needsEmailVerification) {
      setEmailSentTo(result.email ?? email);
      setIsPending(false);
      return;
    }

    toast.success(
      result.bootstrapStatus === "bootstrapped_owner"
        ? "Abonman grubu oluşturuldu. Hoş geldin Kurucu!"
        : "Hesabın oluşturuldu ve gruba katıldın."
    );
    router.push(result.redirectTo ?? "/");
    router.refresh();
  };

  if (emailSentTo) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 text-center space-y-4">
        <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-control border border-success-border bg-success-subtle text-success">
          <CheckCircle2 className="h-6 w-6" aria-hidden="true" />
        </div>
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase text-ink">
            E-postanı Doğrula
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            <span className="font-medium text-ink">{emailSentTo}</span> adresine
            doğrulama bağlantısı gönderdik. Bağlantıya tıkladığında gruba
            otomatik katılacaksın.
          </p>
        </div>
        <div className="pt-2">
          <Link
            href="/giris"
            className="pressable inline-flex h-11 w-full items-center justify-center rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong"
          >
            Giriş Ekranına Dön
          </Link>
        </div>
      </div>
    );
  }

  if (isBlockedByClosedSignups) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-4">
        <div className="flex h-11 w-11 items-center justify-center rounded-control border border-waitlist-border bg-waitlist-subtle text-waitlist">
          <ShieldAlert className="h-5 w-5" aria-hidden="true" />
        </div>
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase text-ink">
            Üye Alımı Kapalı
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            {groupName ? `${groupName} grubunda ` : ""}üye alımı şu an yönetici
            tarafından kapatıldı. Zaten üye isen hesabınla giriş yapabilirsin.
          </p>
        </div>
        <div className="pt-2">
          <Link
            href="/giris"
            className="pressable inline-flex h-11 w-full items-center justify-center rounded-control bg-accent px-4 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
          >
            Giriş Yap
          </Link>
        </div>
      </div>
    );
  }

  // Already logged in via Auth (e.g. OAuth without invite code) -> 1-step join/bootstrap
  if (isAuthenticatedWithoutGroup) {
    return (
      <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7 space-y-5">
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink">
            {requiresBootstrap ? "İlk Kurulum — Grubu Başlat" : "Gruba Katıl"}
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            {requiresBootstrap
              ? "Hesabın hazır. Tek dokunuşla grubu kur ve Kurucu yetkisini al."
              : "Hesabınla oturum açtın. Gruba katılmak için yöneticinin paylaştığı davet kodunu gir."}
          </p>
        </div>

        {error && (
          <div
            role="alert"
            className="-mx-6 sm:-mx-7 border-y border-danger-border bg-danger-subtle px-6 sm:px-7 py-3 text-sm text-danger"
          >
            {error}
          </div>
        )}

        <form onSubmit={handleJoinLoggedIn} className="space-y-4" noValidate>
          <Input
            label="Ad Soyad"
            value={displayName}
            onChange={(e) => setDisplayName(e.target.value)}
            placeholder="Ahmet Yılmaz"
            required
            disabled={isPending}
            leadingIcon={<User className="h-4 w-4" />}
          />

          {!requiresBootstrap && (
            <Input
              label="Davet Kodu"
              value={inviteCode}
              onChange={(e) => setInviteCode(e.target.value.toUpperCase())}
              placeholder="A1B2C3D4"
              autoCapitalize="characters"
              autoCorrect="off"
              spellCheck={false}
              required
              disabled={isPending}
              leadingIcon={<KeyRound className="h-4 w-4" />}
            />
          )}

          <Button
            type="submit"
            fullWidth
            loading={isPending}
            loadingText={requiresBootstrap ? "Kuruluyor..." : "Katılınıyor..."}
          >
            {requiresBootstrap ? "Grubu Kur ve Başla" : "Gruba Katıl"}
          </Button>
        </form>
      </div>
    );
  }

  return (
    <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7">
      <div className="flex items-start justify-between gap-3">
        <div className="space-y-1.5">
          <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink">
            {requiresBootstrap
              ? "İlk Kurulum — Kurucu Hesabı"
              : groupName
                ? `${groupName} Kayıt`
                : "Gruba Katıl"}
          </h1>
          <p className="text-sm leading-relaxed text-ink-secondary">
            {requiresBootstrap
              ? "İlk hesap grubu otomatik olarak kurar ve seni Grup Kurucusu yapar."
              : "Halı saha kadrosuna katılmak için hesabını oluştur."}
          </p>
        </div>
        {requiresBootstrap ? (
          <Badge variant="accent">Kurucu</Badge>
        ) : inviteValid ? (
          <Badge variant="success" dot>
            Davet Geçerli
          </Badge>
        ) : null}
      </div>

      {error && (
        <div
          role="alert"
          className="-mx-6 sm:-mx-7 mt-5 border-y border-danger-border bg-danger-subtle px-6 sm:px-7 py-3 text-sm text-danger"
        >
          {error}
        </div>
      )}

      {(requiresBootstrap || inviteCode.trim().length > 0) && (
        <>
          <div className="mt-5">
            <OAuthButtons
              inviteCode={requiresBootstrap ? null : inviteCode}
              mode="signup"
              disabled={isPending}
            />
          </div>

          <div className="my-5 flex items-center gap-3 text-xs text-ink-muted">
            <span className="h-px flex-1 bg-hairline" />
            <span>veya e-posta ile</span>
            <span className="h-px flex-1 bg-hairline" />
          </div>
        </>
      )}

      <form
        onSubmit={handleSignUp}
        className={requiresBootstrap || inviteCode.trim().length > 0 ? "space-y-4" : "mt-5 space-y-4"}
        noValidate
      >
        {!requiresBootstrap && (
          <Input
            label="Davet Kodu"
            name="inviteCode"
            value={inviteCode}
            onChange={(e) => setInviteCode(e.target.value.toUpperCase())}
            placeholder="WhatsApp davet bağlantısındaki kod"
            autoCapitalize="characters"
            autoCorrect="off"
            spellCheck={false}
            required
            disabled={isPending}
            leadingIcon={<KeyRound className="h-4 w-4" />}
            hint="Yöneticinin paylaştığı /davet/KOD bağlantısındaki 8 haneli kod."
          />
        )}

        <Input
          label="Ad Soyad"
          name="displayName"
          value={displayName}
          onChange={(e) => setDisplayName(e.target.value)}
          placeholder="Örn. Mert Kaya"
          autoComplete="name"
          enterKeyHint="next"
          required
          disabled={isPending}
          leadingIcon={<User className="h-4 w-4" />}
        />

        <Input
          label="Kullanıcı Adı (isteğe bağlı)"
          name="username"
          value={username}
          onChange={(e) => setUsername(e.target.value.toLowerCase())}
          placeholder="mertkaya"
          autoComplete="username"
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          enterKeyHint="next"
          disabled={isPending}
          leadingIcon={<AtSign className="h-4 w-4" />}
          hint="E-posta yerine kullanıcı adınla hızlı giriş yapmanı sağlar."
        />

        <Input
          label="E-posta"
          name="email"
          type="email"
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          placeholder="mert@eposta.com"
          autoComplete="email"
          autoCapitalize="none"
          autoCorrect="off"
          enterKeyHint="next"
          required
          disabled={isPending}
          leadingIcon={<Mail className="h-4 w-4" />}
        />

        <Input
          label="Şifre"
          name="password"
          type={showPassword ? "text" : "password"}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          placeholder="En az 6 karakter"
          autoComplete="new-password"
          enterKeyHint="done"
          required
          disabled={isPending}
          leadingIcon={<Lock className="h-4 w-4" />}
          trailingElement={
            <button
              type="button"
              onClick={() => setShowPassword((prev) => !prev)}
              aria-label={showPassword ? "Şifreyi gizle" : "Şifreyi göster"}
              className="flex h-8 w-8 items-center justify-center rounded-control text-ink-muted hover:text-ink"
            >
              {showPassword ? (
                <EyeOff className="h-4 w-4" aria-hidden="true" />
              ) : (
                <Eye className="h-4 w-4" aria-hidden="true" />
              )}
            </button>
          }
        />

        <Button
          type="submit"
          fullWidth
          loading={isPending}
          loadingText="Hesap oluşturuluyor..."
        >
          {requiresBootstrap ? "Kurucu Hesabı Oluştur" : "Kayıt Ol ve Katıl"}
        </Button>
      </form>

      <div className="mt-6 border-t border-hairline pt-4 text-center text-sm text-ink-secondary">
        <span>Zaten hesabın var mı? </span>
        <Link
          href={
            inviteCode
              ? `/giris?davet=${encodeURIComponent(inviteCode)}`
              : "/giris"
          }
          className="font-semibold text-accent hover:underline"
        >
          Giriş Yap
        </Link>
      </div>
    </div>
  );
}
