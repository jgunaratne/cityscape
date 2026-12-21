import { urbanCore, preferredTier } from '../../src/shared/urbanCore.ts';
import { densities, zoneGroup } from '../../src/shared/zoning.ts';
import * as sim from '../../src/shared/sim.ts';
import type { City } from '../../src/shared/sim.ts';
import type { ToolDef } from '../../src/shared/catalog.ts';
import type { PlanSource } from '../../src/shared/protocol.ts';
import { N as WORLD_N, clamp, terrainFor } from '../../src/shared/world.ts';
import {
  buildGeminiRequest,
  isGeminiConfigured,
  normalizeModelId,
  parseGeminiChoice,
  requestChoice,
  safeWarn,
} from './geminiClient.ts';
import type {
  FetchLike,
  GeminiCandidate,
  GeminiClientOptions,
  ReserveInfo,
} from './geminiClient.ts';
export {
  buildGeminiRequest,
  isGeminiConfigured,
  normalizeModelId,
  parseGeminiChoice,
  requestChoice,
};
export type { FetchLike, GeminiCandidate, GeminiClientOptions, ReserveInfo };

export interface PlannerOptions extends GeminiClientOptions {
  tools?: readonly ToolDef[];
  reserve?: number;
  maxCandidates?: number;
  water?: (x: number, z: number) => boolean;
  bank?: (x: number, z: number) => number;
  rugged?: (x: number, z: number) => boolean;
}

export interface PlannerCandidate extends GeminiCandidate {
  tool: number;
  skip?: boolean;
}

export interface PlanTurnResult {
  tool: number | null;
  indices: number[];
  source: Exclude<PlanSource, 'template'>;
  reason: string;
}

interface TerrainHelpers {
  isWater: (x: number, z: number) => boolean;
  getBank: (x: number, z: number) => number;
  isRugged: (x: number, z: number) => boolean;
}

interface TileCoord {
  idx: number;
  x: number;
  z: number;
}

interface TypedTileCoord extends TileCoord {
  type: number;
  level?: number;
}

interface CityAnalysis {
  n: number;
  originX: number;
  originZ: number;
  centerX: number;
  centerZ: number;
  roadTiles: TypedTileCoord[];
  resTiles: TypedTileCoord[];
  comTiles: TypedTileCoord[];
  indTiles: TypedTileCoord[];
  clearAccessible: TileCoord[];
}

interface CandidateMeta {
  toolName: string;
  category: string;
  score: number;
  reason: string;
  criticalUtility?: boolean;
}

const DEFAULT_MAX_CANDIDATES = 10;

const EXTENDED_TOOL = Object.freeze({
  ONE_WAY: 12,
  AVENUE: 13,
  FREEWAY: 14,
  ELEVATED_FREEWAY: 15,
  BUS_STOP: 16,
  RAIL: 17,
  STATION: 18,
  TUNNEL: 19,
  SUBWAY_STATION: 20,
});

const ROAD_LIKE_TYPES = new Set([
  1,
  EXTENDED_TOOL.ONE_WAY,
  EXTENDED_TOOL.AVENUE,
  EXTENDED_TOOL.FREEWAY,
  47,
]);

function getGridSize(city: City | null | undefined): number {
  if (city?.type && Number.isInteger(city.type.length) && city.type.length > 0) {
    const side = Math.round(Math.sqrt(city.type.length));
    if (side * side === city.type.length) return side;
  }
  return WORLD_N || sim.N || 160;
}

function getTools(
  city: City & { tools?: readonly ToolDef[] },
  options?: PlannerOptions,
): readonly ToolDef[] {
  if (Array.isArray(options?.tools)) return options.tools;
  if (Array.isArray(city?.tools)) return city.tools;
  return sim.TOOLS;
}

function getTerrainHelpers(options?: Partial<TerrainHelpers> & PlannerOptions): TerrainHelpers {
  const fallback = terrainFor();
  const isWater = typeof options?.water === 'function' ? options.water : fallback.water;
  const getBank = typeof options?.bank === 'function' ? options.bank : fallback.bank;
  const isRugged = typeof options?.rugged === 'function' ? options.rugged : fallback.rugged;
  return { isWater, getBank, isRugged };
}

function computeReserve(
  city: City | null | undefined,
  options?: PlannerOptions,
): { reserve: number; explicit: boolean } {
  if (
    typeof options?.reserve === 'number' &&
    Number.isFinite(options.reserve) &&
    options.reserve >= 0
  ) {
    return { reserve: options.reserve, explicit: true };
  }
  const pop = city?.stats?.pop ?? 0;
  const net = city?.stats?.net ?? 0;
  const expenses = city?.stats?.expenses ?? 0;

  if (pop === 0) {
    return { reserve: 40, explicit: false };
  }
  const deficitBuffer = net < 0 ? Math.abs(net) * 6 : 0;
  const reserve = clamp(Math.round(140 + expenses * 1.2 + deficitBuffer), 140, 1000);
  return { reserve, explicit: false };
}

