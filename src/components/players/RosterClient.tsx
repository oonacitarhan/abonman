"use client";

import * as React from "react";
import Link from "next/link";
import { ChevronRight, Search, Users, X } from "lucide-react";
import {
  Badge,
  Button,
  EmptyState,
  Input,
  PositionBadge,
  Select,
} from "@/components/ui";
import type {
  PlayerCardRow,
  PlayerPosition,
} from "@/lib/supabase/database.types";
import {
  ATTRIBUTE_LABELS,
  POSITION_LIST,
  ROLE_LABELS,
  cn,
  getInitials,
  getPositionLabel,
} from "@/lib/utils";

export interface RosterClientProps {
  players: PlayerCardRow[];
  currentMemberId: string | null;
  attributeCardsEnabled: boolean;
}

type PositionFilter = "ALL" | PlayerPosition;
type SortOption = "overall" | "name" | "votes";

const SORT_OPTIONS = [
  { value: "overall", label: "GEN Puanı" },
  { value: "name", label: "İsim (A–Z)" },
  { value: "votes", label: "Oy Sayısı" },
] as const;

function getOverallColorClass(overall: number): string {
  if (overall >= 82) return "text-accent";
  if (overall >= 72) return "text-success";
  return "text-ink";
}

function RosterAvatar({
  name,
  avatarUrl,
}: {
  name: string;
  avatarUrl: string | null;
}) {
  const [failed, setFailed] = React.useState(false);

  if (avatarUrl && !failed) {
    return (
      // eslint-disable-next-line @next/next/no-img-element
      <img
        src={avatarUrl}
        alt={name}
        onError={() => setFailed(true)}
        className="h-11 w-11 shrink-0 rounded-full border border-hairline bg-surface-2 object-cover"
      />
    );
  }

  return (
    <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-hairline bg-surface-2 font-scoreboard text-base font-bold text-ink-secondary">
      {getInitials(name)}
    </span>
  );
}

