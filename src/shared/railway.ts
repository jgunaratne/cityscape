import { N } from './world.ts';
import type { City } from './sim.ts';

export interface ActiveStop {
  idx: number;
  kind: number;
  compIdx: number;
}

export interface CompMeta {
  kind: number;
  stopCount: number;
  express?: number;
  hasTrain?: boolean;
  hasSubway?: boolean;
}

const grid = N * N;
const steps = [1, N, -1, -N] as const;
const track = (c: City, i: number): number | boolean =>
  c.type[i] === 17 || c.type[i] === 18 || c.crossing[i];
const inBounds = (i: number, j: number): boolean =>
  j >= 0 && j < grid && (Math.abs(i - j) === N || Math.floor(i / N) === Math.floor(j / N));
function links(city: City, i: number, underground: boolean): number[] {
  const result: number[] = [];
  for (const d of steps) {
    const j = i + d;
    if (!inBounds(i, j)) continue;
    if (underground) {
      if (city.under[j]) result.push(j);
      continue;
    }
    const axis = Math.abs(d) === 1 ? 1 : 2;
    if (
      track(city, j) &&
      (!city.crossing[i] || city.crossing[i] === axis) &&
      (!city.crossing[j] || city.crossing[j] === axis)
    )
      result.push(j);
  }
  return result;
}

// The same map drives service coverage and vehicle animation. A tunnel passing
// under a through track stays independent unless the player puts a portal there.
export function railway(city: City): Map<number, number[]> {
  const water = city.terrain.water;
  const graph = new Map<number, number[]>();
  city.portals.fill(0);
  for (let i = 0; i < grid; i++) {
    if (city.under[i] === 37) city.portals[i] = 1;
    else if (city.type[i] === 17 && city.under[i] === 19 && !water(i % N, Math.floor(i / N))) {
      const a = links(city, i, false),
        b = links(city, i, true);
      if (a.length === 1 && b.length === 1 && a[0] !== b[0]) city.portals[i] = 1;
    }
  }
  const underground = (i: number): number => (city.portals[i] ? i : i + grid);
  for (let i = 0; i < grid; i++) {
    if (track(city, i)) graph.set(i, links(city, i, false));
    if (city.under[i]) {
      const id = underground(i);
      graph.set(id, [...(graph.get(id) || []), ...links(city, i, true).map(underground)]);
    }
  }
  city.railRamps.fill(0);
  for (let i = 0; i < grid; i++) {
    if (!city.viaduct[i]) continue;
    const elevated = steps.filter((d) => inBounds(i, i + d) && city.viaduct[i + d]);
    const nodes = elevated.map((d) => 2 * grid + i + d);
    graph.set(2 * grid + i, nodes);
    if (
      elevated.length !== 1 ||
      city.viaduct[i] === 18 ||
      city.viaduct[i] === 62 ||
      water(i % N, Math.floor(i / N)) ||
      (city.type[i] && city.type[i] !== 17)
    )
      continue;
    const next = i - elevated[0];
    if (inBounds(i, next) && track(city, next) && !city.viaduct[next] && !city.crossing[next]) {
      nodes.push(next);
      graph.get(next)?.push(2 * grid + i);
      city.railRamps[i] = next - i;
    }
  }
  return graph;
}
export function collectRailService(
  city: City,
  meta: CompMeta[],
  active: ActiveStop[],
  train: Int32Array,
  subway: Int32Array,
): number {
  const graph = (city.railGraph = railway(city));
  const seen = new Set<number>();
  let count = 0;
  for (const start of graph.keys()) {
    if (seen.has(start)) continue;
    const queue = [start],
      stops: { idx: number; kind: number }[] = [];
    seen.add(start);
    let fast = 0;
    for (let h = 0; h < queue.length; h++) {
      const v = queue[h],
        idx = v % grid;
      if (v < grid && city.fast[idx]) fast++;
      const kind = v < grid ? city.type[idx] : v >= 2 * grid ? city.viaduct[idx] : city.under[idx];
      if (kind === 18 || kind === 20) stops.push({ idx, kind });
      for (const j of graph.get(v) ?? [])
        if (!seen.has(j)) {
          seen.add(j);
          queue.push(j);
        }
    }
    if (stops.length < 2) continue;
    const compIdx = meta.length;
    const hasSubway = stops.some((s) => s.kind === 20);
    const hasTrain = stops.some((s) => s.kind === 18);
    meta.push({
      kind: hasSubway ? 20 : 18,
      stopCount: stops.length,
      express: fast / queue.length,
      hasTrain,
      hasSubway,
    });
    for (const { idx, kind } of stops) {
      active.push({ idx, kind, compIdx });
      (kind === 18 ? train : subway)[(Math.floor(idx / N) + 1) * (N + 1) + (idx % N) + 1] = 1;
      count++;
    }
  }
  return count;
}
