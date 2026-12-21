import type { DistrictPlan, PilotMode, PlanStroke } from '../../src/shared/protocol.ts';
import type { City, QuoteResult } from '../../src/shared/sim.ts';
import { urbanCore, preferredTier } from '../../src/shared/urbanCore.ts';
import { densities, zoneGroup } from '../../src/shared/zoning.ts';
import { railPlans, commitRailStroke } from './railPlan.ts';
import type { RailPlan } from './railPlan.ts';
import { expansionChoices } from './expansion.ts';
import type { ExpansionChoice } from './expansion.ts';
import { TILE, TOOLS, isRoadType, isZone } from '../../src/shared/sim.ts';
import { N, clamp, terrainFor } from '../../src/shared/world.ts';
import { planDistrict } from './district.ts';
import type { DistrictPlanResult, PlannedDistrict } from './district.ts';
import type { DistrictPriority } from './neighborhood.ts';
import { generateCandidates, requestChoice } from './planner.ts';
import type { PlannerCandidate, PlannerOptions } from './planner.ts';

export interface MayorOptions extends PlannerOptions {
  mode?: PilotMode | string;
  deferCommit?: boolean;
  expand?: boolean;
  transit?: boolean;
  requireExpansion?: boolean;
  optionsForExpansion?: ExpansionChoice[] | null;
}

export interface MayorTurnResult {
  action?: string;
  error?: string;
  district?: DistrictPlan;
  strokes?: PlanStroke[];
  commit?: (current: City, stroke?: PlanStroke, index?: number) => boolean;
}

interface MayorTerrain {
  isWater: (x: number, z: number) => boolean;
  isRugged: (x: number, z: number) => boolean;
  getBank?: (x: number, z: number) => number;
}

interface MayorReserve {
  reserve: number;
  explicit: boolean;
}

interface MayorChoiceBase {
  id?: number;
  tool: number;
  toolName: string;
  category: string;
  indices: number[];
  cost: number;
  score: number;
  reason: string;
  actionText: string;
}

interface MayorDistrictChoice extends MayorChoiceBase {
  kind: 'district';
  plan: PlannedDistrict;
}

interface MayorRailChoice extends MayorChoiceBase {
  kind: 'rail';
  route: RailPlan;
}

interface MayorBuildChoice extends MayorChoiceBase {
  kind: 'build';
}

interface MayorTaxChoice extends MayorChoiceBase {
  kind: 'tax';
  nextTax: number;
}

interface MayorSaveChoice extends MayorChoiceBase {
  kind: 'save';
}

type MayorChoice =
  | MayorDistrictChoice
  | MayorRailChoice
  | MayorBuildChoice
  | MayorTaxChoice
  | MayorSaveChoice;

type RankedMayorChoice = MayorChoice & { id: number };

const MAX_CHOICES = 12;
const MIN_TAX = 7;
const MAX_TAX = 12;
const TAX_TOOL = -1;
const SAVE_TOOL = -2;

function isValidCity(city: City | null | undefined): city is City {
  return Boolean(
    city &&
      city.type &&
      city.access &&
      city.stats &&
      typeof city.quote === 'function' &&
      typeof city.build === 'function' &&
      typeof city.buildDistrict === 'function' &&
      typeof city.refresh === 'function' &&
      typeof city.save === 'function',
  );
}

function getTerrain(options?: Partial<MayorTerrain> & MayorOptions): MayorTerrain {
  const fallback = terrainFor();
  return {
    isWater: typeof options?.water === 'function' ? options.water : fallback.water,
    isRugged: typeof options?.rugged === 'function' ? options.rugged : fallback.rugged,
    getBank: typeof options?.bank === 'function' ? options.bank : undefined,
  };
}

function computePrudentReserve(city: City, options?: MayorOptions): MayorReserve {
  if (
    typeof options?.reserve === 'number' &&
    Number.isFinite(options.reserve) &&
    options.reserve >= 0
  ) {
    return { reserve: options.reserve, explicit: true };
  }
  const pop = city.stats.pop ?? 0;
  const net = city.stats.net ?? 0;
  const expenses = city.stats.expenses ?? 0;
  if (pop === 0) {
    return { reserve: 150, explicit: false };
  }
  const fourMonthDeficit = net < 0 ? Math.abs(net) * 5 : 0;
  const reserve = clamp(Math.round(150 + expenses * 1.2 + fourMonthDeficit), 150, 1200);
  return { reserve, explicit: false };
}

function isCriticalUtility(city: City, tool: number): boolean {
  const { pop, power, water: waterCap } = city.stats;
  if (pop <= 0) return false;
  if (tool === TILE.WATER) return waterCap < pop;
  if (tool === TILE.POWER || tool === TILE.COAL || tool === TILE.NUCLEAR) {
    return power < pop;
  }
  return false;
}

