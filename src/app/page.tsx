import Link from "next/link";
import { CalendarDays, ArrowRight, ShieldCheck, Users } from "lucide-react";
import { AppShell } from "@/components/layout/AppShell";
import { Badge, EmptyState } from "@/components/ui";

export default function HomePage() {
  return (
    <AppShell pageTitle="Maçlar">
      <div className="space-y-6">
        <section className="rounded-card border border-hairline bg-surface p-6">
          <div className="flex flex-wrap items-start justify-between gap-4">
            <div className="space-y-1.5">
              <h1 className="font-scoreboard text-3xl font-bold uppercase tracking-tight text-ink sm:text-4xl">
                Haftalık Kadro Hazır
              </h1>
              <p className="max-w-[58ch] text-sm leading-relaxed text-ink-secondary">
                Asil kadro, otomatik yedek sırası, dengeli takım kurma ve maç
                sonu oylamaları tek ekranda.
              </p>
            </div>
            <Badge variant="accent" dot>
              7v7 Varsayılan
            </Badge>
          </div>

          <div className="mt-6 flex flex-wrap items-center gap-3">
            <Link
              href="/giris"
              className="pressable inline-flex h-11 items-center justify-center gap-2 rounded-control bg-accent px-5 text-[15px] font-semibold text-accent-ink hover:bg-accent-hover"
            >
              <span>Giriş Yap</span>
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
            <Link
              href="/kayit"
              className="pressable inline-flex h-11 items-center justify-center gap-2 rounded-control border border-hairline bg-surface-2 px-4 text-[15px] font-medium text-ink hover:border-strong hover:bg-surface-3"
            >
              <span>Gruba Katıl</span>
            </Link>
          </div>

          <dl className="mt-6 grid grid-cols-1 gap-4 border-t border-hairline pt-5 sm:grid-cols-3">
            <div className="flex items-start gap-3">
              <CalendarDays
                className="mt-0.5 h-4 w-4 shrink-0 text-accent"
                aria-hidden="true"
              />
              <div>
                <dt className="text-sm font-medium text-ink">
                  Anlık Yedek Sırası
                </dt>
                <dd className="mt-0.5 text-xs leading-relaxed text-ink-secondary">
                  İptal geldiğinde Yedek #1 otomatik asil kadroya geçer.
                </dd>
              </div>
            </div>
            <div className="flex items-start gap-3">
              <Users
                className="mt-0.5 h-4 w-4 shrink-0 text-accent"
                aria-hidden="true"
              />
              <div>
                <dt className="text-sm font-medium text-ink">
                  Dengeli Takım ve 2D Saha
                </dt>
                <dd className="mt-0.5 text-xs leading-relaxed text-ink-secondary">
                  Mevki ve oyuncu kartlarına göre tek dokunuşla adil eşleşme.
                </dd>
              </div>
            </div>
            <div className="flex items-start gap-3">
              <ShieldCheck
                className="mt-0.5 h-4 w-4 shrink-0 text-accent"
                aria-hidden="true"
              />
              <div>
                <dt className="text-sm font-medium text-ink">
                  Sezon ve Uyum İstatistikleri
                </dt>
                <dd className="mt-0.5 text-xs leading-relaxed text-ink-secondary">
                  Gol, asist, gizli MVP oylaması ve en iyi ikili tablosu.
                </dd>
              </div>
            </div>
          </dl>
        </section>

        <EmptyState
          icon={<CalendarDays className="h-5 w-5" />}
          title="Henüz açık maç yok"
          description="Giriş yaptıktan sonra yaklaşan haftanın kadrosuna tek dokunuşla katılabilir veya yönetici olarak yeni maç açabilirsin."
        />
      </div>
    </AppShell>
  );
}
