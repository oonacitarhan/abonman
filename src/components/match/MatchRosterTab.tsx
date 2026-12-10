"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Check,
  ChevronDown,
  Copy,
  Shield,
  UserMinus,
  Users,
} from "lucide-react";
import { toast } from "sonner";
import { Badge, Button, PositionBadge } from "@/components/ui";
import { cn, formatMatchTime, getInitials } from "@/lib/utils";
import { formatWhatsAppRoster } from "@/lib/whatsapp";
import { cancelRegistrationAction } from "@/lib/actions/matches";
import { MatchActivityFeed } from "@/components/match/MatchActivityFeed";
import { AdminRosterControls } from "@/components/match/AdminRosterControls";
import {
  computeCapacityStats,
  type ActivityLogRow,
  type GroupMemberOption,
  type MatchRow,
  type SeasonRow,
  type VenueRow,
} from "@/components/match/match-helpers";
import type {
  GroupSettings,
  MatchRegistrationWithProfile,
} from "@/lib/supabase/database.types";

export interface MatchRosterTabProps {
  match: MatchRow;
  venue: VenueRow | null;
  registrations: MatchRegistrationWithProfile[];
  activityLogs: ActivityLogRow[];
  groupMembers: GroupMemberOption[];
  currentMemberId: string | null;
  isAdmin: boolean;
  groupSettings: GroupSettings;
  venues: VenueRow[];
  seasons: SeasonRow[];
}

