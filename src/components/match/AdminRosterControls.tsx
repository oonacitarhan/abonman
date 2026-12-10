"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import {
  Lock,
  LockOpen,
  Pencil,
  Search,
  Settings2,
  Shield,
  Trash2,
  UserPlus,
  XCircle,
} from "lucide-react";
import { toast } from "sonner";
import {
  Badge,
  Button,
  Dialog,
  Input,
  PositionBadge,
  Select,
  Sheet,
} from "@/components/ui";
import {
  POSITION_LABELS,
  POSITION_LIST,
  cn,
  getInitials,
  type PlayerPosition,
} from "@/lib/utils";
import {
  addGuestAndJoinMatchAction,
  deleteMatchAction,
  joinMatchAction,
  updateMatchStatusAction,
} from "@/lib/actions/matches";
import { CreateMatchSheet } from "@/components/match/CreateMatchSheet";
import type {
  GroupMemberOption,
  MatchRow,
  SeasonRow,
  VenueRow,
} from "@/components/match/match-helpers";
import type {
  GroupSettings,
  MatchRegistrationWithProfile,
  SlotType,
} from "@/lib/supabase/database.types";

export interface AdminRosterControlsProps {
  match: MatchRow;
  registrations: MatchRegistrationWithProfile[];
  groupMembers: GroupMemberOption[];
  groupSettings: GroupSettings;
  venues: VenueRow[];
  seasons: SeasonRow[];
}

