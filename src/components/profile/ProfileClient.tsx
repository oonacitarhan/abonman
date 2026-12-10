"use client";

import * as React from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  AtSign,
  ChevronRight,
  Hash,
  ImageIcon,
  KeyRound,
  LogOut,
  Save,
  Shield,
  Sparkles,
  User,
} from "lucide-react";
import { toast } from "sonner";
import type {
  DominantFoot,
  MemberRole,
  PlayerPosition,
} from "@/lib/supabase/database.types";
import type { ProfileRow } from "@/lib/auth/context";
import { updateProfileAction } from "@/lib/actions/profile";
import { joinGroupWithCodeAction, signOutAction } from "@/lib/actions/auth";
import {
  cn,
  DOMINANT_FEET,
  getInitials,
  POSITION_LABELS,
  POSITION_LIST,
  ROLE_LABELS,
} from "@/lib/utils";
import {
  Badge,
  Button,
  Input,
  PositionBadge,
  Select,
  ThemeToggle,
} from "@/components/ui";
import { PushSetupBanner } from "@/components/pwa/PushSetupBanner";

export interface ProfileClientProps {
  email: string | null;
  profile: ProfileRow | null;
  memberId: string | null;
  groupName: string | null;
  role: MemberRole | null;
  isAdmin: boolean;
  requiresBootstrap?: boolean;
}