function isSurfaceClear(city: City, idx: number): boolean {
  return (
    city.type[idx] === TILE.CLEAR &&
    city.site[idx] === 0 &&
    city.over[idx] === 0 &&
    city.under[idx] === 0 &&
    city.bus[idx] === 0 &&
    city.viaduct[idx] === 0
  );
}

function isSafeBuildTiles(city: City, tool: number, tiles: readonly number[]): boolean {
  if (!Array.isArray(tiles) || tiles.length === 0) return false;
  if (tool === TILE.CLEAR) return false;
  if (tool === TILE.BUS_STOP) {
    return tiles.every((i) => isRoadType(city.type[i]) && city.bus[i] === 0 && !city.crossing[i]);
  }
  if (tool === TILE.SUBWAY_TUNNEL) {
    return tiles.every((i) => city.under[i] === 0);
  }
  if (tool === TILE.SUBWAY_STATION) {
    return tiles.every(
      (i) => !city.portals[i] && (city.under[i] === 0 || city.under[i] === TILE.SUBWAY_TUNNEL),
    );
  }
  if (tool === TILE.ELEVATED_FREEWAY || tool === TILE.ELEVATED_RAIL) {
    return tiles.every(
      (i) => city.type[i] === 0 && !city.over[i] && !city.viaduct[i] && !city.site[i],
    );
  }
  return tiles.every(
    (i) => city.type[i] === 0 && !city.site[i] && !city.over[i] && !city.viaduct[i],
  );
}

function validateBuildCandidate(
  city: City,
  tool: number,
  indices: readonly number[],
  reserveInfo: MayorReserve,
): QuoteResult | null {
  if (!Number.isInteger(tool) || tool <= 0 || tool >= TOOLS.length) return null;
  if (!Array.isArray(indices) || indices.length === 0) return null;
  const q = city.quote(tool, indices);
  if (q.error || (q.cleared && q.cleared.length > 0)) return null;
  if (!isSafeBuildTiles(city, tool, q.tiles)) return null;

  const critical = !reserveInfo.explicit && isCriticalUtility(city, tool);
  const maxSpend = critical ? city.money : city.money - reserveInfo.reserve;
  if (q.cost > maxSpend) return null;
  return q;
}

function validateDistrictPlan(
  city: City,
  plan: DistrictPlanResult,
  reserveInfo: MayorReserve,
): plan is PlannedDistrict {
  if (!plan || 'error' in plan || !Array.isArray(plan.actions) || plan.actions.length === 0) {
    return false;
  }
  if (!Number.isFinite(plan.cost) || plan.cost <= 0) return false;
  if (city.money - plan.cost < reserveInfo.reserve) return false;
  if (city.money - plan.cost < (plan.reserve ?? 0)) return false;

  for (const action of plan.actions) {
    if (!Number.isInteger(action.tool) || action.tool === TILE.CLEAR) return false;
    if (!Array.isArray(action.indices) || action.indices.length === 0) return false;
    for (const idx of action.indices) {
      if (!isSurfaceClear(city, idx)) return false;
    }
  }
  return true;
}

function getToolName(tool: number, options?: MayorOptions, fallback = ''): string {
  const custom = Array.isArray(options?.tools) ? options.tools[tool]?.name : null;
  return custom || TOOLS[tool]?.name || fallback || `Tool ${tool}`;
}

function formatBuildAction(toolName: string, count: number, cost: number): string {
  const scope = count > 1 ? ` (${count} tiles)` : '';
  return `Built ${toolName}${scope} for $${cost.toLocaleString()}`;
}

