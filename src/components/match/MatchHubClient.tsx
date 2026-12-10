"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  ArrowRight,
  CalendarDays,
  CalendarPlus,
  Check,
  ChevronRight,
  Copy,
  ExternalLink,
  MapPin,
  Plus,
  Repeat,
  Shield,
  Trophy,
} from "lucide-react";
import { toast } from "sonner";
import { Badge, Button, EmptyState } from "@/components/ui";
import { PushSetupBanner } from "@/components/pwa/PushSetupBanner";
import { formatWhatsAppMatchAnnouncement } from "@/lib/whatsapp";
import {
  cn,
  formatMatchDateTime,
  formatShortDate,
  getInitials,
} from "@/lib/utils";
import { useGroupMatchesRealtime } from "@/hooks/useMatchRealtime";
import { CountdownBadge } from "@/components/match/CountdownBadge";
import { MatchActionBar } from "@/components/match/MatchActionBar";
import { CreateMatchSheet } from "@/components/match/CreateMatchSheet";
import {
  getMatchStatusMeta,
  type HubMatchSummary,
  type MatchRow,
  type SeasonRow,
  type VenueRow,
} from "@/components/match/match-helpers";
import type { GroupSettings } from "@/lib/supabase/database.types";

export interface MatchHubClientProps {
  groupId: string;
  groupSettings: GroupSettings;
  isAdmin: boolean;
  heroMatch: HubMatchSummary | null;
  upcomingMatches: HubMatchSummary[];
  recentMatches: HubMatchSummary[];
  latestMatchForRepeat: MatchRow | null;
  venues: VenueRow[];
  seasons: SeasonRow[];
  serverNowIso: string;
}

