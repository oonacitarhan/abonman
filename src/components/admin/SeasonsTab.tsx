"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import {
  CalendarRange,
  CheckCircle2,
  Pencil,
  Plus,
  PowerOff,
  Trash2,
} from "lucide-react";
import { toast } from "sonner";
import {
  deleteSeasonAction,
  setSeasonActiveAction,
  upsertSeasonAction,
} from "@/lib/actions/group";
import { formatShortDate } from "@/lib/utils";
import {
  Badge,
  Button,
  EmptyState,
  Input,
  Sheet,
  Switch,
} from "@/components/ui";
import type { SeasonRow } from "./types";

export interface SeasonsTabProps {
  seasons: SeasonRow[];
}

function todayIsoDate(): string {
  return new Date().toISOString().slice(0, 10);
}

export function SeasonsTab({ seasons }: SeasonsTabProps) {
  const router = useRouter();
  const [sheetOpen, setSheetOpen] = React.useState(false);
  const [editingSeason, setEditingSeason] = React.useState<SeasonRow | null>(
    null
  );

  const [name, setName] = React.useState("");
  const [startDate, setStartDate] = React.useState(todayIsoDate());
  const [endDate, setEndDate] = React.useState("");
  const [isActive, setIsActive] = React.useState(true);
  const [saving, setSaving] = React.useState(false);

  const [busySeasonId, setBusySeasonId] = React.useState<string | null>(null);

  const openCreate = () => {
    setEditingSeason(null);
    setName("");
    setStartDate(todayIsoDate());
    setEndDate("");
    setIsActive(true);
    setSheetOpen(true);
  };

  const openEdit = (season: SeasonRow) => {
    setEditingSeason(season);
    setName(season.name);
    setStartDate(season.start_date);
    setEndDate(season.end_date ?? "");
    setIsActive(season.is_active);
    setSheetOpen(true);
  };

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setSaving(true);
    const res = await upsertSeasonAction({
      id: editingSeason?.id,
      name,
      start_date: startDate,
      end_date: endDate,
      is_active: isActive,
    });
    setSaving(false);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    setSheetOpen(false);
    router.refresh();
  };

  const handleToggleActive = async (season: SeasonRow) => {
    setBusySeasonId(season.id);
    const res = await setSeasonActiveAction(season.id, !season.is_active);
    setBusySeasonId(null);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    router.refresh();
  };

  const handleDelete = async (season: SeasonRow) => {
    setBusySeasonId(season.id);
    const res = await deleteSeasonAction(season.id);
    setBusySeasonId(null);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    router.refresh();
  };

  return (
    <div className="space-y-4">
      <section className="rounded-card border border-hairline bg-surface p-5 sm:p-6">
        <div className="flex flex-wrap items-center justify-between gap-3 pb-4 border-b border-hairline">
          <div>
            <h2 className="text-base font-semibold text-ink">Sezon Yönetimi</h2>
            <p className="text-xs text-ink-secondary mt-0.5">
              İstatistik ve liderlik tablolarını dönemlere ayırmak için özel
              sezonlar tanımla. Aynı anda yalnızca bir sezon aktif olur.
            </p>
          </div>
          <Button type="button" size="sm" onClick={openCreate}>
            <Plus className="h-4 w-4" aria-hidden="true" />
            <span>Yeni Sezon</span>
          </Button>
        </div>

        {seasons.length === 0 ? (
          <div className="pt-5">
            <EmptyState
              borderless
              icon={<CalendarRange className="h-5 w-5" />}
              title="Henüz sezon tanımlanmadı"
              description="Örneğin '2026 Kış Sezonu' oluşturarak maç istatistiklerini sezonluk ve tüm zamanlar olarak takip et."
              action={
                <Button type="button" size="sm" onClick={openCreate}>
                  Sezon Oluştur
                </Button>
              }
            />
          </div>
        ) : (
          <ul className="divide-y divide-hairline">
            {seasons.map((season) => {
              const isBusy = busySeasonId === season.id;

              return (
                <li
                  key={season.id}
                  className="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between"
                >
                  <div className="min-w-0 space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <p className="text-sm font-semibold text-ink">
                        {season.name}
                      </p>
                      {season.is_active ? (
                        <Badge variant="accent" dot size="sm">
                          Aktif Sezon
                        </Badge>
                      ) : (
                        <Badge variant="neutral" size="sm">
                          Arşiv
                        </Badge>
                      )}
                    </div>
                    <p className="text-xs text-ink-secondary tabular-nums">
                      {formatShortDate(season.start_date)}
                      {season.end_date
                        ? ` — ${formatShortDate(season.end_date)}`
                        : " — Devam ediyor"}
                    </p>
                  </div>

                  <div className="flex flex-wrap items-center gap-2 shrink-0">
                    <Button
                      type="button"
                      size="sm"
                      variant={season.is_active ? "ghost" : "secondary"}
                      loading={isBusy}
                      onClick={() => handleToggleActive(season)}
                    >
                      {season.is_active ? (
                        <>
                          <PowerOff
                            className="h-3.5 w-3.5"
                            aria-hidden="true"
                          />
                          <span>Kapat</span>
                        </>
                      ) : (
                        <>
                          <CheckCircle2
                            className="h-3.5 w-3.5"
                            aria-hidden="true"
                          />
                          <span>Aktif Yap</span>
                        </>
                      )}
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      aria-label={`${season.name} düzenle`}
                      disabled={isBusy}
                      onClick={() => openEdit(season)}
                    >
                      <Pencil className="h-4 w-4" aria-hidden="true" />
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      aria-label={`${season.name} sil`}
                      disabled={isBusy}
                      onClick={() => handleDelete(season)}
                      className="text-ink-muted hover:text-danger"
                    >
                      <Trash2 className="h-4 w-4" aria-hidden="true" />
                    </Button>
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </section>

      <Sheet
        open={sheetOpen}
        onOpenChange={setSheetOpen}
        title={editingSeason ? "Sezonu Düzenle" : "Yeni Sezon Oluştur"}
        description="Aktif yaptığın sezon, yeni açılan maçlarda otomatik olarak seçilir."
      >
        <form onSubmit={handleSubmit} className="space-y-4">
          <Input
            label="Sezon Adı"
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Örn. 2026 Bahar Sezonu"
            required
            disabled={saving}
          />
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <Input
              label="Başlangıç Tarihi"
              type="date"
              value={startDate}
              onChange={(e) => setStartDate(e.target.value)}
              required
              disabled={saving}
            />
            <Input
              label="Bitiş Tarihi (isteğe bağlı)"
              type="date"
              value={endDate}
              onChange={(e) => setEndDate(e.target.value)}
              disabled={saving}
            />
          </div>
          <Switch
            checked={isActive}
            onCheckedChange={setIsActive}
            disabled={saving}
            label="Aktif sezon olarak ayarla"
            description="Önceki aktif sezon otomatik olarak arşive alınır."
          />

          <div className="flex justify-end gap-2.5 pt-2">
            <Button
              type="button"
              variant="ghost"
              onClick={() => setSheetOpen(false)}
              disabled={saving}
            >
              Vazgeç
            </Button>
            <Button type="submit" loading={saving} loadingText="Kaydediliyor...">
              {editingSeason ? "Güncelle" : "Sezonu Oluştur"}
            </Button>
          </div>
        </form>
      </Sheet>
    </div>
  );
}
