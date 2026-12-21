import { N, TOOLS } from './sim.ts';
import type { City } from './sim.ts';
import { urbanCore, preferredTier } from './urbanCore.ts';
import type { UrbanCore } from './urbanCore.ts';
import { densities, zoneGroup, housing } from './zoning.ts';

export interface CenterPlan {
  infill: boolean;
  core: UrbanCore;
  parcels: Map<number, number[]>;
  types: Uint8Array;
  cost: number;
  residents: number;
  up: number;
  down: number;
  revision: number;
}

// Existing zoning stays untouched until the player approves this preview.
// An optional infill-only plan never reduces the permitted density of a lot.
export function centerPlan(city: City, infill = false): CenterPlan {
  const core = urbanCore(city);
  const parcels = new Map<number, number[]>(),
    types = city.type.slice();
  let cost = 0,
    residents = 0,
    up = 0,
    down = 0;
  for (let i = 0; core.radius && i < types.length; i++) {
    const before = types[i],
      family = densities[zoneGroup(before)];
    if (!family || city.over[i] || city.viaduct[i] || city.site[i]) continue;
    const tier = preferredTier(core, i % N, Math.floor(i / N)) - 1;
    const current = family.indexOf(before);
    if (tier === current || (infill && tier < current)) continue;
    const next = family[tier];
    let list = parcels.get(next);
    if (!list) {
      list = [];
      parcels.set(next, list);
    }
    list.push(i);
    types[i] = next;
    cost += TOOLS[next].cost;
    residents += housing[before]?.[city.level[i]] ?? 0;
    if (tier > current) up++;
    else down++;
  }
  return { infill, core, parcels, types, cost, residents, up, down, revision: city.revision };
}
export function applyCenterPlan(city: City, plan: CenterPlan | null | undefined): string {
  if (!plan || city.revision !== plan.revision || !plan.parcels.size)
    return 'Refresh the density preview.';
  if (city.money < plan.cost) return 'Not enough funds to rezone this area.';
  for (const [tool, indices] of plan.parcels) {
    const q = city.quote(tool, indices);
    if (q.error || q.tiles.length !== indices.length)
      return 'A lot has changed. Refresh the preview.';
  }
  const changes = [];
  for (const [tool, indices] of plan.parcels) {
    city.build(tool, indices);
    const entry = city.popUndo();
    if (entry) changes.push(...entry.changes);
  }
  city.pushUndo({ changes, cost: plan.cost });
  return '';
}
