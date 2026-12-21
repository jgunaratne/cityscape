import { N, terrainOf } from './world.ts';
import type { Terrain } from './world.ts';

export interface RoadGrid {
  type: ArrayLike<number>;
  over?: ArrayLike<number> | null;
  crossing?: ArrayLike<number> | null;
  bus?: ArrayLike<number> | null;
  under?: ArrayLike<number> | null;
  dir?: ArrayLike<number> | null;
  terrain?: Terrain;
  terrainId?: string;
}

export interface FreewayLink {
  i: number;
  target: number;
  dir: number;
  along: boolean;
  axis: 1 | 2;
  tiles: number[];
}

export const isStreet = (t: number): boolean => t === 1 || (t >= 12 && t <= 14) || t === 47;
export const isRail = (t: number): boolean => t === 17 || t === 18;
export const isTunnel = (t: number): boolean => t === 19 || t === 20 || t === 37;
export const railAt = (city: RoadGrid, i: number): boolean =>
  isRail(city.type[i]) || Boolean(city.crossing?.[i]);

// Normalize a street to local coordinates, with its length along `a`.
// On straight one-way streets the local positive axis follows the drag.
export function axis(city: RoadGrid, x: number, z: number, i: number, t: number): boolean {
  const cross = city.crossing?.[i] || 0;
  if (cross) {
    if (isRail(t)) return cross === 1;
    if (isStreet(t)) return cross === 2;
  }
  if (t === 12) return !((city.dir?.[i] ?? 0) % 2);
  if (isRail(t)) {
    const ew =
      (x > 0 && railAt(city, i - 1) && city.crossing?.[i - 1] !== 2) ||
      (x < N - 1 && railAt(city, i + 1) && city.crossing?.[i + 1] !== 2);
    const ns =
      (z > 0 && railAt(city, i - N) && city.crossing?.[i - N] !== 1) ||
      (z < N - 1 && railAt(city, i + N) && city.crossing?.[i + N] !== 1);
    return ew || !ns;
  }
  const data = t === 15 ? city.over : isTunnel(t) ? city.under : city.type;
  if (!data) return true;
  const connects = t === 15 ? (k: number) => k === 15 : isTunnel(t) ? isTunnel : isStreet;
  return (
    (x > 0 && connects(data[i - 1])) ||
    (x < N - 1 && connects(data[i + 1])) ||
    !((z > 0 && connects(data[i - N])) || (z < N - 1 && connects(data[i + N])))
  );
}

const DIRS = [1, -1, N, -N] as const;

export function stepInBounds(i: number, dir: number): number {
  if (dir === 1) return i % N < N - 1 ? i + 1 : -1;
  if (dir === -1) return i % N > 0 ? i - 1 : -1;
  if (dir === N) return i + N < N * N ? i + N : -1;
  if (dir === -N) return i - N >= 0 ? i - N : -1;
  return -1;
}

function isClearUnderneath(city: RoadGrid, i: number): boolean {
  if (i < 0) return false;
  const x = i % N;
  const z = Math.floor(i / N);
  if (terrainOf(city).water(x, z)) return false;
  if (city.crossing?.[i]) return false;
  const t = city.type[i];
  if (isStreet(t) || isRail(t)) return false;
  return t === 0 || t === 5;
}

function isStraightElevated(city: RoadGrid, i: number, along: boolean): boolean {
  if (i < 0 || !city.over || city.over[i] !== 15 || city.crossing?.[i]) return false;
  const p1 = stepInBounds(i, along ? N : 1);
  const p2 = stepInBounds(i, along ? -N : -1);
  return (p1 < 0 || city.over[p1] !== 15) && (p2 < 0 || city.over[p2] !== 15);
}

function isGroundFreewayMatch(city: RoadGrid, g: number, dir: number, along: boolean): boolean {
  if (g < 0 || !city.over || city.over[g] !== 0 || city.crossing?.[g]) return false;
  if (city.type[g] !== 14 && city.type[g] !== 47) return false;
  const p1 = stepInBounds(g, along ? N : 1);
  const p2 = stepInBounds(g, along ? -N : -1);
  const hasP1 = p1 >= 0 && isStreet(city.type[p1]);
  const hasP2 = p2 >= 0 && isStreet(city.type[p2]);
  if (!hasP1 && !hasP2) return true;
  if (hasP1 && hasP2) {
    const next = stepInBounds(g, dir);
    return next >= 0 && isStreet(city.type[next]);
  }
  return false;
}

function isRampEndpointDir(city: RoadGrid, i: number, dir: number): boolean {
  const along = Math.abs(dir) === 1;
  if (!isStraightElevated(city, i, along)) return false;
  // Players commonly start an elevated drag on the final existing freeway
  // tile. Accept a single shared tip, but never land a ramp on cross traffic.
  const overlap =
    (city.type[i] === 14 || city.type[i] === 47) &&
    !city.bus?.[i] &&
    !terrainOf(city).water(i % N, Math.floor(i / N)) &&
    !isStreet(city.type[stepInBounds(i, along ? N : 1)]) &&
    !isStreet(city.type[stepInBounds(i, along ? -N : -1)]) &&
    !isStreet(city.type[stepInBounds(i, -dir)]);
  if (!overlap && !isClearUnderneath(city, i)) return false;
  const g = stepInBounds(i, dir);
  if (!isGroundFreewayMatch(city, g, dir, along)) return false;
  const prev = stepInBounds(i, -dir);
  return prev >= 0 && Boolean(city.over && city.over[prev] === 15);
}

/**
 * Returns endpoint ramp link metadata when `city.over[i] === 15` is an elevated
 * endpoint aligned with an adjacent ground freeway (`type === 14`) and clear
 * of underpasses/bridges below the ramp, or `null` otherwise.
 */
export function freewayLink(city: RoadGrid | null | undefined, i: number): FreewayLink | null {
  if (!city || !city.over || !city.type || !Number.isInteger(i) || i < 0 || i >= N * N) {
    return null;
  }
  if (city.over[i] !== 15) return null;

  for (const dir of DIRS) {
    if (!isRampEndpointDir(city, i, dir)) continue;
    const along = Math.abs(dir) === 1;
    const target = stepInBounds(i, dir);
    const tiles = [i];
    const second = stepInBounds(i, -dir);
    if (second >= 0 && isStraightElevated(city, second, along) && isClearUnderneath(city, second)) {
      const third = stepInBounds(second, -dir);
      if (third >= 0 && city.over[third] === 15 && !isRampEndpointDir(city, third, -dir)) {
        tiles.push(second);
      }
    }
    return {
      i,
      target,
      dir,
      along,
      axis: along ? 1 : 2,
      tiles,
    };
  }
  return null;
}
