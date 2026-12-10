"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  ArrowLeft,
  CalendarDays,
  ExternalLink,
  MapPin,
  Radio,
  Shield,
} from "lucide-react";
import {
  Badge,
  Tabs,
  TabsContent,
  TabsList,
  TabsTrigger,
} from "@/components/ui";
import { cn, formatMatchDateTime } from "@/lib/utils";
import { useMatchRealtime } from "@/hooks/useMatchRealtime";
import { CountdownBadge } from "@/components/match/CountdownBadge";
import { MatchActionBar } from "@/components/match/MatchActionBar";
import { MatchRosterTab } from "@/components/match/MatchRosterTab";
import { MatchTeamsTab } from "@/components/teams/MatchTeamsTab";
import { MatchPostGameTab } from "@/components/stats/MatchPostGameTab";
import {
  computeCapacityStats,
  getMatchStatusMeta,
  getWaitlistPosition,
  type ActivityLogRow,
  type GroupMemberOption,
  type MatchRow,
  type SeasonRow,
  type VenueRow,
} from "@/components/match/match-helpers";
import type {
  GroupSettings,
  MatchGoalWithNames,
  MatchRegistrationWithProfile,
  PlayerCardRow,
} from "@/lib/supabase/database.types";

export interface MatchDetailClientProps {
  match: MatchRow;
  venue: VenueRow | null;
  seasonName: string | null;
  registrations: MatchRegistrationWithProfile[];
  activityLogs: ActivityLogRow[];
  goals: MatchGoalWithNames[];
  playerCards: PlayerCardRow[];
  groupMembers: GroupMemberOption[];
  currentMemberId: string | null;
  isAdmin: boolean;
  groupSettings: GroupSettings;
  venues: VenueRow[];
  seasons: SeasonRow[];
  initialTab?: "roster" | "teams" | "postgame";
  serverNowIso: string;
}