export function MatchRosterTab({
  match,
  venue,
  registrations,
  activityLogs,
  groupMembers,
  currentMemberId,
  isAdmin,
  groupSettings,
  venues,
  seasons,
}: MatchRosterTabProps) {
  const router = useRouter();
  const [removingId, setRemovingId] = React.useState<string | null>(null);
  const [copiedRoster, setCopiedRoster] = React.useState(false);
  const [declinedOpen, setDeclinedOpen] = React.useState(false);
  const [noResponseOpen, setNoResponseOpen] = React.useState(false);

  const stats = React.useMemo(
    () => computeCapacityStats(match, registrations),
    [match, registrations]
  );

  // Members who have not responded at all (non-guest active group members with no main/waitlist/declined row)
  const respondedMemberIds = React.useMemo(() => {
    return new Set(
      registrations
        .filter((r) =>
          ["main", "waitlist", "declined", "no_show"].includes(r.status)
        )
        .map((r) => r.member_id)
    );
  }, [registrations]);

  const noResponseMembers = React.useMemo(() => {
    return groupMembers
      .filter((m) => !m.isGuest && !respondedMemberIds.has(m.memberId))
      .sort((a, b) => a.displayName.localeCompare(b.displayName, "tr-TR"));
  }, [groupMembers, respondedMemberIds]);

  const canAdminRemove =
    isAdmin && match.status !== "completed" && match.status !== "cancelled";

  const handleAdminRemove = async (reg: MatchRegistrationWithProfile) => {
    setRemovingId(reg.member_id);
    try {
      const res = await cancelRegistrationAction({
        matchId: match.id,
        targetMemberId: reg.member_id,
      });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      toast.success(res.message);
      router.refresh();
    } finally {
      setRemovingId(null);
    }
  };

  const handleCopyWhatsAppRoster = async () => {
    const url =
      typeof window !== "undefined"
        ? `${window.location.origin}/mac/${match.id}`
        : `/mac/${match.id}`;
    const text = formatWhatsAppRoster({
      match,
      registrations,
      venueName: venue?.name ?? null,
      url,
    });

    try {
      await navigator.clipboard.writeText(text);
      setCopiedRoster(true);
      toast.success("Kadro listesi WhatsApp için kopyalandı.");
      setTimeout(() => setCopiedRoster(false), 2000);
    } catch {
      toast.error("Panoya kopyalanamadı. Lütfen tekrar dene.");
    }
  };

  const remainingTotal = Math.max(0, stats.capacity - stats.main.length);
  const remainingGk = match.gk_quota_enabled
    ? Math.max(0, stats.gkCap - stats.gkMainCount)
    : 0;
  const remainingOutfield = match.gk_quota_enabled
    ? Math.max(0, stats.outfieldCap - stats.outfieldMainCount)
    : remainingTotal;

  const openSlotSummary = React.useMemo(() => {
    if (remainingTotal === 0) return null;
    if (!match.gk_quota_enabled) {
      return `${remainingTotal} kişilik boş yer var`;
    }
    const parts: string[] = [];
    if (remainingGk > 0) parts.push(`${remainingGk} kaleci`);
    if (remainingOutfield > 0) parts.push(`${remainingOutfield} saha oyuncusu`);
    return parts.length > 0 ? `${parts.join(" · ")} yeri boş` : null;
  }, [
    remainingTotal,
    match.gk_quota_enabled,
    remainingGk,
    remainingOutfield,
  ]);

  return (
    <div className="space-y-5">
      {/* Toolbar: WhatsApp copy + Admin controls */}
      <div className="flex flex-wrap items-center justify-between gap-2.5">
        <Button
          variant="secondary"
          size="sm"
          onClick={() => void handleCopyWhatsAppRoster()}
        >
          {copiedRoster ? (
            <Check className="h-3.5 w-3.5 text-accent" aria-hidden="true" />
          ) : (
            <Copy className="h-3.5 w-3.5" aria-hidden="true" />
          )}
          <span>
            {copiedRoster ? "Kopyalandı" : "WhatsApp Listesi Kopyala"}
          </span>
        </Button>

        {isAdmin && (
          <AdminRosterControls
            match={match}
            registrations={registrations}
            groupMembers={groupMembers}
            groupSettings={groupSettings}
            venues={venues}
            seasons={seasons}
          />
        )}
      </div>

      {/* Main Squad Section */}
      <section className="rounded-card border border-hairline bg-surface">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-hairline px-4 py-3.5 sm:px-5">
          <div className="flex items-center gap-2.5">
            <h2 className="text-[15px] font-semibold text-ink">Asil Kadro</h2>
            <span className="font-scoreboard text-lg font-bold tabular-nums text-accent">
              {stats.main.length}/{stats.capacity}
            </span>
          </div>
          <div className="flex flex-wrap items-center gap-1.5">
            {match.gk_quota_enabled && (
              <Badge variant="info" size="sm">
                <Shield className="h-3 w-3" aria-hidden="true" />
                <span>
                  Kaleci {stats.gkMainCount}/{stats.gkCap}
                </span>
              </Badge>
            )}
            <Badge variant="neutral" size="sm">
              {match.players_per_side}v{match.players_per_side}
            </Badge>
          </div>
        </div>

        {stats.main.length === 0 ? (
          <div className="px-4 py-8 text-center sm:px-5">
            <p className="text-sm font-medium text-ink">
              Asil kadroda henüz kimse yok
            </p>
            <p className="mt-1 text-xs text-ink-muted">
              Yukarıdaki butona dokunarak ilk sırayı alabilirsin.
            </p>
          </div>
        ) : (
          <ol className="divide-y divide-hairline">
            {stats.main.map((reg, index) => {
              const isMe = reg.member_id === currentMemberId;
              const isGkSlot = reg.slot_type === "gk";
              return (
                <li
                  key={reg.id}
                  className={cn(
                    "flex items-center gap-3 px-4 py-3 sm:px-5",
                    isMe && "bg-accent-subtle/50"
                  )}
                >
                  <span className="w-6 shrink-0 font-scoreboard text-base font-bold tabular-nums text-ink-muted">
                    {String(index + 1).padStart(2, "0")}
                  </span>

                  <Link
                    href={`/oyuncu/${reg.member_id}`}
                    className="flex min-w-0 flex-1 items-center gap-3 focus-visible:rounded-control"
                  >
                    <span
                      className={cn(
                        "flex h-9 w-9 shrink-0 items-center justify-center overflow-hidden rounded-full border text-xs font-semibold",
                        isMe
                          ? "border-accent-border bg-accent-subtle text-accent"
                          : "border-hairline bg-surface-2 text-ink"
                      )}
                    >
                      {reg.avatar_url ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img
                          src={reg.avatar_url}
                          alt={reg.display_name}
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        getInitials(reg.display_name)
                      )}
                    </span>

                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-1.5">
                        <span className="truncate text-[15px] font-medium text-ink">
                          {reg.display_name}
                        </span>
                        {reg.shirt_number !== null && (
                          <span className="text-xs font-medium tabular-nums text-ink-muted">
                            #{reg.shirt_number}
                          </span>
                        )}
                        {isMe && (
                          <Badge variant="accent" size="sm">
                            Sen
                          </Badge>
                        )}
                        {reg.is_guest && (
                          <Badge variant="neutral" size="sm">
                            Misafir
                          </Badge>
                        )}
                        {isGkSlot && (
                          <Badge variant="info" size="sm">
                            Kaleci
                          </Badge>
                        )}
                        {reg.promoted_at && (
                          <span className="text-[11px] font-medium text-accent">
                            Yedekten
                          </span>
                        )}
                      </div>
                      <p className="mt-0.5 text-xs tabular-nums text-ink-muted">
                        {formatMatchTime(reg.joined_at)}
                        {reg.team
                          ? ` · ${reg.team === "A" ? match.team_a_name : match.team_b_name}`
                          : ""}
                      </p>
                    </div>
                  </Link>

                  <div className="flex shrink-0 items-center gap-2">
                    <PositionBadge position={reg.primary_position} />
                    {canAdminRemove && (
                      <button
                        type="button"
                        aria-label={`${reg.display_name} oyuncusunu kadrodan çıkar`}
                        disabled={removingId !== null}
                        onClick={() => void handleAdminRemove(reg)}
                        className="pressable flex h-8 w-8 items-center justify-center rounded-control text-ink-muted hover:bg-danger-subtle hover:text-danger disabled:opacity-45"
                      >
                        <UserMinus className="h-4 w-4" aria-hidden="true" />
                      </button>
                    )}
                  </div>
                </li>
              );
            })}
          </ol>
        )}

        {openSlotSummary && match.status !== "completed" && match.status !== "cancelled" && (
          <div className="flex items-center justify-between border-t border-hairline bg-surface-2/60 px-4 py-2.5 text-xs text-ink-secondary sm:px-5">
            <span className="tabular-nums">{openSlotSummary}</span>
            <span className="tabular-nums text-ink-muted">
              Sıra #{stats.main.length + 1} açık
            </span>
          </div>
        )}
      </section>

      {/* Waitlist Queue Section */}
      <section className="rounded-card border border-hairline bg-surface">
        <div className="flex items-center justify-between gap-2 border-b border-hairline px-4 py-3.5 sm:px-5">
          <div className="flex items-center gap-2.5">
            <h2 className="text-[15px] font-semibold text-ink">Yedek Sırası</h2>
            <span className="font-scoreboard text-lg font-bold tabular-nums text-waitlist">
              {stats.waitlist.length}
            </span>
          </div>
          <span className="text-xs text-ink-muted">
            İptal geldiğinde otomatik yükselir
          </span>
        </div>

        {stats.waitlist.length === 0 ? (
          <p className="px-4 py-5 text-center text-sm text-ink-muted sm:px-5">
            Yedek sırasında bekleyen oyuncu yok.
          </p>
        ) : (
          <ol className="divide-y divide-hairline">
            {stats.waitlist.map((reg, index) => {
              const queueNumber = index + 1;
              const isNextUp = queueNumber === 1;
              const isMe = reg.member_id === currentMemberId;

              return (
                <li
                  key={reg.id}
                  className={cn(
                    "flex items-center gap-3 px-4 py-3 sm:px-5",
                    isNextUp && "bg-waitlist-subtle/50",
                    isMe && !isNextUp && "bg-accent-subtle/40"
                  )}
                >
                  <span
                    className={cn(
                      "w-12 shrink-0 font-scoreboard text-sm font-bold tabular-nums",
                      isNextUp ? "text-waitlist" : "text-ink-muted"
                    )}
                  >
                    #{queueNumber}
                  </span>

                  <Link
                    href={`/oyuncu/${reg.member_id}`}
                    className="flex min-w-0 flex-1 items-center gap-3 focus-visible:rounded-control"
                  >
                    <span className="flex h-8 w-8 shrink-0 items-center justify-center overflow-hidden rounded-full border border-hairline bg-surface-2 text-xs font-semibold text-ink">
                      {reg.avatar_url ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img
                          src={reg.avatar_url}
                          alt={reg.display_name}
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        getInitials(reg.display_name)
                      )}
                    </span>

                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-1.5">
                        <span className="truncate text-[15px] font-medium text-ink">
                          {reg.display_name}
                        </span>
                        {isNextUp && (
                          <Badge variant="waitlist" size="sm" dot>
                            Sıradaki
                          </Badge>
                        )}
                        {isMe && (
                          <Badge variant="accent" size="sm">
                            Sen
                          </Badge>
                        )}
                        {reg.is_guest && (
                          <Badge variant="neutral" size="sm">
                            Misafir
                          </Badge>
                        )}
                        {match.gk_quota_enabled && (
                          <Badge
                            variant={reg.slot_type === "gk" ? "info" : "neutral"}
                            size="sm"
                          >
                            {reg.slot_type === "gk" ? "Kaleci" : "Saha"}
                          </Badge>
                        )}
                      </div>
                      <p className="mt-0.5 text-xs tabular-nums text-ink-muted">
                        Yedek #{queueNumber} · {formatMatchTime(reg.joined_at)}
                      </p>
                    </div>
                  </Link>

                  <div className="flex shrink-0 items-center gap-2">
                    <PositionBadge position={reg.primary_position} />
                    {canAdminRemove && (
                      <button
                        type="button"
                        aria-label={`${reg.display_name} oyuncusunu yedek sırasından çıkar`}
                        disabled={removingId !== null}
                        onClick={() => void handleAdminRemove(reg)}
                        className="pressable flex h-8 w-8 items-center justify-center rounded-control text-ink-muted hover:bg-danger-subtle hover:text-danger disabled:opacity-45"
                      >
                        <UserMinus className="h-4 w-4" aria-hidden="true" />
                      </button>
                    )}
                  </div>
                </li>
              );
            })}
          </ol>
        )}
      </section>

      {/* Collapsible Declined & No-Response Panel (Single Surface, Hairline Divided) */}
      <section className="divide-y divide-hairline rounded-card border border-hairline bg-surface">
        {/* Declined */}
        <div>
          <button
            type="button"
            aria-expanded={declinedOpen}
            onClick={() => setDeclinedOpen((v) => !v)}
            className="pressable flex w-full items-center justify-between gap-3 px-4 py-3.5 text-left sm:px-5"
          >
            <span className="flex items-center gap-2 text-sm font-medium text-ink">
              <span>Gelemiyorum</span>
              <span className="rounded-full bg-surface-2 px-2 py-0.5 text-xs font-semibold tabular-nums text-ink-secondary">
                {stats.declined.length}
              </span>
            </span>
            <ChevronDown
              className={cn(
                "h-4 w-4 text-ink-muted transition-transform duration-150 ease-out",
                declinedOpen && "rotate-180"
              )}
              aria-hidden="true"
            />
          </button>

          {declinedOpen && (
            <div className="border-t border-hairline px-4 py-3 sm:px-5">
              {stats.declined.length === 0 ? (
                <p className="text-xs text-ink-muted">
                  Gelemiyorum işaretleyen oyuncu yok.
                </p>
              ) : (
                <ul className="flex flex-wrap gap-2">
                  {stats.declined.map((reg) => (
                    <li key={reg.id}>
                      <Link
                        href={`/oyuncu/${reg.member_id}`}
                        className="inline-flex items-center gap-1.5 rounded-full border border-hairline bg-surface-2 px-2.5 py-1 text-xs font-medium text-ink-secondary hover:border-strong hover:text-ink"
                      >
                        <span>{reg.display_name}</span>
                        {reg.is_late_cancel && (
                          <span className="text-[10px] text-waitlist">
                            Son dk
                          </span>
                        )}
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </div>

        {/* No Response */}
        <div>
          <button
            type="button"
            aria-expanded={noResponseOpen}
            onClick={() => setNoResponseOpen((v) => !v)}
            className="pressable flex w-full items-center justify-between gap-3 px-4 py-3.5 text-left sm:px-5"
          >
            <span className="flex items-center gap-2 text-sm font-medium text-ink">
              <Users
                className="h-4 w-4 text-ink-muted"
                aria-hidden="true"
              />
              <span>Yanıt Vermeyenler</span>
              <span className="rounded-full bg-surface-2 px-2 py-0.5 text-xs font-semibold tabular-nums text-ink-secondary">
                {noResponseMembers.length}
              </span>
            </span>
            <ChevronDown
              className={cn(
                "h-4 w-4 text-ink-muted transition-transform duration-150 ease-out",
                noResponseOpen && "rotate-180"
              )}
              aria-hidden="true"
            />
          </button>

          {noResponseOpen && (
            <div className="border-t border-hairline px-4 py-3 sm:px-5">
              {noResponseMembers.length === 0 ? (
                <p className="text-xs text-ink-muted">
                  Tüm grup üyeleri bu maça yanıt verdi.
                </p>
              ) : (
                <ul className="flex flex-wrap gap-2">
                  {noResponseMembers.map((m) => (
                    <li key={m.memberId}>
                      <Link
                        href={`/oyuncu/${m.memberId}`}
                        className="inline-flex items-center gap-1.5 rounded-full border border-hairline bg-surface-2 px-2.5 py-1 text-xs font-medium text-ink-secondary hover:border-strong hover:text-ink"
                      >
                        <span>{m.displayName}</span>
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </div>
      </section>

      {/* Transparent Activity Log */}
      <MatchActivityFeed logs={activityLogs} />
    </div>
  );
}
