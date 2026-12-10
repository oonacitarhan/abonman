"use client";

import * as React from "react";
import Link from "next/link";
import {
  ArrowLeft,
  Award,
  CalendarCheck,
  ChevronRight,
  Clock,
  Handshake,
  PencilLine,
  SlidersHorizontal,
  UserCheck,
  UserX,
} from "lucide-react";
import { toast } from "sonner";
import { Badge, Button, Select } from "@/components/ui";
import {
  getPlayerSeasonAnalyticsAction,
  type PlayerSeasonAnalytics,
} from "@/lib/actions/players";
import type {
  Database,
  GroupSettings,
  PlayerCardRow,
} from "@/lib/supabase/database.types";
import { cn, type PlayerAttributes } from "@/lib/utils";
import { AttributeVoteSheet } from "./AttributeVoteSheet";
import { FifaPlayerCard } from "./FifaPlayerCard";

export interface PlayerProfileClientProps {
  groupId: string;
  initialCard: PlayerCardRow;
  isSelf: boolean;
  existingVote: PlayerAttributes | null;
  groupSettings: GroupSettings;
  seasons: Database["public"]["Tables"]["seasons"]["Row"][];
  initialAnalytics: PlayerSeasonAnalytics;
}

const ALL_TIME_VALUE = "__all_time__";

function FormPill({ outcome }: { outcome: "G" | "B" | "M" }) {
  const styles =
    outcome === "G"
      ? "border-success-border bg-success-subtle text-success"
      : outcome === "B"
        ? "border-waitlist-border bg-waitlist-subtle text-waitlist"
        : "border-danger-border bg-danger-subtle text-danger";

  const label =
    outcome === "G" ? "Galibiyet" : outcome === "B" ? "Beraberlik" : "Mağlubiyet";

  return (
    <span
      title={label}
      aria-label={label}
      className={cn(
        "inline-flex h-8 w-8 items-center justify-center rounded-[8px] border font-scoreboard text-sm font-bold",
        styles
      )}
    >
      {outcome}
    </span>
  );
}

