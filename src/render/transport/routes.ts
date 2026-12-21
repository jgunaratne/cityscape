import { N, hash } from '../../shared/world.ts';
import { isStreet, railAt, isTunnel } from './transport.ts';
import type { TransportGrid } from './transport.ts';
import { sampleBend } from './curves.ts';
import type { PathSample } from './curves.ts';
import { freewayLink } from './freeway.ts';

export interface TransportPath {
  ids: number[];
  ends: Float64Array;
  length: number;
  rail: boolean;
  loop: boolean;
  elevated?: Uint8Array | null;
  tunnel?: Uint8Array;
  skyRail?: Uint8Array;
  express?: number;
  maglev?: number;
  stops?: number[];
}

export interface PathPoint extends PathSample {
  underground?: boolean;
  skyRail?: boolean;
  index?: number;
  elevated?: boolean;
}

export interface TrainLine {
  path: TransportPath;
  metro: boolean;
  rail: boolean;
  low: number;
  high: number;
  r: number;
}

const directions = [1, N, -1, -N];
const inGrid = (i: number, j: number): boolean =>
  j >= 0 && j < N * N && (Math.abs(i - j) === N || Math.floor(i / N) === Math.floor(j / N));

// Cache actual travel length: a quarter turn is shorter than a straight tile.
// The same sampler drives the locomotive, each following coach and road lanes.
export function pathFor(
  ids: number[],
  rail: boolean,
  loop = false,
  elevated: Uint8Array | null = null,
): TransportPath {
  const ends = new Float64Array(ids.length);
  let length = 0;
  for (let k = 0; k < ids.length; k++) {
    const from = ids[k - 1] ?? (loop ? ids.at(-1) : null),
      to = ids[k + 1] ?? (loop ? ids[0] : null);
    const bend = from != null && to != null && Math.abs(ids[k] - from) !== Math.abs(ids[k] - to);
    length += from == null || to == null ? 0.5 : bend ? Math.PI / 4 : 1;
    ends[k] = length;
  }
  return elevated ? { ids, ends, length, rail, loop, elevated } : { ids, ends, length, rail, loop };
}

export function pointOnPath(
  path: TransportPath,
  distance: number,
  forward = true,
  city: TransportGrid | null = null,
): PathPoint {
  const { length, loop, ends, ids, rail } = path;
  const pos = loop
    ? ((distance % length) + length) % length
    : Math.max(0, Math.min(length, distance));
  let l = 0,
    r = ids.length - 1;
  while (l < r) {
    const mid = (l + r) >> 1;
    if (ends[mid] < pos) l = mid + 1;
    else r = mid;
  }
  const start = ends[l - 1] ?? 0;
  const from = ids[l - 1] ?? (loop ? ids.at(-1) : undefined),
    to = ids[l + 1] ?? (loop ? ids[0] : undefined);
  const sample: PathPoint = sampleBend(
    path.elevated?.[l] || path.skyRail?.[l] || path.tunnel?.[l] ? null : city,
    ids[l],
    rail,
    from,
    to,
    (pos - start) / (ends[l] - start),
  );
  if (!forward) sample.heading += Math.PI;
  if (path.tunnel) {
    sample.underground = !!path.tunnel[l];
    sample.skyRail = !!path.skyRail?.[l];
    sample.index = ids[l];
  }
  if (path.elevated) sample.elevated = Boolean(path.elevated[l]);
  return sample;
}

export function railNeighbors(city: TransportGrid, i: number, metro = false): number[] {
  const links: number[] = [];
  for (const d of directions) {
    const j = i + d;
    if (!inGrid(i, j)) continue;
    if (metro) {
      if (isTunnel(city.under?.[j] ?? 0)) links.push(j);
      continue;
    }
    const axis = Math.abs(d) === 1 ? 1 : 2;
    if (!railAt(city, j)) continue;
    if (
      (city.crossing?.[i] && city.crossing[i] !== axis) ||
      (city.crossing?.[j] && city.crossing[j] !== axis)
    )
      continue;
    links.push(j);
  }
  return links;
}

