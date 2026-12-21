import { N } from './world.ts';
import { freewayLink, isStreet } from './roadTopology.ts';
import { isZone } from './zoning.ts';
import { isAnchor, siteSize } from './sites.ts';
import { createCommuteModel, buildCommuteIndex, evaluateCommuteService } from './commute.ts';
import type { CommuteModel } from './commute.ts';
import type { City } from './sim.ts';

export interface TrafficNode {
  i: number;
  code: number;
  type: number;
  high: boolean;
  time: number;
  cap: number;
}

export interface LotAddress {
  x: number;
  z: number;
  near: number[];
  hub: number;
  key: number;
}

export interface ShortestPathTree {
  distance: Int32Array;
  parent: Int32Array;
  order: Int32Array;
}

export interface TrafficDistrict {
  inbound: ShortestPathTree;
  outbound: ShortestPathTree;
  jobs: number;
}

export interface TrafficNetwork {
  nodes: TrafficNode[];
  addresses: LotAddress[];
  districts: Map<number, TrafficDistrict>;
  commute: CommuteModel;
  homes: Float64Array;
  weights: Float64Array;
  load: Float64Array;
  work: Float64Array;
  strandedLoad: Float64Array;
  hasHomeNode: Uint8Array;
}

export interface TrafficSummary {
  traffic: number;
  peakTrips: number;
  railCommuters: number;
  hotspots: number;
  worst: number;
}

const GRID = N * N;
const steps = [1, N, -1, -N] as const;
const weight = (t: number): number =>
  t === 47 ? 1 : t >= 14 ? 2 : t === 13 ? 3 : t === 12 ? 4 : 5;

// Dijkstra from all job access points in one district. Use small integer
// travel times and bucket queues, so rebuilding the network stays bounded.
// Parents point back toward employment; reversed order aggregates commuters
// from thousands of lots in a single pass, rather than routing every person.
function tree(
  edges: readonly number[][],
  nodes: readonly TrafficNode[],
  roots: Iterable<number>,
): ShortestPathTree {
  const distance = new Int32Array(nodes.length).fill(-1);
  const parent = new Int32Array(nodes.length).fill(-1);
  const order: number[] = [];
  const buckets: number[][] = [[]];
  for (const root of roots) {
    distance[root] = 0;
    buckets[0].push(root);
  }
  for (let cost = 0; cost < buckets.length; cost++) {
    const batch = buckets[cost];
    if (!batch) continue;
    for (const a of batch) {
      if (distance[a] !== cost) continue;
      order.push(a);
      for (const b of edges[a]) {
        const next = cost + nodes[b].time;
        if (distance[b] !== -1 && distance[b] <= next) continue;
        parent[b] = a;
        distance[b] = next;
        (buckets[next] ??= []).push(b);
      }
    }
  }
  return { distance, parent, order: Int32Array.from(order) };
}

function coverage(table: Int32Array, x: number, z: number, radius: number): boolean {
  const stride = N + 1,
    left = Math.max(0, x - radius),
    right = Math.min(N, x + radius + 1);
  const a = Math.max(0, z - radius) * stride,
    b = Math.min(N, z + radius + 1) * stride;
  return table[b + right] - table[b + left] - table[a + right] + table[a + left] > 0;
}

