import Link from "next/link";
import {
  ArrowRight,
  CalendarDays,
  Link2,
  ShieldCheck,
  Users,
} from "lucide-react";
import { AppShell, BrandMark } from "@/components/layout/AppShell";
import { ThemeToggle } from "@/components/ui";
import { MatchHubClient } from "@/components/match/MatchHubClient";
import {
  isMatchActiveStatus,
  normalizePosition,
  normalizeRole,
  parseGroupSettings,
  type HubMatchSummary,
  type MatchRow,
  type SeasonRow,
  type VenueRow,
} from "@/components/match/match-helpers";
import { createClient } from "@/lib/supabase/server";
import { getPositionLabel, ROLE_LABELS } from "@/lib/utils";
import type {
  Database,
  GroupStatusResult,
  PlayerPosition,
} from "@/lib/supabase/database.types";

export const dynamic = "force-dynamic";

type GroupRow = Database["public"]["Tables"]["groups"]["Row"];
type GroupMemberRow = Database["public"]["Tables"]["group_members"]["Row"];
type ProfileRow = Database["public"]["Tables"]["profiles"]["Row"];
type RegistrationRow = Database["public"]["Tables"]["match_registrations"]["Row"];

function hasSupabaseEnv(): boolean {
  return Boolean(
    process.env.NEXT_PUBLIC_SUPABASE_URL &&
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
  );
}

function WelcomeGate({
  groupName,
  requiresBootstrap,
  signupsEnabled,
}: {
  groupName: string;
  requiresBootstrap: boolean;
  signupsEnabled: boolean;
}) {
  return (
    <AppShell hideNav className="flex flex-col">
      <header className="mx-auto flex h-16 w-full max-w-3xl items-center justify-between px-4 sm:px-6">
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

      <div className="mx-auto flex w-full max-w-3xl flex-1 flex-col justify-center px-4 py-8 sm:px-6">
        <section className="w-full rounded-card border border-hairline bg-surface p-6 sm:p-8">
          <div className="space-y-2.5">
            <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink sm:text-4xl">
              {requiresBootstrap
                ? "Halı Saha Grubunu Kur"
                : `${groupName} Maç Günü`}
            </h1>
            <p className="max-w-[56ch] text-[15px] leading-relaxed text-ink-secondary">
              {requiresBootstrap
                ? "İlk kurulumu tamamla; haftalık asil kadro, otomatik yedek sırası, dengeli takım kurma ve sezon istatistiklerini tek ekranda yönet."
                : "Asil kadroya tek dokunuşla katıl, canlı yedek sırasını takip et, dengeli takımları ve maç sonu oylamalarını anında gör."}
            </p>
          </div>

          <div className="mt-6 flex flex-wrap items-center gap-3">
            {requiresBootstrap ? (
              <>
                <Link
                  href="/kayit"
                  className="pressable inline-flex h-12 items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
                >
                  <span>Kurucu Hesabı Oluştur</span>
                  <ArrowRight className="h-4 w-4" aria-hidden="true" />
                </Link>
                <Link
                  href="/giris"
                  className="pressable inline-flex h-12 items-center justify-center gap-2 rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong hover:bg-surface-3"
                >
                  <span>Giriş Yap</span>
                </Link>
              </>
            ) : (
              <>
                <Link
                  href="/giris"
                  className="pressable inline-flex h-12 items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
                >
                  <span>Giriş Yap</span>
                  <ArrowRight className="h-4 w-4" aria-hidden="true" />
                </Link>
                {signupsEnabled ? (
                  <Link
                    href="/kayit"
                    className="pressable inline-flex h-12 items-center justify-center gap-2 rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong hover:bg-surface-3"
                  >
                    <span>Gruba Katıl</span>
                  </Link>
                ) : (
                  <span className="text-xs text-ink-muted">
                    Yeni üye alımı şu an yönetici tarafından kapalı.
                  </span>
                )}
              </>
            )}
          </div>

          <dl className="mt-7 grid grid-cols-1 gap-5 border-t border-hairline pt-6 sm:grid-cols-3">
            <div className="flex items-start gap-3">
              <CalendarDays
                className="mt-0.5 h-4 w-4 shrink-0 text-accent"
                aria-hidden="true"
              />
              <div>
                <dt className="text-sm font-semibold text-ink">
                  Anlık Yedek Sırası
                </dt>
                <dd className="mt-1 text-xs leading-relaxed text-ink-secondary">
                  Asil kadrodan iptal geldiğinde Yedek #1 otomatik kadroya geçer
                  ve bildirim alır.
                </dd>
              </div>
            </div>
            <div className="flex items-start gap-3">
              <Users
                className="mt-0.5 h-4 w-4 shrink-0 text-accent"
                aria-hidden="true"
              />
              <div>
                <dt className="text-sm font-semibold text-ink">
                  Dengeli Takım ve 2D Saha
                </dt>
                <dd className="mt-1 text-xs leading-relaxed text-ink-secondary">
                  Oyuncu kartları ve mevkilere göre tek dokunuşla adil eşleşme ve
                  saha dizilişi.
                </dd>
              </div>
            </div>
            <div className="flex items-start gap-3">
              <ShieldCheck
                className="mt-0.5 h-4 w-4 shrink-0 text-accent"
                aria-hidden="true"
              />
              <div>
                <dt className="text-sm font-semibold text-ink">
                  Sezon ve Uyum Tablosu
                </dt>
                <dd className="mt-1 text-xs leading-relaxed text-ink-secondary">
                  Gol, asist, gizli maç sonu oylaması, MVP ve en uyumlu ikililer.
                </dd>
              </div>
            </div>
          </dl>
        </section>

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
      </div>
    </AppShell>
  );
}

