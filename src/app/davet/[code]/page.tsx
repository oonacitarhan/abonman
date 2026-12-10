import type { Metadata } from "next";
import Link from "next/link";
import { getCurrentContext } from "@/lib/auth/context";
import { checkGroupStatus } from "@/lib/actions/auth";
import { BrandMark } from "@/components/layout/AppShell";
import { ThemeToggle } from "@/components/ui";
import { InviteLandingClient } from "@/components/auth/InviteLandingClient";

interface InvitePageProps {
  params: Promise<{ code: string }>;
  searchParams: Promise<{ hata?: string }>;
}

export async function generateMetadata({
  params,
}: InvitePageProps): Promise<Metadata> {
  const { code } = await params;
  const status = await checkGroupStatus(code);
  const groupName = status?.group?.name ?? "Abonman";

  return {
    title: `${groupName} Daveti`,
    description: `${groupName} haftalık halı saha grubuna katıl — canlı kadro, yedek sırası ve takım kurma.`,
    openGraph: {
      title: `${groupName} — Halı Saha Grubuna Davet`,
      description:
        "Haftalık halı saha kadrosu, otomatik yedek sırası, dengeli takımlar ve sezon istatistikleri.",
    },
  };
}

export default async function InvitePage({
  params,
  searchParams,
}: InvitePageProps) {
  const [{ code }, query] = await Promise.all([params, searchParams]);
  const cleanCode = decodeURIComponent(code).trim().toUpperCase();

  const [ctx, status] = await Promise.all([
    getCurrentContext(),
    checkGroupStatus(cleanCode),
  ]);

  const isAlreadyMember = Boolean(
    ctx.member &&
      status?.group?.id &&
      ctx.member.group_id === status.group.id
  );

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
        <InviteLandingClient
          code={cleanCode}
          groupName={status?.group?.name ?? null}
          requiresBootstrap={status?.requires_bootstrap ?? false}
          inviteValid={status?.invite_valid === true}
          signupsEnabled={status?.signups_enabled ?? false}
          isLoggedIn={Boolean(ctx.user)}
          isAlreadyMember={isAlreadyMember}
          initialError={query.hata ?? null}
        />
      </main>
    </div>
  );
}
