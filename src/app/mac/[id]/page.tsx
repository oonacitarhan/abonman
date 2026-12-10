import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import {
  ArrowRight,
  CalendarDays,
  Lock,
  MapPin,
} from "lucide-react";
import { AppShell, BrandMark } from "@/components/layout/AppShell";
import { Badge, ThemeToggle } from "@/components/ui";
import { MatchDetailClient } from "@/components/match/MatchDetailClient";
import {
  getMatchStatusMeta,
  normalizePlayerCards,
  normalizePosition,
  normalizeRole,
  parseGroupSettings,
  type ActivityLogRow,
  type GroupMemberOption,
  type MatchRow,
  type SeasonRow,
  type VenueRow,
} from "@/components/match/match-helpers";
import { createClient } from "@/lib/supabase/server";
import {
  cn,
  formatMatchDateTime,
  getPositionLabel,
  ROLE_LABELS,
} from "@/lib/utils";
import type {
  Database,
  MatchGoalWithNames,
  MatchOgPreview,
  MatchRegistrationWithProfile,
} from "@/lib/supabase/database.types";

export const dynamic = "force-dynamic";

type GroupRow = Database["public"]["Tables"]["groups"]["Row"];
type GroupMemberRow = Database["public"]["Tables"]["group_members"]["Row"];
type ProfileRow = Database["public"]["Tables"]["profiles"]["Row"];
type RegistrationRow = Database["public"]["Tables"]["match_registrations"]["Row"];
type GoalRow = Database["public"]["Tables"]["match_goals"]["Row"];

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function hasSupabaseEnv(): boolean {
  return Boolean(
    process.env.NEXT_PUBLIC_SUPABASE_URL &&
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  );
}

export async function generateMetadata({
  params,
}: {
  params: Promise<{ id: string }>;
}): Promise<Metadata> {
  const { id } = await params;

  if (!UUID_REGEX.test(id) || !hasSupabaseEnv()) {
    return {
      title: "Maç Detayı",
      description: "Halı saha maç kadrosu, yedek sırası ve takım eşleşmeleri.",
    };
  }

  try {
    const supabase = await createClient();
    const { data } = await supabase.rpc("rpc_get_match_og_preview", {
      p_match_id: id,
    });
    const preview = (data as unknown as MatchOgPreview | null) ?? null;

    if (!preview) {
      return {
        title: "Maç Bulunamadı",
      };
    }

    const groupLabel = preview.group_name ?? "Abonman";
    const dateLabel = formatMatchDateTime(preview.kickoff_at);
    const formatLabel = `${preview.players_per_side}v${preview.players_per_side}`;
    const statusDetail =
      preview.status === "completed" &&
      preview.score_a !== null &&
      preview.score_b !== null
        ? `${preview.team_a_name} ${preview.score_a} - ${preview.score_b} ${preview.team_b_name}`
        : `${preview.main_count}/${preview.capacity} Asil${
            preview.waitlist_count > 0
              ? ` · ${preview.waitlist_count} Yedek`
              : ""
          }`;

    const description = [dateLabel, preview.venue_name, formatLabel, statusDetail]
      .filter(Boolean)
      .join(" · ");

    return {
      title:
        groupLabel === "Abonman"
          ? preview.title
          : `${preview.title} · ${groupLabel}`,
      description,
      openGraph: {
        title: `${preview.title} · ${groupLabel}`,
        description,
        siteName: groupLabel,
        locale: "tr_TR",
        type: "website",
      },
      twitter: {
        card: "summary_large_image",
        title: `${preview.title} · ${groupLabel}`,
        description,
      },
    };
  } catch {
    return {
      title: "Maç Detayı",
    };
  }
}

