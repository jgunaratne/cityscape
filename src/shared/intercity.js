// Regional trips use each city's most recent local census. Only base counts
// cross the boundary; fares and imported jobs cannot recursively compound.
export const linkKinds = {
  road: { name: 'Road', cost: 1200, upkeep: 24, capacity: 2200 },
  rail: { name: 'Rail', cost: 2800, upkeep: 55, capacity: 8500 },
};
export function census(city) {
  const { pop, jobs, iJobs, cJobs, roads, traffic } = city.stats;
  return {
    pop,
    jobs,
    iJobs,
    cJobs,
    roads,
    traffic,
    rail: city.activeStops.filter((s) => s.kind === 18 || s.kind === 20).length,
  };
}
export function readNeighbors(value = []) {
  const keys = ['pop', 'jobs', 'iJobs', 'cJobs', 'roads', 'traffic', 'rail'];
  if (!Array.isArray(value) || value.length > 12) throw new Error('Invalid regional links');
  return value.map((entry) => {
    if (
      !entry ||
      !['road', 'rail'].includes(entry.mode) ||
      typeof entry.name !== 'string' ||
      entry.name.length > 64 ||
      !keys.every(
        (key) => Number.isSafeInteger(entry[key]) && entry[key] >= 0 && entry[key] <= 50000000,
      )
    )
      throw new Error('Invalid regional census');
    const copy = { name: entry.name, mode: entry.mode };
    for (const key of keys) copy[key] = entry[key];
    return copy;
  });
}
export function intercity(local, neighbors) {
  const totals = { outbound: 0, inbound: 0, freight: 0, revenue: 0, upkeep: 0, rail: 0, links: [] };
  for (const remote of neighbors) {
    const rail = remote.mode === 'rail';
    const route = linkKinds[remote.mode];
    const ready = rail ? local.rail >= 2 && remote.rail >= 2 : local.roads > 0 && remote.roads > 0;
    const capacity = ready
      ? route.capacity *
        (rail ? 1 : 1 - Math.min(100, Math.max(local.traffic, remote.traffic)) * 0.006)
      : 0;
    const commuters = (a, b) => Math.round(Math.min(capacity / 2, a.pop * 0.05, b.jobs * 0.075));
    const outbound = commuters(local, remote),
      inbound = commuters(remote, local);
    const freight = Math.round(
      Math.min(
        capacity * 0.3,
        Math.min(local.iJobs, remote.cJobs) * 0.09 + Math.min(remote.iJobs, local.cJobs) * 0.09,
      ),
    );
    const revenue = Math.round((inbound + outbound) * (rail ? 0.19 : 0.13) + freight * 0.32);
    totals.outbound += outbound;
    totals.inbound += inbound;
    totals.freight += freight;
    totals.revenue += revenue;
    totals.upkeep += route.upkeep;
    if (rail) totals.rail += inbound + outbound;
    totals.links.push({
      name: remote.name,
      mode: remote.mode,
      ready,
      outbound,
      inbound,
      freight,
      net: revenue - route.upkeep,
    });
  }
  return totals;
}
