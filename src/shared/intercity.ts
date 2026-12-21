export type LinkMode = 'road' | 'rail';

export interface LinkSpec {
  readonly name: string;
  readonly cost: number;
  readonly upkeep: number;
  readonly capacity: number;
}

export interface CityCensus {
  pop: number;
  jobs: number;
  iJobs: number;
  cJobs: number;
  roads: number;
  traffic: number;
  rail: number;
}

export interface NeighborLink extends CityCensus {
  name: string;
  mode: LinkMode;
}

export interface RegionalLinkSummary {
  name: string;
  mode: LinkMode;
  ready: boolean;
  outbound: number;
  inbound: number;
  freight: number;
  net: number;
}

export interface RegionalSummary {
  outbound: number;
  inbound: number;
  freight: number;
  revenue: number;
  upkeep: number;
  rail: number;
  links: RegionalLinkSummary[];
}

export interface CensusSource {
  stats: {
    pop: number;
    jobs: number;
    iJobs: number;
    cJobs: number;
    roads: number;
    traffic: number;
  };
  activeStops: readonly { kind: number }[];
}

// Regional trips use each city's most recent local census. Only base counts
// cross the boundary; fares and imported jobs cannot recursively compound.
export const linkKinds: Record<LinkMode, LinkSpec> = {
  road: { name: 'Road', cost: 1200, upkeep: 24, capacity: 2200 },
  rail: { name: 'Rail', cost: 2800, upkeep: 55, capacity: 8500 },
};

export function census(city: CensusSource): CityCensus {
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

const CENSUS_KEYS = ['pop', 'jobs', 'iJobs', 'cJobs', 'roads', 'traffic', 'rail'] as const;

export function readNeighbors(value: unknown = []): NeighborLink[] {
  if (!Array.isArray(value) || value.length > 12) throw new Error('Invalid regional links');
  return value.map((entry) => {
    if (!entry || typeof entry !== 'object' || Array.isArray(entry)) {
      throw new Error('Invalid regional census');
    }
    const rec = entry as Record<string, unknown>;
    if (
      (rec.mode !== 'road' && rec.mode !== 'rail') ||
      typeof rec.name !== 'string' ||
      rec.name.length > 64 ||
      !CENSUS_KEYS.every((key) => {
        const v = rec[key];
        return typeof v === 'number' && Number.isSafeInteger(v) && v >= 0 && v <= 50000000;
      })
    )
      throw new Error('Invalid regional census');
    return {
      name: rec.name,
      mode: rec.mode,
      pop: rec.pop as number,
      jobs: rec.jobs as number,
      iJobs: rec.iJobs as number,
      cJobs: rec.cJobs as number,
      roads: rec.roads as number,
      traffic: rec.traffic as number,
      rail: rec.rail as number,
    };
  });
}

export function intercity(local: CityCensus, neighbors: readonly NeighborLink[]): RegionalSummary {
  const totals: RegionalSummary = {
    outbound: 0,
    inbound: 0,
    freight: 0,
    revenue: 0,
    upkeep: 0,
    rail: 0,
    links: [],
  };
  for (const remote of neighbors) {
    const rail = remote.mode === 'rail';
    const route = linkKinds[remote.mode];
    const ready = rail ? local.rail >= 2 && remote.rail >= 2 : local.roads > 0 && remote.roads > 0;
    const capacity = ready
      ? route.capacity *
        (rail ? 1 : 1 - Math.min(100, Math.max(local.traffic, remote.traffic)) * 0.006)
      : 0;
    const commuters = (a: CityCensus, b: CityCensus): number =>
      Math.round(Math.min(capacity / 2, a.pop * 0.05, b.jobs * 0.075));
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
