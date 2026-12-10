"use client";

import * as React from "react";
import {
  AlertCircle,
  Bell,
  BellOff,
  BellRing,
  ChevronDown,
  ChevronUp,
  PlusSquare,
  Send,
  Share,
  Smartphone,
  X,
} from "lucide-react";
import { toast } from "sonner";
import { Badge, Button, Switch } from "@/components/ui";
import type { PushPreferences } from "@/lib/supabase/database.types";
import { cn } from "@/lib/utils";

type PushStatus =
  | "loading"
  | "ios_browser"
  | "unsupported"
  | "denied"
  | "unconfigured"
  | "prompt"
  | "subscribed";

const DEFAULT_PREFS: PushPreferences = {
  new_match: true,
  waitlist_promoted: true,
  teams_ready: true,
  voting_open: true,
  match_reminder: true,
};

const PREFERENCE_ITEMS: ReadonlyArray<{
  key: keyof PushPreferences;
  label: string;
  description: string;
}> = [
  {
    key: "new_match",
    label: "Yeni Maç Açıldığında",
    description: "Haftalık yeni maç kaydı açıldığında anında bildirim al.",
  },
  {
    key: "waitlist_promoted",
    label: "Yedekten Asile Yükselince",
    description: "Bir oyuncu iptal edip asil kadroya geçtiğinde haber al.",
  },
  {
    key: "teams_ready",
    label: "Takımlar Yayınlandığında",
    description: "Dengeli takımlar ve saha dizilişi paylaşıldığında gör.",
  },
  {
    key: "voting_open",
    label: "Maç Sonu Oylaması",
    description: "Skor girilip MVP ve puanlama açıldığında hatırlatma al.",
  },
  {
    key: "match_reminder",
    label: "Maç Hatırlatması",
    description: "Başlama saatine yaklaşırken kısa hatırlatma al.",
  },
];

const COMPACT_DISMISS_KEY = "abonman-push-banner-dismissed";

function urlBase64ToUint8Array(base64String: string): Uint8Array<ArrayBuffer> {
  const padding = "=".repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/");
  const rawData = window.atob(base64);
  const buffer = new ArrayBuffer(rawData.length);
  const outputArray = new Uint8Array(buffer);
  for (let i = 0; i < rawData.length; ++i) {
    outputArray[i] = rawData.charCodeAt(i);
  }
  return outputArray;
}

