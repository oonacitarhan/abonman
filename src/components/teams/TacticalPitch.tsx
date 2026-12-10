"use client";

import * as React from "react";
import Link from "next/link";
import { Move, Shield } from "lucide-react";
import type { PlayerPosition, SlotType, TeamSide } from "@/lib/supabase/database.types";
import { cn, getInitials } from "@/lib/utils";
import {
  formatPitchShortName,
  getBibRingColor,
  getContrastInk,
} from "./bibColors";

export interface PitchPlayerToken {
  registrationId: string;
  memberId: string;
  displayName: string;
  position: PlayerPosition;
  slotType: SlotType;
  shirtNumber: number | null;
  overall: number;
  team: TeamSide;
  pitchX: number;
  pitchY: number;
  isGuest: boolean;
}

export type PitchViewMode = "full" | "A" | "B";

export interface TacticalPitchProps {
  players: readonly PitchPlayerToken[];
  teamAName: string;
  teamAColor: string;
  teamBName: string;
  teamBColor: string;
  isAdmin: boolean;
  showRatings?: boolean;
  selectedRegistrationId: string | null;
  onSelectPlayer?: (registrationId: string) => void;
  onMovePlayer?: (registrationId: string, pitchX: number, pitchY: number) => void;
  className?: string;
}

const DRAG_THRESHOLD_PX = 6;

function clamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, value));
}

function round2(value: number): number {
  return Math.round(value * 100) / 100;
}

