import type { PlanStroke } from '../../src/shared/protocol.ts';
import { City, N, TILE, TOOLS, isRoadType, isZone } from '../../src/shared/sim.ts';
import { employment, housing, isFactory, isHome, isShop } from '../../src/shared/zoning.ts';

export type RailMode = 'elevated' | 'surface' | 'subway';
export type RailPlanKind = 'reconnect' | 'extension' | RailMode;

export interface RailStroke extends PlanStroke {
  role?: 'track' | 'station';
}

export interface RailPlan {
  name: string;
  mode: RailMode;
  kind: RailPlanKind;
  strokes: RailStroke[];
  stops: number[];
  cost: number;
  upkeepDelta: number;
  activeStopsGain: number;
  ridersGain: number;
  railCommutersGain: number;
  trafficDelta: number;
  score: number;
  reason: string;
}

interface RailAnchor {
  v: number;
  idx: number;
  layer: RailMode;
}

interface RailComponent {
  layer: RailMode;
  stops: number[];
  nodes: number[];
  anchors: RailAnchor[];
  isActive: boolean;
  isUnpaired: boolean;
}

interface ExistingRailSummary {
  components: RailComponent[];
  activeStopsSet: Set<number>;
}

interface DemandHub {
  idx: number;
  x: number;
  z: number;
  popBox: number;
  jobBox: number;
  servedRail: boolean;
  localCongestion: number;
  denseLocal: number;
  canElev: boolean;
  canSurf: boolean;
  canSub: boolean;
  score: number;
}

interface CandidateProposal {
  mode: RailMode;
  kind: RailPlanKind;
  name: string;
  strokes: RailStroke[];
  stops: number[];
  pathLength: number;
  estimatedCost: number;
  heuristicScore: number;
}

const GRID_LEN = N * N;
const SAT_STRIDE = N + 1;
const MAX_HIGHLIGHT_TILES = 121;
const MAX_ROUTE_STEPS = 68;
const MAX_ASTAR_EXPANSIONS = 2800;
const ASTAR_PAD = 12;
const DX = [1, 0, -1, 0];
const DZ = [0, 1, 0, -1];
const HIGH_DENSE_TYPES = new Set<number>([
  TILE.DENSE_RES,
  TILE.DENSE_COM,
  TILE.DENSE_IND,
  TILE.DENSE_MIXED,
]);
const MED_DENSE_TYPES = new Set<number>([TILE.MED_RES, TILE.MED_COM, TILE.MED_IND, TILE.MED_MIXED]);
const ALLOWED_RAIL_TOOLS = new Set<number>([
  TILE.RAIL,
  TILE.TRAIN_STATION,
  TILE.SUBWAY_TUNNEL,
  TILE.SUBWAY_STATION,
  TILE.HIGH_SPEED,
  TILE.PORTAL,
  TILE.ELEVATED_RAIL,
]);

function queryBox(sat: Int32Array, x: number, z: number, r: number): number {
  const x0 = x - r < 0 ? 0 : x - r;
  const x1 = x + r >= N ? N : x + r + 1;
  const z0 = z - r < 0 ? 0 : z - r;
  const z1 = z + r >= N ? N : z + r + 1;
  return (
    sat[z1 * SAT_STRIDE + x1] -
    sat[z0 * SAT_STRIDE + x1] -
    sat[z1 * SAT_STRIDE + x0] +
    sat[z0 * SAT_STRIDE + x0]
  );
}

function isValidCity(city: City | null | undefined): city is City {
  return Boolean(
    city &&
      city.type &&
      city.level &&
      city.under &&
      city.over &&
      city.viaduct &&
      city.bus &&
      city.crossing &&
      city.site &&
      city.access &&
      city.portals &&
      city.railRamps &&
      city.stats &&
      city.satPop &&
      city.satJobs &&
      city.satTrain &&
      city.satSubway &&
      typeof city.quote === 'function' &&
      typeof city.build === 'function' &&
      typeof city.save === 'function',
  );
}

function normalizeReserve(reserveNumber: number): number {
  return Number.isFinite(reserveNumber) && reserveNumber >= 0 ? reserveNumber : 0;
}

function inGridBounds(x: number, z: number): boolean {
  return x >= 0 && x < N && z >= 0 && z < N;
}

function manhattan(a: number, b: number): number {
  return Math.abs((a % N) - (b % N)) + Math.abs(((a / N) | 0) - ((b / N) | 0));
}

function chunkIndices(indices: readonly number[], maxLen = MAX_HIGHLIGHT_TILES): number[][] {
  const chunks: number[][] = [];
  for (let i = 0; i < indices.length; i += maxLen) {
    chunks.push(indices.slice(i, i + maxLen));
  }
  return chunks;
}

function hasAdjacentRamp(city: City, idx: number): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  for (let d = 0; d < 4; d++) {
    const nx = x + DX[d];
    const nz = z + DZ[d];
    if (!inGridBounds(nx, nz)) continue;
    if (city.railRamps[nz * N + nx] !== 0) return true;
  }
  return false;
}

function hasNeighborMatch(
  idx: number,
  predicate: (nb: number) => boolean,
  extraSet: ReadonlySet<number> | null = null,
): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  for (let d = 0; d < 4; d++) {
    const nx = x + DX[d];
    const nz = z + DZ[d];
    if (!inGridBounds(nx, nz)) continue;
    const nb = nz * N + nx;
    if (predicate(nb) || (extraSet && extraSet.has(nb))) return true;
  }
  return false;
}

function isSurfaceTrackAt(city: City, idx: number): boolean {
  return (
    city.type[idx] === TILE.RAIL ||
    city.type[idx] === TILE.TRAIN_STATION ||
    city.crossing[idx] !== 0
  );
}

function isViaductAt(city: City, idx: number): boolean {
  return city.viaduct[idx] === TILE.ELEVATED_RAIL || city.viaduct[idx] === TILE.TRAIN_STATION;
}

function isSubwayAt(city: City, idx: number): boolean {
  return (
    city.under[idx] === TILE.SUBWAY_TUNNEL ||
    city.under[idx] === TILE.SUBWAY_STATION ||
    city.under[idx] === TILE.PORTAL
  );
}

function isWaterOccupied(city: City, idx: number): boolean {
  return (
    city.type[idx] !== 0 ||
    city.over[idx] !== 0 ||
    city.viaduct[idx] !== 0 ||
    city.site[idx] !== 0 ||
    city.bus[idx] !== 0 ||
    city.crossing[idx] !== 0
  );
}

function canPlaceElevatedRailTile(city: City, idx: number): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  if (city.terrain.rugged(x, z)) return false;
  if (city.viaduct[idx] || city.over[idx] || city.crossing[idx] || city.site[idx]) return false;
  const t = city.type[idx];
  if (isZone(t)) return false;
  if (city.terrain.water(x, z) && isWaterOccupied(city, idx)) return false;
  if (t !== 0 && !isRoadType(t) && t !== TILE.RAIL) return false;
  if (hasAdjacentRamp(city, idx)) return false;
  return true;
}

