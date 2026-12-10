"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Eye, EyeOff, Lock, User } from "lucide-react";
import { toast } from "sonner";
import { loginWithPasswordAction } from "@/lib/actions/auth";
import { Button, Input } from "@/components/ui";
import { OAuthButtons } from "@/components/auth/OAuthButtons";

export interface LoginFormProps {
  nextPath?: string | null;
  inviteCode?: string | null;
  initialError?: string | null;
  requiresBootstrap?: boolean;
  groupName?: string | null;
}

export function LoginForm({
  nextPath,
  inviteCode,
  initialError,
  requiresBootstrap = false,
  groupName,
}: LoginFormProps) {
  const router = useRouter();
  const [identifier, setIdentifier] = React.useState("");
  const [password, setPassword] = React.useState("");
  const [showPassword, setShowPassword] = React.useState(false);
  const [error, setError] = React.useState<string | null>(initialError ?? null);
  const [isPending, setIsPending] = React.useState(false);

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setError(null);
    setIsPending(true);

    const result = await loginWithPasswordAction({
      identifier,
      password,
      next: nextPath ?? undefined,
      inviteCode: inviteCode ?? undefined,
    });

    if (!result.ok) {
      setError(result.error);
      setIsPending(false);
      return;
    }

    toast.success("Giriş yapıldı.");
    router.push(result.redirectTo ?? "/");
    router.refresh();
  };

  const registerHref = inviteCode
    ? `/kayit?davet=${encodeURIComponent(inviteCode)}`
    : "/kayit";

  return (
    <div className="rounded-card border border-hairline bg-surface p-6 sm:p-7">
      <div className="space-y-1.5">
        <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink">
          {groupName ? `${groupName} Giriş` : "Giriş Yap"}
        </h1>
        <p className="text-sm leading-relaxed text-ink-secondary">
          Kullanıcı adın, e-posta adresin veya Google hesabınla haftalık kadroya
          ulaş.
        </p>
      </div>

      {requiresBootstrap && (
        <div className="-mx-6 sm:-mx-7 mt-5 border-y border-accent-border bg-accent-subtle px-6 sm:px-7 py-3.5 text-sm text-ink">
          <p className="font-medium text-accent">Henüz grup kurulmadı</p>
          <p className="mt-0.5 text-xs leading-relaxed text-ink-secondary">
            İlk kullanıcı hesabını oluşturarak grubu başlatabilir ve Kurucu
            yetkisini alabilirsin.
          </p>
          <Link
            href="/kayit"
            className="mt-2 inline-block text-xs font-semibold text-accent underline"
          >
            Kurucu Hesabı Oluştur
          </Link>
        </div>
      )}

      {error && (
        <div
          role="alert"
          className="-mx-6 sm:-mx-7 mt-5 border-y border-danger-border bg-danger-subtle px-6 sm:px-7 py-3 text-sm text-danger"
        >
          {error}
        </div>
      )}

      <div className="mt-5">
        <OAuthButtons
          inviteCode={inviteCode}
          nextPath={nextPath}
          mode="login"
          disabled={isPending}
        />
      </div>

      <div className="my-5 flex items-center gap-3 text-xs text-ink-muted">
        <span className="h-px flex-1 bg-hairline" />
        <span>veya şifre ile</span>
        <span className="h-px flex-1 bg-hairline" />
      </div>

      <form onSubmit={handleSubmit} className="space-y-4" noValidate>
        <Input
          label="Kullanıcı adı veya e-posta"
          name="identifier"
          type="text"
          value={identifier}
          onChange={(e) => setIdentifier(e.target.value)}
          placeholder="ornek_oyuncu veya ad@eposta.com"
          autoComplete="username"
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          enterKeyHint="next"
          required
          disabled={isPending}
          leadingIcon={<User className="h-4 w-4" />}
        />

        <Input
          label="Şifre"
          name="password"
          type={showPassword ? "text" : "password"}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          placeholder="••••••••"
          autoComplete="current-password"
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
          loadingText="Giriş yapılıyor..."
        >
          Giriş Yap
        </Button>
      </form>

      <div className="mt-6 border-t border-hairline pt-4 text-center text-sm text-ink-secondary">
        <span>Hesabın yok mu? </span>
        <Link
          href={registerHref}
          className="font-semibold text-accent hover:underline"
        >
          {requiresBootstrap ? "Kurucu Hesabı Oluştur" : "Gruba Katıl"}
        </Link>
      </div>
    </div>
  );
}
