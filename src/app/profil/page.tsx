import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getCurrentContext } from "@/lib/auth/context";
import { checkGroupStatus } from "@/lib/actions/auth";
import { ROLE_LABELS } from "@/lib/utils";
import { AppShell } from "@/components/layout/AppShell";
import { ProfileClient } from "@/components/profile/ProfileClient";

export const metadata: Metadata = {
  title: "Profil",
};

export default async function ProfilePage() {
  const ctx = await getCurrentContext();

  if (!ctx.user) {
    redirect("/giris?next=/profil");
  }

  const status = ctx.member ? null : await checkGroupStatus(null);

  return (
    <AppShell
      pageTitle="Profil"
      groupName={ctx.group?.name ?? "Abonman"}
      isAdmin={ctx.isAdmin}
      user={{
        displayName: ctx.profile?.display_name ?? ctx.user.email ?? "Oyuncu",
        position: ctx.profile?.primary_position ?? null,
        roleLabel: ctx.role ? ROLE_LABELS[ctx.role] : null,
        role: ctx.role,
        isAdmin: ctx.isAdmin,
        avatarUrl: ctx.profile?.avatar_url ?? null,
      }}
    >
      <ProfileClient
        email={ctx.user.email ?? null}
        profile={ctx.profile}
        memberId={ctx.member?.id ?? null}
        groupName={ctx.group?.name ?? null}
        role={ctx.role}
        isAdmin={ctx.isAdmin}
        requiresBootstrap={status?.requires_bootstrap ?? false}
      />
    </AppShell>
  );
}