export function PlayerProfileClient({
  groupId,
  initialCard,
  isSelf,
  existingVote: initialExistingVote,
  groupSettings,
  seasons,
  initialAnalytics,
}: PlayerProfileClientProps) {
  const [card, setCard] = React.useState<PlayerCardRow>(initialCard);
  const [existingVote, setExistingVote] =
    React.useState<PlayerAttributes | null>(initialExistingVote);
  const [voteSheetOpen, setVoteSheetOpen] = React.useState(false);

  const [selectedSeasonId, setSelectedSeasonId] = React.useState<string | null>(
    initialAnalytics.seasonId
  );
  const [analyticsCache, setAnalyticsCache] = React.useState<
    Record<string, PlayerSeasonAnalytics>
  >(() => ({
    [initialAnalytics.seasonId ?? ALL_TIME_VALUE]: initialAnalytics,
  }));
  const [isLoadingSeason, startSeasonTransition] = React.useTransition();

  const activeSeason = React.useMemo(
    () => seasons.find((s) => s.is_active) ?? null,
    [seasons]
  );

  const currentAnalytics =
    analyticsCache[selectedSeasonId ?? ALL_TIME_VALUE] ?? initialAnalytics;

  const canVote =
    !isSelf &&
    !card.is_guest &&
    groupSettings.feature_toggles.attribute_cards !== false;

  const showAssists = groupSettings.feature_toggles.assists !== false;
  const showReliability = groupSettings.feature_toggles.reliability !== false;

  const handleSelectSeason = (nextSeasonId: string | null) => {
    setSelectedSeasonId(nextSeasonId);
    const cacheKey = nextSeasonId ?? ALL_TIME_VALUE;
    if (analyticsCache[cacheKey]) {
      return;
    }

    startSeasonTransition(async () => {
      const res = await getPlayerSeasonAnalyticsAction({
        groupId,
        memberId: card.member_id,
        seasonId: nextSeasonId,
      });

      if (!res.ok) {
        toast.error(res.error);
        return;
      }

      setAnalyticsCache((prev) => ({
        ...prev,
        [cacheKey]: res.data,
      }));
    });
  };

  const handleVoteSaved = (
    updatedCard: PlayerCardRow | null,
    savedVote: PlayerAttributes
  ) => {
    if (updatedCard) {
      setCard(updatedCard);
    }
    setExistingVote(savedVote);
  };

  const stats = currentAnalytics.stats;
  const matchesPlayed = stats?.matches_played ?? 0;
  const wins = stats?.wins ?? 0;
  const draws = stats?.draws ?? 0;
  const losses = stats?.losses ?? 0;
  const winRate = stats?.win_rate ?? 0;
  const goals = stats?.goals ?? 0;
  const assists = stats?.assists ?? 0;
  const mvps = stats?.mvps ?? 0;
  const avgRating = stats?.avg_rating ?? null;
  const recentForm = stats?.recent_form ?? [];
  const attendanceRate = stats?.attendance_rate ?? null;
  const lateCancels = stats?.late_cancels ?? 0;
  const noShows = stats?.no_shows ?? 0;
  const topDuos = currentAnalytics.duos.slice(0, 4);

  const hasExtraPastSeasons = seasons.length > 1;
  const seasonSelectOptions = [
    ...seasons.map((s) => ({
      value: s.id,
      label: s.is_active ? `${s.name} (Aktif)` : s.name,
    })),
    { value: ALL_TIME_VALUE, label: "Tüm Zamanlar" },
  ];

  return (
    <div className="space-y-5">
      {/* Back Navigation */}
      <div className="flex items-center justify-between gap-2">
        <Link
          href="/kadro"
          className="pressable inline-flex items-center gap-1.5 rounded-control px-2 py-1.5 -ml-2 text-sm font-medium text-ink-secondary hover:bg-surface-2 hover:text-ink"
        >
          <ArrowLeft className="h-4 w-4" aria-hidden="true" />
          <span>Kadroya Dön</span>
        </Link>

        {isSelf && (
          <Link href="/profil">
            <Button variant="secondary" size="sm">
              <PencilLine className="h-3.5 w-3.5" aria-hidden="true" />
              <span>Profili Düzenle</span>
            </Button>
          </Link>
        )}
      </div>

      {/* Main Split: Collectible FIFA Card (Left) + Season Analytics (Right) */}
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[340px_1fr]">
        {/* Left Column: FIFA Card & Vote CTA */}
        <div className="space-y-3">
          <FifaPlayerCard player={card} />

          {canVote ? (
            <Button
              variant="primary"
              size="lg"
              fullWidth
              onClick={() => setVoteSheetOpen(true)}
            >
              <SlidersHorizontal className="h-4 w-4" aria-hidden="true" />
              <span>
                {existingVote ? "Özellik Oyunu Güncelle" : "Özellikleri Oyla"}
              </span>
            </Button>
          ) : isSelf ? (
            <p className="rounded-control border border-hairline bg-surface px-3.5 py-2.5 text-xs leading-relaxed text-ink-secondary">
              Kendi kartına oy veremezsin — özellik puanların takım arkadaşlarının
              anonim oylarıyla hesaplanır.
            </p>
          ) : card.is_guest ? (
            <p className="rounded-control border border-hairline bg-surface px-3.5 py-2.5 text-xs leading-relaxed text-ink-secondary">
              Misafir oyuncular için özellik oylaması kapalıdır. Üye hesabıyla
              birleştirildiğinde istatistik geçmişi korunur.
            </p>
          ) : null}
        </div>

        {/* Right Column: Season Switcher & Player Analytics */}
        <div
          className={cn(
            "space-y-4 transition-opacity duration-150",
            isLoadingSeason && "opacity-65"
          )}
        >
          {/* Season Switcher + Core Performance Metrics */}
          <section
            aria-label="Oyuncu istatistikleri"
            className="overflow-hidden rounded-card border border-hairline bg-surface"
          >
            {/* Header with Season Switcher */}
            <div className="flex flex-wrap items-center justify-between gap-3 border-b border-hairline px-4 py-3.5 sm:px-5">
              <div>
                <h2 className="text-base font-semibold text-ink">
                  Performans Analizi
                </h2>
                <p className="text-xs text-ink-muted tabular-nums">
                  {currentAnalytics.completedMatchesCount} tamamlanan grup maçı
                </p>
              </div>

              {hasExtraPastSeasons ? (
                <div className="w-full sm:w-52">
                  <Select
                    aria-label="Sezon seçin"
                    value={selectedSeasonId ?? ALL_TIME_VALUE}
                    onChange={(e) =>
                      handleSelectSeason(
                        e.target.value === ALL_TIME_VALUE
                          ? null
                          : e.target.value
                      )
                    }
                    options={seasonSelectOptions}
                  />
                </div>
              ) : (
                <div
                  role="group"
                  aria-label="Dönem seçimi"
                  className="inline-flex items-center gap-1 rounded-[10px] border border-hairline bg-surface-2 p-1"
                >
                  {activeSeason && (
                    <button
                      type="button"
                      onClick={() => handleSelectSeason(activeSeason.id)}
                      aria-pressed={selectedSeasonId === activeSeason.id}
                      className={cn(
                        "pressable h-8 rounded-[7px] px-3 text-xs font-medium",
                        selectedSeasonId === activeSeason.id
                          ? "border border-hairline bg-surface text-ink"
                          : "border border-transparent text-ink-secondary hover:text-ink"
                      )}
                    >
                      Aktif Sezon
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => handleSelectSeason(null)}
                    aria-pressed={selectedSeasonId === null}
                    className={cn(
                      "pressable h-8 rounded-[7px] px-3 text-xs font-medium",
                      selectedSeasonId === null
                        ? "border border-hairline bg-surface text-ink"
                        : "border border-transparent text-ink-secondary hover:text-ink"
                    )}
                  >
                    Tüm Zamanlar
                  </button>
                </div>
              )}
            </div>

            {/* Key Performance Grid (Hairline cells — zero nested cards) */}
            <div
              className={cn(
                "grid grid-cols-2 divide-x divide-y divide-hairline sm:grid-cols-3",
                !showAssists && "sm:grid-cols-5"
              )}
            >
              <div className="p-4">
                <div className="text-xs text-ink-muted">Maç</div>
                <div className="mt-1 font-scoreboard text-3xl font-bold leading-none text-ink tabular-nums">
                  {matchesPlayed}
                </div>
                <div className="mt-1.5 text-[11px] text-ink-secondary tabular-nums">
                  {wins}G · {draws}B · {losses}M
                </div>
              </div>

              <div className="p-4">
                <div className="text-xs text-ink-muted">Galibiyet Oranı</div>
                <div className="mt-1 font-scoreboard text-3xl font-bold leading-none text-success tabular-nums">
                  %{Math.round(winRate)}
                </div>
                <div className="mt-1.5 text-[11px] text-ink-secondary tabular-nums">
                  {matchesPlayed > 0
                    ? `${wins} galibiyet`
                    : "Henüz maç yok"}
                </div>
              </div>

              <div className="p-4">
                <div className="text-xs text-ink-muted">Gol</div>
                <div className="mt-1 font-scoreboard text-3xl font-bold leading-none text-ink tabular-nums">
                  {goals}
                </div>
                <div className="mt-1.5 text-[11px] text-ink-secondary tabular-nums">
                  {matchesPlayed > 0
                    ? `Maç başı ${(goals / matchesPlayed).toFixed(2)}`
                    : "—"}
                </div>
              </div>

              {showAssists && (
                <div className="p-4">
                  <div className="text-xs text-ink-muted">Asist</div>
                  <div className="mt-1 font-scoreboard text-3xl font-bold leading-none text-ink tabular-nums">
                    {assists}
                  </div>
                  <div className="mt-1.5 text-[11px] text-ink-secondary tabular-nums">
                    {matchesPlayed > 0
                      ? `G+A: ${goals + assists}`
                      : "—"}
                  </div>
                </div>
              )}

              <div className="p-4">
                <div className="flex items-center gap-1 text-xs text-ink-muted">
                  <Award className="h-3.5 w-3.5 text-accent" aria-hidden="true" />
                  <span>MVP</span>
                </div>
                <div className="mt-1 font-scoreboard text-3xl font-bold leading-none text-accent tabular-nums">
                  {mvps}
                </div>
                <div className="mt-1.5 text-[11px] text-ink-secondary">
                  Maçın Oyuncusu
                </div>
              </div>

              <div className="p-4">
                <div className="text-xs text-ink-muted">Ort. Maç Puanı</div>
                <div className="mt-1 font-scoreboard text-3xl font-bold leading-none text-ink tabular-nums">
                  {avgRating !== null ? avgRating.toFixed(1) : "—"}
                </div>
                <div className="mt-1.5 text-[11px] text-ink-secondary">
                  10 üzerinden
                </div>
              </div>
            </div>

            {/* Recent Form Strip */}
            <div className="flex flex-wrap items-center justify-between gap-3 border-t border-hairline px-4 py-3.5 sm:px-5">
              <div>
                <h3 className="text-sm font-semibold text-ink">Son Form</h3>
                <p className="text-xs text-ink-muted">
                  Son 5 tamamlanan maç (en yeni sağda)
                </p>
              </div>

              {recentForm.length > 0 ? (
                <div className="flex items-center gap-1.5">
                  {recentForm.map((outcome, index) => (
                    <FormPill key={`${outcome}-${index}`} outcome={outcome} />
                  ))}
                </div>
              ) : (
                <div className="flex items-center gap-2 text-xs text-ink-muted">
                  <span>Bu dönemde tamamlanan maç bulunmuyor.</span>
                  {selectedSeasonId !== null && (
                    <button
                      type="button"
                      onClick={() => handleSelectSeason(null)}
                      className="pressable font-semibold text-accent hover:underline"
                    >
                      Tüm Zamanlar
                    </button>
                  )}
                </div>
              )}
            </div>
          </section>

          {/* Best Teammate Duo (En İyi İkili / Uyum) */}
          <section
            aria-label="En iyi ikili ve takım uyumu"
            className="overflow-hidden rounded-card border border-hairline bg-surface"
          >
            <div className="flex items-center justify-between gap-2 border-b border-hairline px-4 py-3.5 sm:px-5">
              <div className="flex items-center gap-2">
                <Handshake
                  className="h-4 w-4 text-accent"
                  aria-hidden="true"
                />
                <h2 className="text-base font-semibold text-ink">
                  En İyi İkili (Uyum)
                </h2>
              </div>
              <span className="text-xs text-ink-muted">En az 2 ortak maç</span>
            </div>

            {topDuos.length === 0 ? (
              <div className="px-4 py-6 text-sm text-ink-secondary sm:px-5">
                Aynı takımda en az 2 maç tamamlandığında en uyumlu takım
                arkadaşları burada listelenir.
              </div>
            ) : (
              <ul className="divide-y divide-hairline">
                {topDuos.map((duo, idx) => {
                  const isA = duo.member_a_id === card.member_id;
                  const partnerId = isA ? duo.member_b_id : duo.member_a_id;
                  const partnerName = isA
                    ? duo.member_b_name
                    : duo.member_a_name;

                  return (
                    <li key={`${duo.member_a_id}-${duo.member_b_id}`}>
                      <Link
                        href={`/oyuncu/${partnerId}`}
                        className="pressable group flex items-center justify-between gap-3 px-4 py-3 hover:bg-surface-2/75 sm:px-5"
                      >
                        <div className="min-w-0 flex-1">
                          <div className="flex items-center gap-2">
                            <span className="truncate text-sm font-semibold text-ink">
                              {partnerName}
                            </span>
                            {idx === 0 && (
                              <Badge variant="accent" size="sm">
                                En İyi Uyum
                              </Badge>
                            )}
                          </div>
                          <div className="mt-0.5 text-xs text-ink-secondary tabular-nums">
                            {duo.matches_together} ortak maç · {duo.wins}G{" "}
                            {duo.draws}B {duo.losses}M
                          </div>
                        </div>

                        <div className="flex shrink-0 items-center gap-2.5">
                          <div className="text-right">
                            <div className="font-scoreboard text-xl font-bold leading-none text-success tabular-nums">
                              %{Math.round(duo.win_rate)}
                            </div>
                            <div className="text-[10px] text-ink-muted">
                              Galibiyet
                            </div>
                          </div>
                          <ChevronRight
                            className="h-4 w-4 text-ink-muted transition-transform duration-150 group-hover:translate-x-0.5"
                            aria-hidden="true"
                          />
                        </div>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            )}
          </section>

          {/* Attendance & Reliability Metrics */}
          {showReliability && (
            <section
              aria-label="Katılım ve güvenilirlik"
              className="overflow-hidden rounded-card border border-hairline bg-surface"
            >
              <div className="flex items-center gap-2 border-b border-hairline px-4 py-3.5 sm:px-5">
                <CalendarCheck
                  className="h-4 w-4 text-success"
                  aria-hidden="true"
                />
                <h2 className="text-base font-semibold text-ink">
                  Katılım ve Güvenilirlik
                </h2>
              </div>

              <div className="grid grid-cols-1 divide-y divide-hairline sm:grid-cols-3 sm:divide-x sm:divide-y-0">
                <div className="p-4 sm:px-5">
                  <div className="flex items-center gap-1.5 text-xs text-ink-muted">
                    <UserCheck className="h-3.5 w-3.5 text-success" aria-hidden="true" />
                    <span>Katılım Oranı</span>
                  </div>
                  <div className="mt-1.5 font-scoreboard text-3xl font-bold leading-none text-ink tabular-nums">
                    {attendanceRate !== null
                      ? `%${Math.round(attendanceRate)}`
                      : "—"}
                  </div>
                  {attendanceRate !== null && (
                    <div className="mt-2.5 h-1.5 w-full overflow-hidden rounded-full bg-surface-2">
                      <div
                        className={cn(
                          "h-full rounded-full",
                          attendanceRate >= 85
                            ? "bg-success"
                            : attendanceRate >= 65
                              ? "bg-waitlist"
                              : "bg-danger"
                        )}
                        style={{
                          width: `${Math.max(4, Math.min(100, attendanceRate))}%`,
                        }}
                      />
                    </div>
                  )}
                </div>

                <div className="p-4 sm:px-5">
                  <div className="flex items-center gap-1.5 text-xs text-ink-muted">
                    <Clock className="h-3.5 w-3.5 text-waitlist" aria-hidden="true" />
                    <span>Son Dakika İptal</span>
                  </div>
                  <div
                    className={cn(
                      "mt-1.5 font-scoreboard text-3xl font-bold leading-none tabular-nums",
                      lateCancels > 0 ? "text-waitlist" : "text-ink"
                    )}
                  >
                    {lateCancels}
                  </div>
                  <p className="mt-1.5 text-[11px] text-ink-secondary">
                    Maça {groupSettings.late_cancel_hours} saatten az kala iptal
                  </p>
                </div>

                <div className="p-4 sm:px-5">
                  <div className="flex items-center gap-1.5 text-xs text-ink-muted">
                    <UserX className="h-3.5 w-3.5 text-danger" aria-hidden="true" />
                    <span>Gelmedi</span>
                  </div>
                  <div
                    className={cn(
                      "mt-1.5 font-scoreboard text-3xl font-bold leading-none tabular-nums",
                      noShows > 0 ? "text-danger" : "text-ink"
                    )}
                  >
                    {noShows}
                  </div>
                  <p className="mt-1.5 text-[11px] text-ink-secondary">
                    Haber vermeden maça katılmama
                  </p>
                </div>
              </div>
            </section>
          )}
        </div>
      </div>

      {/* Anonymous Attribute Voting Bottom Sheet */}
      {canVote && (
        <AttributeVoteSheet
          open={voteSheetOpen}
          onOpenChange={setVoteSheetOpen}
          groupId={groupId}
          target={card}
          existingVote={existingVote}
          onVoteSaved={handleVoteSaved}
        />
      )}
    </div>
  );
}