function hasNearbyType(
  type: Uint8Array,
  n: number,
  x: number,
  z: number,
  radius: number,
  targetType: number,
): boolean {
  const x0 = Math.max(0, x - radius);
  const x1 = Math.min(n - 1, x + radius);
  const z0 = Math.max(0, z - radius);
  const z1 = Math.min(n - 1, z + radius);
  for (let zz = z0; zz <= z1; zz++) {
    const row = zz * n;
    for (let xx = x0; xx <= x1; xx++) {
      if (type[row + xx] === targetType) return true;
    }
  }
  return false;
}

function analyzeCity(city: City, n: number, terrain: TerrainHelpers): CityAnalysis {
  const { type, level, access } = city;
  const { isWater, getBank, isRugged } = terrain;
  const roadModX = new Int32Array(5);
  const roadModZ = new Int32Array(5);
  const roadTiles: TypedTileCoord[] = [];
  const resTiles: TypedTileCoord[] = [];
  const comTiles: TypedTileCoord[] = [];
  const indTiles: TypedTileCoord[] = [];
  const clearAccessible: TileCoord[] = [];

  let sumRoadX = 0;
  let sumRoadZ = 0;

  for (let z = 0; z < n; z++) {
    const row = z * n;
    for (let x = 0; x < n; x++) {
      const idx = row + x;
      const t = type[idx];
      if (t === 0) {
        if (access[idx] === 1 && !isWater(x, z) && !isRugged(x, z)) {
          clearAccessible.push({ idx, x, z });
        }
        continue;
      }
      if (ROAD_LIKE_TYPES.has(t)) {
        roadTiles.push({ idx, x, z, type: t });
        roadModX[x % 5]++;
        roadModZ[z % 5]++;
        sumRoadX += x;
        sumRoadZ += z;
      } else if (
        t === sim.TILE.RES ||
        t === sim.TILE.MED_RES ||
        t === sim.TILE.DENSE_RES ||
        t >= 33
      ) {
        resTiles.push({ idx, x, z, type: t, level: level[idx] });
      } else if (t === sim.TILE.COM || t === sim.TILE.MED_COM || t === sim.TILE.DENSE_COM) {
        comTiles.push({ idx, x, z, type: t, level: level[idx] });
      } else if (t === sim.TILE.IND || t === 31 || t === 32) {
        indTiles.push({ idx, x, z, type: t, level: level[idx] });
      }
    }
  }

  let originX = 0;
  let originZ = 0;
  let centerX = Math.floor(n / 2);
  let centerZ = Math.floor(n / 2) - 8;

  if (roadTiles.length > 0) {
    let bestMx = 0;
    let bestMz = 0;
    for (let m = 0; m < 5; m++) {
      if (roadModX[m] > bestMx) {
        bestMx = roadModX[m];
        originX = m;
      }
      if (roadModZ[m] > bestMz) {
        bestMz = roadModZ[m];
        originZ = m;
      }
    }
    centerX = Math.round(sumRoadX / roadTiles.length);
    centerZ = Math.round(sumRoadZ / roadTiles.length);
  } else {
    // Pick dry, non-rugged anchor near map center away from river bank
    let bestScore = -Infinity;
    const mid = Math.floor(n / 2);
    for (let z = Math.max(8, mid - 25); z < Math.min(n - 8, mid + 25); z++) {
      for (let x = Math.max(8, mid - 25); x < Math.min(n - 8, mid + 25); x++) {
        if (isWater(x, z) || isRugged(x, z)) continue;
        const b = getBank ? getBank(x, z) : 10;
        if (b < 2.5) continue;
        // Prefer 5x5 patch that is mostly clear dry flat land
        let dry = 0;
        for (let dz = -2; dz <= 2; dz++) {
          for (let dx = -2; dx <= 2; dx++) {
            if (!isWater(x + dx, z + dz) && !isRugged(x + dx, z + dz)) dry++;
          }
        }
        const dist = Math.hypot(x - mid, z - (mid - 8));
        const sc = dry * 10 - dist;
        if (sc > bestScore) {
          bestScore = sc;
          centerX = x;
          centerZ = z;
        }
      }
    }
    originX = centerX % 5;
    originZ = centerZ % 5;
  }

  return {
    n,
    originX,
    originZ,
    centerX,
    centerZ,
    roadTiles,
    resTiles,
    comTiles,
    indTiles,
    clearAccessible,
  };
}

function tryAddCandidate(
  pool: PlannerCandidate[],
  seenKeys: Set<string>,
  city: City,
  reserveInfo: { reserve: number; explicit: boolean },
  tool: number,
  indices: number[],
  meta: CandidateMeta,
): PlannerCandidate | null {
  if (!Number.isInteger(tool) || tool <= 0) return null;
  if (!Array.isArray(indices) || indices.length === 0) return null;

  const q = city.quote(tool, indices);
  if (q.cleared?.length || q.error || !Array.isArray(q.tiles) || q.tiles.length === 0) {
    return null;
  }

  const maxSpend =
    meta.criticalUtility && !reserveInfo.explicit ? city.money : city.money - reserveInfo.reserve;
  if (q.cost > maxSpend) {
    return null;
  }

  const key = `${tool}:${q.tiles.join(',')}`;
  if (seenKeys.has(key)) return null;
  seenKeys.add(key);

  const candidate = {
    id: pool.length + 1,
    tool,
    toolName: meta.toolName,
    category: meta.category,
    indices: q.tiles,
    cost: q.cost,
    score: meta.score,
    reason: meta.reason,
  };
  pool.push(candidate);
  return candidate;
}

