"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import { Save } from "lucide-react";
import { toast } from "sonner";
import type { GroupSettings } from "@/lib/supabase/database.types";
import { updateGroupSettingsAction } from "@/lib/actions/group";
import { cn } from "@/lib/utils";
import { Button, Input, Select, Switch } from "@/components/ui";
import type { VenueRow } from "./types";

const WEEKDAY_OPTIONS = [
  { value: "1", label: "Pazartesi" },
  { value: "2", label: "Salı" },
  { value: "3", label: "Çarşamba" },
  { value: "4", label: "Perşembe" },
  { value: "5", label: "Cuma" },
  { value: "6", label: "Cumartesi" },
  { value: "0", label: "Pazar" },
] as const;

const BIB_SWATCHES = [
  { name: "Beyaz", color: "#F2F6F3" },
  { name: "Siyah", color: "#1C2420" },
  { name: "Yeşil", color: "#B8F838" },
  { name: "Turuncu", color: "#F97316" },
  { name: "Kırmızı", color: "#EF4444" },
  { name: "Mavi", color: "#3B82F6" },
  { name: "Sarı", color: "#EAB308" },
  { name: "Turkuaz", color: "#14B8A6" },
] as const;

const QUICK_SIZES = [5, 6, 7, 8, 9, 10, 11] as const;

export interface GroupDefaultsTabProps {
  initialGroupName: string;
  initialSettings: GroupSettings;
  venues: VenueRow[];
}