async function addDistrictCandidates(
  pool: MayorChoice[],
  seenKeys: Set<string>,
  city: City,
  reserveInfo: MayorReserve,
): Promise<void> {
  const { pop, jobs, roads, net, power, water: waterCap, demand } = city.stats;
  const workers = pop * 0.58;
  const jobShortage = pop > 0 && jobs < workers * 0.95;
  const primaryPriority: DistrictPriority =
    pop === 0
      ? 'balanced'
      : jobShortage || (demand[1] + demand[2]) / 2 > demand[0] + 12
        ? 'jobs'
        : demand[0] >= 55
          ? 'homes'
          : 'balanced';

  const queries: Array<[number, DistrictPriority]> = [];
  if (roads === 0) {
    queries.push([2, 'balanced'], [4, 'balanced'], [1, 'balanced']);
  } else {
    const preferredBlocks: number = city.money - reserveInfo.reserve >= 4200 && pop >= 3000 ? 4 : 2;
    queries.push([preferredBlocks, primaryPriority]);
    if (preferredBlocks === 4) {
      queries.push([2, primaryPriority]);
    } else if (primaryPriority !== 'balanced') {
      queries.push([preferredBlocks, 'balanced']);
    } else {
      queries.push([preferredBlocks, demand[0] >= 55 ? 'homes' : 'jobs']);
    }
    if (preferredBlocks !== 1) {
      queries.push([1, primaryPriority]);
    }
  }

  for (const [blocks, priority] of queries) {
    const plan = await planDistrict(city, blocks, priority, { enabled: false });
    if (!validateDistrictPlan(city, plan, reserveInfo)) continue;

    const flatIndices = plan.actions.flatMap((a) => a.indices);
    const sig = `district:${plan.name}:${plan.cost}:${flatIndices.join(',')}`;
    if (seenKeys.has(sig)) continue;
    seenKeys.add(sig);

    let score;
    if (roads === 0) {
      score = blocks === 2 ? 1150 : blocks === 4 ? 1050 : 960;
    } else {
      const utilityDeficit = pop > 0 && (power < pop || waterCap < pop);
      const earlyDeficitLowDensity = pop > 0 && city.peak < 1000 && net < 0;
      const netPenalty = earlyDeficitLowDensity ? -320 : net < 0 ? -120 : 0;
      const headroomBonus =
        power >= pop * 1.15 && waterCap >= pop * 1.15 ? 40 : utilityDeficit ? -250 : 0;
      const sizeBonus = blocks === 4 ? 45 : blocks === 2 ? 30 : 0;
      const priorityMatch = priority === primaryPriority ? 35 : 0;
      const cashCushion = city.money - plan.cost - reserveInfo.reserve >= 400 ? 25 : -40;
      score = 780 + sizeBonus + priorityMatch + headroomBonus + netPenalty + cashCushion;
    }

    const label = `${plan.name} (${blocks} ${blocks === 1 ? 'block' : 'blocks'}, ${flatIndices.length} tiles)`;
    pool.push({
      id: 0,
      kind: 'district',
      plan,
      tool: TILE.RES,
      toolName: `${plan.name} (${blocks}b)`,
      category: 'district',
      indices: flatIndices,
      cost: plan.cost,
      score,
      reason: `Expand connected ${plan.name} (${blocks} ${blocks === 1 ? 'block' : 'blocks'}) adding ~${plan.residents} residents and ~${plan.jobs} jobs`,
      actionText: `Built district · ${label} for $${plan.cost.toLocaleString()}`,
    });
  }
}

function adjustPlannerScore(cand: PlannerCandidate, city: City): number {
  const {
    pop,
    jobs,
    happy,
    net,
    power,
    water: waterCap,
    traffic,
    schools,
    parks,
    busStops,
  } = city.stats;
  const workers = pop * 0.58;
  const tool = cand.tool;

  if (tool === TILE.POWER || tool === TILE.COAL || tool === TILE.NUCLEAR) {
    if (pop > 0 && power < pop)
      return 1500 + (tool === TILE.NUCLEAR ? 60 : tool === TILE.COAL ? 30 : 0);
    if (pop === 0 && power === 0) return 960;
    const headroomRatio = pop > 0 ? power / pop : 2;
    return headroomRatio < 1.15 ? 810 : 620;
  }
  if (tool === TILE.WATER) {
    if (pop > 0 && waterCap < pop) return 1480;
    if (pop === 0 && waterCap === 0) return 940;
    const headroomRatio = pop > 0 ? waterCap / pop : 2;
    return headroomRatio < 1.15 ? 790 : 600;
  }
  if (tool === TILE.SCHOOL) {
    if (net < 120 || pop < 1500) return 260;
    if (schools === 0 && pop >= 3000 && net >= 220) return 940;
    if (schools * 7500 < pop && net >= 180) return 750;
    return 440;
  }
  if (tool === TILE.PARK) {
    const targetParks = Math.max(2, Math.floor(pop / 450));
    const needHappy = happy < 78 ? 110 : happy < 88 ? 40 : 0;
    const parkNeed = parks < targetParks ? 65 : -40;
    return 620 + needHappy + parkNeed;
  }
  if (tool === TILE.BUS_STOP) {
    if (net < 35 || pop < 1500) return 220;
    if (busStops === 1) return 895; // Pair existing stop to activate bus network immediately.
    if (busStops === 0 && pop >= 4000 && traffic >= 34 && net >= 150) return 875;
    if (busStops < 4 && traffic >= 28 && net >= 60) return 710;
    return 430;
  }
  if (tool === TILE.TRANSIT) {
    if (net < 110 || pop < 16000) return 250;
    return 740;
  }
  if (tool === TILE.TRAIN_STATION || tool === TILE.SUBWAY_STATION) {
    const count =
      tool === TILE.TRAIN_STATION ? city.stats.trainStations : city.stats.subwayStations;
    if (net < 80 || pop < 5000) return 200;
    // Unpaired single station has zero ridership until paired.
    return count === 1 ? 720 : 390;
  }
  if (tool === TILE.RAIL) {
    return 240;
  }
  if (cand.category === 'road' || cand.category === 'transit_road') {
    if (city.stats.roads === 0) return 520;
    return clamp(cand.score, 320, 740);
  }
  if (isZone(tool)) {
    const utilityPenalty = pop > 0 && (power < pop || waterCap < pop) ? -320 : 0;
    const jobPenalty = tool === TILE.RES && pop > 0 && jobs < workers * 0.72 ? -120 : 0;
    return clamp(cand.score, 320, 790) + utilityPenalty + jobPenalty;
  }
  return clamp(cand.score, 250, 700);
}

