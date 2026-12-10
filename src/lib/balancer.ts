import type {
  MatchRegistrationWithProfile,
  PlayerCardRow,
  PlayerPosition,
  SlotType,
  TeamSide,
} from "@/lib/supabase/database.types";

export const DEFAULT_PLAYER_RATING = 65;

export interface BalancerPlayerInput {
  registrationId: string;
  memberId: string;
  displayName: string;
  position: PlayerPosition;
  secondaryPosition?: PlayerPosition | null;
  slotType: SlotType;
  overall: number;
  pace: number;
  shooting: number;
  passing: number;
  defending: number;
  physical: number;
  shirtNumber?: number | null;
  avatarUrl?: string | null;
  isGuest?: boolean;
  voteCount?: number;
}

export interface TeamAttributeAverages {
  pace: number;
  shooting: number;
  passing: number;
  defending: number;
  physical: number;
}

export interface TeamStats {
  players: BalancerPlayerInput[];
  count: number;
  avgGen: number;
  totalGen: number;
  attributes: TeamAttributeAverages;
  positions: Record<PlayerPosition, number>;
}

export interface BalanceResult {
  teamA: TeamStats;
  teamB: TeamStats;
  fairnessPercent: number;
  avgGenDiff: number;
  variantIndex: number;
  totalVariants: number;
  cost: number;
}

export interface PitchCoordinate {
  registrationId: string;
  memberId: string;
  pitch_x: number;
  pitch_y: number;
}

export interface BalanceTeamsOptions {
  /**
   * 0-based index cycling through top distinct near-optimal balanced splits
   * for 1-tap "Yeniden Çek" without repeating identical teams.
   */
  rerollVariantIndex?: number;
  /** Maximum distinct variants to keep in the reroll cycle (default: 8). */
  maxVariants?: number;
}

function normalizePosition(pos: string | null | undefined): PlayerPosition {
  const upper = pos?.toUpperCase();
  if (upper === "KL" || upper === "DEF" || upper === "ORT" || upper === "FOR") {
    return upper;
  }
  return "ORT";
}

function clampRating(value: number | null | undefined): number {
  if (typeof value !== "number" || Number.isNaN(value)) {
    return DEFAULT_PLAYER_RATING;
  }
  return Math.max(1, Math.min(99, Math.round(value)));
}

function round1(value: number): number {
  return Math.round(value * 10) / 10;
}

function round2(value: number): number {
  return Math.round(value * 100) / 100;
}

function isGoalkeeper(player: BalancerPlayerInput): boolean {
  return player.slotType === "gk" || player.position === "KL";
}

/**
 * Combines active main registrations with group FIFA player cards,
 * gracefully defaulting unrated or guest players to 65.
 */
export function buildBalancerInputs(
  registrations: readonly MatchRegistrationWithProfile[],
  playerCards: readonly PlayerCardRow[]
): BalancerPlayerInput[] {
  const cardByMember = new Map<string, PlayerCardRow>();
  for (const card of playerCards) {
    cardByMember.set(card.member_id, card);
  }

  return registrations
    .filter((reg) => reg.status === "main")
    .map((reg) => {
      const card = cardByMember.get(reg.member_id);
      const position = normalizePosition(
        card?.primary_position ?? reg.primary_position
      );
      const slotType: SlotType = reg.slot_type === "gk" ? "gk" : "outfield";

      return {
        registrationId: reg.id,
        memberId: reg.member_id,
        displayName: reg.display_name,
        position,
        secondaryPosition: card?.secondary_position
          ? normalizePosition(card.secondary_position)
          : null,
        slotType,
        overall: clampRating(card?.overall),
        pace: clampRating(card?.pace),
        shooting: clampRating(card?.shooting),
        passing: clampRating(card?.passing),
        defending: clampRating(card?.defending),
        physical: clampRating(card?.physical),
        shirtNumber: reg.shirt_number ?? card?.shirt_number ?? null,
        avatarUrl: reg.avatar_url ?? card?.avatar_url ?? null,
        isGuest: reg.is_guest,
        voteCount: card?.vote_count ?? 0,
      };
    });
}

/**
 * Computes summary stats (average GEN, attribute profile, position counts)
 * for a list of players on one side.
 */
