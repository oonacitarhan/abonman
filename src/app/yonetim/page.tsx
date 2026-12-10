import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ArrowLeft } from "lucide-react";
import { createClient } from "@/lib/supabase/server";
import { getCurrentContext } from "@/lib/auth/context";
import type { MemberRole, PlayerPosition } from "@/lib/supabase/database.types";
import { ROLE_LABELS } from "@/lib/utils";
import { AppShell } from "@/components/layout/AppShell";
import { AdminPanelClient } from "@/components/admin/AdminPanelClient";
import type { AdminMemberItem } from "@/components/admin/types";

export const metadata: Metadata = {
  title: "Yönetim Paneli",
};

export default async function AdminPage() {
  const ctx = await getCurrentContext();

  if (!ctx.user) {
    redirect("/giris?next=/yonetim");
  }

  if (!ctx.isAdmin || !ctx.group || !ctx.member) {
    redirect("/profil");
  }

  const supabase = await createClient();
  const groupId = ctx.group.id;

  const [membersRes, venuesRes, seasonsRes] = await Promise.all([
    supabase
      .from("group_members")
      .select(
        "id, user_id, is_guest, guest_name, guest_position, role, joined_at, profiles(display_name, username, avatar_url, primary_position, shirt_number)"
      )
      .eq("group_id", groupId)
      .is("merged_into_member_id", null)
      .order("joined_at", { ascending: true }),
    supabase
      .from("venues")
      .select("*")
      .eq("group_id", groupId)
      .order("created_at", { ascending: true }),
    supabase
      .from("seasons")
      .select("*")
      .eq("group_id", groupId)
      .order("is_active", { ascending: false })
      .order("start_date", { ascending: false }),
  ]);

  const members: AdminMemberItem[] = (membersRes.data ?? []).map((row) => {
    const profileRaw = Array.isArray(row.profiles)
      ? row.profiles[0]
      : row.profiles;

    const displayName = row.is_guest
      ? row.guest_name ?? "Misafir Oyuncu"
      : profileRaw?.display_name ?? "Oyuncu";

    const primaryPosition = (
      row.is_guest
        ? row.guest_position ?? "ORT"
        : profileRaw?.primary_position ?? "ORT"
    ) as PlayerPosition;

    return {
      id: row.id,
      user_id: row.user_id,
      is_guest: row.is_guest,
      display_name: displayName,
      username: profileRaw?.username ?? null,
      avatar_url: profileRaw?.avatar_url ?? null,
      primary_position: primaryPosition,
      shirt_number: profileRaw?.shirt_number ?? null,
      role: (row.role as MemberRole) ?? "member",
      joined_at: row.joined_at,
    };
  });

  // Sort registered members: owner first, then admins, then alphabetical Turkish
  const roleWeight: Record<MemberRole, number> = {
    owner: 0,
    admin: 1,
    member: 2,
  };
  members.sort((a, b) => {
    if (a.is_guest !== b.is_guest) return a.is_guest ? 1 : -1;
    if (roleWeight[a.role] !== roleWeight[b.role]) {
      return roleWeight[a.role] - roleWeight[b.role];
    }
    return a.display_name.localeCompare(b.display_name, "tr");
  });

  return (
    <AppShell
      pageTitle="Yönetim Paneli"
      groupName={ctx.group.name}
      isAdmin={ctx.isAdmin}
      user={{
        displayName: ctx.profile?.display_name ?? ctx.user.email ?? "Yönetici",
        position: ctx.profile?.primary_position ?? null,
        roleLabel: ctx.role ? ROLE_LABELS[ctx.role] : null,
        role: ctx.role,
        isAdmin: ctx.isAdmin,
        avatarUrl: ctx.profile?.avatar_url ?? null,
      }}
      headerAction={
        <Link
          href="/profil"
          className="pressable inline-flex h-9 items-center gap-1.5 rounded-control border border-hairline bg-surface-2 px-3 text-xs font-medium text-ink-secondary hover:border-strong hover:text-ink"
        >
          <ArrowLeft className="h-3.5 w-3.5" aria-hidden="true" />
          <span>Profil</span>
        </Link>
      }
    >
      <AdminPanelClient
        groupName={ctx.group.name}
        inviteCode={ctx.group.invite_code}
        signupsEnabled={ctx.group.signups_enabled}
        settings={ctx.settings}
        currentMemberId={ctx.member.id}
        isOwner={ctx.isOwner}
        members={members}
        venues={venuesRes.data ?? []}
        seasons={seasonsRes.data ?? []}
      />
    </AppShell>
  );
}