function canPlaceElevatedStationTile(city: City, idx: number, viaductMustExist = false): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  if (city.terrain.water(x, z) || city.terrain.rugged(x, z)) return false;
  if (city.over[idx] || city.crossing[idx] || city.site[idx] || city.railRamps[idx]) return false;
  const t = city.type[idx];
  if (isZone(t)) return false;
  if (t !== 0 && !isRoadType(t) && t !== TILE.RAIL) return false;
  if (viaductMustExist) {
    return city.viaduct[idx] === TILE.ELEVATED_RAIL;
  }
  return city.viaduct[idx] === 0 || city.viaduct[idx] === TILE.ELEVATED_RAIL;
}

function canPlaceSurfaceRailTile(city: City, idx: number, allowCrossing = false): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  if (city.terrain.rugged(x, z)) return false;
  if (city.viaduct[idx] || city.over[idx] || city.crossing[idx] || city.site[idx]) return false;
  const t = city.type[idx];
  if (isZone(t)) return false;
  if (city.terrain.water(x, z)) {
    return !isWaterOccupied(city, idx);
  }
  if (t === 0) return true;
  if (allowCrossing && isRoadType(t) && !city.bus[idx] && city.under[idx] !== TILE.PORTAL) {
    return true;
  }
  return false;
}

function canPlaceSurfaceStationTile(city: City, idx: number, requireExistingRail = false): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  if (city.terrain.water(x, z) || city.terrain.rugged(x, z)) return false;
  if (city.viaduct[idx] || city.over[idx] || city.portals[idx] || city.site[idx]) return false;
  const t = city.type[idx];
  if (isZone(t)) return false;
  return requireExistingRail ? t === TILE.RAIL : t === 0 || t === TILE.RAIL;
}

function canPlaceSubwayTunnelTile(city: City, idx: number): boolean {
  return city.under[idx] === 0;
}

function canPlaceSubwayStationTile(city: City, idx: number): boolean {
  const x = idx % N;
  const z = (idx / N) | 0;
  if (city.terrain.water(x, z) || city.terrain.rugged(x, z)) return false;
  if (city.portals[idx]) return false;
  return city.under[idx] === 0 || city.under[idx] === TILE.SUBWAY_TUNNEL;
}

/**
 * Concurrent step validation and placement for a single rail stroke.
 * Returns true iff the stroke is valid, safe, affordable above reserve,
 * and executed via exactly one successful city.build call.
 */
export function commitRailStroke(
  city: City | null | undefined,
  stroke: PlanStroke | null | undefined,
  reserveNumber = 0,
): boolean {
  if (!isValidCity(city) || !stroke || typeof stroke !== 'object') return false;
  const { tool, indices } = stroke;
  if (!Number.isInteger(tool) || !ALLOWED_RAIL_TOOLS.has(tool)) return false;
  if (!Array.isArray(indices) || indices.length === 0 || indices.length > MAX_HIGHLIGHT_TILES) {
    return false;
  }

  const seen = new Set<number>();
  for (const idx of indices) {
    if (!Number.isInteger(idx) || idx < 0 || idx >= GRID_LEN || seen.has(idx)) {
      return false;
    }
    seen.add(idx);
  }

  const reserve = normalizeReserve(reserveNumber);

  if (Array.isArray(stroke.connectAnchors) && stroke.connectAnchors.length > 0) {
    const anchorMode = stroke.anchorLayer;
    const anchorOk = stroke.connectAnchors.some((anchor) => {
      if (!Number.isInteger(anchor) || anchor < 0 || anchor >= GRID_LEN) return false;
      if (anchorMode === 'elevated') return isViaductAt(city, anchor);
      if (anchorMode === 'subway') return isSubwayAt(city, anchor);
      if (anchorMode === 'surface') return isSurfaceTrackAt(city, anchor);
      return (
        isViaductAt(city, anchor) || isSubwayAt(city, anchor) || isSurfaceTrackAt(city, anchor)
      );
    });
    if (!anchorOk) return false;
  }

  for (const idx of indices) {
    const x = idx % N;
    const z = (idx / N) | 0;
    const isW = city.terrain.water(x, z);
    const isR = city.terrain.rugged(x, z);
    const t = city.type[idx];

    if (tool === TILE.SUBWAY_TUNNEL) {
      if (!canPlaceSubwayTunnelTile(city, idx)) return false;
    } else if (tool === TILE.SUBWAY_STATION) {
      if (!canPlaceSubwayStationTile(city, idx)) return false;
      if (stroke.requireConnected && !hasNeighborMatch(idx, (nb) => isSubwayAt(city, nb), seen)) {
        return false;
      }
    } else if (tool === TILE.ELEVATED_RAIL) {
      if (!canPlaceElevatedRailTile(city, idx)) return false;
    } else if (tool === TILE.TRAIN_STATION) {
      if (stroke.onViaduct) {
        if (!canPlaceElevatedStationTile(city, idx, true)) return false;
        if (
          stroke.requireConnected &&
          !hasNeighborMatch(idx, (nb) => isViaductAt(city, nb), seen)
        ) {
          return false;
        }
      } else {
        if (!canPlaceSurfaceStationTile(city, idx, Boolean(stroke.onRail))) return false;
        if (
          stroke.requireConnected &&
          !hasNeighborMatch(idx, (nb) => isSurfaceTrackAt(city, nb), seen)
        ) {
          return false;
        }
      }
    } else if (tool === TILE.RAIL || tool === TILE.HIGH_SPEED) {
      if (isR || isZone(t)) return false;
      if (isW && isWaterOccupied(city, idx)) return false;
      if (tool === TILE.HIGH_SPEED && stroke.upgradeRail) {
        if (!isSurfaceTrackAt(city, idx) || city.fast[idx]) return false;
      } else if (!canPlaceSurfaceRailTile(city, idx, Boolean(stroke.allowCrossing))) {
        return false;
      }
    } else if (tool === TILE.PORTAL) {
      if (isW || isR || isZone(t) || city.over[idx] || city.viaduct[idx]) return false;
      if (t !== 0 && t !== TILE.RAIL) return false;
      if (city.under[idx] !== 0 && city.under[idx] !== TILE.SUBWAY_TUNNEL) return false;
    }
  }

  const q = city.quote(tool, indices);
  if (q.error || (q.cleared && q.cleared.length > 0) || q.tiles.length !== indices.length) {
    return false;
  }
  if (city.money - q.cost < reserve) {
    return false;
  }
  if (
    typeof stroke.expectedCost === 'number' &&
    Number.isFinite(stroke.expectedCost) &&
    q.cost > stroke.expectedCost
  ) {
    return false;
  }

  const res = city.build(tool, indices);
  return !res.error && Array.isArray(res.tiles) && res.tiles.length === indices.length;
}

