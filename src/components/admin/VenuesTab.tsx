"use client";

import * as React from "react";
import { useRouter } from "next/navigation";
import {
  ExternalLink,
  MapPin,
  Pencil,
  Plus,
  Star,
  Trash2,
} from "lucide-react";
import { toast } from "sonner";
import {
  deleteVenueAction,
  setDefaultVenueAction,
  upsertVenueAction,
} from "@/lib/actions/group";
import {
  Badge,
  Button,
  EmptyState,
  Input,
  Sheet,
  Textarea,
} from "@/components/ui";
import type { VenueRow } from "./types";

export interface VenuesTabProps {
  venues: VenueRow[];
  defaultVenueId: string | null;
}

export function VenuesTab({ venues, defaultVenueId }: VenuesTabProps) {
  const router = useRouter();
  const [sheetOpen, setSheetOpen] = React.useState(false);
  const [editingVenue, setEditingVenue] = React.useState<VenueRow | null>(null);

  const [name, setName] = React.useState("");
  const [mapsUrl, setMapsUrl] = React.useState("");
  const [notes, setNotes] = React.useState("");
  const [saving, setSaving] = React.useState(false);

  const [busyVenueId, setBusyVenueId] = React.useState<string | null>(null);

  const openCreate = () => {
    setEditingVenue(null);
    setName("");
    setMapsUrl("");
    setNotes("");
    setSheetOpen(true);
  };

  const openEdit = (venue: VenueRow) => {
    setEditingVenue(venue);
    setName(venue.name);
    setMapsUrl(venue.maps_url ?? "");
    setNotes(venue.notes ?? "");
    setSheetOpen(true);
  };

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setSaving(true);
    const res = await upsertVenueAction({
      id: editingVenue?.id,
      name,
      maps_url: mapsUrl,
      notes,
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

  const handleSetDefault = async (venueId: string) => {
    const next = defaultVenueId === venueId ? null : venueId;
    setBusyVenueId(venueId);
    const res = await setDefaultVenueAction(next);
    setBusyVenueId(null);

    if (!res.ok) {
      toast.error(res.error);
      return;
    }

    toast.success(res.message);
    router.refresh();
  };

  const handleDelete = async (venue: VenueRow) => {
    setBusyVenueId(venue.id);
    const res = await deleteVenueAction(venue.id);
    setBusyVenueId(null);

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
            <h2 className="text-base font-semibold text-ink">
              Kayıtlı Halı Sahalar
            </h2>
            <p className="text-xs text-ink-secondary mt-0.5">
              Maç açarken hızlı seçim ve harita bağlantısı için sahaları kaydet.
            </p>
          </div>
          <Button type="button" size="sm" onClick={openCreate}>
            <Plus className="h-4 w-4" aria-hidden="true" />
            <span>Yeni Saha</span>
          </Button>
        </div>

        {venues.length === 0 ? (
          <div className="pt-5">
            <EmptyState
              borderless
              icon={<MapPin className="h-5 w-5" />}
              title="Henüz kayıtlı saha yok"
              description="Sık oynadığınız halı sahaları ve Google Haritalar bağlantılarını ekleyerek tek dokunuşla maç aç."
              action={
                <Button type="button" size="sm" onClick={openCreate}>
                  İlk Sahayı Ekle
                </Button>
              }
            />
          </div>
        ) : (
          <ul className="divide-y divide-hairline">
            {venues.map((venue) => {
              const isDefault = venue.id === defaultVenueId;
              const isBusy = busyVenueId === venue.id;

              return (
                <li
                  key={venue.id}
                  className="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between"
                >
                  <div className="min-w-0 space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <p className="text-sm font-semibold text-ink">
                        {venue.name}
                      </p>
                      {isDefault && (
                        <Badge variant="accent" size="sm">
                          Varsayılan
                        </Badge>
                      )}
                    </div>
                    {venue.notes && (
                      <p className="text-xs leading-relaxed text-ink-secondary">
                        {venue.notes}
                      </p>
                    )}
                    {venue.maps_url && (
                      <a
                        href={venue.maps_url}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="inline-flex items-center gap-1 text-xs font-medium text-accent hover:underline"
                      >
                        <span>Haritada Aç</span>
                        <ExternalLink className="h-3 w-3" aria-hidden="true" />
                      </a>
                    )}
                  </div>

                  <div className="flex flex-wrap items-center gap-2 shrink-0">
                    <Button
                      type="button"
                      size="sm"
                      variant={isDefault ? "ghost" : "secondary"}
                      loading={isBusy}
                      onClick={() => handleSetDefault(venue.id)}
                    >
                      <Star
                        className="h-3.5 w-3.5"
                        aria-hidden="true"
                      />
                      <span>
                        {isDefault ? "Varsayılandan Kaldır" : "Varsayılan Yap"}
                      </span>
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      aria-label={`${venue.name} düzenle`}
                      disabled={isBusy}
                      onClick={() => openEdit(venue)}
                    >
                      <Pencil className="h-4 w-4" aria-hidden="true" />
                    </Button>
                    <Button
                      type="button"
                      size="icon"
                      variant="ghost"
                      aria-label={`${venue.name} sil`}
                      disabled={isBusy}
                      onClick={() => handleDelete(venue)}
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
        title={editingVenue ? "Sahayı Düzenle" : "Yeni Halı Saha Ekle"}
        description="Saha adı, konum bağlantısı ve otopark/krampon gibi kısa notları gir."
      >
        <form onSubmit={handleSubmit} className="space-y-4">
          <Input
            label="Saha Adı"
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Örn. Kalamış Spor Tesisleri (Saha 2)"
            required
            disabled={saving}
          />
          <Input
            label="Google Haritalar Bağlantısı (isteğe bağlı)"
            type="url"
            value={mapsUrl}
            onChange={(e) => setMapsUrl(e.target.value)}
            placeholder="https://maps.google.com/..."
            autoCapitalize="none"
            autoCorrect="off"
            disabled={saving}
          />
          <Textarea
            label="Notlar (isteğe bağlı)"
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            placeholder="Kapalı saha, otopark ücretsiz, çivili krampon yasak..."
            disabled={saving}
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
              {editingVenue ? "Güncelle" : "Sahayı Kaydet"}
            </Button>
          </div>
        </form>
      </Sheet>
    </div>
  );
}
