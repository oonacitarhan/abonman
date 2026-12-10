import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getCurrentContext } from "@/lib/auth/context";
import { checkGroupStatus } from "@/lib/actions/auth";
import { BrandMark } from "@/components/layout/AppShell";
import { ThemeToggle } from "@/components/ui";
import { LoginForm } from "@/components/auth/LoginForm";

export const metadata: Metadata = {
  title: "Giriş Yap",
};

interface LoginPageProps {
  searchParams: Promise<{
    next?: string;
    davet?: string;
    hata?: string;
  }>;
}

export default async function LoginPage({ searchParams }: LoginPageProps) {
  const params = await searchParams;
  const [ctx, status] = await Promise.all([
    getCurrentContext(),
    checkGroupStatus(params.davet ?? null),
  ]);

  if (ctx.user && ctx.member) {
    const target =
      params.next && params.next.startsWith("/") && !params.next.startsWith("//")
        ? params.next
        : "/";
    redirect(target);
  }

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
        <LoginForm
          nextPath={params.next ?? null}
          inviteCode={params.davet ?? null}
          initialError={params.hata ?? null}
          requiresBootstrap={status?.requires_bootstrap ?? false}
          groupName={status?.group?.name ?? null}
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