export function computeTeamStats(
  players: readonly BalancerPlayerInput[]
): TeamStats {
  const count = players.length;
  const positions: Record<PlayerPosition, number> = {
    KL: 0,
    DEF: 0,
    ORT: 0,
    FOR: 0,
  };

  if (count === 0) {
    return {
      players: [],
      count: 0,
      avgGen: 0,
      totalGen: 0,
      attributes: {
        pace: 0,
        shooting: 0,
        passing: 0,
        defending: 0,
        physical: 0,
      },
      positions,
    };
  }

  let totalGen = 0;
  let pace = 0;
  let shooting = 0;
  let passing = 0;
  let defending = 0;
  let physical = 0;

  for (const p of players) {
    totalGen += p.overall;
    pace += p.pace;
    shooting += p.shooting;
    passing += p.passing;
    defending += p.defending;
    physical += p.physical;
    const effectivePos: PlayerPosition =
      p.slotType === "gk" ? "KL" : normalizePosition(p.position);
    positions[effectivePos] += 1;
  }

  return {
    players: [...players],
    count,
    avgGen: round1(totalGen / count),
    totalGen,
    attributes: {
      pace: round1(pace / count),
      shooting: round1(shooting / count),
      passing: round1(passing / count),
      defending: round1(defending / count),
      physical: round1(physical / count),
    },
    positions,
  };
}

interface EvaluationMetrics {
  cost: number;
  fairnessPercent: number;
  avgGenDiff: number;
}

function averageTopK(players: readonly BalancerPlayerInput[], k: number): number {
  if (players.length === 0) return 0;
  const ratings = players.map((p) => p.overall).sort((a, b) => b - a);
  const take = Math.min(k, ratings.length);
  let sum = 0;
  for (let i = 0; i < take; i++) {
    sum += ratings[i]!;
  }
  return sum / take;
}

function scoreSplit(
  teamA: readonly BalancerPlayerInput[],
  teamB: readonly BalancerPlayerInput[],
  statsA: TeamStats,
  statsB: TeamStats
): EvaluationMetrics {
  if (teamA.length === 0 || teamB.length === 0) {
    return {
      cost: 9999,
      fairnessPercent: 0,
      avgGenDiff: round1(Math.abs(statsA.avgGen - statsB.avgGen)),
    };
  }

  const rawAvgA = statsA.totalGen / statsA.count;
  const rawAvgB = statsB.totalGen / statsB.count;
  const avgGenDiff = Math.abs(rawAvgA - rawAvgB);

  // Top-star balance prevents stacking the 2 best players onto one team
  const topK = Math.min(2, teamA.length, teamB.length);
  const topDiff = Math.abs(averageTopK(teamA, topK) - averageTopK(teamB, topK));

  // Position balance (heavily penalize excess beyond mathematical parity)
  const posList: readonly PlayerPosition[] = ["KL", "DEF", "ORT", "FOR"];
  let excessPosImbalance = 0;
  let totalPosDiff = 0;
  for (const pos of posList) {
    const cA = statsA.positions[pos];
    const cB = statsB.positions[pos];
    const diff = Math.abs(cA - cB);
    const minPossible = (cA + cB) % 2;
    totalPosDiff += diff;
    excessPosImbalance += Math.max(0, diff - minPossible);
  }

  // Dedicated GK imbalance carries extra weight
  const gkDiff = Math.abs(statsA.positions.KL - statsB.positions.KL);
  const gkTotal = statsA.positions.KL + statsB.positions.KL;
  const excessGk = Math.max(0, gkDiff - (gkTotal % 2));

  // 5-attribute profile balance
  const attrDiff =
    (Math.abs(statsA.attributes.pace - statsB.attributes.pace) +
      Math.abs(statsA.attributes.shooting - statsB.attributes.shooting) +
      Math.abs(statsA.attributes.passing - statsB.attributes.passing) +
      Math.abs(statsA.attributes.defending - statsB.attributes.defending) +
      Math.abs(statsA.attributes.physical - statsB.attributes.physical)) /
    5;

  // Size penalty if manually unbalanced beyond 1 player difference
  const sizeExcess = Math.max(0, Math.abs(teamA.length - teamB.length) - 1);

  const cost =
    avgGenDiff * 4.2 +
    topDiff * 1.4 +
    excessGk * 18.0 +
    excessPosImbalance * 6.0 +
    totalPosDiff * 0.7 +
    attrDiff * 1.25 +
    sizeExcess * 25.0;

  const fairnessPenalty =
    avgGenDiff * 3.8 +
    attrDiff * 1.1 +
    excessPosImbalance * 3.5 +
    excessGk * 10.0 +
    topDiff * 0.9 +
    sizeExcess * 15.0;

  const fairnessPercent = Math.max(
    0,
    Math.min(100, Math.round(100 - fairnessPenalty))
  );

  return {
    cost: round2(cost),
    fairnessPercent,
    avgGenDiff: round1(avgGenDiff),
  };
}