function addPlannerCandidates(
  pool: MayorChoice[],
  seenKeys: Set<string>,
  city: City,
  reserveInfo: MayorReserve,
  options: MayorOptions,
  terrain: MayorTerrain,
): void {
  const localOpts: PlannerOptions = {
    maxCandidates: 20,
    ...(reserveInfo.explicit ? { reserve: reserveInfo.reserve } : {}),
    ...(Array.isArray(options?.tools) ? { tools: options.tools } : {}),
    water: terrain.isWater,
    rugged: terrain.isRugged,
    ...(terrain.getBank ? { bank: terrain.getBank } : {}),
  };

  const { candidates } = generateCandidates(city, localOpts);
  for (const cand of candidates) {
    // A station or a few disconnected tracks do not make a rail service.
    if (
      (
        [
          TILE.TRAIN_STATION,
          TILE.SUBWAY_STATION,
          TILE.SUBWAY_TUNNEL,
          TILE.RAIL,
        ] as readonly number[]
      ).includes(cand.tool)
    )
      continue;
    const q = validateBuildCandidate(city, cand.tool, cand.indices, reserveInfo);
    if (!q) continue;

    const sig = `build:${cand.tool}:${q.tiles.join(',')}`;
    if (seenKeys.has(sig)) continue;
    seenKeys.add(sig);

    const toolName = getToolName(cand.tool, options, cand.toolName);
    pool.push({
      id: 0,
      kind: 'build',
      tool: cand.tool,
      toolName,
      category: cand.category,
      indices: q.tiles,
      cost: q.cost,
      score: adjustPlannerScore(cand, city),
      reason: cand.reason,
      actionText: formatBuildAction(toolName, q.tiles.length, q.cost),
    });
  }
}

