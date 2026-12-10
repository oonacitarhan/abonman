import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getCurrentContext } from "@/lib/auth/context";
import { checkGroupStatus } from "@/lib/actions/auth";
import { BrandMark } from "@/components/layout/AppShell";
import { ThemeToggle } from "@/components/ui";
import { RegisterForm } from "@/components/auth/RegisterForm";

export const metadata: Metadata = {
  title: "Kayıt Ol",
};

interface RegisterPageProps {
  searchParams: Promise<{
    davet?: string;
    hata?: string;
  }>;
}

export default async function RegisterPage({ searchParams }: RegisterPageProps) {
  const params = await searchParams;
  const inviteCode = params.davet?.trim().toUpperCase() || null;

  const [ctx, status] = await Promise.all([
    getCurrentContext(),
    checkGroupStatus(inviteCode),
  ]);

  if (ctx.user && ctx.member) {
    redirect("/");
  }

  const requiresBootstrap = status?.requires_bootstrap ?? false;
  const signupsEnabled = status?.signups_enabled ?? true;
  const inviteValid = status?.invite_valid ?? null;

  const defaultDisplayName =
    ctx.profile?.display_name ??
    (typeof ctx.user?.user_metadata?.full_name === "string"
      ? ctx.user.user_metadata.full_name
      : "");

  return (
    <div className="min-h-[100dvh] bg-ground text-ink flex flex-col pt-safe pb-safe">
      <header className="mx-auto flex h-16 w-full max-w-md items-center justify-between px-4">
        <Link href="/" className="flex items-center gap-2.5">
          <BrandMark />
          <span className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
            {status?.group?.name ?? "Abonman"}
          </span>
        </Link>
        <ThemeToggle variant="icon" className="h-9 w-9" />
      </header>

      <main className="mx-auto flex w-full max-w-md flex-1 flex-col justify-center px-4 py-6">
        <RegisterForm
          initialInviteCode={inviteCode}
          initialError={params.hata ?? null}
          requiresBootstrap={requiresBootstrap}
          signupsEnabled={signupsEnabled}
          inviteValid={inviteValid}
          groupName={status?.group?.name ?? null}
          isAuthenticatedWithoutGroup={Boolean(ctx.user && !ctx.member)}
          defaultDisplayName={defaultDisplayName}
        />
        <footer className="mt-6 flex items-center justify-center gap-3 text-xs text-ink-muted">
          <Link href="/gizlilik" className="hover:text-ink-secondary underline">
            Gizlilik Politikası
          </Link>
          <span aria-hidden="true">·</span>
          <Link
            href="/kullanim-sartlari"
            className="hover:text-ink-secondary underline"
          >
            Kullanım Şartları
          </Link>
        </footer>
      </main>
    </div>
  );
}
