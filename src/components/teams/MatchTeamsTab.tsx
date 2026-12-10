"use client";

import * as React from "react";
import Link from "next/link";
import { toPng } from "html-to-image";
import {
  ArrowLeftRight,
  Check,
  Copy,
  Download,
  LayoutGrid,
  Palette,
  RefreshCw,
  Save,
  Share2,
  Shield,
  Shuffle,
  Users,
  X,
} from "lucide-react";
import { toast } from "sonner";
import {
  Badge,
  Button,
  EmptyState,
  Input,
  PositionBadge,
  Sheet,
} from "@/components/ui";
import { saveMatchTeamsAction } from "@/lib/actions/teams";
import {
  balanceTeams,
  buildBalancerInputs,
  evaluateTeams,
  getDefaultPitchCoordinates,
  type BalancerPlayerInput,
} from "@/lib/balancer";
import type {
  Database,
  GroupSettings,
  MatchRegistrationWithProfile,
  PlayerCardRow,
  PlayerPosition,
  TeamSide,
} from "@/lib/supabase/database.types";
import { cn, getInitials } from "@/lib/utils";
import { formatWhatsAppTeams } from "@/lib/whatsapp";
import {
  BIB_COLOR_PRESETS,
  getBibRingColor,
  getContrastInk,
} from "./bibColors";
import { ShareableLineupCard } from "./ShareableLineupCard";
import { TacticalPitch, type PitchPlayerToken } from "./TacticalPitch";

export interface MatchTeamsTabProps {
  match: Database["public"]["Tables"]["matches"]["Row"];
  registrations: MatchRegistrationWithProfile[];
  playerCards: PlayerCardRow[];
  isAdmin: boolean;
  groupSettings: GroupSettings;
  venueName?: string | null;
}

interface DraftAssignment {
  team: TeamSide | null;
  pitchX: number | null;
  pitchY: number | null;
}

type AssignmentMap = Record<string, DraftAssignment>;

const POS_ORDER: Record<PlayerPosition, number> = {
  KL: 0,
  DEF: 1,
  ORT: 2,
  FOR: 3,
};

const PRESET_NAMES = new Set(
  BIB_COLOR_PRESETS.map((preset) => preset.name.toLocaleLowerCase("tr-TR"))
);

function buildInitialAssignments(
  registrations: readonly MatchRegistrationWithProfile[]
): AssignmentMap {
  const map: AssignmentMap = {};
  for (const reg of registrations) {
    if (reg.status !== "main") continue;
    const team: TeamSide | null =
      reg.team === "A" || reg.team === "B" ? reg.team : null;
    map[reg.id] = {
      team,
      pitchX: typeof reg.pitch_x === "number" ? reg.pitch_x : null,
      pitchY: typeof reg.pitch_y === "number" ? reg.pitch_y : null,
    };
  }
  return map;
}

function sortPlayersForList(
  players: readonly BalancerPlayerInput[]
): BalancerPlayerInput[] {
  return [...players].sort((a, b) => {
    const rA = a.slotType === "gk" ? 0 : POS_ORDER[a.position];
    const rB = b.slotType === "gk" ? 0 : POS_ORDER[b.position];
    return (
      rA - rB ||
      b.overall - a.overall ||
      a.displayName.localeCompare(b.displayName, "tr-TR")
    );
  });
}

async function copyTextToClipboard(text: string): Promise<boolean> {
  if (typeof navigator !== "undefined" && navigator.clipboard?.writeText) {
    try {
      await navigator.clipboard.writeText(text);
      return true;
    } catch {
      // Fallback below
    }
  }
  try {
    const area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "true");
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.appendChild(area);
    area.select();
    const ok = document.execCommand("copy");
    document.body.removeChild(area);
    return ok;
  } catch {
    return false;
  }
}

function dataUrlToBlob(dataUrl: string): Blob {
  const [header, base64] = dataUrl.split(",");
  const mimeMatch = header?.match(/data:(.*?);/);
  const mime = mimeMatch?.[1] ?? "image/png";
  const binary = atob(base64 ?? "");
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return new Blob([bytes], { type: mime });
}