function addMixedDensityCandidates(
  pool: MayorChoice[],
  seenKeys: Set<string>,
  city: City,
  reserveInfo: MayorReserve,
  options: MayorOptions,
  terrain: MayorTerrain,
): void {
  const { pop, jobs, cJobs, iJobs, net, power, water: waterCap, demand } = city.stats;
  if (city.stats.roads === 0) return;

  const clearAcc: Array<{ idx: number; x: number; z: number }> = [];
  for (let i = 0; i < city.type.length; i++) {
    if (city.access[i] === 1 && isSurfaceClear(city, i)) {
      const x = i % N;
      const z = Math.floor(i / N);
      if (!terrain.isWater(x, z) && !terrain.isRugged(x, z)) {
        clearAcc.push({ idx: i, x, z });
      }
    }
  }
  if (clearAcc.length === 0) return;

  const workers = pop * 0.58;
  const powerHeadroom = power - pop;
  const waterHeadroom = waterCap - pop;
  if (pop > 0 && (powerHeadroom < 150 || waterHeadroom < 150)) return;

  const pickCluster = (avoidRes = false, maxCount = 5): number[] => {
    let best: { idx: number; x: number; z: number; s: number } | null = null;
    for (const tile of clearAcc) {
      let adjRes = 0;
      let adjInd = 0;
      for (let dz = -3; dz <= 3; dz++) {
        for (let dx = -3; dx <= 3; dx++) {
          const nx = tile.x + dx;
          const nz = tile.z + dz;
          if (nx < 0 || nx >= N || nz < 0 || nz >= N) continue;
          const t = city.type[nz * N + nx];
          if (t === TILE.RES || t === TILE.MED_RES || t === TILE.DENSE_RES) adjRes++;
          if (t === TILE.IND || t === TILE.MED_IND || t === TILE.DENSE_IND) adjInd++;
        }
      }
      const s = avoidRes ? -adjRes * 10 : -adjInd * 10;
      if (!best || s > best.s) best = { ...tile, s };
    }
    if (!best) return [];
    const cluster = [best.idx];
    for (const tile of clearAcc) {
      if (cluster.length >= maxCount) break;
      if (tile.idx === best.idx) continue;
      if (Math.hypot(tile.x - best.x, tile.z - best.z) <= 3.5) {
        cluster.push(tile.idx);
      }
    }
    return cluster;
  };

  const budget = city.money - reserveInfo.reserve;
  const specs: Array<{
    tool: number;
    avoidRes: boolean;
    maxLots: number;
    score: number;
    reason: string;
  }> = [];
  const earlyBoost = city.peak < 1000 && pop > 0 ? 150 : 0;

  if (demand[0] >= 42 && (demand[1] >= 25 || cJobs < pop * 0.42)) {
    const maxLots = Math.min(6, Math.floor(Math.min(powerHeadroom, waterHeadroom) / 60));
    if (maxLots >= 2) {
      specs.push({
        tool: TILE.MED_MIXED,
        avoidRes: false,
        maxLots: Math.min(maxLots, Math.max(2, Math.floor(budget / 85))),
        score: 735 + earlyBoost + (net < 0 ? 85 : 0) + (demand[0] + demand[1]) * 0.8,
        reason: 'Zone medium-density mixed use to add housing, retail jobs, and tax revenue',
      });
    }
  }

  if (demand[0] >= 50 && jobs >= workers * 0.78) {
    const maxLots = Math.min(6, Math.floor(Math.min(powerHeadroom, waterHeadroom) / 50));
    if (maxLots >= 2) {
      specs.push({
        tool: TILE.MED_RES,
        avoidRes: false,
        maxLots: Math.min(maxLots, Math.max(2, Math.floor(budget / 65))),
        score: 720 + earlyBoost + demand[0] * 1.1,
        reason: 'Zone medium-density housing along existing streets to grow population quickly',
      });
    }
  }

  if (demand[1] >= 40 || (pop > 400 && cJobs < pop * 0.35)) {
    specs.push({
      tool: TILE.MED_COM,
      avoidRes: false,
      maxLots: Math.min(4, Math.max(2, Math.floor(budget / 75))),
      score: 690 + demand[1] * 1.3 + (jobs < workers ? 70 : 0),
      reason: 'Zone medium-density commercial offices to expand local jobs',
    });
  }

  if (demand[2] >= 48 || (pop > 400 && iJobs < pop * 0.2)) {
    specs.push({
      tool: TILE.MED_IND,
      avoidRes: true,
      maxLots: Math.min(4, Math.max(2, Math.floor(budget / 75))),
      score: 675 + demand[2] * 1.2 + (jobs < workers ? 65 : 0),
      reason: 'Zone medium-density industry on the outskirts to supply jobs',
    });
  }

  const core = urbanCore(city);
  for (const spec of specs) {
    if (spec.maxLots < 1) continue;
    let cluster = pickCluster(spec.avoidRes, spec.maxLots);
    if (city.peak >= 1000 && core.radius && cluster.length) {
      const tier = (i: number): number => preferredTier(core, i % N, Math.floor(i / N));
      const band = tier(cluster[0]);
      cluster = cluster.filter((i) => tier(i) === band);
      const row = densities[zoneGroup(spec.tool)];
      if (row) {
        spec.tool = row[band - 1];
      }
      spec.reason = `Zone ${TOOLS[spec.tool].name} at the appropriate distance from downtown`;
    }
    const q = validateBuildCandidate(city, spec.tool, cluster, reserveInfo);
    if (!q) continue;

    const sig = `build:${spec.tool}:${q.tiles.join(',')}`;
    if (seenKeys.has(sig)) continue;
    seenKeys.add(sig);

    const toolName = getToolName(spec.tool, options);
    pool.push({
      id: 0,
      kind: 'build',
      tool: spec.tool,
      toolName,
      category: 'zone',
      indices: q.tiles,
      cost: q.cost,
      score: spec.score,
      reason: spec.reason,
      actionText: formatBuildAction(toolName, q.tiles.length, q.cost),
    });
  }
}