export function TacticalPitch({
  players,
  teamAName,
  teamAColor,
  teamBName,
  teamBColor,
  isAdmin,
  showRatings = true,
  selectedRegistrationId,
  onSelectPlayer,
  onMovePlayer,
  className,
}: TacticalPitchProps) {
  const [viewMode, setViewMode] = React.useState<PitchViewMode>("full");
  const pitchSurfaceRef = React.useRef<HTMLDivElement>(null);

  // Active pointer drag state (direct live override for smooth 60fps dragging)
  const [draggingId, setDraggingId] = React.useState<string | null>(null);
  const [dragPreview, setDragPreview] = React.useState<{
    x: number;
    y: number;
  } | null>(null);

  const dragMetaRef = React.useRef<{
    pointerId: number | null;
    registrationId: string | null;
    team: TeamSide;
    startClientX: number;
    startClientY: number;
    hasDragged: boolean;
    lastX: number;
    lastY: number;
  }>({
    pointerId: null,
    registrationId: null,
    team: "A",
    startClientX: 0,
    startClientY: 0,
    hasDragged: false,
    lastX: 50,
    lastY: 50,
  });

  const visiblePlayers = React.useMemo(() => {
    if (viewMode === "full") return players;
    return players.filter((p) => p.team === viewMode);
  }, [players, viewMode]);

  // Coordinate mapping between canonical full-pitch (0..100) and zoomed half-pitch views
  const toVisualY = React.useCallback(
    (pitchY: number): number => {
      if (viewMode === "A") {
        // View covers canonical y: 0..54
        return (pitchY / 54) * 100;
      }
      if (viewMode === "B") {
        // View covers canonical y: 46..100
        return ((pitchY - 46) / 54) * 100;
      }
      return pitchY;
    },
    [viewMode]
  );

  const clientToCanonical = React.useCallback(
    (
      clientX: number,
      clientY: number,
      team: TeamSide
    ): { x: number; y: number } | null => {
      const surface = pitchSurfaceRef.current;
      if (!surface) return null;
      const rect = surface.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return null;

      const relX = ((clientX - rect.left) / rect.width) * 100;
      const relY = ((clientY - rect.top) / rect.height) * 100;

      let canonicalY = relY;
      if (viewMode === "A") {
        canonicalY = (relY / 100) * 54;
      } else if (viewMode === "B") {
        canonicalY = 46 + (relY / 100) * 54;
      }

      const minY = team === "A" ? 6 : 54;
      const maxY = team === "A" ? 46 : 94;

      return {
        x: round2(clamp(relX, 7, 93)),
        y: round2(clamp(canonicalY, minY, maxY)),
      };
    },
    [viewMode]
  );

  const handleTokenPointerDown = (
    event: React.PointerEvent<HTMLButtonElement>,
    player: PitchPlayerToken
  ) => {
    if (!isAdmin) return;
    // Multi-touch protection: ignore extra pointers while dragging
    if (dragMetaRef.current.pointerId !== null) return;
    if (event.button !== 0 && event.pointerType === "mouse") return;

    dragMetaRef.current = {
      pointerId: event.pointerId,
      registrationId: player.registrationId,
      team: player.team,
      startClientX: event.clientX,
      startClientY: event.clientY,
      hasDragged: false,
      lastX: player.pitchX,
      lastY: player.pitchY,
    };

    event.currentTarget.setPointerCapture(event.pointerId);
  };

  const handleTokenPointerMove = (
    event: React.PointerEvent<HTMLButtonElement>
  ) => {
    const meta = dragMetaRef.current;
    if (meta.pointerId !== event.pointerId || !meta.registrationId) return;

    const dx = event.clientX - meta.startClientX;
    const dy = event.clientY - meta.startClientY;

    if (!meta.hasDragged && Math.hypot(dx, dy) < DRAG_THRESHOLD_PX) {
      return;
    }

    const pos = clientToCanonical(event.clientX, event.clientY, meta.team);
    if (!pos) return;

    if (!meta.hasDragged) {
      meta.hasDragged = true;
      setDraggingId(meta.registrationId);
    }

    meta.lastX = pos.x;
    meta.lastY = pos.y;
    setDragPreview(pos);
  };

  const finishPointer = (
    event: React.PointerEvent<HTMLButtonElement>,
    cancelled: boolean
  ) => {
    const meta = dragMetaRef.current;
    if (meta.pointerId !== event.pointerId || !meta.registrationId) return;

    const { registrationId, hasDragged, lastX, lastY } = meta;

    dragMetaRef.current.pointerId = null;
    dragMetaRef.current.registrationId = null;
    dragMetaRef.current.hasDragged = false;

    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }

    setDraggingId(null);
    setDragPreview(null);

    if (cancelled) return;

    if (hasDragged) {
      onMovePlayer?.(registrationId, lastX, lastY);
    } else {
      onSelectPlayer?.(registrationId);
    }
  };

  const svgViewBox =
    viewMode === "A"
      ? "0 0 100 72.9"
      : viewMode === "B"
        ? "0 62.1 100 72.9"
        : "0 0 100 135";

  const teamACount = players.filter((p) => p.team === "A").length;
  const teamBCount = players.filter((p) => p.team === "B").length;

  return (
    <div className={cn("space-y-3", className)}>
      {/* Pitch View Mode Switcher & Team Labels */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div
          role="group"
          aria-label="Saha görünümü"
          className="inline-flex items-center gap-1 rounded-[11px] border border-hairline bg-surface-2 p-1"
        >
          <button
            type="button"
            onClick={() => setViewMode("full")}
            className={cn(
              "pressable h-8 rounded-[8px] px-2.5 text-xs font-medium",
              viewMode === "full"
                ? "border border-hairline bg-surface text-ink"
                : "border border-transparent text-ink-secondary hover:text-ink"
            )}
          >
            Tam Saha
          </button>
          <button
            type="button"
            onClick={() => setViewMode("A")}
            className={cn(
              "pressable inline-flex h-8 items-center gap-1.5 rounded-[8px] px-2.5 text-xs font-medium",
              viewMode === "A"
                ? "border border-hairline bg-surface text-ink"
                : "border border-transparent text-ink-secondary hover:text-ink"
            )}
          >
            <span
              className="h-2.5 w-2.5 shrink-0 rounded-full border"
              style={{
                backgroundColor: teamAColor,
                borderColor: getBibRingColor(teamAColor),
              }}
              aria-hidden="true"
            />
            <span className="max-w-[84px] truncate">{teamAName}</span>
            <span className="tabular-nums text-ink-muted">{teamACount}</span>
          </button>
          <button
            type="button"
            onClick={() => setViewMode("B")}
            className={cn(
              "pressable inline-flex h-8 items-center gap-1.5 rounded-[8px] px-2.5 text-xs font-medium",
              viewMode === "B"
                ? "border border-hairline bg-surface text-ink"
                : "border border-transparent text-ink-secondary hover:text-ink"
            )}
          >
            <span
              className="h-2.5 w-2.5 shrink-0 rounded-full border"
              style={{
                backgroundColor: teamBColor,
                borderColor: getBibRingColor(teamBColor),
              }}
              aria-hidden="true"
            />
            <span className="max-w-[84px] truncate">{teamBName}</span>
            <span className="tabular-nums text-ink-muted">{teamBCount}</span>
          </button>
        </div>

        {isAdmin && (
          <span className="inline-flex items-center gap-1.5 text-xs text-ink-muted">
            <Move className="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
            <span>Sürükle: konumla · Dokun: takas et</span>
          </span>
        )}
      </div>

      {/* Night Floodlight 2D Vector Pitch Canvas */}
      <div className="mx-auto w-full max-w-[560px]">
        <div
          ref={pitchSurfaceRef}
          className={cn(
            "relative w-full overflow-hidden rounded-card border border-hairline bg-[#0F1E16] select-none",
            viewMode === "full" ? "aspect-[100/135]" : "aspect-[100/73]"
          )}
        >
          {/* Crisp Geometric Vector Pitch Markings */}
          <svg
            viewBox={svgViewBox}
            preserveAspectRatio="none"
            className="pointer-events-none absolute inset-0 h-full w-full"
            aria-hidden="true"
          >
            {/* Alternating mowed astro-turf bands (10 crisp horizontal strips) */}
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

            {/* Subtle floodlight corner vignette */}
            <defs>
              <radialGradient id="abonman-pitch-glow" cx="50%" cy="50%" r="72%">
                <stop offset="0%" stopColor="#1B3828" stopOpacity="0.24" />
                <stop offset="100%" stopColor="#08120C" stopOpacity="0.42" />
              </radialGradient>
            </defs>
            <rect
              x={0}
              y={0}
              width={100}
              height={135}
              fill="url(#abonman-pitch-glow)"
            />

            {/* Chalk markings */}
            <g
              fill="none"
              stroke="rgba(232, 245, 237, 0.28)"
              strokeWidth="0.45"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              {/* Outer pitch perimeter */}
              <rect x="4" y="4" width="92" height="127" rx="0.6" />

              {/* Halfway line & center circle */}
              <line x1="4" y1="67.5" x2="96" y2="67.5" />
              <circle cx="50" cy="67.5" r="11.5" />
              <circle
                cx="50"
                cy="67.5"
                r="0.85"
                fill="rgba(232, 245, 237, 0.42)"
                stroke="none"
              />

              {/* Top goal & penalty box (Team A defends top) */}
              <rect
                x="41"
                y="1.8"
                width="18"
                height="2.2"
                stroke="rgba(232, 245, 237, 0.42)"
              />
              <rect x="24" y="4" width="52" height="17" />
              <rect x="35" y="4" width="30" height="6.8" />
              <circle
                cx="50"
                cy="15.4"
                r="0.7"
                fill="rgba(232, 245, 237, 0.4)"
                stroke="none"
              />
              <path d="M 41.2 21 A 10.5 10.5 0 0 0 58.8 21" />

              {/* Bottom goal & penalty box (Team B defends bottom) */}
              <rect
                x="41"
                y="131"
                width="18"
                height="2.2"
                stroke="rgba(232, 245, 237, 0.42)"
              />
              <rect x="24" y="114" width="52" height="17" />
              <rect x="35" y="124.2" width="30" height="6.8" />
              <circle
                cx="50"
                cy="119.6"
                r="0.7"
                fill="rgba(232, 245, 237, 0.4)"
                stroke="none"
              />
              <path d="M 41.2 114 A 10.5 10.5 0 0 1 58.8 114" />

              {/* Corner arcs */}
              <path d="M 4 6.5 A 2.5 2.5 0 0 0 6.5 4" />
              <path d="M 93.5 4 A 2.5 2.5 0 0 0 96 6.5" />
              <path d="M 4 128.5 A 2.5 2.5 0 0 1 6.5 131" />
              <path d="M 93.5 131 A 2.5 2.5 0 0 1 96 128.5" />
            </g>
          </svg>

          {/* Subtle Corner Team Watermark Labels */}
          {viewMode !== "B" && (
            <div className="pointer-events-none absolute left-3 top-2.5 flex items-center gap-1.5 rounded-full bg-[#0B0F0D]/70 px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-[#E8F5ED]/85">
              <span
                className="h-2 w-2 rounded-full border"
                style={{
                  backgroundColor: teamAColor,
                  borderColor: getBibRingColor(teamAColor),
                }}
              />
              <span className="max-w-[110px] truncate">{teamAName}</span>
            </div>
          )}

          {viewMode !== "A" && (
            <div className="pointer-events-none absolute bottom-2.5 left-3 flex items-center gap-1.5 rounded-full bg-[#0B0F0D]/70 px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-[#E8F5ED]/85">
              <span
                className="h-2 w-2 rounded-full border"
                style={{
                  backgroundColor: teamBColor,
                  borderColor: getBibRingColor(teamBColor),
                }}
              />
              <span className="max-w-[110px] truncate">{teamBName}</span>
            </div>
          )}

          {/* Positioned Player Tokens */}
          {visiblePlayers.map((player) => {
            const isDragging = draggingId === player.registrationId;
            const isSelected = selectedRegistrationId === player.registrationId;
            const x = isDragging && dragPreview ? dragPreview.x : player.pitchX;
            const canonicalY =
              isDragging && dragPreview ? dragPreview.y : player.pitchY;
            const y = toVisualY(canonicalY);

            const bibBg = player.team === "A" ? teamAColor : teamBColor;
            const bibInk = getContrastInk(bibBg);
            const bibRing = getBibRingColor(bibBg);
            const isGk = player.slotType === "gk" || player.position === "KL";
            const badgeText =
              player.shirtNumber !== null
                ? String(player.shirtNumber)
                : getInitials(player.displayName);

            const tokenContent = (
              <>
                <span className="relative flex items-center justify-center">
                  {/* Jersey Circle */}
                  <span
                    className={cn(
                      "flex h-9 w-9 sm:h-10 sm:w-10 items-center justify-center rounded-full border-2 font-scoreboard text-sm sm:text-[15px] font-bold tabular-nums shadow-[0_4px_12px_rgba(0,0,0,0.45)]",
                      isSelected &&
                        "ring-2 ring-accent ring-offset-2 ring-offset-[#11241A]",
                      isDragging && "scale-110 shadow-floating"
                    )}
                    style={{
                      backgroundColor: bibBg,
                      color: bibInk,
                      borderColor: isSelected
                        ? "var(--accent)"
                        : isGk
                          ? "#56B4E9"
                          : bibRing,
                    }}
                  >
                    {badgeText}
                  </span>

                  {/* Subtle GK corner emblem */}
                  {isGk && (
                    <span
                      className="absolute -left-1 -top-1 flex h-4 w-4 items-center justify-center rounded-full border border-[#0B0F0D] bg-[#56B4E9] text-[#0B0F0D]"
                      title="Kaleci"
                    >
                      <Shield className="h-2.5 w-2.5" aria-hidden="true" />
                    </span>
                  )}

                  {/* Compact GEN badge */}
                  {showRatings && (
                    <span className="absolute -bottom-0.5 -right-1.5 rounded-full border border-[#0B0F0D] bg-[#121916] px-1 text-[9px] font-bold leading-[14px] text-[#F2F6F3] tabular-nums">
                      {player.overall}
                    </span>
                  )}
                </span>

                {/* Nameplate Pill */}
                <span
                  className={cn(
                    "mt-1 max-w-[78px] truncate rounded-[5px] px-1.5 py-[2px] text-[10px] sm:text-[11px] font-semibold leading-tight tracking-tight",
                    isSelected
                      ? "bg-accent text-accent-ink"
                      : "bg-[#0B0F0D]/88 text-[#F2F6F3]"
                  )}
                >
                  {formatPitchShortName(player.displayName)}
                </span>
              </>
            );

            const wrapperStyle: React.CSSProperties = {
              left: `${x}%`,
              top: `${y}%`,
              transform: "translate(-50%, -50%)",
              transition: isDragging
                ? "none"
                : "left 200ms var(--ease-out), top 200ms var(--ease-out)",
            };

            if (isAdmin) {
              return (
                <button
                  key={player.registrationId}
                  type="button"
                  onPointerDown={(e) => handleTokenPointerDown(e, player)}
                  onPointerMove={handleTokenPointerMove}
                  onPointerUp={(e) => finishPointer(e, false)}
                  onPointerCancel={(e) => finishPointer(e, true)}
                  style={{ ...wrapperStyle, touchAction: "none" }}
                  aria-pressed={isSelected}
                  aria-label={`${player.displayName} (${player.position}, GEN ${player.overall}) — sürükle veya takas için dokun`}
                  className={cn(
                    "group absolute flex flex-col items-center rounded-control p-0.5 focus-visible:outline-2 focus-visible:outline-accent",
                    isDragging
                      ? "z-30 cursor-grabbing"
                      : isSelected
                        ? "z-20 cursor-pointer"
                        : "z-10 cursor-grab"
                  )}
                >
                  {tokenContent}
                </button>
              );
            }

            return (
              <Link
                key={player.registrationId}
                href={`/oyuncu/${player.memberId}`}
                style={wrapperStyle}
                aria-label={`${player.displayName} profiline git (${player.position}, GEN ${player.overall})`}
                className="pressable group absolute z-10 flex flex-col items-center rounded-control p-0.5 focus-visible:outline-2 focus-visible:outline-accent"
              >
                {tokenContent}
              </Link>
            );
          })}
        </div>
      </div>
    </div>
  );
}
