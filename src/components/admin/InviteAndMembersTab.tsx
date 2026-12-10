"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import {
  Check,
  Copy,
  GitMerge,
  MessageSquare,
  RefreshCw,
  Shield,
  ShieldOff,
  Trash2,
  UserPlus,
} from "lucide-react";
import { toast } from "sonner";
import type { PlayerPosition } from "@/lib/supabase/database.types";
import {
  createGuestAction,
  deleteGuestAction,
  mergeGuestAction,
  regenerateInviteCodeAction,
  setMemberRoleAction,
  toggleSignupsAction,
} from "@/lib/actions/group";
import {
  getInitials,
  POSITION_LABELS,
  POSITION_LIST,
  ROLE_LABELS,
} from "@/lib/utils";
import {
  Badge,
  Button,
  Dialog,
  EmptyState,
  Input,
  PositionBadge,
  Select,
  Sheet,
  Switch,
} from "@/components/ui";
import type { AdminMemberItem } from "./types";

export interface InviteAndMembersTabProps {
  groupName: string;
  inviteCode: string;
  signupsEnabled: boolean;
  currentMemberId: string;
  isOwner: boolean;
  members: AdminMemberItem[];
}

export function InviteAndMembersTab({
  groupName,
  inviteCode: initialInviteCode,
  signupsEnabled: initialSignupsEnabled,
  currentMemberId,
  isOwner,
  members,
}: InviteAndMembersTabProps) {
  const router = useRouter();
  const [inviteCode, setInviteCode] = React.useState(initialInviteCode);
  const [signupsEnabled, setSignupsEnabled] = React.useState(
    initialSignupsEnabled
  );
  const [copiedType, setCopiedType] = React.useState<"link" | "wa" | null>(
    null
  );
  const [origin, setOrigin] = React.useState(
    process.env.NEXT_PUBLIC_APP_URL?.replace(/\/$/, "") || ""
  );

  // Action pending states
  const [togglingSignups, setTogglingSignups] = React.useState(false);
  const [regenDialogOpen, setRegenDialogOpen] = React.useState(false);
  const [regenerating, setRegenerating] = React.useState(false);
  const [roleUpdatingId, setRoleUpdatingId] = React.useState<string | null>(
    null
  );

  // Guest add state
  const [guestSheetOpen, setGuestSheetOpen] = React.useState(false);
  const [guestName, setGuestName] = React.useState("");
  const [guestPosition, setGuestPosition] =
    React.useState<PlayerPosition>("ORT");
  const [creatingGuest, setCreatingGuest] = React.useState(false);

  // Guest merge state
  const [mergingGuest, setMergingGuest] =
    React.useState<AdminMemberItem | null>(null);
  const [mergeTargetId, setMergeTargetId] = React.useState("");
  const [mergingPending, setMergingPending] = React.useState(false);
  const [deletingGuestId, setDeletingGuestId] = React.useState<string | null>(
    null
  );

  React.useEffect(() => {
    if (typeof window !== "undefined") {
      setOrigin(window.location.origin);
    }
  }, []);

  const registeredMembers = React.useMemo(
    () => members.filter((m) => !m.is_guest),
    [members]
  );
  const guestMembers = React.useMemo(
    () => members.filter((m) => m.is_guest),
    [members]
  );

  const inviteUrl = `${origin}/davet/${inviteCode}`;

  const handleCopy = async (type: "link" | "wa") => {
    const text =
      type === "link"
        ? inviteUrl
        : `${groupName} halı saha grubuna katılmak için davet bağlantısı:\n${inviteUrl}`;

    try {
      await navigator.clipboard.writeText(text);
      setCopiedType(type);
      toast.success(
        type === "link"
          ? "Davet bağlantısı kopyalandı."
          : "WhatsApp davet metni kopyalandı."
      );
      setTimeout(() => setCopiedType(null), 1800);
    } catch {
      toast.error("Panoya kopyalanamadı. Bağlantıyı elle seçip kopyalayabilirsin.");
    }
  };

  const handleToggleSignups = async (next: boolean) => {
    setSignupsEnabled(next);
    setTogglingSignups(true);
    const res = await toggleSignupsAction(next);
    setTogglingSignups(false);
    if (!res.ok) {
      setSignupsEnabled(!next);
      toast.error(res.error);
      return;
    }
    toast.success(res.message);
    router.refresh();
  };

  const handleRegenerate = async () => {
    setRegenerating(true);
    const res = await regenerateInviteCodeAction();
    setRegenerating(false);
    if (!res.ok) {
      toast.error(res.error);
      return;
    }
    if (res.data?.inviteCode) {
      setInviteCode(res.data.inviteCode);
    }
    setRegenDialogOpen(false);
    toast.success(res.message);
    router.refresh();
  };

  const handleToggleAdminRole = async (member: AdminMemberItem) => {
    const nextRole = member.role === "admin" ? "member" : "admin";
    setRoleUpdatingId(member.id);
    const res = await setMemberRoleAction(member.id, nextRole);
    setRoleUpdatingId(null);
    if (!res.ok) {
      toast.error(res.error);
      return;
    }
    toast.success(res.message);
    router.refresh();
  };

  const handleCreateGuest = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setCreatingGuest(true);
    const res = await createGuestAction({
      guest_name: guestName,
      guest_position: guestPosition,
    });
    setCreatingGuest(false);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    setGuestName("");
    setGuestPosition("ORT");
    setGuestSheetOpen(false);
    router.refresh();
  };

  const handleMergeGuest = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!mergingGuest || !mergeTargetId) return;

    setMergingPending(true);
    const res = await mergeGuestAction(mergingGuest.id, mergeTargetId);
    setMergingPending(false);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    setMergingGuest(null);
    setMergeTargetId("");
    router.refresh();
  };

  const handleDeleteGuest = async (guest: AdminMemberItem) => {
    setDeletingGuestId(guest.id);
    const res = await deleteGuestAction(guest.id);
    setDeletingGuestId(null);
    if (!res.ok) {
      toast.error(res.error);
      return;
    }
    toast.success(res.message);
    router.refresh();
  };

  return (
    <div className="space-y-6">
      {/* Invite Link & Signups Switch */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="space-y-1">
            <h2 className="text-base font-semibold text-ink">
              Davet Bağlantısı ve Üye Alımı
            </h2>
            <p className="text-sm text-ink-secondary">
              Bu bağlantıyı WhatsApp grubunda paylaşarak oyuncuların tek
              dokunuşla katılmasını sağla.
            </p>
          </div>
          <Badge variant={signupsEnabled ? "success" : "waitlist"} dot>
            {signupsEnabled ? "Kayıtlar Açık" : "Kayıtlar Kapalı"}
          </Badge>
        </div>

        <div className="rounded-control border border-hairline bg-surface-2 px-3.5 py-3 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div className="min-w-0">
            <p className="text-xs text-ink-muted">Aktif davet bağlantısı</p>
            <p className="mt-0.5 truncate font-mono text-sm text-ink tabular-nums select-all">
              {inviteUrl}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2 shrink-0">
            <Button
              type="button"
              size="sm"
              variant="primary"
              onClick={() => handleCopy("link")}
            >
              {copiedType === "link" ? (
                <Check className="h-4 w-4" aria-hidden="true" />
              ) : (
                <Copy className="h-4 w-4" aria-hidden="true" />
              )}
              <span>{copiedType === "link" ? "Kopyalandı" : "Kopyala"}</span>
            </Button>
            <Button
              type="button"
              size="sm"
              variant="secondary"
              onClick={() => handleCopy("wa")}
            >
              <MessageSquare className="h-4 w-4" aria-hidden="true" />
              <span>WhatsApp Metni</span>
            </Button>
          </div>
        </div>

        <div className="border-t border-hairline pt-4 space-y-4">
          <Switch
            checked={signupsEnabled}
            onCheckedChange={handleToggleSignups}
            disabled={togglingSignups}
            label="Yeni üye alımını açık tut"
            description="Kapattığında mevcut davet bağlantısı yeni kayıt kabul etmez; mevcut üyeler normal giriş yapmaya devam eder."
          />

          <div className="flex flex-wrap items-center justify-between gap-3 border-t border-hairline pt-4">
            <div>
              <p className="text-sm font-medium text-ink">Davet Kodu</p>
              <p className="text-xs text-ink-secondary">
                Mevcut kod:{" "}
                <span className="font-semibold text-ink tabular-nums">
                  {inviteCode}
                </span>
              </p>
            </div>
            <Button
              type="button"
              size="sm"
              variant="secondary"
              onClick={() => setRegenDialogOpen(true)}
            >
              <RefreshCw className="h-3.5 w-3.5" aria-hidden="true" />
              <span>Kodu Yenile</span>
            </Button>
          </div>
        </div>
      </section>

      {/* Registered Members & Co-Admin Management */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6">
        <div className="flex flex-wrap items-center justify-between gap-2 pb-4 border-b border-hairline">
          <div>
            <h2 className="text-base font-semibold text-ink">
              Üyeler ve Roller
            </h2>
            <p className="text-xs text-ink-secondary mt-0.5">
              {isOwner
                ? "Kurucu olarak üyelere Yönetici yetkisi verebilir veya geri alabilirsin."
                : "Rol yetkisi değişiklikleri yalnızca Grup Kurucusu tarafından yapılabilir."}
            </p>
          </div>
          <Badge variant="neutral">{registeredMembers.length} üye</Badge>
        </div>

        {registeredMembers.length === 0 ? (
          <div className="pt-4">
            <EmptyState
              borderless
              title="Henüz kayıtlı üye yok"
              description="Davet bağlantısını paylaşarak takım arkadaşlarını gruba ekle."
            />
          </div>
        ) : (
          <ul className="divide-y divide-hairline">
            {registeredMembers.map((member) => {
              const isSelf = member.id === currentMemberId;
              const isMemberOwner = member.role === "owner";
              const isMemberAdmin = member.role === "admin";
              const canEditRole = isOwner && !isSelf && !isMemberOwner;

              return (
                <li
                  key={member.id}
                  className="flex flex-wrap items-center justify-between gap-3 py-3.5"
                >
                  <div className="flex items-center gap-3 min-w-0">
                    <span className="flex h-9 w-9 shrink-0 items-center justify-center overflow-hidden rounded-full bg-surface-2 border border-hairline text-xs font-semibold text-ink">
                      {member.avatar_url ? (
                        // eslint-disable-next-line @next/next/no-img-element
                        <img
                          src={member.avatar_url}
                          alt={member.display_name}
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        getInitials(member.display_name)
                      )}
                    </span>
                    <div className="min-w-0">
                      <div className="flex items-center gap-2">
                        <p className="truncate text-sm font-medium text-ink">
                          {member.display_name}
                        </p>
                        {isSelf && (
                          <span className="text-[11px] text-ink-muted">
                            (Sen)
                          </span>
                        )}
                      </div>
                      <div className="mt-0.5 flex flex-wrap items-center gap-1.5">
                        <PositionBadge
                          position={member.primary_position}
                          size="sm"
                        />
                        {member.username && (
                          <span className="text-xs text-ink-muted">
                            @{member.username}
                          </span>
                        )}
                      </div>
                    </div>
                  </div>

                  <div className="flex items-center gap-2">
                    <Badge
                      variant={
                        isMemberOwner
                          ? "accent"
                          : isMemberAdmin
                            ? "info"
                            : "neutral"
                      }
                      size="sm"
                    >
                      {ROLE_LABELS[member.role]}
                    </Badge>

                    {canEditRole && (
                      <Button
                        type="button"
                        size="sm"
                        variant={isMemberAdmin ? "ghost" : "secondary"}
                        loading={roleUpdatingId === member.id}
                        onClick={() => handleToggleAdminRole(member)}
                      >
                        {isMemberAdmin ? (
                          <>
                            <ShieldOff
                              className="h-3.5 w-3.5"
                              aria-hidden="true"
                            />
                            <span>Yetkiyi Al</span>
                          </>
                        ) : (
                          <>
                            <Shield
                              className="h-3.5 w-3.5"
                              aria-hidden="true"
                            />
                            <span>Yönetici Yap</span>
                          </>
                        )}
                      </Button>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </section>

      {/* Guest Players & Account Merge */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6">
        <div className="flex flex-wrap items-center justify-between gap-3 pb-4 border-b border-hairline">
          <div>
            <h2 className="text-base font-semibold text-ink">
              Misafir Oyuncular
            </h2>
            <p className="text-xs text-ink-secondary mt-0.5">
              Henüz kayıt olmamış arkadaşları misafir olarak ekle; sonradan üye
              olduklarında tüm maç geçmişlerini hesaplarına birleştir.
            </p>
          </div>
          <Button
            type="button"
            size="sm"
            variant="secondary"
            onClick={() => setGuestSheetOpen(true)}
          >
            <UserPlus className="h-4 w-4" aria-hidden="true" />
            <span>Misafir Ekle</span>
          </Button>
        </div>

        {guestMembers.length === 0 ? (
          <div className="pt-4">
            <EmptyState
              borderless
              icon={<UserPlus className="h-5 w-5" />}
              title="Aktif misafir oyuncu yok"
              description="Tek seferlik gelen veya henüz uygulamaya kayıt olmayan oyuncuları buradan ekleyip kadroya dahil edebilirsin."
              action={
                <Button
                  type="button"
                  size="sm"
                  variant="secondary"
                  onClick={() => setGuestSheetOpen(true)}
                >
                  İlk Misafiri Ekle
                </Button>
              }
            />
          </div>
        ) : (
          <ul className="divide-y divide-hairline">
            {guestMembers.map((guest) => (
              <li
                key={guest.id}
                className="flex flex-wrap items-center justify-between gap-3 py-3.5"
              >
                <div className="flex items-center gap-3 min-w-0">
                  <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full border border-hairline bg-surface-2 text-xs font-semibold text-ink-secondary">
                    {getInitials(guest.display_name)}
                  </span>
                  <div className="min-w-0">
                    <p className="truncate text-sm font-medium text-ink">
                      {guest.display_name}
                    </p>
                    <div className="mt-0.5 flex items-center gap-1.5">
                      <PositionBadge
                        position={guest.primary_position}
                        size="sm"
                      />
                      <Badge variant="waitlist" size="sm">
                        Misafir
                      </Badge>
                    </div>
                  </div>
                </div>

                <div className="flex items-center gap-2">
                  <Button
                    type="button"
                    size="sm"
                    variant="secondary"
                    disabled={registeredMembers.length === 0}
                    onClick={() => {
                      setMergingGuest(guest);
                      setMergeTargetId(registeredMembers[0]?.id ?? "");
                    }}
                  >
                    <GitMerge className="h-3.5 w-3.5" aria-hidden="true" />
                    <span>Hesapla Birleştir</span>
                  </Button>
                  <Button
                    type="button"
                    size="icon"
                    variant="ghost"
                    aria-label={`${guest.display_name} misafirini sil`}
                    loading={deletingGuestId === guest.id}
                    onClick={() => handleDeleteGuest(guest)}
                    className="text-ink-muted hover:text-danger"
                  >
                    <Trash2 className="h-4 w-4" aria-hidden="true" />
                  </Button>
                </div>
              </li>
            ))}
          </ul>
        )}
      </section>

      {/* Confirm Invite Code Regeneration Dialog */}
      <Dialog
        open={regenDialogOpen}
        onOpenChange={setRegenDialogOpen}
        title="Davet Kodunu Yenile"
        description="Yeni bir davet kodu oluşturulduğunda eski /davet bağlantısı geçersiz kalır. Mevcut üyeler etkilenmez."
        footer={
          <>
            <Button
              type="button"
              variant="ghost"
              onClick={() => setRegenDialogOpen(false)}
              disabled={regenerating}
            >
              Vazgeç
            </Button>
            <Button
              type="button"
              variant="primary"
              loading={regenerating}
              loadingText="Yenileniyor..."
              onClick={handleRegenerate}
            >
              Kodu Yenile
            </Button>
          </>
        }
      >
        <p className="text-sm text-ink-secondary">
          Yeni bağlantıyı WhatsApp grubunda yeniden paylaşman gerekir. Devam
          etmek istiyor musun?
        </p>
      </Dialog>

      {/* Add Guest Sheet */}
      <Sheet
        open={guestSheetOpen}
        onOpenChange={setGuestSheetOpen}
        title="Misafir Oyuncu Ekle"
        description="Henüz hesabı olmayan oyuncuyu kadroya ve istatistiklere dahil et."
      >
        <form onSubmit={handleCreateGuest} className="space-y-4">
          <Input
            label="Oyuncu Adı"
            value={guestName}
            onChange={(e) => setGuestName(e.target.value)}
            placeholder="Örn. Emre (Misafir)"
            required
            disabled={creatingGuest}
          />

          <Select
            label="Ana Mevki"
            value={guestPosition}
            onChange={(e) =>
              setGuestPosition(e.target.value as PlayerPosition)
            }
            disabled={creatingGuest}
          >
            {POSITION_LIST.map((pos) => (
              <option key={pos} value={pos}>
                {pos} — {POSITION_LABELS[pos]}
              </option>
            ))}
          </Select>

          <div className="flex justify-end gap-2.5 pt-2">
            <Button
              type="button"
              variant="ghost"
              onClick={() => setGuestSheetOpen(false)}
              disabled={creatingGuest}
            >
              Vazgeç
            </Button>
            <Button
              type="submit"
              loading={creatingGuest}
              loadingText="Ekleniyor..."
            >
              Misafiri Ekle
            </Button>
          </div>
        </form>
      </Sheet>

      {/* Merge Guest Sheet */}
      <Sheet
        open={Boolean(mergingGuest)}
        onOpenChange={(open) => {
          if (!open) setMergingGuest(null);
        }}
        title="Misafiri Üye Hesabıyla Birleştir"
        description="Bu işlem geri alınamaz; misafirin tüm geçmiş maçları, golleri, asistleri, oyları ve oyuncu kartı puanları seçilen üyeye aktarılır."
      >
        {mergingGuest && (
          <form onSubmit={handleMergeGuest} className="space-y-4">
            <div className="rounded-control border border-hairline bg-surface-2 px-3.5 py-2.5 text-sm">
              <span className="text-ink-muted">Birleştirilecek misafir: </span>
              <span className="font-semibold text-ink">
                {mergingGuest.display_name}
              </span>
            </div>

            <Select
              label="Hedef Kayıtlı Üye"
              value={mergeTargetId}
              onChange={(e) => setMergeTargetId(e.target.value)}
              disabled={mergingPending}
              required
            >
              {registeredMembers.map((member) => (
                <option key={member.id} value={member.id}>
                  {member.display_name}
                  {member.username ? ` (@${member.username})` : ""}
                </option>
              ))}
            </Select>

            <div className="flex justify-end gap-2.5 pt-2">
              <Button
                type="button"
                variant="ghost"
                onClick={() => setMergingGuest(null)}
                disabled={mergingPending}
              >
                Vazgeç
              </Button>
              <Button
                type="submit"
                loading={mergingPending}
                loadingText="Birleştiriliyor..."
              >
                <GitMerge className="h-4 w-4" aria-hidden="true" />
                <span>Geçmişi Birleştir</span>
              </Button>
            </div>
          </form>
        )}
      </Sheet>
    </div>
  );
}