function addTaxCandidates(pool: MayorChoice[], city: City, reserveInfo: MayorReserve): void {
  const curTax = city.tax;
  const { pop, net, happy, demand } = city.stats;
  const avgDemand = (demand[0] + demand[1] + demand[2]) / 3;

  if (curTax < MIN_TAX) {
    const nextTax = Math.min(MIN_TAX, curTax + 1);
    pool.push({
      id: 0,
      kind: 'tax',
      nextTax,
      tool: TAX_TOOL,
      toolName: `Raise tax to ${nextTax}%`,
      category: 'tax',
      indices: [],
      cost: 0,
      score: 920,
      reason: `Raise tax rate by 1% from ${curTax}% toward ${MIN_TAX}..${MAX_TAX}% range`,
      actionText: `Raised tax rate from ${curTax}% to ${nextTax}% ($0)`,
    });
    return;
  }

  if (curTax > MAX_TAX) {
    const nextTax = Math.max(MAX_TAX, curTax - 1);
    pool.push({
      id: 0,
      kind: 'tax',
      nextTax,
      tool: TAX_TOOL,
      toolName: `Lower tax to ${nextTax}%`,
      category: 'tax',
      indices: [],
      cost: 0,
      score: 920,
      reason: `Lower tax rate by 1% from ${curTax}% toward ${MIN_TAX}..${MAX_TAX}% range`,
      actionText: `Lowered tax rate from ${curTax}% to ${nextTax}% ($0)`,
    });
    return;
  }

  if (pop === 0) return;

  if (
    curTax < MAX_TAX &&
    (net < 0 || (city.money <= reserveInfo.reserve && net < 40)) &&
    happy >= 52
  ) {
    const nextTax = curTax + 1;
    const urgency = net < -40 ? 150 : net < 0 ? 75 : 0;
    const lowCashBonus = city.money < 1400 && net < 0 ? 120 : 0;
    pool.push({
      id: 0,
      kind: 'tax',
      nextTax,
      tool: TAX_TOOL,
      toolName: `Raise tax to ${nextTax}%`,
      category: 'tax',
      indices: [],
      cost: 0,
      score: 690 + urgency + lowCashBonus,
      reason: `Raise tax rate from ${curTax}% to ${nextTax}% to shore up monthly budget`,
      actionText: `Raised tax rate from ${curTax}% to ${nextTax}% ($0)`,
    });
  }

  if (
    curTax > MIN_TAX &&
    net >= 120 &&
    (happy < 76 || avgDemand < 50 || Math.min(...demand) < 15 || (curTax >= 11 && net >= 180))
  ) {
    const nextTax = curTax - 1;
    const stimulusScore = 640 + (happy < 65 ? 110 : 0) + (curTax > 9 ? 60 : 0);
    pool.push({
      id: 0,
      kind: 'tax',
      nextTax,
      tool: TAX_TOOL,
      toolName: `Lower tax to ${nextTax}%`,
      category: 'tax',
      indices: [],
      cost: 0,
      score: stimulusScore,
      reason: `Lower tax rate from ${curTax}% to ${nextTax}% to boost happiness and demand`,
      actionText: `Lowered tax rate from ${curTax}% to ${nextTax}% ($0)`,
    });
  }
}

function addSaveCandidate(pool: MayorChoice[], city: City, reserveInfo: MayorReserve): void {
  const { net, pop } = city.stats;
  const lowTreasury = city.money <= reserveInfo.reserve;
  const score = lowTreasury ? 650 : pop > 0 && net < -30 && city.money < 1000 ? 730 : 150;
  pool.push({
    id: 0,
    kind: 'save',
    tool: SAVE_TOOL,
    toolName: 'Save funds',
    category: 'save',
    indices: [],
    cost: 0,
    score,
    reason: `Hold treasury at $${city.money.toLocaleString()} to preserve reserve`,
    actionText: `Saved treasury funds ($0 spent, $${city.money.toLocaleString()} on hand)`,
  });
}

function selectDiverseTop(pool: readonly MayorChoice[], limit = MAX_CHOICES): RankedMayorChoice[] {
  const sorted = [...pool].sort((a, b) => b.score - a.score);
  const chosen: MayorChoice[] = [];
  const chosenSet = new Set<MayorChoice>();

  const addBestOf = (predicate: (c: MayorChoice) => boolean): void => {
    const match = sorted.find((c) => !chosenSet.has(c) && predicate(c));
    if (match && chosen.length < limit) {
      chosen.push(match);
      chosenSet.add(match);
    }
  };

  addBestOf((c) => c.kind === 'district');
  addBestOf((c) => c.category === 'utility');
  addBestOf((c) => c.category === 'service');
  addBestOf((c) => c.category === 'zone');
  addBestOf(
    (c) =>
      c.category === 'zone' &&
      (c.tool === TILE.COM ||
        c.tool === TILE.IND ||
        c.tool === TILE.MED_COM ||
        c.tool === TILE.MED_IND ||
        c.tool === TILE.MED_MIXED ||
        c.tool === TILE.DENSE_COM),
  );
  addBestOf((c) => c.category === 'road' || c.category === 'transit_road');
  addBestOf((c) => c.kind === 'tax');
  addBestOf((c) => c.kind === 'save');

  for (const c of sorted) {
    if (chosen.length >= limit) break;
    if (!chosenSet.has(c)) {
      chosen.push(c);
      chosenSet.add(c);
    }
  }

  chosen.sort((a, b) => b.score - a.score);
  return chosen.map((c, idx) => ({ ...c, id: idx + 1 }));
}

