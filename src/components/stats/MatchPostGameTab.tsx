"use client";

import * as React from "react";
import Link from "next/link";
import { toPng } from "html-to-image";
import {
  Check,
  ChevronDown,
  ChevronUp,
  Clock,
  Copy,
  Lock,
  Minus,
  Plus,
  Share2,
  Star,
  Target,
  Trash2,
  Trophy,
  UserCheck,
  UserX,
} from "lucide-react";
import { toast } from "sonner";
import {
  Badge,
  Button,
  Dialog,
  EmptyState,
  PositionBadge,
  RosterRowSkeleton,
  Select,
} from "@/components/ui";
import {
  addMatchGoalAction,
  deleteMatchGoalAction,
  finalizeMatchVotingAction,
  getMatchVotingStateAction,
  saveMatchScoreAction,
  submitMatchRatingsAction,
  togglePlayerNoShowAction,
  type MyMatchRatingRow,
} from "@/lib/actions/stats";
import type {
  Database,
  GroupSettings,
  MatchGoalWithNames,
  MatchRegistrationWithProfile,
  MvpWeights,
  VotingPlayerBreakdown,
  VotingSummaryResult,
} from "@/lib/supabase/database.types";
import {
  cn,
  formatCountdown,
  formatMatchDateTime,
  getInitials,
} from "@/lib/utils";
import { formatWhatsAppResult } from "@/lib/whatsapp";
import { ShareableResultCard } from "./ShareableResultCard";

type MatchRow = Database["public"]["Tables"]["matches"]["Row"];

export interface MatchPostGameTabProps {
  match: MatchRow;
  registrations: MatchRegistrationWithProfile[];
  goals: MatchGoalWithNames[];
  currentMemberId: string | null;
  isAdmin: boolean;
  groupSettings: GroupSettings;
  venueName?: string | null;
}

const DEFAULT_WEIGHTS: MvpWeights = {
  rating: 1,
  goal: 1,
  assist: 0.5,
  win: 0.5,
  mvp_vote_share: 2,
};

const QUICK_SCORES = [5, 6, 7, 8, 9, 10] as const;

async function copyTextToClipboard(text: string): Promise<boolean> {
  try {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // Fallback below
  }

  try {
    const textarea = document.createElement("textarea");
    textarea.value = text;
    textarea.style.position = "fixed";
    textarea.style.left = "-9999px";
    document.body.appendChild(textarea);
    textarea.select();
    const ok = document.execCommand("copy");
    document.body.removeChild(textarea);
    return ok;
  } catch {
    return false;
  }
}