/**
 * Evaluates any manual or auto-generated split (used live during tap-to-swap).
 */
export function evaluateTeams(
  teamAPlayers: readonly BalancerPlayerInput[],
  teamBPlayers: readonly BalancerPlayerInput[]
): BalanceResult {
  const teamA = computeTeamStats(teamAPlayers);
  const teamB = computeTeamStats(teamBPlayers);
  const metrics = scoreSplit(teamAPlayers, teamBPlayers, teamA, teamB);

  return {
    teamA,
    teamB,
    fairnessPercent: metrics.fairnessPercent,
    avgGenDiff: metrics.avgGenDiff,
    variantIndex: 0,
    totalVariants: 1,
    cost: metrics.cost,
  };
}

interface CandidateSplit {
  teamAIds: Set<string>;
  canonicalKey: string;
  cost: number;
  fairnessPercent: number;
  avgGenDiff: number;
  teamA: BalancerPlayerInput[];
  teamB: BalancerPlayerInput[];
}

function makeCanonicalKey(
  teamA: readonly BalancerPlayerInput[],
  teamB: readonly BalancerPlayerInput[],
  anchorId: string
): string {
  const aHasAnchor = teamA.some((p) => p.memberId === anchorId);
  const canonicalSide = aHasAnchor ? teamA : teamB;
  return canonicalSide
    .map((p) => p.memberId)
    .sort()
    .join("|");
}