export function MatchDetailClient({
  match,
  venue,
  seasonName,
  registrations,
  activityLogs,
  goals,
  playerCards,
  groupMembers,
  currentMemberId,
  isAdmin,
  groupSettings,
  venues,
  seasons,
  initialTab = "roster",
  serverNowIso,
}: MatchDetailClientProps) {
  const router = useRouter();
  const [activeTab, setActiveTab] = React.useState<string>(initialTab);
  const [isSignupOpen, setIsSignupOpen] = React.useState<boolean>(() => {
    const opensAtMs = new Date(match.signup_opens_at).getTime();
    const nowMs = new Date(serverNowIso).getTime();
    return Number.isNaN(opensAtMs) || opensAtMs <= nowMs;
  });

  // Reset signup open state if admin updates signup_opens_at
  React.useEffect(() => {
    const opensAtMs = new Date(match.signup_opens_at).getTime();
    setIsSignupOpen(Number.isNaN(opensAtMs) || opensAtMs <= Date.now());
  }, [match.signup_opens_at]);

  const handleRealtimeChange = React.useCallback(() => {
    router.refresh();
  }, [router]);

  const { connectionStatus } = useMatchRealtime(match.id, {
    onChange: handleRealtimeChange,
  });

  const stats = React.useMemo(
    () => computeCapacityStats(match, registrations),
    [match, registrations]
  );

  const myRegRow = React.useMemo(() => {
    if (!currentMemberId) return null;
    return registrations.find((r) => r.member_id === currentMemberId) ?? null;
  }, [registrations, currentMemberId]);

  const myRegistration = React.useMemo(() => {
    if (!myRegRow) return null;
    return {
      status: myRegRow.status,
      slotType: (myRegRow.slot_type === "gk" ? "gk" : "outfield") as
        | "outfield"
        | "gk",
      waitlistPosition:
        myRegRow.status === "waitlist" && currentMemberId
          ? getWaitlistPosition(registrations, currentMemberId)
          : null,
    };
  }, [myRegRow, registrations, currentMemberId]);

  const statusMeta = getMatchStatusMeta(
    match.status === "scheduled" && isSignupOpen ? "open" : match.status
  );

  const fillPercent = Math.min(
    100,
    stats.capacity > 0 ? Math.round((stats.main.length / stats.capacity) * 100) : 0
  );

  const hasScore = match.score_a !== null && match.score_b !== null;

  return (
    <div className="space-y-5">
      {/* Top breadcrumb & live indicator */}
      <div className="flex items-center justify-between gap-3">
        <Link
          href="/"
          className="pressable inline-flex items-center gap-1.5 rounded-control py-1 text-sm font-medium text-ink-secondary hover:text-ink"
        >
          <ArrowLeft className="h-4 w-4" aria-hidden="true" />
          <span>Maçlara Dön</span>
        </Link>

        {connectionStatus === "connected" && (
          <span
            className="inline-flex items-center gap-1.5 text-xs font-medium text-ink-muted"
            title="Kadro değişiklikleri anlık olarak güncellenir"
          >
            <Radio
              className="h-3.5 w-3.5 text-accent"
              aria-hidden="true"
            />
            <span>Canlı</span>
          </span>
        )}
      </div>

      {/* Match Header Surface */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0 flex-1">
            <h1 className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink sm:text-3xl">
              {match.title}
            </h1>
            <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-sm text-ink-secondary">
              <span className="inline-flex items-center gap-1.5 tabular-nums">
                <CalendarDays
                  className="h-4 w-4 shrink-0 text-ink-muted"
                  aria-hidden="true"
                />
                <span>
                  {formatMatchDateTime(match.kickoff_at, { longWeekday: true })}
                </span>
              </span>

              {venue && (
                <span className="inline-flex items-center gap-1.5">
                  <MapPin
                    className="h-4 w-4 shrink-0 text-ink-muted"
                    aria-hidden="true"
                  />
                  {venue.maps_url ? (
                    <a
                      href={venue.maps_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="inline-flex items-center gap-1 font-medium text-ink underline decoration-strong underline-offset-4 hover:text-accent"
                    >
                      <span>{venue.name}</span>
                      <ExternalLink
                        className="h-3.5 w-3.5 text-ink-muted"
                        aria-hidden="true"
                      />
                    </a>
                  ) : (
                    <span>{venue.name}</span>
                  )}
                </span>
              )}

              {seasonName && (
                <span className="text-xs text-ink-muted">{seasonName}</span>
              )}
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-1.5">
            <Badge variant={statusMeta.variant} dot={statusMeta.dot}>
              {statusMeta.label}
            </Badge>
            <Badge variant="neutral">
              {match.players_per_side}v{match.players_per_side}
            </Badge>
          </div>
        </div>

        {/* Live countdown when scheduled */}
        {!isSignupOpen && match.status === "scheduled" && (
          <div className="mt-3">
            <CountdownBadge
              targetIso={match.signup_opens_at}
              initialNowIso={serverNowIso}
              onUnlock={() => {
                setIsSignupOpen(true);
                router.refresh();
              }}
            />
          </div>
        )}

        {/* Scoreboard banner for completed matches OR live capacity bar for active matches */}
        {match.status === "completed" && hasScore ? (
          <div className="mt-5 flex items-center justify-center gap-5 border-y border-hairline py-4">
            <div className="flex min-w-0 flex-1 items-center justify-end gap-2">
              <span className="truncate text-sm font-semibold text-ink sm:text-base">
                {match.team_a_name}
              </span>
              <span
                className="h-3.5 w-3.5 shrink-0 rounded-full border border-strong"
                style={{ backgroundColor: match.team_a_color }}
                aria-hidden="true"
              />
            </div>

            <div className="font-scoreboard text-3xl font-extrabold tabular-nums text-ink sm:text-4xl">
              {match.score_a} – {match.score_b}
            </div>

            <div className="flex min-w-0 flex-1 items-center gap-2">
              <span
                className="h-3.5 w-3.5 shrink-0 rounded-full border border-strong"
                style={{ backgroundColor: match.team_b_color }}
                aria-hidden="true"
              />
              <span className="truncate text-sm font-semibold text-ink sm:text-base">
                {match.team_b_name}
              </span>
            </div>
          </div>
        ) : (
          <div className="mt-5 space-y-2 border-t border-hairline pt-4">
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <div className="flex flex-wrap items-baseline gap-2">
                <span className="font-scoreboard text-2xl font-bold tabular-nums text-ink">
                  {stats.main.length}/{stats.capacity}
                </span>
                <span className="text-sm font-medium text-ink-secondary">
                  Asil
                </span>
                {stats.waitlist.length > 0 && (
                  <span className="text-sm font-medium tabular-nums text-waitlist">
                    · {stats.waitlist.length} Yedek
                  </span>
                )}
              </div>

              {match.gk_quota_enabled && (
                <span className="inline-flex items-center gap-1 text-xs font-medium tabular-nums text-info">
                  <Shield className="h-3.5 w-3.5" aria-hidden="true" />
                  <span>
                    Kaleci {stats.gkMainCount}/{stats.gkCap}
                  </span>
                </span>
              )}
            </div>

            <div
              role="progressbar"
              aria-valuenow={stats.main.length}
              aria-valuemin={0}
              aria-valuemax={stats.capacity}
              aria-label="Asil kadro doluluk oranı"
              className="h-2 w-full overflow-hidden rounded-full bg-surface-2"
            >
              <div
                className={cn(
                  "h-full rounded-full transition-[width,background-color] duration-300 [transition-timing-function:var(--ease-out)]",
                  stats.isFull ? "bg-success" : "bg-accent"
                )}
                style={{ width: `${fillPercent}%` }}
              />
            </div>
          </div>
        )}

        {/* 1-tap Primary Action Bar */}
        {match.status !== "completed" && (
          <div className="mt-4">
            <MatchActionBar
              match={match}
              groupSettings={groupSettings}
              mainCount={stats.main.length}
              gkMainCount={stats.gkMainCount}
              outfieldMainCount={stats.outfieldMainCount}
              waitlistCount={stats.waitlist.length}
              myRegistration={myRegistration}
              isAdmin={isAdmin}
              isSignupOpen={isSignupOpen}
            />
          </div>
        )}
      </section>

      {/* 3 Primary Match Tabs */}
      <Tabs value={activeTab} onValueChange={setActiveTab}>
        <TabsList fullWidth>
          <TabsTrigger value="roster" count={stats.main.length}>
            Kadro &amp; Yedekler
          </TabsTrigger>
          <TabsTrigger value="teams">Takımlar &amp; Saha</TabsTrigger>
          <TabsTrigger value="postgame">Skor &amp; Oylama</TabsTrigger>
        </TabsList>

        <TabsContent value="roster">
          <MatchRosterTab
            match={match}
            venue={venue}
            registrations={registrations}
            activityLogs={activityLogs}
            groupMembers={groupMembers}
            currentMemberId={currentMemberId}
            isAdmin={isAdmin}
            groupSettings={groupSettings}
            venues={venues}
            seasons={seasons}
          />
        </TabsContent>

        <TabsContent value="teams">
          <MatchTeamsTab
            match={match}
            registrations={registrations}
            playerCards={playerCards}
            isAdmin={isAdmin}
            groupSettings={groupSettings}
            venueName={venue?.name ?? null}
          />
        </TabsContent>

        <TabsContent value="postgame">
          <MatchPostGameTab
            match={match}
            registrations={registrations}
            goals={goals}
            currentMemberId={currentMemberId}
            isAdmin={isAdmin}
            groupSettings={groupSettings}
            venueName={venue?.name ?? null}
          />
        </TabsContent>
      </Tabs>
    </div>
  );
}