function PublicMatchPreviewGate({
  matchId,
  preview,
}: {
  matchId: string;
  preview: MatchOgPreview | null;
}) {
  const loginHref = `/giris?next=${encodeURIComponent(`/mac/${matchId}`)}`;
  const groupName = preview?.group_name ?? "Abonman";

  if (!preview) {
    return (
      <AppShell hideNav className="flex flex-col">
        <header className="mx-auto flex h-16 w-full max-w-2xl items-center justify-between px-4 sm:px-6">
          <Link
            href="/"
            className="flex items-center gap-2.5 focus-visible:rounded-control"
          >
            <BrandMark />
            <span className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
              Abonman
            </span>
          </Link>
          <ThemeToggle variant="icon" className="h-9 w-9" />
        </header>

        <div className="mx-auto flex w-full max-w-2xl flex-1 items-center px-4 py-8 sm:px-6">
          <section className="w-full rounded-card border border-hairline bg-surface p-6 sm:p-8">
            <div className="flex items-center gap-2.5">
              <Lock
                className="h-5 w-5 shrink-0 text-ink-secondary"
                aria-hidden="true"
              />
              <h1 className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink sm:text-3xl">
                Maç Bulunamadı
              </h1>
            </div>
            <p className="mt-2 max-w-[52ch] text-sm leading-relaxed text-ink-secondary">
              Bu maç bağlantısı geçersiz olabilir veya kaldırılmış olabilir.
              Grup hesabına giriş yaparak aktif maçlara ulaşabilirsin.
            </p>
            <div className="mt-6 flex flex-wrap items-center gap-3">
              <Link
                href={loginHref}
                className="pressable inline-flex h-11 items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
              >
                <span>Giriş Yap ve Kadroyu Gör</span>
                <ArrowRight className="h-4 w-4" aria-hidden="true" />
              </Link>
              <Link
                href="/"
                className="pressable inline-flex h-11 items-center justify-center rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong hover:bg-surface-3"
              >
                Ana Sayfa
              </Link>
            </div>
          </section>
        </div>
      </AppShell>
    );
  }

  const statusMeta = getMatchStatusMeta(preview.status);
  const hasScore =
    preview.status === "completed" &&
    preview.score_a !== null &&
    preview.score_b !== null;
  const fillPercent = Math.min(
    100,
    preview.capacity > 0
      ? Math.round((preview.main_count / preview.capacity) * 100)
      : 0
  );

  return (
    <AppShell hideNav className="flex flex-col">
      <header className="mx-auto flex h-16 w-full max-w-2xl items-center justify-between px-4 sm:px-6">
        <Link
          href="/"
          className="flex items-center gap-2.5 focus-visible:rounded-control"
        >
          <BrandMark />
          <span className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
            {groupName}
          </span>
        </Link>
        <ThemeToggle variant="icon" className="h-9 w-9" />
      </header>

      <div className="mx-auto flex w-full max-w-2xl flex-1 items-center px-4 py-8 sm:px-6">
        <section className="w-full rounded-card border border-hairline bg-surface p-6 sm:p-8">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div className="min-w-0 flex-1">
              <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink sm:text-4xl">
                {preview.title}
              </h1>
              <div className="mt-2.5 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-sm text-ink-secondary">
                <span className="inline-flex items-center gap-1.5 tabular-nums">
                  <CalendarDays
                    className="h-4 w-4 shrink-0 text-ink-muted"
                    aria-hidden="true"
                  />
                  <span>
                    {formatMatchDateTime(preview.kickoff_at, {
                      longWeekday: true,
                    })}
                  </span>
                </span>
                {preview.venue_name && (
                  <span className="inline-flex items-center gap-1.5">
                    <MapPin
                      className="h-4 w-4 shrink-0 text-ink-muted"
                      aria-hidden="true"
                    />
                    <span>{preview.venue_name}</span>
                  </span>
                )}
              </div>
            </div>

            <div className="flex flex-wrap items-center gap-1.5">
              <Badge variant={statusMeta.variant} dot={statusMeta.dot}>
                {statusMeta.label}
              </Badge>
              <Badge variant="neutral">
                {preview.players_per_side}v{preview.players_per_side}
              </Badge>
            </div>
          </div>

          {hasScore ? (
            <div className="mt-6 flex items-center justify-center gap-5 border-y border-hairline py-4">
              <div className="flex min-w-0 flex-1 items-center justify-end gap-2">
                <span className="truncate text-sm font-semibold text-ink sm:text-base">
                  {preview.team_a_name}
                </span>
                <span
                  className="h-3.5 w-3.5 shrink-0 rounded-full border border-strong"
                  style={{ backgroundColor: preview.team_a_color }}
                  aria-hidden="true"
                />
              </div>
              <span className="font-scoreboard text-3xl font-extrabold tabular-nums text-ink sm:text-4xl">
                {preview.score_a} – {preview.score_b}
              </span>
              <div className="flex min-w-0 flex-1 items-center gap-2">
                <span
                  className="h-3.5 w-3.5 shrink-0 rounded-full border border-strong"
                  style={{ backgroundColor: preview.team_b_color }}
                  aria-hidden="true"
                />
                <span className="truncate text-sm font-semibold text-ink sm:text-base">
                  {preview.team_b_name}
                </span>
              </div>
            </div>
          ) : (
            <div className="mt-6 space-y-2 border-y border-hairline py-4">
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <div className="flex flex-wrap items-baseline gap-2">
                  <span className="font-scoreboard text-3xl font-bold leading-none tabular-nums text-ink">
                    {preview.main_count}/{preview.capacity}
                  </span>
                  <span className="text-sm font-medium text-ink-secondary">
                    Asil
                  </span>
                  {preview.waitlist_count > 0 && (
                    <span className="text-sm font-medium tabular-nums text-waitlist">
                      · {preview.waitlist_count} Yedek
                    </span>
                  )}
                </div>
                <span className="text-xs font-medium tabular-nums text-ink-muted">
                  %{fillPercent}
                </span>
              </div>
              <div
                role="progressbar"
                aria-valuenow={preview.main_count}
                aria-valuemin={0}
                aria-valuemax={preview.capacity}
                aria-label="Asil kadro doluluk oranı"
                className="h-2.5 w-full overflow-hidden rounded-full bg-surface-2"
              >
                <div
                  className={cn(
                    "h-full rounded-full",
                    preview.main_count >= preview.capacity
                      ? "bg-success"
                      : "bg-accent"
                  )}
                  style={{ width: `${fillPercent}%` }}
                />
              </div>
            </div>
          )}

          <p className="mt-5 text-sm leading-relaxed text-ink-secondary">
            Tam kadro listesini, yedek sırasını ve takım eşleşmelerini görmek
            ve maça tek dokunuşla katılmak için giriş yap.
          </p>

          <div className="mt-5 flex flex-wrap items-center gap-3">
            <Link
              href={loginHref}
              className="pressable inline-flex h-12 items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
            >
              <span>Giriş Yap ve Kadroyu Gör</span>
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
            <Link
              href="/kayit"
              className="pressable inline-flex h-12 items-center justify-center rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong hover:bg-surface-3"
            >
              Gruba Katıl
            </Link>
          </div>
        </section>
      </div>
    </AppShell>
  );
}

