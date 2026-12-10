import type { Metadata } from "next";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { Users } from "lucide-react";
import { AppShell } from "@/components/layout/AppShell";
import { PlayerProfileClient } from "@/components/players/PlayerProfileClient";
import { Button, EmptyState } from "@/components/ui";
import { getCurrentContext } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";
import type {
  DominantFoot,
  LeaderboardResult,
  MemberRole,
  PlayerCardRow,
  PlayerPosition,
} from "@/lib/supabase/database.types";
import { ROLE_LABELS, type PlayerAttributes } from "@/lib/utils";

export const metadata: Metadata = {
  title: "Oyuncu Kartı",
};

interface PlayerPageProps {
  params: Promise<{ id: string }>;
}

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export default async function PlayerProfilePage({ params }: PlayerPageProps) {
  const { id } = await params;

  const isConfigured = Boolean(
    process.env.NEXT_PUBLIC_SUPABASE_URL &&
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  );

  if (!isConfigured) {
    return (
      <AppShell pageTitle="Oyuncu Kartı" groupName="Abonman">
        <EmptyState
          icon={<Users className="h-5 w-5" />}
          title="Veritabanı bağlantısı bekleniyor"
          description="Supabase ortam değişkenleri yapılandırıldığında oyuncu kartı ve istatistikler burada görünecek."
        />
      </AppShell>
    );
  }

  const ctx = await getCurrentContext();

  if (!ctx.user) {
    redirect(`/giris?next=/oyuncu/${encodeURIComponent(id)}`);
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
        pageTitle="Oyuncu Kartı"
        groupName="Abonman"
        isAdmin={ctx.isAdmin}
        user={shellUser}
      >
        <EmptyState
          icon={<Users className="h-5 w-5" />}
          title="Henüz bir gruba katılmadın"
          description="Oyuncu kartlarını görüntüleyebilmek için davet bağlantısıyla gruba katılmalısın."
          action={
            <Link href="/profil">
              <Button variant="primary">Profile Git</Button>
            </Link>
          }
        />
      </AppShell>
    );
  }

  if (!UUID_REGEX.test(id)) {
    notFound();
  }

  const supabase = await createClient();

  const [cardsRes, seasonsRes, myVoteRes] = await Promise.all([
    supabase.rpc("rpc_get_group_player_cards", { p_group_id: ctx.group.id }),
    supabase
      .from("seasons")
      .select("*")
      .eq("group_id", ctx.group.id)
      .order("is_active", { ascending: false })
      .order("start_date", { ascending: false }),
    supabase
      .from("player_attribute_votes")
      .select("pace, shooting, passing, defending, physical")
      .eq("group_id", ctx.group.id)
      .eq("voter_member_id", ctx.member.id)
      .eq("target_member_id", id)
      .maybeSingle(),
  ]);

  const rawCard = Array.isArray(cardsRes.data)
    ? cardsRes.data.find((c) => c.member_id === id)
    : undefined;

  if (!rawCard) {
    notFound();
  }

  const playerCard: PlayerCardRow = {
    member_id: rawCard.member_id,
    user_id: rawCard.user_id,
    is_guest: rawCard.is_guest,
    role: (rawCard.role as MemberRole) ?? "member",
    display_name: rawCard.display_name,
    username: rawCard.username,
    avatar_url: rawCard.avatar_url,
    shirt_number: rawCard.shirt_number,
    primary_position: (rawCard.primary_position as PlayerPosition) ?? "ORT",
    secondary_position:
      (rawCard.secondary_position as PlayerPosition | null) ?? null,
    dominant_foot: (rawCard.dominant_foot as DominantFoot) ?? "Sağ",
    pace: rawCard.pace,
    shooting: rawCard.shooting,
    passing: rawCard.passing,
    defending: rawCard.defending,
    physical: rawCard.physical,
    overall: rawCard.overall,
    vote_count: rawCard.vote_count,
    is_trimmed: rawCard.is_trimmed,
  };

  const seasons = seasonsRes.data ?? [];
  const activeSeason = seasons.find((s) => s.is_active) ?? null;
  const initialSeasonId = activeSeason?.id ?? null;

  const { data: leaderboardRaw } = await supabase.rpc("rpc_get_leaderboard", {
    p_group_id: ctx.group.id,
    p_season_id: initialSeasonId ?? undefined,
  });

  const leaderboard = (leaderboardRaw ?? null) as unknown as LeaderboardResult | null;
  const allPlayers = Array.isArray(leaderboard?.players)
    ? leaderboard.players
    : [];
  const allDuos = Array.isArray(leaderboard?.duos) ? leaderboard.duos : [];

  const initialAnalytics = {
    seasonId: initialSeasonId,
    completedMatchesCount: leaderboard?.completed_matches_count ?? 0,
    stats: allPlayers.find((p) => p.member_id === id) ?? null,
    duos: allDuos
      .filter((d) => d.member_a_id === id || d.member_b_id === id)
      .sort(
        (a, b) =>
          b.win_rate - a.win_rate ||
          b.wins - a.wins ||
          b.matches_together - a.matches_together
      ),
  };

  const existingVote: PlayerAttributes | null = myVoteRes.data
    ? {
        pace: myVoteRes.data.pace,
        shooting: myVoteRes.data.shooting,
        passing: myVoteRes.data.passing,
        defending: myVoteRes.data.defending,
        physical: myVoteRes.data.physical,
      }
    : null;

  return (
    <AppShell
      pageTitle={playerCard.display_name}
      groupName={ctx.group.name}
      isAdmin={ctx.isAdmin}
      user={shellUser}
    >
      <PlayerProfileClient
        groupId={ctx.group.id}
        initialCard={playerCard}
        isSelf={ctx.member.id === playerCard.member_id}
        existingVote={existingVote}
        groupSettings={ctx.settings}
        seasons={seasons}
        initialAnalytics={initialAnalytics}
      />
    </AppShell>
  );
}