export default async function HomePage() {
  if (!hasSupabaseEnv()) {
    return (
      <WelcomeGate
        groupName="Abonman"
        requiresBootstrap={false}
        signupsEnabled={true}
      />
    );
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  // Unauthenticated visitor -> crisp Turkish Night Floodlight welcome/gate
  if (!user) {
    let status: GroupStatusResult | null = null;
    try {
      const { data } = await supabase.rpc("rpc_check_group_status", {
        p_invite_code: null,
      });
      status = (data as unknown as GroupStatusResult) ?? null;
    } catch {
      status = null;
    }

    return (
      <WelcomeGate
        groupName={status?.group?.name ?? "Abonman"}
        requiresBootstrap={status?.requires_bootstrap ?? false}
        signupsEnabled={status?.signups_enabled ?? true}
      />
    );
  }

  // Logged in: check active group membership
  const { data: membershipRows } = await supabase
    .from("group_members")
    .select("id, group_id, role, user_id, is_guest")
    .eq("user_id", user.id)
    .is("merged_into_member_id", null)
    .order("joined_at", { ascending: true })
    .limit(1);

  const currentMember = (
    (membershipRows ?? []) as Pick<
      GroupMemberRow,
      "id" | "group_id" | "role" | "user_id" | "is_guest"
    >[]
  )[0];

  if (!currentMember) {
    let status: GroupStatusResult | null = null;
    try {
      const { data } = await supabase.rpc("rpc_check_group_status", {
        p_invite_code: null,
      });
      status = (data as unknown as GroupStatusResult) ?? null;
    } catch {
      status = null;
    }

    const requiresBootstrap = status?.requires_bootstrap ?? false;

    return (
      <AppShell hideNav className="flex flex-col">
        <header className="mx-auto flex h-16 w-full max-w-2xl items-center justify-between px-4 sm:px-6">
          <div className="flex items-center gap-2.5">
            <BrandMark />
            <span className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
              {status?.group?.name ?? "Abonman"}
            </span>
          </div>
          <ThemeToggle variant="icon" className="h-9 w-9" />
        </header>

        <div className="mx-auto flex w-full max-w-2xl flex-1 items-center px-4 py-8 sm:px-6">
          <section className="w-full rounded-card border border-hairline bg-surface p-6 sm:p-8">
            <div className="flex items-center gap-2.5">
              <Link2
                className="h-5 w-5 shrink-0 text-accent"
                aria-hidden="true"
              />
              <h1 className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink sm:text-3xl">
                {requiresBootstrap
                  ? "Kurucu Kurulumunu Tamamla"
                  : "Henüz Bir Gruba Bağlı Değilsin"}
              </h1>
            </div>
            <p className="mt-2 max-w-[52ch] text-sm leading-relaxed text-ink-secondary">
              {requiresBootstrap
                ? "Hesabın hazır. İlk grubu oluşturup kurucu yetkisiyle maç açmaya başlamak için kurulumu tamamla."
                : "Maç kadrolarını görmek için grup yöneticisinden aldığın WhatsApp davet bağlantısını aç veya davet kodunla katıl."}
            </p>
            <div className="mt-6 flex flex-wrap gap-3">
              <Link
                href="/kayit"
                className="pressable inline-flex h-11 items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
              >
                <span>
                  {requiresBootstrap
                    ? "Kurucu Hesabı Oluştur"
                    : "Davet Koduyla Katıl"}
                </span>
                <ArrowRight className="h-4 w-4" aria-hidden="true" />
              </Link>
              <Link
                href="/profil"
                className="pressable inline-flex h-11 items-center justify-center rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong"
              >
                Profilim
              </Link>
            </div>
          </section>
        </div>
      </AppShell>
    );
  }

  const groupId = currentMember.group_id;
  const memberRole = normalizeRole(currentMember.role);
  const isAdmin = memberRole === "owner" || memberRole === "admin";
  const serverNowIso = new Date().toISOString();

  // Parallel data load for the Matchday Hub
  const [
    groupRes,
    profileRes,
    venuesRes,
    seasonsRes,
    matchesRes,
    groupMembersRes,
  ] = await Promise.all([
    supabase
      .from("groups")
      .select("id, name, settings")
      .eq("id", groupId)
      .single(),
    supabase
      .from("profiles")
      .select("id, display_name, primary_position, avatar_url")
      .eq("id", user.id)
      .maybeSingle(),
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
      .from("matches")
      .select("*")
      .eq("group_id", groupId)
      .order("kickoff_at", { ascending: false })
      .limit(30),
    supabase
      .from("group_members")
      .select("id, user_id, is_guest, guest_name, guest_position")
      .eq("group_id", groupId),
  ]);

  const group = groupRes.data as Pick<GroupRow, "id" | "name" | "settings"> | null;
  const groupName = group?.name ?? "Abonman";
  const groupSettings = parseGroupSettings(group?.settings);

  const profile = profileRes.data as Pick<
    ProfileRow,
    "id" | "display_name" | "primary_position" | "avatar_url"
  > | null;
  const venues = (venuesRes.data ?? []) as VenueRow[];
  const seasons = (seasonsRes.data ?? []) as SeasonRow[];
  const allMatches = (matchesRes.data ?? []) as MatchRow[];
  const allMembers = (groupMembersRes.data ?? []) as Pick<
    GroupMemberRow,
    "id" | "user_id" | "is_guest" | "guest_name" | "guest_position"
  >[];

  // Fetch profiles for members in this group (compact ~30-player set) + registrations for fetched matches
  const memberUserIds = allMembers
    .map((m) => m.user_id)
    .filter((uid): uid is string => Boolean(uid));
  const matchIds = allMatches.map((m) => m.id);

  const [memberProfilesRes, registrationsRes] = await Promise.all([
    memberUserIds.length > 0
      ? supabase
          .from("profiles")
          .select("id, display_name, avatar_url, primary_position")
          .in("id", memberUserIds)
      : Promise.resolve({ data: [] }),
    matchIds.length > 0
      ? supabase
          .from("match_registrations")
          .select("*")
          .in("match_id", matchIds)
          .order("queue_order", { ascending: true })
      : Promise.resolve({ data: [] }),
  ]);

  const profilesById = new Map<
    string,
    Pick<ProfileRow, "id" | "display_name" | "avatar_url" | "primary_position">
  >();
  for (const p of (memberProfilesRes.data ?? []) as Pick<
    ProfileRow,
    "id" | "display_name" | "avatar_url" | "primary_position"
  >[]) {
    profilesById.set(p.id, p);
  }

  const memberInfoById = new Map<
    string,
    {
      displayName: string;
      avatarUrl: string | null;
      primaryPosition: PlayerPosition;
    }
  >();
  for (const m of allMembers) {
    const p = m.user_id ? profilesById.get(m.user_id) : undefined;
    memberInfoById.set(m.id, {
      displayName: p?.display_name ?? m.guest_name ?? "Oyuncu",
      avatarUrl: p?.avatar_url ?? null,
      primaryPosition: normalizePosition(
        p?.primary_position ?? m.guest_position
      ),
    });
  }

  const venuesById = new Map(venues.map((v) => [v.id, v]));
  const seasonsById = new Map(seasons.map((s) => [s.id, s]));

  const regsByMatchId = new Map<string, RegistrationRow[]>();
  for (const reg of (registrationsRes.data ?? []) as RegistrationRow[]) {
    const list = regsByMatchId.get(reg.match_id) ?? [];
    list.push(reg);
    regsByMatchId.set(reg.match_id, list);
  }

  const buildSummary = (match: MatchRow): HubMatchSummary => {
    const regs = regsByMatchId.get(match.id) ?? [];
    const mainRegs = regs
      .filter((r) => r.status === "main")
      .sort((a, b) => a.queue_order - b.queue_order);
    const waitlistRegs = regs
      .filter((r) => r.status === "waitlist")
      .sort((a, b) => a.queue_order - b.queue_order);
    const declinedCount = regs.filter((r) => r.status === "declined").length;

    const myReg = regs.find((r) => r.member_id === currentMember.id) ?? null;
    const myWaitlistIndex =
      myReg && myReg.status === "waitlist"
        ? waitlistRegs.findIndex((r) => r.member_id === currentMember.id)
        : -1;

    return {
      match,
      venue: match.venue_id ? venuesById.get(match.venue_id) ?? null : null,
      seasonName: match.season_id
        ? seasonsById.get(match.season_id)?.name ?? null
        : null,
      mainCount: mainRegs.length,
      gkMainCount: mainRegs.filter((r) => r.slot_type === "gk").length,
      outfieldMainCount: mainRegs.filter((r) => r.slot_type !== "gk").length,
      waitlistCount: waitlistRegs.length,
      declinedCount,
      mvpDisplayName: match.mvp_member_id
        ? memberInfoById.get(match.mvp_member_id)?.displayName ?? null
        : null,
      myRegistration: myReg
        ? {
            id: myReg.id,
            status: myReg.status,
            slotType: myReg.slot_type === "gk" ? "gk" : "outfield",
            waitlistPosition:
              myWaitlistIndex >= 0 ? myWaitlistIndex + 1 : null,
            team: myReg.team,
          }
        : null,
      previewPlayers: mainRegs.slice(0, 10).map((r) => {
        const info = memberInfoById.get(r.member_id);
        return {
          memberId: r.member_id,
          displayName: info?.displayName ?? "Oyuncu",
          avatarUrl: info?.avatarUrl ?? null,
          slotType: r.slot_type === "gk" ? "gk" : "outfield",
          primaryPosition: info?.primaryPosition ?? "ORT",
        };
      }),
    };
  };

  // Select Next Active Match Hero + Upcoming + Recent Completed
  const nowMs = Date.now();
  const activeMatches = allMatches
    .filter((m) => isMatchActiveStatus(m.status))
    .sort(
      (a, b) =>
        new Date(a.kickoff_at).getTime() - new Date(b.kickoff_at).getTime()
    );

  // Prefer the earliest active match that hasn't ended yet (kickoff within last 3 hours or future)
  const upcomingActive = activeMatches.filter(
    (m) => new Date(m.kickoff_at).getTime() >= nowMs - 3 * 3600 * 1000
  );
  const heroRow =
    upcomingActive[0] ?? activeMatches[activeMatches.length - 1] ?? null;
  const remainingActive = activeMatches.filter((m) => m.id !== heroRow?.id);

  const completedRows = allMatches
    .filter((m) => m.status === "completed")
    .sort(
      (a, b) =>
        new Date(b.kickoff_at).getTime() - new Date(a.kickoff_at).getTime()
    )
    .slice(0, 8);

  const latestMatchForRepeat =
    allMatches.find((m) => m.status !== "cancelled") ?? null;

  return (
    <AppShell
      groupName={groupName}
      pageTitle="Maçlar"
      isAdmin={isAdmin}
      user={{
        displayName:
          profile?.display_name ?? user.email?.split("@")[0] ?? "Oyuncu",
        position: getPositionLabel(profile?.primary_position, true),
        roleLabel: ROLE_LABELS[memberRole],
        role: memberRole,
        isAdmin,
        avatarUrl: profile?.avatar_url ?? null,
      }}
    >
      <MatchHubClient
        groupId={groupId}
        groupSettings={groupSettings}
        isAdmin={isAdmin}
        heroMatch={heroRow ? buildSummary(heroRow) : null}
        upcomingMatches={remainingActive.map(buildSummary)}
        recentMatches={completedRows.map(buildSummary)}
        latestMatchForRepeat={latestMatchForRepeat}
        venues={venues}
        seasons={seasons}
        serverNowIso={serverNowIso}
      />
    </AppShell>
  );
}