export function MatchHubClient({
  groupId,
  groupSettings,
  isAdmin,
  heroMatch,
  upcomingMatches,
  recentMatches,
  latestMatchForRepeat,
  venues,
  seasons,
  serverNowIso,
}: MatchHubClientProps) {
  const router = useRouter();
  const [sheetOpen, setSheetOpen] = React.useState(false);
  const [sheetMode, setSheetMode] = React.useState<"create" | "repeat">(
    "create"
  );
  const [copiedHero, setCopiedHero] = React.useState(false);

  const [heroSignupOpen, setHeroSignupOpen] = React.useState<boolean>(() => {
    if (!heroMatch) return true;
    const opensAtMs = new Date(heroMatch.match.signup_opens_at).getTime();
    const nowMs = new Date(serverNowIso).getTime();
    return Number.isNaN(opensAtMs) || opensAtMs <= nowMs;
  });

  React.useEffect(() => {
    if (!heroMatch) return;
    const opensAtMs = new Date(heroMatch.match.signup_opens_at).getTime();
    setHeroSignupOpen(Number.isNaN(opensAtMs) || opensAtMs <= Date.now());
  }, [heroMatch]);

  const handleRealtimeChange = React.useCallback(() => {
    router.refresh();
  }, [router]);

  useGroupMatchesRealtime(groupId, {
    onChange: handleRealtimeChange,
  });

  const openCreateSheet = (mode: "create" | "repeat") => {
    setSheetMode(mode);
    setSheetOpen(true);
  };

  const handleCopyHeroWhatsApp = async () => {
    if (!heroMatch) return;
    const url =
      typeof window !== "undefined"
        ? `${window.location.origin}/mac/${heroMatch.match.id}`
        : `/mac/${heroMatch.match.id}`;
    const text = formatWhatsAppMatchAnnouncement({
      match: heroMatch.match,
      venueName: heroMatch.venue?.name ?? null,
      mapsUrl: heroMatch.venue?.maps_url ?? null,
      mainCount: heroMatch.mainCount,
      waitlistCount: heroMatch.waitlistCount,
      url,
    });

    try {
      await navigator.clipboard.writeText(text);
      setCopiedHero(true);
      toast.success("Maç duyurusu WhatsApp için kopyalandı.");
      setTimeout(() => setCopiedHero(false), 2000);
    } catch {
      toast.error("Panoya kopyalanamadı. Lütfen tekrar dene.");
    }
  };

  const heroCapacity = heroMatch ? heroMatch.match.players_per_side * 2 : 14;
  const heroGkCap = heroMatch?.match.gk_quota_enabled
    ? Math.min(heroMatch.match.gk_quota_count, heroCapacity)
    : 0;
  const heroFillPercent = heroMatch
    ? Math.min(100, Math.round((heroMatch.mainCount / heroCapacity) * 100))
    : 0;
  const heroStatusMeta = heroMatch
    ? getMatchStatusMeta(
        heroMatch.match.status === "scheduled" && heroSignupOpen
          ? "open"
          : heroMatch.match.status
      )
    : null;

  return (
    <div className="space-y-6">
      {/* Admin Toolbar */}
      {isAdmin && (
        <div className="flex flex-wrap items-center justify-between gap-2.5">
          <div className="flex flex-wrap items-center gap-2">
            <Button
              variant="primary"
              size="sm"
              onClick={() => openCreateSheet("create")}
            >
              <Plus className="h-4 w-4" aria-hidden="true" />
              <span>Yeni Maç</span>
            </Button>
            <Button
              variant="secondary"
              size="sm"
              onClick={() =>
                openCreateSheet(latestMatchForRepeat ? "repeat" : "create")
              }
            >
              <Repeat className="h-3.5 w-3.5" aria-hidden="true" />
              <span>Sonraki Haftayı Aç</span>
            </Button>
          </div>
        </div>
      )}

      {/* Compact Web Push Opt-In Banner (auto-hides if already enabled) */}
      <PushSetupBanner compact />

      {/* Next Active Match Hero */}
      {heroMatch ? (
        <section className="rounded-card border border-hairline bg-surface">
          <div className="p-5 sm:p-6">
            {/* Title & Badges */}
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div className="min-w-0 flex-1">
                <Link
                  href={`/mac/${heroMatch.match.id}`}
                  className="group inline-flex items-center gap-2 focus-visible:rounded-control"
                >
                  <h2 className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink group-hover:text-accent sm:text-3xl">
                    {heroMatch.match.title}
                  </h2>
                </Link>

                <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-sm text-ink-secondary">
                  <span className="inline-flex items-center gap-1.5 tabular-nums">
                    <CalendarDays
                      className="h-4 w-4 shrink-0 text-ink-muted"
                      aria-hidden="true"
                    />
                    <span>
                      {formatMatchDateTime(heroMatch.match.kickoff_at, {
                        longWeekday: true,
                      })}
                    </span>
                  </span>

                  {heroMatch.venue && (
                    <span className="inline-flex items-center gap-1.5">
                      <MapPin
                        className="h-4 w-4 shrink-0 text-ink-muted"
                        aria-hidden="true"
                      />
                      {heroMatch.venue.maps_url ? (
                        <a
                          href={heroMatch.venue.maps_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="inline-flex items-center gap-1 font-medium text-ink underline decoration-strong underline-offset-4 hover:text-accent"
                        >
                          <span>{heroMatch.venue.name}</span>
                          <ExternalLink
                            className="h-3.5 w-3.5 text-ink-muted"
                            aria-hidden="true"
                          />
                        </a>
                      ) : (
                        <span>{heroMatch.venue.name}</span>
                      )}
                    </span>
                  )}
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-1.5">
                {heroStatusMeta && (
                  <Badge
                    variant={heroStatusMeta.variant}
                    dot={heroStatusMeta.dot}
                  >
                    {heroStatusMeta.label}
                  </Badge>
                )}
                <Badge variant="neutral">
                  {heroMatch.match.players_per_side}v
                  {heroMatch.match.players_per_side}
                </Badge>
              </div>
            </div>

            {/* Live Scheduled Signup Countdown */}
            {!heroSignupOpen && heroMatch.match.status === "scheduled" && (
              <div className="mt-3">
                <CountdownBadge
                  targetIso={heroMatch.match.signup_opens_at}
                  initialNowIso={serverNowIso}
                  onUnlock={() => {
                    setHeroSignupOpen(true);
                    router.refresh();
                  }}
                />
              </div>
            )}

            {/* Live Fill Progress Bar & Tabular Counters */}
            <div className="mt-5 space-y-2.5 border-t border-hairline pt-4">
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <div className="flex flex-wrap items-baseline gap-2">
                  <span className="font-scoreboard text-3xl font-bold leading-none tabular-nums text-ink">
                    {heroMatch.mainCount}/{heroCapacity}
                  </span>
                  <span className="text-sm font-medium text-ink-secondary">
                    Asil
                  </span>
                  {heroMatch.waitlistCount > 0 && (
                    <span className="text-sm font-medium tabular-nums text-waitlist">
                      · {heroMatch.waitlistCount} Yedek
                    </span>
                  )}
                </div>

                <div className="flex items-center gap-2">
                  {heroMatch.match.gk_quota_enabled && (
                    <Badge variant="info" size="sm">
                      <Shield className="h-3 w-3" aria-hidden="true" />
                      <span>
                        Kaleci {heroMatch.gkMainCount}/{heroGkCap}
                      </span>
                    </Badge>
                  )}
                  <span className="text-xs font-medium tabular-nums text-ink-muted">
                    %{heroFillPercent}
                  </span>
                </div>
              </div>

              <div
                role="progressbar"
                aria-valuenow={heroMatch.mainCount}
                aria-valuemin={0}
                aria-valuemax={heroCapacity}
                aria-label="Asil kadro doluluk oranı"
                className="h-2.5 w-full overflow-hidden rounded-full bg-surface-2"
              >
                <div
                  className={cn(
                    "h-full rounded-full transition-[width,background-color] duration-300 [transition-timing-function:var(--ease-out)]",
                    heroMatch.mainCount >= heroCapacity
                      ? "bg-success"
                      : "bg-accent"
                  )}
                  style={{ width: `${heroFillPercent}%` }}
                />
              </div>

              {/* Joined player initials strip */}
              {heroMatch.previewPlayers.length > 0 && (
                <div className="flex items-center justify-between gap-3 pt-1">
                  <div className="flex items-center">
                    <div className="flex -space-x-2">
                      {heroMatch.previewPlayers.slice(0, 8).map((player) => (
                        <span
                          key={player.memberId}
                          title={player.displayName}
                          className="flex h-7 w-7 items-center justify-center overflow-hidden rounded-full border border-surface bg-surface-2 text-[10px] font-semibold text-ink"
                        >
                          {player.avatarUrl ? (
                            // eslint-disable-next-line @next/next/no-img-element
                            <img
                              src={player.avatarUrl}
                              alt={player.displayName}
                              className="h-full w-full object-cover"
                            />
                          ) : (
                            getInitials(player.displayName)
                          )}
                        </span>
                      ))}
                    </div>
                    {heroMatch.mainCount > 8 && (
                      <span className="ml-2 text-xs font-medium tabular-nums text-ink-muted">
                        +{heroMatch.mainCount - 8}
                      </span>
                    )}
                  </div>

                  <Link
                    href={`/mac/${heroMatch.match.id}`}
                    className="text-xs font-medium text-ink-secondary hover:text-accent"
                  >
                    Kadroyu gör
                  </Link>
                </div>
              )}
            </div>

            {/* 1-Tap Action Bar */}
            <div className="mt-5">
              <MatchActionBar
                match={heroMatch.match}
                groupSettings={groupSettings}
                mainCount={heroMatch.mainCount}
                gkMainCount={heroMatch.gkMainCount}
                outfieldMainCount={heroMatch.outfieldMainCount}
                waitlistCount={heroMatch.waitlistCount}
                myRegistration={heroMatch.myRegistration}
                isAdmin={isAdmin}
                isSignupOpen={heroSignupOpen}
              />
            </div>
          </div>

          {/* Utility Footer */}
          <div className="flex flex-wrap items-center justify-between gap-2 border-t border-hairline px-5 py-3 sm:px-6">
            <Button
              variant="ghost"
              size="sm"
              onClick={() => void handleCopyHeroWhatsApp()}
              className="-ml-2 text-ink-secondary"
            >
              {copiedHero ? (
                <Check className="h-3.5 w-3.5 text-accent" aria-hidden="true" />
              ) : (
                <Copy className="h-3.5 w-3.5" aria-hidden="true" />
              )}
              <span>
                {copiedHero ? "Kopyalandı" : "WhatsApp'a Kopyala"}
              </span>
            </Button>

            <Link
              href={`/mac/${heroMatch.match.id}`}
              className="pressable inline-flex items-center gap-1.5 rounded-control px-2 py-1 text-sm font-semibold text-accent hover:underline"
            >
              <span>Maç Detayı</span>
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
          </div>
        </section>
      ) : (
        <EmptyState
          icon={<CalendarPlus className="h-5 w-5" />}
          title="Aktif maç henüz açılmadı"
          description={
            isAdmin
              ? "Haftalık maçı tek dokunuşla açabilir veya önceki haftanın ayarlarını +7 gün ileriye kopyalayabilirsin."
              : "Yönetici yeni haftanın maçını açtığında burada görünecek ve tek dokunuşla kadroya katılabileceksin."
          }
          action={
            isAdmin ? (
              <Button
                variant="primary"
                onClick={() => openCreateSheet("create")}
              >
                <Plus className="h-4 w-4" aria-hidden="true" />
                <span>Yeni Maç Aç</span>
              </Button>
            ) : undefined
          }
          secondaryAction={
            isAdmin && latestMatchForRepeat ? (
              <Button
                variant="secondary"
                onClick={() => openCreateSheet("repeat")}
              >
                <Repeat className="h-4 w-4" aria-hidden="true" />
                <span>Sonraki Haftayı Aç</span>
              </Button>
            ) : undefined
          }
        />
      )}

      {/* Other Upcoming Matches */}
      {upcomingMatches.length > 0 && (
        <section className="space-y-3">
          <div className="flex items-baseline justify-between gap-2">
            <h2 className="text-base font-semibold text-ink">
              Yaklaşan Diğer Maçlar
            </h2>
            <span className="text-xs tabular-nums text-ink-muted">
              {upcomingMatches.length} maç
            </span>
          </div>

          <div className="divide-y divide-hairline rounded-card border border-hairline bg-surface">
            {upcomingMatches.map((item) => {
              const cap = item.match.players_per_side * 2;
              const statusMeta = getMatchStatusMeta(item.match.status);
              const mySt = item.myRegistration?.status;

              return (
                <Link
                  key={item.match.id}
                  href={`/mac/${item.match.id}`}
                  className="pressable flex items-center justify-between gap-3 px-4 py-3.5 hover:bg-surface-2/60 sm:px-5"
                >
                  <div className="min-w-0 flex-1 space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="truncate text-[15px] font-semibold text-ink">
                        {item.match.title}
                      </span>
                      <Badge variant={statusMeta.variant} size="sm">
                        {statusMeta.label}
                      </Badge>
                      <Badge variant="neutral" size="sm">
                        {item.match.players_per_side}v
                        {item.match.players_per_side}
                      </Badge>
                    </div>
                    <p className="truncate text-xs tabular-nums text-ink-secondary">
                      {formatMatchDateTime(item.match.kickoff_at)}
                      {item.venue ? ` · ${item.venue.name}` : ""}
                    </p>
                  </div>

                  <div className="flex shrink-0 items-center gap-3">
                    <div className="text-right">
                      <div className="font-scoreboard text-lg font-bold leading-none tabular-nums text-ink">
                        {item.mainCount}/{cap}
                      </div>
                      <div className="mt-0.5 text-[11px] tabular-nums text-ink-muted">
                        {mySt === "main" ? (
                          <span className="font-medium text-accent">Asil</span>
                        ) : mySt === "waitlist" ? (
                          <span className="font-medium text-waitlist">
                            Yedek #{item.myRegistration?.waitlistPosition ?? "?"}
                          </span>
                        ) : item.waitlistCount > 0 ? (
                          `${item.waitlistCount} yedek`
                        ) : (
                          `${Math.max(0, cap - item.mainCount)} boş`
                        )}
                      </div>
                    </div>
                    <ChevronRight
                      className="h-4 w-4 text-ink-muted"
                      aria-hidden="true"
                    />
                  </div>
                </Link>
              );
            })}
          </div>
        </section>
      )}

      {/* Recent Completed Matches */}
      {recentMatches.length > 0 && (
        <section className="space-y-3">
          <div className="flex items-baseline justify-between gap-2">
            <h2 className="text-base font-semibold text-ink">
              Son Tamamlanan Maçlar
            </h2>
            <Link
              href="/istatistik"
              className="text-xs font-medium text-ink-secondary hover:text-accent"
            >
              İstatistikler
            </Link>
          </div>

          <div className="divide-y divide-hairline rounded-card border border-hairline bg-surface">
            {recentMatches.map((item) => {
              const hasScore =
                item.match.score_a !== null && item.match.score_b !== null;

              return (
                <Link
                  key={item.match.id}
                  href={`/mac/${item.match.id}`}
                  className="pressable flex items-center justify-between gap-3 px-4 py-3.5 hover:bg-surface-2/60 sm:px-5"
                >
                  <div className="min-w-0 flex-1 space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="truncate text-[15px] font-semibold text-ink">
                        {item.match.title}
                      </span>
                      {item.mvpDisplayName && (
                        <Badge variant="accent" size="sm">
                          <Trophy className="h-3 w-3" aria-hidden="true" />
                          <span className="max-w-[14ch] truncate">
                            {item.mvpDisplayName}
                          </span>
                        </Badge>
                      )}
                    </div>
                    <p className="truncate text-xs tabular-nums text-ink-secondary">
                      {formatShortDate(item.match.kickoff_at)}
                      {item.venue ? ` · ${item.venue.name}` : ""}
                      {" · "}
                      {item.match.players_per_side}v
                      {item.match.players_per_side}
                    </p>
                  </div>

                  <div className="flex shrink-0 items-center gap-3">
                    {hasScore ? (
                      <div className="flex items-center gap-2">
                        <span
                          className="h-2.5 w-2.5 rounded-full border border-strong"
                          style={{ backgroundColor: item.match.team_a_color }}
                          aria-hidden="true"
                        />
                        <span className="font-scoreboard text-xl font-bold tabular-nums text-ink">
                          {item.match.score_a} – {item.match.score_b}
                        </span>
                        <span
                          className="h-2.5 w-2.5 rounded-full border border-strong"
                          style={{ backgroundColor: item.match.team_b_color }}
                          aria-hidden="true"
                        />
                      </div>
                    ) : (
                      <Badge variant="neutral" size="sm">
                        Skor yok
                      </Badge>
                    )}
                    <ChevronRight
                      className="h-4 w-4 text-ink-muted"
                      aria-hidden="true"
                    />
                  </div>
                </Link>
              );
            })}
          </div>
        </section>
      )}

      {/* Create / Repeat Match Sheet */}
      {isAdmin && (
        <CreateMatchSheet
          open={sheetOpen}
          onOpenChange={setSheetOpen}
          mode={sheetMode}
          groupId={groupId}
          groupSettings={groupSettings}
          venues={venues}
          seasons={seasons}
          sourceMatch={sheetMode === "repeat" ? latestMatchForRepeat : null}
        />
      )}
    </div>
  );
}
