import type { Metadata } from "next";
import Link from "next/link";
import { ArrowLeft } from "lucide-react";
import { AppShell, BrandMark } from "@/components/layout/AppShell";
import { ThemeToggle } from "@/components/ui";

export const metadata: Metadata = {
  title: "Kullanım Şartları",
  description:
    "Abonman özel halı saha grubu kullanım şartları: katılım sorumluluğu, saygılı değerlendirme ve grup yönetimi kuralları.",
};

export default function TermsOfServicePage() {
  return (
    <AppShell hideNav>
      <div className="mx-auto w-full max-w-3xl px-4 pb-16 sm:px-6">
        <header className="flex h-16 items-center justify-between border-b border-hairline">
          <Link href="/" className="flex items-center gap-2.5">
            <BrandMark />
            <span className="font-scoreboard text-2xl font-bold uppercase tracking-tight text-ink">
              Abonman
            </span>
          </Link>
          <div className="flex items-center gap-2.5">
            <Link
              href="/giris"
              className="pressable inline-flex h-9 items-center gap-1.5 rounded-control border border-hairline bg-surface-2 px-3 text-xs font-medium text-ink-secondary hover:border-strong hover:text-ink"
            >
              <ArrowLeft className="h-3.5 w-3.5" aria-hidden="true" />
              <span>Giriş</span>
            </Link>
            <ThemeToggle variant="icon" className="h-9 w-9" />
          </div>
        </header>

        <article className="mt-8 max-w-[68ch] space-y-8">
          <header className="space-y-2 border-b border-hairline pb-6">
            <h1 className="font-scoreboard text-4xl font-bold uppercase tracking-tight text-ink">
              Kullanım Şartları
            </h1>
            <p className="text-sm text-ink-muted tabular-nums">
              Son güncelleme: Nisan 2026
            </p>
            <p className="pt-2 text-[15px] leading-relaxed text-ink-secondary">
              Abonman&apos;a kayıt olarak veya davet bağlantısı üzerinden bir
              gruba katılarak aşağıdaki temel kullanım kurallarını kabul etmiş
              olursunuz.
            </p>
          </header>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              1. Hizmetin Amacı ve Kapsamı
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Abonman, yalnızca özel arkadaş gruplarının amatör halı saha
              maçlarını planlaması için ücretsiz olarak sunulan bir
              organizasyon aracıdır. Saha kiralama, ödeme tahsilatı, sigorta
              veya saha içi güvenlik sorumluluğu uygulamaya değil, maçı
              düzenleyen gruba ve katılımcılara aittir.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              2. Davet ve Hesap Güvenliği
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Gruba erişim yalnızca grup kurucusu veya yöneticilerinin
              paylaştığı davet bağlantısı ile mümkündür. Hesabınızı yalnızca
              kendi adınıza kullanmalı ve davet bağlantısını grup dışındaki
              kişilerle izinsiz paylaşmamalısınız.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              3. Maç Katılımı ve İptal Sorumluluğu
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Asil kadroya veya yedek sırasına katılımınız gerçek katılım
              niyetinizi yansıtmalıdır. Maça gelemeyeceğiniz kesinleştiğinde
              yedek sırasındaki oyuncuların zamanında bilgilendirilebilmesi
              için kaydınızı mümkün olan en erken saatte iptal etmeniz beklenir.
              Grup kurallarına göre son saatlerde yapılan iptaller istatistiklere
              son dakika iptali olarak yansıyabilir.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              4. Saygılı Oylama ve Adil Kullanım
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Maç sonu puanlamaları, MVP tercihleri ve oyuncu kartı özellik
              oyları spor centilmenliğine uygun biçimde kullanılmalıdır.
              Uygulamayı ticari amaçla kullanmak, bahis veya kumar
              organizasyonu yürütmek, otomatik botlarla kadro sırasını
              manipüle etmek veya sistem güvenliğini zorlamak kesinlikle
              yasaktır.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              5. Grup Yönetimi ve Değişiklikler
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Grup kurucusu ve yöneticileri; üye alımını kapatma, davet kodunu
              yenileme, kadro ve skor kayıtlarını düzeltme veya grup düzenini
              bozan hesapları gruptan çıkarma yetkisine sahiptir. Uygulama
              &ldquo;olduğu gibi&rdquo; sunulur; kesintisiz çalışma garantisi
              verilmez ve bu şartlar gerektiğinde güncellenebilir.
            </p>
          </section>

          <footer className="flex flex-wrap items-center justify-between gap-4 border-t border-hairline pt-6 text-xs text-ink-muted">
            <span>Abonman — Kapalı Grup Halı Saha Uygulaması</span>
            <div className="flex items-center gap-4">
              <Link
                href="/gizlilik"
                className="font-medium text-ink-secondary hover:text-ink underline"
              >
                Gizlilik Politikası
              </Link>
              <Link
                href="/"
                className="font-medium text-ink-secondary hover:text-ink underline"
              >
                Ana Sayfa
              </Link>
            </div>
          </footer>
        </article>
      </div>
    </AppShell>
  );
}
