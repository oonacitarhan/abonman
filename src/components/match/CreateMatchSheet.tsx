"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import {
  Calendar,
  Clock,
  ExternalLink,
  Minus,
  Plus,
  Shield,
} from "lucide-react";
import { toast } from "sonner";
import { Button, Input, Select, Sheet, Switch } from "@/components/ui";
import { cn } from "@/lib/utils";
import { createMatchAction, updateMatchAction } from "@/lib/actions/matches";
import {
  BIB_COLOR_PRESETS,
  FORMAT_PRESETS,
  buildMatchFormDefaults,
  getSuggestedTitleForDate,
  istanbulInputsToIso,
  toIstanbulDateTimeInputs,
  type MatchRow,
  type SeasonRow,
  type VenueRow,
} from "@/components/match/match-helpers";
import type { GroupSettings } from "@/lib/supabase/database.types";

export interface CreateMatchSheetProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  mode: "create" | "repeat" | "edit";
  groupId: string;
  groupSettings: GroupSettings;
  venues: VenueRow[];
  seasons: SeasonRow[];
  sourceMatch?: MatchRow | null;
  onSaved?: (matchId: string) => void;
}

export function CreateMatchSheet({
  open,
  onOpenChange,
  mode,
  groupId,
  groupSettings,
  venues,
  seasons,
  sourceMatch,
  onSaved,
}: CreateMatchSheetProps) {
  const router = useRouter();
  const [submitting, setSubmitting] = React.useState(false);
  const [errorMsg, setErrorMsg] = React.useState<string | null>(null);

  const [title, setTitle] = React.useState("");
  const [titleTouched, setTitleTouched] = React.useState(false);
  const [kickoffDate, setKickoffDate] = React.useState("");
  const [kickoffTime, setKickoffTime] = React.useState("21:00");
  const [venueId, setVenueId] = React.useState("");
  const [seasonId, setSeasonId] = React.useState("");
  const [playersPerSide, setPlayersPerSide] = React.useState(7);
  const [gkQuotaEnabled, setGkQuotaEnabled] = React.useState(false);
  const [gkQuotaCount, setGkQuotaCount] = React.useState(2);
  const [scheduleSignup, setScheduleSignup] = React.useState(false);
  const [signupDate, setSignupDate] = React.useState("");
  const [signupTime, setSignupTime] = React.useState("21:00");
  const [teamAName, setTeamAName] = React.useState("Beyaz");
  const [teamAColor, setTeamAColor] = React.useState("#F2F6F3");
  const [teamBName, setTeamBName] = React.useState("Siyah");
  const [teamBColor, setTeamBColor] = React.useState("#1C2420");
  const [notifyMembers, setNotifyMembers] = React.useState(true);

  // Re-initialize form values cleanly whenever the sheet opens or mode/source changes
  React.useEffect(() => {
    if (!open) return;
    const defaults = buildMatchFormDefaults({
      mode,
      settings: groupSettings,
      venues,
      seasons,
      sourceMatch,
    });
    setTitle(defaults.title);
    setTitleTouched(mode !== "create");
    setKickoffDate(defaults.kickoffDate);
    setKickoffTime(defaults.kickoffTime);
    setVenueId(defaults.venueId);
    setSeasonId(defaults.seasonId);
    setPlayersPerSide(defaults.playersPerSide);
    setGkQuotaEnabled(defaults.gkQuotaEnabled);
    setGkQuotaCount(defaults.gkQuotaCount);
    setScheduleSignup(defaults.scheduleSignup);
    setSignupDate(defaults.signupDate);
    setSignupTime(defaults.signupTime);
    setTeamAName(defaults.teamAName);
    setTeamAColor(defaults.teamAColor);
    setTeamBName(defaults.teamBName);
    setTeamBColor(defaults.teamBColor);
    setNotifyMembers(true);
    setErrorMsg(null);
  }, [open, mode, groupSettings, venues, seasons, sourceMatch]);

  const selectedVenue = venues.find((v) => v.id === venueId) ?? null;
  const totalCapacity = playersPerSide * 2;
  const effectiveGkCount = gkQuotaEnabled
    ? Math.min(gkQuotaCount, totalCapacity)
    : 0;
  const outfieldCount = Math.max(0, totalCapacity - effectiveGkCount);

  const handleDateChange = (nextDate: string) => {
    setKickoffDate(nextDate);
    if (!titleTouched && nextDate) {
      setTitle(getSuggestedTitleForDate(nextDate));
    }
  };

  const applySignupPreset = (preset: "today_21" | "24h_before") => {
    if (preset === "today_21") {
      const today = toIstanbulDateTimeInputs(new Date());
      setSignupDate(today.date);
      setSignupTime("21:00");
      return;
    }
    if (kickoffDate) {
      const kickoffIso = istanbulInputsToIso(kickoffDate, kickoffTime);
      const minus24 = new Date(new Date(kickoffIso).getTime() - 24 * 3600 * 1000);
      const inputs = toIstanbulDateTimeInputs(minus24);
      setSignupDate(inputs.date);
      setSignupTime(inputs.time);
    }
  };

  const handleSubmit = async (event: React.FormEvent) => {
    event.preventDefault();
    setErrorMsg(null);

    if (!title.trim()) {
      setErrorMsg("Maç başlığı girin.");
      return;
    }
    if (!kickoffDate || !kickoffTime) {
      setErrorMsg("Maç tarihi ve saatini seçin.");
      return;
    }

    const kickoffAt = istanbulInputsToIso(kickoffDate, kickoffTime);
    const signupOpensAt = scheduleSignup
      ? istanbulInputsToIso(signupDate || kickoffDate, signupTime || "21:00")
      : new Date().toISOString();

    if (
      scheduleSignup &&
      new Date(signupOpensAt).getTime() >= new Date(kickoffAt).getTime()
    ) {
      setErrorMsg("Kayıt açılış zamanı maç başlama saatinden önce olmalıdır.");
      return;
    }

    setSubmitting(true);
    try {
      if (mode === "edit" && sourceMatch) {
        const res = await updateMatchAction({
          matchId: sourceMatch.id,
          title: title.trim(),
          kickoffAt,
          signupOpensAt,
          venueId: venueId || null,
          seasonId: seasonId || null,
          playersPerSide,
          gkQuotaEnabled,
          gkQuotaCount: gkQuotaEnabled ? gkQuotaCount : 2,
          teamAName: teamAName.trim() || "Beyaz",
          teamAColor,
          teamBName: teamBName.trim() || "Siyah",
          teamBColor,
        });
        if (!res.ok) {
          setErrorMsg(res.error);
          toast.error(res.error);
          return;
        }
        toast.success(res.message);
        onOpenChange(false);
        onSaved?.(res.data.id);
        router.refresh();
      } else {
        const res = await createMatchAction({
          groupId,
          title: title.trim(),
          kickoffAt,
          signupOpensAt,
          venueId: venueId || null,
          seasonId: seasonId || null,
          playersPerSide,
          gkQuotaEnabled,
          gkQuotaCount: gkQuotaEnabled ? gkQuotaCount : 2,
          teamAName: teamAName.trim() || "Beyaz",
          teamAColor,
          teamBName: teamBName.trim() || "Siyah",
          teamBColor,
          notifyMembers,
        });
        if (!res.ok) {
          setErrorMsg(res.error);
          toast.error(res.error);
          return;
        }
        toast.success(res.message, {
          action: {
            label: "Maça Git",
            onClick: () => router.push(`/mac/${res.data.id}`),
          },
        });
        onOpenChange(false);
        onSaved?.(res.data.id);
        router.refresh();
      }
    } finally {
      setSubmitting(false);
    }
  };

  const sheetTitle =
    mode === "edit"
      ? "Maçı Düzenle"
      : mode === "repeat"
        ? "Sonraki Haftayı Aç"
        : "Yeni Maç Oluştur";

  const sheetDescription =
    mode === "repeat"
      ? "Önceki maçın saha, saat ve format ayarları +7 gün ileriye dolduruldu."
      : mode === "edit"
        ? "Tarih, saha, format veya takım ayarlarını güncelleyebilirsin."
        : "Grup varsayılanları hazır; bu maça özel istediğin ayarı değiştirebilirsin.";

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={sheetTitle}
      description={sheetDescription}
      footer={
        <>
          <Button
            variant="secondary"
            size="md"
            onClick={() => onOpenChange(false)}
            disabled={submitting}
          >
            Vazgeç
          </Button>
          <Button
            type="submit"
            form="abonman-match-form"
            variant="primary"
            size="md"
            loading={submitting}
            loadingText={mode === "edit" ? "Kaydediliyor..." : "Açılıyor..."}
          >
            {mode === "edit"
              ? "Değişiklikleri Kaydet"
              : scheduleSignup
                ? "Maçı Planla"
                : "Maçı Oluştur ve Aç"}
          </Button>
        </>
      }
    >
      <form
        id="abonman-match-form"
        onSubmit={handleSubmit}
        className="space-y-5 pb-2"
      >
        {errorMsg && (
          <div
            role="alert"
            className="rounded-control border border-danger-border bg-danger-subtle px-3.5 py-2.5 text-sm font-medium text-danger"
          >
            {errorMsg}
          </div>
        )}

        {/* Title */}
        <Input
          label="Maç Başlığı"
          value={title}
          onChange={(e) => {
            setTitle(e.target.value);
            setTitleTouched(true);
          }}
          placeholder="Örn. Perşembe Akşamı"
          maxLength={80}
          required
        />

        {/* Kickoff Date & Time */}
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <Input
            label="Maç Tarihi"
            type="date"
            value={kickoffDate}
            onChange={(e) => handleDateChange(e.target.value)}
            leadingIcon={<Calendar className="h-4 w-4" />}
            required
          />
          <Input
            label="Başlama Saati (TSİ)"
            type="time"
            value={kickoffTime}
            onChange={(e) => setKickoffTime(e.target.value)}
            leadingIcon={<Clock className="h-4 w-4" />}
            required
          />
        </div>

        {/* Venue & Season */}
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <div className="space-y-1.5">
            <Select
              label="Halı Saha"
              value={venueId}
              onChange={(e) => setVenueId(e.target.value)}
            >
              <option value="">Saha seçilmedi</option>
              {venues.map((venue) => (
                <option key={venue.id} value={venue.id}>
                  {venue.name}
                </option>
              ))}
            </Select>
            {selectedVenue?.maps_url && (
              <a
                href={selectedVenue.maps_url}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex items-center gap-1 text-xs font-medium text-accent hover:underline"
              >
                <span>Harita bağlantısını kontrol et</span>
                <ExternalLink className="h-3 w-3" aria-hidden="true" />
              </a>
            )}
            {venues.length === 0 && (
              <p className="text-xs text-ink-muted">
                Yönetim Paneli&apos;nden kayıtlı saha ekleyebilirsin.
              </p>
            )}
          </div>

          <Select
            label="Sezon"
            value={seasonId}
            onChange={(e) => setSeasonId(e.target.value)}
          >
            <option value="">Sezon seçilmedi</option>
            {seasons.map((season) => (
              <option key={season.id} value={season.id}>
                {season.name}
                {season.is_active ? " (Aktif)" : ""}
              </option>
            ))}
          </Select>
        </div>

        {/* Format (XvX) */}
        <div className="space-y-2.5 border-t border-hairline pt-4">
          <div className="flex items-baseline justify-between gap-2">
            <span className="text-sm font-medium text-ink-secondary">
              Maç Formatı
            </span>
            <span className="text-xs font-medium tabular-nums text-ink-muted">
              {playersPerSide}v{playersPerSide} · {totalCapacity} kişi asil kadro
            </span>
          </div>

          <div className="flex flex-wrap gap-1.5">
            {FORMAT_PRESETS.map((n) => {
              const active = playersPerSide === n;
              return (
                <button
                  key={n}
                  type="button"
                  onClick={() => setPlayersPerSide(n)}
                  className={cn(
                    "pressable h-9 rounded-control border px-3 text-sm font-semibold tabular-nums",
                    active
                      ? "border-accent-border bg-accent-subtle text-accent"
                      : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                  )}
                >
                  {n}v{n}
                </button>
              );
            })}
          </div>

          <div className="flex items-center justify-between rounded-control bg-surface-2 px-3.5 py-2">
            <span className="text-xs text-ink-secondary">
              Özel takım başı oyuncu (3–15)
            </span>
            <div className="flex items-center gap-2">
              <button
                type="button"
                aria-label="Oyuncu sayısını azalt"
                disabled={playersPerSide <= 3}
                onClick={() => setPlayersPerSide((n) => Math.max(3, n - 1))}
                className="pressable flex h-8 w-8 items-center justify-center rounded-control border border-hairline bg-surface text-ink disabled:opacity-40"
              >
                <Minus className="h-3.5 w-3.5" aria-hidden="true" />
              </button>
              <span className="w-12 text-center font-scoreboard text-lg font-bold tabular-nums text-ink">
                {playersPerSide}v{playersPerSide}
              </span>
              <button
                type="button"
                aria-label="Oyuncu sayısını artır"
                disabled={playersPerSide >= 15}
                onClick={() => setPlayersPerSide((n) => Math.min(15, n + 1))}
                className="pressable flex h-8 w-8 items-center justify-center rounded-control border border-hairline bg-surface text-ink disabled:opacity-40"
              >
                <Plus className="h-3.5 w-3.5" aria-hidden="true" />
              </button>
            </div>
          </div>
        </div>

        {/* GK Quota */}
        <div className="space-y-3 border-t border-hairline pt-4">
          <Switch
            checked={gkQuotaEnabled}
            onCheckedChange={setGkQuotaEnabled}
            label="Kaleci Kontenjanı Ayır"
            description="Kaleciler ve saha oyuncuları için ayrı asil kadro slotu açar."
          />

          {gkQuotaEnabled && (
            <div className="flex items-center justify-between rounded-control bg-surface-2 px-3.5 py-2.5">
              <div className="flex items-center gap-2 text-xs text-ink-secondary">
                <Shield className="h-4 w-4 text-info" aria-hidden="true" />
                <span className="tabular-nums">
                  {effectiveGkCount} Kaleci + {outfieldCount} Saha Oyuncusu
                </span>
              </div>
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  aria-label="Kaleci sayısını azalt"
                  disabled={gkQuotaCount <= 1}
                  onClick={() => setGkQuotaCount((c) => Math.max(1, c - 1))}
                  className="pressable flex h-8 w-8 items-center justify-center rounded-control border border-hairline bg-surface text-ink disabled:opacity-40"
                >
                  <Minus className="h-3.5 w-3.5" aria-hidden="true" />
                </button>
                <span className="w-6 text-center text-sm font-semibold tabular-nums text-ink">
                  {gkQuotaCount}
                </span>
                <button
                  type="button"
                  aria-label="Kaleci sayısını artır"
                  disabled={gkQuotaCount >= 4}
                  onClick={() => setGkQuotaCount((c) => Math.min(4, c + 1))}
                  className="pressable flex h-8 w-8 items-center justify-center rounded-control border border-hairline bg-surface text-ink disabled:opacity-40"
                >
                  <Plus className="h-3.5 w-3.5" aria-hidden="true" />
                </button>
              </div>
            </div>
          )}
        </div>

        {/* Scheduled Signup Window */}
        <div className="space-y-3 border-t border-hairline pt-4">
          <span className="block text-sm font-medium text-ink-secondary">
            Kayıt Açılış Zamanı
          </span>

          <div className="grid grid-cols-2 gap-1.5 rounded-[11px] border border-hairline bg-surface-2 p-1">
            <button
              type="button"
              onClick={() => setScheduleSignup(false)}
              className={cn(
                "pressable h-9 rounded-[8px] text-sm font-medium",
                !scheduleSignup
                  ? "border border-hairline bg-surface text-ink"
                  : "border border-transparent text-ink-secondary hover:text-ink"
              )}
            >
              Hemen Aç
            </button>
            <button
              type="button"
              onClick={() => setScheduleSignup(true)}
              className={cn(
                "pressable h-9 rounded-[8px] text-sm font-medium",
                scheduleSignup
                  ? "border border-hairline bg-surface text-ink"
                  : "border border-transparent text-ink-secondary hover:text-ink"
              )}
            >
              Zamanla (Sayaçlı)
            </button>
          </div>

          {scheduleSignup && (
            <div className="space-y-2.5">
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <Input
                  label="Kayıt Açılış Tarihi"
                  type="date"
                  value={signupDate}
                  onChange={(e) => setSignupDate(e.target.value)}
                  required={scheduleSignup}
                />
                <Input
                  label="Kayıt Açılış Saati"
                  type="time"
                  value={signupTime}
                  onChange={(e) => setSignupTime(e.target.value)}
                  required={scheduleSignup}
                />
              </div>
              <div className="flex flex-wrap gap-1.5">
                <button
                  type="button"
                  onClick={() => applySignupPreset("today_21")}
                  className="pressable rounded-full border border-hairline bg-surface-2 px-3 py-1 text-xs font-medium text-ink-secondary hover:border-strong hover:text-ink"
                >
                  Bugün 21:00
                </button>
                <button
                  type="button"
                  onClick={() => applySignupPreset("24h_before")}
                  className="pressable rounded-full border border-hairline bg-surface-2 px-3 py-1 text-xs font-medium text-ink-secondary hover:border-strong hover:text-ink"
                >
                  Maçtan 24 sa önce
                </button>
              </div>
            </div>
          )}
        </div>

        {/* Team Names & Bib Colors */}
        <div className="space-y-3 border-t border-hairline pt-4">
          <span className="block text-sm font-medium text-ink-secondary">
            Takım İsimleri ve Yelek Renkleri
          </span>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <div className="space-y-2">
              <Input
                label="A Takımı"
                value={teamAName}
                onChange={(e) => setTeamAName(e.target.value)}
                maxLength={32}
              />
              <div className="flex flex-wrap gap-1.5">
                {BIB_COLOR_PRESETS.map((preset) => {
                  const selected =
                    teamAColor.toLowerCase() === preset.color.toLowerCase();
                  return (
                    <button
                      key={`a-${preset.name}`}
                      type="button"
                      title={preset.name}
                      aria-label={`A Takımı rengi: ${preset.name}`}
                      aria-pressed={selected}
                      onClick={() => {
                        setTeamAColor(preset.color);
                        if (
                          BIB_COLOR_PRESETS.some((p) => p.name === teamAName)
                        ) {
                          setTeamAName(preset.name);
                        }
                      }}
                      className={cn(
                        "pressable h-7 w-7 rounded-full border",
                        selected
                          ? "ring-2 ring-accent ring-offset-2 ring-offset-surface border-strong"
                          : "border-strong"
                      )}
                      style={{ backgroundColor: preset.color }}
                    />
                  );
                })}
              </div>
            </div>

            <div className="space-y-2">
              <Input
                label="B Takımı"
                value={teamBName}
                onChange={(e) => setTeamBName(e.target.value)}
                maxLength={32}
              />
              <div className="flex flex-wrap gap-1.5">
                {BIB_COLOR_PRESETS.map((preset) => {
                  const selected =
                    teamBColor.toLowerCase() === preset.color.toLowerCase();
                  return (
                    <button
                      key={`b-${preset.name}`}
                      type="button"
                      title={preset.name}
                      aria-label={`B Takımı rengi: ${preset.name}`}
                      aria-pressed={selected}
                      onClick={() => {
                        setTeamBColor(preset.color);
                        if (
                          BIB_COLOR_PRESETS.some((p) => p.name === teamBName)
                        ) {
                          setTeamBName(preset.name);
                        }
                      }}
                      className={cn(
                        "pressable h-7 w-7 rounded-full border",
                        selected
                          ? "ring-2 ring-accent ring-offset-2 ring-offset-surface border-strong"
                          : "border-strong"
                      )}
                      style={{ backgroundColor: preset.color }}
                    />
                  );
                })}
              </div>
            </div>
          </div>
        </div>

        {/* Push notification toggle on create */}
        {mode !== "edit" && (
          <div className="border-t border-hairline pt-4">
            <Switch
              checked={notifyMembers}
              onCheckedChange={setNotifyMembers}
              label="Gruba bildirim gönder"
              description="Web bildirimlerini açan tüm üyelere yeni maç uyarısı gider."
            />
          </div>
        )}
      </form>
    </Sheet>
  );
}