function addUtilityCandidates(
  pool: PlannerCandidate[],
  seenKeys: Set<string>,
  city: City,
  tools: readonly ToolDef[],
  analysis: CityAnalysis,
  terrain: TerrainHelpers,
  reserveInfo: { reserve: number; explicit: boolean },
): void {
  const { n, roadTiles, centerX, centerZ } = analysis;
  const { isWater, isRugged } = terrain;
  const { pop, power, water: waterCap, net } = city.stats;

  const needPower = (pop === 0 && roadTiles.length > 0 && power === 0) || power < pop;
  const wantPowerHeadroom = pop > 0 && power < pop * 1.15 && !needPower;
  const needWater = (pop === 0 && roadTiles.length > 0 && waterCap === 0) || waterCap < pop;
  const wantWaterHeadroom = pop > 0 && waterCap < pop * 1.15 && !needWater;

  const findUtilitySpot = (preferOuter: boolean): number => {
    let bestIdx = -1;
    let bestScore = -Infinity;
    for (let z = 2; z < n - 2; z++) {
      const row = z * n;
      for (let x = 2; x < n - 2; x++) {
        const idx = row + x;
        if (city.type[idx] !== 0 || isWater(x, z) || isRugged(x, z)) continue;
        const dist = Math.hypot(x - centerX, z - centerZ);
        if (dist > 40) continue;
        const hasAccess = city.access[idx] === 1;
        const nearRes = hasNearbyType(city.type, n, x, z, 2, sim.TILE.RES);
        let sc = (hasAccess ? 25 : 0) - (nearRes ? 12 : 0);
        sc += preferOuter ? clamp(dist, 0, 18) * 0.6 - Math.max(0, dist - 18) : -dist * 0.5;
        if (sc > bestScore) {
          bestScore = sc;
          bestIdx = idx;
        }
      }
    }
    return bestIdx;
  };

  if (
    (needPower || wantPowerHeadroom) &&
    tools[sim.TILE.POWER] &&
    city.peak >= tools[sim.TILE.POWER].unlock
  ) {
    const spot = findUtilitySpot(true);
    if (spot >= 0) {
      const score = needPower ? (pop === 0 ? 960 : 1250) : net >= 20 ? 560 : 340;
      // Larger cities can close a multi-turbine shortfall in one turn.
      const gap = pop * 1.15 - power;
      for (const kind of [sim.TILE.COAL, sim.TILE.NUCLEAR]) {
        const large = kind === sim.TILE.NUCLEAR;
        if (!tools[kind] || gap < (large ? 24000 : 6000) || net < (large ? 350 : 120)) continue;
        if (!large && hasNearbyType(city.type, n, spot % n, Math.floor(spot / n), 4, sim.TILE.RES))
          continue;
        tryAddCandidate(pool, seenKeys, city, reserveInfo, kind, [spot], {
          toolName: tools[kind].name,
          category: 'utility',
          score: score + (large ? 120 : 65),
          criticalUtility: needPower,
          reason: `Add a ${tools[kind].name} to supply growing demand`,
        });
      }
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.POWER, [spot], {
        toolName: tools[sim.TILE.POWER].name,
        category: 'utility',
        score,
        criticalUtility: needPower,
        reason: needPower
          ? 'Build Wind Turbine to restore power capacity above population'
          : 'Build Wind Turbine for proactive power capacity headroom',
      });
    }
  }

  if (
    (needWater || wantWaterHeadroom) &&
    tools[sim.TILE.WATER] &&
    city.peak >= tools[sim.TILE.WATER].unlock
  ) {
    const spot = findUtilitySpot(false);
    if (spot >= 0) {
      const score = needWater ? (pop === 0 ? 940 : 1230) : net >= 20 ? 540 : 320;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.WATER, [spot], {
        toolName: tools[sim.TILE.WATER].name,
        category: 'utility',
        score,
        criticalUtility: needWater,
        reason: needWater
          ? 'Build Water Tower to restore water capacity above population'
          : 'Build Water Tower for proactive water capacity headroom',
      });
    }
  }
}

