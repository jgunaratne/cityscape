import {
  POWER_PER_TURBINE,
  WATER_PER_TOWER,
  isZone,
  isRoadType,
  TILE,
  TOOLS,
} from '../../src/shared/sim.ts';
import type { City } from '../../src/shared/sim.ts';
import { N } from '../../src/shared/world.ts';
import { housing } from '../../src/shared/zoning.ts';
import { districtLayouts } from './district.ts';
import type { PlannedDistrict } from './district.ts';

export interface AccessStreetResult {
  indices: number[];
  anchor: number;
  score: number;
  served: number;
}

export interface ExpansionChoice {
  id?: number;
  kind: 'district';
  category: 'district';
  tool: number;
  toolName: string;
  plan: PlannedDistrict;
  cost: number;
  indices: number[];
  score: number;
  reason: string;
  actionText: string;
}

// Find one short connecting street that gives existing zones access. Search
// outward from roads, not through occupied lots or the player's vacant zones.
export function accessStreet(
  city: City,
  reserved: ReadonlySet<number>,
  repair = false,
): AccessStreetResult | null {
  const grid = N * N;
  const prev = new Int32Array(grid).fill(-1);
  const depth = new Uint8Array(grid);
  const queue: number[] = [];
  const unserved: number[] = [];
  for (let i = 0; i < grid; i++) {
    if (isZone(city.type[i]) && !city.access[i] && (!repair || !city.level[i])) unserved.push(i);
    if (!isRoadType(city.type[i]) || city.crossing[i]) continue;
    queue.push(i);
    prev[i] = i;
  }
  if (!unserved.length) return null;
  for (let k = 0; k < queue.length; k++) {
    const i = queue[k];
    if (depth[i] >= 12) continue;
    for (const j of [i - 1, i + 1, i - N, i + N]) {
      if (j < 0 || j >= grid || prev[j] !== -1 || Math.abs((i % N) - (j % N)) > 1) continue;
      if (reserved.has(j) || city.type[j] || city.under[j] || city.over[j] || city.viaduct[j])
        continue;
      const x = j % N,
        z = Math.floor(j / N);
      if (city.terrain.water(x, z) || city.terrain.rugged(x, z)) continue;
      prev[j] = i;
      depth[j] = depth[i] + 1;
      queue.push(j);
    }
  }
  const near = new Map<number, number[]>();
  for (const lot of unserved) {
    for (let dz = -2; dz <= 2; dz++)
      for (let dx = -2; dx <= 2; dx++) {
        const j = lot + dz * N + dx;
        if (!depth[j] || Math.abs((lot % N) - (j % N)) > 2) continue;
        let list = near.get(j);
        if (!list) {
          list = [];
          near.set(j, list);
        }
        list.push(lot);
      }
  }
  let best: AccessStreetResult | null = null;
  for (const end of near.keys()) {
    const served = new Set<number>(),
      indices: number[] = [];
    let i = end;
    while (depth[i]) {
      indices.push(i);
      for (const lot of near.get(i) ?? []) served.add(lot);
      i = prev[i];
    }
    const score = served.size - 0.25 * indices.length;
    // A single isolated home may warrant a longer spur when the player is
    // explicitly fixing access, but not as a side cost of a new district.
    if ((repair || score > 0) && (!best || score > best.score))
      best = { indices: indices.reverse(), anchor: i, score, served: served.size };
  }
  return best;
}

export function expansionReserve(city: City): number {
  return city.stats.pop ? Math.min(1200, Math.round(150 + city.stats.expenses * 1.2)) : 150;
}

// Growth turns compare full neighborhoods, not individual pieces of upkeep.
// Keep new streets, homes, workplaces and sufficient utility headroom in
// every option, so even a city near capacity can keep extending its grid.
export function expansionChoices(city: City, reserve: number): ExpansionChoice[] {
  const { pop, net, happy } = city.stats;
  if (city.money <= reserve || happy < 38 || (pop > 0 && net < 0)) return [];
  for (const blocks of pop >= 3000 ? [4, 2, 1] : [2, 1]) {
    const layouts = districtLayouts(city, blocks, reserve);
    if (!layouts.length) continue;
    const reserved = new Set(layouts[0].actions.flatMap((a) => a.indices));
    const spur = accessStreet(city, reserved);
    const choices: ExpansionChoice[] = [];
    for (const plan of layouts) {
      const roads = plan.actions.find((a) => a.tool === TILE.ROAD);
      if (!roads) continue;
      const fee = (spur?.indices.length ?? 0) * TOOLS[TILE.ROAD].cost;
      let reconnected = 0;
      if (spur && city.money >= plan.cost + fee + reserve) {
        roads.indices.push(...spur.indices);
        plan.anchors.push(spur.anchor);
        plan.cost += fee;
        reconnected = spur.served;
      }
      const zones = plan.actions.filter((a) => isZone(a.tool));
      const lots = zones.reduce((total, a) => total + a.indices.length, 0);
      if (!zones.some((a) => housing[a.tool]) || !zones.some((a) => !housing[a.tool])) continue;
      const count = (tool: number): number =>
        plan.actions.find((a) => a.tool === tool)?.indices.length ?? 0;
      const power = city.stats.power + count(TILE.POWER) * POWER_PER_TURBINE;
      const waterCapacity = city.stats.water + count(TILE.WATER) * WATER_PER_TOWER;
      plan.summary = plan.actions
        .map((a) => `${a.indices.length} ${TOOLS[a.tool].name}`)
        .join(', ');
      const summary =
        `${roads.indices.length} road tiles, ${lots} new zones` +
        (reconnected ? `, access for ${reconnected} existing lots` : '');
      choices.push({
        kind: 'district',
        category: 'district',
        tool: TILE.RES,
        toolName: plan.name,
        plan,
        cost: plan.cost,
        indices: plan.actions.flatMap((a) => a.indices),
        score: 1000 + Math.round(plan.score / Math.max(1, pop / 100)),
        reason: `${summary}. ${plan.summary}. Opens with ${plan.residents} residents and ${plan.jobs} jobs. Total power capacity ${power}; water capacity ${waterCapacity}.`,
        actionText: `${plan.name}: ${summary} · $${plan.cost.toLocaleString('en-US')}`,
      });
    }
    if (choices.length) return choices;
  }
  return [];
}