function itinerary(links: Map<number, number[]>, a: number, b: number): number[] {
  const prev = new Map<number, number>([[a, -1]]),
    queue = [a];
  for (let head = 0; head < queue.length && !prev.has(b); head++) {
    const node = queue[head];
    for (const next of links.get(node) ?? [])
      if (!prev.has(next)) {
        queue.push(next);
        prev.set(next, node);
      }
  }
  if (!prev.has(b)) return [];
  const route: number[] = [];
  for (let j: number | undefined = b; j !== undefined && j !== -1; j = prev.get(j)) route.push(j);
  return route.reverse();
}

// Seed from visible chunks, but follow each connected service through hidden
// chunks too. This keeps the endpoints stable while the player pans.
export function trainLines(
  city: TransportGrid,
  seeds: number[],
  metro = false,
  limit = 60,
): TrainLine[] {
  const lines: TrainLine[] = [],
    seen = new Set<number>();
  if (!city.railGraph) return lines;
  const grid = N * N;
  const station = (i: number): boolean =>
    i >= 2 * grid
      ? city.viaduct?.[i % grid] === 18
      : i >= grid
        ? city.under?.[i - grid] === 20
        : city.type[i] === 18;
  function add(nodes: number[], loop = false): void {
    if (nodes.length < 2 || lines.length >= limit) return;
    const ids = nodes.map((v) => v % grid);
    const path = pathFor(ids, true, loop);
    path.tunnel = Uint8Array.from(nodes, (v) => Number(v >= grid && v < 2 * grid));
    path.skyRail = Uint8Array.from(nodes, (v) => Number(v >= 2 * grid));
    path.express = nodes.filter((v) => v < grid && city.fast?.[v]).length / nodes.length;
    path.maglev =
      nodes.filter(
        (v) =>
          (v >= 2 * grid && city.viaduct?.[v % grid] === 62) ||
          (v < grid && city.fast?.[v] === 2),
      ).length / nodes.length;
    const stopDistances: number[] = [];
    for (let k = 0; k < nodes.length; k++) {
      if (!station(nodes[k])) continue;
      const start = path.ends[k - 1] ?? 0;
      const end = path.ends[k];
      const pos =
        !loop && k === 0 ? 0 : !loop && k === nodes.length - 1 ? path.length : (start + end) * 0.5;
      stopDistances.push(pos);
    }
    if (stopDistances.length) path.stops = stopDistances;
    const underground = nodes.every((v) => v >= grid && v < 2 * grid);
    lines.push({
      path,
      metro: underground,
      rail: !underground,
      low: 0,
      high: path.length,
      r: hash(ids[0], ids[ids.length - 1], 5),
    });
  }
  for (const seed of seeds) {
    const root = metro && !city.portals?.[seed] ? seed + grid : seed;
    if (!city.railGraph.has(root)) continue;
    if (lines.length >= limit) break;
    if (seen.has(root)) continue;
    const queue = [root],
      links = new Map<number, number[]>(),
      ends: number[] = [],
      stops: number[] = [];
    seen.add(root);
    let loop = true;
    for (let h = 0; h < queue.length; h++) {
      const i = queue[h],
        neighbors = city.railGraph.get(i);
      if (!neighbors) continue;
      if (neighbors.length !== 2) loop = false;
      if (neighbors.length === 1) ends.push(i);
      if (station(i)) stops.push(i);
      links.set(i, neighbors);
      for (const j of neighbors)
        if (!seen.has(j)) {
          queue.push(j);
          seen.add(j);
        }
    }
    if (queue.length < 2) continue;
    if (loop) {
      const ids = [root];
      let prev = root;
      let i: number | undefined = links.get(root)?.[0];
      while (i !== undefined && i !== root && ids.length < queue.length) {
        ids.push(i);
        const next: number | undefined = links.get(i)?.find((j) => j !== prev);
        prev = i;
        i = next;
      }
      add(ids, true);
      continue;
    }
    // Route end-to-end between true line endpoints so trains run through
    // intermediate stations rather than turning around at them.
    let terminals = ends.length >= 2 ? [...ends] : [...new Set([...ends, ...stops])];
    const tail = queue.at(-1);
    if (terminals.length < 2 && tail !== undefined) terminals = [root, tail];
    const center = terminals.reduce(
      ([x, z], i) => [x + (i % N), z + Math.floor((i % grid) / N)],
      [0, 0],
    );
    const angle = (i: number): number =>
      Math.atan2(
        Math.floor((i % grid) / N) - center[1] / terminals.length,
        (i % N) - center[0] / terminals.length,
      );
    terminals.sort((a, b) => angle(a) - angle(b));
    for (let k = 0; k < terminals.length && lines.length < limit; k += 2) {
      add(itinerary(links, terminals[k], terminals[(k + 1) % terminals.length]));
    }
  }
  return lines;
}

