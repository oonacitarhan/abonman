"use client";

import * as React from "react";
import type { Database } from "@/lib/supabase/database.types";
import {
  formatMatchDate,
  formatMatchTime,
  getInitials,
  getPositionLabel,
} from "@/lib/utils";
import {
  formatPitchShortName,
  getBibRingColor,
  getContrastInk,
} from "./bibColors";
import type { PitchPlayerToken } from "./TacticalPitch";

export interface ShareableLineupCardProps {
  match: Database["public"]["Tables"]["matches"]["Row"];
  venueName?: string | null;
  teamAName: string;
  teamAColor: string;
  teamBName: string;
  teamBColor: string;
  avgGenA: number;
  avgGenB: number;
  fairnessPercent: number;
  players: readonly PitchPlayerToken[];
  showRatings?: boolean;
}

/**
 * Off-screen export-ready stadium lineup poster rendered to crisp PNG
 * via `html-to-image`. Uses explicit hex palette and vector geometry
 * (no cross-origin images) so canvas capture never taints or loses contrast.
 */
export const ShareableLineupCard = React.forwardRef<
  HTMLDivElement,
  ShareableLineupCardProps
>(function ShareableLineupCard(
  {
    match,
    venueName,
    teamAName,
    teamAColor,
    teamBName,
    teamBColor,
    avgGenA,
    avgGenB,
    fairnessPercent,
    players,
    showRatings = true,
  },
  ref
) {
  const teamA = players.filter((p) => p.team === "A");
  const teamB = players.filter((p) => p.team === "B");

  const dateText = formatMatchDate(match.kickoff_at, { longWeekday: true });
  const timeText = formatMatchTime(match.kickoff_at);
  const formatText = `${match.players_per_side}v${match.players_per_side}`;

  const fairnessColor =
    fairnessPercent >= 90
      ? "#34D399"
      : fairnessPercent >= 78
        ? "#B8F838"
        : "#F5A623";

  return (
    <div
      ref={ref}
      style={{
        width: 540,
        backgroundColor: "#0B0F0D",
        color: "#F2F6F3",
        fontFamily: "var(--font-sans), system-ui, sans-serif",
        padding: 24,
        boxSizing: "border-box",
      }}
    >
      {/* Header Bar */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          gap: 12,
          paddingBottom: 16,
          borderBottom: "1px solid rgba(232, 245, 237, 0.10)",
        }}
      >
        <div style={{ minWidth: 0 }}>
          <div
            style={{
              display: "flex",
              alignItems: "center",
              gap: 8,
              marginBottom: 4,
            }}
          >
            <svg
              width="22"
              height="22"
              viewBox="0 0 36 36"
              fill="none"
              aria-hidden="true"
            >
              <rect
                width="36"
                height="36"
                rx="9"
                fill="#19231E"
                stroke="rgba(232, 245, 237, 0.18)"
                strokeWidth="1"
              />
              <line
                x1="6"
                y1="18"
                x2="30"
                y2="18"
                stroke="rgba(232, 245, 237, 0.22)"
                strokeWidth="1.2"
              />
              <circle
                cx="18"
                cy="18"
                r="5.5"
                stroke="rgba(232, 245, 237, 0.22)"
                strokeWidth="1.2"
              />
              <path
                d="M11.8 26.5L17 9.8H19L24.2 26.5H21.1L20 22.8H16L14.9 26.5H11.8ZM16.7 20.1H19.3L18 15.4L16.7 20.1Z"
                fill="#B8F838"
              />
            </svg>
            <span
              style={{
                fontFamily: "var(--font-display), system-ui, sans-serif",
                fontWeight: 800,
                fontSize: 16,
                letterSpacing: "0.04em",
                color: "#B8F838",
              }}
            >
              ABONMAN
            </span>
            <span
              style={{
                fontSize: 11,
                fontWeight: 600,
                padding: "2px 8px",
                borderRadius: 999,
                backgroundColor: "#19231E",
                border: "1px solid rgba(232, 245, 237, 0.12)",
                color: "#A4B5AC",
              }}
            >
              {formatText}
            </span>
          </div>
          <div
            style={{
              fontFamily: "var(--font-display), system-ui, sans-serif",
              fontSize: 26,
              fontWeight: 700,
              lineHeight: 1.08,
              letterSpacing: "-0.01em",
              color: "#F2F6F3",
            }}
          >
            {match.title}
          </div>
          <div
            style={{
              marginTop: 4,
              fontSize: 12,
              color: "#A4B5AC",
            }}
          >
            {dateText} · {timeText}
            {venueName ? ` · ${venueName}` : ""}
          </div>
        </div>

        {/* Fairness Stamp */}
        <div
          style={{
            flexShrink: 0,
            textAlign: "right",
            padding: "8px 12px",
            borderRadius: 10,
            backgroundColor: "#121916",
            border: "1px solid rgba(232, 245, 237, 0.10)",
          }}
        >
          <div
            style={{
              fontSize: 10,
              fontWeight: 600,
              textTransform: "uppercase",
              letterSpacing: "0.05em",
              color: "#6E8277",
            }}
          >
            DENGE
          </div>
          <div
            style={{
              fontFamily: "var(--font-display), system-ui, sans-serif",
              fontSize: 26,
              fontWeight: 800,
              lineHeight: 1.05,
              color: fairnessColor,
              fontVariantNumeric: "tabular-nums",
            }}
          >
            %{fairnessPercent}
          </div>
        </div>
      </div>

      {/* Matchup Bar */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          gap: 12,
          padding: "12px 14px",
          marginTop: 14,
          borderRadius: 12,
          backgroundColor: "#121916",
          border: "1px solid rgba(232, 245, 237, 0.09)",
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
          <span
            style={{
              width: 14,
              height: 14,
              borderRadius: 999,
              backgroundColor: teamAColor,
              border: `2px solid ${getBibRingColor(teamAColor)}`,
              display: "inline-block",
              flexShrink: 0,
            }}
          />
          <div>
            <div style={{ fontSize: 14, fontWeight: 700, color: "#F2F6F3" }}>
              {teamAName}
            </div>
            {showRatings && (
              <div
                style={{
                  fontSize: 11,
                  color: "#A4B5AC",
                  fontVariantNumeric: "tabular-nums",
                }}
              >
                Ort. GEN {avgGenA.toFixed(1)} · {teamA.length} oyuncu
              </div>
            )}
          </div>
        </div>

        <div
          style={{
            fontFamily: "var(--font-display), system-ui, sans-serif",
            fontSize: 16,
            fontWeight: 700,
            color: "#6E8277",
            letterSpacing: "0.06em",
          }}
        >
          VS
        </div>

        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: 10,
            textAlign: "right",
          }}
        >
          <div>
            <div style={{ fontSize: 14, fontWeight: 700, color: "#F2F6F3" }}>
              {teamBName}
            </div>
            {showRatings && (
              <div
                style={{
                  fontSize: 11,
                  color: "#A4B5AC",
                  fontVariantNumeric: "tabular-nums",
                }}
              >
                Ort. GEN {avgGenB.toFixed(1)} · {teamB.length} oyuncu
              </div>
            )}
          </div>
          <span
            style={{
              width: 14,
              height: 14,
              borderRadius: 999,
              backgroundColor: teamBColor,
              border: `2px solid ${getBibRingColor(teamBColor)}`,
              display: "inline-block",
              flexShrink: 0,
            }}
          />
        </div>
      </div>

      {/* 2D Tactical Pitch Diagram */}
      <div
        style={{
          position: "relative",
          width: "100%",
          height: 560,
          marginTop: 14,
          borderRadius: 14,
          overflow: "hidden",
          border: "1px solid rgba(232, 245, 237, 0.12)",
          backgroundColor: "#0F1E16",
        }}
      >
        <svg
          viewBox="0 0 100 135"
          preserveAspectRatio="none"
          style={{
            position: "absolute",
            inset: 0,
            width: "100%",
            height: "100%",
          }}
        >
          {Array.from({ length: 10 }).map((_, index) => (
            <rect
              key={index}
              x={0}
              y={index * 13.5}
              width={100}
              height={13.5}
              fill={index % 2 === 0 ? "#11241A" : "#14291E"}
            />
          ))}
          <g
            fill="none"
            stroke="rgba(232, 245, 237, 0.28)"
            strokeWidth="0.45"
          >
            <rect x="4" y="4" width="92" height="127" rx="0.6" />
            <line x1="4" y1="67.5" x2="96" y2="67.5" />
            <circle cx="50" cy="67.5" r="11.5" />
            <circle
              cx="50"
              cy="67.5"
              r="0.85"
              fill="rgba(232, 245, 237, 0.42)"
              stroke="none"
            />
            <rect x="41" y="1.8" width="18" height="2.2" />
            <rect x="24" y="4" width="52" height="17" />
            <rect x="35" y="4" width="30" height="6.8" />
            <path d="M 41.2 21 A 10.5 10.5 0 0 0 58.8 21" />
            <rect x="41" y="131" width="18" height="2.2" />
            <rect x="24" y="114" width="52" height="17" />
            <rect x="35" y="124.2" width="30" height="6.8" />
            <path d="M 41.2 114 A 10.5 10.5 0 0 1 58.8 114" />
          </g>
        </svg>

        {players.map((p) => {
          const bg = p.team === "A" ? teamAColor : teamBColor;
          const ink = getContrastInk(bg);
          const ring = getBibRingColor(bg);
          const isGk = p.slotType === "gk" || p.position === "KL";
          const label =
            p.shirtNumber !== null
              ? String(p.shirtNumber)
              : getInitials(p.displayName);

          return (
            <div
              key={p.registrationId}
              style={{
                position: "absolute",
                left: `${p.pitchX}%`,
                top: `${p.pitchY}%`,
                transform: "translate(-50%, -50%)",
                display: "flex",
                flexDirection: "column",
                alignItems: "center",
              }}
            >
              <div
                style={{
                  width: 34,
                  height: 34,
                  borderRadius: 999,
                  backgroundColor: bg,
                  color: ink,
                  border: `2px solid ${isGk ? "#56B4E9" : ring}`,
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "center",
                  fontFamily: "var(--font-display), system-ui, sans-serif",
                  fontSize: 14,
                  fontWeight: 700,
                  boxShadow: "0 4px 10px rgba(0,0,0,0.45)",
                }}
              >
                {label}
              </div>
              <div
                style={{
                  marginTop: 3,
                  padding: "1px 6px",
                  borderRadius: 4,
                  backgroundColor: "rgba(11, 15, 13, 0.88)",
                  color: "#F2F6F3",
                  fontSize: 10,
                  fontWeight: 600,
                  whiteSpace: "nowrap",
                  maxWidth: 82,
                  overflow: "hidden",
                  textOverflow: "ellipsis",
                }}
              >
                {formatPitchShortName(p.displayName)}
              </div>
            </div>
          );
        })}
      </div>

      {/* Compact Two-Column Roster List */}
      <div
        style={{
          display: "grid",
          gridTemplateColumns: "1fr 1fr",
          gap: 16,
          marginTop: 14,
          paddingTop: 14,
          borderTop: "1px solid rgba(232, 245, 237, 0.10)",
        }}
      >
        {[
          { name: teamAName, color: teamAColor, list: teamA },
          { name: teamBName, color: teamBColor, list: teamB },
        ].map((side) => (
          <div key={side.name}>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: 6,
                marginBottom: 8,
                fontSize: 12,
                fontWeight: 700,
                color: "#F2F6F3",
              }}
            >
              <span
                style={{
                  width: 9,
                  height: 9,
                  borderRadius: 999,
                  backgroundColor: side.color,
                  border: `1.5px solid ${getBibRingColor(side.color)}`,
                }}
              />
              <span>{side.name}</span>
            </div>
            <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
              {side.list.map((p, idx) => (
                <div
                  key={p.registrationId}
                  style={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "space-between",
                    fontSize: 11,
                    color: "#D5E2DA",
                    lineHeight: 1.35,
                  }}
                >
                  <span
                    style={{
                      overflow: "hidden",
                      textOverflow: "ellipsis",
                      whiteSpace: "nowrap",
                      paddingRight: 6,
                    }}
                  >
                    <span
                      style={{
                        color: "#6E8277",
                        marginRight: 5,
                        fontVariantNumeric: "tabular-nums",
                      }}
                    >
                      {idx + 1}.
                    </span>
                    {p.displayName}
                  </span>
                  <span
                    style={{
                      fontSize: 10,
                      fontWeight: 600,
                      color:
                        p.slotType === "gk" || p.position === "KL"
                          ? "#56B4E9"
                          : "#A4B5AC",
                      flexShrink: 0,
                    }}
                  >
                    {getPositionLabel(
                      p.slotType === "gk" ? "KL" : p.position,
                      true
                    )}
                  </span>
                </div>
              ))}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
});
