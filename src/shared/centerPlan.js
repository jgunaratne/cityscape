import { N, TOOLS } from './sim.js';
import { urbanCore, preferredTier } from './urbanCore.js';
import { densities, zoneGroup, housing } from './zoning.js';

// Existing zoning stays untouched until the player approves this preview.
// An optional infill-only plan never reduces the permitted density of a lot.
export function centerPlan(city, infill = false) {
  const core = urbanCore(city);
  const parcels = new Map(),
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
    if (!parcels.has(next)) parcels.set(next, []);
    parcels.get(next).push(i);
    types[i] = next;
    cost += TOOLS[next].cost;
    residents += housing[before]?.[city.level[i]] ?? 0;
    if (tier > current) up++;
    else down++;
  }
  return { infill, core, parcels, types, cost, residents, up, down, revision: city.revision };
}
export function applyCenterPlan(city, plan) {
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
    changes.push(...city.popUndo().changes);
  }
  city.pushUndo({ changes, cost: plan.cost });
  return '';
}