// Each surface tile and each elevated tile have different graph nodes. Only
// genuine ramp endpoints switch layers. No phantom shortcut under a bridge.
export function createTrafficNetwork(city: City, capacity: Float64Array): TrafficNetwork {
  const nodes: TrafficNode[] = [],
    id = new Int32Array(GRID * 2).fill(-1);
  const add = (i: number, type: number, high: boolean): void => {
    const code = high ? i + GRID : i;
    id[code] = nodes.length;
    nodes.push({ i, code, type, high, time: weight(type), cap: capacity[type] });
  };
  for (let i = 0; i < GRID; i++) {
    if (isStreet(city.type[i])) add(i, city.type[i], false);
    if (city.over[i]) add(i, 15, true);
  }
  const out: number[][] = nodes.map(() => []),
    back: number[][] = nodes.map(() => []);
  function connect(a: number, b: number): void {
    if (a < 0 || b < 0) return;
    out[a].push(b);
    back[b].push(a);
  }
  for (let a = 0; a < nodes.length; a++) {
    const { i, code, type, high } = nodes[a];
    for (let k = 0; k < 4; k++) {
      const j = i + steps[k];
      if (j < 0 || j >= GRID || (k % 2 === 0 && Math.floor(i / N) !== Math.floor(j / N))) continue;
      if (!high) {
        if (type === 12 && city.dir[i] !== k) continue;
        if (city.type[j] === 12 && city.dir[j] === ((k + 2) & 3)) continue;
        if (city.crossing[i] === (k % 2) + 1 || city.crossing[j] === (k % 2) + 1) continue;
      }
      connect(a, id[code + steps[k]]);
    }
    if (high) {
      const link = freewayLink(city, i);
      if (link) {
        connect(a, id[link.target]);
        connect(id[link.target], a);
      }
    }
  }
  // Address the nearest frontage of each occupied lot or campus. Equidistant
  // frontages share arrivals. Transit relief is evaluated per connected network.
  const addresses: LotAddress[] = [];
  const destinations = new Map<number, Set<number>>();
  for (let i = 0; i < GRID; i++) {
    const type = city.type[i];
    if (
      !city.level[i] ||
      (!isZone(type) && !(type >= 23 && type <= 28) && type < 38) ||
      !isAnchor(city.site[i])
    )
      continue;
    const x = i % N,
      z = Math.floor(i / N),
      size = siteSize(city.site[i]);
    const near: number[] = [];
    let best = Infinity;
    for (let v = Math.max(0, z - 2); v <= Math.min(N - 1, z + size + 1); v++)
      for (let u = Math.max(0, x - 2); u <= Math.min(N - 1, x + size + 1); u++) {
        const n = id[v * N + u];
        if (n < 0) continue;
        const dx = Math.max(0, x - u, u - (x + size - 1)),
          dz = Math.max(0, z - v, v - (z + size - 1));
        const d = dx * dx + dz * dz;
        if (d < best) {
          best = d;
          near.length = 0;
        }
        if (d === best) near.push(n);
      }
    const hub = coverage(city.satTransit, x, z, 10) ? 1 : 0;
    const key = Math.floor(x / 12) + 16 * Math.floor(z / 12);
    const address: LotAddress = { x, z, near, hub, key };
    addresses.push(address);
    if (near.length && !isResidentialOnly(type)) {
      let set = destinations.get(key);
      if (!set) {
        set = new Set();
        destinations.set(key, set);
      }
      for (const a of near) set.add(a);
    }
  }
  // Coarsen only when necessary. Maximum sixteen destination fields, even
  // for a fully built map. Preserve local coverage for small cities.
  let side = 12;
  while (destinations.size > 16) {
    side *= 2;
    const keys = new Set(destinations.keys());
    destinations.clear();
    for (const lot of addresses) {
      const job =
        keys.has(lot.key) && lot.near.length && !isResidentialOnly(city.type[lot.z * N + lot.x]);
      lot.key = Math.floor(lot.x / side) + 16 * Math.floor(lot.z / side);
      if (!job) continue;
      let set = destinations.get(lot.key);
      if (!set) {
        set = new Set();
        destinations.set(lot.key, set);
      }
      for (const nodeId of lot.near) set.add(nodeId);
    }
  }
  const districts = new Map<number, TrafficDistrict>();
  for (const [key, roots] of destinations)
    districts.set(key, {
      inbound: tree(back, nodes, roots),
      outbound: tree(out, nodes, roots),
      jobs: 0,
    });
  const commute = city.commuteModel || (city.commuteModel = createCommuteModel());
  buildCommuteIndex(commute, addresses, city.activeStops || [], city.compMeta || []);
  const alloc = (): Float64Array => new Float64Array(nodes.length);
  return {
    nodes,
    addresses,
    districts,
    commute,
    homes: alloc(),
    weights: alloc(),
    load: alloc(),
    work: alloc(),
    strandedLoad: alloc(),
    hasHomeNode: new Uint8Array(nodes.length),
  };
}

function isResidentialOnly(t: number): boolean {
  return t === 2 || t === 10 || t === 29;
}

function attraction(a: number, d: TrafficDistrict): number {
  const inward = d.inbound.distance[a],
    outward = d.outbound.distance[a];
  if (inward === -1 || outward === -1) return 0;
  const distance = 42 + (inward + outward) * 0.5;
  return d.jobs / (distance * distance);
}

