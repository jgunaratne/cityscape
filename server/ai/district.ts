import type { DistrictPlan, PlanAction, PlanSource } from '../../src/shared/protocol.ts';
import { urbanCore } from '../../src/shared/urbanCore.ts';
import { City, TILE, TOOLS, isZone } from '../../src/shared/sim.ts';
import { N } from '../../src/shared/world.ts';
import { DISTRICT_ARCHETYPES, buildNeighborhoodTools } from './neighborhood.ts';
import type { DistrictArchetype, DistrictPriority } from './neighborhood.ts';
import { isGeminiConfigured, requestChoice } from './planner.ts';
import type { GeminiClientOptions } from './planner.ts';

export interface SitePlan {
  roads: number[];
  approach: number[];
  lots: number[];
  anchors: number[];
  center: [number, number];
}

export interface PlannedDistrict extends DistrictPlan {
  residents: number;
  jobs: number;
  summary: string;
  score: number;
  reason: string;
}

export type DistrictPlanResult = PlannedDistrict | { error: string };

interface SiteReach {
  prev: Int32Array;
  depth: Uint8Array;
}

interface BestSiteCandidate {
  x: number;
  z: number;
  w: number;
  h: number;
  score: number;
  entrance: number;
}

const road = (type: number): boolean =>
  type === TILE.ROAD ||
  (type >= TILE.ONE_WAY && type <= TILE.FREEWAY) ||
  type === TILE.MEGA_HIGHWAY;
const layouts = DISTRICT_ARCHETYPES;

// Every fifth column/row is a street. Sharing a perimeter with an existing
// neighborhood saves money and leaves every new lot within two tiles of a road.
function bestSite(
  city: City,
  cols: number,
  rows: number,
  expand = false,
  reach: SiteReach | null = null,
): SitePlan | null {
  const w = 5 * cols,
    h = 5 * rows;
  const hasRoads = city.stats.roads > 0;
  const core = urbanCore(city);
  const occupied = new Uint8Array(N * N);
  const streets = new Uint8Array(N * N);
  for (let i = 0; i < occupied.length; i++) {
    const x = i % N,
      z = Math.floor(i / N);
    streets[i] = Number(road(city.type[i]));
    occupied[i] = Number(
      Boolean(
        city.under[i] ||
          city.viaduct[i] ||
          city.over[i] ||
          city.bus[i] ||
          city.terrain.water(x, z) ||
          city.terrain.rugged(x, z) ||
          (city.type[i] && !streets[i]),
      ),
    );
  }
  let best: BestSiteCandidate | null = null;
  for (let z = 1; z < N - h - 1; z++) {
    site: for (let x = 1; x < N - w - 1; x++) {
      let links = 0,
        reused = 0;
      for (let v = 0; v <= h; v++)
        for (let u = 0; u <= w; u++) {
          const i = (z + v) * N + x + u;
          if (occupied[i]) continue site;
          if (streets[i]) {
            if (u % 5 && v % 5) continue site;
            reused++;
          }
          if (
            (u === 0 && streets[i - 1]) ||
            (u === w && streets[i + 1]) ||
            (v === 0 && streets[i - N]) ||
            (v === h && streets[i + N])
          )
            links++;
        }
      let entrance = -1;
      if (hasRoads && !links && !reused) {
        if (!reach) continue;
        for (let v = 0; v <= h; v++)
          for (let u = 0; u <= w; u++) {
            if (u && v && u < w && v < h) continue;
            const j = (z + v) * N + x + u;
            if (reach.depth[j] && (entrance < 0 || reach.depth[j] < reach.depth[entrance]))
              entrance = j;
          }
        if (entrance < 0) continue;
      }
      if (expand && reused >= (w + 1) * (h + 1) - cols * rows * 16) continue;
      const score =
        5 * reused +
        links -
        (entrance < 0 || !reach ? 0 : 3 * reach.depth[entrance]) -
        Math.hypot(x + w / 2 - core.x, z + h / 2 - core.z) * (core.radius > 12 ? 1.6 : 0.4);
      if (!best || score > best.score) best = { x, z, w, h, score, entrance };
    }
  }
  if (!best && hasRoads && !reach) {
    // Fully developed frontages can leave a narrow gap between a street and
    // the next district. Find the shortest non-destructive approach on land.
    const queue: number[] = [],
      prev = new Int32Array(N * N),
      depth = new Uint8Array(N * N);
    for (let i = 0; i < streets.length; i++) if (streets[i] && !city.crossing[i]) queue.push(i);
    for (let k = 0; k < queue.length; k++) {
      const i = queue[k];
      if (depth[i] >= 16) continue;
      for (const j of [i + 1, i - 1, i + N, i - N]) {
        if (
          j < 0 ||
          j >= N * N ||
          Math.abs((i % N) - (j % N)) > 1 ||
          streets[j] ||
          occupied[j] ||
          depth[j]
        )
          continue;
        prev[j] = i;
        depth[j] = depth[i] + 1;
        queue.push(j);
      }
    }
    return bestSite(city, cols, rows, expand, { prev, depth });
  }
  if (!best) return null;
  const { x, z } = best;
  const anchors = new Set<number>(),
    roads: number[] = [],
    lots: number[] = [];
  for (let v = 0; v <= h; v++)
    for (let u = 0; u <= w; u++) {
      const i = (z + v) * N + x + u;
      if (u % 5 && v % 5) lots.push(i);
      else {
        if (!streets[i]) roads.push(i);
        for (const j of [i, i - 1, i + 1, i - N, i + N]) if (streets[j]) anchors.add(j);
      }
    }
  const approach: number[] = [];
  if (best.entrance >= 0 && reach) {
    let i = reach.prev[best.entrance];
    while (reach.depth[i]) {
      approach.push(i);
      i = reach.prev[i];
    }
    anchors.add(i);
    approach.reverse();
  }
  const center: [number, number] = [x + w / 2, z + h / 2];
  return { roads, approach, lots, anchors: [...anchors], center };
}