function addRoadGridCandidates(
  pool: PlannerCandidate[],
  seenKeys: Set<string>,
  city: City,
  tools: readonly ToolDef[],
  analysis: CityAnalysis,
  terrain: TerrainHelpers,
  reserveInfo: { reserve: number; explicit: boolean },
): void {
  const { n, originX, originZ, centerX, centerZ, roadTiles, clearAccessible } = analysis;
  const { isWater, isRugged } = terrain;

  if (roadTiles.length === 0) {
    // Empty start: build an initial connected road spine aligned to originX/originZ
    const startX = centerX - (centerX % 5) + originX;
    const z0 = clamp(centerZ - 2, 4, n - 8);
    const line: number[] = [];
    for (let k = 0; k < 6; k++) {
      const z = z0 + k;
      if (z < n && !isWater(startX, z) && !isRugged(startX, z)) {
        line.push(z * n + startX);
      }
    }
    if (line.length >= 2) {
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.ROAD, line, {
        toolName: tools[sim.TILE.ROAD].name,
        category: 'road',
        score: 1100,
        reason: 'Lay starter road corridor on dry flat terrain to anchor the city grid',
      });
    }
    return;
  }

  const dirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
  ] as const;

  const roadCandidates: Array<{ tool: number; indices: number[]; score: number; reason: string }> =
    [];
  const tunnelCandidates: Array<{
    tool: number;
    indices: number[];
    score: number;
    reason: string;
  }> = [];

  for (const rt of roadTiles) {
    const onXLine = rt.x % 5 === originX;
    const onZLine = rt.z % 5 === originZ;
    if (!onXLine && !onZLine) continue;

    for (const [dx, dz] of dirs) {
      // Only extend along grid lines
      if (dx !== 0 && !onZLine) continue;
      if (dz !== 0 && !onXLine) continue;

      const nx = rt.x + dx;
      const nz = rt.z + dz;
      if (nx < 2 || nx >= n - 2 || nz < 2 || nz >= n - 2) continue;
      if (city.type[nz * n + nx] !== 0) continue; // already extended this direction

      const seg = [];
      let waterCount = 0;
      let ruggedCount = 0;
      let newAccessGain = 0;

      for (let step = 1; step <= 5; step++) {
        const sx = rt.x + dx * step;
        const sz = rt.z + dz * step;
        if (sx < 1 || sx >= n - 1 || sz < 1 || sz >= n - 1) break;
        const sIdx = sz * n + sx;
        if (city.type[sIdx] !== 0) {
          if (ROAD_LIKE_TYPES.has(city.type[sIdx])) break; // connects into another road
          break;
        }
        if (isWater(sx, sz)) waterCount++;
        if (isRugged(sx, sz)) ruggedCount++;
        seg.push(sIdx);

        // Estimate newly unlocked clear dry tiles around this road tile
        for (let oz = -2; oz <= 2; oz++) {
          for (let ox = -2; ox <= 2; ox++) {
            const tx = sx + ox;
            const tz = sz + oz;
            if (tx < 0 || tx >= n || tz < 0 || tz >= n) continue;
            const tIdx = tz * n + tx;
            if (
              city.type[tIdx] === 0 &&
              city.access[tIdx] === 0 &&
              !isWater(tx, tz) &&
              !isRugged(tx, tz)
            ) {
              newAccessGain++;
            }
          }
        }
      }

      if (seg.length === 0) continue;

      const endX = seg[seg.length - 1] % n;
      const endZ = Math.floor(seg[seg.length - 1] / n);
      const dist = Math.hypot(endX - centerX, endZ - centerZ);

      if (
        ruggedCount > 0 &&
        tools[EXTENDED_TOOL.TUNNEL] &&
        city.peak >= tools[EXTENDED_TOOL.TUNNEL].unlock
      ) {
        // Subway Tunnel (19) can pass beneath buildings, water, and rugged hills
        tunnelCandidates.push({
          tool: EXTENDED_TOOL.TUNNEL,
          indices: seg,
          score: 300 + newAccessGain * 4 - dist * 1.5,
          reason: 'Bore underground tunnel beneath rugged terrain to expand transit corridor',
        });
      }

      if (ruggedCount > 0) continue; // avoid surface road on rugged terrain
      if (waterCount > 0 && newAccessGain < 6) continue; // only bridge if it opens real land

      const lowRoomBonus =
        clearAccessible.length < 10 ? 280 : clearAccessible.length < 22 ? 120 : 0;
      const bridgePenalty = waterCount * 24;
      const score = 260 + lowRoomBonus + Math.min(newAccessGain, 24) * 8 - dist * 2 - bridgePenalty;

      roadCandidates.push({
        tool: sim.TILE.ROAD,
        indices: seg,
        score,
        reason:
          waterCount > 0
            ? 'Extend road bridge across river to open new buildable blocks'
            : 'Extend 5x5 connected road grid to unlock new buildable lots',
      });
    }
  }

  roadCandidates.sort((a, b) => b.score - a.score);
  for (const rc of roadCandidates.slice(0, 2)) {
    tryAddCandidate(pool, seenKeys, city, reserveInfo, rc.tool, rc.indices, {
      toolName: tools[rc.tool].name,
      category: 'road',
      score: rc.score,
      reason: rc.reason,
    });
  }

  // Optional Avenue / Freeway / Elevated Freeway if sim tools 13-15 exist and traffic warrants it
  const traffic = city.stats?.traffic ?? 0;
  const corridorToolIds = [
    EXTENDED_TOOL.AVENUE,
    EXTENDED_TOOL.FREEWAY,
    EXTENDED_TOOL.ELEVATED_FREEWAY,
  ];
  if (roadCandidates.length > 0 && (traffic >= 45 || city.stats.net >= 40)) {
    const base = roadCandidates[0];
    for (const cid of corridorToolIds) {
      if (!tools[cid] || city.peak < tools[cid].unlock) continue;
      const trafficBonus = traffic >= 60 ? 35 : -10;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, cid, base.indices, {
        toolName: tools[cid].name,
        category: 'transit_road',
        score: base.score + trafficBonus,
        reason: `Expand corridor with ${tools[cid].name} for higher traffic capacity`,
      });
      break;
    }
  }

  if (tunnelCandidates.length > 0) {
    tunnelCandidates.sort((a, b) => b.score - a.score);
    const tc = tunnelCandidates[0];
    tryAddCandidate(pool, seenKeys, city, reserveInfo, tc.tool, tc.indices, {
      toolName: tools[tc.tool].name,
      category: 'road',
      score: tc.score,
      reason: tc.reason,
    });
  }
}