function detectIosNonStandalone(): boolean {
  if (typeof window === "undefined" || typeof navigator === "undefined") {
    return false;
  }
  const ua = navigator.userAgent || "";
  const isIos =
    /iPad|iPhone|iPod/.test(ua) ||
    (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  if (!isIos) return false;

  const isStandalone =
    window.matchMedia?.("(display-mode: standalone)").matches ||
    Boolean((navigator as Navigator & { standalone?: boolean }).standalone);

  return !isStandalone;
}

export function PushSetupBanner(props: { compact?: boolean }) {
  const { compact = false } = props;

  const [status, setStatus] = React.useState<PushStatus>("loading");
  const [vapidPublicKey, setVapidPublicKey] = React.useState<string | null>(
    process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY ?? null
  );
  const [preferences, setPreferences] =
    React.useState<PushPreferences>(DEFAULT_PREFS);
  const [currentEndpoint, setCurrentEndpoint] = React.useState<string | null>(
    null
  );
  const [busy, setBusy] = React.useState(false);
  const [testing, setTesting] = React.useState(false);
  const [savingPrefKey, setSavingPrefKey] = React.useState<
    keyof PushPreferences | null
  >(null);
  const [iosGuideExpanded, setIosGuideExpanded] = React.useState(!compact);
  const [dismissed, setDismissed] = React.useState(false);

  React.useEffect(() => {
    let active = true;

    if (compact) {
      try {
        if (window.sessionStorage.getItem(COMPACT_DISMISS_KEY) === "1") {
          setDismissed(true);
        }
      } catch {
        // Ignore storage errors in private browsing
      }
    }

    async function inspectState() {
      if (detectIosNonStandalone()) {
        if (active) setStatus("ios_browser");
        return;
      }

      const supported =
        typeof window !== "undefined" &&
        "serviceWorker" in navigator &&
        "PushManager" in window &&
        "Notification" in window;

      if (!supported) {
        if (active) setStatus("unsupported");
        return;
      }

      if (Notification.permission === "denied") {
        if (active) setStatus("denied");
        return;
      }

      try {
        let localEndpoint: string | null = null;
        const reg = await navigator.serviceWorker.getRegistration("/sw.js");
        if (reg) {
          const existingSub = await reg.pushManager.getSubscription();
          localEndpoint = existingSub?.endpoint ?? null;
        }

        const query = localEndpoint
          ? `?endpoint=${encodeURIComponent(localEndpoint)}`
          : "";
        const res = await fetch(`/api/push/subscribe${query}`, {
          method: "GET",
          credentials: "same-origin",
        });

        if (!active) return;

        if (!res.ok) {
          setStatus(localEndpoint ? "subscribed" : "prompt");
          setCurrentEndpoint(localEndpoint);
          return;
        }

        const data = (await res.json()) as {
          configured?: boolean;
          vapidPublicKey?: string | null;
          subscribed?: boolean;
          preferences?: PushPreferences;
        };

        if (data.vapidPublicKey) {
          setVapidPublicKey(data.vapidPublicKey);
        }
        if (data.preferences) {
          setPreferences(data.preferences);
        }

        if (data.configured === false) {
          setStatus("unconfigured");
          return;
        }

        if (localEndpoint && data.subscribed) {
          setCurrentEndpoint(localEndpoint);
          setStatus("subscribed");
          return;
        }

        // If browser already holds a valid subscription but server lost it, show prompt so 1 tap re-syncs cleanly
        setCurrentEndpoint(localEndpoint);
        setStatus("prompt");
      } catch {
        if (active) {
          setStatus("prompt");
        }
      }
    }

    void inspectState();

    return () => {
      active = false;
    };
  }, [compact]);

  const handleDismissCompact = () => {
    setDismissed(true);
    try {
      window.sessionStorage.setItem(COMPACT_DISMISS_KEY, "1");
    } catch {
      // ignore
    }
  };

  const handleEnablePush = async () => {
    if (busy) return;
    setBusy(true);
    try {
      const publicKey =
        vapidPublicKey?.trim() ||
        process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY?.trim();

      if (!publicKey || publicKey.startsWith("your-")) {
        toast.error("Sunucuda bildirim anahtarı henüz tanımlanmadı.");
        setStatus("unconfigured");
        return;
      }

      const permission =
        Notification.permission === "granted"
          ? "granted"
          : await Notification.requestPermission();

      if (permission === "denied") {
        setStatus("denied");
        toast.error(
          "Bildirim izni reddedildi. Tarayıcı ayarlarından izin verebilirsin."
        );
        return;
      }

      if (permission !== "granted") {
        toast.info("Bildirim izni onaylanmadı.");
        return;
      }

      await navigator.serviceWorker.register("/sw.js", { scope: "/" });
      const registration = await navigator.serviceWorker.ready;

      let subscription = await registration.pushManager.getSubscription();
      if (!subscription) {
        subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: urlBase64ToUint8Array(publicKey),
        });
      }

      const serialized = subscription.toJSON();
      const endpoint = serialized.endpoint;
      const p256dh = serialized.keys?.p256dh;
      const auth = serialized.keys?.auth;

      if (!endpoint || !p256dh || !auth) {
        throw new Error("Tarayıcı abonelik anahtarları oluşturulamadı.");
      }

      const res = await fetch("/api/push/subscribe", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
        body: JSON.stringify({
          endpoint,
          keys: { p256dh, auth },
          preferences,
        }),
      });

      const payload = (await res.json().catch(() => ({}))) as {
        error?: string;
        preferences?: PushPreferences;
      };

      if (!res.ok) {
        throw new Error(payload.error || "Bildirim aboneliği kaydedilemedi.");
      }

      setCurrentEndpoint(endpoint);
      if (payload.preferences) {
        setPreferences(payload.preferences);
      }
      setStatus("subscribed");
      toast.success("Bildirimler açıldı! Maç gelişmelerini anında alacaksın.");
    } catch (error) {
      toast.error(
        error instanceof Error
          ? error.message
          : "Bildirimler etkinleştirilemedi."
      );
    } finally {
      setBusy(false);
    }
  };

  const handleDisablePush = async () => {
    if (busy) return;
    setBusy(true);
    try {
      let endpoint = currentEndpoint;
      const reg = await navigator.serviceWorker.getRegistration("/sw.js");
      if (reg) {
        const sub = await reg.pushManager.getSubscription();
        if (sub) {
          endpoint = sub.endpoint;
          await sub.unsubscribe();
        }
      }

      const res = await fetch("/api/push/subscribe", {
        method: "DELETE",
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
        body: JSON.stringify(endpoint ? { endpoint } : {}),
      });

      if (!res.ok) {
        const data = (await res.json().catch(() => ({}))) as { error?: string };
        throw new Error(data.error || "Bildirim aboneliği kapatılamadı.");
      }

      setCurrentEndpoint(null);
      setStatus("prompt");
      toast.success("Bu cihazdaki bildirimler kapatıldı.");
    } catch (error) {
      toast.error(
        error instanceof Error ? error.message : "Bildirimler kapatılamadı."
      );
    } finally {
      setBusy(false);
    }
  };

  const handleTogglePreference = async (
    key: keyof PushPreferences,
    checked: boolean
  ) => {
    const previous = preferences;
    const next = { ...preferences, [key]: checked };
    setPreferences(next);
    setSavingPrefKey(key);

    try {
      const res = await fetch("/api/push/subscribe", {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
        body: JSON.stringify({
          endpoint: currentEndpoint ?? undefined,
          preferences: { [key]: checked },
        }),
      });

      const data = (await res.json().catch(() => ({}))) as {
        error?: string;
        preferences?: PushPreferences;
      };

      if (!res.ok) {
        throw new Error(data.error || "Tercih güncellenemedi.");
      }

      if (data.preferences) {
        setPreferences(data.preferences);
      }
    } catch (error) {
      setPreferences(previous);
      toast.error(
        error instanceof Error ? error.message : "Bildirim tercihi kaydedilemedi."
      );
    } finally {
      setSavingPrefKey(null);
    }
  };

  const handleTestNotification = async () => {
    if (testing) return;
    setTesting(true);
    try {
      const res = await fetch("/api/push/notify", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
        body: JSON.stringify({ testSelf: true }),
      });

      const data = (await res.json().catch(() => ({}))) as {
        error?: string;
        sent?: number;
      };

      if (!res.ok) {
        throw new Error(data.error || "Test bildirimi gönderilemedi.");
      }

      toast.success("Test bildirimi gönderildi.");
    } catch (error) {
      toast.error(
        error instanceof Error
          ? error.message
          : "Test bildirimi gönderilemedi."
      );
    } finally {
      setTesting(false);
    }
  };

  // In compact mode (Matchday Hub), hide when loading, dismissed, already subscribed, unsupported, denied, or unconfigured
  if (compact) {
    if (
      dismissed ||
      status === "loading" ||
      status === "subscribed" ||
      status === "unsupported" ||
      status === "denied" ||
      status === "unconfigured"
    ) {
      return null;
    }
  }

  if (status === "loading") {
    return (
      <div className="rounded-card border border-hairline bg-surface p-4">
        <div className="flex items-center gap-3">
          <span className="skeleton-pulse h-9 w-9 rounded-control shrink-0" />
          <div className="flex-1 space-y-1.5">
            <span className="skeleton-pulse block h-4 w-40 rounded" />
            <span className="skeleton-pulse block h-3.5 w-56 rounded" />
          </div>
        </div>
      </div>
    );
  }

  if (status === "ios_browser") {
    return (
      <section
        aria-label="iPhone bildirim kurulumu"
        className={cn(
          "rounded-card border border-hairline bg-surface",
          compact ? "p-3.5" : "p-5"
        )}
      >
        <div className="flex items-start justify-between gap-3">
          <div className="flex min-w-0 items-start gap-3">
            <div className="mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-control border border-hairline bg-surface-2 text-accent">
              <Smartphone className="h-4.5 w-4.5" aria-hidden="true" />
            </div>
            <div className="min-w-0">
              <h3 className="text-[15px] font-semibold leading-snug text-ink">
                iPhone&apos;da Bildirim Almak İçin
              </h3>
              <p className="mt-0.5 text-xs leading-relaxed text-ink-secondary">
                iOS Safari bildirimleri yalnızca Ana Ekrana eklenen uygulamada
                çalışır.
              </p>
            </div>
          </div>

          <div className="flex items-center gap-1 shrink-0">
            {compact && (
              <>
                <button
                  type="button"
                  onClick={() => setIosGuideExpanded((prev) => !prev)}
                  aria-expanded={iosGuideExpanded}
                  aria-label={
                    iosGuideExpanded ? "Adımları gizle" : "Adımları göster"
                  }
                  className="pressable flex h-8 w-8 items-center justify-center rounded-control text-ink-secondary hover:bg-surface-2 hover:text-ink"
                >
                  {iosGuideExpanded ? (
                    <ChevronUp className="h-4 w-4" aria-hidden="true" />
                  ) : (
                    <ChevronDown className="h-4 w-4" aria-hidden="true" />
                  )}
                </button>
                <button
                  type="button"
                  onClick={handleDismissCompact}
                  aria-label="Kapat"
                  className="pressable flex h-8 w-8 items-center justify-center rounded-control text-ink-muted hover:bg-surface-2 hover:text-ink"
                >
                  <X className="h-4 w-4" aria-hidden="true" />
                </button>
              </>
            )}
          </div>
        </div>

        {iosGuideExpanded && (
          <ol className="mt-3.5 space-y-2.5 border-t border-hairline pt-3.5 text-sm text-ink-secondary">
            <li className="flex items-center gap-3">
              <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-surface-2 text-xs font-semibold tabular-nums text-ink">
                1
              </span>
              <span className="flex flex-wrap items-center gap-1.5 leading-snug">
                <span>Safari alt çubuğundaki</span>
                <span className="inline-flex items-center gap-1 rounded-[7px] border border-hairline bg-surface-2 px-1.5 py-0.5 text-xs font-medium text-ink">
                  <Share className="h-3.5 w-3.5 text-accent" aria-hidden="true" />
                  Paylaş
                </span>
                <span>simgesine dokun.</span>
              </span>
            </li>
            <li className="flex items-center gap-3">
              <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-surface-2 text-xs font-semibold tabular-nums text-ink">
                2
              </span>
              <span className="flex flex-wrap items-center gap-1.5 leading-snug">
                <span>Menüden</span>
                <span className="inline-flex items-center gap-1 rounded-[7px] border border-hairline bg-surface-2 px-1.5 py-0.5 text-xs font-medium text-ink">
                  <PlusSquare
                    className="h-3.5 w-3.5 text-accent"
                    aria-hidden="true"
                  />
                  Ana Ekrana Ekle
                </span>
                <span>seçeneğine dokun.</span>
              </span>
            </li>
            <li className="flex items-center gap-3">
              <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-surface-2 text-xs font-semibold tabular-nums text-ink">
                3
              </span>
              <span className="leading-snug">
                Abonman&apos;ı Ana Ekrandan açıp{" "}
                <strong className="font-medium text-ink">
                  Bildirimleri Aç
                </strong>{" "}
                düğmesine dokun.
              </span>
            </li>
          </ol>
        )}
      </section>
    );
  }

  if (status === "unsupported") {
    return (
      <section className="rounded-card border border-hairline bg-surface p-5">
        <div className="flex items-start gap-3">
          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-control border border-hairline bg-surface-2 text-ink-muted">
            <BellOff className="h-4.5 w-4.5" aria-hidden="true" />
          </div>
          <div className="min-w-0">
            <h3 className="text-[15px] font-semibold text-ink">
              Anlık Bildirimler Desteklenmiyor
            </h3>
            <p className="mt-1 text-sm leading-relaxed text-ink-secondary">
              Bu tarayıcı Web Push bildirimlerini desteklemiyor. Güncel Chrome,
              Edge, Firefox veya iOS 16.4+ Ana Ekran uygulaması kullanabilirsin.
            </p>
          </div>
        </div>
      </section>
    );
  }

  if (status === "denied") {
    return (
      <section className="rounded-card border border-hairline bg-surface p-5">
        <div className="flex items-start gap-3">
          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-control border border-danger-border bg-danger-subtle text-danger">
            <AlertCircle className="h-4.5 w-4.5" aria-hidden="true" />
          </div>
          <div className="min-w-0">
            <h3 className="text-[15px] font-semibold text-ink">
              Bildirim İzni Engellendi
            </h3>
            <p className="mt-1 text-sm leading-relaxed text-ink-secondary">
              Tarayıcı ayarlarından Abonman bildirimleri kapatılmış görünüyor.
              Site ayarlarından bildirim iznini açtıktan sonra sayfayı yenile.
            </p>
          </div>
        </div>
      </section>
    );
  }

  if (status === "unconfigured") {
    return (
      <section className="rounded-card border border-hairline bg-surface p-5">
        <div className="flex items-start gap-3">
          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-control border border-hairline bg-surface-2 text-ink-muted">
            <Bell className="h-4.5 w-4.5" aria-hidden="true" />
          </div>
          <div className="min-w-0">
            <h3 className="text-[15px] font-semibold text-ink">
              Bildirim Servisi Hazırlanıyor
            </h3>
            <p className="mt-1 text-sm leading-relaxed text-ink-secondary">
              Sunucu bildirim anahtarları henüz yapılandırılmadı. Yönetici
              yapılandırmayı tamamladığında tek dokunuşla açabilirsin.
            </p>
          </div>
        </div>
      </section>
    );
  }

  if (status === "prompt") {
    if (compact) {
      return (
        <section
          aria-label="Bildirim kurulumu"
          className="flex flex-wrap items-center justify-between gap-3 rounded-card border border-hairline bg-surface px-4 py-3"
        >
          <div className="flex min-w-0 flex-1 items-center gap-3">
            <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-control border border-accent-border bg-accent-subtle text-accent">
              <Bell className="h-4.5 w-4.5" aria-hidden="true" />
            </div>
            <div className="min-w-0">
              <p className="text-sm font-semibold leading-snug text-ink">
                Yedek sırası ve yeni maç bildirimlerini aç
              </p>
              <p className="text-xs text-ink-secondary">
                Asil kadroya yükseldiğinde veya takımlar açıklandığında anında
                haber al.
              </p>
            </div>
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            <Button
              size="sm"
              variant="primary"
              loading={busy}
              loadingText="Açılıyor..."
              onClick={handleEnablePush}
            >
              <BellRing className="h-3.5 w-3.5" aria-hidden="true" />
              Bildirimleri Aç
            </Button>
            <button
              type="button"
              onClick={handleDismissCompact}
              aria-label="Bildirim önerisini kapat"
              className="pressable flex h-9 w-9 items-center justify-center rounded-control text-ink-muted hover:bg-surface-2 hover:text-ink"
            >
              <X className="h-4 w-4" aria-hidden="true" />
            </button>
          </div>
        </section>
      );
    }

    return (
      <section className="rounded-card border border-hairline bg-surface p-5">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex items-start gap-3">
            <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-control border border-accent-border bg-accent-subtle text-accent">
              <Bell className="h-5 w-5" aria-hidden="true" />
            </div>
            <div className="min-w-0">
              <h3 className="text-base font-semibold text-ink">
                Anlık Maç Bildirimleri
              </h3>
              <p className="mt-1 text-sm leading-relaxed text-ink-secondary">
                Yeni maç açılışı, yedekten asile yükselme, takım duyurusu ve
                maç sonu oylama hatırlatmalarını bu cihazda al.
              </p>
            </div>
          </div>
          <Button
            variant="primary"
            loading={busy}
            loadingText="Etkinleştiriliyor..."
            onClick={handleEnablePush}
            className="shrink-0"
          >
            <BellRing className="h-4 w-4" aria-hidden="true" />
            Bildirimleri Aç
          </Button>
        </div>
      </section>
    );
  }

  // Subscribed state (full management view on /profil)
  return (
    <section className="rounded-card border border-hairline bg-surface p-5">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex items-start gap-3">
          <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-control border border-success-border bg-success-subtle text-success">
            <BellRing className="h-5 w-5" aria-hidden="true" />
          </div>
          <div>
            <div className="flex items-center gap-2">
              <h3 className="text-base font-semibold text-ink">
                Anlık Bildirimler
              </h3>
              <Badge variant="success" size="sm" dot>
                Aktif
              </Badge>
            </div>
            <p className="mt-0.5 text-sm text-ink-secondary">
              Hangi maç gelişmelerinde bildirim almak istediğini seçebilirsin.
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Button
            size="sm"
            variant="secondary"
            loading={testing}
            loadingText="Gönderiliyor..."
            onClick={handleTestNotification}
          >
            <Send className="h-3.5 w-3.5" aria-hidden="true" />
            Test Gönder
          </Button>
          <Button
            size="sm"
            variant="ghost"
            loading={busy}
            loadingText="Kapatılıyor..."
            onClick={handleDisablePush}
            className="text-ink-secondary hover:text-danger"
          >
            <BellOff className="h-3.5 w-3.5" aria-hidden="true" />
            Kapat
          </Button>
        </div>
      </div>

      <div className="mt-4 divide-y divide-hairline border-t border-hairline pt-2">
        {PREFERENCE_ITEMS.map((item) => (
          <div key={item.key} className="py-2.5 first:pt-2 last:pb-0">
            <Switch
              checked={preferences[item.key]}
              disabled={savingPrefKey === item.key}
              onCheckedChange={(checked) =>
                void handleTogglePreference(item.key, checked)
              }
              label={item.label}
              description={item.description}
            />
          </div>
        ))}
      </div>
    </section>
  );
}
