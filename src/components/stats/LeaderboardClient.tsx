"use client";

import * as React from "react";
import Link from "next/link";
import {
  BarChart3,
  Calendar,
  Handshake,
  Search,
  ShieldCheck,
  Target,
  Trophy,
  Users,
  X,
} from "lucide-react";
import { toast } from "sonner";
import {
  Badge,
  Button,
  EmptyState,
  Input,
  PositionBadge,
  RosterRowSkeleton,
  Tabs,
  TabsContent,
  TabsList,
  TabsTrigger,
} from "@/components/ui";
import { getLeaderboardAction } from "@/lib/actions/stats";
import type {
  Database,
  FeatureToggles,
  LeaderboardPlayer,
  LeaderboardResult,
} from "@/lib/supabase/database.types";
import { cn, formatShortDate, getInitials } from "@/lib/utils";

type SeasonRow = Database["public"]["Tables"]["seasons"]["Row"];

export interface LeaderboardClientProps {
  groupId: string;
  seasons: SeasonRow[];
  initialSeasonId: string | null;
  initialData: LeaderboardResult;
  featureToggles: FeatureToggles;
  currentMemberId: string | null;
  initialTab?: string;
}

type LeaderboardTab = "genel" | "gol" | "puan" | "ikililer" | "guven";
type GeneralSort = "wins" | "win_rate" | "matches";
type ScoringSort = "ga" | "goals" | "assists" | "rate";
type RatingSort = "avg_rating" | "mvps";
type DuoSort = "win_rate" | "wins" | "matches";
type ReliabilitySort = "attendance" | "late_cancels" | "no_shows";

const VALID_TABS: ReadonlySet<string> = new Set([
  "genel",
  "gol",
  "puan",
  "ikililer",
  "guven",
]);

function FormChips({ form }: { form: ("G" | "B" | "M")[] }) {
  if (!form || form.length === 0) {
    return <span className="text-xs text-ink-muted">—</span>;
  }
  return (
    <div
      className="flex items-center gap-1"
      aria-label={`Son form: ${form.join(", ")}`}
    >
      {form.slice(-5).map((result, idx) => (
        <span
          key={`${result}-${idx}`}
          className={cn(
            "inline-flex h-5 w-5 items-center justify-center rounded-[5px] text-[10px] font-bold leading-none tabular-nums",
            result === "G" && "bg-success-subtle text-success",
            result === "B" && "bg-waitlist-subtle text-waitlist",
            result === "M" && "bg-danger-subtle text-danger"
          )}
        >
          {result}
        </span>
      ))}
    </div>
  );
}

function PlayerIdentity({
  player,
  subtitle,
  highlightSelf,
}: {
  player: LeaderboardPlayer;
  subtitle?: string;
  highlightSelf?: boolean;
}) {
  return (
    <div className="flex min-w-0 items-center gap-2.5">
      <span
        className={cn(
          "flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-xs font-semibold",
          highlightSelf
            ? "bg-accent-subtle text-accent"
            : "bg-surface-2 text-ink"
        )}
      >
        {getInitials(player.display_name)}
      </span>
      <div className="min-w-0">
        <div className="flex items-center gap-1.5">
          <span className="truncate text-sm font-semibold text-ink">
            {player.display_name}
          </span>
          <PositionBadge position={player.primary_position} size="sm" />
          {player.is_guest && (
            <span className="shrink-0 text-[11px] font-medium text-ink-muted">
              Misafir
            </span>
          )}
        </div>
        {subtitle && (
          <p className="mt-0.5 truncate text-xs text-ink-secondary tabular-nums">
            {subtitle}
          </p>
        )}
      </div>
    </div>
  );
}

function SortPills<T extends string>({
  value,
  onChange,
  options,
}: {
  value: T;
  onChange: (next: T) => void;
  options: ReadonlyArray<{ value: T; label: string }>;
}) {
  return (
    <div className="flex flex-wrap items-center gap-1.5">
      {options.map((opt) => {
        const active = value === opt.value;
        return (
          <button
            key={opt.value}
            type="button"
            onClick={() => onChange(opt.value)}
            aria-pressed={active}
            className={cn(
              "pressable h-8 rounded-full border px-3 text-xs font-medium",
              active
                ? "border-accent-border bg-accent-subtle text-accent"
                : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
            )}
          >
            {opt.label}
          </button>
        );
      })}
    </div>
  );
}