// Start at a connected street and keep each drag contiguous. Row-major
// slices can otherwise jump across an empty block halfway through a road.
function roadStrokes(indices: readonly number[], anchors: readonly number[]): PlanStroke[] {
  const remaining = new Set<number>(indices),
    connected = new Set<number>(anchors),
    result: PlanStroke[] = [];
  const neighbors = (i: number): number[] =>
    [i - 1, i + 1, i - N, i + N].filter((j) => Math.abs((j % N) - (i % N)) <= 1);
  while (remaining.size) {
    let i =
      [...remaining].find((tile) => neighbors(tile).some((j) => connected.has(j))) ??
      remaining.values().next().value!;
    let heading = 0;
    const run: number[] = [];
    while (run.length < 8 && remaining.has(i)) {
      run.push(i);
      remaining.delete(i);
      connected.add(i);
      const next = neighbors(i).filter((j) => remaining.has(j));
      if (!next.length) break;
      const j = next.includes(i + heading) ? i + heading : next[0];
      heading = j - i;
      i = j;
    }
    result.push({ tool: TILE.ROAD, indices: run });
  }
  return result;
}

function executeChoice(city: City, choice: MayorChoice): { ok: boolean } {
  if (choice.kind === 'save') {
    return { ok: true };
  }
  if (choice.kind === 'tax') {
    city.tax = choice.nextTax;
    city.refresh();
    return { ok: true };
  }
  if (choice.kind === 'district') {
    const res = city.buildDistrict(choice.plan);
    if (res.error) return { ok: false };
    return { ok: true };
  }
  if (choice.kind === 'build') {
    const res = city.build(choice.tool, choice.indices);
    if (res.error) return { ok: false };
    return { ok: true };
  }
  return { ok: false };
}

function explainGeminiError(errorCode: string | undefined): string {
  if (errorCode === 'output_limit')
    return 'Gemini reached its response limit before choosing a plan.';
  if (errorCode === 'empty_response' || errorCode === 'missing_text')
    return 'Gemini returned no plan.';
  if (errorCode === 'unknown_option_id') return 'Gemini chose a plan that was not offered.';
  if (errorCode === 'invalid_json') return 'Gemini did not return a complete plan.';
  if (errorCode === 'not_configured') {
    return 'Gemini is not configured or enabled for this mayor turn.';
  }
  if (errorCode === 'no_fetch') {
    return 'Fetch is unavailable for Gemini requests.';
  }
  if (errorCode === 'timeout') {
    return 'Gemini request timed out.';
  }
  if (errorCode === 'aborted') {
    return 'Mayor turn was cancelled.';
  }
  if (errorCode === 'network_error') {
    return 'Gemini network request failed.';
  }
  if (typeof errorCode === 'string' && errorCode.startsWith('http_')) {
    return `Gemini request failed (${errorCode}).`;
  }
  return 'Gemini returned an invalid or unusable selection.';
}