// At an intersection traffic continues straight. At an elbow it follows the
// only outgoing street, including direction changes on one-way streets, and
// crosses freeway ramps between surface type 14 and elevated over 15.
export function streetPath(
  city: TransportGrid,
  start: number,
  along: boolean,
  kind: number,
): TransportPath {
  const one = kind === 12;
  const startElev = kind === 15;
  const key = (i: number, elev: boolean): number => (elev ? i + N * N : i);
  const nextState = (i: number, elev: boolean, d: number): { j: number; elev: boolean } | null => {
    const j = i + d;
    if (!inGrid(i, j)) return null;
    if (elev) {
      if (city.over?.[j] === 15) return { j, elev: true };
      const link = freewayLink(city, i);
      if (link && link.target === j) return { j, elev: false };
      return null;
    }
    if (!one && city.type[i] === 14 && city.over?.[j] === 15) {
      const link = freewayLink(city, j);
      if (link && link.target === i) return { j, elev: true };
    }
    if (one ? city.type[j] === 12 : isStreet(city.type[j]) && city.type[j] !== 12) {
      const axis = Math.abs(d) === 1 ? 1 : 2;
      if ((city.crossing?.[i] || 0) !== axis && (city.crossing?.[j] || 0) !== axis) {
        return { j, elev: false };
      }
    }
    return null;
  };
  const walked = new Set([key(start, startElev)]);
  let loop = false;
  function trace(sign: number): { out: number[]; outElev: number[] } {
    const out: number[] = [];
    const outElev: number[] = [];
    let i = start,
      elev = startElev,
      delta = sign * (along ? 1 : N);
    while (out.length < 160) {
      let d: number | undefined = delta;
      let next: { j: number; elev: boolean } | null = null;
      if (one) {
        if (sign === 1) d = directions[city.dir?.[i] ?? 0];
        else
          d = directions.find(
            (v) => nextState(i, elev, v) && directions[city.dir?.[i + v] ?? 0] === -v,
          );
        if (d) next = nextState(i, elev, d);
      } else {
        next = nextState(i, elev, d);
        if (!next) {
          const bends = directions
            .filter((v) => v !== -delta)
            .map((v) => ({ v, next: nextState(i, elev, v) }))
            .filter((b): b is { v: number; next: { j: number; elev: boolean } } => b.next !== null);
          if (!bends.length) break;
          const turn = bends[(start + i + Number(sign < 0)) % bends.length];
          d = turn.v;
          next = turn.next;
        }
      }
      if (!next || d === undefined) break;
      i = next.j;
      elev = next.elev;
      delta = d;
      const k = key(i, elev);
      if (walked.has(k)) {
        loop = i === start && elev === startElev && out.length >= 3;
        break;
      }
      walked.add(k);
      out.push(i);
      outElev.push(elev ? 1 : 0);
    }
    return { out, outElev };
  }
  const fwd = trace(1);
  const bwd = loop ? { out: [], outElev: [] } : trace(-1);
  const ids = [...bwd.out.reverse(), start, ...fwd.out];
  const elevArr = [...bwd.outElev.reverse(), startElev ? 1 : 0, ...fwd.outElev];
  const hasMix = startElev || elevArr.some((e) => e !== elevArr[0]);
  return pathFor(ids, false, loop, hasMix ? Uint8Array.from(elevArr) : null);
}