function addZoneCandidates(
  pool: PlannerCandidate[],
  seenKeys: Set<string>,
  city: City,
  tools: readonly ToolDef[],
  analysis: CityAnalysis,
  terrain: TerrainHelpers,
  reserveInfo: { reserve: number; explicit: boolean },
): void {
  const { n, centerX, centerZ, clearAccessible } = analysis;
  const { getBank } = terrain;
  if (clearAccessible.length === 0) return;

  const { pop, jobs, cJobs, iJobs, demand, net, power, water: waterCap, happy } = city.stats;
  const [demandR, demandC, demandI] = demand;
  const workers = pop * 0.58;
  const utilitiesOk = pop === 0 || (power >= pop && waterCap >= pop);
  const netBoost = net < 0 ? 110 : 0;

  const scoreTile = (tile: TileCoord, kind: number): number => {
    const { x, z } = tile;
    const distCenter = Math.hypot(x - centerX, z - centerZ);
    const bankDist = getBank ? getBank(x, z) : 10;
    const nearInd = hasNearbyType(city.type, n, x, z, 4, sim.TILE.IND);
    const nearPark = hasNearbyType(city.type, n, x, z, 6, sim.TILE.PARK);
    const nearSchool = hasNearbyType(city.type, n, x, z, 12, sim.TILE.SCHOOL);
    const nearTransit = hasNearbyType(city.type, n, x, z, 10, sim.TILE.TRANSIT);
    const nearRes =
      hasNearbyType(city.type, n, x, z, 5, sim.TILE.RES) ||
      hasNearbyType(city.type, n, x, z, 5, sim.TILE.DENSE_RES);

    if (kind === sim.TILE.RES) {
      let s = 30 - distCenter * 0.8;
      if (bankDist >= 0.6 && bankDist <= 5) s += 12; // scenic waterfront
      if (nearPark) s += 16;
      if (nearSchool) s += 14;
      if (nearTransit) s += 10;
      if (nearInd && !nearPark) s -= 26; // avoid industrial smog
      return s;
    }
    if (kind === sim.TILE.COM) {
      let s = 32 - distCenter * 1.1;
      if (nearRes) s += 14;
      if (nearTransit) s += 18;
      return s;
    }
    // IND: prefer outskirts away from residential
    let s = 20 - Math.abs(distCenter - 14) * 0.8;
    if (nearRes) s -= 30;
    if (bankDist < 2) s -= 8;
    return s;
  };

  const pickCluster = (kind: number, maxTiles: number): number[] => {
    const scored = clearAccessible
      .map((t) => ({ ...t, tileScore: scoreTile(t, kind) }))
      .sort((a, b) => b.tileScore - a.tileScore);

    if (scored.length === 0) return [];
    const anchor = scored[0];
    // Cluster nearby tiles in the same local neighborhood
    const cluster = [anchor.idx];
    for (let i = 1; i < scored.length && cluster.length < maxTiles; i++) {
      const cand = scored[i];
      if (Math.hypot(cand.x - anchor.x, cand.z - anchor.z) <= 3.5) {
        cluster.push(cand.idx);
      }
    }
    return cluster;
  };

  const available = city.money - reserveInfo.reserve;
  const maxLotCount = available >= 350 ? 4 : available >= 150 ? 3 : available >= 70 ? 2 : 1;

  // Residential
  if (tools[sim.TILE.RES] && city.peak >= tools[sim.TILE.RES].unlock) {
    const resCluster = pickCluster(sim.TILE.RES, maxLotCount);
    if (resCluster.length > 0) {
      const jobSurplusBonus = jobs > workers ? 85 : jobs < workers * 0.8 ? -70 : 0;
      const bootstrapBonus = pop === 0 && power > 0 && waterCap > 0 ? 500 : 0;
      const utilityPenalty = utilitiesOk ? 0 : -240;
      const score =
        340 + demandR * 3.5 + jobSurplusBonus + bootstrapBonus + utilityPenalty + netBoost;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.RES, resCluster, {
        toolName: tools[sim.TILE.RES].name,
        category: 'zone',
        score,
        reason:
          pop === 0
            ? 'Zone initial Residential lots along starter road to attract first citizens'
            : `Zone ${resCluster.length} Residential lot(s) to meet ${demandR}% housing demand`,
      });
    }
  }

  // Commercial
  if (tools[sim.TILE.COM] && city.peak >= tools[sim.TILE.COM].unlock) {
    const comCluster = pickCluster(sim.TILE.COM, maxLotCount);
    if (comCluster.length > 0) {
      const targetC = pop * 0.38;
      const needC = targetC > cJobs ? 65 : -30;
      const emptyJobsBoost = pop > 0 && jobs < workers * 0.9 ? 90 : 0;
      const score = 320 + demandC * 3.4 + needC + emptyJobsBoost + netBoost;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.COM, comCluster, {
        toolName: tools[sim.TILE.COM].name,
        category: 'zone',
        score,
        reason: `Zone ${comCluster.length} Commercial lot(s) for retail jobs (${demandC}% demand)`,
      });
    }
  }

  // Industrial
  if (tools[sim.TILE.IND] && city.peak >= tools[sim.TILE.IND].unlock) {
    const indCluster = pickCluster(sim.TILE.IND, maxLotCount);
    if (indCluster.length > 0) {
      const targetI = pop * 0.22 + cJobs * 0.12;
      const needI = targetI > iJobs ? 60 : -35;
      const emptyJobsBoost = pop > 0 && jobs < workers * 0.9 ? 80 : 0;
      const taxFactor = city.tax >= 13 && happy < 50 ? -25 : 0;
      const score = 305 + demandI * 3.3 + needI + emptyJobsBoost + taxFactor + netBoost;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.IND, indCluster, {
        toolName: tools[sim.TILE.IND].name,
        category: 'zone',
        score,
        reason: `Zone ${indCluster.length} Industrial lot(s) away from housing (${demandI}% demand)`,
      });
    }
  }
}

