"use client";

import * as React from "react";
import type {
  Database,
  MatchGoalWithNames,
  VotingPlayerBreakdown,
} from "@/lib/supabase/database.types";
import {
  formatMatchDate,
  formatMatchTime,
  getInitials,
  getPositionLabel,
} from "@/lib/utils";

type MatchRow = Database["public"]["Tables"]["matches"]["Row"];

export interface ShareableResultCardProps {
  match: MatchRow;
  goals: MatchGoalWithNames[];
  mvp: VotingPlayerBreakdown | null;
  venueName?: string | null;
  groupName?: string;
}

interface GroupedScorer {
  name: string;
  count: number;
  assists: string[];
}

function groupGoalsByScorer(goals: MatchGoalWithNames[]): GroupedScorer[] {
  const map = new Map<string, GroupedScorer>();
  for (const g of goals) {
    const existing = map.get(g.scorer_member_id);
    if (existing) {
      existing.count += 1;
      if (g.assist_name) existing.assists.push(g.assist_name);
    } else {
      map.set(g.scorer_member_id, {
        name: g.scorer_name,
        count: 1,
        assists: g.assist_name ? [g.assist_name] : [],
      });
    }
  }
  return Array.from(map.values()).sort((a, b) => b.count - a.count);
}

/**
 * Fixed-dimension Night Floodlight sports graphic designed for html-to-image PNG export
 * (540x675 @ pixelRatio 2 = crisp 1080x1350 WhatsApp / Story card).
 * Uses explicit dark stadium hex palette so output stays crisp regardless of active UI theme.
 */
export const ShareableResultCard = React.forwardRef<
  HTMLDivElement,
  ShareableResultCardProps