export function MatchTeamsTab({
  match,
  registrations,
  playerCards,
  isAdmin,
  groupSettings,
  venueName,
}: MatchTeamsTabProps) {
  const showRatings = groupSettings.feature_toggles.attribute_cards !== false;

  const [teamAName, setTeamAName] = React.useState(
    match.team_a_name || groupSettings.team_a_name || "Beyaz"
  );
  const [teamAColor, setTeamAColor] = React.useState(
    match.team_a_color || groupSettings.team_a_color || "#F2F6F3"
  );
  const [teamBName, setTeamBName] = React.useState(
    match.team_b_name || groupSettings.team_b_name || "Siyah"
  );
  const [teamBColor, setTeamBColor] = React.useState(
    match.team_b_color || groupSettings.team_b_color || "#1C2420"
  );

  const [assignments, setAssignments] = React.useState<AssignmentMap>(() =>
    buildInitialAssignments(registrations)
  );
  const [isDirty, setIsDirty] = React.useState(false);
  const [selectedId, setSelectedId] = React.useState<string | null>(null);
  const [rerollIndex, setRerollIndex] = React.useState(0);
  const [totalVariants, setTotalVariants] = React.useState(1);
  const [settingsOpen, setSettingsOpen] = React.useState(false);
  const [isSaving, setIsSaving] = React.useState(false);
  const [isExportingImage, setIsExportingImage] = React.useState(false);
  const [copiedWhatsApp, setCopiedWhatsApp] = React.useState(false);

  const shareCardRef = React.useRef<HTMLDivElement>(null);

  const balancerInputs = React.useMemo(
    () => buildBalancerInputs(registrations, playerCards),
    [registrations, playerCards]
  );

  const playerByRegId = React.useMemo(() => {
    const map = new Map<string, BalancerPlayerInput>();
    for (const p of balancerInputs) {
      map.set(p.registrationId, p);
    }
    return map;
  }, [balancerInputs]);

  // Keep local state synchronized with Realtime updates without clobbering active admin edits
  React.useEffect(() => {
    if (!isDirty) {
      setAssignments(buildInitialAssignments(registrations));
      setTeamAName(match.team_a_name || groupSettings.team_a_name || "Beyaz");
      setTeamAColor(
        match.team_a_color || groupSettings.team_a_color || "#F2F6F3"
      );
      setTeamBName(match.team_b_name || groupSettings.team_b_name || "Siyah");
      setTeamBColor(
        match.team_b_color || groupSettings.team_b_color || "#1C2420"
      );
      return;
    }

    // Preserve admin draft while reflecting newly promoted/cancelled main registrations
    setAssignments((prev) => {
      const next: AssignmentMap = {};
      for (const reg of registrations) {
        if (reg.status !== "main") continue;
        if (prev[reg.id]) {
          next[reg.id] = prev[reg.id]!;
        } else {
          const team: TeamSide | null =
            reg.team === "A" || reg.team === "B" ? reg.team : null;
          next[reg.id] = {
            team,
            pitchX: typeof reg.pitch_x === "number" ? reg.pitch_x : null,
            pitchY: typeof reg.pitch_y === "number" ? reg.pitch_y : null,
          };
        }
      }
      return next;
    });
  }, [
    registrations,
    match.team_a_name,
    match.team_a_color,
    match.team_b_name,
    match.team_b_color,
    groupSettings.team_a_name,
    groupSettings.team_a_color,
    groupSettings.team_b_name,
    groupSettings.team_b_color,
    isDirty,
  ]);

  // Partition main squad into Team A, Team B, and Unassigned
  const { teamAPlayers, teamBPlayers, unassignedPlayers } = React.useMemo(() => {
    const a: BalancerPlayerInput[] = [];
    const b: BalancerPlayerInput[] = [];
    const u: BalancerPlayerInput[] = [];

    for (const player of balancerInputs) {
      const slot = assignments[player.registrationId];
      if (slot?.team === "A") a.push(player);
      else if (slot?.team === "B") b.push(player);
      else u.push(player);
    }

    return {
      teamAPlayers: sortPlayersForList(a),
      teamBPlayers: sortPlayersForList(b),
      unassignedPlayers: sortPlayersForList(u),
    };
  }, [balancerInputs, assignments]);

  const hasTeamsAssigned = teamAPlayers.length > 0 || teamBPlayers.length > 0;

  // Live fairness evaluation recalculated on every auto-balance or manual swap
  const evaluation = React.useMemo(
    () => evaluateTeams(teamAPlayers, teamBPlayers),
    [teamAPlayers, teamBPlayers]
  );

  // Build resolved pitch tokens (filling in clean formation defaults for any null coords)
  const pitchTokens = React.useMemo<PitchPlayerToken[]>(() => {
    const defaultA = new Map(
      getDefaultPitchCoordinates(teamAPlayers, "A").map((c) => [
        c.registrationId,
        c,
      ])
    );
    const defaultB = new Map(
      getDefaultPitchCoordinates(teamBPlayers, "B").map((c) => [
        c.registrationId,
        c,
      ])
    );

    const tokens: PitchPlayerToken[] = [];
    for (const p of teamAPlayers) {
      const saved = assignments[p.registrationId];
      const fallback = defaultA.get(p.registrationId);
      const validSavedY =
        saved?.pitchY !== null &&
        saved?.pitchY !== undefined &&
        saved.pitchY <= 50;
      tokens.push({
        registrationId: p.registrationId,
        memberId: p.memberId,
        displayName: p.displayName,
        position: p.position,
        slotType: p.slotType,
        shirtNumber: p.shirtNumber ?? null,
        overall: p.overall,
        team: "A",
        pitchX: saved?.pitchX ?? fallback?.pitch_x ?? 50,
        pitchY: validSavedY
          ? (saved?.pitchY as number)
          : (fallback?.pitch_y ?? 26),
        isGuest: Boolean(p.isGuest),
      });
    }

    for (const p of teamBPlayers) {
      const saved = assignments[p.registrationId];
      const fallback = defaultB.get(p.registrationId);
      const validSavedY =
        saved?.pitchY !== null &&
        saved?.pitchY !== undefined &&
        saved.pitchY >= 50;
      tokens.push({
        registrationId: p.registrationId,
        memberId: p.memberId,
        displayName: p.displayName,
        position: p.position,
        slotType: p.slotType,
        shirtNumber: p.shirtNumber ?? null,
        overall: p.overall,
        team: "B",
        pitchX: saved?.pitchX ?? fallback?.pitch_x ?? 50,
        pitchY: validSavedY
          ? (saved?.pitchY as number)
          : (fallback?.pitch_y ?? 74),
        isGuest: Boolean(p.isGuest),
      });
    }

    return tokens;
  }, [teamAPlayers, teamBPlayers, assignments]);

  const tokenByRegId = React.useMemo(() => {
    const map = new Map<string, PitchPlayerToken>();
    for (const t of pitchTokens) {
      map.set(t.registrationId, t);
    }
    return map;
  }, [pitchTokens]);

  const applyBalancedSplit = React.useCallback(
    (variantIndex: number, isReroll: boolean) => {
      if (balancerInputs.length < 2) {
        toast.error("Takım kurmak için en az 2 asil oyuncu gerekli.");
        return;
      }

      const result = balanceTeams(balancerInputs, {
        rerollVariantIndex: variantIndex,
      });

      const coordsA = getDefaultPitchCoordinates(result.teamA.players, "A");
      const coordsB = getDefaultPitchCoordinates(result.teamB.players, "B");

      const next: AssignmentMap = {};
      for (const c of coordsA) {
        next[c.registrationId] = {
          team: "A",
          pitchX: c.pitch_x,
          pitchY: c.pitch_y,
        };
      }
      for (const c of coordsB) {
        next[c.registrationId] = {
          team: "B",
          pitchX: c.pitch_x,
          pitchY: c.pitch_y,
        };
      }

      setAssignments(next);
      setRerollIndex(result.variantIndex);
      setTotalVariants(result.totalVariants);
      setSelectedId(null);
      setIsDirty(true);

      if (isReroll) {
        if (result.totalVariants <= 1) {
          toast.message("Bu kadro için tek optimum dağılım bulunuyor.");
        } else {
          toast.success(
            `Alternatif ${result.variantIndex + 1}/${result.totalVariants} · Denge %${result.fairnessPercent}`
          );
        }
      } else {
        toast.success(
          `Dengeli takımlar kuruldu · Denge %${result.fairnessPercent}`
        );
      }
    },
    [balancerInputs]
  );

  const handleAutoBalance = () => applyBalancedSplit(0, false);

  const handleReroll = () => {
    const nextIndex = totalVariants > 1 ? (rerollIndex + 1) % totalVariants : 1;
    applyBalancedSplit(nextIndex, true);
  };

  const handleResetFormation = () => {
    if (!hasTeamsAssigned) return;
    const coordsA = getDefaultPitchCoordinates(teamAPlayers, "A");
    const coordsB = getDefaultPitchCoordinates(teamBPlayers, "B");

    setAssignments((prev) => {
      const next = { ...prev };
      for (const c of coordsA) {
        next[c.registrationId] = {
          team: "A",
          pitchX: c.pitch_x,
          pitchY: c.pitch_y,
        };
      }
      for (const c of coordsB) {
        next[c.registrationId] = {
          team: "B",
          pitchX: c.pitch_x,
          pitchY: c.pitch_y,
        };
      }
      return next;
    });
    setIsDirty(true);
    toast.success("Saha dizilişi mevkilere göre düzenlendi.");
  };

  const handleSelectPlayer = React.useCallback(
    (registrationId: string) => {
      if (!isAdmin) return;

      if (!selectedId) {
        setSelectedId(registrationId);
        return;
      }

      if (selectedId === registrationId) {
        setSelectedId(null);
        return;
      }

      const firstPlayer = playerByRegId.get(selectedId);
      const secondPlayer = playerByRegId.get(registrationId);
      if (!firstPlayer || !secondPlayer) {
        setSelectedId(null);
        return;
      }

      const firstToken = tokenByRegId.get(selectedId);
      const secondToken = tokenByRegId.get(registrationId);

      setAssignments((prev) => {
        const firstSlot = prev[selectedId] ?? {
          team: null,
          pitchX: null,
          pitchY: null,
        };
        const secondSlot = prev[registrationId] ?? {
          team: null,
          pitchX: null,
          pitchY: null,
        };

        return {
          ...prev,
          [selectedId]: {
            team: secondSlot.team,
            pitchX: secondToken?.pitchX ?? secondSlot.pitchX,
            pitchY: secondToken?.pitchY ?? secondSlot.pitchY,
          },
          [registrationId]: {
            team: firstSlot.team,
            pitchX: firstToken?.pitchX ?? firstSlot.pitchX,
            pitchY: firstToken?.pitchY ?? firstSlot.pitchY,
          },
        };
      });

      setSelectedId(null);
      setIsDirty(true);
      toast.success(
        `${firstPlayer.displayName} ↔ ${secondPlayer.displayName} takas edildi.`
      );
    },
    [isAdmin, selectedId, playerByRegId, tokenByRegId]
  );

  const handleMoveToTeam = React.useCallback(
    (registrationId: string, targetSide: TeamSide) => {
      if (!isAdmin) return;
      const player = playerByRegId.get(registrationId);
      if (!player) return;

      const currentSide = assignments[registrationId]?.team ?? null;
      if (currentSide === targetSide) {
        setSelectedId(null);
        return;
      }

      const nextA =
        targetSide === "A"
          ? [...teamAPlayers, player]
          : teamAPlayers.filter((p) => p.registrationId !== registrationId);
      const nextB =
        targetSide === "B"
          ? [...teamBPlayers, player]
          : teamBPlayers.filter((p) => p.registrationId !== registrationId);

      const coordsA = getDefaultPitchCoordinates(nextA, "A");
      const coordsB = getDefaultPitchCoordinates(nextB, "B");

      setAssignments((prev) => {
        const next = { ...prev };
        for (const c of coordsA) {
          next[c.registrationId] = {
            team: "A",
            pitchX: c.pitch_x,
            pitchY: c.pitch_y,
          };
        }
        for (const c of coordsB) {
          next[c.registrationId] = {
            team: "B",
            pitchX: c.pitch_x,
            pitchY: c.pitch_y,
          };
        }
        return next;
      });

      setSelectedId(null);
      setIsDirty(true);
      const targetName = targetSide === "A" ? teamAName : teamBName;
      toast.success(`${player.displayName}, ${targetName} takımına taşındı.`);
    },
    [
      isAdmin,
      playerByRegId,
      assignments,
      teamAPlayers,
      teamBPlayers,
      teamAName,
      teamBName,
    ]
  );

  const handleDragPlayer = React.useCallback(
    (registrationId: string, pitchX: number, pitchY: number) => {
      setAssignments((prev) => {
        const current = prev[registrationId];
        if (!current) return prev;
        return {
          ...prev,
          [registrationId]: {
            ...current,
            pitchX,
            pitchY,
          },
        };
      });
      setIsDirty(true);
    },
    []
  );

  const handlePickBibColor = (side: TeamSide, hex: string, colorName: string) => {
    if (side === "A") {
      setTeamAColor(hex);
      if (PRESET_NAMES.has(teamAName.trim().toLocaleLowerCase("tr-TR"))) {
        setTeamAName(colorName);
      }
    } else {
      setTeamBColor(hex);
      if (PRESET_NAMES.has(teamBName.trim().toLocaleLowerCase("tr-TR"))) {
        setTeamBName(colorName);
      }
    }
    setIsDirty(true);
  };

  const handleSaveAndPublish = async () => {
    if (!hasTeamsAssigned) {
      toast.error("Yayınlamak için önce takımları oluşturun.");
      return;
    }

    setIsSaving(true);
    try {
      const payloadAssignments = balancerInputs.map((player) => {
        const token = tokenByRegId.get(player.registrationId);
        const slot = assignments[player.registrationId];
        return {
          registrationId: player.registrationId,
          memberId: player.memberId,
          team: slot?.team ?? null,
          pitchX: token ? token.pitchX : (slot?.pitchX ?? null),
          pitchY: token ? token.pitchY : (slot?.pitchY ?? null),
        };
      });

      const res = await saveMatchTeamsAction({
        matchId: match.id,
        teamAName: teamAName.trim() || "Beyaz",
        teamAColor,
        teamBName: teamBName.trim() || "Siyah",
        teamBColor,
        publish: true,
        assignments: payloadAssignments,
      });

      if (!res.ok) {
        toast.error(res.error);
        return;
      }

      setIsDirty(false);
      setSelectedId(null);
      toast.success(
        res.notifiedCount > 0
          ? "Takımlar kaydedildi ve kadroya bildirim gönderildi."
          : "Takımlar başarıyla kaydedildi ve yayınlandı."
      );
    } finally {
      setIsSaving(false);
    }
  };

  const handleCopyWhatsApp = async () => {
    const draftMatch: Database["public"]["Tables"]["matches"]["Row"] = {
      ...match,
      team_a_name: teamAName.trim() || match.team_a_name,
      team_a_color: teamAColor,
      team_b_name: teamBName.trim() || match.team_b_name,
      team_b_color: teamBColor,
    };

    const draftRegistrations: MatchRegistrationWithProfile[] =
      registrations.map((reg) => {
        const slot = assignments[reg.id];
        if (!slot) return reg;
        return {
          ...reg,
          team: slot.team,
          pitch_x: slot.pitchX,
          pitch_y: slot.pitchY,
        };
      });

    const url =
      typeof window !== "undefined"
        ? `${window.location.origin}/mac/${match.id}`
        : undefined;

    const text = formatWhatsAppTeams({
      match: draftMatch,
      registrations: draftRegistrations,
      venueName,
      url,
    });

    const copied = await copyTextToClipboard(text);
    if (copied) {
      setCopiedWhatsApp(true);
      toast.success("Takımlar WhatsApp formatında kopyalandı.");
      window.setTimeout(() => setCopiedWhatsApp(false), 2000);
    } else {
      toast.error("Panoya kopyalanamadı. Tarayıcı iznini kontrol edin.");
    }
  };

  const handleShareOrDownloadImage = async () => {
    const node = shareCardRef.current;
    if (!node || !hasTeamsAssigned) return;

    setIsExportingImage(true);
    try {
      const dataUrl = await toPng(node, {
        pixelRatio: 2,
        cacheBust: true,
        backgroundColor: "#0B0F0D",
      });

      const safeTitle = match.title
        .toLocaleLowerCase("tr-TR")
        .replace(/[^a-z0-9ğüşöçı]+/g, "-")
        .replace(/^-|-$/g, "")
        .slice(0, 32);
      const fileName = `abonman-kadro-${safeTitle || "mac"}.png`;
      const blob = dataUrlToBlob(dataUrl);
      const file = new File([blob], fileName, { type: "image/png" });

      if (
        typeof navigator !== "undefined" &&
        typeof navigator.canShare === "function" &&
        navigator.canShare({ files: [file] })
      ) {
        try {
          await navigator.share({
            files: [file],
            title: `${match.title} · Takımlar`,
            text: `${teamAName} vs ${teamBName} halı saha kadroları`,
          });
          return;
        } catch (err) {
          // User closed native share sheet cleanly
          if (err instanceof Error && err.name === "AbortError") {
            return;
          }
        }
      }

      const downloadUrl = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = downloadUrl;
      link.download = fileName;
      document.body.appendChild(link);
      link.click();
      document.body.removeChild(link);
      URL.revokeObjectURL(downloadUrl);
      toast.success("Kadro görseli PNG olarak indirildi.");
    } catch {
      toast.error("Kadro görseli oluşturulamadı. Lütfen tekrar deneyin.");
    } finally {
      setIsExportingImage(false);
    }
  };

  // Empty state: not enough players in main squad
  if (balancerInputs.length < 2) {
    return (
      <EmptyState
        icon={<Users className="h-5 w-5" />}
        title="Takım kurmak için kadro bekleniyor"
        description="Dengeli takım oluşturmak için asil kadroda en az 2 oyuncu bulunmalıdır."
      />
    );
  }

  // Empty state for non-admins before teams are built
  if (!isAdmin && !hasTeamsAssigned) {
    return (
      <EmptyState
        icon={<LayoutGrid className="h-5 w-5" />}
        title="Takımlar henüz açıklanmadı"
        description="Yönetici takımları kurup yayınladığında kadrolar ve 2D saha dizilişi burada canlı olarak görünecek."
      />
    );
  }

  const fairnessBadgeVariant =
    evaluation.fairnessPercent >= 90
      ? "success"
      : evaluation.fairnessPercent >= 78
        ? "accent"
        : evaluation.fairnessPercent >= 65
          ? "waitlist"
          : "danger";

  const selectedPlayer = selectedId ? playerByRegId.get(selectedId) ?? null : null;
  const selectedTeam = selectedId ? (assignments[selectedId]?.team ?? null) : null;

  return (
    <div className="space-y-5">
      {/* Admin Command Panel */}
      {isAdmin && (
        <section
          aria-label="Takım kurma araçları"
          className="rounded-card border border-hairline bg-surface p-4 space-y-3.5"
        >
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h2 className="text-base font-semibold text-ink">
                Takım Kurucu
              </h2>
              <p className="text-xs text-ink-secondary">
                {balancerInputs.length} asil oyuncu · mevkiler ve kart puanlarına göre otomatik dengeleme
              </p>
            </div>
            {isDirty && (
              <Badge variant="waitlist" dot size="sm">
                Kaydedilmedi
              </Badge>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Button
              variant={hasTeamsAssigned ? "secondary" : "primary"}
              size="sm"
              onClick={handleAutoBalance}
            >
              <Shuffle className="h-4 w-4" aria-hidden="true" />
              <span>Dengeli Takım Kur</span>
            </Button>

            {hasTeamsAssigned && (
              <>
                <Button variant="secondary" size="sm" onClick={handleReroll}>
                  <RefreshCw className="h-4 w-4" aria-hidden="true" />
                  <span>
                    Yeniden Çek
                    {totalVariants > 1
                      ? ` (${rerollIndex + 1}/${totalVariants})`
                      : ""}
                  </span>
                </Button>

                <Button
                  variant="ghost"
                  size="sm"
                  onClick={handleResetFormation}
                >
                  <LayoutGrid className="h-4 w-4" aria-hidden="true" />
                  <span>Dizilişi Sıfırla</span>
                </Button>
              </>
            )}

            <Button
              variant="ghost"
              size="sm"
              onClick={() => setSettingsOpen(true)}
            >
              <Palette className="h-4 w-4" aria-hidden="true" />
              <span>Takım Adı &amp; Yelek</span>
            </Button>
          </div>

          {hasTeamsAssigned && (
            <div className="flex flex-wrap items-center justify-between gap-3 border-t border-hairline pt-3">
              <p className="text-xs text-ink-muted">
                Yayınlandığında maç durumu güncellenir ve asil kadroya bildirim gider.
              </p>
              <Button
                variant="primary"
                size="sm"
                loading={isSaving}
                loadingText="Yayınlanıyor..."
                onClick={handleSaveAndPublish}
              >
                <Save className="h-4 w-4" aria-hidden="true" />
                <span>Takımları Kaydet &amp; Yayınla</span>
              </Button>
            </div>
          )}
        </section>
      )}

      {/* Main Content once teams are populated */}
      {!hasTeamsAssigned ? (
        <EmptyState
          icon={<Shuffle className="h-5 w-5" />}
          title="Takımlar henüz dağıtılmadı"
          description="Yukarıdaki Dengeli Takım Kur düğmesiyle kalecileri, mevkileri ve oyuncu puanlarını otomatik dengeleyebilirsin."
          action={
            <Button variant="primary" onClick={handleAutoBalance}>
              <Shuffle className="h-4 w-4" aria-hidden="true" />
              <span>Dengeli Takım Kur</span>
            </Button>
          }
        />
      ) : (
        <>
          {/* Fairness & Matchup Summary Strip */}
          <section
            aria-label="Takım dengesi özeti"
            className="rounded-card border border-hairline bg-surface"
          >
            <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3.5">
              {/* Team A Summary */}
              <div className="flex min-w-0 items-center gap-2.5">
                <span
                  className="h-4 w-4 shrink-0 rounded-full border-2"
                  style={{
                    backgroundColor: teamAColor,
                    borderColor: getBibRingColor(teamAColor),
                  }}
                  aria-hidden="true"
                />
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5">
                    <span className="truncate text-sm font-semibold text-ink">
                      {teamAName}
                    </span>
                    <span className="text-xs text-ink-muted tabular-nums">
                      ({evaluation.teamA.count})
                    </span>
                  </div>
                  <div className="text-xs text-ink-secondary tabular-nums">
                    {showRatings ? `Ort. ${evaluation.teamA.avgGen.toFixed(1)}` : ""}
                    {showRatings ? " · " : ""}
                    {evaluation.teamA.positions.KL}KL{" "}
                    {evaluation.teamA.positions.DEF}D{" "}
                    {evaluation.teamA.positions.ORT}O{" "}
                    {evaluation.teamA.positions.FOR}F
                  </div>
                </div>
              </div>

              {/* Fairness Pill */}
              <div className="flex items-center gap-2">
                <Badge variant={fairnessBadgeVariant} size="md">
                  Denge %{evaluation.fairnessPercent}
                  {showRatings && (
                    <span className="opacity-85">
                      · {evaluation.teamA.avgGen.toFixed(1)} vs{" "}
                      {evaluation.teamB.avgGen.toFixed(1)}
                    </span>
                  )}
                </Badge>
              </div>

              {/* Team B Summary */}
              <div className="flex min-w-0 items-center gap-2.5 sm:text-right">
                <span
                  className="h-4 w-4 shrink-0 rounded-full border-2 sm:order-2"
                  style={{
                    backgroundColor: teamBColor,
                    borderColor: getBibRingColor(teamBColor),
                  }}
                  aria-hidden="true"
                />
                <div className="min-w-0 sm:order-1">
                  <div className="flex items-center gap-1.5 sm:justify-end">
                    <span className="truncate text-sm font-semibold text-ink">
                      {teamBName}
                    </span>
                    <span className="text-xs text-ink-muted tabular-nums">
                      ({evaluation.teamB.count})
                    </span>
                  </div>
                  <div className="text-xs text-ink-secondary tabular-nums">
                    {showRatings ? `Ort. ${evaluation.teamB.avgGen.toFixed(1)}` : ""}
                    {showRatings ? " · " : ""}
                    {evaluation.teamB.positions.KL}KL{" "}
                    {evaluation.teamB.positions.DEF}D{" "}
                    {evaluation.teamB.positions.ORT}O{" "}
                    {evaluation.teamB.positions.FOR}F
                  </div>
                </div>
              </div>
            </div>

            {/* Active Tap-to-Swap Banner */}
            {isAdmin && selectedPlayer && (
              <div className="flex flex-wrap items-center justify-between gap-2 border-t border-accent-border bg-accent-subtle px-4 py-2.5 text-xs">
                <div className="flex items-center gap-2 text-ink">
                  <ArrowLeftRight
                    className="h-3.5 w-3.5 shrink-0 text-accent"
                    aria-hidden="true"
                  />
                  <span>
                    <strong className="font-semibold">
                      {selectedPlayer.displayName}
                    </strong>{" "}
                    seçildi — takas etmek için başka bir oyuncuya veya karşı takıma dokun.
                  </span>
                </div>
                <button
                  type="button"
                  onClick={() => setSelectedId(null)}
                  className="pressable inline-flex items-center gap-1 rounded-[7px] px-2 py-1 font-medium text-ink-secondary hover:bg-surface-2 hover:text-ink"
                >
                  <X className="h-3.5 w-3.5" aria-hidden="true" />
                  <span>İptal</span>
                </button>
              </div>
            )}
          </section>

          {/* Interactive 2D Tactical Pitch */}
          <section
            aria-label="2D taktik saha dizilişi"
            className="rounded-card border border-hairline bg-surface p-4"
          >
            <TacticalPitch
              players={pitchTokens}
              teamAName={teamAName}
              teamAColor={teamAColor}
              teamBName={teamBName}
              teamBColor={teamBColor}
              isAdmin={isAdmin}
              showRatings={showRatings}
              selectedRegistrationId={selectedId}
              onSelectPlayer={handleSelectPlayer}
              onMovePlayer={handleDragPlayer}
            />
          </section>

          {/* Unassigned Main Players (e.g., joined late after teams were built) */}
          {unassignedPlayers.length > 0 && (
            <section
              aria-label="Takımsız asil oyuncular"
              className="rounded-card border border-waitlist-border bg-surface p-4 space-y-2.5"
            >
              <div className="flex items-center justify-between gap-2">
                <h3 className="text-sm font-semibold text-ink">
                  Takıma Atanmamış Oyuncular ({unassignedPlayers.length})
                </h3>
                <Badge variant="waitlist" size="sm">
                  Atama Bekliyor
                </Badge>
              </div>
              <div className="divide-y divide-hairline">
                {unassignedPlayers.map((player) => (
                  <div
                    key={player.registrationId}
                    className="flex flex-wrap items-center justify-between gap-2 py-2.5 first:pt-1 last:pb-0"
                  >
                    <div className="flex items-center gap-2.5 min-w-0">
                      <PositionBadge
                        position={
                          player.slotType === "gk" ? "KL" : player.position
                        }
                        size="sm"
                      />
                      <span className="truncate text-sm font-medium text-ink">
                        {player.displayName}
                      </span>
                      {showRatings && (
                        <span className="font-scoreboard text-sm font-bold text-ink-secondary tabular-nums">
                          {player.overall}
                        </span>
                      )}
                    </div>
                    {isAdmin && (
                      <div className="flex items-center gap-1.5">
                        <Button
                          variant="secondary"
                          size="sm"
                          onClick={() =>
                            handleMoveToTeam(player.registrationId, "A")
                          }
                        >
                          {teamAName}&apos;a Ekle
                        </Button>
                        <Button
                          variant="secondary"
                          size="sm"
                          onClick={() =>
                            handleMoveToTeam(player.registrationId, "B")
                          }
                        >
                          {teamBName}&apos;a Ekle
                        </Button>
                      </div>
                    )}
                  </div>
                ))}
              </div>
            </section>
          )}

          {/* Side-by-Side Squad Buckets (Flat Hairline Panels, Zero Nested Cards) */}
          <section
            aria-label="Takım listeleri"
            className="overflow-hidden rounded-card border border-hairline bg-surface"
          >
            <div className="grid grid-cols-1 divide-y divide-hairline md:grid-cols-2 md:divide-x md:divide-y-0">
              {(
                [
                  {
                    side: "A" as const,
                    name: teamAName,
                    color: teamAColor,
                    stats: evaluation.teamA,
                    players: teamAPlayers,
                  },
                  {
                    side: "B" as const,
                    name: teamBName,
                    color: teamBColor,
                    stats: evaluation.teamB,
                    players: teamBPlayers,
                  },
                ] as const
              ).map((bucket) => {
                const canAcceptSelected =
                  isAdmin && selectedId !== null && selectedTeam !== bucket.side;

                return (
                  <div key={bucket.side} className="flex flex-col">
                    {/* Bucket Header */}
                    <div className="flex items-center justify-between gap-2 border-b border-hairline bg-surface-2/60 px-4 py-3">
                      <div className="flex min-w-0 items-center gap-2.5">
                        <span
                          className="h-3.5 w-3.5 shrink-0 rounded-full border-2"
                          style={{
                            backgroundColor: bucket.color,
                            borderColor: getBibRingColor(bucket.color),
                          }}
                          aria-hidden="true"
                        />
                        <h3 className="truncate text-sm font-semibold text-ink">
                          {bucket.name}
                        </h3>
                        <span className="text-xs text-ink-muted tabular-nums">
                          {bucket.players.length} oyuncu
                        </span>
                      </div>

                      <div className="flex items-center gap-2">
                        {canAcceptSelected ? (
                          <button
                            type="button"
                            onClick={() =>
                              selectedId &&
                              handleMoveToTeam(selectedId, bucket.side)
                            }
                            className="pressable inline-flex h-7 items-center gap-1 rounded-[7px] border border-accent-border bg-accent-subtle px-2.5 text-xs font-semibold text-accent"
                          >
                            <span>Buraya Taşı</span>
                          </button>
                        ) : (
                          showRatings && (
                            <span className="font-scoreboard text-base font-bold text-ink-secondary tabular-nums">
                              GEN {bucket.stats.avgGen.toFixed(1)}
                            </span>
                          )
                        )}
                      </div>
                    </div>

                    {/* Player Rows */}
                    <ul className="divide-y divide-hairline">
                      {bucket.players.map((player) => {
                        const isSelected = selectedId === player.registrationId;
                        const isGk =
                          player.slotType === "gk" || player.position === "KL";

                        const rowInner = (
                          <>
                            <span
                              className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full border font-scoreboard text-xs font-bold tabular-nums"
                              style={{
                                backgroundColor: bucket.color,
                                color: getContrastInk(bucket.color),
                                borderColor: isGk
                                  ? "#56B4E9"
                                  : getBibRingColor(bucket.color),
                              }}
                            >
                              {player.shirtNumber !== null
                                ? player.shirtNumber
                                : getInitials(player.displayName)}
                            </span>

                            <span className="min-w-0 flex-1 text-left">
                              <span className="flex items-center gap-1.5">
                                <span className="truncate text-sm font-medium text-ink">
                                  {player.displayName}
                                </span>
                                {player.isGuest && (
                                  <Badge variant="neutral" size="sm">
                                    Misafir
                                  </Badge>
                                )}
                              </span>
                            </span>

                            <span className="flex shrink-0 items-center gap-2">
                              {player.slotType === "gk" && (
                                <Shield
                                  className="h-3.5 w-3.5 text-info"
                                  aria-label="Kaleci kotası"
                                />
                              )}
                              <PositionBadge
                                position={
                                  player.slotType === "gk"
                                    ? "KL"
                                    : player.position
                                }
                                size="sm"
                              />
                              {showRatings && (
                                <span className="w-7 text-right font-scoreboard text-base font-bold text-ink tabular-nums">
                                  {player.overall}
                                </span>
                              )}
                            </span>
                          </>
                        );

                        return (
                          <li key={player.registrationId}>
                            {isAdmin ? (
                              <button
                                type="button"
                                onClick={() =>
                                  handleSelectPlayer(player.registrationId)
                                }
                                aria-pressed={isSelected}
                                className={cn(
                                  "pressable flex w-full items-center gap-3 px-4 py-2.5",
                                  isSelected
                                    ? "bg-accent-subtle text-ink"
                                    : "bg-transparent hover:bg-surface-2/75"
                                )}
                              >
                                {rowInner}
                              </button>
                            ) : (
                              <Link
                                href={`/oyuncu/${player.memberId}`}
                                className="pressable flex w-full items-center gap-3 px-4 py-2.5 hover:bg-surface-2/75"
                              >
                                {rowInner}
                              </Link>
                            )}
                          </li>
                        );
                      })}
                    </ul>
                  </div>
                );
              })}
            </div>
          </section>

          {/* Sharing Actions Bar (WhatsApp Text + PNG Lineup Card) */}
          <section
            aria-label="Kadro paylaşımı"
            className="flex flex-wrap items-center gap-2.5"
          >
            <Button
              variant="secondary"
              size="md"
              onClick={handleCopyWhatsApp}
              className="flex-1 sm:flex-none"
            >
              {copiedWhatsApp ? (
                <Check className="h-4 w-4 text-success" aria-hidden="true" />
              ) : (
                <Copy className="h-4 w-4" aria-hidden="true" />
              )}
              <span>
                {copiedWhatsApp ? "Kopyalandı" : "WhatsApp'a Kopyala"}
              </span>
            </Button>

            <Button
              variant="secondary"
              size="md"
              loading={isExportingImage}
              loadingText="Hazırlanıyor..."
              onClick={handleShareOrDownloadImage}
              className="flex-1 sm:flex-none"
            >
              <Share2 className="h-4 w-4 sm:hidden" aria-hidden="true" />
              <Download className="hidden h-4 w-4 sm:inline" aria-hidden="true" />
              <span>Kadro Görseli Paylaş / İndir</span>
            </Button>
          </section>
        </>
      )}

      {/* Team Names & Halı Saha Bib Color Sheet (Admin Only) */}
      <Sheet
        open={settingsOpen}
        onOpenChange={setSettingsOpen}
        title="Takım Adı ve Yelek Rengi"
        description="Maça özel takım adlarını ve halı saha yelek renklerini belirle."
        footer={
          <Button variant="primary" onClick={() => setSettingsOpen(false)}>
            Tamam
          </Button>
        }
      >
        <div className="space-y-5 py-1">
          {/* Team A Config */}
          <div className="space-y-3">
            <Input
              label="1. Takım Adı"
              value={teamAName}
              maxLength={40}
              onChange={(e) => {
                setTeamAName(e.target.value);
                setIsDirty(true);
              }}
              placeholder="Örn: Beyaz"
            />
            <div>
              <p className="mb-2 text-xs font-medium text-ink-secondary">
                1. Takım Yelek Rengi
              </p>
              <div className="flex flex-wrap gap-2">
                {BIB_COLOR_PRESETS.map((preset) => {
                  const active =
                    teamAColor.toLowerCase() === preset.hex.toLowerCase();
                  return (
                    <button
                      key={`a-${preset.hex}`}
                      type="button"
                      onClick={() =>
                        handlePickBibColor("A", preset.hex, preset.name)
                      }
                      aria-label={`1. takım yelek rengi: ${preset.name}`}
                      aria-pressed={active}
                      className={cn(
                        "pressable inline-flex h-9 items-center gap-2 rounded-control border px-2.5 text-xs font-medium",
                        active
                          ? "border-accent bg-accent-subtle text-ink"
                          : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong"
                      )}
                    >
                      <span
                        className="flex h-4 w-4 items-center justify-center rounded-full border"
                        style={{
                          backgroundColor: preset.hex,
                          borderColor: preset.ring,
                          color: getContrastInk(preset.hex),
                        }}
                      >
                        {active && <Check className="h-2.5 w-2.5" />}
                      </span>
                      <span>{preset.name}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          </div>

          <div className="border-t border-hairline" />

          {/* Team B Config */}
          <div className="space-y-3">
            <Input
              label="2. Takım Adı"
              value={teamBName}
              maxLength={40}
              onChange={(e) => {
                setTeamBName(e.target.value);
                setIsDirty(true);
              }}
              placeholder="Örn: Siyah"
            />
            <div>
              <p className="mb-2 text-xs font-medium text-ink-secondary">
                2. Takım Yelek Rengi
              </p>
              <div className="flex flex-wrap gap-2">
                {BIB_COLOR_PRESETS.map((preset) => {
                  const active =
                    teamBColor.toLowerCase() === preset.hex.toLowerCase();
                  return (
                    <button
                      key={`b-${preset.hex}`}
                      type="button"
                      onClick={() =>
                        handlePickBibColor("B", preset.hex, preset.name)
                      }
                      aria-label={`2. takım yelek rengi: ${preset.name}`}
                      aria-pressed={active}
                      className={cn(
                        "pressable inline-flex h-9 items-center gap-2 rounded-control border px-2.5 text-xs font-medium",
                        active
                          ? "border-accent bg-accent-subtle text-ink"
                          : "border-hairline bg-surface-2 text-ink-secondary hover:border-strong"
                      )}
                    >
                      <span
                        className="flex h-4 w-4 items-center justify-center rounded-full border"
                        style={{
                          backgroundColor: preset.hex,
                          borderColor: preset.ring,
                          color: getContrastInk(preset.hex),
                        }}
                      >
                        {active && <Check className="h-2.5 w-2.5" />}
                      </span>
                      <span>{preset.name}</span>
                    </button>
                  );
                })}
              </div>
            </div>
          </div>
        </div>
      </Sheet>

      {/* Off-screen PNG Export Card */}
      {hasTeamsAssigned && (
        <div
          aria-hidden="true"
          className="pointer-events-none fixed -left-[9999px] top-0"
        >
          <ShareableLineupCard
            ref={shareCardRef}
            match={match}
            venueName={venueName}
            teamAName={teamAName}
            teamAColor={teamAColor}
            teamBName={teamBName}
            teamBColor={teamBColor}
            avgGenA={evaluation.teamA.avgGen}
            avgGenB={evaluation.teamB.avgGen}
            fairnessPercent={evaluation.fairnessPercent}
            players={pitchTokens}
            showRatings={showRatings}
          />
        </div>
      )}
    </div>
  );
}
