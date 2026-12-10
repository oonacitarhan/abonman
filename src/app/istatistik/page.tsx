import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { BarChart3, Users } from "lucide-react";
import { AppShell } from "@/components/layout/AppShell";
import { LeaderboardClient } from "@/components/stats/LeaderboardClient";
import { EmptyState } from "@/components/ui";
import type {
  FeatureToggles,
  GroupSettings,
  LeaderboardResult,
} from "@/lib/supabase/database.types";
import { createClient } from "@/lib/supabase/server";
import { getPositionLabel, ROLE_LABELS, type MemberRole } from "@/lib/utils";

export const metadata: Metadata = {
  title: "İstatistik",
  description:
    "Sezon ve tüm zamanlar galibiyet, gol, asist, MVP, ikili uyum ve katılım istatistikleri.",
};

export const dynamic = "force-dynamic";

const DEFAULT_FEATURE_TOGGLES: FeatureToggles = {
  voting: true,
  assists: true,
  attribute_cards: true,
  reliability: true,
};

function hasSupabaseEnv(): boolean {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL?.trim();
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY?.trim();
  return Boolean(
    url &&
      key &&
      !url.includes("your-project-ref") &&
      !key.startsWith("your-")
  );
}

export default async function IstatistikPage({
  searchParams,
}: {
  searchParams: Promise<{ sezon?: string; sekme?: string }>;
}) {
  const resolvedSearchParams = await searchParams;

  if (!hasSupabaseEnv()) {
    return (
      <AppShell pageTitle="İstatistik">
        <EmptyState
          icon={<BarChart3 className="h-5 w-5" />}
          title="Veritabanı bağlantısı bekleniyor"
          description="Sezon ve oyuncu istatistiklerini görüntülemek için Supabase ortam değişkenlerinin yapılandırılması gerekiyor."
        />
      </AppShell>
    );
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect("/giris?next=/istatistik");
  }

  const [{ data: profile }, { data: membership }] = await Promise.all([
    supabase
      .from("profiles")
      .select("display_name, primary_position, avatar_url")
      .eq("id", user.id)
      .maybeSingle(),
    supabase
      .from("group_members")
      .select("id, group_id, role")
      .eq("user_id", user.id)
      .is("merged_into_member_id", null)
      .order("joined_at", { ascending: true })
      .limit(1)
      .maybeSingle(),
  ]);

  const memberRole = (membership?.role as MemberRole | undefined) ?? null;
  const isAdmin = memberRole === "owner" || memberRole === "admin";

  const shellUser = profile
    ? {
        displayName: profile.display_name,
        position: getPositionLabel(profile.primary_position, true),
        roleLabel: memberRole ? ROLE_LABELS[memberRole] : null,
        role: memberRole,
        isAdmin,
        avatarUrl: profile.avatar_url,
      }
    : null;

  if (!membership) {
    return (
      <AppShell pageTitle="İstatistik" user={shellUser}>
        <EmptyState
          icon={<Users className="h-5 w-5" />}
          title="Henüz bir gruba katılmadın"
          description="Sezon istatistiklerini ve liderlik tablolarını görmek için önce halı saha grubuna katıl veya yeni grup oluştur."
          action={
            <Link
              href="/kayit"
              className="pressable inline-flex h-10 items-center justify-center rounded-control bg-accent px-4 text-sm font-semibold text-accent-ink"
            >
              Gruba Katıl
            </Link>
          }
        />
      </AppShell>
    );
  }

  const [{ data: group }, { data: seasonsData }] = await Promise.all([
    supabase
      .from("groups")
      .select("id, name, settings")
      .eq("id", membership.group_id)
      .maybeSingle(),
    supabase
      .from("seasons")
      .select("*")
      .eq("group_id", membership.group_id)
      .order("is_active", { ascending: false })
      .order("start_date", { ascending: false }),
  ]);

  if (!group) {
    return (
      <AppShell pageTitle="İstatistik" user={shellUser}>
        <EmptyState
          icon={<BarChart3 className="h-5 w-5" />}
          title="Grup bilgisi bulunamadı"
          description="Grup verileri şu an okunamıyor. Lütfen sayfayı yenileyip tekrar dene."
        />
      </AppShell>
    );
  }

  const seasons = seasonsData ?? [];
  const rawSettings = (group.settings ?? {}) as Partial<GroupSettings>;
  const featureToggles: FeatureToggles = {
    ...DEFAULT_FEATURE_TOGGLES,
    ...(rawSettings.feature_toggles ?? {}),
  };

  // Resolve requested season or default to active season (or All-Time if no active season)
  const requestedSeasonParam = resolvedSearchParams.sezon;
  let initialSeasonId: string | null = null;
  if (requestedSeasonParam === "tum") {
    initialSeasonId = null;
  } else if (
    requestedSeasonParam &&
    seasons.some((s) => s.id === requestedSeasonParam)
  ) {
    initialSeasonId = requestedSeasonParam;
  } else {
    initialSeasonId = seasons.find((s) => s.is_active)?.id ?? null;
  }

  const { data: leaderboardRaw, error: leaderboardError } = await supabase.rpc(
    "rpc_get_leaderboard",
    {
      p_group_id: group.id,
      p_season_id: initialSeasonId,
    }
  );

  const initialData: LeaderboardResult =
    !leaderboardError && leaderboardRaw
      ? (leaderboardRaw as unknown as LeaderboardResult)
      : {
          group_id: group.id,
          season_id: initialSeasonId,
          completed_matches_count: 0,
          players: [],
          duos: [],
        };

  return (
    <AppShell
      groupName={group.name}
      pageTitle="İstatistik"
      user={shellUser}
      isAdmin={isAdmin}
    >
      {leaderboardError ? (
        <EmptyState
          icon={<BarChart3 className="h-5 w-5" />}
          title="İstatistikler yüklenemedi"
          description={
            leaderboardError.message ||
            "Liderlik tablosu alınırken bir sorun oluştu."
          }
        />
      ) : (
        <LeaderboardClient
          groupId={group.id}
          seasons={seasons}
          initialSeasonId={initialSeasonId}
          initialData={initialData}
          featureToggles={featureToggles}
          currentMemberId={membership.id}
          initialTab={resolvedSearchParams.sekme}
        />
      )}
    </AppShell>
  );
}