function propose(
  city: City,
  site: SitePlan,
  layout: DistrictArchetype,
  blocks: number,
  reserve: number,
  priority: DistrictPriority,
  headroom = 0,
): PlannedDistrict | null {
  const { stats: s } = city;
  const parcels = new Map<number, number[]>();
  function add(tool: number, i: number): void {
    let list = parcels.get(tool);
    if (!list) {
      list = [];
      parcels.set(tool, list);
    }
    list.push(i);
  }
  for (const i of site.approach) add(TILE.ROAD, i);
  for (const i of site.roads) add(TILE.ROAD, i);
  const roadCost = (site.approach.length + site.roads.length) * TOOLS[TILE.ROAD].cost;
  const lotBudget = city.money - reserve - roadCost;
  if (lotBudget <= 0) return null;
  const lotTools = buildNeighborhoodTools(
    city,
    site,
    layout,
    blocks,
    priority,
    lotBudget,
    headroom,
  );
  if (!lotTools) return null;
  for (let n = 0; n < site.lots.length; n++) {
    add(lotTools[n], site.lots[n]);
  }
  const actions: PlanAction[] = [...parcels]
    .map(([tool, indices]) => ({ tool, indices }))
    .sort((a, b) => {
      const rank = (t: number): number => (t === TILE.ROAD ? 0 : isZone(t) ? 2 : 1);
      return rank(a.tool) - rank(b.tool);
    });
  const cost = actions.reduce(
    (sum, a) =>
      sum + (a.tool === TILE.SCHOOL ? TOOLS[a.tool].cost : TOOLS[a.tool].cost * a.indices.length),
    0,
  );
  const plan = {
    name: layout.name,
    actions,
    anchors: [...site.anchors],
    center: site.center,
    cost,
    reserve,
    blocks,
  };
  if (cost + reserve > city.money) return null;
  const draft = City.load(city.save());
  if (draft.buildDistrict(plan).error) return null;
  // Project the opening-day capacity on the preview copy only. The real
  // purchase reserves empty lots and construction happens in the simulation.
  for (const { tool, indices } of actions)
    if (isZone(tool))
      for (const i of indices) {
        draft.level[i] = 1;
        draft.buildMonths[i] = 0;
      }
  draft.refresh();
  const residents = draft.stats.pop - s.pop,
    jobs = draft.stats.jobs - s.jobs;
  const balance = Math.abs(draft.stats.jobs - draft.stats.pop * 0.58);
  const score = priority === 'homes' ? residents : priority === 'jobs' ? jobs : -balance;
  const summary = actions.map((a) => `${a.indices.length} ${TOOLS[a.tool].name}`).join(', ');
  const reason = `${layout.name}: ${summary}. After construction: ${residents} more residents, ${jobs} more jobs. Projected monthly balance: ${draft.stats.net}. Priority: ${priority}.`;
  return { ...plan, residents, jobs, summary, score, reason };
}