export function ProfileClient({
  email,
  profile,
  memberId,
  groupName,
  role,
  isAdmin,
  requiresBootstrap = false,
}: ProfileClientProps) {
  const router = useRouter();
  const [displayName, setDisplayName] = React.useState(
    profile?.display_name ?? ""
  );
  const [username, setUsername] = React.useState(profile?.username ?? "");
  const [shirtNumber, setShirtNumber] = React.useState(
    profile?.shirt_number != null ? String(profile.shirt_number) : ""
  );
  const [primaryPosition, setPrimaryPosition] = React.useState<PlayerPosition>(
    (profile?.primary_position as PlayerPosition) ?? "ORT"
  );
  const [secondaryPosition, setSecondaryPosition] = React.useState<string>(
    profile?.secondary_position ?? ""
  );
  const [dominantFoot, setDominantFoot] = React.useState<DominantFoot>(
    (profile?.dominant_foot as DominantFoot) ?? "Sağ"
  );
  const [avatarUrl, setAvatarUrl] = React.useState(profile?.avatar_url ?? "");
  const [avatarFailed, setAvatarFailed] = React.useState(false);

  const [isSaving, setIsSaving] = React.useState(false);
  const [isSigningOut, setIsSigningOut] = React.useState(false);

  // Unjoined user invite code completion state
  const [inviteCode, setInviteCode] = React.useState("");
  const [isJoining, setIsJoining] = React.useState(false);

  React.useEffect(() => {
    setAvatarFailed(false);
  }, [avatarUrl]);

  const handleSave = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setIsSaving(true);

    const parsedShirt =
      shirtNumber.trim() === "" ? null : Number.parseInt(shirtNumber.trim(), 10);

    if (
      parsedShirt !== null &&
      (Number.isNaN(parsedShirt) || parsedShirt < 1 || parsedShirt > 99)
    ) {
      toast.error("Forma numarası 1 ile 99 arasında olmalıdır.");
      setIsSaving(false);
      return;
    }

    const result = await updateProfileAction({
      display_name: displayName,
      username,
      shirt_number: parsedShirt,
      primary_position: primaryPosition,
      secondary_position:
        secondaryPosition === ""
          ? null
          : (secondaryPosition as PlayerPosition),
      dominant_foot: dominantFoot,
      avatar_url: avatarUrl,
    });

    setIsSaving(false);

    if (!result.ok) {
      toast.error(result.error);
      return;
    }

    toast.success(result.message);
    router.refresh();
  };

  const handleJoinGroup = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setIsJoining(true);
    const result = await joinGroupWithCodeAction({
      inviteCode: requiresBootstrap ? null : inviteCode,
      displayName: displayName || undefined,
    });
    setIsJoining(false);

    if (!result.ok) {
      toast.error(result.error);
      return;
    }

    toast.success(result.message ?? "Gruba katıldın.");
    router.refresh();
  };

  const handleSignOut = async () => {
    setIsSigningOut(true);
    await signOutAction();
  };

  const validPreviewUrl =
    avatarUrl.trim() !== "" &&
    /^https?:\/\//i.test(avatarUrl.trim()) &&
    !avatarFailed
      ? avatarUrl.trim()
      : null;

  return (
    <div className="space-y-6">
      {/* Unjoined group completion banner */}
      {!memberId && (
        <section className="rounded-card border border-accent-border bg-surface p-5 space-y-4">
          <div className="space-y-1">
            <h2 className="text-base font-semibold text-ink">
              {requiresBootstrap ? "Grubu Başlat" : "Bir Gruba Katıl"}
            </h2>
            <p className="text-sm text-ink-secondary">
              {requiresBootstrap
                ? "Henüz bir halı saha grubu kurulmadı. Tek dokunuşla Kurucu olarak grubu oluştur."
                : "Henüz bir gruba bağlı değilsin. Yöneticinin paylaştığı davet kodunu girerek kadroya katıl."}
            </p>
          </div>
          <form
            onSubmit={handleJoinGroup}
            className="flex flex-col gap-3 sm:flex-row sm:items-end"
          >
            {!requiresBootstrap && (
              <Input
                label="Davet Kodu"
                value={inviteCode}
                onChange={(e) => setInviteCode(e.target.value.toUpperCase())}
                placeholder="A1B2C3D4"
                autoCapitalize="characters"
                autoCorrect="off"
                containerClassName="flex-1"
                leadingIcon={<KeyRound className="h-4 w-4" />}
                required
              />
            )}
            <Button
              type="submit"
              loading={isJoining}
              loadingText="İşleniyor..."
            >
              {requiresBootstrap ? "Grubu Kur" : "Gruba Katıl"}
            </Button>
          </form>
        </section>
      )}

      {/* Player Identity Summary */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6">
        <div className="flex flex-wrap items-center gap-4">
          <div className="relative flex h-16 w-16 shrink-0 items-center justify-center overflow-hidden rounded-full border border-strong bg-surface-2 text-lg font-bold text-ink">
            {validPreviewUrl ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img
                src={validPreviewUrl}
                alt={displayName || "Profil fotoğrafı"}
                onError={() => setAvatarFailed(true)}
                className="h-full w-full object-cover"
              />
            ) : (
              <span>{getInitials(displayName || email)}</span>
            )}
          </div>

          <div className="min-w-0 flex-1 space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="truncate font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
                {displayName || "Oyuncu"}
              </h2>
              {shirtNumber && (
                <span className="font-scoreboard text-xl font-bold text-accent tabular-nums">
                  #{shirtNumber}
                </span>
              )}
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <PositionBadge position={primaryPosition} full />
              {role && (
                <Badge variant={isAdmin ? "accent" : "neutral"} size="sm">
                  {ROLE_LABELS[role]}
                </Badge>
              )}
              {groupName && (
                <span className="text-xs text-ink-muted">{groupName}</span>
              )}
            </div>
            {email && <p className="truncate text-xs text-ink-muted">{email}</p>}
          </div>

          {memberId && (
            <Link
              href={`/oyuncu/${memberId}`}
              className="pressable inline-flex h-10 items-center gap-1.5 rounded-control border border-hairline bg-surface-2 px-3.5 text-sm font-medium text-ink hover:border-strong hover:bg-surface-3"
            >
              <Sparkles className="h-4 w-4 text-accent" aria-hidden="true" />
              <span>Oyuncu Kartım</span>
            </Link>
          )}
        </div>

        {/* Admin Panel shortcut row */}
        {isAdmin && (
          <div className="mt-5 border-t border-hairline pt-4">
            <Link
              href="/yonetim"
              className="pressable flex items-center justify-between gap-3 rounded-control border border-accent-border bg-accent-subtle px-4 py-3 text-left"
            >
              <div className="flex items-center gap-3 min-w-0">
                <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-control bg-accent text-accent-ink">
                  <Shield className="h-4.5 w-4.5" aria-hidden="true" />
                </span>
                <div className="min-w-0">
                  <p className="text-sm font-semibold text-ink">
                    Yönetim Paneli
                  </p>
                  <p className="truncate text-xs text-ink-secondary">
                    Davet bağlantısı, üyeler, misafir birleştirme, sahalar,
                    sezonlar ve varsayılanlar
                  </p>
                </div>
              </div>
              <ChevronRight
                className="h-4.5 w-4.5 shrink-0 text-accent"
                aria-hidden="true"
              />
            </Link>
          </div>
        )}
      </section>

      {/* Editable Player Profile Form */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6">
        <div className="mb-5 space-y-1">
          <h2 className="text-base font-semibold text-ink">
            Oyuncu Bilgileri
          </h2>
          <p className="text-sm text-ink-secondary">
            Kadro listesinde, 2D saha dizilişinde ve oyuncu kartında görünen
            bilgilerini düzenle.
          </p>
        </div>

        <form onSubmit={handleSave} className="space-y-5" noValidate>
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <Input
              label="Ad Soyad"
              value={displayName}
              onChange={(e) => setDisplayName(e.target.value)}
              placeholder="Örn. Mert Kaya"
              required
              disabled={isSaving}
              leadingIcon={<User className="h-4 w-4" />}
            />

            <Input
              label="Kullanıcı Adı"
              value={username}
              onChange={(e) => setUsername(e.target.value.toLowerCase())}
              placeholder="mertkaya"
              autoCapitalize="none"
              autoCorrect="off"
              spellCheck={false}
              disabled={isSaving}
              leadingIcon={<AtSign className="h-4 w-4" />}
              hint="E-posta yerine kullanıcı adınla giriş yapabilirsin."
            />
          </div>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
            <Input
              label="Forma Numarası"
              type="text"
              inputMode="numeric"
              pattern="[0-9]*"
              maxLength={2}
              value={shirtNumber}
              onChange={(e) =>
                setShirtNumber(e.target.value.replace(/[^0-9]/g, "").slice(0, 2))
              }
              placeholder="10"
              disabled={isSaving}
              leadingIcon={<Hash className="h-4 w-4" />}
              hint="1–99 arası (isteğe bağlı)"
            />

            <Select
              label="İkincil Mevki"
              value={secondaryPosition}
              onChange={(e) => setSecondaryPosition(e.target.value)}
              disabled={isSaving}
            >
              <option value="">Seçilmedi</option>
              {POSITION_LIST.filter((pos) => pos !== primaryPosition).map(
                (pos) => (
                  <option key={pos} value={pos}>
                    {pos} — {POSITION_LABELS[pos]}
                  </option>
                )
              )}
            </Select>

            <Input
              label="Profil Fotoğrafı URL"
              type="url"
              value={avatarUrl}
              onChange={(e) => setAvatarUrl(e.target.value)}
              placeholder="https://..."
              autoCapitalize="none"
              autoCorrect="off"
              disabled={isSaving}
              leadingIcon={<ImageIcon className="h-4 w-4" />}
              hint="Boş bırakırsan baş harflerin görünür."
            />
          </div>

          {/* Primary Position segmented selector */}
          <div className="space-y-2">
            <span className="block text-sm font-medium text-ink-secondary">
              Ana Mevki
            </span>
            <div
              role="radiogroup"
              aria-label="Ana mevki"
              className="grid grid-cols-2 gap-2 sm:grid-cols-4"
            >
              {POSITION_LIST.map((pos) => {
                const selected = primaryPosition === pos;
                return (
                  <button
                    key={pos}
                    type="button"
                    role="radio"
                    aria-checked={selected}
                    disabled={isSaving}
                    onClick={() => {
                      setPrimaryPosition(pos);
                      if (secondaryPosition === pos) {
                        setSecondaryPosition("");
                      }
                    }}
                    className={cn(
                      "pressable flex h-11 items-center justify-center gap-2 rounded-control border px-3 text-sm font-medium",
                      selected
                        ? "border-accent-border bg-accent-subtle text-accent"
                        : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                    )}
                  >
                    <span className="font-semibold">{pos}</span>
                    <span className="text-xs opacity-80">
                      {POSITION_LABELS[pos]}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Dominant Foot segmented selector */}
          <div className="space-y-2">
            <span className="block text-sm font-medium text-ink-secondary">
              Baskın Ayak
            </span>
            <div
              role="radiogroup"
              aria-label="Baskın ayak"
              className="grid grid-cols-3 gap-2"
            >
              {DOMINANT_FEET.map((foot) => {
                const selected = dominantFoot === foot;
                return (
                  <button
                    key={foot}
                    type="button"
                    role="radio"
                    aria-checked={selected}
                    disabled={isSaving}
                    onClick={() => setDominantFoot(foot)}
                    className={cn(
                      "pressable flex h-11 items-center justify-center rounded-control border px-3 text-sm font-medium",
                      selected
                        ? "border-accent-border bg-accent-subtle text-accent"
                        : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                    )}
                  >
                    {foot}
                  </button>
                );
              })}
            </div>
          </div>

          <div className="flex justify-end pt-1">
            <Button
              type="submit"
              loading={isSaving}
              loadingText="Kaydediliyor..."
            >
              <Save className="h-4 w-4" aria-hidden="true" />
              <span>Değişiklikleri Kaydet</span>
            </Button>
          </div>
        </form>
      </section>

      {/* Push Notifications & PWA Setup (PushSetupBanner renders its own surface card) */}
      <PushSetupBanner compact={false} />

      {/* Theme & Account Actions */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-5">
        <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <h2 className="text-base font-semibold text-ink">Görünüm</h2>
            <p className="text-sm text-ink-secondary">
              Stadyum Gece (koyu) veya Maç Programı (açık) temasını seç.
            </p>
          </div>
          <div className="sm:w-56">
            <ThemeToggle variant="segmented" />
          </div>
        </div>

        <div className="flex flex-col gap-3 border-t border-hairline pt-5 sm:flex-row sm:items-center sm:justify-between">
          <div>
            <h3 className="text-sm font-semibold text-ink">Oturum</h3>
            <p className="text-xs text-ink-secondary">
              Bu cihazdaki oturumunu güvenli şekilde kapat.
            </p>
          </div>
          <Button
            type="button"
            variant="danger"
            loading={isSigningOut}
            loadingText="Çıkış yapılıyor..."
            onClick={handleSignOut}
          >
            <LogOut className="h-4 w-4" aria-hidden="true" />
            <span>Çıkış Yap</span>
          </Button>
        </div>
      </section>
    </div>
  );
}
