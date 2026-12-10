import { ImageResponse } from "next/og";
import { createClient } from "@supabase/supabase-js";
import type {
  Database,
  MatchOgPreview,
  MatchStatus,
} from "@/lib/supabase/database.types";

export const runtime = "nodejs";
export const alt = "Abonman Maç Önizlemesi";
export const size = {
  width: 1200,
  height: 630,
};
export const contentType = "image/png";

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const STATUS_META: Record<
  MatchStatus,
  { label: string; color: string; bg: string; border: string }
> = {
  open: {
    label: "KAYIT AÇIK",
    color: "#B8F838",
    bg: "rgba(184, 248, 56, 0.14)",
    border: "rgba(184, 248, 56, 0.38)",
  },
  scheduled: {
    label: "PLANLANDI",
    color: "#56B4E9",
    bg: "rgba(86, 180, 233, 0.14)",
    border: "rgba(86, 180, 233, 0.36)",
  },
  locked: {
    label: "KADRO KİLİTLİ",
    color: "#F5A623",
    bg: "rgba(245, 166, 35, 0.14)",
    border: "rgba(245, 166, 35, 0.36)",
  },
  teams_ready: {
    label: "TAKIMLAR HAZIR",
    color: "#34D399",
    bg: "rgba(52, 211, 153, 0.14)",
    border: "rgba(52, 211, 153, 0.36)",
  },
  completed: {
    label: "TAMAMLANDI",
    color: "#B8F838",
    bg: "rgba(184, 248, 56, 0.14)",
    border: "rgba(184, 248, 56, 0.38)",
  },
  cancelled: {
    label: "İPTAL EDİLDİ",
    color: "#F05252",
    bg: "rgba(240, 82, 82, 0.14)",
    border: "rgba(240, 82, 82, 0.36)",
  },
};

function formatKickoffTurkish(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  try {
    const dayPart = new Intl.DateTimeFormat("tr-TR", {
      day: "numeric",
      month: "long",
      weekday: "long",
      timeZone: "Europe/Istanbul",
    }).format(date);
    const timePart = new Intl.DateTimeFormat("tr-TR", {
      hour: "2-digit",
      minute: "2-digit",
      hour12: false,
      timeZone: "Europe/Istanbul",
    }).format(date);
    return `${dayPart} · ${timePart}`;
  } catch {
    return date.toISOString().slice(0, 16).replace("T", " · ");
  }
}

async function fetchMatchPreview(id: string): Promise<MatchOgPreview | null> {
  if (!UUID_REGEX.test(id)) return null;

  const url = process.env.NEXT_PUBLIC_SUPABASE_URL?.trim();
  const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY?.trim();

  if (
    !url ||
    !anonKey ||
    url.includes("your-project-ref") ||
    anonKey.startsWith("your-")
  ) {
    return null;
  }

  try {
    const supabase = createClient<Database>(url, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data, error } = await supabase.rpc("rpc_get_match_og_preview", {
      p_match_id: id,
    });

    if (error || !data) return null;
    return data as unknown as MatchOgPreview;
  } catch {
    return null;
  }
}

function BrandSvg() {
  return (
    <svg width="56" height="56" viewBox="0 0 36 36" fill="none">
      <rect
        width="36"
        height="36"
        rx="9"
        fill="#19231E"
        stroke="rgba(232,245,237,0.22)"
        strokeWidth="1"
      />
      <line
        x1="6"
        y1="18"
        x2="30"
        y2="18"
        stroke="rgba(232,245,237,0.22)"
        strokeWidth="1.2"
      />
      <circle
        cx="18"
        cy="18"
        r="5.5"
        stroke="rgba(232,245,237,0.22)"
        strokeWidth="1.2"
      />
      <path
        d="M11.8 26.5L17 9.8H19L24.2 26.5H21.1L20 22.8H16L14.9 26.5H11.8ZM16.7 20.1H19.3L18 15.4L16.7 20.1Z"
        fill="#B8F838"
      />
      <circle cx="18" cy="7.3" r="1.3" fill="#F2F6F3" />
    </svg>
  );
}