export async function mayorTurn(
  city: City | null | undefined,
  options: MayorOptions = {},
): Promise<MayorTurnResult> {
  if (!isValidCity(city)) {
    return { error: 'Invalid city state.' };
  }
  if (options?.signal?.aborted) {
    return { error: 'Mayor turn was cancelled.' };
  }

  const mode = options?.mode ?? 'local';
  if (mode !== 'local' && mode !== 'gemini') {
    return { error: 'Unsupported mayor mode.' };
  }

  const terrain = getTerrain({ ...city.terrain, ...options });
  const reserveInfo = computePrudentReserve(city, options);
  // A dedicated growth turn offers Gemini a choice of actual expansions.
  // Normal maintenance turns retain the full range of services and tax tools.
  const pool: MayorChoice[] =
    options.optionsForExpansion ??
    (options.expand ? expansionChoices(city, reserveInfo.reserve) : []);
  if (options.transit && !pool.length && city.stats.pop && city.stats.net > 0) {
    for (const route of railPlans(city, reserveInfo.reserve)) {
      if (route.railCommutersGain <= 0 && route.kind !== 'reconnect') continue;
      pool.push({
        kind: 'rail',
        category: 'rail',
        route,
        tool: route.strokes[0].tool,
        toolName: route.name,
        indices: route.strokes.flatMap((s) => s.indices),
        cost: route.cost,
        score: route.score,
        reason: `${route.reason}. Estimated peak car trips avoided: ${route.railCommutersGain}. Monthly upkeep change: ${route.upkeepDelta}.`,
        actionText: `${route.name} · ${route.activeStopsGain} more active stops · $${route.cost.toLocaleString('en-US')}`,
      });
    }
  }
  if (!pool.length) {
    if (options.requireExpansion)
      return { error: 'No connected expansion fits the available land and budget.' };
    const seenKeys = new Set<string>();
    await addDistrictCandidates(pool, seenKeys, city, reserveInfo);
    addPlannerCandidates(pool, seenKeys, city, reserveInfo, options, terrain);
    addMixedDensityCandidates(pool, seenKeys, city, reserveInfo, options, terrain);
    addTaxCandidates(pool, city, reserveInfo);
    addSaveCandidate(pool, city, reserveInfo);
  }

  const choices = selectDiverseTop(pool, MAX_CHOICES);
  if (choices.length === 0) {
    return { error: 'No safe mayor action is available this turn.' };
  }

  let selected: RankedMayorChoice | undefined = choices[0];

  if (mode === 'gemini') {
    const geminiOptions: MayorOptions = {
      enabled: options.enabled === true,
      choiceOnly: true,
      model: options?.model,
      apiKey: options?.apiKey,
      signal: options?.signal,
      timeoutMs: options?.timeoutMs,
      fetchImpl: options?.fetchImpl,
      silent: options?.silent ?? true,
      ...(typeof options?.logger === 'function' ? { logger: options.logger } : {}),
    };

    let pick;
    try {
      pick = await requestChoice(city, choices, reserveInfo, geminiOptions);
    } catch {
      return {
        error: options?.signal?.aborted ? 'Mayor turn was cancelled.' : 'Gemini request failed.',
      };
    }

    if (options?.signal?.aborted) {
      return { error: 'Mayor turn was cancelled.' };
    }
    if (!pick?.ok) {
      return { error: explainGeminiError(pick?.errorCode) };
    }

    selected = choices.find((c) => c.id === pick.candidate?.id);
    if (!selected) {
      return { error: 'Gemini selected an unknown option.' };
    }
  }

  if (selected.kind === 'rail') {
    const { strokes, cost } = selected.route;
    const commit = (current: City, stroke?: PlanStroke, index?: number): boolean => {
      if (!stroke) return false;
      const reserve = computePrudentReserve(current, options).reserve;
      if (!index && current.money - cost < reserve) return false;
      return commitRailStroke(current, stroke, reserve);
    };
    if (options.deferCommit) return { action: selected.actionText, strokes, commit };
    for (const [k, stroke] of strokes.entries())
      if (!commit(city, stroke, k)) return { error: 'Rail corridor changed.' };
    return { action: selected.actionText };
  }
  if (options.deferCommit) {
    const previousTax = city.tax;
    // The player can build and time can advance while the request is in flight.
    // Commit the validated action, never the old planning snapshot.
    // A district becomes ordinary player strokes: streets and utilities first,
    // then short zoning drags. Each is independently checked and paid for.
    if (selected.kind === 'district') {
      const plan = selected.plan;
      const strokes: PlanStroke[] = [];
      for (const { tool, indices } of [...plan.actions].sort(
        (a, b) => Number(isZone(a.tool)) - Number(isZone(b.tool)),
      )) {
        if (tool === TILE.ROAD) strokes.push(...roadStrokes(indices, plan.anchors));
        else
          for (let i = 0; i < indices.length; i += 8)
            strokes.push({ tool, indices: indices.slice(i, i + 8) });
      }
      return {
        action: selected.actionText,
        district: plan,
        strokes,
        commit(current: City, stroke?: PlanStroke, index?: number): boolean {
          if (!stroke) return false;
          const reserve = computePrudentReserve(current, options);
          if (
            index === 0 &&
            (!validateDistrictPlan(current, plan, reserve) ||
              (plan.anchors.length && !plan.anchors.some((i) => isRoadType(current.type[i]))))
          )
            return false;
          if (!stroke.indices.every((i) => isSurfaceClear(current, i))) return false;
          const q = validateBuildCandidate(current, stroke.tool, stroke.indices, reserve);
          if (!q || q.tiles.length !== stroke.indices.length) return false;
          return !current.build(stroke.tool, stroke.indices).error;
        },
      };
    }
    const chosen = selected;
    const strokes: PlanStroke[] =
      chosen.kind === 'build' ? [{ tool: chosen.tool, indices: chosen.indices }] : [];
    return {
      action: chosen.actionText,
      strokes,
      commit(current: City): boolean {
        const reserve = computePrudentReserve(current, options);
        if (chosen.kind === 'tax' && current.tax !== previousTax) return false;
        if (chosen.kind === 'build') {
          const q = validateBuildCandidate(current, chosen.tool, chosen.indices, reserve);
          if (!q || q.cost !== chosen.cost || q.tiles.length !== chosen.indices.length)
            return false;
        }
        return executeChoice(current, chosen).ok;
      },
    };
  }
  const result = executeChoice(city, selected);
  if (!result.ok) {
    return { error: 'Selected action could not be applied to the city.' };
  }
  return { action: selected.actionText };
}