export function GroupDefaultsTab({
  initialGroupName,
  initialSettings,
  venues,
}: GroupDefaultsTabProps) {
  const router = useRouter();
  const [groupName, setGroupName] = React.useState(initialGroupName);
  const [playersPerSide, setPlayersPerSide] = React.useState(
    initialSettings.players_per_side
  );
  const [defaultDay, setDefaultDay] = React.useState(
    String(initialSettings.default_day)
  );
  const [defaultTime, setDefaultTime] = React.useState(
    initialSettings.default_time
  );
  const [defaultVenueId, setDefaultVenueId] = React.useState(
    initialSettings.default_venue_id ?? ""
  );

  const [lateCancelHours, setLateCancelHours] = React.useState(
    String(initialSettings.late_cancel_hours)
  );
  const [lockCancelInside, setLockCancelInside] = React.useState(
    initialSettings.lock_cancel_inside_threshold
  );
  const [votingRevealHours, setVotingRevealHours] = React.useState(
    String(initialSettings.voting_reveal_hours)
  );

  const [teamAName, setTeamAName] = React.useState(initialSettings.team_a_name);
  const [teamAColor, setTeamAColor] = React.useState(
    initialSettings.team_a_color
  );
  const [teamBName, setTeamBName] = React.useState(initialSettings.team_b_name);
  const [teamBColor, setTeamBColor] = React.useState(
    initialSettings.team_b_color
  );

  const [weights, setWeights] = React.useState(initialSettings.mvp_weights);
  const [toggles, setToggles] = React.useState(initialSettings.feature_toggles);
  const [saving, setSaving] = React.useState(false);

  const handleWeightChange = (
    key: keyof GroupSettings["mvp_weights"],
    raw: string
  ) => {
    const num = Number.parseFloat(raw);
    setWeights((prev) => ({
      ...prev,
      [key]: Number.isNaN(num) ? 0 : Math.max(0, Math.min(10, num)),
    }));
  };

  const handleSave = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setSaving(true);

    const parsedLate = Number.parseFloat(lateCancelHours);
    const parsedReveal = Number.parseInt(votingRevealHours, 10);

    const res = await updateGroupSettingsAction({
      groupName,
      players_per_side: playersPerSide,
      default_day: Number.parseInt(defaultDay, 10),
      default_time: defaultTime,
      default_venue_id: defaultVenueId === "" ? null : defaultVenueId,
      late_cancel_hours: Number.isNaN(parsedLate) ? 3 : parsedLate,
      lock_cancel_inside_threshold: lockCancelInside,
      voting_reveal_hours: Number.isNaN(parsedReveal) ? 24 : parsedReveal,
      team_a_name: teamAName,
      team_a_color: teamAColor,
      team_b_name: teamBName,
      team_b_color: teamBColor,
      mvp_weights: weights,
      feature_toggles: toggles,
    });

    setSaving(false);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    router.refresh();
  };

  return (
    <form onSubmit={handleSave} className="space-y-6" noValidate>
      {/* Identity & Weekly Match Defaults */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-5">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-ink">
            Grup ve Haftalık Maç Varsayılanları
          </h2>
          <p className="text-sm text-ink-secondary">
            Yeni maç oluştururken otomatik dolan ayarlar. Her maçta tekil
            olarak değiştirilebilir.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Input
            label="Grup Adı"
            value={groupName}
            onChange={(e) => setGroupName(e.target.value)}
            placeholder="Abonman"
            required
            disabled={saving}
          />
          <Select
            label="Varsayılan Halı Saha"
            value={defaultVenueId}
            onChange={(e) => setDefaultVenueId(e.target.value)}
            disabled={saving}
          >
            <option value="">Seçilmedi</option>
            {venues.map((v) => (
              <option key={v.id} value={v.id}>
                {v.name}
              </option>
            ))}
          </Select>
        </div>

        {/* XvX Format */}
        <div className="space-y-2">
          <div className="flex items-center justify-between">
            <span className="text-sm font-medium text-ink-secondary">
              Varsayılan Format (Takım Başına Oyuncu)
            </span>
            <span className="font-scoreboard text-lg font-bold text-accent tabular-nums">
              {playersPerSide}v{playersPerSide} · {playersPerSide * 2} kişi
            </span>
          </div>
          <div className="flex flex-wrap gap-2">
            {QUICK_SIZES.map((size) => {
              const active = playersPerSide === size;
              return (
                <button
                  key={size}
                  type="button"
                  disabled={saving}
                  onClick={() => setPlayersPerSide(size)}
                  className={cn(
                    "pressable h-10 min-w-[54px] rounded-control border px-3 text-sm font-semibold tabular-nums",
                    active
                      ? "border-accent-border bg-accent-subtle text-accent"
                      : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                  )}
                >
                  {size}v{size}
                </button>
              );
            })}
          </div>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Select
            label="Varsayılan Maç Günü"
            value={defaultDay}
            onChange={(e) => setDefaultDay(e.target.value)}
            disabled={saving}
            options={WEEKDAY_OPTIONS}
          />
          <Input
            label="Varsayılan Maç Saati"
            type="time"
            value={defaultTime}
            onChange={(e) => setDefaultTime(e.target.value)}
            disabled={saving}
          />
        </div>
      </section>

      {/* Cancel Rules & Voting Window */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-5">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-ink">
            İptal Kuralları ve Oylama Penceresi
          </h2>
          <p className="text-sm text-ink-secondary">
            Son dakika iptallerini nasıl işaretleyeceğini ve maç sonu oylama
            süresini belirle.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Input
            label="Son Dakika İptal Eşiği (saat)"
            type="number"
            inputMode="decimal"
            min={0}
            max={72}
            step={0.5}
            value={lateCancelHours}
            onChange={(e) => setLateCancelHours(e.target.value)}
            disabled={saving}
            hint="Maça bu süreden az kala yapılan iptaller 'Son Dakika İptal' sayılır."
          />

          <Input
            label="Oylama Açıklanma Süresi (saat)"
            type="number"
            inputMode="numeric"
            min={1}
            max={168}
            step={1}
            value={votingRevealHours}
            onChange={(e) => setVotingRevealHours(e.target.value)}
            disabled={saving}
            hint="Herkes oylamazsa maç bitiminden bu kadar saat sonra sonuçlar otomatik açılır."
          />
        </div>

        <Switch
          checked={lockCancelInside}
          onCheckedChange={setLockCancelInside}
          disabled={saving}
          label="Son dakika eşiğinde kendi iptalini kilitle"
          description="Açık olduğunda oyuncular maça son saatler kala kendi kaydını silemez; yalnızca yöneticiler değişiklik yapabilir."
        />
      </section>

      {/* Default Team Names & Bib Colors */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-5">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-ink">
            Varsayılan Takım Adları ve Yelek Renkleri
          </h2>
          <p className="text-sm text-ink-secondary">
            2D taktik sahasında ve WhatsApp kadro çıktısında kullanılan takım
            renkleri.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-6 sm:grid-cols-2">
          {/* Team A */}
          <div className="space-y-3">
            <Input
              label="Takım A Adı"
              value={teamAName}
              onChange={(e) => setTeamAName(e.target.value)}
              disabled={saving}
            />
            <div className="flex flex-wrap gap-2">
              {BIB_SWATCHES.map((swatch) => {
                const selected =
                  teamAColor.toLowerCase() === swatch.color.toLowerCase();
                return (
                  <button
                    key={`a-${swatch.color}`}
                    type="button"
                    title={swatch.name}
                    aria-label={`Takım A rengi: ${swatch.name}`}
                    onClick={() => setTeamAColor(swatch.color)}
                    className={cn(
                      "pressable h-8 w-8 rounded-full border-2",
                      selected
                        ? "border-accent scale-105"
                        : "border-strong opacity-85 hover:opacity-100"
                    )}
                    style={{ backgroundColor: swatch.color }}
                  />
                );
              })}
            </div>
          </div>

          {/* Team B */}
          <div className="space-y-3">
            <Input
              label="Takım B Adı"
              value={teamBName}
              onChange={(e) => setTeamBName(e.target.value)}
              disabled={saving}
            />
            <div className="flex flex-wrap gap-2">
              {BIB_SWATCHES.map((swatch) => {
                const selected =
                  teamBColor.toLowerCase() === swatch.color.toLowerCase();
                return (
                  <button
                    key={`b-${swatch.color}`}
                    type="button"
                    title={swatch.name}
                    aria-label={`Takım B rengi: ${swatch.name}`}
                    onClick={() => setTeamBColor(swatch.color)}
                    className={cn(
                      "pressable h-8 w-8 rounded-full border-2",
                      selected
                        ? "border-accent scale-105"
                        : "border-strong opacity-85 hover:opacity-100"
                    )}
                    style={{ backgroundColor: swatch.color }}
                  />
                );
              })}
            </div>
          </div>
        </div>
      </section>

      {/* MVP Formula Weights */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-5">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-ink">
            Maçın Oyuncusu (MVP) Puan Ağırlıkları
          </h2>
          <p className="text-sm text-ink-secondary">
            Maç sonu şeffaf MVP sıralamasının hesaplanma katsayıları.
          </p>
        </div>

        <div className="grid grid-cols-2 gap-3.5 sm:grid-cols-5">
          <Input
            label="Puan Ort."
            type="number"
            inputMode="decimal"
            min={0}
            max={10}
            step={0.1}
            value={String(weights.rating)}
            onChange={(e) => handleWeightChange("rating", e.target.value)}
            disabled={saving}
          />
          <Input
            label="Gol"
            type="number"
            inputMode="decimal"
            min={0}
            max={10}
            step={0.1}
            value={String(weights.goal)}
            onChange={(e) => handleWeightChange("goal", e.target.value)}
            disabled={saving}
          />
          <Input
            label="Asist"
            type="number"
            inputMode="decimal"
            min={0}
            max={10}
            step={0.1}
            value={String(weights.assist)}
            onChange={(e) => handleWeightChange("assist", e.target.value)}
            disabled={saving}
          />
          <Input
            label="Galibiyet"
            type="number"
            inputMode="decimal"
            min={0}
            max={10}
            step={0.1}
            value={String(weights.win)}
            onChange={(e) => handleWeightChange("win", e.target.value)}
            disabled={saving}
          />
          <Input
            label="MVP Oy Payı"
            type="number"
            inputMode="decimal"
            min={0}
            max={10}
            step={0.1}
            value={String(weights.mvp_vote_share)}
            onChange={(e) =>
              handleWeightChange("mvp_vote_share", e.target.value)
            }
            disabled={saving}
          />
        </div>

        <p className="rounded-control border border-hairline bg-surface-2 px-3.5 py-2.5 text-xs text-ink-secondary tabular-nums">
          Formül: (Maç Puanı × {weights.rating}) + (Gol × {weights.goal}) +
          (Asist × {weights.assist}) + (Galibiyet × {weights.win}) + (MVP Oy
          Oranı × {weights.mvp_vote_share})
        </p>
      </section>

      {/* Feature Toggles */}
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6 space-y-4">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-ink">Özellik Anahtarları</h2>
          <p className="text-sm text-ink-secondary">
            Grubunun ihtiyacına göre modülleri açıp kapatabilirsin.
          </p>
        </div>

        <div className="divide-y divide-hairline">
          <div className="py-2.5">
            <Switch
              checked={toggles.voting}
              onCheckedChange={(v) =>
                setToggles((prev) => ({ ...prev, voting: v }))
              }
              disabled={saving}
              label="Maç sonu puanlama ve MVP oylaması"
              description="Katılımcıların maç sonrası anonim 1–10 puan ve MVP oyu kullanması."
            />
          </div>
          <div className="py-2.5">
            <Switch
              checked={toggles.assists}
              onCheckedChange={(v) =>
                setToggles((prev) => ({ ...prev, assists: v }))
              }
              disabled={saving}
              label="Asist takibi"
              description="Gol kayıtlarında asist yapan oyuncuyu işaretleme ve asist krallığı."
            />
          </div>
          <div className="py-2.5">
            <Switch
              checked={toggles.attribute_cards}
              onCheckedChange={(v) =>
                setToggles((prev) => ({ ...prev, attribute_cards: v }))
              }
              disabled={saving}
              label="FIFA tarzı oyuncu kartları"
              description="Oyuncuların birbirinin Hız, Şut, Pas, Defans, Fizik puanlarını oylaması."
            />
          </div>
          <div className="py-2.5">
            <Switch
              checked={toggles.reliability}
              onCheckedChange={(v) =>
                setToggles((prev) => ({ ...prev, reliability: v }))
              }
              disabled={saving}
              label="Katılım ve güvenilirlik istatistikleri"
              description="Katılım oranı, son dakika iptal ve maça gelmeme metriklerinin gösterimi."
            />
          </div>
        </div>
      </section>

      <div className="flex justify-end">
        <Button type="submit" size="lg" loading={saving} loadingText="Kaydediliyor...">
          <Save className="h-4.5 w-4.5" aria-hidden="true" />
          <span>Varsayılanları Kaydet</span>
        </Button>
      </div>
    </form>
  );
}
