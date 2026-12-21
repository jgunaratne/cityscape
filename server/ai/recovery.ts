import { N, POWER_PER_TURBINE, TILE, TOOLS, WATER_PER_TOWER } from '../../src/shared/sim.ts';
import type { City } from '../../src/shared/sim.ts';
import { growthNeeds } from '../../src/shared/capacity.ts';
import type { GrowthNeed } from '../../src/shared/capacity.ts';
import type { DistrictPlan, PlanAction } from '../../src/shared/protocol.ts';
import { isHome, isFactory } from '../../src/shared/zoning.ts';
import { urbanCore } from '../../src/shared/urbanCore.ts';
import { accessStreet } from './expansion.ts';
import { requestChoice } from './planner.ts';
import type { GeminiClientOptions } from './planner.ts';

interface RecoverySite {
  i: number;
  x: number;
  z: number;
  homes: number;
  industry: number;
  services: number;
  suitability: number;
}

export interface RecoveryChoice {
  id: number;
  plan: DistrictPlan;
  indices: number[];
  toolName: string;
  category: 'recovery';
  cost: number;
  tool: number;
  score: number;
  reason: string;
}

export type RecoveryChoicesResult =
  | { choices: RecoveryChoice[]; error?: undefined }
  | { error: string; choices?: undefined };

function sites(city: City, parks: boolean): RecoverySite[] {
  const core = urbanCore(city);
  const sites: RecoverySite[] = [];
  for (let i = 0; i < city.type.length; i++) {
    if (
      city.type[i] ||
      city.site[i] ||
      city.over[i] ||
      city.under[i] ||
      city.bus[i] ||
      city.viaduct[i]
    )
      continue;
    const x = i % N,
      z = Math.floor(i / N);
    if (city.terrain.water(x, z) || city.terrain.rugged(x, z)) continue;
    let homes = 0,
      industry = 0,
      services = 0,
      green = 0;
    for (let row = Math.max(0, z - 2); row <= Math.min(N - 1, z + 2); row++)
      for (let col = Math.max(0, x - 2); col <= Math.min(N - 1, x + 2); col++) {
        const t = city.type[row * N + col];
        if (isHome(t)) homes++;
        if (isFactory(t)) industry++;
        if (t === TILE.POWER || t === TILE.WATER) services++;
        if (t === TILE.PARK) green++;
      }
    if (parks && !homes) continue;
    const distance = Math.hypot(x - core.x, z - core.z);
    // Utilities work citywide. Prefer already-serviced outer blocks, not
    // central housing, distant wilderness or a pristine residential street.
    const suitability = parks
      ? 6 * homes - 5 * green
      : (city.access[i] ? 23 : 0) +
        Math.min(12, 3 * industry) +
        Math.min(10, services * 3) -
        homes * 4 -
        Math.abs(distance - core.radius) * 0.6;
    sites.push({ i, x, z, homes, industry, services, suitability });
  }
  return sites.sort((a, b) => b.suitability - a.suitability);
}

function proposal(
  city: City,
  needs: GrowthNeed,
  actions: PlanAction[],
  anchors: number[],
  reason: string,
): Omit<RecoveryChoice, 'id'> | null {
  const indices = actions.flatMap((a) => a.indices);
  if (!indices.length) return null;
  const cost = actions.reduce((sum, a) => sum + TOOLS[a.tool].cost * a.indices.length, 0);
  if (cost > city.money) return null;
  const xs = indices.map((i) => i % N),
    zs = indices.map((i) => Math.floor(i / N));
  const center: [number, number] = [
    (Math.min(...xs) + Math.max(...xs)) / 2,
    (Math.min(...zs) + Math.max(...zs)) / 2,
  ];
  const count = (t: number): number => actions.find((a) => a.tool === t)?.indices.length ?? 0;
  const addedPower = count(TILE.POWER) * POWER_PER_TURBINE,
    addedWater = count(TILE.WATER) * WATER_PER_TOWER;
  const name =
    needs.issue === 'utilities'
      ? 'Utility expansion'
      : needs.issue === 'access'
        ? 'Neighborhood access'
        : 'Neighborhood park';
  const plan: DistrictPlan = {
    name,
    center,
    actions,
    anchors,
    blocks: 1,
    cost,
    reserve: 0,
    recovery: needs.issue,
    addedPower,
    addedWater,
    priorPower: city.stats.power,
    priorWater: city.stats.water,
    reason: `${needs.reason} ${reason} Site: ${Math.round(center[0]) + 1}, ${Math.round(center[1]) + 1}.`,
  };
  return {
    plan,
    indices,
    toolName: name,
    category: 'recovery',
    cost,
    tool: actions[0].tool,
    score: 100,
    reason: `${plan.reason} Adds ${addedPower} power and ${addedWater} water capacity.`,
  };
}