class MinHeap {
  nodes: number[];
  scores: number[];
  constructor() {
    this.nodes = [];
    this.scores = [];
  }
  get size(): number {
    return this.nodes.length;
  }
  push(node: number, score: number): void {
    let i = this.nodes.length;
    this.nodes.push(node);
    this.scores.push(score);
    while (i > 0) {
      const p = (i - 1) >> 1;
      if (this.scores[p] <= score) break;
      this.nodes[i] = this.nodes[p];
      this.scores[i] = this.scores[p];
      i = p;
    }
    this.nodes[i] = node;
    this.scores[i] = score;
  }
  pop(): number {
    const top = this.nodes[0];
    const lastNode = this.nodes.pop()!;
    const lastScore = this.scores.pop()!;
    if (this.nodes.length > 0) {
      let i = 0;
      const len = this.nodes.length;
      while (true) {
        const l = i * 2 + 1;
        const r = l + 1;
        if (l >= len) break;
        let best = l;
        if (r < len && this.scores[r] < this.scores[l]) best = r;
        if (lastScore <= this.scores[best]) break;
        this.nodes[i] = this.nodes[best];
        this.scores[i] = this.scores[best];
        i = best;
      }
      this.nodes[i] = lastNode;
      this.scores[i] = lastScore;
    }
    return top;
  }
}

class AStarWorkspace {
  seenStamp: Uint32Array;
  closedStamp: Uint32Array;
  gScore: Float64Array;
  parent: Int32Array;
  dirIn: Int8Array;
  stamp: number;
  constructor() {
    this.seenStamp = new Uint32Array(GRID_LEN);
    this.closedStamp = new Uint32Array(GRID_LEN);
    this.gScore = new Float64Array(GRID_LEN);
    this.parent = new Int32Array(GRID_LEN);
    this.dirIn = new Int8Array(GRID_LEN);
    this.stamp = 1;
  }
}

/**
 * Bounded A* between startIdx and goalIdx on a specific transit layer.
 * Uses a stamp counter so each search touches only the visited corridor.
 */
function findCorridorPath(
  city: City,
  ws: AStarWorkspace,
  startIdx: number,
  goalIdx: number,
  mode: RailMode,
  allowStartExisting = false,
): number[] | null {
  const sx = startIdx % N;
  const sz = (startIdx / N) | 0;
  const gx = goalIdx % N;
  const gz = (goalIdx / N) | 0;
  const minX = Math.max(1, Math.min(sx, gx) - ASTAR_PAD);
  const maxX = Math.min(N - 2, Math.max(sx, gx) + ASTAR_PAD);
  const minZ = Math.max(1, Math.min(sz, gz) - ASTAR_PAD);
  const maxZ = Math.min(N - 2, Math.max(sz, gz) + ASTAR_PAD);

  const stamp = ++ws.stamp;
  const heap = new MinHeap();
  ws.seenStamp[startIdx] = stamp;
  ws.gScore[startIdx] = 0;
  ws.parent[startIdx] = -1;
  ws.dirIn[startIdx] = -1;
  heap.push(startIdx, Math.abs(gx - sx) + Math.abs(gz - sz));

  let expansions = 0;
  let reached = false;

  while (heap.size > 0 && expansions < MAX_ASTAR_EXPANSIONS) {
    const cur = heap.pop();
    if (cur === goalIdx) {
      reached = true;
      break;
    }
    if (ws.closedStamp[cur] === stamp) continue;
    ws.closedStamp[cur] = stamp;
    expansions++;

    const cx = cur % N;
    const cz = (cur / N) | 0;
    const curDir = ws.dirIn[cur];
    const curG = ws.gScore[cur];
    if (curG > MAX_ROUTE_STEPS * 2.5) continue;

    for (let d = 0; d < 4; d++) {
      const nx = cx + DX[d];
      const nz = cz + DZ[d];
      if (nx < minX || nx > maxX || nz < minZ || nz > maxZ) continue;
      const nb = nz * N + nx;
      if (ws.closedStamp[nb] === stamp) continue;

      const isGoal = nb === goalIdx;
      let stepCost = 1;

      if (mode === 'elevated') {
        const canStep = isGoal
          ? canPlaceElevatedStationTile(city, nb, false) || isViaductAt(city, nb)
          : canPlaceElevatedRailTile(city, nb) || (allowStartExisting && isViaductAt(city, nb));
        if (!canStep) continue;
        const w = city.terrain.water(nx, nz);
        if (w) stepCost = 4.2;
        else if (isRoadType(city.type[nb])) stepCost = 0.9;
        else stepCost = 1.05;
      } else if (mode === 'surface') {
        const canStep = isGoal
          ? canPlaceSurfaceStationTile(city, nb, false) || isSurfaceTrackAt(city, nb)
          : canPlaceSurfaceRailTile(city, nb, false) ||
            (allowStartExisting && isSurfaceTrackAt(city, nb));
        if (!canStep) continue;
        stepCost = city.terrain.water(nx, nz) ? 3.2 : 0.95;
      } else {
        // subway
        const canStep = isGoal
          ? canPlaceSubwayStationTile(city, nb) || isSubwayAt(city, nb)
          : canPlaceSubwayTunnelTile(city, nb) || (allowStartExisting && isSubwayAt(city, nb));
        if (!canStep) continue;
        // Avoid accidentally creating a surface-underground auto-portal at a surface rail tile
        if (city.type[nb] === TILE.RAIL && !isGoal) stepCost = 2.4;
        else if (isRoadType(city.type[nb]) || HIGH_DENSE_TYPES.has(city.type[nb])) stepCost = 0.95;
        else stepCost = 1.02;
      }

      if (curDir !== -1 && curDir !== d) stepCost += 0.32;
      const nextG = curG + stepCost;
      if (ws.seenStamp[nb] !== stamp || nextG < ws.gScore[nb]) {
        ws.seenStamp[nb] = stamp;
        ws.gScore[nb] = nextG;
        ws.parent[nb] = cur;
        ws.dirIn[nb] = d;
        const h = (Math.abs(gx - nx) + Math.abs(gz - nz)) * 0.9;
        heap.push(nb, nextG + h);
      }
    }
  }

  if (!reached) return null;

  const path = [];
  for (let cur = goalIdx; cur !== -1; cur = ws.parent[cur]) {
    path.push(cur);
  }
  path.reverse();
  if (path.length < 2 || path.length > MAX_ROUTE_STEPS) return null;
  return path;
}