export function MatchPostGameTab(props: MatchPostGameTabProps) {
  const {
    match: initialMatch,
    registrations: initialRegistrations,
    goals: initialGoals,
    currentMemberId,
    isAdmin,
    groupSettings,
    venueName,
  } = props;

  // Local optimistic state synced with props
  const [match, setMatch] = React.useState<MatchRow>(initialMatch);
  const [registrations, setRegistrations] =
    React.useState<MatchRegistrationWithProfile[]>(initialRegistrations);
  const [goals, setGoals] = React.useState<MatchGoalWithNames[]>(initialGoals);

  React.useEffect(() => {
    setMatch(initialMatch);
  }, [initialMatch]);

  React.useEffect(() => {
    setRegistrations(initialRegistrations);
  }, [initialRegistrations]);

  React.useEffect(() => {
    setGoals(initialGoals);
  }, [initialGoals]);

  // Score editor state (Admin)
  const [scoreAInput, setScoreAInput] = React.useState<number>(
    initialMatch.score_a ?? 0
  );
  const [scoreBInput, setScoreBInput] = React.useState<number>(
    initialMatch.score_b ?? 0
  );
  const [savingScore, setSavingScore] = React.useState(false);
  const [completingMatch, setCompletingMatch] = React.useState(false);

  React.useEffect(() => {
    setScoreAInput(match.score_a ?? 0);
    setScoreBInput(match.score_b ?? 0);
  }, [match.score_a, match.score_b]);

  // Goal add form state (Admin)
  const [goalTeam, setGoalTeam] = React.useState<"A" | "B">("A");
  const [scorerId, setScorerId] = React.useState<string>("");
  const [assistId, setAssistId] = React.useState<string>("");
  const [addingGoal, setAddingGoal] = React.useState(false);
  const [deletingGoalId, setDeletingGoalId] = React.useState<string | null>(
    null
  );

  // No-show management state (Admin)
  const [noShowOpen, setNoShowOpen] = React.useState(false);
  const [togglingNoShowId, setTogglingNoShowId] = React.useState<string | null>(
    null
  );

  // Voting state
  const [votingLoading, setVotingLoading] = React.useState(false);
  const [votingError, setVotingError] = React.useState<string | null>(null);
  const [votingSummary, setVotingSummary] =
    React.useState<VotingSummaryResult | null>(null);
  const [ballotScores, setBallotScores] = React.useState<
    Record<string, number>
  >({});
  const [selectedMvpId, setSelectedMvpId] = React.useState<string | null>(null);
  const [submittingBallot, setSubmittingBallot] = React.useState(false);
  const [finalizeConfirmOpen, setFinalizeConfirmOpen] = React.useState(false);
  const [finalizingVoting, setFinalizingVoting] = React.useState(false);
  const [expandedBreakdownId, setExpandedBreakdownId] = React.useState<
    string | null
  >(null);

  // Share state
  const [copiedWhatsApp, setCopiedWhatsApp] = React.useState(false);
  const [exportingImage, setExportingImage] = React.useState(false);
  const shareCardRef = React.useRef<HTMLDivElement>(null);

  // Live countdown tick for voting close window
  const [nowMs, setNowMs] = React.useState<number>(() => Date.now());
  React.useEffect(() => {
    if (!votingSummary || votingSummary.is_revealed || !votingSummary.voting_closes_at) {
      return;
    }
    const timer = window.setInterval(() => setNowMs(Date.now()), 30_000);
    return () => window.clearInterval(timer);
  }, [votingSummary]);

  const votingEnabled = groupSettings.feature_toggles?.voting !== false;
  const assistsEnabled = groupSettings.feature_toggles?.assists !== false;
  const reliabilityEnabled =
    groupSettings.feature_toggles?.reliability !== false;

  const mainPlayers = React.useMemo(
    () => registrations.filter((r) => r.status === "main"),
    [registrations]
  );

  const attendanceCandidates = React.useMemo(
    () =>
      registrations
        .filter((r) => r.status === "main" || r.status === "no_show")
        .sort((a, b) => a.display_name.localeCompare(b.display_name, "tr-TR")),
    [registrations]
  );

  const memberNameMap = React.useMemo(() => {
    const map = new Map<string, string>();
    registrations.forEach((r) => map.set(r.member_id, r.display_name));
    return map;
  }, [registrations]);

  const goalsByTeam = React.useMemo(
    () => ({
      A: goals.filter((g) => g.team === "A"),
      B: goals.filter((g) => g.team === "B"),
    }),
    [goals]
  );

  const playerMatchStats = React.useMemo(() => {
    const map = new Map<string, { goals: number; assists: number }>();
    for (const g of goals) {
      const s = map.get(g.scorer_member_id) ?? { goals: 0, assists: 0 };
      s.goals += 1;
      map.set(g.scorer_member_id, s);
      if (g.assist_member_id) {
        const a = map.get(g.assist_member_id) ?? { goals: 0, assists: 0 };
        a.assists += 1;
        map.set(g.assist_member_id, a);
      }
    }
    return map;
  }, [goals]);

  // Eligible teammates to rate (main participants excluding self)
  const callerRegistration = React.useMemo(
    () =>
      currentMemberId
        ? mainPlayers.find((r) => r.member_id === currentMemberId) ?? null
        : null,
    [mainPlayers, currentMemberId]
  );

  const canCallerVote = Boolean(
    callerRegistration && !callerRegistration.is_guest
  );

  const rateablePlayers = React.useMemo(
    () =>
      mainPlayers
        .filter((r) => r.member_id !== currentMemberId)
        .sort((a, b) => {
          if (a.team !== b.team) {
            if (a.team === "A") return -1;
            if (b.team === "A") return 1;
          }
          return a.display_name.localeCompare(b.display_name, "tr-TR");
        }),
    [mainPlayers, currentMemberId]
  );

  // Sync default scorer selection when team toggles
  const scorerCandidates = React.useMemo(() => {
    const sameTeam = mainPlayers.filter((p) => p.team === goalTeam);
    const others = mainPlayers.filter((p) => p.team !== goalTeam);
    return sameTeam.length > 0 ? [...sameTeam, ...others] : mainPlayers;
  }, [mainPlayers, goalTeam]);

  React.useEffect(() => {
    if (
      scorerId &&
      !scorerCandidates.some((p) => p.member_id === scorerId)
    ) {
      setScorerId("");
    }
  }, [scorerCandidates, scorerId]);

  React.useEffect(() => {
    if (assistId && assistId === scorerId) {
      setAssistId("");
    }
  }, [scorerId, assistId]);

  // Load voting summary + caller's own ratings whenever match is completed
  const loadVotingState = React.useCallback(async () => {
    if (match.status !== "completed" || !votingEnabled) {
      setVotingSummary(null);
      return;
    }

    setVotingLoading(true);
    setVotingError(null);
    const res = await getMatchVotingStateAction(match.id);
    if (!res.ok) {
      setVotingError(res.error);
      setVotingLoading(false);
      return;
    }

    setVotingSummary(res.data.summary);

    // Seed ballot scores with caller's existing ratings (or 7.0 default for unrated teammates)
    const existingMap = new Map<string, MyMatchRatingRow>();
    res.data.myRatings.forEach((row) =>
      existingMap.set(row.target_member_id, row)
    );

    const nextScores: Record<string, number> = {};
    let mvpChoice: string | null = null;

    for (const player of rateablePlayers) {
      const saved = existingMap.get(player.member_id);
      nextScores[player.member_id] = saved ? saved.score : 7;
      if (saved?.is_mvp_vote) {
        mvpChoice = player.member_id;
      }
    }

    setBallotScores(nextScores);
    setSelectedMvpId(mvpChoice);
    setVotingLoading(false);
  }, [match.id, match.status, votingEnabled, rateablePlayers]);

  React.useEffect(() => {
    void loadVotingState();
  }, [loadVotingState]);

  const mvpPlayer: VotingPlayerBreakdown | null = React.useMemo(() => {
    if (!votingSummary?.is_revealed || votingSummary.players.length === 0) {
      return null;
    }
    return (
      votingSummary.players.find((p) => p.is_mvp) ??
      votingSummary.players[0] ??
      null
    );
  }, [votingSummary]);

  const mvpNameForShare =
    mvpPlayer?.display_name ??
    (match.mvp_member_id ? memberNameMap.get(match.mvp_member_id) ?? null : null);

  // Handlers
  const handleSaveScore = async (markCompleted: boolean) => {
    if (savingScore || completingMatch) return;
    if (markCompleted) {
      setCompletingMatch(true);
    } else {
      setSavingScore(true);
    }

    const res = await saveMatchScoreAction({
      matchId: match.id,
      scoreA: scoreAInput,
      scoreB: scoreBInput,
      markCompleted,
      votingRevealHours: groupSettings.voting_reveal_hours ?? 24,
    });

    if (!res.ok) {
      toast.error(res.error);
    } else {
      setMatch(res.data.match);
      toast.success(
        res.data.completedNow
          ? "Maç tamamlandı ve oylama açıldı!"
          : "Maç skoru kaydedildi."
      );
      if (res.data.completedNow || res.data.match.status === "completed") {
        void loadVotingState();
      }
    }

    setSavingScore(false);
    setCompletingMatch(false);
  };

  const handleAddGoal = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!scorerId) {
      toast.error("Önce gol atan oyuncuyu seç.");
      return;
    }

    setAddingGoal(true);
    const res = await addMatchGoalAction({
      matchId: match.id,
      team: goalTeam,
      scorerMemberId: scorerId,
      assistMemberId: assistsEnabled && assistId ? assistId : null,
    });

    if (!res.ok) {
      toast.error(res.error);
    } else {
      const newGoal: MatchGoalWithNames = {
        ...res.data.goal,
        scorer_name: memberNameMap.get(scorerId) ?? "Oyuncu",
        assist_name:
          assistsEnabled && assistId
            ? memberNameMap.get(assistId) ?? null
            : null,
      };
      setGoals((prev) => [...prev, newGoal]);
      setScorerId("");
      setAssistId("");
      toast.success("Gol kaydı eklendi.");
      if (votingSummary?.is_revealed) {
        void loadVotingState();
      }
    }
    setAddingGoal(false);
  };

  const handleDeleteGoal = async (goalId: string) => {
    if (deletingGoalId) return;
    setDeletingGoalId(goalId);
    const res = await deleteMatchGoalAction({ matchId: match.id, goalId });
    if (!res.ok) {
      toast.error(res.error);
    } else {
      setGoals((prev) => prev.filter((g) => g.id !== goalId));
      toast.success("Gol kaydı silindi.");
      if (votingSummary?.is_revealed) {
        void loadVotingState();
      }
    }
    setDeletingGoalId(null);
  };

  const handleToggleNoShow = async (reg: MatchRegistrationWithProfile) => {
    if (togglingNoShowId) return;
    setTogglingNoShowId(reg.id);
    const markNoShow = reg.status !== "no_show";

    const res = await togglePlayerNoShowAction({
      matchId: match.id,
      registrationId: reg.id,
      memberId: reg.member_id,
      displayName: reg.display_name,
      markNoShow,
    });

    if (!res.ok) {
      toast.error(res.error);
    } else {
      setRegistrations((prev) =>
        prev.map((item) =>
          item.id === reg.id ? { ...item, status: res.data.status } : item
        )
      );
      toast.success(
        markNoShow
          ? `${reg.display_name} gelmedi olarak işaretlendi.`
          : `${reg.display_name} tekrar oynadı olarak işaretlendi.`
      );
    }
    setTogglingNoShowId(null);
  };

  const adjustPlayerScore = (memberId: string, delta: number) => {
    setBallotScores((prev) => {
      const current = prev[memberId] ?? 7;
      const clamped = Math.max(1, Math.min(10, Math.round((current + delta) * 2) / 2));
      return { ...prev, [memberId]: clamped };
    });
  };

  const handleSubmitBallot = async () => {
    if (submittingBallot) return;
    if (rateablePlayers.length === 0) {
      toast.error("Puanlanacak takım arkadaşı bulunamadı.");
      return;
    }
    if (!selectedMvpId) {
      toast.error("Lütfen Maçın Oyuncusu (MVP) için 1 kişi seç.");
      return;
    }

    setSubmittingBallot(true);
    const payload = rateablePlayers.map((p) => ({
      target_member_id: p.member_id,
      score: ballotScores[p.member_id] ?? 7,
      is_mvp_vote: p.member_id === selectedMvpId,
    }));

    const res = await submitMatchRatingsAction({
      matchId: match.id,
      ratings: payload,
    });

    if (!res.ok) {
      toast.error(res.error);
    } else {
      toast.success(
        res.data.auto_revealed
          ? "Tüm oyuncular oyladı! Maçın Oyuncusu açıklandı."
          : "Oylaman anonim olarak kaydedildi."
      );
      await loadVotingState();
    }
    setSubmittingBallot(false);
  };

  const handleFinalizeVoting = async () => {
    if (finalizingVoting) return;
    setFinalizingVoting(true);
    const res = await finalizeMatchVotingAction(match.id);
    if (!res.ok) {
      toast.error(res.error);
    } else {
      setFinalizeConfirmOpen(false);
      toast.success("Oylama sonuçlandırıldı ve MVP açıklandı!");
      await loadVotingState();
    }
    setFinalizingVoting(false);
  };

  const handleCopyWhatsApp = async () => {
    const url =
      typeof window !== "undefined"
        ? `${window.location.origin}/mac/${match.id}`
        : undefined;

    const text = formatWhatsAppResult({
      match,
      goals,
      mvpName: mvpNameForShare,
      venueName,
      url,
    });

    const copied = await copyTextToClipboard(text);
    if (copied) {
      setCopiedWhatsApp(true);
      toast.success("Maç özeti WhatsApp için kopyalandı!");
      window.setTimeout(() => setCopiedWhatsApp(false), 2200);
    } else {
      toast.error("Metin kopyalanamadı. Lütfen tekrar dene.");
    }
  };

  const handleShareResultImage = async () => {
    if (exportingImage || !shareCardRef.current) return;
    setExportingImage(true);
    try {
      const dataUrl = await toPng(shareCardRef.current, {
        cacheBust: true,
        pixelRatio: 2,
        backgroundColor: "#0B0F0D",
      });

      const filename = `abonman-${match.id.slice(0, 8)}-sonuc.png`;

      // Try native Web Share API with PNG File first (mobile iOS / Android WhatsApp direct share!)
      if (typeof navigator !== "undefined" && typeof navigator.share === "function") {
        try {
          const response = await fetch(dataUrl);
          const blob = await response.blob();
          const file = new File([blob], filename, { type: "image/png" });
          if (navigator.canShare && navigator.canShare({ files: [file] })) {
            await navigator.share({
              files: [file],
              title: `${match.title} — Maç Sonucu`,
              text: `${match.team_a_name} ${match.score_a ?? 0} - ${match.score_b ?? 0} ${match.team_b_name}`,
            });
            toast.success("Maç sonucu kartı paylaşıldı!");
            setExportingImage(false);
            return;
          }
        } catch (shareErr) {
          // If user cancelled the native share sheet, don't trigger download
          if (
            shareErr instanceof DOMException &&
            shareErr.name === "AbortError"
          ) {
            setExportingImage(false);
            return;
          }
        }
      }

      // Automatic crisp PNG download fallback
      const link = document.createElement("a");
      link.download = filename;
      link.href = dataUrl;
      document.body.appendChild(link);
      link.click();
      document.body.removeChild(link);
      toast.success("Maç sonucu kartı PNG olarak indirildi.");
    } catch {
      toast.error("Sonuç kartı oluşturulamadı. Lütfen tekrar dene.");
    } finally {
      setExportingImage(false);
    }
  };

  const hasScore = match.score_a !== null && match.score_b !== null;
  const winnerSide =
    hasScore && match.score_a !== match.score_b
      ? (match.score_a ?? 0) > (match.score_b ?? 0)
        ? "A"
        : "B"
      : null;

  const goalTotalsDifferFromScore =
    goals.length > 0 &&
    (goalsByTeam.A.length !== scoreAInput ||
      goalsByTeam.B.length !== scoreBInput);

  const weights = votingSummary?.weights ?? groupSettings.mvp_weights ?? DEFAULT_WEIGHTS;

  const votingCountdown = React.useMemo(() => {
    if (!votingSummary?.voting_closes_at) return null;
    return formatCountdown(votingSummary.voting_closes_at, new Date(nowMs));
  }, [votingSummary?.voting_closes_at, nowMs]);

  return (
    <div className="space-y-6">
      {/* Off-screen PNG export target */}
      <div
        aria-hidden="true"
        className="pointer-events-none fixed -left-[9999px] top-0 opacity-100"
      >
        <ShareableResultCard
          ref={shareCardRef}
          match={match}
          goals={goals}
          mvp={mvpPlayer}
          venueName={venueName}
        />
      </div>

      {/* SECTION 1: Scoreboard + Share + Admin Score Controls */}
      <section className="rounded-card border border-hairline bg-surface p-5">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="text-xs font-medium text-ink-secondary tabular-nums">
            {formatMatchDateTime(match.kickoff_at)}
            {venueName ? ` · ${venueName}` : ""}
          </div>
          <Badge
            variant={
              match.status === "completed"
                ? votingSummary?.is_revealed
                  ? "accent"
                  : "success"
                : "neutral"
            }
            size="sm"
            dot
          >
            {match.status === "completed"
              ? votingSummary?.is_revealed
                ? "Sonuçlandı"
                : "Tamamlandı"
              : "Skor Bekleniyor"}
          </Badge>
        </div>

        {/* Stadium Scoreboard */}
        <div className="mt-5 grid grid-cols-[1fr_auto_1fr] items-center gap-3 sm:gap-5">
          {/* Team A */}
          <div className="min-w-0 text-left">
            <div className="flex items-center gap-2">
              <span
                className="h-3 w-3 shrink-0 rounded-full border border-strong"
                style={{ backgroundColor: match.team_a_color || "#F2F6F3" }}
                aria-hidden="true"
              />
              <span
                className={cn(
                  "truncate text-base font-semibold sm:text-lg",
                  winnerSide === "A" ? "text-accent" : "text-ink"
                )}
              >
                {match.team_a_name}
              </span>
            </div>
            {winnerSide === "A" && (
              <p className="mt-1 text-xs font-medium text-success">Galip</p>
            )}
          </div>

          {/* Numerals */}
          <div className="flex items-center gap-3 sm:gap-4">
            <span
              className={cn(
                "font-scoreboard text-5xl font-extrabold leading-none sm:text-6xl",
                winnerSide === "A" ? "text-accent" : "text-ink"
              )}
            >
              {hasScore ? match.score_a : "—"}
            </span>
            <span className="font-scoreboard text-3xl font-bold leading-none text-ink-muted">
              —
            </span>
            <span
              className={cn(
                "font-scoreboard text-5xl font-extrabold leading-none sm:text-6xl",
                winnerSide === "B" ? "text-accent" : "text-ink"
              )}
            >
              {hasScore ? match.score_b : "—"}
            </span>
          </div>

          {/* Team B */}
          <div className="min-w-0 text-right">
            <div className="flex items-center justify-end gap-2">
              <span
                className={cn(
                  "truncate text-base font-semibold sm:text-lg",
                  winnerSide === "B" ? "text-accent" : "text-ink"
                )}
              >
                {match.team_b_name}
              </span>
              <span
                className="h-3 w-3 shrink-0 rounded-full border border-strong"
                style={{ backgroundColor: match.team_b_color || "#1C2420" }}
                aria-hidden="true"
              />
            </div>
            {winnerSide === "B" && (
              <p className="mt-1 text-xs font-medium text-success">Galip</p>
            )}
          </div>
        </div>

        {hasScore && match.score_a === match.score_b && (
          <p className="mt-2 text-center text-xs font-medium text-waitlist">
            Beraberlik
          </p>
        )}

        {/* 1-Tap Share Bar */}
        <div className="mt-5 flex flex-wrap items-center gap-2.5 border-t border-hairline pt-4">
          <Button
            size="sm"
            variant="secondary"
            onClick={handleCopyWhatsApp}
            className="flex-1 sm:flex-none"
          >
            {copiedWhatsApp ? (
              <Check className="h-4 w-4 text-success" aria-hidden="true" />
            ) : (
              <Copy className="h-4 w-4" aria-hidden="true" />
            )}
            WhatsApp Özeti Kopyala
          </Button>
          <Button
            size="sm"
            variant="secondary"
            loading={exportingImage}
            loadingText="Hazırlanıyor..."
            onClick={handleShareResultImage}
            className="flex-1 sm:flex-none"
          >
            <Share2 className="h-4 w-4" aria-hidden="true" />
            Sonuç Kartı Paylaş / İndir
          </Button>
        </div>

        {/* Admin Score Controls */}
        {isAdmin && (
          <div className="mt-5 border-t border-hairline pt-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-semibold text-ink">
                Skor ve Maç Durumu Yönetimi
              </h3>
              {goalTotalsDifferFromScore && (
                <button
                  type="button"
                  onClick={() => {
                    setScoreAInput(goalsByTeam.A.length);
                    setScoreBInput(goalsByTeam.B.length);
                  }}
                  className="pressable text-xs font-medium text-accent underline underline-offset-4"
                >
                  Skoru gollere eşitle ({goalsByTeam.A.length} -{" "}
                  {goalsByTeam.B.length})
                </button>
              )}
            </div>

            <div className="mt-3 grid grid-cols-1 gap-3 sm:grid-cols-2">
              {/* Team A Stepper */}
              <div className="flex items-center justify-between gap-2 rounded-control bg-surface-2 px-3 py-2">
                <div className="flex min-w-0 items-center gap-2">
                  <span
                    className="h-2.5 w-2.5 shrink-0 rounded-full border border-strong"
                    style={{ backgroundColor: match.team_a_color || "#F2F6F3" }}
                    aria-hidden="true"
                  />
                  <span className="truncate text-sm font-medium text-ink">
                    {match.team_a_name}
                  </span>
                </div>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    aria-label={`${match.team_a_name} skorunu azalt`}
                    onClick={() => setScoreAInput((v) => Math.max(0, v - 1))}
                    className="pressable flex h-9 w-9 items-center justify-center rounded-control border border-hairline bg-surface text-ink hover:border-strong"
                  >
                    <Minus className="h-4 w-4" aria-hidden="true" />
                  </button>
                  <input
                    type="number"
                    inputMode="numeric"
                    min={0}
                    max={99}
                    aria-label={`${match.team_a_name} skoru`}
                    value={scoreAInput}
                    onChange={(e) =>
                      setScoreAInput(
                        Math.max(0, Math.min(99, parseInt(e.target.value, 10) || 0))
                      )
                    }
                    className="h-9 w-14 rounded-control border border-hairline bg-surface text-center font-scoreboard text-xl font-bold text-ink focus:border-accent focus:outline-none"
                  />
                  <button
                    type="button"
                    aria-label={`${match.team_a_name} skorunu artır`}
                    onClick={() => setScoreAInput((v) => Math.min(99, v + 1))}
                    className="pressable flex h-9 w-9 items-center justify-center rounded-control border border-hairline bg-surface text-ink hover:border-strong"
                  >
                    <Plus className="h-4 w-4" aria-hidden="true" />
                  </button>
                </div>
              </div>

              {/* Team B Stepper */}
              <div className="flex items-center justify-between gap-2 rounded-control bg-surface-2 px-3 py-2">
                <div className="flex min-w-0 items-center gap-2">
                  <span
                    className="h-2.5 w-2.5 shrink-0 rounded-full border border-strong"
                    style={{ backgroundColor: match.team_b_color || "#1C2420" }}
                    aria-hidden="true"
                  />
                  <span className="truncate text-sm font-medium text-ink">
                    {match.team_b_name}
                  </span>
                </div>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    aria-label={`${match.team_b_name} skorunu azalt`}
                    onClick={() => setScoreBInput((v) => Math.max(0, v - 1))}
                    className="pressable flex h-9 w-9 items-center justify-center rounded-control border border-hairline bg-surface text-ink hover:border-strong"
                  >
                    <Minus className="h-4 w-4" aria-hidden="true" />
                  </button>
                  <input
                    type="number"
                    inputMode="numeric"
                    min={0}
                    max={99}
                    aria-label={`${match.team_b_name} skoru`}
                    value={scoreBInput}
                    onChange={(e) =>
                      setScoreBInput(
                        Math.max(0, Math.min(99, parseInt(e.target.value, 10) || 0))
                      )
                    }
                    className="h-9 w-14 rounded-control border border-hairline bg-surface text-center font-scoreboard text-xl font-bold text-ink focus:border-accent focus:outline-none"
                  />
                  <button
                    type="button"
                    aria-label={`${match.team_b_name} skorunu artır`}
                    onClick={() => setScoreBInput((v) => Math.min(99, v + 1))}
                    className="pressable flex h-9 w-9 items-center justify-center rounded-control border border-hairline bg-surface text-ink hover:border-strong"
                  >
                    <Plus className="h-4 w-4" aria-hidden="true" />
                  </button>
                </div>
              </div>
            </div>

            <div className="mt-3.5 flex flex-wrap items-center gap-2.5">
              {match.status !== "completed" ? (
                <>
                  <Button
                    variant="primary"
                    loading={completingMatch}
                    loadingText="Tamamlanıyor..."
                    onClick={() => void handleSaveScore(true)}
                  >
                    <Check className="h-4 w-4" aria-hidden="true" />
                    Maçı Tamamla ve Oylamayı Başlat
                  </Button>
                  <Button
                    variant="secondary"
                    loading={savingScore}
                    loadingText="Kaydediliyor..."
                    onClick={() => void handleSaveScore(false)}
                  >
                    Yalnızca Skoru Kaydet
                  </Button>
                </>
              ) : (
                <Button
                  variant="secondary"
                  loading={savingScore}
                  loadingText="Güncelleniyor..."
                  onClick={() => void handleSaveScore(false)}
                >
                  Skoru Güncelle
                </Button>
              )}
            </div>
          </div>
        )}
      </section>

      {/* SECTION 2: Goals & Assists */}
      <section className="rounded-card border border-hairline bg-surface p-5">
        <div className="flex items-center justify-between gap-2">
          <h2 className="text-base font-semibold text-ink">
            {assistsEnabled ? "Gol ve Asist Kayıtları" : "Gol Kayıtları"}
          </h2>
          <Badge variant="neutral" size="sm">
            {goals.length} Gol
          </Badge>
        </div>

        {goals.length === 0 ? (
          <p className="mt-3 text-sm text-ink-secondary">
            {isAdmin
              ? "Henüz gol kaydı girilmedi. Aşağıdan gol ve asistleri ekleyebilirsin."
              : "Bu maç için henüz gol kaydı girilmedi."}
          </p>
        ) : (
          <div className="mt-4 grid grid-cols-1 gap-4 sm:grid-cols-2 sm:gap-6">
            {(["A", "B"] as const).map((side) => {
              const teamName =
                side === "A" ? match.team_a_name : match.team_b_name;
              const teamColor =
                side === "A" ? match.team_a_color : match.team_b_color;
              const sideGoals = goalsByTeam[side];
              return (
                <div key={side} className="min-w-0">
                  <div className="flex items-center justify-between border-b border-hairline pb-2">
                    <div className="flex items-center gap-2">
                      <span
                        className="h-2.5 w-2.5 rounded-full border border-strong"
                        style={{ backgroundColor: teamColor || "#F2F6F3" }}
                        aria-hidden="true"
                      />
                      <span className="text-sm font-semibold text-ink">
                        {teamName}
                      </span>
                    </div>
                    <span className="text-xs font-semibold tabular-nums text-ink-secondary">
                      {sideGoals.length} gol
                    </span>
                  </div>

                  {sideGoals.length === 0 ? (
                    <p className="py-3 text-xs text-ink-muted">Gol yok</p>
                  ) : (
                    <ul className="divide-y divide-hairline">
                      {sideGoals.map((goal) => (
                        <li
                          key={goal.id}
                          className="flex items-center justify-between gap-2 py-2.5"
                        >
                          <div className="min-w-0">
                            <div className="flex items-center gap-1.5">
                              <Target
                                className="h-3.5 w-3.5 shrink-0 text-accent"
                                aria-hidden="true"
                              />
                              <Link
                                href={`/oyuncu/${goal.scorer_member_id}`}
                                className="truncate text-sm font-medium text-ink hover:text-accent"
                              >
                                {goal.scorer_name}
                              </Link>
                            </div>
                            {assistsEnabled && goal.assist_name && (
                              <p className="mt-0.5 pl-5 text-xs text-ink-secondary">
                                Asist: {goal.assist_name}
                              </p>
                            )}
                          </div>

                          {isAdmin && (
                            <button
                              type="button"
                              disabled={deletingGoalId === goal.id}
                              onClick={() => void handleDeleteGoal(goal.id)}
                              aria-label={`${goal.scorer_name} golünü sil`}
                              className="pressable flex h-8 w-8 shrink-0 items-center justify-center rounded-control text-ink-muted hover:bg-danger-subtle hover:text-danger disabled:opacity-45"
                            >
                              <Trash2 className="h-3.5 w-3.5" aria-hidden="true" />
                            </button>
                          )}
                        </li>
                      ))}
                    </ul>
                  )}
                </div>
              );
            })}
          </div>
        )}

        {/* Admin Inline Add Goal Form */}
        {isAdmin && mainPlayers.length > 0 && (
          <form
            onSubmit={handleAddGoal}
            className="mt-5 space-y-3 border-t border-hairline pt-4"
          >
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="text-sm font-medium text-ink">Gol Ekle</span>
              <div className="inline-flex rounded-control border border-hairline bg-surface-2 p-0.5">
                {(["A", "B"] as const).map((side) => {
                  const active = goalTeam === side;
                  const name =
                    side === "A" ? match.team_a_name : match.team_b_name;
                  const color =
                    side === "A" ? match.team_a_color : match.team_b_color;
                  return (
                    <button
                      key={side}
                      type="button"
                      onClick={() => setGoalTeam(side)}
                      className={cn(
                        "pressable flex h-8 items-center gap-1.5 rounded-[8px] px-3 text-xs font-medium",
                        active
                          ? "bg-surface text-ink"
                          : "text-ink-secondary hover:text-ink"
                      )}
                    >
                      <span
                        className="h-2 w-2 rounded-full border border-strong"
                        style={{ backgroundColor: color || "#F2F6F3" }}
                        aria-hidden="true"
                      />
                      {name}
                    </button>
                  );
                })}
              </div>
            </div>

            <div
              className={cn(
                "grid grid-cols-1 gap-3",
                assistsEnabled ? "sm:grid-cols-[1fr_1fr_auto]" : "sm:grid-cols-[1fr_auto]"
              )}
            >
              <Select
                aria-label="Gol atan oyuncu"
                value={scorerId}
                onChange={(e) => setScorerId(e.target.value)}
                options={[
                  { value: "", label: "Gol atan oyuncu seç..." },
                  ...scorerCandidates.map((p) => ({
                    value: p.member_id,
                    label: `${p.display_name}${
                      p.team === "A"
                        ? ` (${match.team_a_name})`
                        : p.team === "B"
                          ? ` (${match.team_b_name})`
                          : ""
                    }`,
                  })),
                ]}
              />

              {assistsEnabled && (
                <Select
                  aria-label="Asist yapan oyuncu (opsiyonel)"
                  value={assistId}
                  onChange={(e) => setAssistId(e.target.value)}
                  options={[
                    { value: "", label: "Asist yok (opsiyonel)" },
                    ...scorerCandidates
                      .filter((p) => p.member_id !== scorerId)
                      .map((p) => ({
                        value: p.member_id,
                        label: p.display_name,
                      })),
                  ]}
                />
              )}

              <Button
                type="submit"
                variant="primary"
                loading={addingGoal}
                loadingText="Ekleniyor..."
                disabled={!scorerId}
              >
                <Plus className="h-4 w-4" aria-hidden="true" />
                Gol Ekle
              </Button>
            </div>
          </form>
        )}
      </section>

      {/* SECTION 3: Anonymous 1-10 Ratings & MVP Voting */}
      {votingEnabled && (
        <section className="rounded-card border border-hairline bg-surface p-5">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-base font-semibold text-ink">
              Oyuncu Puanlama ve Maçın Oyuncusu (MVP)
            </h2>
            {votingSummary && (
              <Badge
                variant={votingSummary.is_revealed ? "accent" : "info"}
                size="sm"
                dot
              >
                {votingSummary.is_revealed
                  ? `${votingSummary.voters_count}/${votingSummary.eligible_voters_count} Oy · Açıklandı`
                  : `${votingSummary.voters_count}/${votingSummary.eligible_voters_count} Oyuncu Oyladı`}
              </Badge>
            )}
          </div>

          {match.status !== "completed" ? (
            <p className="mt-3 text-sm leading-relaxed text-ink-secondary">
              Maç tamamlandığında oynayan oyuncular 1–10 arası anonim puan
              verebilir ve Maçın Oyuncusu (MVP) için oy kullanabilir.
            </p>
          ) : votingLoading && !votingSummary ? (
            <div className="mt-4">
              <RosterRowSkeleton count={4} />
            </div>
          ) : votingError ? (
            <div className="mt-4">
              <EmptyState
                className="border-0 bg-transparent px-2 py-6"
                title="Oylama bilgisi yüklenemedi"
                description={votingError}
                action={
                  <Button
                    size="sm"
                    variant="secondary"
                    onClick={() => void loadVotingState()}
                  >
                    Tekrar Dene
                  </Button>
                }
              />
            </div>
          ) : votingSummary && !votingSummary.is_revealed ? (
            /* ---- VOTING OPEN (PRE-REVEAL) ---- */
            <div className="mt-4 space-y-5">
              {/* Progress & Anonymity Strip */}
              <div className="space-y-2.5">
                <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-ink-secondary tabular-nums">
                  <span className="font-medium text-ink">
                    {votingSummary.voters_count} /{" "}
                    {votingSummary.eligible_voters_count} oyuncu oyladı
                  </span>
                  {votingCountdown && !votingCountdown.isPast && (
                    <span className="inline-flex items-center gap-1 text-ink-secondary">
                      <Clock className="h-3.5 w-3.5" aria-hidden="true" />
                      Kapanışa {votingCountdown.formatted}
                    </span>
                  )}
                </div>

                <div className="h-2 w-full overflow-hidden rounded-full bg-surface-2">
                  <div
                    className="h-full rounded-full bg-accent transition-[width] duration-300 ease-out"
                    style={{
                      width: `${
                        votingSummary.eligible_voters_count > 0
                          ? Math.min(
                              100,
                              Math.round(
                                (votingSummary.voters_count /
                                  votingSummary.eligible_voters_count) *
                                  100
                              )
                            )
                          : 0
                      }%`,
                    }}
                  />
                </div>

                <div className="flex flex-wrap items-center justify-between gap-3 pt-1">
                  <p className="flex items-center gap-1.5 text-xs leading-relaxed text-ink-secondary">
                    <Lock className="h-3.5 w-3.5 shrink-0 text-ink-muted" aria-hidden="true" />
                    Oylar tamamen anonimdir. Herkes oyladığında veya süre
                    dolduğunda yalnızca ortalamalar açıklanır.
                  </p>
                  {isAdmin && (
                    <Button
                      size="sm"
                      variant="secondary"
                      onClick={() => setFinalizeConfirmOpen(true)}
                    >
                      Oylamayı Şimdi Açıkla
                    </Button>
                  )}
                </div>
              </div>

              {/* Eligible Participant Ballot */}
              {canCallerVote ? (
                <div className="border-t border-hairline pt-4">
                  <div className="flex flex-wrap items-center justify-between gap-2 pb-3">
                    <p className="text-sm font-medium text-ink">
                      {votingSummary.has_caller_voted
                        ? "Oylaman kaydedildi — açıklanana kadar güncelleyebilirsin"
                        : "Takım arkadaşlarını 1–10 puanla ve 1 MVP seç"}
                    </p>
                    {votingSummary.has_caller_voted && (
                      <Badge variant="success" size="sm">
                        Oyun Kayıtlı
                      </Badge>
                    )}
                  </div>

                  {rateablePlayers.length === 0 ? (
                    <p className="text-sm text-ink-secondary">
                      Bu maçta puanlanacak başka oyuncu bulunmuyor.
                    </p>
                  ) : (
                    <>
                      <ul className="divide-y divide-hairline">
                        {rateablePlayers.map((player) => {
                          const score = ballotScores[player.member_id] ?? 7;
                          const isMvpSelected =
                            selectedMvpId === player.member_id;
                          const stats = playerMatchStats.get(player.member_id);
                          const teamColor =
                            player.team === "A"
                              ? match.team_a_color
                              : player.team === "B"
                                ? match.team_b_color
                                : null;

                          return (
                            <li
                              key={player.member_id}
                              className="py-3.5 first:pt-1"
                            >
                              <div className="flex items-center justify-between gap-3">
                                <div className="flex min-w-0 items-center gap-2.5">
                                  <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-surface-2 text-xs font-semibold text-ink">
                                    {getInitials(player.display_name)}
                                  </span>
                                  <div className="min-w-0">
                                    <div className="flex items-center gap-1.5">
                                      {teamColor && (
                                        <span
                                          className="h-2 w-2 shrink-0 rounded-full border border-strong"
                                          style={{ backgroundColor: teamColor }}
                                          aria-hidden="true"
                                        />
                                      )}
                                      <span className="truncate text-sm font-semibold text-ink">
                                        {player.display_name}
                                      </span>
                                      <PositionBadge
                                        position={player.primary_position}
                                        size="sm"
                                      />
                                    </div>
                                    {stats && (stats.goals > 0 || stats.assists > 0) && (
                                      <p className="mt-0.5 text-xs text-ink-secondary tabular-nums">
                                        {stats.goals > 0
                                          ? `${stats.goals} Gol`
                                          : ""}
                                        {stats.goals > 0 && stats.assists > 0
                                          ? " · "
                                          : ""}
                                        {stats.assists > 0
                                          ? `${stats.assists} Asist`
                                          : ""}
                                      </p>
                                    )}
                                  </div>
                                </div>

                                <div className="flex items-center gap-2 shrink-0">
                                  <span className="font-scoreboard min-w-[2.4rem] text-right text-2xl font-bold text-ink">
                                    {score.toFixed(1)}
                                  </span>
                                  <button
                                    type="button"
                                    onClick={() =>
                                      setSelectedMvpId((prev) =>
                                        prev === player.member_id
                                          ? null
                                          : player.member_id
                                      )
                                    }
                                    aria-pressed={isMvpSelected}
                                    aria-label={`${player.display_name} için MVP seç`}
                                    className={cn(
                                      "pressable inline-flex h-9 items-center gap-1 rounded-control border px-2.5 text-xs font-semibold",
                                      isMvpSelected
                                        ? "border-accent-border bg-accent-subtle text-accent"
                                        : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                                    )}
                                  >
                                    <Star
                                      className={cn(
                                        "h-3.5 w-3.5",
                                        isMvpSelected && "fill-current"
                                      )}
                                      aria-hidden="true"
                                    />
                                    MVP
                                  </button>
                                </div>
                              </div>

                              {/* Rating Slider + Quick Tap Controls */}
                              <div className="mt-2.5 flex flex-wrap items-center gap-2">
                                <div className="flex flex-1 items-center gap-2 min-w-[200px]">
                                  <button
                                    type="button"
                                    aria-label={`${player.display_name} puanını 0.5 azalt`}
                                    onClick={() =>
                                      adjustPlayerScore(player.member_id, -0.5)
                                    }
                                    className="pressable flex h-8 w-8 shrink-0 items-center justify-center rounded-control border border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                                  >
                                    <Minus className="h-3.5 w-3.5" aria-hidden="true" />
                                  </button>
                                  <input
                                    type="range"
                                    min={1}
                                    max={10}
                                    step={0.5}
                                    value={score}
                                    aria-label={`${player.display_name} puanı`}
                                    onChange={(e) =>
                                      setBallotScores((prev) => ({
                                        ...prev,
                                        [player.member_id]: parseFloat(
                                          e.target.value
                                        ),
                                      }))
                                    }
                                    className="h-2 flex-1 cursor-pointer appearance-none rounded-full bg-surface-3 accent-[var(--accent)]"
                                  />
                                  <button
                                    type="button"
                                    aria-label={`${player.display_name} puanını 0.5 artır`}
                                    onClick={() =>
                                      adjustPlayerScore(player.member_id, 0.5)
                                    }
                                    className="pressable flex h-8 w-8 shrink-0 items-center justify-center rounded-control border border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                                  >
                                    <Plus className="h-3.5 w-3.5" aria-hidden="true" />
                                  </button>
                                </div>

                                <div className="flex items-center gap-1">
                                  {QUICK_SCORES.map((val) => {
                                    const active = score === val;
                                    return (
                                      <button
                                        key={val}
                                        type="button"
                                        onClick={() =>
                                          setBallotScores((prev) => ({
                                            ...prev,
                                            [player.member_id]: val,
                                          }))
                                        }
                                        className={cn(
                                          "pressable h-7 w-7 rounded-[7px] text-xs font-semibold tabular-nums",
                                          active
                                            ? "bg-accent text-accent-ink"
                                            : "bg-surface-2 text-ink-secondary hover:bg-surface-3 hover:text-ink"
                                        )}
                                      >
                                        {val}
                                      </button>
                                    );
                                  })}
                                </div>
                              </div>
                            </li>
                          );
                        })}
                      </ul>

                      <div className="mt-4 flex flex-col gap-3 border-t border-hairline pt-4 sm:flex-row sm:items-center sm:justify-between">
                        <div className="text-xs text-ink-secondary">
                          {selectedMvpId ? (
                            <span>
                              Seçili MVP:{" "}
                              <strong className="font-semibold text-accent">
                                {memberNameMap.get(selectedMvpId) ?? "Oyuncu"}
                              </strong>
                            </span>
                          ) : (
                            <span className="text-waitlist">
                              Göndermek için 1 oyuncu için MVP yıldızını seç.
                            </span>
                          )}
                        </div>
                        <Button
                          variant="primary"
                          loading={submittingBallot}
                          loadingText="Kaydediliyor..."
                          disabled={!selectedMvpId}
                          onClick={handleSubmitBallot}
                        >
                          <Check className="h-4 w-4" aria-hidden="true" />
                          {votingSummary.has_caller_voted
                            ? "Oylarımı Güncelle"
                            : "Oylamayı Gönder"}
                        </Button>
                      </div>
                    </>
                  )}
                </div>
              ) : (
                <div className="border-t border-hairline pt-4 text-sm text-ink-secondary">
                  Yalnızca bu maçta asil kadroda oynayan kayıtlı oyuncular oy
                  kullanabilir. Oylama tamamlandığında sonuçlar ve MVP burada
                  açıklanacak.
                </div>
              )}
            </div>
          ) : votingSummary && votingSummary.is_revealed ? (
            /* ---- VOTING REVEALED (MVP SPOTLIGHT + FORMULA BREAKDOWN) ---- */
            <div className="mt-4 space-y-5">
              {/* MVP Spotlight */}
              {mvpPlayer && (
                <div className="rounded-control bg-accent-subtle p-4">
                  <div className="flex flex-wrap items-center justify-between gap-4">
                    <div className="flex min-w-0 items-center gap-3">
                      <div className="flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-surface text-accent">
                        <Trophy className="h-5 w-5" aria-hidden="true" />
                      </div>
                      <div className="min-w-0">
                        <div className="flex flex-wrap items-center gap-2">
                          <Link
                            href={`/oyuncu/${mvpPlayer.member_id}`}
                            className="truncate text-lg font-bold text-ink hover:text-accent"
                          >
                            {mvpPlayer.display_name}
                          </Link>
                          <Badge variant="accent" size="sm">
                            Maçın Oyuncusu
                          </Badge>
                          <PositionBadge
                            position={mvpPlayer.position}
                            size="sm"
                          />
                        </div>
                        <p className="mt-0.5 text-xs text-ink-secondary tabular-nums">
                          Ort. {mvpPlayer.avg_rating.toFixed(2)} (
                          {mvpPlayer.rating_count} oy)
                          {mvpPlayer.goals > 0
                            ? ` · ${mvpPlayer.goals} Gol`
                            : ""}
                          {mvpPlayer.assists > 0
                            ? ` · ${mvpPlayer.assists} Asist`
                            : ""}
                          {mvpPlayer.mvp_votes > 0
                            ? ` · ${mvpPlayer.mvp_votes} MVP Oyu`
                            : ""}
                        </p>
                      </div>
                    </div>

                    <div className="text-right">
                      <div className="font-scoreboard text-4xl font-extrabold leading-none text-accent">
                        {mvpPlayer.total_points.toFixed(2)}
                      </div>
                      <p className="mt-1 text-[11px] font-medium text-ink-secondary">
                        Toplam Maç Puanı
                      </p>
                    </div>
                  </div>

                  {/* Transparent Formula Breakdown for MVP */}
                  <div className="mt-3.5 grid grid-cols-2 gap-2 border-t border-accent-border/60 pt-3 text-xs tabular-nums sm:grid-cols-5">
                    <div>
                      <span className="block text-ink-secondary">
                        Puan (×{weights.rating})
                      </span>
                      <span className="font-semibold text-ink">
                        +{(mvpPlayer.avg_rating * weights.rating).toFixed(2)}
                      </span>
                    </div>
                    <div>
                      <span className="block text-ink-secondary">
                        Gol (×{weights.goal})
                      </span>
                      <span className="font-semibold text-ink">
                        +{(mvpPlayer.goals * weights.goal).toFixed(2)}
                      </span>
                    </div>
                    <div>
                      <span className="block text-ink-secondary">
                        Asist (×{weights.assist})
                      </span>
                      <span className="font-semibold text-ink">
                        +{(mvpPlayer.assists * weights.assist).toFixed(2)}
                      </span>
                    </div>
                    <div>
                      <span className="block text-ink-secondary">
                        Galibiyet (×{weights.win})
                      </span>
                      <span className="font-semibold text-ink">
                        +{(mvpPlayer.won ? weights.win : 0).toFixed(2)}
                      </span>
                    </div>
                    <div>
                      <span className="block text-ink-secondary">
                        MVP Payı (×{weights.mvp_vote_share})
                      </span>
                      <span className="font-semibold text-ink">
                        +
                        {(
                          mvpPlayer.mvp_vote_share * weights.mvp_vote_share
                        ).toFixed(2)}
                      </span>
                    </div>
                  </div>
                </div>
              )}

              {/* Ranked Match Ratings Table */}
              <div>
                <div className="flex items-center justify-between border-b border-hairline pb-2 text-xs font-medium text-ink-muted">
                  <span>Maç Sıralaması (detay için satıra dokun)</span>
                  <div className="flex items-center gap-4 tabular-nums">
                    <span className="w-12 text-right">Ort.</span>
                    <span className="w-14 text-right">Puan</span>
                  </div>
                </div>

                <ul className="divide-y divide-hairline">
                  {votingSummary.players.map((p, index) => {
                    const expanded = expandedBreakdownId === p.member_id;
                    const teamColor =
                      p.team === "A"
                        ? match.team_a_color
                        : p.team === "B"
                          ? match.team_b_color
                          : null;

                    return (
                      <li key={p.member_id}>
                        <button
                          type="button"
                          onClick={() =>
                            setExpandedBreakdownId(expanded ? null : p.member_id)
                          }
                          aria-expanded={expanded}
                          className="pressable flex w-full items-center justify-between gap-3 py-3 text-left hover:bg-surface-2/60"
                        >
                          <div className="flex min-w-0 items-center gap-2.5">
                            <span
                              className={cn(
                                "w-5 shrink-0 text-center text-xs font-bold tabular-nums",
                                p.is_mvp ? "text-accent" : "text-ink-muted"
                              )}
                            >
                              {index + 1}
                            </span>
                            <div className="min-w-0">
                              <div className="flex items-center gap-1.5">
                                {teamColor && (
                                  <span
                                    className="h-2 w-2 shrink-0 rounded-full border border-strong"
                                    style={{ backgroundColor: teamColor }}
                                    aria-hidden="true"
                                  />
                                )}
                                <span className="truncate text-sm font-medium text-ink">
                                  {p.display_name}
                                </span>
                                {p.is_mvp && (
                                  <Badge variant="accent" size="sm">
                                    MVP
                                  </Badge>
                                )}
                              </div>
                              <p className="mt-0.5 text-xs text-ink-secondary tabular-nums">
                                {p.position}
                                {p.goals > 0 ? ` · ${p.goals}G` : ""}
                                {p.assists > 0 ? ` · ${p.assists}A` : ""}
                                {p.mvp_votes > 0
                                  ? ` · ${p.mvp_votes} MVP oyu`
                                  : ""}
                              </p>
                            </div>
                          </div>

                          <div className="flex items-center gap-4 shrink-0 tabular-nums">
                            <span className="w-12 text-right text-sm font-medium text-ink-secondary">
                              {p.rating_count > 0
                                ? p.avg_rating.toFixed(1)
                                : "—"}
                            </span>
                            <span
                              className={cn(
                                "font-scoreboard w-14 text-right text-xl font-bold",
                                p.is_mvp ? "text-accent" : "text-ink"
                              )}
                            >
                              {p.total_points.toFixed(2)}
                            </span>
                          </div>
                        </button>

                        {expanded && (
                          <div className="mb-2 rounded-control bg-surface-2 px-3 py-2.5 text-xs text-ink-secondary tabular-nums">
                            <div className="flex flex-wrap items-center justify-between gap-2">
                              <div className="flex flex-wrap gap-x-3 gap-y-1">
                                <span>
                                  Puan:{" "}
                                  <strong className="text-ink">
                                    {(p.avg_rating * weights.rating).toFixed(2)}
                                  </strong>
                                </span>
                                <span>
                                  Gol:{" "}
                                  <strong className="text-ink">
                                    +{(p.goals * weights.goal).toFixed(2)}
                                  </strong>
                                </span>
                                <span>
                                  Asist:{" "}
                                  <strong className="text-ink">
                                    +{(p.assists * weights.assist).toFixed(2)}
                                  </strong>
                                </span>
                                <span>
                                  Galibiyet:{" "}
                                  <strong className="text-ink">
                                    +{(p.won ? weights.win : 0).toFixed(2)}
                                  </strong>
                                </span>
                                <span>
                                  MVP Payı (%
                                  {Math.round(p.mvp_vote_share * 100)}):{" "}
                                  <strong className="text-ink">
                                    +
                                    {(
                                      p.mvp_vote_share * weights.mvp_vote_share
                                    ).toFixed(2)}
                                  </strong>
                                </span>
                              </div>
                              <Link
                                href={`/oyuncu/${p.member_id}`}
                                className="font-medium text-accent underline underline-offset-4"
                              >
                                Oyuncu Kartı
                              </Link>
                            </div>
                          </div>
                        )}
                      </li>
                    );
                  })}
                </ul>
              </div>
            </div>
          ) : null}
        </section>
      )}

      {/* SECTION 4: Admin No-Show (Gelmedi) Management */}
      {isAdmin && reliabilityEnabled && attendanceCandidates.length > 0 && (
        <section className="rounded-card border border-hairline bg-surface p-5">
          <button
            type="button"
            onClick={() => setNoShowOpen((prev) => !prev)}
            aria-expanded={noShowOpen}
            className="pressable flex w-full items-center justify-between gap-3 text-left"
          >
            <div>
              <h2 className="text-base font-semibold text-ink">
                Katılım ve Gelmedi (No-Show) Kontrolü
              </h2>
              <p className="mt-0.5 text-xs text-ink-secondary">
                Maça gelmeyen asil oyuncuları işaretle — güvenilirlik tablosuna
                otomatik yansır.
              </p>
            </div>
            <div className="flex items-center gap-2 shrink-0">
              {attendanceCandidates.some((r) => r.status === "no_show") && (
                <Badge variant="danger" size="sm">
                  {
                    attendanceCandidates.filter((r) => r.status === "no_show")
                      .length
                  }{" "}
                  Gelmedi
                </Badge>
              )}
              {noShowOpen ? (
                <ChevronUp className="h-4.5 w-4.5 text-ink-secondary" aria-hidden="true" />
              ) : (
                <ChevronDown className="h-4.5 w-4.5 text-ink-secondary" aria-hidden="true" />
              )}
            </div>
          </button>

          {noShowOpen && (
            <ul className="mt-4 divide-y divide-hairline border-t border-hairline">
              {attendanceCandidates.map((reg) => {
                const isNoShow = reg.status === "no_show";
                return (
                  <li
                    key={reg.id}
                    className="flex items-center justify-between gap-3 py-2.5"
                  >
                    <div className="flex min-w-0 items-center gap-2.5">
                      <span className="truncate text-sm font-medium text-ink">
                        {reg.display_name}
                      </span>
                      <PositionBadge position={reg.primary_position} size="sm" />
                      {isNoShow && (
                        <Badge variant="danger" size="sm">
                          Gelmedi
                        </Badge>
                      )}
                    </div>
                    <Button
                      size="sm"
                      variant={isNoShow ? "secondary" : "danger"}
                      loading={togglingNoShowId === reg.id}
                      onClick={() => void handleToggleNoShow(reg)}
                    >
                      {isNoShow ? (
                        <>
                          <UserCheck className="h-3.5 w-3.5" aria-hidden="true" />
                          Oynadı Yap
                        </>
                      ) : (
                        <>
                          <UserX className="h-3.5 w-3.5" aria-hidden="true" />
                          Gelmedi
                        </>
                      )}
                    </Button>
                  </li>
                );
              })}
            </ul>
          )}
        </section>
      )}

      {/* Early Finalize Voting Confirmation Dialog */}
      <Dialog
        open={finalizeConfirmOpen}
        onOpenChange={setFinalizeConfirmOpen}
        title="Oylamayı Şimdi Açıkla?"
        description="Oylama erken kapatılacak, Maçın Oyuncusu (MVP) hesaplanıp herkese açıklanacak ve yeni oy girişi kapanacak."
        footer={
          <>
            <Button
              variant="secondary"
              onClick={() => setFinalizeConfirmOpen(false)}
              disabled={finalizingVoting}
            >
              Vazgeç
            </Button>
            <Button
              variant="primary"
              loading={finalizingVoting}
              loadingText="Açıklanıyor..."
              onClick={handleFinalizeVoting}
            >
              <Trophy className="h-4 w-4" aria-hidden="true" />
              Oylamayı Açıkla
            </Button>
          </>
        }
      >
        <p className="text-sm leading-relaxed text-ink-secondary">
          Şu ana kadar{" "}
          <strong className="font-semibold text-ink tabular-nums">
            {votingSummary?.voters_count ?? 0} /{" "}
            {votingSummary?.eligible_voters_count ?? 0}
          </strong>{" "}
          oyuncu oy kullandı. Emin misin?
        </p>
      </Dialog>
    </div>
  );
}