export default async function MatchDetailPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ sekme?: string }>;
}) {
  const { id } = await params;
  const resolvedSearchParams = await searchParams;

  if (!UUID_REGEX.test(id)) {
    notFound();
  }

  if (!hasSupabaseEnv()) {
    return <PublicMatchPreviewGate matchId={id} preview={null} />;
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  // Unauthenticated visitor or WhatsApp OG crawler: return HTTP 200 with non-PII match preview (never 307 redirect)
  if (!user) {
    let preview: MatchOgPreview | null = null;
    try {
      const { data } = await supabase.rpc("rpc_get_match_og_preview", {
        p_match_id: id,
      });
      preview = (data as unknown as MatchOgPreview | null) ?? null;
    } catch {
      preview = null;
    }
    return <PublicMatchPreviewGate matchId={id} preview={preview} />;
  }

  const { data: matchData } = await supabase
    .from("matches")
    .select("*")
    .eq("id", id)
    .maybeSingle();

  const match = (matchData as MatchRow | null) ?? null;
  if (!match) {
    notFound();
  }

  const groupId = match.group_id;
  const serverNowIso = new Date().toISOString();

  // Parallel load for all 3 tabs (Roster, Teams, Post-Game)
  const [
    groupRes,
    venuesRes,
    seasonsRes,
    groupMembersRes,
    registrationsRes,
    activityLogsRes,
    goalsRes,
    playerCardsRes,
  ] = await Promise.all([
    supabase
      .from("groups")
      .select("id, name, settings")
      .eq("id", groupId)
      .single(),
    supabase
      .from("venues")
      .select("*")
      .eq("group_id", groupId)
      .order("name", { ascending: true }),
    supabase
      .from("seasons")
      .select("*")
      .eq("group_id", groupId)
      .order("is_active", { ascending: false })
      .order("start_date", { ascending: false }),
    supabase
      .from("group_members")
      .select("*")
      .eq("group_id", groupId),
    supabase
      .from("match_registrations")
      .select("*")
      .eq("match_id", match.id)
      .order("queue_order", { ascending: true }),
    supabase
      .from("match_activity_log")
      .select("*")
      .eq("match_id", match.id)
      .order("created_at", { ascending: false })
      .limit(100),
    supabase
      .from("match_goals")
      .select("*")
      .eq("match_id", match.id)
      .order("created_at", { ascending: true }),
    supabase.rpc("rpc_get_group_player_cards", {
      p_group_id: groupId,
    }),
  ]);

  const group = groupRes.data as Pick<GroupRow, "id" | "name" | "settings"> | null;
  const groupName = group?.name ?? "Abonman";
  const groupSettings = parseGroupSettings(group?.settings);

  const venues = (venuesRes.data ?? []) as VenueRow[];
  const seasons = (seasonsRes.data ?? []) as SeasonRow[];
  const allMembers = (groupMembersRes.data ?? []) as GroupMemberRow[];
  const rawRegistrations = (registrationsRes.data ?? []) as RegistrationRow[];
  const activityLogs = (activityLogsRes.data ?? []) as ActivityLogRow[];
  const rawGoals = (goalsRes.data ?? []) as GoalRow[];
  const playerCards = normalizePlayerCards(playerCardsRes.data);

  const userIds = Array.from(
    new Set(
      allMembers
        .map((m) => m.user_id)
        .filter((uid): uid is string => Boolean(uid))
    )
  );

  const { data: profilesData } =
    userIds.length > 0
      ? await supabase
          .from("profiles")
          .select(
            "id, username, display_name, avatar_url, shirt_number, primary_position"
          )
          .in("id", userIds)
      : { data: [] };

  const profilesById = new Map<
    string,
    Pick<
      ProfileRow,
      | "id"
      | "username"
      | "display_name"
      | "avatar_url"
      | "shirt_number"
      | "primary_position"
    >
  >();
  for (const p of (profilesData ?? []) as Pick<
    ProfileRow,
    | "id"
    | "username"
    | "display_name"
    | "avatar_url"
    | "shirt_number"
    | "primary_position"
  >[]) {
    profilesById.set(p.id, p);
  }

  const memberLookup = new Map<string, GroupMemberOption>();
  const activeGroupMembers: GroupMemberOption[] = [];

  for (const m of allMembers) {
    const profile = m.user_id ? profilesById.get(m.user_id) : undefined;
    const option: GroupMemberOption = {
      memberId: m.id,
      userId: m.user_id,
      displayName: profile?.display_name ?? m.guest_name ?? "Oyuncu",
      username: profile?.username ?? null,
      avatarUrl: profile?.avatar_url ?? null,
      shirtNumber: profile?.shirt_number ?? null,
      primaryPosition: normalizePosition(
        profile?.primary_position ?? m.guest_position
      ),
      isGuest: m.is_guest,
      role: normalizeRole(m.role),
    };
    memberLookup.set(m.id, option);
    if (m.merged_into_member_id === null) {
      activeGroupMembers.push(option);
    }
  }

  const currentMember =
    activeGroupMembers.find((m) => m.userId === user.id) ?? null;
  const isAdmin =
    currentMember?.role === "owner" || currentMember?.role === "admin";

  const registrations: MatchRegistrationWithProfile[] = rawRegistrations.map(
    (reg) => {
      const info = memberLookup.get(reg.member_id);
      return {
        ...reg,
        display_name: info?.displayName ?? "Oyuncu",
        username: info?.username ?? null,
        avatar_url: info?.avatarUrl ?? null,
        shirt_number: info?.shirtNumber ?? null,
        primary_position: info?.primaryPosition ?? "ORT",
        is_guest: info?.isGuest ?? false,
        user_id: info?.userId ?? null,
      };
    }
  );

  const goals: MatchGoalWithNames[] = rawGoals.map((goal) => ({
    ...goal,
    scorer_name:
      memberLookup.get(goal.scorer_member_id)?.displayName ?? "Oyuncu",
    assist_name: goal.assist_member_id
      ? memberLookup.get(goal.assist_member_id)?.displayName ?? null
      : null,
  }));

  const venue = match.venue_id
    ? venues.find((v) => v.id === match.venue_id) ?? null
    : null;
  const seasonName = match.season_id
    ? seasons.find((s) => s.id === match.season_id)?.name ?? null
    : null;

  const tabParam = resolvedSearchParams.sekme;
  const initialTab: "roster" | "teams" | "postgame" =
    tabParam === "takimlar"
      ? "teams"
      : tabParam === "skor" || tabParam === "oylama"
        ? "postgame"
        : "roster";

  return (
    <AppShell
      groupName={groupName}
      pageTitle={match.title}
      isAdmin={isAdmin}
      user={
        currentMember
          ? {
              displayName: currentMember.displayName,
              position: getPositionLabel(currentMember.primaryPosition, true),
              roleLabel: ROLE_LABELS[currentMember.role],
              role: currentMember.role,
              isAdmin,
              avatarUrl: currentMember.avatarUrl,
            }
          : null
      }
    >
      <MatchDetailClient
        match={match}
        venue={venue}
        seasonName={seasonName}
        registrations={registrations}
        activityLogs={activityLogs}
        goals={goals}
        playerCards={playerCards}
        groupMembers={activeGroupMembers}
        currentMemberId={currentMember?.memberId ?? null}
        isAdmin={isAdmin}
        groupSettings={groupSettings}
        venues={venues}
        seasons={seasons}
        initialTab={initialTab}
        serverNowIso={serverNowIso}
      />
    </AppShell>
  );
}