// Density is a player zoning decision. Nova may add dense neighborhoods on
// clear land at scale, but must never silently rezone an existing lot.
function addDensifyCandidates(
  pool: PlannerCandidate[],
  seenKeys: Set<string>,
  city: City,
  tools: readonly ToolDef[],
  analysis: CityAnalysis,
  reserveInfo: { reserve: number; explicit: boolean },
): void {
  const { pop, power, water, demand } = city.stats;
  if (power < pop || water < pop) return;
  const core = urbanCore(city);
  for (const [type, threshold, market] of [
    [10, 35000, 0],
    [11, 55000, 1],
  ]) {
    if (!tools[type] || city.peak < threshold) continue;
    const picks = analysis.clearAccessible
      .filter((l) => !city.over[l.idx] && preferredTier(core, l.x, l.z) === 3)
      .slice(0, 2)
      .map((l) => l.idx);
    if (picks.length)
      tryAddCandidate(pool, seenKeys, city, reserveInfo, type, picks, {
        toolName: tools[type].name,
        category: 'zone',
        score: 380 + demand[market] * 3.4,
        reason: `Zone new ${tools[type].name} on vacant land`,
      });
  }
}

function addServiceCandidates(
  pool: PlannerCandidate[],
  seenKeys: Set<string>,
  city: City,
  tools: readonly ToolDef[],
  analysis: CityAnalysis,
  terrain: TerrainHelpers,
  reserveInfo: { reserve: number; explicit: boolean },
): void {
  const { n, resTiles, comTiles, clearAccessible } = analysis;
  const { isWater, isRugged } = terrain;
  const { net, happy, pop } = city.stats;

  if (resTiles.length === 0) return;

  const findBestCoverageSite = (
    radius: number,
    targets: readonly TypedTileCoord[],
    serviceType: number,
    allowNonAccessible = true,
  ): { idx: number; covered: number } => {
    const uncovered = targets.filter(
      (t) => !hasNearbyType(city.type, n, t.x, t.z, radius, serviceType),
    );
    if (uncovered.length === 0) return { idx: -1, covered: 0 };

    const candidates: TileCoord[] = allowNonAccessible
      ? (() => {
          const list: TileCoord[] = [];
          const seen = new Set<number>();
          for (const u of uncovered.slice(0, 24)) {
            for (let dz = -2; dz <= 2; dz++) {
              for (let dx = -2; dx <= 2; dx++) {
                const x = u.x + dx;
                const z = u.z + dz;
                if (x < 0 || x >= n || z < 0 || z >= n) continue;
                const idx = z * n + x;
                if (seen.has(idx) || city.type[idx] !== 0 || isWater(x, z) || isRugged(x, z))
                  continue;
                seen.add(idx);
                list.push({ idx, x, z });
              }
            }
          }
          return list;
        })()
      : clearAccessible;

    let bestIdx = -1;
    let bestCovered = 0;
    for (const c of candidates) {
      if (serviceType === sim.TILE.SCHOOL && city.quote(serviceType, [c.idx]).error) continue;
      let cov = 0;
      for (const u of uncovered) {
        if (Math.abs(u.x - c.x) <= radius && Math.abs(u.z - c.z) <= radius) cov++;
      }
      if (cov > bestCovered) {
        bestCovered = cov;
        bestIdx = c.idx;
      }
    }
    return { idx: bestIdx, covered: bestCovered };
  };

  // Park (upkeep $3/mo)
  if (tools[sim.TILE.PARK] && city.peak >= tools[sim.TILE.PARK].unlock && net >= 8) {
    const { idx, covered } = findBestCoverageSite(6, resTiles, sim.TILE.PARK, true);
    if (idx >= 0 && covered >= 2) {
      const happyBoost = happy < 65 ? 140 : happy < 75 ? 60 : 0;
      const smogTiles = resTiles.filter((t) =>
        hasNearbyType(city.type, n, t.x, t.z, 4, sim.TILE.IND),
      ).length;
      const score = 310 + covered * 22 + happyBoost + smogTiles * 12;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.PARK, [idx], {
        toolName: tools[sim.TILE.PARK].name,
        category: 'service',
        score,
        reason: `Add Park covering ${covered} residential lots to boost happiness and growth`,
      });
    }
  }

  // School (upkeep $80/mo)
  if (tools[sim.TILE.SCHOOL] && city.peak >= tools[sim.TILE.SCHOOL].unlock && net >= 95) {
    const { idx, covered } = findBestCoverageSite(12, resTiles, sim.TILE.SCHOOL, true);
    if (idx >= 0 && covered >= 4) {
      const score = 360 + covered * 18 + (happy < 72 ? 80 : 0);
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.SCHOOL, [idx], {
        toolName: tools[sim.TILE.SCHOOL].name,
        category: 'service',
        score,
        reason: `Build School serving ${covered} residential lots to accelerate upgrades`,
      });
    }
  }

  // Transit Hub (upkeep $70/mo)
  const urbanTargets = [...resTiles, ...comTiles];
  if (tools[sim.TILE.TRANSIT] && city.peak >= tools[sim.TILE.TRANSIT].unlock && net >= 85) {
    const { idx, covered } = findBestCoverageSite(10, urbanTargets, sim.TILE.TRANSIT, true);
    if (idx >= 0 && covered >= 4) {
      const crowdingBoost = pop > 30000 ? 90 : 20;
      const score = 350 + covered * 15 + crowdingBoost;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, sim.TILE.TRANSIT, [idx], {
        toolName: tools[sim.TILE.TRANSIT].name,
        category: 'service',
        score,
        reason: `Build Transit Hub covering ${covered} R/C lots to ease crowding`,
      });
    }
  }

  // Bus Stop (16): placed on existing road tiles near R/C clusters
  const busSpec = tools[EXTENDED_TOOL.BUS_STOP];
  if (busSpec && city.peak >= busSpec.unlock && net >= 20 && analysis.roadTiles.length > 0) {
    let bestRoadIdx = -1;
    let bestCov = 0;
    for (const rt of analysis.roadTiles) {
      if (city.bus && city.bus[rt.idx] !== 0) continue;
      if (hasNearbyType(city.type, n, rt.x, rt.z, 5, EXTENDED_TOOL.BUS_STOP)) continue;
      let cov = 0;
      for (const u of urbanTargets) {
        if (Math.abs(u.x - rt.x) <= 5 && Math.abs(u.z - rt.z) <= 5) cov++;
      }
      if (cov > bestCov) {
        bestCov = cov;
        bestRoadIdx = rt.idx;
      }
    }
    if (bestRoadIdx >= 0 && bestCov >= 2) {
      const trafficBoost = (city.stats?.traffic ?? 0) >= 50 ? 95 : 15;
      tryAddCandidate(pool, seenKeys, city, reserveInfo, EXTENDED_TOOL.BUS_STOP, [bestRoadIdx], {
        toolName: busSpec.name,
        category: 'service',
        score: 335 + bestCov * 12 + trafficBoost,
        reason: `Place ${busSpec.name} on street near ${bestCov} R/C lots to ease traffic`,
      });
    }
  }

  // Extended station tools (18 Train Station, 20 Subway Station) and Rail (17)
  const extServiceIds = [EXTENDED_TOOL.SUBWAY_STATION, EXTENDED_TOOL.STATION];
  if (net >= 30) {
    for (const tid of extServiceIds) {
      const spec = tools[tid];
      if (!spec || city.peak < spec.unlock) continue;
      const { idx, covered } = findBestCoverageSite(8, urbanTargets, tid, true);
      if (idx >= 0 && covered >= 3) {
        tryAddCandidate(pool, seenKeys, city, reserveInfo, tid, [idx], {
          toolName: spec.name,
          category: 'service',
          score: 345 + covered * 12,
          reason: `Add ${spec.name} near ${covered} R/C lots to expand transit coverage`,
        });
      }
    }

    if (
      tools[EXTENDED_TOOL.RAIL] &&
      city.peak >= tools[EXTENDED_TOOL.RAIL].unlock &&
      clearAccessible.length >= 3
    ) {
      const anchor = clearAccessible[0];
      const railLine = clearAccessible
        .filter((t) => t.z === anchor.z && Math.abs(t.x - anchor.x) <= 3)
        .slice(0, 3)
        .map((t) => t.idx);
      if (railLine.length >= 2) {
        tryAddCandidate(pool, seenKeys, city, reserveInfo, EXTENDED_TOOL.RAIL, railLine, {
          toolName: tools[EXTENDED_TOOL.RAIL].name,
          category: 'transit_rail',
          score: 300,
          reason: `Lay ${tools[EXTENDED_TOOL.RAIL].name} segment to connect neighborhoods`,
        });
      }
    }
  }
}