export function recoveryChoices(city: City): RecoveryChoicesResult {
  const needs = growthNeeds(city);
  if (!needs) return { error: 'No growth shortage remains. You can preview a district instead.' };
  const choices: RecoveryChoice[] = [];
  function add(actions: PlanAction[], anchors: number[], reason: string): void {
    const candidate = proposal(city, needs!, actions, anchors, reason);
    if (candidate) choices.push({ ...candidate, id: choices.length + 1 });
  }
  if (needs.issue === 'access') {
    const spur = accessStreet(city, new Set(), true);
    if (spur)
      add(
        [{ tool: TILE.ROAD, indices: spur.indices }],
        [spur.anchor],
        `Connects ${spur.served} lots to an existing road.`,
      );
    else return { error: 'No short street can reach these lots. Extend a road toward them first.' };
  } else {
    const parks = needs.issue === 'happiness';
    const free = sites(city, parks);
    const ready = Math.max(1, city.stats.pop);
    const required = Math.max(ready, needs.target);
    const targets = [required, Math.ceil(required * 1.08), ready];
    const used: RecoverySite[] = [];
    for (const target of targets) {
      const turbines = parks
        ? 0
        : Math.ceil(Math.max(0, target - city.stats.power) / POWER_PER_TURBINE);
      const towers = parks
        ? 0
        : Math.ceil(Math.max(0, target - city.stats.water) / WATER_PER_TOWER);
      const total = parks ? 1 : turbines + towers;
      if (!total || total > 128 || total > free.length) continue;
      const anchor =
        free.find((a) => used.every((b) => Math.hypot(a.x - b.x, a.z - b.z) >= 6)) ?? free[0];
      if (!anchor) continue;
      used.push(anchor);
      const nearby = free.filter(
        (a) => Math.abs(a.x - anchor.x) <= 10 && Math.abs(a.z - anchor.z) <= 10,
      );
      if (nearby.length < total) continue;
      const score = (a: RecoverySite): number =>
        a.suitability - 2 * Math.hypot(a.x - anchor.x, a.z - anchor.z);
      const selected = nearby
        .sort((a, b) => score(b) - score(a))
        .slice(0, total)
        .map((a) => a.i);
      if (choices.some((c) => c.indices.join() === selected.join())) continue;
      const location = anchor.services
        ? 'near existing utilities'
        : anchor.industry
          ? 'near industry'
          : city.access[anchor.i]
            ? 'on road-served land'
            : 'on clear land';
      if (parks)
        add(
          [{ tool: TILE.PARK, indices: selected }],
          [],
          `Adds green space near ${anchor.homes} housing lots. Happiness may also need other services.`,
        );
      else {
        const actions: PlanAction[] = [];
        if (turbines) actions.push({ tool: TILE.POWER, indices: selected.slice(0, turbines) });
        if (towers) actions.push({ tool: TILE.WATER, indices: selected.slice(turbines) });
        const coverage =
          target < required
            ? 'Covers current residents only.'
            : target > required
              ? 'Includes room to grow.'
              : needs.ready
                ? 'Covers pending homes.'
                : 'Meets current demand.';
        add(
          actions,
          [],
          `Build ${location} without clearing any lots. ${coverage} Upkeep: $${total * 20}/month.`,
        );
      }
    }
  }
  if (!choices.length)
    return {
      error:
        'No affordable site fits. Check the budget or clear land near the city. No Gemini request was made.',
    };
  return { choices };
}

export async function chooseRecovery(
  city: City,
  choices: readonly RecoveryChoice[],
  options: GeminiClientOptions = {},
): Promise<DistrictPlan | { error: string }> {
  if (!options.enabled) return { ...choices[0].plan, source: 'local' };
  const result = await requestChoice(
    city,
    choices,
    { reserve: 0 },
    { ...options, choiceOnly: true, timeoutMs: 30000 },
  );
  if (!result.ok)
    return {
      error:
        'Gemini could not select a fix. Try again or preview the local option. Nothing was built.',
    };
  return { ...result.candidate.plan, source: 'gemini' };
}