export function assignTraffic(city: City, network: TrafficNetwork): TrafficSummary {
  const {
    nodes,
    addresses,
    districts,
    commute: commuteModel,
    homes,
    weights,
    load,
    work,
    strandedLoad,
    hasHomeNode,
  } = network;
  if (!commuteModel.evaluated) {
    evaluateCommuteService(
      commuteModel,
      city,
      addresses,
      city.compMeta || [],
      city.routableRes || null,
    );
  }
  homes.fill(0);
  weights.fill(0);
  load.fill(0);
  strandedLoad.fill(0);
  hasHomeNode.fill(0);
  city.traffic.fill(0);
  city.trips.fill(0);
  city.elevatedTraffic.fill(0);
  for (const d of districts.values()) d.jobs = 0;

  const {
    lotPop,
    lotJobs,
    lotRailShare,
    lotBusShare,
    lotRailFit,
    lotRailJobShare,
    lotBusJobShare,
    totalPop,
    totalJobs,
  } = commuteModel;

  for (let s = 0; s < addresses.length; s++) {
    const { near, key } = addresses[s];
    if (!near.length) continue;
    const jobs = lotJobs[s];
    const dist = districts.get(key);
    if (jobs > 0 && dist) dist.jobs += jobs;
    if (lotPop[s] > 0) {
      for (let m = 0; m < near.length; m++) hasHomeNode[near[m]] = 1;
    }
  }

  for (const d of districts.values()) {
    if (!d.jobs) continue;
    for (let a = 0; a < nodes.length; a++) {
      if (hasHomeNode[a]) weights[a] += attraction(a, d);
    }
  }

  let stranded = 0,
    commuters = 0,
    railCommuters = 0;

  for (let s = 0; s < addresses.length; s++) {
    const { near, hub } = addresses[s];
    const residents = lotPop[s];
    const jobs = lotJobs[s];

    const railRes = lotRailShare[s];
    const busRes = lotBusShare[s];
    const railFit = lotRailFit[s];
    const railJob = lotRailJobShare[s];
    const busJob = lotBusJobShare[s];

    const hubRes = hub && totalJobs > 0 ? 0.08 : 0;
    const hubJob = hub && totalPop > 0 ? 0.08 : 0;

    let hasRoadJob = false;
    for (let m = 0; m < near.length; m++) {
      if (weights[near[m]] > 0) {
        hasRoadJob = true;
        break;
      }
    }

    const railBridgeOnly = !hasRoadJob && districts.size > 0 && near.length > 0 && railFit > 0;
    const cap = railBridgeOnly ? 0.88 : 0.68;
    const rawRailCommute = railBridgeOnly ? Math.max(railRes, 0.8 * railFit) : railRes;
    const railCommuteShare = Math.min(cap, rawRailCommute);
    const otherCommuteShare = Math.min(cap - railCommuteShare, busRes + hubRes);
    const commuteShare = railCommuteShare + otherCommuteShare;

    const railResErrand = Math.min(0.68, railRes) * 0.5;
    const otherResErrand = Math.min(0.68 - Math.min(0.68, railRes), busRes + hubRes) * 0.5;
    const railJobErrand = Math.min(0.68, railJob) * 0.5;
    const otherJobErrand = Math.min(0.68 - Math.min(0.68, railJob), busJob + hubJob) * 0.5;

    // Estimate peak-hour commutes, shopping, deliveries and service traffic.
    const commute = residents * 0.14 * (1 - commuteShare);
    const errands =
      residents * 0.043 * (1 - railResErrand - otherResErrand) +
      jobs * 0.067 * (1 - railJobErrand - otherJobErrand);
    commuters += commute + errands;
    railCommuters +=
      residents * 0.14 * railCommuteShare +
      residents * 0.043 * railResErrand +
      jobs * 0.067 * railJobErrand;

    if (!near.length) {
      stranded += commute + errands;
      continue;
    }

    const commuteEach = commute / near.length;
    const errandEach = errands / near.length;
    const strandFactor = railBridgeOnly ? Math.max(0, 1 - railFit) : 1;
    for (let m = 0; m < near.length; m++) {
      const a = near[m];
      homes[a] += commuteEach;
      strandedLoad[a] += commuteEach * strandFactor;
      load[a] += errandEach;
    }
  }

  // Distribute trips by reachable jobs and inverse squared travel time.
  // Both directions must exist: a one-way dead end is not a return commute.
  for (let a = 0; a < nodes.length; a++)
    if (homes[a] && !weights[a]) {
      load[a] += homes[a];
      if (districts.size) stranded += strandedLoad[a];
    }
  for (const d of districts.values())
    for (const { parent, order } of [d.inbound, d.outbound]) {
      work.fill(0);
      for (let k = order.length - 1; k >= 0; k--) {
        const a = order[k];
        if (homes[a] && weights[a]) work[a] += (homes[a] * 0.5 * attraction(a, d)) / weights[a];
        load[a] += work[a];
        if (parent[a] >= 0) work[parent[a]] += work[a];
      }
    }
  let delay = 0,
    total = 0,
    hotspots = 0,
    worst = 0;
  for (let a = 0; a < nodes.length; a++) {
    const { i, cap, high } = nodes[a];
    const ratio = load[a] / cap;
    const congestion = Math.round((100 * ratio) / (ratio + 1.1));
    if (high) city.elevatedTraffic[i] = congestion;
    else city.traffic[i] = congestion;
    city.trips[i] += load[a];
    if (congestion >= 70) hotspots++;
    if (congestion > worst) worst = congestion;
    delay += congestion * load[a];
    total += load[a];
  }
  city.localTraffic.fill(0);
  for (const { x, z, near } of addresses) {
    let sum = 0;
    for (const a of near) sum += city.traffic[nodes[a].i];
    if (near.length) city.localTraffic[z * N + x] = Math.round(sum / near.length);
  }
  commuteModel.evaluated = false;
  const blocked = commuters ? stranded / commuters : 0;
  return {
    traffic: Math.min(100, Math.round((total ? delay / total : 0) * (1 - blocked) + 100 * blocked)),
    peakTrips: Math.round(commuters),
    railCommuters: Math.max(0, Math.round(railCommuters)),
    hotspots,
    worst,
  };
}