function analyzeExistingRail(city: City): ExistingRailSummary {
  const graph = city.railGraph;
  const activeStopsSet = new Set<number>();
  for (const st of city.activeStops || []) {
    if (st.kind === TILE.TRAIN_STATION || st.kind === TILE.SUBWAY_STATION) {
      activeStopsSet.add(st.idx);
    }
  }

  const components: RailComponent[] = [];
  if (graph && typeof graph.keys === 'function') {
    const seen = new Set<number>();
    for (const start of graph.keys()) {
      if (seen.has(start)) continue;
      const queue = [start];
      seen.add(start);
      const stops: number[] = [];
      const nodes: number[] = [];
      let elevatedCount = 0;
      let subwayCount = 0;
      let surfaceCount = 0;

      for (let h = 0; h < queue.length; h++) {
        const v = queue[h];
        const idx = v % GRID_LEN;
        nodes.push(v);
        if (v >= 2 * GRID_LEN) {
          elevatedCount++;
          if (city.viaduct[idx] === TILE.TRAIN_STATION) stops.push(idx);
        } else if (v >= GRID_LEN) {
          subwayCount++;
          if (city.under[idx] === TILE.SUBWAY_STATION) stops.push(idx);
        } else {
          if (city.under[idx] === TILE.PORTAL || city.portals[idx]) subwayCount++;
          surfaceCount++;
          if (city.type[idx] === TILE.TRAIN_STATION) stops.push(idx);
        }
        for (const nb of graph.get(v) || []) {
          if (!seen.has(nb)) {
            seen.add(nb);
            queue.push(nb);
          }
        }
      }

      const layer: RailMode =
        subwayCount > 0 && elevatedCount === 0 && surfaceCount === 0
          ? 'subway'
          : elevatedCount > 0 && surfaceCount === 0 && subwayCount === 0
            ? 'elevated'
            : surfaceCount > 0 && elevatedCount === 0 && subwayCount === 0
              ? 'surface'
              : subwayCount > 0
                ? 'subway'
                : 'elevated';

      const anchors: RailAnchor[] = [];
      for (let k = 0; k < nodes.length; k++) {
        const v = nodes[k];
        const idx = v % GRID_LEN;
        if (v >= 2 * GRID_LEN && city.railRamps[idx] !== 0) continue;
        const deg = (graph.get(v) || []).length;
        if (deg <= 1 || stops.includes(idx) || k % 5 === 0) {
          anchors.push({
            v,
            idx,
            layer: v >= 2 * GRID_LEN ? 'elevated' : v >= GRID_LEN ? 'subway' : 'surface',
          });
        }
      }

      components.push({
        layer,
        stops,
        nodes,
        anchors,
        isActive: stops.length >= 2,
        isUnpaired: stops.length === 1,
      });
    }
  }

  return { components, activeStopsSet };
}

function addSeparatedHub(
  list: DemandHub[],
  candidate: DemandHub,
  minSpacing = 8,
  maxCount = 10,
): void {
  for (let i = 0; i < list.length; i++) {
    if (manhattan(list[i].idx, candidate.idx) < minSpacing) {
      if (candidate.score > list[i].score) {
        list[i] = candidate;
        list.sort((a, b) => b.score - a.score);
      }
      return;
    }
  }
  list.push(candidate);
  list.sort((a, b) => b.score - a.score);
  if (list.length > maxCount) list.length = maxCount;
}

function discoverDemandHubs(
  city: City,
  existing: ExistingRailSummary,
): { resHubs: DemandHub[]; jobHubs: DemandHub[]; denseTileCount: number } {
  let minX = N;
  let maxX = -1;
  let minZ = N;
  let maxZ = -1;
  let denseTileCount = 0;

  for (let z = 1; z < N - 1; z++) {
    const row = z * N;
    for (let x = 1; x < N - 1; x++) {
      const idx = row + x;
      const t = city.type[idx];
      if (t !== 0) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (z < minZ) minZ = z;
        if (z > maxZ) maxZ = z;
        if (HIGH_DENSE_TYPES.has(t) && city.level[idx] > 0) denseTileCount++;
        else if (MED_DENSE_TYPES.has(t) && city.level[idx] >= 3) denseTileCount++;
      }
    }
  }

  if (maxX < minX) {
    return { resHubs: [], jobHubs: [], denseTileCount: 0 };
  }

  const x0 = Math.max(2, minX - 3);
  const x1 = Math.min(N - 3, maxX + 3);
  const z0 = Math.max(2, minZ - 3);
  const z1 = Math.min(N - 3, maxZ + 3);

  const resHubs: DemandHub[] = [];
  const jobHubs: DemandHub[] = [];

  for (let z = z0; z <= z1; z += 2) {
    for (let x = x0; x <= x1; x += 2) {
      if (city.terrain.water(x, z) || city.terrain.rugged(x, z)) continue;
      const idx = z * N + x;
      const popBox = queryBox(city.satPop, x, z, 8);
      const jobBox = queryBox(city.satJobs, x, z, 8);
      if (popBox < 20 && jobBox < 20) continue;

      const hasTrain = queryBox(city.satTrain, x, z, 8) > 0;
      const hasSub = queryBox(city.satSubway, x, z, 7) > 0;
      const hasBus = queryBox(city.satBus, x, z, 4) > 0;
      const servedRail = hasTrain || hasSub;

      let nearActiveStation = false;
      for (const stopIdx of existing.activeStopsSet) {
        if (manhattan(stopIdx, idx) < 9) {
          nearActiveStation = true;
          break;
        }
      }
      if (nearActiveStation) continue;

      const canElev = canPlaceElevatedStationTile(city, idx, false);
      const canSurf = canPlaceSurfaceStationTile(city, idx, false);
      const canSub = canPlaceSubwayStationTile(city, idx);
      if (!canElev && !canSurf && !canSub) continue;

      let localCongestion = city.traffic[idx] || city.localTraffic?.[idx] || 0;
      let denseLocal = HIGH_DENSE_TYPES.has(city.type[idx]) ? 1 : 0;
      for (let d = 0; d < 4; d++) {
        const nx = x + DX[d];
        const nz = z + DZ[d];
        if (!inGridBounds(nx, nz)) continue;
        const nb = nz * N + nx;
        const tr = city.traffic[nb] || city.localTraffic?.[nb] || 0;
        if (tr > localCongestion) localCongestion = tr;
        if (HIGH_DENSE_TYPES.has(city.type[nb])) denseLocal++;
      }

      const roadBonus = isRoadType(city.type[idx]) ? 1.15 : city.access[idx] ? 1.05 : 0.9;
      const unservedMult = servedRail ? 0.12 : 1.0;
      const busMult = hasBus ? 0.85 : 1.08;
      const trafficMult = 1 + localCongestion / 110;

      if (popBox >= 25) {
        const rScore = popBox * unservedMult * busMult * trafficMult * roadBonus;
        addSeparatedHub(
          resHubs,
          {
            idx,
            x,
            z,
            popBox,
            jobBox,
            servedRail,
            localCongestion,
            denseLocal,
            canElev,
            canSurf,
            canSub,
            score: rScore,
          },
          8,
          10,
        );
      }

      if (jobBox >= 25) {
        const jScore = jobBox * (servedRail ? 0.22 : 1.0) * busMult * trafficMult * roadBonus;
        addSeparatedHub(
          jobHubs,
          {
            idx,
            x,
            z,
            popBox,
            jobBox,
            servedRail,
            localCongestion,
            denseLocal,
            canElev,
            canSurf,
            canSub,
            score: jScore,
          },
          8,
          10,
        );
      }
    }
  }

  return { resHubs, jobHubs, denseTileCount };
}

