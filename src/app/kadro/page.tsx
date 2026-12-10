import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Users } from "lucide-react";
import { AppShell } from "@/components/layout/AppShell";
import { RosterClient } from "@/components/players/RosterClient";
import { Button, EmptyState } from "@/components/ui";
import { getCurrentContext } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";
import type {
  DominantFoot,
  MemberRole,
  PlayerCardRow,
  PlayerPosition,
} from "@/lib/supabase/database.types";
import { ROLE_LABELS } from "@/lib/utils";

export const metadata: Metadata = {
  title: "Kadro",
};

export default async function RosterPage() {
  const isConfigured = Boolean(
    process.env.NEXT_PUBLIC_SUPABASE_URL &&
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  );

  if (!isConfigured) {
    return (
      <AppShell pageTitle="Kadro" groupName="Abonman">
        <EmptyState
          icon={<Users className="h-5 w-5" />}
          title="Veritabanı bağlantısı bekleniyor"
          description="Supabase ortam değişkenleri yapılandırıldığında grup kadrosu ve oyuncu kartları burada listelenecek."
        />
      </AppShell>
    );
  }

  const ctx = await getCurrentContext();

  if (!ctx.user) {
    redirect("/giris?next=/kadro");
  }

  const shellUser = {
    displayName: ctx.profile?.display_name ?? ctx.user.email ?? "Oyuncu",
    position: ctx.profile?.primary_position ?? null,
    roleLabel: ctx.role ? ROLE_LABELS[ctx.role] : null,
    role: ctx.role,
    isAdmin: ctx.isAdmin,
    avatarUrl: ctx.profile?.avatar_url ?? null,
  };

  if (!ctx.group || !ctx.member) {
    return (
      <AppShell
        pageTitle="Kadro"
        groupName="Abonman"
        isAdmin={ctx.isAdmin}
        user={shellUser}
      >
        <EmptyState
          icon={<Users className="h-5 w-5" />}
          title="Henüz bir gruba katılmadın"
          description="Takım kadrosunu ve oyuncu kartlarını görebilmek için davet bağlantısıyla gruba katılmalısın."
          action={
            <Link href="/profil">
              <Button variant="primary">Profile Git</Button>
            </Link>
          }
        />
      </AppShell>
    );
  }

  const supabase = await createClient();
  const { data: rawCards, error } = await supabase.rpc(
    "rpc_get_group_player_cards",
    { p_group_id: ctx.group.id }
  );

  const cards: PlayerCardRow[] = Array.isArray(rawCards)
    ? rawCards.map((row) => ({
        member_id: row.member_id,
        user_id: row.user_id,
        is_guest: row.is_guest,
        role: (row.role as MemberRole) ?? "member",
        display_name: row.display_name,
        username: row.username,
        avatar_url: row.avatar_url,
        shirt_number: row.shirt_number,
        primary_position: (row.primary_position as PlayerPosition) ?? "ORT",
        secondary_position:
          (row.secondary_position as PlayerPosition | null) ?? null,
        dominant_foot: (row.dominant_foot as DominantFoot) ?? "Sağ",
        pace: row.pace,
        shooting: row.shooting,
        passing: row.passing,
        defending: row.defending,
        physical: row.physical,
        overall: row.overall,
        vote_count: row.vote_count,
        is_trimmed: row.is_trimmed,
      }))
    : [];

  return (
    <AppShell
      pageTitle="Kadro"
      groupName={ctx.group.name}
      isAdmin={ctx.isAdmin}
      user={shellUser}
    >
      {error ? (
        <EmptyState
          icon={<Users className="h-5 w-5" />}
          title="Kadro yüklenemedi"
          description="Oyuncu kartları alınırken bir sorun oluştu. Sayfayı yenileyerek tekrar dene."
        />
      ) : (
        <RosterClient
          players={cards}
          currentMemberId={ctx.member.id}
          attributeCardsEnabled={
            ctx.settings.feature_toggles.attribute_cards !== false
          }
        />
      )}
    </AppShell>
  );
}
