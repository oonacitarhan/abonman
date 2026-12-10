import Link from "next/link";
import { Compass } from "lucide-react";
import { AppShell } from "@/components/layout/AppShell";
import { EmptyState } from "@/components/ui";

export default function NotFound() {
  return (
    <AppShell pageTitle="Sayfa Bulunamadı">
      <div className="py-10">
        <EmptyState
          icon={<Compass className="h-5 w-5" />}
          title="Aradığın sayfa bulunamadı"
          description="Bağlantı değişmiş veya maç kaldırılmış olabilir. Maçlar ekranına dönerek güncel kadroya ulaşabilirsin."
          action={
            <Link
              href="/"
              className="pressable inline-flex h-11 items-center justify-center rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
            >
              Maçlara Dön
            </Link>
          }
        />
      </div>
    </AppShell>
  );
}