function buildPairProposal(
  city: City,
  ws: AStarWorkspace,
  mode: RailMode,
  stationList: readonly number[],
  meta: {
    kind?: RailPlanKind;
    name?: string;
    allowStartExisting?: boolean;
    connectAnchors?: number[];
    heuristicScore?: number;
  } = {},
): CandidateProposal | null {
  if (stationList.length < 2) return null;
  const fullPath: number[] = [];
  for (let s = 0; s < stationList.length - 1; s++) {
    const seg = findCorridorPath(
      city,
      ws,
      stationList[s],
      stationList[s + 1],
      mode,
      Boolean(meta.allowStartExisting && s === 0),
    );
    if (!seg) return null;
    if (s === 0) fullPath.push(...seg);
    else fullPath.push(...seg.slice(1));
  }
  if (fullPath.length > MAX_ROUTE_STEPS) return null;

  const uniquePath: number[] = [];
  const seenPath = new Set<number>();
  for (const idx of fullPath) {
    if (!seenPath.has(idx)) {
      seenPath.add(idx);
      uniquePath.push(idx);
    }
  }

  const stationSet = new Set<number>(stationList);
  const strokes: RailStroke[] = [];
  let trackTiles = [];
  let trackTool: number = TILE.ELEVATED_RAIL;
  let stationTool: number = TILE.TRAIN_STATION;

  if (mode === 'elevated') {
    trackTool = TILE.ELEVATED_RAIL;
    stationTool = TILE.TRAIN_STATION;
    trackTiles = uniquePath.filter((idx) => !isViaductAt(city, idx));
    const newStations = stationList.filter((idx) => city.viaduct[idx] !== TILE.TRAIN_STATION);
    if (trackTiles.length > 0) {
      for (const chunk of chunkIndices(trackTiles)) {
        strokes.push({
          tool: trackTool,
          indices: chunk,
          role: 'track',
          ...(meta.connectAnchors
            ? { connectAnchors: meta.connectAnchors, anchorLayer: 'elevated' }
            : {}),
        });
      }
    }
    if (newStations.length > 0) {
      for (const chunk of chunkIndices(newStations)) {
        strokes.push({
          tool: stationTool,
          indices: chunk,
          role: 'station',
          onViaduct: true,
          requireConnected: true,
        });
      }
    }
  } else if (mode === 'surface') {
    trackTool = TILE.RAIL;
    stationTool = TILE.TRAIN_STATION;
    trackTiles = uniquePath.filter((idx) => !isSurfaceTrackAt(city, idx) && !stationSet.has(idx));
    const newStations = stationList.filter((idx) => city.type[idx] !== TILE.TRAIN_STATION);
    if (trackTiles.length > 0) {
      for (const chunk of chunkIndices(trackTiles)) {
        strokes.push({
          tool: trackTool,
          indices: chunk,
          role: 'track',
          allowCrossing: false,
          ...(meta.connectAnchors
            ? { connectAnchors: meta.connectAnchors, anchorLayer: 'surface' }
            : {}),
        });
      }
    }
    if (newStations.length > 0) {
      for (const chunk of chunkIndices(newStations)) {
        strokes.push({
          tool: stationTool,
          indices: chunk,
          role: 'station',
          onViaduct: false,
          requireConnected: true,
        });
      }
    }
  } else {
    // subway
    trackTool = TILE.SUBWAY_TUNNEL;
    stationTool = TILE.SUBWAY_STATION;
    trackTiles = uniquePath.filter((idx) => !isSubwayAt(city, idx) && !stationSet.has(idx));
    const newStations = stationList.filter((idx) => city.under[idx] !== TILE.SUBWAY_STATION);
    if (trackTiles.length > 0) {
      for (const chunk of chunkIndices(trackTiles)) {
        strokes.push({
          tool: trackTool,
          indices: chunk,
          role: 'track',
          ...(meta.connectAnchors
            ? { connectAnchors: meta.connectAnchors, anchorLayer: 'subway' }
            : {}),
        });
      }
    }
    if (newStations.length > 0) {
      for (const chunk of chunkIndices(newStations)) {
        strokes.push({
          tool: stationTool,
          indices: chunk,
          role: 'station',
          requireConnected: true,
        });
      }
    }
  }

  if (strokes.length === 0) return null;

  let estimatedCost = 0;
  for (const idx of trackTiles) {
    const x = idx % N;
    const z = (idx / N) | 0;
    if (mode === 'elevated') estimatedCost += TOOLS[TILE.ELEVATED_RAIL].cost;
    else if (mode === 'surface')
      estimatedCost += city.terrain.water(x, z) ? 40 : TOOLS[TILE.RAIL].cost;
    else estimatedCost += TOOLS[TILE.SUBWAY_TUNNEL].cost;
  }
  const stationCost = TOOLS[stationTool].cost;
  for (const sIdx of stationList) {
    if (mode === 'elevated' && city.viaduct[sIdx] !== TILE.TRAIN_STATION)
      estimatedCost += stationCost;
    else if (mode === 'surface' && city.type[sIdx] !== TILE.TRAIN_STATION)
      estimatedCost += stationCost;
    else if (mode === 'subway' && city.under[sIdx] !== TILE.SUBWAY_STATION)
      estimatedCost += stationCost;
  }

  return {
    mode,
    kind: meta.kind || mode,
    name: meta.name || `${mode} corridor`,
    strokes,
    stops: [...stationList],
    pathLength: uniquePath.length,
    estimatedCost,
    heuristicScore: meta.heuristicScore ?? 0,
  };
}

function estimateProposalValue(
  city: City,
  proposal: CandidateProposal,
  denseTileCount: number,
): number {
  const { stops, pathLength, estimatedCost, kind, mode } = proposal;
  let estPop = 0;
  let estJobs = 0;
  let unservedStops = 0;
  let denseHits = 0;

  for (let i = 0; i < stops.length; i++) {
    const s = stops[i];
    const x = s % N;
    const z = (s / N) | 0;
    const r = mode === 'subway' ? 8 : 9;
    const p = queryBox(city.satPop, x, z, r);
    const j = queryBox(city.satJobs, x, z, r);
    const already = queryBox(city.satTrain, x, z, 8) > 0 || queryBox(city.satSubway, x, z, 7) > 0;
    if (!already) unservedStops++;
    estPop += already ? p * 0.2 : p;
    estJobs += already ? j * 0.2 : j;
    if (HIGH_DENSE_TYPES.has(city.type[s])) denseHits++;
  }

  const flowEst = Math.min(estPop, estJobs * 1.35) * (mode === 'subway' ? 0.65 : 0.55);
  const reconnectBonus = kind === 'reconnect' ? 2400 : 0;
  const extensionBonus = kind === 'extension' ? 1200 : 0;
  const elevBonus = mode === 'elevated' ? 620 : 0;
  const subwayDenseBonus = mode === 'subway' && (denseHits > 0 || denseTileCount > 25) ? 450 : -520;

  return (
    flowEst +
    unservedStops * 450 +
    reconnectBonus +
    extensionBonus +
    elevBonus +
    subwayDenseBonus -
    estimatedCost * 0.35 -
    pathLength * 12
  );
}

