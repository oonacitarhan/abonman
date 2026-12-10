"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import {
  AlertTriangle,
  Check,
  Clock,
  Lock,
  Shield,
  UserMinus,
  UserPlus,
  X,
} from "lucide-react";
import { toast } from "sonner";
import { Button, Dialog } from "@/components/ui";
import { cn, formatCountdown } from "@/lib/utils";
import {
  cancelRegistrationAction,
  declineMatchAction,
  joinMatchAction,
} from "@/lib/actions/matches";
import {
  isInsideLateCancelWindow,
  type MatchRow,
} from "@/components/match/match-helpers";
import type { GroupSettings, SlotType } from "@/lib/supabase/database.types";

export interface MatchActionBarProps {
  match: MatchRow;
  groupSettings: GroupSettings;
  mainCount: number;
  gkMainCount: number;
  outfieldMainCount: number;
  waitlistCount: number;
  myRegistration: {
    status: string;
    slotType: SlotType;
    waitlistPosition: number | null;
  } | null;
  isAdmin: boolean;
  isSignupOpen: boolean;
  compact?: boolean;
  onActionSuccess?: () => void;
}

export function MatchActionBar({
  match,
  groupSettings,
  mainCount,
  gkMainCount,
  outfieldMainCount,
  waitlistCount,
  myRegistration,
  isAdmin,
  isSignupOpen,
  compact = false,
  onActionSuccess,
}: MatchActionBarProps) {
  const router = useRouter();
  const [selectedSlot, setSelectedSlot] = React.useState<SlotType>(
    myRegistration?.slotType ?? "outfield"
  );
  const [pendingAction, setPendingAction] = React.useState<
    "join" | "cancel" | "decline" | null
  >(null);
  const [confirmLateOpen, setConfirmLateOpen] = React.useState(false);
  const [confirmMode, setConfirmMode] = React.useState<"cancel" | "decline">(
    "cancel"
  );
  const [liveCountdown, setLiveCountdown] = React.useState<string>(() =>
    formatCountdown(match.signup_opens_at).formatted
  );

  // Keep button countdown in sync while locked behind future signup_opens_at
  React.useEffect(() => {
    if (isSignupOpen) return;
    const update = () => {
      setLiveCountdown(formatCountdown(match.signup_opens_at).formatted);
    };
    update();
    const id = setInterval(update, 1000);
    return () => clearInterval(id);
  }, [isSignupOpen, match.signup_opens_at]);

  const capacity = match.players_per_side * 2;
  const gkCap = match.gk_quota_enabled
    ? Math.min(match.gk_quota_count, capacity)
    : 0;
  const outfieldCap = capacity - gkCap;

  const myStatus = myRegistration?.status ?? null;
  const isMain = myStatus === "main";
  const isWaitlist = myStatus === "waitlist";
  const isDeclined = myStatus === "declined";
  const isActiveParticipant = isMain || isWaitlist;

  const isTargetSlotFull = match.gk_quota_enabled
    ? selectedSlot === "gk"
      ? gkMainCount >= gkCap || mainCount >= capacity
      : outfieldMainCount >= outfieldCap || mainCount >= capacity
    : mainCount >= capacity;

  const isLateWindow =
    isMain &&
    isInsideLateCancelWindow(match.kickoff_at, groupSettings.late_cancel_hours);
  const isCancelLocked =
    isLateWindow && groupSettings.lock_cancel_inside_threshold && !isAdmin;

  const finishAction = () => {
    onActionSuccess?.();
    router.refresh();
  };

  const handleJoin = async (slotOverride?: SlotType) => {
    const slotToUse = slotOverride ?? (match.gk_quota_enabled ? selectedSlot : "outfield");
    setPendingAction("join");
    try {
      const res = await joinMatchAction({
        matchId: match.id,
        slotType: slotToUse,
      });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      if (res.data.status === "waitlist") {
        toast.info(res.message);
      } else {
        toast.success(res.message);
      }
      finishAction();
    } finally {
      setPendingAction(null);
    }
  };

  const executeCancel = async () => {
    setPendingAction("cancel");
    try {
      const res = await cancelRegistrationAction({ matchId: match.id });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      if (res.data.is_late_cancel) {
        toast.warning(res.message);
      } else {
        toast.success(res.message);
      }
      setConfirmLateOpen(false);
      finishAction();
    } finally {
      setPendingAction(null);
    }
  };

  const executeDecline = async () => {
    setPendingAction("decline");
    try {
      const res = await declineMatchAction({ matchId: match.id });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      if (res.data.is_late_cancel) {
        toast.warning(res.message);
      } else {
        toast.info(res.message);
      }
      setConfirmLateOpen(false);
      finishAction();
    } finally {
      setPendingAction(null);
    }
  };

  const onRequestCancel = () => {
    if (isCancelLocked) {
      toast.error(
        `Maça ${groupSettings.late_cancel_hours} saatten az kaldığı için iptal kilitli. Yöneticiyle iletişime geç.`
      );
      return;
    }
    if (isLateWindow) {
      setConfirmMode("cancel");
      setConfirmLateOpen(true);
      return;
    }
    void executeCancel();
  };

  const onRequestDecline = () => {
    if (isMain && isCancelLocked) {
      toast.error(
        `Maça ${groupSettings.late_cancel_hours} saatten az kaldığı için iptal kilitli. Yöneticiyle iletişime geç.`
      );
      return;
    }
    if (isLateWindow) {
      setConfirmMode("decline");
      setConfirmLateOpen(true);
      return;
    }
    void executeDecline();
  };

  // Terminal states
  if (match.status === "completed") {
    return (
      <div className="flex items-center justify-between gap-3 rounded-control bg-surface-2 px-3.5 py-2.5 text-sm text-ink-secondary">
        <span>Maç tamamlandı. Skor ve oylama sekmesinden detayları görebilirsin.</span>
      </div>
    );
  }

  if (match.status === "cancelled") {
    return (
      <div className="flex items-center gap-2.5 rounded-control border border-danger-border bg-danger-subtle px-3.5 py-2.5 text-sm font-medium text-danger">
        <X className="h-4 w-4 shrink-0" aria-hidden="true" />
        <span>Bu maç iptal edildi.</span>
      </div>
    );
  }

  // Locked match (non-admins cannot join/cancel; admins still manage via AdminRosterControls)
  if (match.status === "locked" && !isAdmin) {
    return (
      <div className="flex flex-wrap items-center justify-between gap-2.5 rounded-control border border-waitlist-border bg-waitlist-subtle px-3.5 py-2.5 text-sm text-waitlist">
        <span className="inline-flex items-center gap-2 font-medium">
          <Lock className="h-4 w-4 shrink-0" aria-hidden="true" />
          Kadro yönetici tarafından kilitlendi
        </span>
        {isMain && (
          <span className="text-xs font-semibold text-ink">Asil Kadrodasın</span>
        )}
        {isWaitlist && (
          <span className="text-xs font-semibold tabular-nums text-ink">
            Yedek #{myRegistration?.waitlistPosition ?? "?"}
          </span>
        )}
      </div>
    );
  }

  // Scheduled and not yet open for regular players
  if (!isSignupOpen && !isAdmin) {
    return (
      <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
        <Button
          variant="secondary"
          size={compact ? "md" : "lg"}
          disabled
          fullWidth
          className="sm:flex-1"
        >
          <Clock className="h-4 w-4 shrink-0" aria-hidden="true" />
          <span className="tabular-nums">
            Kayıtlar Açılıyor · {liveCountdown}
          </span>
        </Button>
        {!isDeclined && (
          <Button
            variant="ghost"
            size={compact ? "md" : "lg"}
            loading={pendingAction === "decline"}
            disabled={pendingAction !== null}
            onClick={onRequestDecline}
            className="sm:w-auto"
          >
            Gelemiyorum
          </Button>
        )}
      </div>
    );
  }

  // Teams ready — non-admins cannot join new spots, only cancel if allowed
  const canJoinNewSpot =
    isAdmin || (match.status !== "teams_ready" && match.status !== "locked");

  return (
    <>
      <div className="space-y-2.5">
        {/* Inline GK vs Outfield slot selector when GK quota is enabled and user isn't active */}
        {match.gk_quota_enabled && !isActiveParticipant && canJoinNewSpot && (
          <div
            role="radiogroup"
            aria-label="Mevki kontenjanı seçimi"
            className="grid grid-cols-2 gap-1.5 rounded-[11px] border border-hairline bg-surface-2 p-1"
          >
            <button
              type="button"
              role="radio"
              aria-checked={selectedSlot === "outfield"}
              onClick={() => setSelectedSlot("outfield")}
              className={cn(
                "pressable flex h-9 items-center justify-between gap-2 rounded-[8px] px-3 text-xs font-medium",
                selectedSlot === "outfield"
                  ? "border border-hairline bg-surface text-ink"
                  : "border border-transparent text-ink-secondary hover:text-ink"
              )}
            >
              <span>Saha Oyuncusu</span>
              <span className="tabular-nums text-[11px] text-ink-muted">
                {outfieldMainCount}/{outfieldCap}
              </span>
            </button>
            <button
              type="button"
              role="radio"
              aria-checked={selectedSlot === "gk"}
              onClick={() => setSelectedSlot("gk")}
              className={cn(
                "pressable flex h-9 items-center justify-between gap-2 rounded-[8px] px-3 text-xs font-medium",
                selectedSlot === "gk"
                  ? "border border-info-border bg-info-subtle text-info"
                  : "border border-transparent text-ink-secondary hover:text-ink"
              )}
            >
              <span className="inline-flex items-center gap-1">
                <Shield className="h-3.5 w-3.5" aria-hidden="true" />
                Kaleci
              </span>
              <span className="tabular-nums text-[11px]">
                {gkMainCount}/{gkCap}
              </span>
            </button>
          </div>
        )}

        {/* Primary + secondary action row */}
        <div className="flex flex-col gap-2 sm:flex-row sm:items-center">
          {isMain ? (
            <>
              <Button
                variant="secondary"
                size={compact ? "md" : "lg"}
                loading={pendingAction === "cancel"}
                loadingText="Ayrılınıyor..."
                disabled={pendingAction !== null}
                onClick={onRequestCancel}
                className={cn(
                  "flex-1 justify-between border-accent-border bg-accent-subtle text-ink hover:bg-surface-3",
                  isCancelLocked && "opacity-75"
                )}
              >
                <span className="inline-flex items-center gap-2 font-semibold text-accent">
                  <Check className="h-4 w-4 shrink-0" aria-hidden="true" />
                  <span>
                    {myRegistration?.slotType === "gk"
                      ? "Asil Kadrodasın (Kaleci)"
                      : "Asil Kadrodasın"}
                  </span>
                </span>
                <span className="inline-flex items-center gap-1 text-xs font-medium text-ink-secondary">
                  {isCancelLocked ? (
                    <>
                      <Lock className="h-3.5 w-3.5" aria-hidden="true" />
                      <span>Kilitli</span>
                    </>
                  ) : (
                    <>
                      <UserMinus className="h-3.5 w-3.5" aria-hidden="true" />
                      <span>Ayrıl</span>
                    </>
                  )}
                </span>
              </Button>
              <Button
                variant="ghost"
                size={compact ? "md" : "lg"}
                loading={pendingAction === "decline"}
                disabled={pendingAction !== null || isCancelLocked}
                onClick={onRequestDecline}
                className="sm:w-auto text-ink-secondary"
              >
                Gelemiyorum
              </Button>
            </>
          ) : isWaitlist ? (
            <>
              <Button
                variant="waitlist"
                size={compact ? "md" : "lg"}
                loading={pendingAction === "cancel"}
                loadingText="Çıkılıyor..."
                disabled={pendingAction !== null}
                onClick={onRequestCancel}
                className="flex-1 justify-between"
              >
                <span className="inline-flex items-center gap-2 font-semibold tabular-nums">
                  <Clock className="h-4 w-4 shrink-0" aria-hidden="true" />
                  <span>
                    Yedek #{myRegistration?.waitlistPosition ?? "?"}
                    {myRegistration?.slotType === "gk" ? " (Kaleci)" : ""}
                  </span>
                </span>
                <span className="text-xs font-medium opacity-85">Ayrıl</span>
              </Button>
              <Button
                variant="ghost"
                size={compact ? "md" : "lg"}
                loading={pendingAction === "decline"}
                disabled={pendingAction !== null}
                onClick={onRequestDecline}
                className="sm:w-auto text-ink-secondary"
              >
                Gelemiyorum
              </Button>
            </>
          ) : canJoinNewSpot ? (
            <>
              <Button
                variant={isTargetSlotFull ? "waitlist" : "primary"}
                size={compact ? "md" : "lg"}
                loading={pendingAction === "join"}
                loadingText="Kaydediliyor..."
                disabled={pendingAction !== null}
                onClick={() => handleJoin()}
                className="flex-1"
              >
                <UserPlus className="h-4 w-4 shrink-0" aria-hidden="true" />
                <span className="tabular-nums">
                  {isTargetSlotFull
                    ? `Yedeğe Yazıl (#${waitlistCount + 1})`
                    : match.gk_quota_enabled && selectedSlot === "gk"
                      ? "Kaleci Olarak Katıl"
                      : "Maça Katıl"}
                </span>
              </Button>
              {isDeclined ? (
                <span className="inline-flex h-11 items-center justify-center rounded-control border border-hairline bg-surface-2 px-3.5 text-xs font-medium text-ink-muted">
                  Gelemiyorum işaretli
                </span>
              ) : (
                <Button
                  variant="ghost"
                  size={compact ? "md" : "lg"}
                  loading={pendingAction === "decline"}
                  disabled={pendingAction !== null}
                  onClick={onRequestDecline}
                  className="sm:w-auto text-ink-secondary"
                >
                  Gelemiyorum
                </Button>
              )}
            </>
          ) : (
            <div className="flex w-full items-center justify-between gap-2 rounded-control bg-surface-2 px-3.5 py-2.5 text-sm text-ink-secondary">
              <span>Takımlar kurulduğu için yeni kayıt kapalı.</span>
              {!isDeclined && (
                <Button
                  variant="ghost"
                  size="sm"
                  loading={pendingAction === "decline"}
                  onClick={onRequestDecline}
                >
                  Gelemiyorum
                </Button>
              )}
            </div>
          )}
        </div>

        {/* Helpful admin note when viewing scheduled match early */}
        {!isSignupOpen && isAdmin && (
          <p className="text-xs text-ink-muted">
            Kayıt zamanı henüz gelmedi; yönetici olduğun için erken işlem yapabilirsin.
          </p>
        )}
      </div>

      {/* Late-Cancel Confirmation Dialog */}
      <Dialog
        open={confirmLateOpen}
        onOpenChange={setConfirmLateOpen}
        variant="dialog"
        title="Son Dakika İptali Uyarısı"
        description={`Maça ${groupSettings.late_cancel_hours} saatten az kaldı. Şimdi ayrılırsan kaydın 'Son Dakika İptal' olarak işlenecek ve yedek sırasındaki ilk oyuncu otomatik asil kadroya geçecek.`}
        footer={
          <>
            <Button
              variant="secondary"
              size="md"
              onClick={() => setConfirmLateOpen(false)}
              disabled={pendingAction !== null}
            >
              Vazgeç
            </Button>
            <Button
              variant="danger-solid"
              size="md"
              loading={pendingAction !== null}
              loadingText="İşleniyor..."
              onClick={() =>
                confirmMode === "decline"
                  ? void executeDecline()
                  : void executeCancel()
              }
            >
              {confirmMode === "decline"
                ? "Gelemiyorum İşaretle"
                : "Yine de Ayrıl"}
            </Button>
          </>
        }
      >
        <div className="flex items-start gap-3 rounded-control border border-waitlist-border bg-waitlist-subtle p-3.5 text-sm text-waitlist">
          <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
          <p className="leading-relaxed">
            Kadro dengesini korumak için son dakika iptalleri sezon katılım
            istatistiklerine yansır.
          </p>
        </div>
      </Dialog>
    </>
  );
}