// For large cities, newly served lots and upgrades elsewhere in the city can
// consume the opening capacity of a district before the first houses arrive.
// Reserve room for both, falling back to less slack on tight budgets.
export function districtLayouts(city: City, blocks: number, reserve: number): PlannedDistrict[] {
  const site =
    bestSite(city, blocks === 1 ? 1 : 2, blocks === 4 ? 2 : 1, true) ||
    (blocks === 2 ? bestSite(city, 1, 2, true) : null);
  if (!site || !site.roads.length) return [];
  const buffer = Math.min(36000, Math.ceil(city.stats.pop * 0.06), blocks * 8000);
  for (const extra of new Set([buffer, 0])) {
    const options = layouts
      .map((layout) => propose(city, site, layout, blocks, reserve, 'balanced', extra))
      .filter((p): p is PlannedDistrict => p !== null);
    if (options.length) return options;
  }
  return [];
}

export async function planDistrict(
  city: City,
  blocks: number,
  priority: DistrictPriority | string,
  options: GeminiClientOptions = {},
): Promise<DistrictPlanResult> {
  if (
    ![1, 2, 4].includes(blocks) ||
    (priority !== 'balanced' && priority !== 'homes' && priority !== 'jobs')
  )
    return { error: 'Choose a district size and priority.' };
  const site =
    bestSite(city, blocks === 1 ? 1 : 2, blocks === 4 ? 2 : 1) ||
    (blocks === 2 ? bestSite(city, 1, 2) : null);
  if (!site)
    return {
      error: 'No connected site fits. Try a smaller district or extend a road to open plains.',
    };
  const reserve = Math.max(
    100,
    Math.min(1000, city.stats.expenses + Math.max(0, -city.stats.net) * 3),
  );
  const growthBuffer = city.stats.pop > 0 ? Math.min(4000, Math.ceil(city.stats.pop * 0.14)) : 0;
  let plans: PlannedDistrict[] = [];
  for (const extra of new Set([growthBuffer, 0])) {
    plans = layouts
      .map((l) => propose(city, site, l, blocks, reserve, priority, extra))
      .filter((p): p is PlannedDistrict => p !== null)
      .sort((a, b) => b.score - a.score);
    if (plans.length) break;
  }
  if (!plans.length)
    return {
      error: 'No affordable plan yet. Try a smaller size, add utilities, or wait for more income.',
    };
  let plan = plans[0],
    source: PlanSource = 'local',
    reason = 'Best local fit for your growth priority.';
  if (isGeminiConfigured(options)) {
    const choices = plans.map((p, i) => ({
      id: i + 1,
      category: 'district',
      toolName: p.name,
      indices: p.actions.flatMap((a) => a.indices),
      score: p.score,
      cost: p.cost,
      reason: p.reason,
      plan: p,
    }));
    const pick = await requestChoice(city, choices, { reserve }, options);
    if (pick.ok) {
      plan = pick.candidate.plan;
      source = 'gemini';
      reason = pick.reason;
    } else {
      source = 'fallback';
      reason = 'Gemini did not return a usable plan. Review this local alternative.';
    }
  }
  return { ...plan, source, reason };
}