export function LeaderboardClient({
  groupId,
  seasons,
  initialSeasonId,
  initialData,
  featureToggles,
  currentMemberId,
  initialTab,
}: LeaderboardClientProps) {
  const [selectedSeasonId, setSelectedSeasonId] = React.useState<string | null>(
    initialSeasonId
  );
  const [data, setData] = React.useState<LeaderboardResult>(initialData);
  const [isLoadingSeason, setIsLoadingSeason] = React.useState(false);

  const [activeTab, setActiveTab] = React.useState<LeaderboardTab>(
    initialTab && VALID_TABS.has(initialTab)
      ? (initialTab as LeaderboardTab)
      : "genel"
  );
  const [searchQuery, setSearchQuery] = React.useState("");
  const [minThreeMatches, setMinThreeMatches] = React.useState(false);

  const [generalSort, setGeneralSort] = React.useState<GeneralSort>("wins");
  const [scoringSort, setScoringSort] = React.useState<ScoringSort>("ga");
  const [ratingSort, setRatingSort] = React.useState<RatingSort>("avg_rating");
  const [duoSort, setDuoSort] = React.useState<DuoSort>("win_rate");
  const [onlyMyDuos, setOnlyMyDuos] = React.useState(false);
  const [reliabilitySort, setReliabilitySort] =
    React.useState<ReliabilitySort>("attendance");

  const assistsEnabled = featureToggles.assists !== false;
  const votingEnabled = featureToggles.voting !== false;

  const selectedSeason = React.useMemo(
    () => seasons.find((s) => s.id === selectedSeasonId) ?? null,
    [seasons, selectedSeasonId]
  );

  const handleSelectSeason = async (nextSeasonId: string | null) => {
    if (nextSeasonId === selectedSeasonId && !isLoadingSeason) return;
    setSelectedSeasonId(nextSeasonId);
    setIsLoadingSeason(true);

    // Reflect season cleanly in URL without full navigation reload
    if (typeof window !== "undefined") {
      const url = new URL(window.location.href);
      if (nextSeasonId) {
        url.searchParams.set("sezon", nextSeasonId);
      } else {
        url.searchParams.set("sezon", "tum");
      }
      window.history.replaceState({}, "", url.toString());
    }

    const res = await getLeaderboardAction({
      groupId,
      seasonId: nextSeasonId,
    });

    if (!res.ok) {
      toast.error(res.error);
    } else {
      setData(res.data);
    }
    setIsLoadingSeason(false);
  };

  const normalizedQuery = searchQuery.trim().toLocaleLowerCase("tr-TR");
  const matchesSearch = React.useCallback(
    (name: string, username?: string | null) => {
      if (!normalizedQuery) return true;
      return (
        name.toLocaleLowerCase("tr-TR").includes(normalizedQuery) ||
        (username?.toLocaleLowerCase("tr-TR").includes(normalizedQuery) ?? false)
      );
    },
    [normalizedQuery]
  );

  const totalGoals = React.useMemo(
    () => data.players.reduce((sum, p) => sum + p.goals, 0),
    [data.players]
  );

  const activePlayersCount = React.useMemo(
    () => data.players.filter((p) => p.matches_played > 0).length,
    [data.players]
  );

  const canUseMinFilter = data.completed_matches_count >= 3;

  // Filtered & sorted datasets per tab
  const generalRows = React.useMemo(() => {
    const base = data.players.filter((p) => {
      if (!matchesSearch(p.display_name, p.username)) return false;
      if (minThreeMatches && canUseMinFilter && p.matches_played < 3) {
        return false;
      }
      return p.matches_played > 0;
    });

    return [...base].sort((a, b) => {
      if (generalSort === "win_rate") {
        if (b.win_rate !== a.win_rate) return b.win_rate - a.win_rate;
        if (b.wins !== a.wins) return b.wins - a.wins;
      } else if (generalSort === "matches") {
        if (b.matches_played !== a.matches_played) {
          return b.matches_played - a.matches_played;
        }
        if (b.wins !== a.wins) return b.wins - a.wins;
      } else {
        if (b.wins !== a.wins) return b.wins - a.wins;
        if (b.win_rate !== a.win_rate) return b.win_rate - a.win_rate;
      }
      return a.display_name.localeCompare(b.display_name, "tr-TR");
    });
  }, [data.players, matchesSearch, minThreeMatches, canUseMinFilter, generalSort]);

  const scoringRows = React.useMemo(() => {
    const base = data.players.filter((p) => {
      if (!matchesSearch(p.display_name, p.username)) return false;
      if (minThreeMatches && canUseMinFilter && p.matches_played < 3) {
        return false;
      }
      return p.goals > 0 || p.assists > 0 || p.matches_played > 0;
    });

    const contrib = (p: LeaderboardPlayer) =>
      assistsEnabled ? p.goals + p.assists : p.goals;
    const rate = (p: LeaderboardPlayer) =>
      p.matches_played > 0 ? contrib(p) / p.matches_played : 0;

    return [...base].sort((a, b) => {
      if (scoringSort === "goals") {
        if (b.goals !== a.goals) return b.goals - a.goals;
        if (b.assists !== a.assists) return b.assists - a.assists;
      } else if (scoringSort === "assists") {
        if (b.assists !== a.assists) return b.assists - a.assists;
        if (b.goals !== a.goals) return b.goals - a.goals;
      } else if (scoringSort === "rate") {
        const diff = rate(b) - rate(a);
        if (Math.abs(diff) > 0.0001) return diff;
        if (contrib(b) !== contrib(a)) return contrib(b) - contrib(a);
      } else {
        if (contrib(b) !== contrib(a)) return contrib(b) - contrib(a);
        if (b.goals !== a.goals) return b.goals - a.goals;
      }
      return a.display_name.localeCompare(b.display_name, "tr-TR");
    });
  }, [
    data.players,
    matchesSearch,
    minThreeMatches,
    canUseMinFilter,
    scoringSort,
    assistsEnabled,
  ]);

  const ratingRows = React.useMemo(() => {
    const base = data.players.filter((p) => {
      if (!matchesSearch(p.display_name, p.username)) return false;
      if (minThreeMatches && canUseMinFilter && p.matches_played < 3) {
        return false;
      }
      return p.avg_rating !== null || p.mvps > 0 || p.matches_played > 0;
    });

    return [...base].sort((a, b) => {
      if (ratingSort === "mvps") {
        if (b.mvps !== a.mvps) return b.mvps - a.mvps;
        const ra = a.avg_rating ?? -1;
        const rb = b.avg_rating ?? -1;
        if (rb !== ra) return rb - ra;
      } else {
        const ra = a.avg_rating ?? -1;
        const rb = b.avg_rating ?? -1;
        if (rb !== ra) return rb - ra;
        if (b.mvps !== a.mvps) return b.mvps - a.mvps;
      }
      return a.display_name.localeCompare(b.display_name, "tr-TR");
    });
  }, [data.players, matchesSearch, minThreeMatches, canUseMinFilter, ratingSort]);

  const duoRows = React.useMemo(() => {
    const base = data.duos.filter((d) => {
      if (onlyMyDuos && currentMemberId) {
        if (
          d.member_a_id !== currentMemberId &&
          d.member_b_id !== currentMemberId
        ) {
          return false;
        }
      }
      if (!normalizedQuery) return true;
      return (
        d.member_a_name.toLocaleLowerCase("tr-TR").includes(normalizedQuery) ||
        d.member_b_name.toLocaleLowerCase("tr-TR").includes(normalizedQuery)
      );
    });

    return [...base].sort((a, b) => {
      if (duoSort === "wins") {
        if (b.wins !== a.wins) return b.wins - a.wins;
        if (b.win_rate !== a.win_rate) return b.win_rate - a.win_rate;
      } else if (duoSort === "matches") {
        if (b.matches_together !== a.matches_together) {
          return b.matches_together - a.matches_together;
        }
        if (b.win_rate !== a.win_rate) return b.win_rate - a.win_rate;
      } else {
        if (b.win_rate !== a.win_rate) return b.win_rate - a.win_rate;
        if (b.wins !== a.wins) return b.wins - a.wins;
      }
      return b.matches_together - a.matches_together;
    });
  }, [data.duos, onlyMyDuos, currentMemberId, normalizedQuery, duoSort]);

  const reliabilityRows = React.useMemo(() => {
    const base = data.players.filter((p) => {
      if (!matchesSearch(p.display_name, p.username)) return false;
      return (
        p.matches_played > 0 || p.late_cancels > 0 || p.no_shows > 0
      );
    });

    return [...base].sort((a, b) => {
      if (reliabilitySort === "late_cancels") {
        if (b.late_cancels !== a.late_cancels) {
          return b.late_cancels - a.late_cancels;
        }
        if (b.no_shows !== a.no_shows) return b.no_shows - a.no_shows;
      } else if (reliabilitySort === "no_shows") {
        if (b.no_shows !== a.no_shows) return b.no_shows - a.no_shows;
        if (b.late_cancels !== a.late_cancels) {
          return b.late_cancels - a.late_cancels;
        }
      } else {
        const aa = a.attendance_rate ?? -1;
        const ab = b.attendance_rate ?? -1;
        if (ab !== aa) return ab - aa;
        if (b.matches_played !== a.matches_played) {
          return b.matches_played - a.matches_played;
        }
      }
      return a.display_name.localeCompare(b.display_name, "tr-TR");
    });
  }, [data.players, matchesSearch, reliabilitySort]);

  const hasAnyCompletedMatches = data.completed_matches_count > 0;

  return (
    <div className="space-y-5">
      {/* Season Selector Pills */}
      <div
        role="group"
        aria-label="Sezon seçimi"
        className="scroll-contain -mx-4 flex items-center gap-2 overflow-x-auto px-4 pb-1 lg:mx-0 lg:flex-wrap lg:px-0"
      >
        {seasons.map((season) => {
          const active = selectedSeasonId === season.id;
          return (
            <button
              key={season.id}
              type="button"
              onClick={() => void handleSelectSeason(season.id)}
              aria-pressed={active}
              className={cn(
                "pressable inline-flex h-9 shrink-0 items-center gap-2 rounded-full border px-3.5 text-sm font-medium whitespace-nowrap",
                active
                  ? "border-accent-border bg-accent-subtle text-accent"
                  : "border-hairline bg-surface text-ink-secondary hover:border-strong hover:text-ink"
              )}
            >
              {season.is_active && (
                <span
                  className={cn(
                    "h-1.5 w-1.5 rounded-full",
                    active ? "bg-accent" : "bg-success"
                  )}
                  aria-hidden="true"
                />
              )}
              <span>{season.name}</span>
            </button>
          );
        })}

        <button
          type="button"
          onClick={() => void handleSelectSeason(null)}
          aria-pressed={selectedSeasonId === null}
          className={cn(
            "pressable inline-flex h-9 shrink-0 items-center gap-1.5 rounded-full border px-3.5 text-sm font-medium whitespace-nowrap",
            selectedSeasonId === null
              ? "border-accent-border bg-accent-subtle text-accent"
              : "border-hairline bg-surface text-ink-secondary hover:border-strong hover:text-ink"
          )}
        >
          Tüm Zamanlar
        </button>
      </div>

      {/* Compact Season Fact Strip */}
      <section
        aria-label="Sezon özeti"
        className="rounded-card border border-hairline bg-surface"
      >
        <div className="grid grid-cols-3 divide-x divide-hairline">
          <div className="px-4 py-3.5">
            <span className="block text-xs text-ink-secondary">
              Tamamlanan Maç
            </span>
            <span className="mt-1 block font-scoreboard text-2xl font-bold leading-none text-ink sm:text-3xl">
              {data.completed_matches_count}
            </span>
          </div>
          <div className="px-4 py-3.5">
            <span className="block text-xs text-ink-secondary">Toplam Gol</span>
            <span className="mt-1 block font-scoreboard text-2xl font-bold leading-none text-ink sm:text-3xl">
              {totalGoals}
            </span>
          </div>
          <div className="px-4 py-3.5">
            <span className="block text-xs text-ink-secondary">
              Oynayan Oyuncu
            </span>
            <span className="mt-1 block font-scoreboard text-2xl font-bold leading-none text-ink sm:text-3xl">
              {activePlayersCount}
            </span>
          </div>
        </div>
        {selectedSeason && (
          <div className="flex flex-wrap items-center justify-between gap-2 border-t border-hairline px-4 py-2 text-xs text-ink-muted tabular-nums">
            <span className="inline-flex items-center gap-1.5">
              <Calendar className="h-3.5 w-3.5" aria-hidden="true" />
              {formatShortDate(selectedSeason.start_date)}
              {selectedSeason.end_date
                ? ` — ${formatShortDate(selectedSeason.end_date)}`
                : " — Devam ediyor"}
            </span>
            {selectedSeason.is_active && (
              <Badge variant="success" size="sm" dot>
                Aktif Sezon
              </Badge>
            )}
          </div>
        )}
      </section>

      {/* Search + Optional Min Match Filter */}
      <div className="flex flex-col gap-2.5 sm:flex-row sm:items-center sm:justify-between">
        <Input
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          placeholder="Oyuncu ara..."
          aria-label="İstatistiklerde oyuncu ara"
          leadingIcon={<Search className="h-4 w-4" />}
          trailingElement={
            searchQuery ? (
              <button
                type="button"
                onClick={() => setSearchQuery("")}
                aria-label="Aramayı temizle"
                className="pressable flex h-7 w-7 items-center justify-center rounded-control text-ink-muted hover:bg-surface-3 hover:text-ink"
              >
                <X className="h-3.5 w-3.5" aria-hidden="true" />
              </button>
            ) : undefined
          }
          containerClassName="sm:max-w-xs w-full"
        />

        {canUseMinFilter && activeTab !== "ikililer" && activeTab !== "guven" && (
          <button
            type="button"
            onClick={() => setMinThreeMatches((prev) => !prev)}
            aria-pressed={minThreeMatches}
            className={cn(
              "pressable inline-flex h-10 shrink-0 items-center justify-center gap-2 rounded-control border px-3.5 text-xs font-medium",
              minThreeMatches
                ? "border-accent-border bg-accent-subtle text-accent"
                : "border-hairline bg-surface text-ink-secondary hover:border-strong hover:text-ink"
            )}
          >
            En az 3 maç oynayanlar
          </button>
        )}
      </div>

      {/* Main Sub-Tabs */}
      <Tabs
        value={activeTab}
        onValueChange={(next) => setActiveTab(next as LeaderboardTab)}
      >
        <TabsList className="w-full justify-start">
          <TabsTrigger value="genel" className="flex-none sm:flex-1">
            Genel & Galibiyet
          </TabsTrigger>
          <TabsTrigger value="gol" className="flex-none sm:flex-1">
            Gol & Asist
          </TabsTrigger>
          <TabsTrigger value="puan" className="flex-none sm:flex-1">
            Puan & MVP
          </TabsTrigger>
          <TabsTrigger value="ikililer" className="flex-none sm:flex-1">
            İkililer (Uyum)
          </TabsTrigger>
          <TabsTrigger value="guven" className="flex-none sm:flex-1">
            Katılım & Güven
          </TabsTrigger>
        </TabsList>

        {isLoadingSeason ? (
          <div className="mt-4 rounded-card border border-hairline bg-surface px-4 py-2">
            <RosterRowSkeleton count={7} />
          </div>
        ) : !hasAnyCompletedMatches ? (
          <div className="mt-4">
            <EmptyState
              icon={<BarChart3 className="h-5 w-5" />}
              title="Bu dönemde tamamlanan maç yok"
              description={
                selectedSeason
                  ? `${selectedSeason.name} için henüz sonuçlanan maç kaydı bulunmuyor. Maç tamamlandığında istatistikler otomatik hesaplanır.`
                  : "Henüz tamamlanan maç bulunmuyor. İlk maçın skoru girildiğinde tablolar burada oluşacak."
              }
              action={
                selectedSeason ? (
                  <Button
                    size="sm"
                    variant="secondary"
                    onClick={() => void handleSelectSeason(null)}
                  >
                    Tüm Zamanları Gör
                  </Button>
                ) : (
                  <Link
                    href="/"
                    className="pressable inline-flex h-9 items-center justify-center rounded-[9px] bg-accent px-3.5 text-sm font-semibold text-accent-ink"
                  >
                    Maçlara Git
                  </Link>
                )
              }
            />
          </div>
        ) : (
          <>
            {/* TAB 1: Genel & Galibiyet */}
            <TabsContent value="genel" className="space-y-3">
              <SortPills
                value={generalSort}
                onChange={setGeneralSort}
                options={[
                  { value: "wins", label: "Galibiyet" },
                  { value: "win_rate", label: "Kazanma %" },
                  { value: "matches", label: "Maç Sayısı" },
                ]}
              />

              {generalRows.length === 0 ? (
                <EmptyState
                  icon={<Users className="h-5 w-5" />}
                  title="Eşleşen oyuncu bulunamadı"
                  description="Arama metnini veya minimum maç filtresini değiştirerek tekrar dene."
                />
              ) : (
                <section className="rounded-card border border-hairline bg-surface">
                  <div className="flex items-center justify-between border-b border-hairline px-4 py-2.5 text-xs font-medium text-ink-muted">
                    <span>Oyuncu</span>
                    <div className="flex items-center gap-4 tabular-nums">
                      <span className="hidden sm:inline">Son 5 Maç</span>
                      <span className="w-16 text-right">Gal. %</span>
                    </div>
                  </div>
                  <ul className="divide-y divide-hairline">
                    {generalRows.map((player, index) => (
                      <li key={player.member_id}>
                        <Link
                          href={`/oyuncu/${player.member_id}`}
                          className="pressable flex items-center justify-between gap-3 px-4 py-3 hover:bg-surface-2/70"
                        >
                          <div className="flex min-w-0 items-center gap-3">
                            <span
                              className={cn(
                                "w-5 shrink-0 text-center text-xs font-bold tabular-nums",
                                index === 0 ? "text-accent" : "text-ink-muted"
                              )}
                            >
                              {index + 1}
                            </span>
                            <div className="min-w-0">
                              <PlayerIdentity
                                player={player}
                                highlightSelf={
                                  player.member_id === currentMemberId
                                }
                                subtitle={`${player.matches_played} maç · ${player.wins}G ${player.draws}B ${player.losses}M`}
                              />
                              <div className="mt-2 sm:hidden">
                                <FormChips form={player.recent_form} />
                              </div>
                            </div>
                          </div>

                          <div className="flex items-center gap-4 shrink-0 tabular-nums">
                            <div className="hidden sm:block">
                              <FormChips form={player.recent_form} />
                            </div>
                            <div className="w-16 text-right">
                              <span
                                className={cn(
                                  "font-scoreboard block text-2xl font-bold leading-none",
                                  index === 0 ? "text-accent" : "text-ink"
                                )}
                              >
                                %{Math.round(player.win_rate)}
                              </span>
                              <span className="mt-0.5 block text-[11px] text-ink-muted">
                                {player.wins} gal.
                              </span>
                            </div>
                          </div>
                        </Link>
                      </li>
                    ))}
                  </ul>
                </section>
              )}
            </TabsContent>

            {/* TAB 2: Gol & Asist */}
            <TabsContent value="gol" className="space-y-3">
              <SortPills
                value={scoringSort}
                onChange={setScoringSort}
                options={
                  assistsEnabled
                    ? [
                        { value: "ga", label: "Gol + Asist" },
                        { value: "goals", label: "Gol Krallığı" },
                        { value: "assists", label: "Asist Krallığı" },
                        { value: "rate", label: "Maç Başı Katkı" },
                      ]
                    : [
                        { value: "goals", label: "Gol Krallığı" },
                        { value: "rate", label: "Maç Başı Gol" },
                      ]
                }
              />

              {scoringRows.length === 0 ? (
                <EmptyState
                  icon={<Target className="h-5 w-5" />}
                  title="Gol veya asist kaydı yok"
                  description="Tamamlanan maçlarda goller kaydedildikçe sıralama burada güncellenir."
                />
              ) : (
                <section className="rounded-card border border-hairline bg-surface">
                  <div className="flex items-center justify-between border-b border-hairline px-4 py-2.5 text-xs font-medium text-ink-muted">
                    <span>Oyuncu</span>
                    <div className="flex items-center gap-3 tabular-nums sm:gap-5">
                      <span className="w-8 text-right">Gol</span>
                      {assistsEnabled && (
                        <span className="w-8 text-right">Ast</span>
                      )}
                      <span className="w-12 text-right">
                        {assistsEnabled ? "G+A" : "Maç/G"}
                      </span>
                    </div>
                  </div>
                  <ul className="divide-y divide-hairline">
                    {scoringRows.map((player, index) => {
                      const totalContrib = assistsEnabled
                        ? player.goals + player.assists
                        : player.goals;
                      const perMatch =
                        player.matches_played > 0
                          ? totalContrib / player.matches_played
                          : 0;
                      return (
                        <li key={player.member_id}>
                          <Link
                            href={`/oyuncu/${player.member_id}`}
                            className="pressable flex items-center justify-between gap-3 px-4 py-3 hover:bg-surface-2/70"
                          >
                            <div className="flex min-w-0 items-center gap-3">
                              <span
                                className={cn(
                                  "w-5 shrink-0 text-center text-xs font-bold tabular-nums",
                                  index === 0 ? "text-accent" : "text-ink-muted"
                                )}
                              >
                                {index + 1}
                              </span>
                              <PlayerIdentity
                                player={player}
                                highlightSelf={
                                  player.member_id === currentMemberId
                                }
                                subtitle={`${player.matches_played} maç · ${perMatch.toFixed(
                                  2
                                )} / maç`}
                              />
                            </div>

                            <div className="flex items-center gap-3 shrink-0 tabular-nums sm:gap-5">
                              <span className="w-8 text-right text-sm font-semibold text-ink">
                                {player.goals}
                              </span>
                              {assistsEnabled && (
                                <span className="w-8 text-right text-sm font-medium text-ink-secondary">
                                  {player.assists}
                                </span>
                              )}
                              <span
                                className={cn(
                                  "font-scoreboard w-12 text-right text-2xl font-bold leading-none",
                                  index === 0 ? "text-accent" : "text-ink"
                                )}
                              >
                                {assistsEnabled
                                  ? totalContrib
                                  : perMatch.toFixed(2)}
                              </span>
                            </div>
                          </Link>
                        </li>
                      );
                    })}
                  </ul>
                </section>
              )}
            </TabsContent>

            {/* TAB 3: Puan & MVP */}
            <TabsContent value="puan" className="space-y-3">
              {!votingEnabled ? (
                <EmptyState
                  icon={<Trophy className="h-5 w-5" />}
                  title="Maç sonu oylaması kapalı"
                  description="Yönetici grup ayarlarından oyuncu puanlama ve MVP özelliğini açtığında bu sekme aktif olur."
                />
              ) : (
                <>
                  <SortPills
                    value={ratingSort}
                    onChange={setRatingSort}
                    options={[
                      { value: "avg_rating", label: "Ortalama Puan" },
                      { value: "mvps", label: "MVP Sayısı" },
                    ]}
                  />

                  {ratingRows.length === 0 ? (
                    <EmptyState
                      icon={<Trophy className="h-5 w-5" />}
                      title="Açıklanmış puanlama bulunmuyor"
                      description="Tamamlanan maçların oylamaları sonuçlandığında ortalama puanlar ve MVP sayıları burada görünür."
                    />
                  ) : (
                    <section className="rounded-card border border-hairline bg-surface">
                      <div className="flex items-center justify-between border-b border-hairline px-4 py-2.5 text-xs font-medium text-ink-muted">
                        <span>Oyuncu</span>
                        <div className="flex items-center gap-4 tabular-nums">
                          <span className="w-12 text-right">MVP</span>
                          <span className="w-14 text-right">Ort.</span>
                        </div>
                      </div>
                      <ul className="divide-y divide-hairline">
                        {ratingRows.map((player, index) => (
                          <li key={player.member_id}>
                            <Link
                              href={`/oyuncu/${player.member_id}`}
                              className="pressable flex items-center justify-between gap-3 px-4 py-3 hover:bg-surface-2/70"
                            >
                              <div className="flex min-w-0 items-center gap-3">
                                <span
                                  className={cn(
                                    "w-5 shrink-0 text-center text-xs font-bold tabular-nums",
                                    index === 0
                                      ? "text-accent"
                                      : "text-ink-muted"
                                  )}
                                >
                                  {index + 1}
                                </span>
                                <PlayerIdentity
                                  player={player}
                                  highlightSelf={
                                    player.member_id === currentMemberId
                                  }
                                  subtitle={`${player.matches_played} maç`}
                                />
                              </div>

                              <div className="flex items-center gap-4 shrink-0 tabular-nums">
                                <div className="flex w-12 items-center justify-end">
                                  {player.mvps > 0 ? (
                                    <Badge variant="accent" size="sm">
                                      <Trophy
                                        className="h-3 w-3"
                                        aria-hidden="true"
                                      />
                                      {player.mvps}
                                    </Badge>
                                  ) : (
                                    <span className="text-xs text-ink-muted">
                                      0
                                    </span>
                                  )}
                                </div>
                                <span
                                  className={cn(
                                    "font-scoreboard w-14 text-right text-2xl font-bold leading-none",
                                    index === 0 && player.avg_rating !== null
                                      ? "text-accent"
                                      : "text-ink"
                                  )}
                                >
                                  {player.avg_rating !== null
                                    ? player.avg_rating.toFixed(2)
                                    : "—"}
                                </span>
                              </div>
                            </Link>
                          </li>
                        ))}
                      </ul>
                    </section>
                  )}
                </>
              )}
            </TabsContent>

            {/* TAB 4: İkililer (Uyum) */}
            <TabsContent value="ikililer" className="space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <SortPills
                  value={duoSort}
                  onChange={setDuoSort}
                  options={[
                    { value: "win_rate", label: "Kazanma %" },
                    { value: "wins", label: "Galibiyet" },
                    { value: "matches", label: "Birlikte Maç" },
                  ]}
                />

                {currentMemberId && (
                  <button
                    type="button"
                    onClick={() => setOnlyMyDuos((prev) => !prev)}
                    aria-pressed={onlyMyDuos}
                    className={cn(
                      "pressable h-8 rounded-full border px-3 text-xs font-medium",
                      onlyMyDuos
                        ? "border-accent-border bg-accent-subtle text-accent"
                        : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                    )}
                  >
                    Benim İkililerim
                  </button>
                )}
              </div>

              {duoRows.length === 0 ? (
                <EmptyState
                  icon={<Handshake className="h-5 w-5" />}
                  title="Henüz uyumlu ikili oluşmadı"
                  description="Aynı takımda en az 2 tamamlanan maç oynayan oyuncu çiftleri burada listelenir."
                />
              ) : (
                <section className="rounded-card border border-hairline bg-surface">
                  <div className="flex items-center justify-between border-b border-hairline px-4 py-2.5 text-xs font-medium text-ink-muted">
                    <span>Aynı Takımdaki İkili (en az 2 maç)</span>
                    <span className="tabular-nums">Uyum / Gal. %</span>
                  </div>
                  <ul className="divide-y divide-hairline">
                    {duoRows.map((duo, index) => {
                      const involvesMe =
                        currentMemberId &&
                        (duo.member_a_id === currentMemberId ||
                          duo.member_b_id === currentMemberId);
                      return (
                        <li
                          key={`${duo.member_a_id}-${duo.member_b_id}`}
                          className="flex items-center justify-between gap-3 px-4 py-3"
                        >
                          <div className="flex min-w-0 items-center gap-3">
                            <span
                              className={cn(
                                "w-5 shrink-0 text-center text-xs font-bold tabular-nums",
                                index === 0 ? "text-accent" : "text-ink-muted"
                              )}
                            >
                              {index + 1}
                            </span>
                            <div className="min-w-0">
                              <div className="flex flex-wrap items-center gap-1.5 text-sm font-semibold text-ink">
                                <Link
                                  href={`/oyuncu/${duo.member_a_id}`}
                                  className="truncate hover:text-accent"
                                >
                                  {duo.member_a_name}
                                </Link>
                                <span className="text-ink-muted">&amp;</span>
                                <Link
                                  href={`/oyuncu/${duo.member_b_id}`}
                                  className="truncate hover:text-accent"
                                >
                                  {duo.member_b_name}
                                </Link>
                                {involvesMe && (
                                  <Badge variant="accent" size="sm">
                                    Sen
                                  </Badge>
                                )}
                              </div>
                              <p className="mt-0.5 text-xs text-ink-secondary tabular-nums">
                                {duo.matches_together} maç birlikte ·{" "}
                                {duo.wins}G {duo.draws}B {duo.losses}M
                              </p>
                            </div>
                          </div>

                          <div className="w-20 shrink-0 text-right tabular-nums">
                            <span
                              className={cn(
                                "font-scoreboard block text-2xl font-bold leading-none",
                                index === 0 ? "text-accent" : "text-ink"
                              )}
                            >
                              %{Math.round(duo.win_rate)}
                            </span>
                            <div className="mt-1.5 h-1.5 w-full overflow-hidden rounded-full bg-surface-2">
                              <div
                                className={cn(
                                  "h-full rounded-full",
                                  duo.win_rate >= 65
                                    ? "bg-accent"
                                    : duo.win_rate >= 45
                                      ? "bg-success"
                                      : "bg-ink-muted"
                                )}
                                style={{
                                  width: `${Math.min(100, Math.round(duo.win_rate))}%`,
                                }}
                              />
                            </div>
                          </div>
                        </li>
                      );
                    })}
                  </ul>
                </section>
              )}
            </TabsContent>

            {/* TAB 5: Katılım & Güven */}
            <TabsContent value="guven" className="space-y-3">
              <SortPills
                value={reliabilitySort}
                onChange={setReliabilitySort}
                options={[
                  { value: "attendance", label: "Katılım %" },
                  { value: "late_cancels", label: "Son Dakika İptal" },
                  { value: "no_shows", label: "Gelmedi" },
                ]}
              />

              {reliabilityRows.length === 0 ? (
                <EmptyState
                  icon={<ShieldCheck className="h-5 w-5" />}
                  title="Katılım kaydı bulunmuyor"
                  description="Oyuncular maçlara katıldıkça katılım oranı ve güvenilirlik verileri burada oluşur."
                />
              ) : (
                <section className="rounded-card border border-hairline bg-surface">
                  <div className="flex items-center justify-between border-b border-hairline px-4 py-2.5 text-xs font-medium text-ink-muted">
                    <span>Oyuncu</span>
                    <div className="flex items-center gap-3 tabular-nums sm:gap-5">
                      <span className="w-12 text-right">Son Dk.</span>
                      <span className="w-12 text-right">Gelmedi</span>
                      <span className="w-14 text-right">Katılım</span>
                    </div>
                  </div>
                  <ul className="divide-y divide-hairline">
                    {reliabilityRows.map((player, index) => {
                      const rate = player.attendance_rate;
                      const rateColor =
                        rate === null
                          ? "text-ink-muted"
                          : rate >= 90
                            ? "text-success"
                            : rate >= 75
                              ? "text-waitlist"
                              : "text-danger";

                      return (
                        <li key={player.member_id}>
                          <Link
                            href={`/oyuncu/${player.member_id}`}
                            className="pressable flex items-center justify-between gap-3 px-4 py-3 hover:bg-surface-2/70"
                          >
                            <div className="flex min-w-0 items-center gap-3">
                              <span className="w-5 shrink-0 text-center text-xs font-bold tabular-nums text-ink-muted">
                                {index + 1}
                              </span>
                              <PlayerIdentity
                                player={player}
                                highlightSelf={
                                  player.member_id === currentMemberId
                                }
                                subtitle={`${player.matches_played} maç oynadı`}
                              />
                            </div>

                            <div className="flex items-center gap-3 shrink-0 tabular-nums sm:gap-5">
                              <span
                                className={cn(
                                  "w-12 text-right text-sm font-semibold",
                                  player.late_cancels > 0
                                    ? "text-waitlist"
                                    : "text-ink-muted"
                                )}
                              >
                                {player.late_cancels}
                              </span>
                              <span
                                className={cn(
                                  "w-12 text-right text-sm font-semibold",
                                  player.no_shows > 0
                                    ? "text-danger"
                                    : "text-ink-muted"
                                )}
                              >
                                {player.no_shows}
                              </span>
                              <span
                                className={cn(
                                  "font-scoreboard w-14 text-right text-2xl font-bold leading-none",
                                  rateColor
                                )}
                              >
                                {rate !== null ? `%${Math.round(rate)}` : "—"}
                              </span>
                            </div>
                          </Link>
                        </li>
                      );
                    })}
                  </ul>
                </section>
              )}
            </TabsContent>
          </>
        )}
      </Tabs>
    </div>
  );
}