export function generateCandidates(
  city: City | null | undefined,
  options: PlannerOptions = {},
): { candidates: PlannerCandidate[]; reserveInfo: { reserve: number; explicit: boolean } } {
  if (!city || typeof city.quote !== 'function' || !city.type || !city.access || !city.stats) {
    return { candidates: [], reserveInfo: { reserve: 0, explicit: false } };
  }

  const n = getGridSize(city);
  const tools = getTools(city, options);
  const terrain = getTerrainHelpers({ ...city.terrain, ...options });
  const reserveInfo = computeReserve(city, options);
  const analysis = analyzeCity(city, n, terrain);

  const pool: PlannerCandidate[] = [];
  const seenKeys = new Set<string>();

  addUtilityCandidates(pool, seenKeys, city, tools, analysis, terrain, reserveInfo);
  addRoadGridCandidates(pool, seenKeys, city, tools, analysis, terrain, reserveInfo);
  addZoneCandidates(pool, seenKeys, city, tools, analysis, terrain, reserveInfo);
  addDensifyCandidates(pool, seenKeys, city, tools, analysis, reserveInfo);
  addServiceCandidates(pool, seenKeys, city, tools, analysis, terrain, reserveInfo);

  if (city.peak >= 1000) {
    const core = urbanCore(city);
    if (core.radius)
      for (const candidate of pool) {
        const family = zoneGroup(candidate.tool);
        if (!family) continue;
        const i = candidate.indices[0],
          tier = preferredTier(core, i % n, Math.floor(i / n));
        const tool = densities[family][tier - 1];
        const indices = candidate.indices.filter(
          (j) => preferredTier(core, j % n, Math.floor(j / n)) === tier,
        );
        const quote = city.quote(tool, indices);
        if (quote.error || quote.cost + reserveInfo.reserve > city.money) {
          candidate.skip = true;
          continue;
        }
        Object.assign(candidate, {
          tool,
          toolName: tools[tool].name,
          cost: quote.cost,
          indices: quote.tiles,
          reason: `Zone ${quote.tiles.length} ${tools[tool].name} lots at the appropriate distance from downtown`,
        });
      }
  }
  pool.sort((a, b) => b.score - a.score || a.id - b.id);
  const maxCandidates = clamp(options.maxCandidates ?? DEFAULT_MAX_CANDIDATES, 1, 20);
  const trimmed = pool
    .filter((c) => !c.skip)
    .slice(0, maxCandidates)
    .map((c, idx) => ({
      ...c,
      id: idx + 1,
    }));

  return { candidates: trimmed, reserveInfo };
}