function generateCandidateProposals(
  city: City,
  existing: ExistingRailSummary,
  hubs: { resHubs: DemandHub[]; jobHubs: DemandHub[]; denseTileCount: number },
  maxPlanCost: number,
): CandidateProposal[] {
  const ws = new AStarWorkspace();
  const proposals: CandidateProposal[] = [];
  const { resHubs, jobHubs, denseTileCount } = hubs;
  const { components } = existing;

  const unpaired = components.filter((c) => c.isUnpaired);
  const activeComps = components.filter((c) => c.isActive);
  const stubs = components.filter((c) => !c.isActive && !c.isUnpaired && c.nodes.length >= 2);

  // 1. Reconnect pairs of unpaired stations on the same layer.
  for (let i = 0; i < unpaired.length; i++) {
    for (let j = i + 1; j < unpaired.length; j++) {
      if (unpaired[i].layer !== unpaired[j].layer) continue;
      const a = unpaired[i].stops[0];
      const b = unpaired[j].stops[0];
      const dist = manhattan(a, b);
      if (dist < 4 || dist > 56) continue;
      const prop = buildPairProposal(city, ws, unpaired[i].layer, [a, b], {
        kind: 'reconnect',
        name:
          unpaired[i].layer === 'subway'
            ? 'Reconnect subway line'
            : unpaired[i].layer === 'elevated'
              ? 'Reconnect elevated rail'
              : 'Reconnect rail line',
        connectAnchors: [a, b],
      });
      if (prop && prop.estimatedCost <= maxPlanCost) {
        prop.heuristicScore = estimateProposalValue(city, prop, denseTileCount);
        proposals.push(prop);
      }
    }
  }

  // 2. Pair a single unpaired station (or stub track) with a complementary unserved hub.
  const combinedHubs = [...resHubs.slice(0, 5), ...jobHubs.slice(0, 5)];
  for (const comp of [...unpaired, ...stubs]) {
    const baseStop = comp.stops[0] ?? comp.anchors[0]?.idx;
    if (baseStop == null) continue;
    for (const hub of combinedHubs) {
      if (comp.layer === 'elevated' && !hub.canElev) continue;
      if (comp.layer === 'surface' && !hub.canSurf) continue;
      if (comp.layer === 'subway' && !hub.canSub) continue;
      const dist = manhattan(baseStop, hub.idx);
      if (dist < 9 || dist > 44) continue;
      const stations = comp.stops.length > 0 ? [baseStop, hub.idx] : [baseStop, hub.idx];
      const prop = buildPairProposal(city, ws, comp.layer, stations, {
        kind: 'reconnect',
        allowStartExisting: true,
        connectAnchors: [baseStop],
        name:
          comp.layer === 'subway'
            ? 'Complete subway line'
            : comp.layer === 'elevated'
              ? 'Complete elevated line'
              : 'Complete rail line',
      });
      if (prop && prop.estimatedCost <= maxPlanCost) {
        prop.heuristicScore = estimateProposalValue(city, prop, denseTileCount);
        proposals.push(prop);
      }
    }
  }

  // 3. Extend existing active lines into unserved demand hubs (adding 2 connected stops along the branch).
  if (activeComps.length > 0 && resHubs.length > 0 && jobHubs.length > 0) {
    const unservedTargets = [
      ...resHubs.filter((h) => !h.servedRail),
      ...jobHubs.filter((h) => !h.servedRail),
    ]
      .sort((a, b) => b.score - a.score)
      .slice(0, 6);

    for (const comp of activeComps) {
      for (const h1 of unservedTargets) {
        if (comp.layer === 'elevated' && !h1.canElev) continue;
        if (comp.layer === 'surface' && !h1.canSurf) continue;
        if (comp.layer === 'subway' && !h1.canSub) continue;

        // Nearest valid anchor on this active component
        let bestAnchor: RailAnchor | null = null;
        let bestDist = Infinity;
        for (const anc of comp.anchors) {
          const d = manhattan(anc.idx, h1.idx);
          if (d >= 9 && d <= 36 && d < bestDist) {
            bestDist = d;
            bestAnchor = anc;
          }
        }
        if (!bestAnchor) continue;

        // Find a second unserved hub at >=9 tiles from h1 and from existing active stops to add 2 new stops
        let h2: DemandHub | null = null;
        let bestH2Score = -Infinity;
        const pool2 = h1.popBox >= h1.jobBox ? jobHubs : resHubs;
        for (const cand of pool2) {
          if (cand.idx === h1.idx || cand.servedRail) continue;
          if (comp.layer === 'elevated' && !cand.canElev) continue;
          if (comp.layer === 'surface' && !cand.canSurf) continue;
          if (comp.layer === 'subway' && !cand.canSub) continue;
          const d12 = manhattan(h1.idx, cand.idx);
          if (d12 < 9 || d12 > 28) continue;
          if (cand.score > bestH2Score) {
            bestH2Score = cand.score;
            h2 = cand;
          }
        }

        if (h2) {
          const prop2 = buildPairProposal(
            city,
            ws,
            bestAnchor.layer,
            [bestAnchor.idx, h1.idx, h2.idx],
            {
              kind: 'extension',
              allowStartExisting: true,
              connectAnchors: [bestAnchor.idx],
              name:
                bestAnchor.layer === 'subway'
                  ? 'Extend metro branch'
                  : bestAnchor.layer === 'elevated'
                    ? 'Extend elevated branch'
                    : 'Extend rail branch',
            },
          );
          if (prop2 && prop2.estimatedCost <= maxPlanCost) {
            prop2.heuristicScore = estimateProposalValue(city, prop2, denseTileCount);
            proposals.push(prop2);
            continue;
          }
        }

        // Single-stop extension fallback on an active line when 2-stop branch doesn't fit
        const prop1 = buildPairProposal(city, ws, bestAnchor.layer, [bestAnchor.idx, h1.idx], {
          kind: 'extension',
          allowStartExisting: true,
          connectAnchors: [bestAnchor.idx],
          name:
            bestAnchor.layer === 'subway'
              ? 'Extend metro line'
              : bestAnchor.layer === 'elevated'
                ? 'Extend elevated rail'
                : 'Extend rail line',
        });
        if (prop1 && prop1.estimatedCost <= maxPlanCost) {
          prop1.heuristicScore = estimateProposalValue(city, prop1, denseTileCount) - 300;
          proposals.push(prop1);
        }
      }
    }
  }

  // 4. New short connected station pairs: elevated corridors over roads/open land,
  //    surface rail on open land, and subways under dense development.
  const topRes = resHubs.slice(0, 4);
  const topJobs = jobHubs.slice(0, 4);

  for (const rh of topRes) {
    for (const jh of topJobs) {
      if (rh.idx === jh.idx) continue;
      if (rh.servedRail && jh.servedRail) continue;
      const dist = manhattan(rh.idx, jh.idx);
      if (dist < 10 || dist > 46) continue;

      let elevPathLen = Infinity;
      if (rh.canElev && jh.canElev) {
        const elevProp = buildPairProposal(city, ws, 'elevated', [rh.idx, jh.idx], {
          kind: 'elevated',
          name: 'Elevated rail corridor',
        });
        if (elevProp && elevProp.estimatedCost <= maxPlanCost) {
          elevPathLen = elevProp.pathLength;
          elevProp.heuristicScore = estimateProposalValue(city, elevProp, denseTileCount);
          proposals.push(elevProp);
        }
      }

      if (rh.canSurf && jh.canSurf) {
        const surfProp = buildPairProposal(city, ws, 'surface', [rh.idx, jh.idx], {
          kind: 'surface',
          name: 'Surface rail corridor',
        });
        if (surfProp && surfProp.estimatedCost <= maxPlanCost) {
          surfProp.heuristicScore = estimateProposalValue(city, surfProp, denseTileCount);
          proposals.push(surfProp);
        }
      }

      const needsSubway =
        elevPathLen === Infinity ||
        elevPathLen > dist * 1.35 ||
        rh.denseLocal > 0 ||
        jh.denseLocal > 0 ||
        denseTileCount > 25 ||
        (city.stats.traffic ?? 0) >= 65;

      if (needsSubway && rh.canSub && jh.canSub) {
        const subProp = buildPairProposal(city, ws, 'subway', [rh.idx, jh.idx], {
          kind: 'subway',
          name: 'Subway metro line',
        });
        if (subProp && subProp.estimatedCost <= maxPlanCost) {
          subProp.heuristicScore = estimateProposalValue(city, subProp, denseTileCount);
          proposals.push(subProp);
        }
      }
    }
  }

  return proposals;
}

