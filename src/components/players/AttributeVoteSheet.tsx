"use client";

import * as React from "react";
import { ShieldCheck } from "lucide-react";
import { toast } from "sonner";
import { Button, PositionBadge, Sheet } from "@/components/ui";
import { upsertPlayerAttributeVoteAction } from "@/lib/actions/players";
import type { PlayerCardRow } from "@/lib/supabase/database.types";
import {
  ATTRIBUTE_LABELS,
  calculateGenOverall,
  cn,
  type PlayerAttributes,
} from "@/lib/utils";

export interface AttributeVoteSheetProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  groupId: string;
  target: PlayerCardRow;
  existingVote: PlayerAttributes | null;
  onVoteSaved: (
    updatedCard: PlayerCardRow | null,
    savedVote: PlayerAttributes
  ) => void;
}

const ATTRIBUTE_KEYS: readonly (keyof PlayerAttributes)[] = [
  "pace",
  "shooting",
  "passing",
  "defending",
  "physical",
] as const;

const QUICK_PRESETS = [60, 70, 80, 90] as const;

function getInitialDraft(
  target: PlayerCardRow,
  existingVote: PlayerAttributes | null
): PlayerAttributes {
  if (existingVote) {
    return { ...existingVote };
  }
  return {
    pace: target.pace,
    shooting: target.shooting,
    passing: target.passing,
    defending: target.defending,
    physical: target.physical,
  };
}

export function AttributeVoteSheet({
  open,
  onOpenChange,
  groupId,
  target,
  existingVote,
  onVoteSaved,
}: AttributeVoteSheetProps) {
  const [draft, setDraft] = React.useState<PlayerAttributes>(() =>
    getInitialDraft(target, existingVote)
  );
  const [isSubmitting, setIsSubmitting] = React.useState(false);

  // Sync draft whenever the sheet re-opens
  React.useEffect(() => {
    if (open) {
      setDraft(getInitialDraft(target, existingVote));
    }
  }, [open, target, existingVote]);

  const previewGen = calculateGenOverall(draft, target.primary_position);

  const setAttr = (key: keyof PlayerAttributes, raw: number) => {
    const clamped = Math.max(1, Math.min(99, Math.round(raw)));
    setDraft((prev) => ({ ...prev, [key]: clamped }));
  };

  const handleSubmit = async () => {
    setIsSubmitting(true);
    try {
      const res = await upsertPlayerAttributeVoteAction({
        groupId,
        targetMemberId: target.member_id,
        pace: draft.pace,
        shooting: draft.shooting,
        passing: draft.passing,
        defending: draft.defending,
        physical: draft.physical,
      });

      if (!res.ok) {
        toast.error(res.error);
        return;
      }

      onVoteSaved(res.updatedCard, res.savedVote);
      toast.success(
        existingVote
          ? `${target.display_name} için özellik oyun güncellendi.`
          : `${target.display_name} için özellik oyun kaydedildi.`
      );
      onOpenChange(false);
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={`${target.display_name} · Özellikleri Oyla`}
      description={
        existingVote
          ? "Daha önce verdiğin oy yüklendi. İstediğin zaman güncelleyebilirsin."
          : "Takım arkadaşının 5 temel özelliğini 1 ile 99 arasında puanla."
      }
      footer={
        <>
          <Button
            variant="ghost"
            onClick={() => onOpenChange(false)}
            disabled={isSubmitting}
          >
            Vazgeç
          </Button>
          <Button
            variant="primary"
            loading={isSubmitting}
            loadingText="Kaydediliyor..."
            onClick={handleSubmit}
          >
            {existingVote ? "Oyunu Güncelle" : "Oyu Kaydet"}
          </Button>
        </>
      }
    >
      <div className="space-y-4 py-1">
        {/* Strict Anonymity Notice + Live Weighted GEN Preview */}
        <div className="flex items-center justify-between gap-3 rounded-control border border-hairline bg-surface-2 px-3.5 py-2.5">
          <div className="flex items-start gap-2 text-xs leading-relaxed text-ink-secondary">
            <ShieldCheck
              className="mt-0.5 h-4 w-4 shrink-0 text-success"
              aria-hidden="true"
            />
            <span>Oyun anonimdir, yalnızca ortalama görünür.</span>
          </div>

          <div className="flex shrink-0 items-center gap-2 border-l border-hairline pl-3">
            <PositionBadge position={target.primary_position} size="sm" />
            <div className="text-right">
              <div className="text-[10px] font-medium uppercase tracking-wide text-ink-muted">
                Oyunla GEN
              </div>
              <div className="font-scoreboard text-xl font-extrabold leading-none text-accent tabular-nums">
                {previewGen}
              </div>
            </div>
          </div>
        </div>

        {/* 5 Attribute Sliders + Quick Presets */}
        <div className="divide-y divide-hairline">
          {ATTRIBUTE_KEYS.map((key) => {
            const value = draft[key];
            const label = ATTRIBUTE_LABELS[key];
            const sliderId = `vote-slider-${key}`;

            return (
              <div key={key} className="space-y-2 py-3 first:pt-1 last:pb-1">
                <div className="flex items-center justify-between gap-2">
                  <label
                    htmlFor={sliderId}
                    className="flex items-center gap-2 text-sm font-medium text-ink"
                  >
                    <span className="w-8 font-scoreboard text-sm font-bold tracking-wide text-ink-secondary">
                      {label.short}
                    </span>
                    <span>{label.full}</span>
                  </label>

                  <span className="font-scoreboard text-2xl font-bold leading-none text-ink tabular-nums">
                    {value}
                  </span>
                </div>

                <input
                  id={sliderId}
                  type="range"
                  min={1}
                  max={99}
                  step={1}
                  value={value}
                  onChange={(e) => setAttr(key, Number(e.target.value))}
                  style={{ accentColor: "var(--accent)", touchAction: "pan-y" }}
                  className="h-7 w-full cursor-pointer"
                />

                <div className="flex items-center justify-between gap-1.5">
                  <span className="text-[11px] text-ink-muted">Hızlı seç:</span>
                  <div className="flex items-center gap-1.5">
                    {QUICK_PRESETS.map((preset) => {
                      const active = value === preset;
                      return (
                        <button
                          key={preset}
                          type="button"
                          onClick={() => setAttr(key, preset)}
                          aria-pressed={active}
                          className={cn(
                            "pressable h-7 min-w-10 rounded-[7px] border px-2 text-xs font-semibold tabular-nums",
                            active
                              ? "border-accent-border bg-accent-subtle text-accent"
                              : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong hover:text-ink"
                          )}
                        >
                          {preset}
                        </button>
                      );
                    })}
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </Sheet>
  );
}
