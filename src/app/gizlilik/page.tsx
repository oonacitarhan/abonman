import type { Metadata } from "next";
import Link from "next/link";
import { ArrowLeft } from "lucide-react";
import { AppShell, BrandMark } from "@/components/layout/AppShell";
import { ThemeToggle } from "@/components/ui";

export const metadata: Metadata = {
  title: "Gizlilik Politikası",
  description:
    "Abonman halı saha uygulamasının gizlilik politikası: hangi bilgilerin saklandığı, anonim oylama kuralları ve veri silme hakları.",
};

export default function PrivacyPolicyPage() {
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
              Gizlilik Politikası
            </h1>
            <p className="text-sm text-ink-muted tabular-nums">
              Son güncelleme: Nisan 2026
            </p>
            <p className="pt-2 text-[15px] leading-relaxed text-ink-secondary">
              Abonman, kapalı arkadaş gruplarının haftalık halı saha
              organizasyonunu (kadro, yedek sırası, dengeli takım kurma ve sezon
              istatistikleri) yürütmek için geliştirilmiş özel bir web
              uygulamasıdır. Verilerinizi yalnızca uygulamanın çalışması için
              gerektiği ölçüde işleriz.
            </p>
          </header>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              1. Hangi Bilgileri Saklıyoruz?
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Abonman yalnızca maç organizasyonu için doğrudan gerekli olan
              bilgileri tutar:
            </p>
            <ul className="list-disc space-y-2 pl-5 text-[15px] leading-relaxed text-ink-secondary">
              <li>
                <strong className="font-medium text-ink">Hesap ve profil bilgileri:</strong>{" "}
                Ad soyad, e-posta adresi, isteğe bağlı kullanıcı adı, profil
                fotoğrafı bağlantısı, forma numarası, tercih edilen mevki ve
                baskın ayak.
              </li>
              <li>
                <strong className="font-medium text-ink">Maç ve istatistik kayıtları:</strong>{" "}
                Asil kadro / yedek sırası katılım geçmişi, iptal veya katılım
                durumları, takım eşleşmeleri, gol ve asist kayıtları.
              </li>
              <li>
                <strong className="font-medium text-ink">Anonim değerlendirmeler:</strong>{" "}
                Maç sonu 1–10 oyuncu puanları, Maçın Oyuncusu (MVP) oyları ve
                oyuncu kartı özellik oyları.
              </li>
              <li>
                <strong className="font-medium text-ink">Bildirim abonelikleri (isteğe bağlı):</strong>{" "}
                Web Push bildirimlerini kendi onayınızla açarsanız tarayıcı
                bildirim uç noktası ve bildirim tercihleriniz.
              </li>
            </ul>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              2. Google ile Giriş (OAuth)
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Google hesabınızla giriş yapmayı seçtiğinizde yalnızca temel kimlik
              bilgileriniz (ad, e-posta adresi ve profil fotoğrafı bağlantısı)
              oturum açma ve profilinizi oluşturma amacıyla alınır. Google Drive,
              kişiler, takvim veya başka hiçbir Google verisine erişilmez.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              3. Grup İçi Görünürlük ve Anonim Oylamalar
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Profil adınız, mevkiniz, maç katılım durumunuz ve sezon
              istatistikleriniz yalnızca üyesi olduğunuz kapalı grup içindeki
              diğer oyuncular tarafından görülür. Maç sonu puanları, MVP oyları ve
              oyuncu kartı özellik oyları veritabanı güvenlik kurallarıyla
              anonim tutulur; hiçbir oyuncu kimin kendisine kaç puan verdiğini
              göremez, yalnızca toplu ortalamalar paylaşılır.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              4. Reklam, İzleme ve Üçüncü Taraf Paylaşımı Yoktur
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Abonman reklam göstermez, üçüncü taraf takip çerezleri kullanmaz
              ve kullanıcı verilerini hiçbir koşulda satmaz veya pazarlama
              amacıyla paylaşmaz. Oturum çerezleri yalnızca giriş durumunuzu
              korumak için kullanılır. Veriler Avrupa bölgesi (Frankfurt)
              üzerinde barındırılan Supabase ve Vercel altyapılarında şifreli
              bağlantı (HTTPS) üzerinden saklanır.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-lg font-semibold text-ink">
              5. Veri Güncelleme ve Hesap Silme
            </h2>
            <p className="text-[15px] leading-relaxed text-ink-secondary">
              Profil bilgilerinizi ve bildirim tercihlerinizi istediğiniz zaman
              uygulama içindeki{" "}
              <Link href="/profil" className="font-medium text-accent underline">
                Profil
              </Link>{" "}
              ekranından güncelleyebilir veya bildirim iznini kaldırabilirsiniz.
              Hesabınızın ve ilişkili kişisel verilerinizin tamamen silinmesini
              isterseniz grup kurucusuyla iletişime geçmeniz yeterlidir; talebiniz
              en kısa sürede yerine getirilir.
            </p>
          </section>

          <footer className="flex flex-wrap items-center justify-between gap-4 border-t border-hairline pt-6 text-xs text-ink-muted">
            <span>Abonman — Kapalı Grup Halı Saha Uygulaması</span>
            <div className="flex items-center gap-4">
              <Link
                href="/kullanim-sartlari"
                className="font-medium text-ink-secondary hover:text-ink underline"
              >
                Kullanım Şartları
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