function selectTrialsForSimulation(proposals: readonly CandidateProposal[]): CandidateProposal[] {
  const sorted = [...proposals].sort((a, b) => b.heuristicScore - a.heuristicScore);
  const picked: CandidateProposal[] = [];
  const byKind = new Map<RailPlanKind, number>();

  const tryPick = (p: CandidateProposal): boolean => {
    const tooClose = picked.some(
      (q) => q.mode === p.mode && p.stops.some((s) => q.stops.some((qs) => manhattan(s, qs) <= 7)),
    );
    if (tooClose) return false;
    picked.push(p);
    byKind.set(p.kind, (byKind.get(p.kind) ?? 0) + 1);
    return true;
  };

  // First ensure one representative per viable category so diverse choices are tested.
  for (const kind of ['reconnect', 'extension', 'elevated', 'subway', 'surface'] as const) {
    const best = sorted.find((p) => p.kind === kind);
    if (best && picked.length < 4) tryPick(best);
  }

  // Fill remaining slots (up to 4 total trials) with highest-scoring distinct routes.
  for (const p of sorted) {
    if (picked.length >= 4) break;
    if (picked.includes(p)) continue;
    if ((byKind.get(p.kind) ?? 0) >= 2) continue;
    tryPick(p);
  }

  return picked;
}

function existingActiveCount(city: City): number {
  let count = 0;
  for (const s of city.activeStops || []) {
    if (s.kind === TILE.TRAIN_STATION || s.kind === TILE.SUBWAY_STATION) count++;
  }
  return count;
}

function unservedCatchment(
  city: City,
  stationIdx: number,
  radius: number,
): { unservedPop: number; unservedJobs: number } {
  const sx = stationIdx % N;
  const sz = (stationIdx / N) | 0;
  const x0 = Math.max(0, sx - radius);
  const x1 = Math.min(N - 1, sx + radius);
  const z0 = Math.max(0, sz - radius);
  const z1 = Math.min(N - 1, sz + radius);
  let unservedPop = 0;
  let unservedJobs = 0;
  for (let z = z0; z <= z1; z++) {
    const row = z * N;
    for (let x = x0; x <= x1; x++) {
      const idx = row + x;
      const lv = city.level[idx];
      if (!lv) continue;
      const t = city.type[idx];
      if (!isZone(t)) continue;
      if (queryBox(city.satTrain, x, z, 9) > 0 || queryBox(city.satSubway, x, z, 8) > 0) {
        continue;
      }
      if (isHome(t)) unservedPop += housing[t]?.[lv] ?? 0;
      if (isShop(t) || isFactory(t)) unservedJobs += employment[t]?.[lv] ?? 0;
    }
  }
  return { unservedPop, unservedJobs };
}