export function RosterClient({
  players,
  currentMemberId,
  attributeCardsEnabled,
}: RosterClientProps) {
  const [query, setQuery] = React.useState("");
  const [positionFilter, setPositionFilter] =
    React.useState<PositionFilter>("ALL");
  const [sortBy, setSortBy] = React.useState<SortOption>(
    attributeCardsEnabled ? "overall" : "name"
  );

  const memberCount = React.useMemo(
    () => players.filter((p) => !p.is_guest).length,
    [players]
  );
  const guestCount = players.length - memberCount;

  const positionCounts = React.useMemo(() => {
    const counts: Record<PositionFilter, number> = {
      ALL: players.length,
      KL: 0,
      DEF: 0,
      ORT: 0,
      FOR: 0,
    };
    for (const p of players) {
      if (p.primary_position in counts) {
        counts[p.primary_position] += 1;
      }
    }
    return counts;
  }, [players]);

  const filteredPlayers = React.useMemo(() => {
    const normalizedQuery = query.trim().toLocaleLowerCase("tr-TR");

    const matching = players.filter((p) => {
      if (positionFilter !== "ALL" && p.primary_position !== positionFilter) {
        return false;
      }
      if (!normalizedQuery) return true;

      const haystack = [
        p.display_name,
        p.username ?? "",
        p.primary_position,
        getPositionLabel(p.primary_position, false),
        p.shirt_number !== null ? `#${p.shirt_number}` : "",
        p.is_guest ? "misafir" : "",
      ]
        .join(" ")
        .toLocaleLowerCase("tr-TR");

      return haystack.includes(normalizedQuery);
    });

    return matching.sort((a, b) => {
      if (sortBy === "name") {
        return a.display_name.localeCompare(b.display_name, "tr-TR");
      }
      if (sortBy === "votes") {
        return (
          b.vote_count - a.vote_count ||
          b.overall - a.overall ||
          a.display_name.localeCompare(b.display_name, "tr-TR")
        );
      }
      return (
        b.overall - a.overall ||
        b.vote_count - a.vote_count ||
        a.display_name.localeCompare(b.display_name, "tr-TR")
      );
    });
  }, [players, query, positionFilter, sortBy]);

  const hasActiveFilter = query.trim().length > 0 || positionFilter !== "ALL";

  const clearFilters = () => {
    setQuery("");
    setPositionFilter("ALL");
  };

  if (players.length === 0) {
    return (
      <EmptyState
        icon={<Users className="h-5 w-5" />}
        title="Kadroda henüz oyuncu yok"
        description="Gruba davet bağlantısıyla yeni oyuncular katıldığında tüm kadro burada listelenecek."
      />
    );
  }

  return (
    <div className="space-y-5">
      {/* Header Summary */}
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <div>
          <h1 className="text-xl font-bold tracking-tight text-ink lg:hidden">
            Grup Kadrosu
          </h1>
          <p className="text-sm text-ink-secondary tabular-nums">
            {memberCount} üye
            {guestCount > 0 ? ` · ${guestCount} misafir` : ""} · Kartlara dokunup
            oyuncu profiline ve oylamaya geçebilirsin.
          </p>
        </div>
      </div>

      {/* Search, Position Filter Pills & Sort Controls */}
      <section
        aria-label="Kadro filtreleri"
        className="space-y-3 rounded-card border border-hairline bg-surface p-3.5 sm:p-4"
      >
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-[1fr_200px]">
          <Input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Oyuncu adı, kullanıcı adı veya mevki ara..."
            aria-label="Oyuncu ara"
            enterKeyHint="search"
            leadingIcon={<Search className="h-4 w-4" />}
            trailingElement={
              query.length > 0 ? (
                <button
                  type="button"
                  onClick={() => setQuery("")}
                  aria-label="Aramayı temizle"
                  className="pressable flex h-7 w-7 items-center justify-center rounded-full text-ink-muted hover:bg-surface-3 hover:text-ink"
                >
                  <X className="h-4 w-4" />
                </button>
              ) : undefined
            }
          />

          <Select
            aria-label="Sıralama ölçütü"
            value={sortBy}
            onChange={(e) => setSortBy(e.target.value as SortOption)}
            options={
              attributeCardsEnabled
                ? SORT_OPTIONS
                : [{ value: "name", label: "İsim (A–Z)" }]
            }
          />
        </div>

        {/* Position Filter Pills */}
        <div
          role="group"
          aria-label="Mevkiye göre filtrele"
          className="flex flex-wrap items-center gap-1.5"
        >
          {(["ALL", ...POSITION_LIST] as const).map((pos) => {
            const active = positionFilter === pos;
            const label = pos === "ALL" ? "Tümü" : pos;
            return (
              <button
                key={pos}
                type="button"
                onClick={() => setPositionFilter(pos)}
                aria-pressed={active}
                className={cn(
                  "pressable inline-flex h-8 items-center gap-1.5 rounded-full border px-3 text-xs font-semibold tabular-nums",
                  active
                    ? "border-accent-border bg-accent-subtle text-accent"
                    : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                )}
              >
                <span>{label}</span>
                <span
                  className={cn(
                    "text-[11px]",
                    active ? "text-accent/85" : "text-ink-muted"
                  )}
                >
                  {positionCounts[pos]}
                </span>
              </button>
            );
          })}
        </div>
      </section>

      {/* Roster Grid */}
      {filteredPlayers.length === 0 ? (
        <EmptyState
          icon={<Search className="h-5 w-5" />}
          title="Eşleşen oyuncu bulunamadı"
          description="Arama metnini veya mevki filtresini değiştirerek tekrar dene."
          action={
            hasActiveFilter ? (
              <Button variant="secondary" onClick={clearFilters}>
                Filtreleri Temizle
              </Button>
            ) : undefined
          }
        />
      ) : (
        <ul className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {filteredPlayers.map((player) => {
            const isSelf = currentMemberId === player.member_id;
            const roleLabel =
              player.role === "owner" || player.role === "admin"
                ? ROLE_LABELS[player.role]
                : null;

            return (
              <li key={player.member_id}>
                <Link
                  href={`/oyuncu/${player.member_id}`}
                  className={cn(
                    "pressable group flex h-full flex-col justify-between rounded-card border bg-surface p-4",
                    isSelf
                      ? "border-accent-border hover:border-accent"
                      : "border-hairline hover:border-strong"
                  )}
                >
                  {/* Top Row: Avatar + Identity + GEN */}
                  <div className="flex items-start gap-3">
                    <RosterAvatar
                      name={player.display_name}
                      avatarUrl={player.avatar_url}
                    />

                    <div className="min-w-0 flex-1">
                      <div className="flex items-center gap-1.5">
                        <span className="truncate text-[15px] font-semibold text-ink">
                          {player.display_name}
                        </span>
                        {player.shirt_number !== null && (
                          <span className="shrink-0 font-scoreboard text-sm font-bold text-ink-muted tabular-nums">
                            #{player.shirt_number}
                          </span>
                        )}
                      </div>

                      <div className="mt-1 flex flex-wrap items-center gap-1.5">
                        <PositionBadge
                          position={player.primary_position}
                          size="sm"
                        />
                        {player.secondary_position && (
                          <span className="text-[11px] font-medium text-ink-muted">
                            +{getPositionLabel(player.secondary_position, true)}
                          </span>
                        )}
                        {player.is_guest && (
                          <Badge variant="waitlist" size="sm">
                            Misafir
                          </Badge>
                        )}
                        {roleLabel && (
                          <Badge
                            variant={
                              player.role === "owner" ? "accent" : "neutral"
                            }
                            size="sm"
                          >
                            {roleLabel}
                          </Badge>
                        )}
                        {isSelf && (
                          <Badge variant="accent" size="sm">
                            Sen
                          </Badge>
                        )}
                      </div>
                    </div>

                    {attributeCardsEnabled ? (
                      <div className="shrink-0 text-right">
                        <div
                          className={cn(
                            "font-scoreboard text-[30px] font-extrabold leading-none tabular-nums",
                            getOverallColorClass(player.overall)
                          )}
                        >
                          {player.overall}
                        </div>
                        <div className="mt-0.5 text-[10px] font-medium uppercase tracking-wide text-ink-muted tabular-nums">
                          {player.vote_count > 0
                            ? `${player.vote_count} oy`
                            : "GEN"}
                        </div>
                      </div>
                    ) : (
                      <ChevronRight
                        className="mt-1 h-4 w-4 shrink-0 text-ink-muted"
                        aria-hidden="true"
                      />
                    )}
                  </div>

                  {/* Bottom Compact 5-Attribute Strip */}
                  {attributeCardsEnabled && (
                    <div className="mt-3.5 flex items-center justify-between gap-2 border-t border-hairline pt-2.5">
                      <div className="grid flex-1 grid-cols-5 gap-1 text-center tabular-nums">
                        {(
                          [
                            ["pace", player.pace],
                            ["shooting", player.shooting],
                            ["passing", player.passing],
                            ["defending", player.defending],
                            ["physical", player.physical],
                          ] as const
                        ).map(([key, val]) => (
                          <div key={key} className="flex flex-col items-center">
                            <span className="text-[10px] font-medium text-ink-muted">
                              {ATTRIBUTE_LABELS[key].short}
                            </span>
                            <span className="font-scoreboard text-sm font-bold leading-tight text-ink-secondary">
                              {val}
                            </span>
                          </div>
                        ))}
                      </div>
                      <ChevronRight
                        className="h-4 w-4 shrink-0 text-ink-muted transition-transform duration-150 group-hover:translate-x-0.5"
                        aria-hidden="true"
                      />
                    </div>
                  )}
                </Link>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