>(function ShareableResultCard(
  { match, goals, mvp, venueName, groupName = "ABONMAN" },
  ref
) {
  const scoreA = match.score_a ?? 0;
  const scoreB = match.score_b ?? 0;
  const hasScore = match.score_a !== null && match.score_b !== null;

  const teamAGoals = groupGoalsByScorer(goals.filter((g) => g.team === "A"));
  const teamBGoals = groupGoalsByScorer(goals.filter((g) => g.team === "B"));

  const dateLine = `${formatMatchDate(match.kickoff_at, {
    longWeekday: true,
  })} · ${formatMatchTime(match.kickoff_at)}`;

  const winnerSide =
    hasScore && scoreA !== scoreB ? (scoreA > scoreB ? "A" : "B") : null;

  return (
    <div
      ref={ref}
      style={{
        width: 540,
        minHeight: 675,
        backgroundColor: "#0B0F0D",
        color: "#F2F6F3",
        fontFamily: "var(--font-sans), system-ui, -apple-system, sans-serif",
        position: "relative",
        overflow: "hidden",
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
        padding: "32px 32px 28px 32px",
        boxSizing: "border-box",
      }}
    >
      {/* Subtle geometric floodlight pitch markings */}
      <svg
        width="540"
        height="675"
        viewBox="0 0 540 675"
        fill="none"
        style={{
          position: "absolute",
          inset: 0,
          pointerEvents: "none",
        }}
        aria-hidden="true"
      >
        <rect
          x="14"
          y="14"
          width="512"
          height="647"
          rx="18"
          stroke="rgba(232,245,237,0.08)"
          strokeWidth="1.2"
        />
        <line
          x1="14"
          y1="238"
          x2="526"
          y2="238"
          stroke="rgba(232,245,237,0.05)"
          strokeWidth="1"
        />
        <circle
          cx="270"
          cy="238"
          r="64"
          stroke="rgba(232,245,237,0.05)"
          strokeWidth="1"
        />
        <circle cx="270" cy="238" r="3" fill="rgba(184,248,56,0.22)" />
      </svg>

      {/* Top Brand & Format Header */}
      <div
        style={{
          position: "relative",
          zIndex: 1,
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          borderBottom: "1px solid rgba(232,245,237,0.1)",
          paddingBottom: 18,
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <svg width="34" height="34" viewBox="0 0 36 36" fill="none">
            <rect
              width="36"
              height="36"
              rx="9"
              fill="#19231E"
              stroke="rgba(232,245,237,0.16)"
              strokeWidth="1"
            />
            <line
              x1="6"
              y1="18"
              x2="30"
              y2="18"
              stroke="rgba(232,245,237,0.2)"
              strokeWidth="1.2"
            />
            <circle
              cx="18"
              cy="18"
              r="5.5"
              stroke="rgba(232,245,237,0.2)"
              strokeWidth="1.2"
            />
            <path
              d="M11.8 26.5L17 9.8H19L24.2 26.5H21.1L20 22.8H16L14.9 26.5H11.8ZM16.7 20.1H19.3L18 15.4L16.7 20.1Z"
              fill="#B8F838"
            />
          </svg>
          <div>
            <div
              style={{
                fontFamily: "var(--font-display), system-ui, sans-serif",
                fontSize: 22,
                fontWeight: 800,
                letterSpacing: "0.02em",
                lineHeight: 1,
                textTransform: "uppercase",
                color: "#F2F6F3",
              }}
            >
              {groupName}
            </div>
            <div
              style={{
                fontSize: 12,
                color: "#A4B5AC",
                marginTop: 4,
              }}
            >
              {match.title}
            </div>
          </div>
        </div>

        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: 8,
          }}
        >
          <span
            style={{
              fontSize: 12,
              fontWeight: 700,
              color: "#B8F838",
              backgroundColor: "rgba(184,248,56,0.12)",
              border: "1px solid rgba(184,248,56,0.3)",
              borderRadius: 9999,
              padding: "5px 12px",
              fontVariantNumeric: "tabular-nums",
            }}
          >
            {match.players_per_side}v{match.players_per_side}
          </span>
        </div>
      </div>

      {/* Main Stadium Scoreboard */}
      <div
        style={{
          position: "relative",
          zIndex: 1,
          marginTop: 26,
          marginBottom: 22,
          padding: "24px 20px",
          borderRadius: 14,
          backgroundColor: "#121916",
          border: "1px solid rgba(232,245,237,0.1)",
        }}
      >
        <div
          style={{
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            gap: 12,
          }}
        >
          {/* Team A */}
          <div style={{ flex: 1, textAlign: "left" }}>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: 8,
              }}
            >
              <span
                style={{
                  width: 12,
                  height: 12,
                  borderRadius: 9999,
                  backgroundColor: match.team_a_color || "#F2F6F3",
                  border: "1px solid rgba(232,245,237,0.35)",
                  flexShrink: 0,
                }}
              />
              <span
                style={{
                  fontSize: 18,
                  fontWeight: 700,
                  color: winnerSide === "A" ? "#B8F838" : "#F2F6F3",
                  lineHeight: 1.2,
                }}
              >
                {match.team_a_name}
              </span>
            </div>
            {winnerSide === "A" && (
              <div
                style={{
                  marginTop: 6,
                  fontSize: 11,
                  fontWeight: 600,
                  color: "#34D399",
                  letterSpacing: "0.04em",
                  textTransform: "uppercase",
                }}
              >
                Galip
              </div>
            )}
          </div>

          {/* Giant Numerals */}
          <div
            style={{
              display: "flex",
              alignItems: "center",
              gap: 14,
              fontFamily: "var(--font-display), system-ui, sans-serif",
              fontVariantNumeric: "tabular-nums",
              lineHeight: 0.9,
            }}
          >
            <span
              style={{
                fontSize: 78,
                fontWeight: 800,
                color: winnerSide === "A" ? "#B8F838" : "#F2F6F3",
              }}
            >
              {hasScore ? scoreA : "—"}
            </span>
            <span
              style={{
                fontSize: 40,
                fontWeight: 700,
                color: "#82968B",
              }}
            >
              —
            </span>
            <span
              style={{
                fontSize: 78,
                fontWeight: 800,
                color: winnerSide === "B" ? "#B8F838" : "#F2F6F3",
              }}
            >
              {hasScore ? scoreB : "—"}
            </span>
          </div>

          {/* Team B */}
          <div style={{ flex: 1, textAlign: "right" }}>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                justifyContent: "flex-end",
                gap: 8,
              }}
            >
              <span
                style={{
                  fontSize: 18,
                  fontWeight: 700,
                  color: winnerSide === "B" ? "#B8F838" : "#F2F6F3",
                  lineHeight: 1.2,
                }}
              >
                {match.team_b_name}
              </span>
              <span
                style={{
                  width: 12,
                  height: 12,
                  borderRadius: 9999,
                  backgroundColor: match.team_b_color || "#1C2420",
                  border: "1px solid rgba(232,245,237,0.35)",
                  flexShrink: 0,
                }}
              />
            </div>
            {winnerSide === "B" && (
              <div
                style={{
                  marginTop: 6,
                  fontSize: 11,
                  fontWeight: 600,
                  color: "#34D399",
                  letterSpacing: "0.04em",
                  textTransform: "uppercase",
                }}
              >
                Galip
              </div>
            )}
          </div>
        </div>

        {/* Scorers Split */}
        {(teamAGoals.length > 0 || teamBGoals.length > 0) && (
          <div
            style={{
              marginTop: 20,
              paddingTop: 16,
              borderTop: "1px solid rgba(232,245,237,0.09)",
              display: "flex",
              gap: 20,
            }}
          >
            <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 6 }}>
              {teamAGoals.slice(0, 6).map((item) => (
                <div
                  key={`a-${item.name}`}
                  style={{
                    fontSize: 13,
                    color: "#F2F6F3",
                    lineHeight: 1.3,
                  }}
                >
                  <span style={{ fontWeight: 600 }}>
                    {item.name}
                    {item.count > 1 ? ` ×${item.count}` : ""}
                  </span>
                  {item.assists.length > 0 && (
                    <span style={{ color: "#A4B5AC", fontSize: 11.5 }}>
                      {" "}
                      ({item.assists.join(", ")})
                    </span>
                  )}
                </div>
              ))}
            </div>
            <div
              style={{
                width: 1,
                backgroundColor: "rgba(232,245,237,0.08)",
              }}
            />
            <div
              style={{
                flex: 1,
                display: "flex",
                flexDirection: "column",
                gap: 6,
                textAlign: "right",
              }}
            >
              {teamBGoals.slice(0, 6).map((item) => (
                <div
                  key={`b-${item.name}`}
                  style={{
                    fontSize: 13,
                    color: "#F2F6F3",
                    lineHeight: 1.3,
                  }}
                >
                  <span style={{ fontWeight: 600 }}>
                    {item.name}
                    {item.count > 1 ? ` ×${item.count}` : ""}
                  </span>
                  {item.assists.length > 0 && (
                    <span style={{ color: "#A4B5AC", fontSize: 11.5 }}>
                      {" "}
                      ({item.assists.join(", ")})
                    </span>
                  )}
                </div>
              ))}
            </div>
          </div>
        )}
      </div>

      {/* MVP Spotlight Block */}
      {mvp ? (
        <div
          style={{
            position: "relative",
            zIndex: 1,
            padding: "18px 20px",
            borderRadius: 14,
            backgroundColor: "#19231E",
            border: "1px solid rgba(184,248,56,0.3)",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            gap: 16,
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
            <div
              style={{
                width: 48,
                height: 48,
                borderRadius: 9999,
                backgroundColor: "rgba(184,248,56,0.14)",
                border: "1px solid rgba(184,248,56,0.38)",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                fontWeight: 700,
                fontSize: 16,
                color: "#B8F838",
                flexShrink: 0,
              }}
            >
              {getInitials(mvp.display_name)}
            </div>
            <div>
              <div
                style={{
                  fontSize: 11,
                  fontWeight: 700,
                  letterSpacing: "0.06em",
                  textTransform: "uppercase",
                  color: "#B8F838",
                }}
              >
                MAÇIN OYUNCUSU · MVP
              </div>
              <div
                style={{
                  fontSize: 21,
                  fontWeight: 700,
                  color: "#F2F6F3",
                  marginTop: 2,
                  lineHeight: 1.15,
                }}
              >
                {mvp.display_name}
              </div>
              <div
                style={{
                  fontSize: 12.5,
                  color: "#A4B5AC",
                  marginTop: 4,
                  fontVariantNumeric: "tabular-nums",
                }}
              >
                {getPositionLabel(mvp.position, true)}
                {mvp.goals > 0 ? ` · ${mvp.goals} Gol` : ""}
                {mvp.assists > 0 ? ` · ${mvp.assists} Asist` : ""}
                {mvp.avg_rating > 0 ? ` · Ort. ${mvp.avg_rating.toFixed(1)}` : ""}
              </div>
            </div>
          </div>

          <div style={{ textAlign: "right", flexShrink: 0 }}>
            <div
              style={{
                fontFamily: "var(--font-display), system-ui, sans-serif",
                fontSize: 38,
                fontWeight: 800,
                color: "#B8F838",
                lineHeight: 0.95,
                fontVariantNumeric: "tabular-nums",
              }}
            >
              {mvp.total_points.toFixed(2)}
            </div>
            <div
              style={{
                fontSize: 11,
                color: "#A4B5AC",
                marginTop: 4,
                textTransform: "uppercase",
              }}
            >
              MAÇ PUANI
            </div>
          </div>
        </div>
      ) : (
        <div
          style={{
            position: "relative",
            zIndex: 1,
            padding: "16px 20px",
            borderRadius: 14,
            backgroundColor: "#121916",
            border: "1px solid rgba(232,245,237,0.09)",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
          }}
        >
          <span style={{ fontSize: 13.5, color: "#A4B5AC" }}>
            Maçın Oyuncusu (MVP)
          </span>
          <span style={{ fontSize: 13.5, fontWeight: 600, color: "#F2F6F3" }}>
            Oylama devam ediyor
          </span>
        </div>
      )}

      {/* Footer Meta */}
      <div
        style={{
          position: "relative",
          zIndex: 1,
          marginTop: 24,
          paddingTop: 16,
          borderTop: "1px solid rgba(232,245,237,0.09)",
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          fontSize: 12.5,
          color: "#A4B5AC",
          fontVariantNumeric: "tabular-nums",
        }}
      >
        <span>{dateLine}</span>
        <span>{venueName ? venueName : "Halı Saha Maç Özeti"}</span>
      </div>
    </div>
  );
});