export function AdminRosterControls({
  match,
  registrations,
  groupMembers,
  groupSettings,
  venues,
  seasons,
}: AdminRosterControlsProps) {
  const router = useRouter();

  const [addSheetOpen, setAddSheetOpen] = React.useState(false);
  const [manageSheetOpen, setManageSheetOpen] = React.useState(false);
  const [editSheetOpen, setEditSheetOpen] = React.useState(false);
  const [deleteDialogOpen, setDeleteDialogOpen] = React.useState(false);
  const [cancelMatchDialogOpen, setCancelMatchDialogOpen] = React.useState(false);

  const [addMode, setAddMode] = React.useState<"member" | "guest">("member");
  const [searchQuery, setSearchQuery] = React.useState("");
  const [slotType, setSlotType] = React.useState<SlotType>("outfield");
  const [guestName, setGuestName] = React.useState("");
  const [guestPosition, setGuestPosition] =
    React.useState<PlayerPosition>("ORT");

  const [addingMemberId, setAddingMemberId] = React.useState<string | null>(
    null
  );
  const [creatingGuest, setCreatingGuest] = React.useState(false);
  const [statusLoading, setStatusLoading] = React.useState<string | null>(null);
  const [deleting, setDeleting] = React.useState(false);

  const activeRegisteredIds = React.useMemo(() => {
    return new Set(
      registrations
        .filter((r) => r.status === "main" || r.status === "waitlist")
        .map((r) => r.member_id)
    );
  }, [registrations]);

  const availableMembers = React.useMemo(() => {
    const q = searchQuery.trim().toLocaleLowerCase("tr-TR");
    return groupMembers
      .filter((m) => !activeRegisteredIds.has(m.memberId))
      .filter((m) => {
        if (!q) return true;
        return (
          m.displayName.toLocaleLowerCase("tr-TR").includes(q) ||
          (m.username ?? "").toLocaleLowerCase("tr-TR").includes(q)
        );
      })
      .sort((a, b) => {
        if (a.isGuest !== b.isGuest) return a.isGuest ? 1 : -1;
        return a.displayName.localeCompare(b.displayName, "tr-TR");
      });
  }, [groupMembers, activeRegisteredIds, searchQuery]);

  const isTerminal =
    match.status === "completed" || match.status === "cancelled";

  const handleAddMember = async (member: GroupMemberOption) => {
    setAddingMemberId(member.memberId);
    try {
      const res = await joinMatchAction({
        matchId: match.id,
        slotType: match.gk_quota_enabled ? slotType : "outfield",
        targetMemberId: member.memberId,
      });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      toast.success(`${member.displayName}: ${res.message}`);
      router.refresh();
    } finally {
      setAddingMemberId(null);
    }
  };

  const handleCreateGuest = async (event: React.FormEvent) => {
    event.preventDefault();
    if (!guestName.trim()) {
      toast.error("Misafir oyuncu adını yazın.");
      return;
    }

    setCreatingGuest(true);
    try {
      const res = await addGuestAndJoinMatchAction({
        matchId: match.id,
        groupId: match.group_id,
        guestName: guestName.trim(),
        guestPosition,
        slotType: match.gk_quota_enabled ? slotType : "outfield",
      });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      toast.success(res.message);
      setGuestName("");
      setAddSheetOpen(false);
      router.refresh();
    } finally {
      setCreatingGuest(false);
    }
  };

  const handleStatusChange = async (
    nextStatus: "open" | "locked" | "cancelled"
  ) => {
    setStatusLoading(nextStatus);
    try {
      const res = await updateMatchStatusAction({
        matchId: match.id,
        status: nextStatus,
      });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      toast.success(res.message);
      setCancelMatchDialogOpen(false);
      setManageSheetOpen(false);
      router.refresh();
    } finally {
      setStatusLoading(null);
    }
  };

  const handleDeleteMatch = async () => {
    setDeleting(true);
    try {
      const res = await deleteMatchAction({ matchId: match.id });
      if (!res.ok) {
        toast.error(res.error);
        return;
      }
      toast.success(res.message);
      setDeleteDialogOpen(false);
      setManageSheetOpen(false);
      router.push("/");
      router.refresh();
    } finally {
      setDeleting(false);
    }
  };

  return (
    <>
      <div className="flex flex-wrap items-center gap-2">
        {!isTerminal && (
          <Button
            variant="secondary"
            size="sm"
            onClick={() => setAddSheetOpen(true)}
          >
            <UserPlus className="h-3.5 w-3.5" aria-hidden="true" />
            <span>Oyuncu Ekle</span>
          </Button>
        )}
        <Button
          variant="ghost"
          size="sm"
          onClick={() => setManageSheetOpen(true)}
        >
          <Settings2 className="h-3.5 w-3.5" aria-hidden="true" />
          <span>Yönet</span>
        </Button>
      </div>

      {/* Add Member or New Guest Sheet */}
      <Sheet
        open={addSheetOpen}
        onOpenChange={setAddSheetOpen}
        title="Maça Oyuncu veya Misafir Ekle"
        description="Gruptaki bir oyuncuyu veya tek seferlik misafir oyuncuyu anında kadroya ya da yedek sırasına ekle."
      >
        <div className="space-y-4 pb-2">
          {/* Mode Toggle */}
          <div className="grid grid-cols-2 gap-1.5 rounded-[11px] border border-hairline bg-surface-2 p-1">
            <button
              type="button"
              onClick={() => setAddMode("member")}
              className={cn(
                "pressable h-9 rounded-[8px] text-sm font-medium",
                addMode === "member"
                  ? "border border-hairline bg-surface text-ink"
                  : "border border-transparent text-ink-secondary hover:text-ink"
              )}
            >
              Grup Üyeleri ({availableMembers.length})
            </button>
            <button
              type="button"
              onClick={() => setAddMode("guest")}
              className={cn(
                "pressable h-9 rounded-[8px] text-sm font-medium",
                addMode === "guest"
                  ? "border border-hairline bg-surface text-ink"
                  : "border border-transparent text-ink-secondary hover:text-ink"
              )}
            >
              Yeni Misafir
            </button>
          </div>

          {/* Slot selector when GK quota enabled */}
          {match.gk_quota_enabled && (
            <div className="grid grid-cols-2 gap-1.5 rounded-[11px] border border-hairline bg-surface-2 p-1">
              <button
                type="button"
                onClick={() => setSlotType("outfield")}
                className={cn(
                  "pressable h-8 rounded-[8px] text-xs font-medium",
                  slotType === "outfield"
                    ? "border border-hairline bg-surface text-ink"
                    : "text-ink-secondary"
                )}
              >
                Saha Oyuncusu Slotu
              </button>
              <button
                type="button"
                onClick={() => setSlotType("gk")}
                className={cn(
                  "pressable inline-flex h-8 items-center justify-center gap-1 rounded-[8px] text-xs font-medium",
                  slotType === "gk"
                    ? "border border-info-border bg-info-subtle text-info"
                    : "text-ink-secondary"
                )}
              >
                <Shield className="h-3.5 w-3.5" aria-hidden="true" />
                <span>Kaleci Slotu</span>
              </button>
            </div>
          )}

          {addMode === "member" ? (
            <div className="space-y-3">
              <Input
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Oyuncu veya misafir ara..."
                leadingIcon={<Search className="h-4 w-4" />}
              />

              {availableMembers.length === 0 ? (
                <p className="py-6 text-center text-sm text-ink-muted">
                  {searchQuery.trim()
                    ? "Aramanla eşleşen eklenebilir oyuncu bulunamadı."
                    : "Tüm grup üyeleri bu maçta zaten aktif kadro veya yedek listesinde."}
                </p>
              ) : (
                <ul className="divide-y divide-hairline rounded-card border border-hairline">
                  {availableMembers.map((member) => (
                    <li
                      key={member.memberId}
                      className="flex items-center justify-between gap-3 px-3.5 py-2.5"
                    >
                      <div className="flex min-w-0 items-center gap-2.5">
                        <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-surface-2 text-xs font-semibold text-ink">
                          {getInitials(member.displayName)}
                        </span>
                        <div className="min-w-0">
                          <div className="flex items-center gap-1.5">
                            <span className="truncate text-sm font-medium text-ink">
                              {member.displayName}
                            </span>
                            {member.isGuest && (
                              <Badge variant="neutral" size="sm">
                                Misafir
                              </Badge>
                            )}
                          </div>
                          <div className="mt-0.5 flex items-center gap-1.5">
                            <PositionBadge position={member.primaryPosition} />
                            {member.shirtNumber !== null && (
                              <span className="text-[11px] tabular-nums text-ink-muted">
                                #{member.shirtNumber}
                              </span>
                            )}
                          </div>
                        </div>
                      </div>

                      <Button
                        variant="secondary"
                        size="sm"
                        loading={addingMemberId === member.memberId}
                        disabled={addingMemberId !== null}
                        onClick={() => void handleAddMember(member)}
                      >
                        Ekle
                      </Button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          ) : (
            <form onSubmit={handleCreateGuest} className="space-y-4">
              <Input
                label="Misafir Oyuncu Adı"
                value={guestName}
                onChange={(e) => setGuestName(e.target.value)}
                placeholder="Örn. Emre (Burak'ın arkadaşı)"
                maxLength={50}
                required
              />

              <Select
                label="Mevki"
                value={guestPosition}
                onChange={(e) =>
                  setGuestPosition(e.target.value as PlayerPosition)
                }
                options={POSITION_LIST.map((pos) => ({
                  value: pos,
                  label: `${pos} — ${POSITION_LABELS[pos]}`,
                }))}
              />

              <p className="text-xs leading-relaxed text-ink-muted">
                Misafir oyuncu daha sonra gruba üye olursa Yönetim
                Paneli&apos;nden tüm maç ve gol geçmişiyle hesabına
                birleştirilebilir.
              </p>

              <Button
                type="submit"
                variant="primary"
                fullWidth
                loading={creatingGuest}
                loadingText="Ekleniyor..."
              >
                Misafiri Oluştur ve Maça Ekle
              </Button>
            </form>
          )}
        </div>
      </Sheet>

      {/* Manage Match Sheet */}
      <Sheet
        open={manageSheetOpen}
        onOpenChange={setManageSheetOpen}
        title="Maç Yönetimi"
        description="Kadro kilidi, kayıt durumu ve maç bilgilerini yönet."
      >
        <div className="space-y-4 pb-2">
          {/* Status controls */}
          <div className="space-y-2">
            <span className="text-xs font-semibold uppercase tracking-wide text-ink-muted">
              Kayıt Durumu
            </span>
            <div className="grid grid-cols-1 gap-2">
              {match.status !== "open" && match.status !== "completed" && (
                <Button
                  variant="secondary"
                  fullWidth
                  className="justify-start"
                  loading={statusLoading === "open"}
                  disabled={statusLoading !== null}
                  onClick={() => void handleStatusChange("open")}
                >
                  <LockOpen
                    className="h-4 w-4 text-accent"
                    aria-hidden="true"
                  />
                  <span>
                    {match.status === "scheduled"
                      ? "Kayıtları Şimdi Aç"
                      : "Kadroyu Aç (Kayıtlar Açık)"}
                  </span>
                </Button>
              )}

              {match.status !== "locked" &&
                match.status !== "completed" &&
                match.status !== "cancelled" && (
                  <Button
                    variant="secondary"
                    fullWidth
                    className="justify-start"
                    loading={statusLoading === "locked"}
                    disabled={statusLoading !== null}
                    onClick={() => void handleStatusChange("locked")}
                  >
                    <Lock
                      className="h-4 w-4 text-waitlist"
                      aria-hidden="true"
                    />
                    <span>Kadroyu Kilitle (Yeni Giriş/Çıkış Kapalı)</span>
                  </Button>
                )}

              {match.status !== "cancelled" && match.status !== "completed" && (
                <Button
                  variant="danger"
                  fullWidth
                  className="justify-start"
                  disabled={statusLoading !== null}
                  onClick={() => setCancelMatchDialogOpen(true)}
                >
                  <XCircle className="h-4 w-4" aria-hidden="true" />
                  <span>Maçı İptal Et</span>
                </Button>
              )}
            </div>
          </div>

          {/* Edit & Delete */}
          <div className="space-y-2 border-t border-hairline pt-4">
            <span className="text-xs font-semibold uppercase tracking-wide text-ink-muted">
              Maç Bilgileri
            </span>
            <div className="grid grid-cols-1 gap-2">
              <Button
                variant="secondary"
                fullWidth
                className="justify-start"
                onClick={() => {
                  setManageSheetOpen(false);
                  setEditSheetOpen(true);
                }}
              >
                <Pencil className="h-4 w-4" aria-hidden="true" />
                <span>Tarih, Saha ve Formatı Düzenle</span>
              </Button>
              <Button
                variant="danger"
                fullWidth
                className="justify-start"
                onClick={() => setDeleteDialogOpen(true)}
              >
                <Trash2 className="h-4 w-4" aria-hidden="true" />
                <span>Maçı Kalıcı Olarak Sil</span>
              </Button>
            </div>
          </div>
        </div>
      </Sheet>

      {/* Edit Match Sheet */}
      <CreateMatchSheet
        open={editSheetOpen}
        onOpenChange={setEditSheetOpen}
        mode="edit"
        groupId={match.group_id}
        groupSettings={groupSettings}
        venues={venues}
        seasons={seasons}
        sourceMatch={match}
      />

      {/* Cancel Match Confirmation Dialog */}
      <Dialog
        open={cancelMatchDialogOpen}
        onOpenChange={setCancelMatchDialogOpen}
        variant="dialog"
        title="Maçı İptal Et"
        description="Maç iptal edildi olarak işaretlenecek ve yeni katılım kapanacak. İstediğinde tekrar açabilirsin."
        footer={
          <>
            <Button
              variant="secondary"
              onClick={() => setCancelMatchDialogOpen(false)}
              disabled={statusLoading !== null}
            >
              Vazgeç
            </Button>
            <Button
              variant="danger-solid"
              loading={statusLoading === "cancelled"}
              onClick={() => void handleStatusChange("cancelled")}
            >
              Maçı İptal Et
            </Button>
          </>
        }
      >
        <p className="text-sm text-ink-secondary">
          <strong className="font-semibold text-ink">{match.title}</strong> maçı
          iptal durumuna alınacak.
        </p>
      </Dialog>

      {/* Delete Match Confirmation Dialog */}
      <Dialog
        open={deleteDialogOpen}
        onOpenChange={setDeleteDialogOpen}
        variant="dialog"
        title="Maçı Kalıcı Olarak Sil"
        description="Bu işlem geri alınamaz. Maça ait kadro kayıtları, goller, oylamalar ve değişiklik geçmişi tamamen silinir."
        footer={
          <>
            <Button
              variant="secondary"
              onClick={() => setDeleteDialogOpen(false)}
              disabled={deleting}
            >
              Vazgeç
            </Button>
            <Button
              variant="danger-solid"
              loading={deleting}
              loadingText="Siliniyor..."
              onClick={() => void handleDeleteMatch()}
            >
              Kalıcı Olarak Sil
            </Button>
          </>
        }
      >
        <p className="text-sm text-ink-secondary">
          <strong className="font-semibold text-ink">{match.title}</strong>{" "}
          kaydını tamamen silmek istediğinden emin misin?
        </p>
      </Dialog>
    </>
  );
}