type GeminiSelectionResult =
  | { ok: true; tool: number; indices: number[]; reason: string }
  | { ok: false; errorCode: string };

async function selectWithGemini(
  city: City,
  candidates: readonly PlannerCandidate[],
  reserveInfo: ReserveInfo,
  options: PlannerOptions,
): Promise<GeminiSelectionResult> {
  const choice = await requestChoice(city, candidates, reserveInfo, options);
  if (!choice.ok) return choice;
  const apiKey = typeof options.apiKey === 'string' ? options.apiKey.trim() : '';
  // Re-validate chosen candidate via city.quote and ensure never demolish
  if (choice.candidate.tool === 0) {
    safeWarn(options, 'Rejected demolish action; falling back to local planner', apiKey);
    return { ok: false, errorCode: 'forbidden_demolish' };
  }

  const recheck = city.quote(choice.candidate.tool, choice.candidate.indices);
  if (recheck.cleared?.length || recheck.error || recheck.tiles.length === 0) {
    safeWarn(options, 'Gemini selection failed city.quote verification; falling back', apiKey);
    return { ok: false, errorCode: 'quote_rejected' };
  }

  return {
    ok: true,
    tool: choice.candidate.tool,
    indices: recheck.tiles,
    reason: choice.reason,
  };
}

export async function planTurn(
  city: City | null | undefined,
  options: PlannerOptions = {},
): Promise<PlanTurnResult> {
  const { candidates, reserveInfo } = generateCandidates(city, options);

  if (candidates.length === 0) {
    const money = city?.money ?? 0;
    const reason =
      money <= reserveInfo.reserve
        ? `Preserving $${reserveInfo.reserve.toLocaleString()} reserve funds (treasury $${money.toLocaleString()})`
        : 'No valid buildable action available this turn';
    return {
      tool: null,
      indices: [],
      source: 'local',
      reason,
    };
  }

  const bestLocal = candidates[0];

  if (options?.enabled === true && !isGeminiConfigured(options)) {
    const apiKey = typeof options.apiKey === 'string' ? options.apiKey.trim() : '';
    safeWarn(options, 'Gemini enabled without valid apiKey and model; using local planner', apiKey);
    return {
      tool: bestLocal.tool,
      indices: bestLocal.indices,
      source: 'local',
      reason: bestLocal.reason,
    };
  }

  if (!isGeminiConfigured(options) || !city) {
    return {
      tool: bestLocal.tool,
      indices: bestLocal.indices,
      source: 'local',
      reason: bestLocal.reason,
    };
  }

  const aiResult = await selectWithGemini(city, candidates, reserveInfo, options);
  if (aiResult.ok) {
    return {
      tool: aiResult.tool,
      indices: aiResult.indices,
      source: 'gemini',
      reason: aiResult.reason,
    };
  }

  return {
    tool: bestLocal.tool,
    indices: bestLocal.indices,
    source: 'fallback',
    reason: `${bestLocal.reason} (fallback: ${aiResult.errorCode})`,
  };
}