export default async function Image({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const preview = await fetchMatchPreview(id);

  // Graceful fallback card if Supabase env is not configured or match not found
  if (!preview) {
    return new ImageResponse(
      (
        <div
          style={{
            width: "100%",
            height: "100%",
            display: "flex",
            flexDirection: "column",
            justifyContent: "space-between",
            backgroundColor: "#0B0F0D",
            color: "#F2F6F3",
            padding: "56px 64px",
            fontFamily: "sans-serif",
            position: "relative",
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 20 }}>
            <BrandSvg />
            <div style={{ display: "flex", flexDirection: "column" }}>
              <span
                style={{
                  fontSize: 34,
                  fontWeight: 800,
                  letterSpacing: "0.06em",
                  color: "#F2F6F3",
                }}
              >
                ABONMAN
              </span>
              <span style={{ fontSize: 18, color: "#A4B5AC", marginTop: 2 }}>
                Halı Saha Kadrosu ve Maç Günü
              </span>
            </div>
          </div>

          <div style={{ display: "flex", flexDirection: "column", gap: 16 }}>
            <div
              style={{
                fontSize: 58,
                fontWeight: 800,
                lineHeight: 1.08,
                color: "#F2F6F3",
              }}
            >
              Maç Kadrosu ve Takımlar
            </div>
            <div style={{ fontSize: 26, color: "#A4B5AC" }}>
              Canlı kadro sırası, otomatik dengeli takımlar ve maç sonu
              oylaması.
            </div>
          </div>

          <div
            style={{
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              borderTop: "1px solid rgba(232,245,237,0.12)",
              paddingTop: 24,
            }}
          >
            <span style={{ fontSize: 22, color: "#B8F838", fontWeight: 700 }}>
              Haftalık Halı Saha
            </span>
            <span style={{ fontSize: 20, color: "#82968B" }}>
              Katılmak için bağlantıyı aç
            </span>
          </div>
        </div>
      ),
      { ...size }
    );
  }

  const statusMeta = STATUS_META[preview.status] ?? STATUS_META.open;
  const kickoffLine = formatKickoffTurkish(preview.kickoff_at);
  const hasFinalScore =
    preview.status === "completed" &&
    preview.score_a !== null &&
    preview.score_b !== null;

  const capacity = Math.max(2, preview.capacity || preview.players_per_side * 2);
  const fillPercent = Math.min(
    100,
    Math.round((preview.main_count / capacity) * 100)
  );
  const isFull = preview.main_count >= capacity;

  const showGroupSub =
    preview.group_name &&
    preview.group_name.trim().toLowerCase() !== "abonman";

  const winnerSide =
    hasFinalScore && preview.score_a !== preview.score_b
      ? (preview.score_a ?? 0) > (preview.score_b ?? 0)
        ? "A"
        : "B"
      : null;

  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          justifyContent: "space-between",
          backgroundColor: "#0B0F0D",
          color: "#F2F6F3",
          padding: "48px 56px",
          fontFamily: "sans-serif",
          position: "relative",
        }}
      >
        {/* Subtle geometric frame & center pitch line */}
        <svg
          width="1200"
          height="630"
          viewBox="0 0 1200 630"
          fill="none"
          style={{ position: "absolute", top: 0, left: 0 }}
        >
          <rect
            x="22"
            y="22"
            width="1156"
            height="586"
            rx="24"
            stroke="rgba(232,245,237,0.09)"
            strokeWidth="1.5"
          />
          <line
            x1="920"
            y1="22"
            x2="920"
            y2="608"
            stroke="rgba(232,245,237,0.045)"
            strokeWidth="1.5"
          />
          <circle
            cx="920"
            cy="315"
            r="116"
            stroke="rgba(232,245,237,0.045)"
            strokeWidth="1.5"
          />
        </svg>

        {/* Top Bar: ABONMAN + Group Name | Format + Status */}
        <div
          style={{
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            zIndex: 1,
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
            <BrandSvg />
            <div style={{ display: "flex", flexDirection: "column" }}>
              <span
                style={{
                  fontSize: 30,
                  fontWeight: 800,
                  letterSpacing: "0.06em",
                  color: "#F2F6F3",
                  lineHeight: 1,
                }}
              >
                ABONMAN
              </span>
              {showGroupSub && (
                <span
                  style={{
                    fontSize: 19,
                    color: "#A4B5AC",
                    marginTop: 5,
                    lineHeight: 1,
                  }}
                >
                  {preview.group_name}
                </span>
              )}
            </div>
          </div>

          <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                padding: "10px 20px",
                borderRadius: 9999,
                backgroundColor: "#19231E",
                border: "1px solid rgba(232,245,237,0.16)",
                fontSize: 22,
                fontWeight: 700,
                color: "#F2F6F3",
              }}
            >
              {preview.players_per_side}v{preview.players_per_side}
            </div>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: 8,
                padding: "10px 22px",
                borderRadius: 9999,
                backgroundColor: statusMeta.bg,
                border: `1px solid ${statusMeta.border}`,
                fontSize: 20,
                fontWeight: 700,
                color: statusMeta.color,
              }}
            >
              {statusMeta.label}
            </div>
          </div>
        </div>

        {/* Center Match Identity */}
        <div
          style={{
            display: "flex",
            flexDirection: "column",
            gap: 16,
            zIndex: 1,
            marginTop: 12,
          }}
        >
          <div
            style={{
              fontSize: 60,
              fontWeight: 800,
              lineHeight: 1.06,
              color: "#F2F6F3",
              letterSpacing: "-0.02em",
            }}
          >
            {preview.title}
          </div>

          <div
            style={{
              display: "flex",
              alignItems: "center",
              gap: 24,
              fontSize: 26,
              color: "#A4B5AC",
            }}
          >
            {kickoffLine && (
              <span style={{ color: "#F2F6F3", fontWeight: 600 }}>
                {kickoffLine}
              </span>
            )}
            {kickoffLine && preview.venue_name && (
              <span style={{ color: "#82968B" }}>·</span>
            )}
            {preview.venue_name && <span>{preview.venue_name}</span>}
          </div>
        </div>

        {/* Bottom Highlight Panel: Final Score OR Live Fill Bar */}
        {hasFinalScore ? (
          <div
            style={{
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              padding: "26px 34px",
              borderRadius: 18,
              backgroundColor: "#121916",
              border: "1px solid rgba(232,245,237,0.12)",
              zIndex: 1,
            }}
          >
            <div style={{ display: "flex", alignItems: "center", gap: 22 }}>
              <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
                <div
                  style={{
                    width: 18,
                    height: 18,
                    borderRadius: 9999,
                    backgroundColor: preview.team_a_color || "#F2F6F3",
                    border: "1px solid rgba(232,245,237,0.4)",
                  }}
                />
                <span
                  style={{
                    fontSize: 32,
                    fontWeight: 700,
                    color: winnerSide === "A" ? "#B8F838" : "#F2F6F3",
                  }}
                >
                  {preview.team_a_name}
                </span>
              </div>

              <div
                style={{
                  display: "flex",
                  alignItems: "center",
                  gap: 16,
                  fontSize: 64,
                  fontWeight: 800,
                  lineHeight: 1,
                  padding: "0 14px",
                }}
              >
                <span
                  style={{
                    color: winnerSide === "A" ? "#B8F838" : "#F2F6F3",
                  }}
                >
                  {preview.score_a}
                </span>
                <span style={{ color: "#82968B", fontSize: 40 }}>—</span>
                <span
                  style={{
                    color: winnerSide === "B" ? "#B8F838" : "#F2F6F3",
                  }}
                >
                  {preview.score_b}
                </span>
              </div>

              <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
                <span
                  style={{
                    fontSize: 32,
                    fontWeight: 700,
                    color: winnerSide === "B" ? "#B8F838" : "#F2F6F3",
                  }}
                >
                  {preview.team_b_name}
                </span>
                <div
                  style={{
                    width: 18,
                    height: 18,
                    borderRadius: 9999,
                    backgroundColor: preview.team_b_color || "#1C2420",
                    border: "1px solid rgba(232,245,237,0.4)",
                  }}
                />
              </div>
            </div>

            {preview.mvp_display_name && (
              <div
                style={{
                  display: "flex",
                  flexDirection: "column",
                  alignItems: "flex-end",
                  paddingLeft: 24,
                  borderLeft: "1px solid rgba(232,245,237,0.12)",
                }}
              >
                <span
                  style={{
                    fontSize: 16,
                    fontWeight: 700,
                    color: "#B8F838",
                    letterSpacing: "0.06em",
                  }}
                >
                  MAÇIN OYUNCUSU
                </span>
                <span
                  style={{
                    fontSize: 28,
                    fontWeight: 700,
                    color: "#F2F6F3",
                    marginTop: 4,
                  }}
                >
                  {preview.mvp_display_name}
                </span>
              </div>
            )}
          </div>
        ) : (
          <div
            style={{
              display: "flex",
              flexDirection: "column",
              gap: 18,
              padding: "26px 34px",
              borderRadius: 18,
              backgroundColor: "#121916",
              border: "1px solid rgba(232,245,237,0.12)",
              zIndex: 1,
            }}
          >
            <div
              style={{
                display: "flex",
                alignItems: "baseline",
                justifyContent: "space-between",
              }}
            >
              <div style={{ display: "flex", alignItems: "baseline", gap: 18 }}>
                <span
                  style={{
                    fontSize: 44,
                    fontWeight: 800,
                    color: isFull ? "#34D399" : "#B8F838",
                    lineHeight: 1,
                  }}
                >
                  {preview.main_count}/{capacity} ASİL
                </span>
                {preview.waitlist_count > 0 && (
                  <span
                    style={{
                      fontSize: 28,
                      fontWeight: 700,
                      color: "#F5A623",
                      lineHeight: 1,
                    }}
                  >
                    · {preview.waitlist_count} YEDEK
                  </span>
                )}
              </div>

              <span style={{ fontSize: 22, color: "#A4B5AC", fontWeight: 600 }}>
                {isFull
                  ? "Asil kadro dolu · Yedek açık"
                  : `${capacity - preview.main_count} kişilik yer var`}
              </span>
            </div>

            {/* Live Fill Progress Bar */}
            <div
              style={{
                width: "100%",
                height: 14,
                borderRadius: 9999,
                backgroundColor: "#19231E",
                overflow: "hidden",
                display: "flex",
              }}
            >
              <div
                style={{
                  width: `${fillPercent}%`,
                  height: "100%",
                  borderRadius: 9999,
                  backgroundColor: isFull ? "#34D399" : "#B8F838",
                }}
              />
            </div>
          </div>
        )}
      </div>
    ),
    { ...size }
  );
}