function simulateProposal(
  city: City,
  savedCity: string,
  proposal: CandidateProposal,
  reserve: number,
): RailPlan | null {
  let draft: City;
  try {
    draft = City.load(savedCity);
  } catch {
    return null;
  }

  const startMoney = draft.money;
  const startActiveStops = draft.stats.activeStops ?? 0;
  const startRiders = draft.stats.riders ?? 0;
  const startRailCommuters = draft.stats.railCommuters ?? 0;
  const startTraffic = draft.stats.traffic ?? 0;
  const startHotspots = draft.stats.hotspots ?? 0;
  const startHappy = draft.stats.happy ?? 0;
  const startNet = draft.stats.net ?? 0;
  const startTrain = draft.stats.trainStations ?? 0;
  const startSubway = draft.stats.subwayStations ?? 0;

  const prevStopIds = new Set(
    (draft.activeStops || [])
      .filter((s) => s.kind === TILE.TRAIN_STATION || s.kind === TILE.SUBWAY_STATION)
      .map((s) => s.idx),
  );

  const builtStrokes: RailStroke[] = [];
  for (const stroke of proposal.strokes) {
    const q = draft.quote(stroke.tool, stroke.indices);
    if (
      q.error ||
      (q.cleared && q.cleared.length > 0) ||
      q.tiles.length !== stroke.indices.length
    ) {
      return null;
    }
    const annotated = { ...stroke, expectedCost: q.cost };
    if (!commitRailStroke(draft, annotated, reserve)) {
      return null;
    }
    builtStrokes.push(annotated);
  }

  const cost = startMoney - draft.money;
  if (cost <= 0 || draft.money < reserve) return null;

  const activeStopsGain = (draft.stats.activeStops ?? 0) - startActiveStops;
  const ridersGain = (draft.stats.riders ?? 0) - startRiders;
  const railCommutersGain = (draft.stats.railCommuters ?? 0) - startRailCommuters;
  const trafficDelta = (draft.stats.traffic ?? 0) - startTraffic;
  const hotspotsDelta = (draft.stats.hotspots ?? 0) - startHotspots;
  const upkeepDelta = (draft.stats.expenses ?? 0) - (city.stats.expenses ?? 0);

  if ((draft.stats.trainStations ?? 0) < startTrain) return null;
  if ((draft.stats.subwayStations ?? 0) < startSubway) return null;
  if ((draft.stats.happy ?? 0) < startHappy - 2) return null;

  const minStopsRequired = proposal.kind === 'extension' ? 1 : 2;
  if (activeStopsGain < minStopsRequired) return null;

  const newStopIds = new Set(
    (draft.activeStops || [])
      .filter((s) => s.kind === TILE.TRAIN_STATION || s.kind === TILE.SUBWAY_STATION)
      .map((s) => s.idx),
  );
  for (const oldStop of prevStopIds) {
    if (!newStopIds.has(oldStop)) return null;
  }

  const minRiders =
    proposal.kind === 'reconnect'
      ? 1
      : Math.min(40, Math.max(10, Math.round((city.stats.pop ?? 0) * 0.015)));
  if (ridersGain < minRiders) return null;

  if (proposal.kind !== 'reconnect') {
    const r = proposal.mode === 'subway' ? 8 : 9;
    let totalNewPop = 0;
    let totalNewJobs = 0;
    let opensNewArea = false;
    for (const s of proposal.stops) {
      const sx = s % N;
      const sz = (s / N) | 0;
      if (queryBox(city.satTrain, sx, sz, 7) === 0 && queryBox(city.satSubway, sx, sz, 7) === 0) {
        opensNewArea = true;
      }
      const { unservedPop, unservedJobs } = unservedCatchment(city, s, r);
      totalNewPop += unservedPop;
      totalNewJobs += unservedJobs;
    }
    if (!opensNewArea) return null;
    if (existingActiveCount(city) >= 2) {
      const minNewDemand = Math.min(
        250,
        Math.max(40, Math.round(((city.stats.pop ?? 0) + (city.stats.jobs ?? 0)) * 0.03)),
      );
      if (totalNewPop + totalNewJobs < minNewDemand) return null;
    }
  }

  if ((city.stats.pop ?? 0) < 8000 && proposal.kind !== 'reconnect' && draft.stats.net < 40) {
    return null;
  }

  if (
    draft.stats.net < 0 &&
    !(draft.money - reserve >= 6000 && draft.stats.net >= startNet - 250)
  ) {
    return null;
  }

  const reliefScore = Math.max(0, -trafficDelta) * 140 + Math.max(0, -hotspotsDelta) * 45;
  const stopBonus = activeStopsGain >= 2 ? 900 : 150;
  const hasDenseStops = proposal.stops.some((s) => HIGH_DENSE_TYPES.has(city.type[s]));
  const modeBonus =
    proposal.kind === 'reconnect'
      ? 1500
      : proposal.kind === 'extension'
        ? 600
        : proposal.mode === 'elevated'
          ? (city.stats.pop ?? 0) < 6000
            ? 700
            : 500
          : proposal.mode === 'subway'
            ? hasDenseStops || (city.stats.pop ?? 0) >= 20000
              ? 420
              : -250
            : 220;

  const valueScore =
    ridersGain +
    Math.max(0, railCommutersGain) * 2 +
    reliefScore +
    stopBonus +
    modeBonus -
    cost * 0.25 -
    upkeepDelta * 4;

  const modeLabel =
    proposal.mode === 'subway' ? 'subway' : proposal.mode === 'elevated' ? 'elevated rail' : 'rail';
  const actionVerb =
    proposal.kind === 'reconnect'
      ? `Reconnect ${modeLabel}`
      : proposal.kind === 'extension'
        ? `Extend ${modeLabel}`
        : `Build ${modeLabel}`;

  const reason = `${actionVerb} (+${activeStopsGain} active stops, +${ridersGain.toLocaleString('en-US')} riders) for $${cost.toLocaleString('en-US')}`;

  return {
    name: proposal.name,
    mode: proposal.mode,
    kind: proposal.kind,
    strokes: builtStrokes,
    stops: proposal.stops,
    cost,
    upkeepDelta,
    activeStopsGain,
    ridersGain,
    railCommutersGain,
    trafficDelta,
    score: Math.round(valueScore),
    reason,
  };
}

/**
 * Compute up to 3 distinct, costed, validated rail/subway transit plans
 * ranked by projected transit value. Returns [] if none is legal or worthwhile.
 */
export function railPlans(city: City | null | undefined, reserveNumber = 0): RailPlan[] {
  if (!isValidCity(city)) return [];
  const reserve = normalizeReserve(reserveNumber);
  const budget = city.money - reserve;
  const pop = city.stats.pop ?? 0;
  const jobs = city.stats.jobs ?? 0;
  const net = city.stats.net ?? 0;
  const traffic = city.stats.traffic ?? 0;

  if (pop <= 0 || jobs <= 0 || budget < 300) return [];

  const existing = analyzeExistingRail(city);
  const totalRailStations = (city.stats.trainStations ?? 0) + (city.stats.subwayStations ?? 0);
  const unpairedCount = Math.max(0, totalRailStations - existing.activeStopsSet.size);

  // Prevent early treasury drain on modest starter cities without existing unpaired stations.
  if (unpairedCount === 0) {
    if (pop < 4500 && budget < 7500 && traffic < 45) return [];
    if (net < 60 && budget < 10000) return [];
  }

  const maxPlanCost =
    pop < 6000
      ? Math.min(budget, Math.round(budget * (unpairedCount > 0 ? 0.65 : 0.45)))
      : Math.min(budget, Math.max(6000, Math.round(budget * 0.6)));
  if (maxPlanCost < 300) return [];

  const hubs = discoverDemandHubs(city, existing);
  if (hubs.resHubs.length === 0 && hubs.jobHubs.length === 0 && unpairedCount === 0) {
    return [];
  }

  const proposals = generateCandidateProposals(city, existing, hubs, maxPlanCost);
  if (proposals.length === 0) return [];

  const trials = selectTrialsForSimulation(proposals);
  const savedCity = city.save();
  const validated: RailPlan[] = [];
  for (const trial of trials) {
    const result = simulateProposal(city, savedCity, trial, reserve);
    if (result) validated.push(result);
  }

  if (validated.length === 0) return [];

  validated.sort((a, b) => b.score - a.score);

  const distinct: RailPlan[] = [];
  for (const plan of validated) {
    const overlaps = distinct.some(
      (chosen) =>
        chosen.mode === plan.mode &&
        plan.stops.some((s) => chosen.stops.some((cs) => manhattan(s, cs) <= 7)),
    );
    if (!overlaps) {
      distinct.push(plan);
      if (distinct.length >= 3) break;
    }
  }

  return distinct;
}

/**
 * Synchronous single-best rail plan API for Nova/mayor integration.
 * Returns null if no rail route is legal or worthwhile.
 */
export function railPlan(city: City | null | undefined, reserveNumber = 0): RailPlan | null {
  return railPlans(city, reserveNumber)[0] ?? null;
}