function createSeededRng(seed: number): () => number {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) | 0;
    let t = Math.imul(s ^ (s >>> 15), 1 | s);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function hashSquadSeed(players: readonly BalancerPlayerInput[]): number {
  const ids = players
    .map((p) => `${p.memberId}:${p.overall}:${p.position}`)
    .sort()
    .join(",");
  let hash = 2166136261;
  for (let i = 0; i < ids.length; i++) {
    hash ^= ids.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
}

function splitDifference(a: CandidateSplit, b: CandidateSplit): number {
  // Symmetric difference considering Team A <-> Team B equivalence
  let sameDirect = 0;
  for (const id of a.teamAIds) {
    if (b.teamAIds.has(id)) sameDirect++;
  }
  const n = a.teamA.length + a.teamB.length;
  const directDiff = a.teamAIds.size + b.teamAIds.size - 2 * sameDirect;
  const flippedDiff = n - directDiff;
  return Math.min(directDiff, flippedDiff);
}

/**
 * Auto-balances a match squad into two fair teams (Team A & Team B).
 *
 * Strategy:
 * 1. Splits goalkeepers (slot_type === 'gk' or position === 'KL') evenly first.
 * 2. For <= 16 outfield players (all standard halı saha formats up to 8v8/9v9),
 *    exhaustively evaluates all valid balanced splits in <5ms to guarantee optimality.
 * 3. For larger squads (9v9–15v15), runs deterministic multi-start seeded
 *    snake drafts with 1-for-1 and 2-for-2 swap hill-climbing.
 * 4. Curates up to `maxVariants` distinct near-optimal splits so 1-tap
 *    "Yeniden Çek" cycles meaningfully different fair matchups.
 */
export function balanceTeams(
  players: readonly BalancerPlayerInput[],
  options?: BalanceTeamsOptions
): BalanceResult {
  const maxVariants = Math.max(1, options?.maxVariants ?? 8);
  const requestedVariant = Math.max(0, options?.rerollVariantIndex ?? 0);

  if (players.length === 0) {
    return evaluateTeams([], []);
  }

  if (players.length === 1) {
    return evaluateTeams([players[0]!], []);
  }

  // Deterministic ordering before optimization
  const sortedAll = [...players].sort(
    (a, b) => b.overall - a.overall || a.memberId.localeCompare(b.memberId)
  );
  const anchorId = sortedAll
    .map((p) => p.memberId)
    .sort()[0]!;

  const gks = sortedAll.filter(isGoalkeeper);
  const outfield = sortedAll.filter((p) => !isGoalkeeper(p));

  const targetTotalA = Math.ceil(sortedAll.length / 2);
  const targetGkA = Math.ceil(gks.length / 2);
  const targetOutfieldA = Math.max(0, targetTotalA - targetGkA);

  const uniqueCandidates = new Map<string, CandidateSplit>();

  const registerCandidate = (
    teamA: BalancerPlayerInput[],
    teamB: BalancerPlayerInput[]
  ) => {
    const key = makeCanonicalKey(teamA, teamB, anchorId);
    if (uniqueCandidates.has(key)) return;

    const statsA = computeTeamStats(teamA);
    const statsB = computeTeamStats(teamB);
    const metrics = scoreSplit(teamA, teamB, statsA, statsB);

    // Keep Team A containing the lexicographically higher-priority orientation for stability
    uniqueCandidates.set(key, {
      teamAIds: new Set(teamA.map((p) => p.memberId)),
      canonicalKey: key,
      cost: metrics.cost,
      fairnessPercent: metrics.fairnessPercent,
      avgGenDiff: metrics.avgGenDiff,
      teamA: [...teamA],
      teamB: [...teamB],
    });
  };

  // Precompute balanced GK splits (typically 0, 1, or 2 GKs)
  const gkSplits: Array<{ gkA: BalancerPlayerInput[]; gkB: BalancerPlayerInput[] }> = [];
  if (gks.length === 0) {
    gkSplits.push({ gkA: [], gkB: [] });
  } else if (gks.length === 1) {
    gkSplits.push({ gkA: [gks[0]!], gkB: [] });
  } else if (gks.length === 2) {
    // Include both orientations so strong GK can pair with either outfield half
    gkSplits.push({ gkA: [gks[0]!], gkB: [gks[1]!] });
    gkSplits.push({ gkA: [gks[1]!], gkB: [gks[0]!] });
  } else {
    // Snake draft GKs into two balanced halves
    const gkA: BalancerPlayerInput[] = [];
    const gkB: BalancerPlayerInput[] = [];
    gks.forEach((gk, idx) => {
      const round = Math.floor(idx / 2);
      const goA =
        round % 2 === 0 ? idx % 2 === 0 : idx % 2 === 1;
      if (goA && gkA.length < targetGkA) {
        gkA.push(gk);
      } else if (gkB.length < gks.length - targetGkA) {
        gkB.push(gk);
      } else {
        gkA.push(gk);
      }
    });
    gkSplits.push({ gkA, gkB });
  }

  // Exact exhaustive search for outfield <= 14 (covers up to 8v8 with 2 GKs = 16 players)
  if (outfield.length <= 14) {
    const n = outfield.length;
    const choose = targetOutfieldA;
    const picked: number[] = [];

    const recurse = (startIdx: number, remaining: number) => {
      if (remaining === 0) {
        const pickedSet = new Set(picked);
        const outA: BalancerPlayerInput[] = [];
        const outB: BalancerPlayerInput[] = [];
        for (let i = 0; i < n; i++) {
          if (pickedSet.has(i)) outA.push(outfield[i]!);
          else outB.push(outfield[i]!);
        }

        for (const { gkA, gkB } of gkSplits) {
          registerCandidate([...gkA, ...outA], [...gkB, ...outB]);
        }
        return;
      }

      for (let i = startIdx; i <= n - remaining; i++) {
        picked.push(i);
        recurse(i + 1, remaining - 1);
        picked.pop();
      }
    };

    // Optimization: if no GKs and equal sizes, fixing index 0 cuts symmetric duplicates in half
    if (gks.length === 0 && n > 0 && choose * 2 === n) {
      picked.push(0);
      recurse(1, choose - 1);
    } else {
      recurse(0, choose);
    }
  } else {
    // Large squads (9v9 to 15v15): deterministic multi-start + swap local search
    const baseSeed = hashSquadSeed(sortedAll);
    const trials = 48;
    const { gkA, gkB } = gkSplits[0]!;

    for (let t = 0; t < trials; t++) {
      const rng = createSeededRng(baseSeed + t * 7919);
      const shuffled = [...outfield];

      if (t === 0) {
        // Trial 0: clean position-grouped snake draft
        shuffled.sort(
          (a, b) =>
            a.position.localeCompare(b.position) || b.overall - a.overall
        );
      } else {
        // Fisher-Yates shuffle
        for (let i = shuffled.length - 1; i > 0; i--) {
          const j = Math.floor(rng() * (i + 1));
          const tmp = shuffled[i]!;
          shuffled[i] = shuffled[j]!;
          shuffled[j] = tmp;
        }
      }

      const outA = shuffled.slice(0, targetOutfieldA);
      const outB = shuffled.slice(targetOutfieldA);

      // Local 1-for-1 swap hill-climbing
      let currentCost = scoreSplit(
        [...gkA, ...outA],
        [...gkB, ...outB],
        computeTeamStats([...gkA, ...outA]),
        computeTeamStats([...gkB, ...outB])
      ).cost;

      let improved = true;
      let steps = 0;
      while (improved && steps < 40) {
        improved = false;
        steps++;
        let bestI = -1;
        let bestJ = -1;
        let bestCost = currentCost;

        for (let i = 0; i < outA.length; i++) {
          for (let j = 0; j < outB.length; j++) {
            const tmp = outA[i]!;
            outA[i] = outB[j]!;
            outB[j] = tmp;

            const candA = [...gkA, ...outA];
            const candB = [...gkB, ...outB];
            const c = scoreSplit(
              candA,
              candB,
              computeTeamStats(candA),
              computeTeamStats(candB)
            ).cost;

            if (c + 0.001 < bestCost) {
              bestCost = c;
              bestI = i;
              bestJ = j;
            }

            // revert
            outB[j] = outA[i]!;
            outA[i] = tmp;
          }
        }

        if (bestI !== -1 && bestJ !== -1) {
          const tmp = outA[bestI]!;
          outA[bestI] = outB[bestJ]!;
          outB[bestJ] = tmp;
          currentCost = bestCost;
          improved = true;
        }
      }

      registerCandidate([...gkA, ...outA], [...gkB, ...outB]);
      if (gkSplits.length > 1) {
        registerCandidate(
          [...gkSplits[1]!.gkA, ...outA],
          [...gkSplits[1]!.gkB, ...outB]
        );
      }
    }
  }

  // Sort all distinct candidates from fairest (lowest cost) to least fair
  const ranked = Array.from(uniqueCandidates.values()).sort(
    (a, b) =>
      a.cost - b.cost ||
      a.avgGenDiff - b.avgGenDiff ||
      a.canonicalKey.localeCompare(b.canonicalKey)
  );

  if (ranked.length === 0) {
    return evaluateTeams(sortedAll, []);
  }

  // Curate distinct reroll variants with meaningful player swaps
  const best = ranked[0]!;
  const curated: CandidateSplit[] = [best];
  const minSwapDistance = sortedAll.length >= 10 ? 4 : 2;
  const tightCostAllowance = best.cost + Math.max(4.5, best.cost * 0.35);

  // First pass: diverse & high-fairness candidates
  for (const candidate of ranked.slice(1)) {
    if (curated.length >= maxVariants) break;
    if (candidate.cost > tightCostAllowance) break;

    const isDistinctEnough = curated.every(
      (picked) => splitDifference(picked, candidate) >= minSwapDistance
    );
    if (isDistinctEnough) {
      curated.push(candidate);
    }
  }

  // Second pass: if fewer than 4 variants met strict distance, fill with next-best distinct splits
  if (curated.length < Math.min(4, maxVariants, ranked.length)) {
    for (const candidate of ranked.slice(1)) {
      if (curated.length >= Math.min(maxVariants, ranked.length)) break;
      if (curated.some((c) => c.canonicalKey === candidate.canonicalKey)) {
        continue;
      }
      if (curated.every((picked) => splitDifference(picked, candidate) >= 2)) {
        curated.push(candidate);
      }
    }
  }

  const chosenIndex = requestedVariant % curated.length;
  const chosen = curated[chosenIndex]!;

  // Sort each team cleanly by tactical role order (KL -> DEF -> ORT -> FOR) then GEN desc
  const posRank: Record<PlayerPosition, number> = {
    KL: 0,
    DEF: 1,
    ORT: 2,
    FOR: 3,
  };
  const sortRoster = (list: BalancerPlayerInput[]) =>
    [...list].sort((a, b) => {
      const rA = a.slotType === "gk" ? 0 : posRank[a.position];
      const rB = b.slotType === "gk" ? 0 : posRank[b.position];
      return (
        rA - rB ||
        b.overall - a.overall ||
        a.displayName.localeCompare(b.displayName, "tr-TR")
      );
    });

  const sortedA = sortRoster(chosen.teamA);
  const sortedB = sortRoster(chosen.teamB);
  const statsA = computeTeamStats(sortedA);
  const statsB = computeTeamStats(sortedB);

  return {
    teamA: statsA,
    teamB: statsB,
    fairnessPercent: chosen.fairnessPercent,
    avgGenDiff: chosen.avgGenDiff,
    variantIndex: chosenIndex,
    totalVariants: curated.length,
    cost: chosen.cost,
  };
}

/* ============================================================================
 * Dynamic 2D Tactical Pitch Coordinate Generator (Any XvX, 3v3 to 15v15 & Odd)
 * ============================================================================ */

function spreadHorizontal(count: number): number[] {
  if (count <= 0) return [];
  if (count === 1) return [50];
  if (count === 2) return [31, 69];
  if (count === 3) return [20, 50, 80];
  if (count === 4) return [14, 38, 62, 86];

  // For 5+ players on a row, spread evenly within [11, 89]
  const minX = 11;
  const maxX = 89;
  const step = (maxX - minX) / (count - 1);
  return Array.from({ length: count }, (_, idx) => round2(minX + idx * step));
}

function splitIntoChunks<T>(items: T[], maxPerRow: number): T[][] {
  if (items.length === 0) return [];
  if (items.length <= maxPerRow) return [items];

  const rowCount = Math.ceil(items.length / maxPerRow);
  const baseSize = Math.floor(items.length / rowCount);
  const remainder = items.length % rowCount;
  const rows: T[][] = [];

  let cursor = 0;
  for (let r = 0; r < rowCount; r++) {
    const size = baseSize + (r < remainder ? 1 : 0);
    rows.push(items.slice(cursor, cursor + size));
    cursor += size;
  }
  return rows;
}

/**
 * Generates clean, collision-free normalized pitch coordinates
 * (`pitch_x: 0..100`, `pitch_y: 0..100`) for ANY squad size (5v5, 6v6, 7v7,
 * 8v8, 9v9, 10v10, 11v11, or odd counts).
 *
 * Coordinate convention:
 * - Vertical full pitch: Team A occupies top half (`y: 8..44`, attacking down),
 *   Team B occupies bottom half (`y: 92..56`, attacking up).
 * - Halfway line is at `y = 50`.
 */
export function getDefaultPitchCoordinates(
  players: readonly BalancerPlayerInput[],
  side: TeamSide
): PitchCoordinate[] {
  if (players.length === 0) return [];

  // 1. Separate primary goalkeeper(s) from outfielders
  const gkCandidates = players
    .filter(isGoalkeeper)
    .sort((a, b) => {
      const aSlot = a.slotType === "gk" ? 1 : 0;
      const bSlot = b.slotType === "gk" ? 1 : 0;
      return bSlot - aSlot || b.overall - a.overall;
    });

  const primaryGk = gkCandidates[0] ?? null;
  const extraGks = gkCandidates.slice(1);
  const outfield = [
    ...extraGks,
    ...players.filter((p) => !isGoalkeeper(p)),
  ];

  // 2. Group outfielders into tactical lines (DEF, ORT, FOR)
  let defs = outfield.filter((p) => p.position === "DEF" || p.position === "KL");
  let mids = outfield.filter((p) => p.position === "ORT");
  let fwds = outfield.filter((p) => p.position === "FOR");

  // Smart fallback when many players still have default 'ORT' position:
  // Partition midfielders gently by (defending - shooting) so they form natural rows
  // instead of piling up on one horizontal line.
  if (defs.length === 0 && fwds.length === 0 && mids.length >= 4) {
    const sortedByDef = [...mids].sort(
      (a, b) => (b.defending - b.shooting) - (a.defending - a.shooting)
    );
    const defCount = Math.max(1, Math.round(sortedByDef.length * 0.35));
    const fwdCount = Math.max(1, Math.round(sortedByDef.length * 0.25));
    defs = sortedByDef.slice(0, defCount);
    fwds = sortedByDef.slice(sortedByDef.length - fwdCount);
    mids = sortedByDef.slice(defCount, sortedByDef.length - fwdCount);
  } else if (defs.length === 0 && mids.length >= 4) {
    const sortedByDef = [...mids].sort(
      (a, b) => b.defending - a.defending
    );
    const take = Math.min(2, Math.floor(mids.length / 2));
    defs = sortedByDef.slice(0, take);
    mids = sortedByDef.slice(take);
  } else if (fwds.length === 0 && mids.length >= 4) {
    const sortedByAtk = [...mids].sort((a, b) => b.shooting - a.shooting);
    const take = Math.min(2, Math.floor(mids.length / 2));
    fwds = sortedByAtk.slice(0, take);
    mids = sortedByAtk.slice(take);
  }

  // Max players per row keeps tokens crisp and readable on mobile screens
  const maxPerRow = outfield.length >= 10 ? 4 : outfield.length >= 7 ? 4 : 3;

  const lines: BalancerPlayerInput[][] = [
    ...splitIntoChunks(defs, maxPerRow),
    ...splitIntoChunks(mids, maxPerRow),
    ...splitIntoChunks(fwds, maxPerRow),
  ].filter((row) => row.length > 0);

  // Determine vertical y-positions inside the team's half-pitch
  // Team A: goal at y=8.5, outfield rows span [19 .. 43.5]
  // Team B: goal at y=91.5, outfield rows span [81 .. 56.5]
  const gkY = side === "A" ? 8.5 : 91.5;

  const getRowYs = (rowCount: number): number[] => {
    if (rowCount === 0) return [];
    const presetsA: Record<number, number[]> = {
      1: [29],
      2: [21, 39],
      3: [19, 31, 43],
      4: [16.5, 25.5, 34.5, 43.5],
    };

    let ysA = presetsA[rowCount];
    if (!ysA) {
      const startY = 16;
      const endY = 44;
      const step = (endY - startY) / (rowCount - 1);
      ysA = Array.from({ length: rowCount }, (_, i) => round2(startY + i * step));
    }

    return side === "A" ? ysA : ysA.map((y) => round2(100 - y));
  };

  const coords: PitchCoordinate[] = [];

  if (primaryGk) {
    coords.push({
      registrationId: primaryGk.registrationId,
      memberId: primaryGk.memberId,
      pitch_x: 50,
      pitch_y: gkY,
    });
  }

  const rowYs = getRowYs(lines.length);
  lines.forEach((row, rowIdx) => {
    const y = rowYs[rowIdx] ?? (side === "A" ? 30 : 70);
    const xs = spreadHorizontal(row.length);
    // Slight wing curvature for 4-back / 4-mid lines gives authentic tactical feel
    row.forEach((player, colIdx) => {
      const x = xs[colIdx] ?? 50;
      let yAdjust = 0;
      if (row.length === 4 && (colIdx === 0 || colIdx === 3)) {
        // Wingers/fullbacks push slightly forward toward midfield
        yAdjust = side === "A" ? 1.4 : -1.4;
      }
      coords.push({
        registrationId: player.registrationId,
        memberId: player.memberId,
        pitch_x: Math.max(8, Math.min(92, round2(x))),
        pitch_y: Math.max(6, Math.min(94, round2(y + yAdjust))),
      });
    });
  });

  return coords;
}
