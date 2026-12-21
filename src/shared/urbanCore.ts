import { MID, N, clamp } from './world.ts';
import { isZone } from './zoning.ts';

export const TYPICAL_TOWN_PEAK = 1000;

const MIN_CORE_RADIUS = 6;
const MAX_CORE_RADIUS = 30;
const MEDIUM_BAND_FACTOR = 2.15;

export interface UrbanCore {
  x: number;
  z: number;
  radius: number;
}

export interface UrbanCoreCity {
  type: ArrayLike<number>;
  level?: ArrayLike<number> | null;
  center?: readonly number[] | null;
}

function quantile(sorted: readonly number[], p: number): number {
  if (!sorted.length) return 0;
  const idx = (sorted.length - 1) * clamp(p, 0, 1);
  const lo = Math.floor(idx);
  const hi = Math.ceil(idx);
  if (lo === hi) return sorted[lo];
  return sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - lo);
}

function median(values: readonly number[]): number {
  if (!values.length) return 0;
  const sorted = values.slice().sort((a, b) => a - b);
  return quantile(sorted, 0.5);
}

function hasExplicitCenter(
  city?: UrbanCoreCity | null,
): city is UrbanCoreCity & { center: readonly number[] } {
  return (
    Array.isArray(city?.center) &&
    city.center.length >= 2 &&
    Number.isFinite(city.center[0]) &&
    Number.isFinite(city.center[1])
  );
}

function filterOutliers<T extends { d: number }>(withDist: T[]): T[] {
  if (withDist.length < 6) return withDist;
  const ds = withDist.map((entry) => entry.d);
  const q25 = quantile(ds, 0.25);
  const q50 = quantile(ds, 0.5);
  const q75 = quantile(ds, 0.75);
  const iqr = q75 - q25;
  const fence = Math.max(12, q75 + 2 * iqr, q50 * 2.5);
  const filtered = withDist.filter((entry) => entry.d <= fence);
  return filtered.length > 0 ? filtered : withDist;
}

export function urbanCore(city?: UrbanCoreCity | null): UrbanCore {
  const explicit = hasExplicitCenter(city);
  const fallbackX = explicit ? city.center[0] : MID;
  const fallbackZ = explicit ? city.center[1] : MID;

  if (!city?.type?.length) {
    return { x: fallbackX, z: fallbackZ, radius: 0 };
  }

  const side = Math.round(Math.sqrt(city.type.length)) || N;
  const hasLevel = Boolean(city.level && city.level.length === city.type.length);
  const inhabited: { x: number; z: number }[] = [];
  const vacant: { x: number; z: number }[] = [];

  for (let i = 0; i < city.type.length; i++) {
    const t = city.type[i];
    if (!isZone(t)) continue;
    const x = i % side;
    const z = Math.floor(i / side);
    if (!hasLevel || city.level![i] > 0) {
      inhabited.push({ x, z });
    } else {
      vacant.push({ x, z });
    }
  }

  if (inhabited.length === 0) {
    return { x: fallbackX, z: fallbackZ, radius: 0 };
  }

  let cx = fallbackX;
  let cz = fallbackZ;

  if (!explicit) {
    const medX = median(inhabited.map((p) => p.x));
    const medZ = median(inhabited.map((p) => p.z));
    const withDist = inhabited
      .map((p) => ({ p, d: Math.hypot(p.x - medX, p.z - medZ) }))
      .sort((a, b) => a.d - b.d);

    const inliers = filterOutliers(withDist);
    const trimCount =
      inliers.length >= 10 ? Math.max(1, Math.floor(inliers.length * 0.9)) : inliers.length;
    let sumX = 0;
    let sumZ = 0;
    for (let i = 0; i < trimCount; i++) {
      sumX += inliers[i].p.x;
      sumZ += inliers[i].p.z;
    }
    cx = sumX / trimCount;
    cz = sumZ / trimCount;
  }

  const inhabitedWithDist = inhabited
    .map((p) => ({ p, d: Math.hypot(p.x - cx, p.z - cz) }))
    .sort((a, b) => a.d - b.d);

  const coreInliers = filterOutliers(inhabitedWithDist);
  const inlierMax = coreInliers[coreInliers.length - 1].d;
  const extentDists = coreInliers.map((entry) => entry.d);

  // Include nearby approaching lots when scaling bands without letting distant stubs distort them.
  const approachLimit = Math.max(24, inlierMax * 1.45);
  for (const vp of vacant) {
    const d = Math.hypot(vp.x - cx, vp.z - cz);
    if (d <= approachLimit) extentDists.push(d);
  }
  extentDists.sort((a, b) => a - b);

  const extent = quantile(extentDists, 0.9);
  const radius = clamp(extent * 0.36, MIN_CORE_RADIUS, MAX_CORE_RADIUS);

  return { x: cx, z: cz, radius };
}

export function preferredTier(core: UrbanCore | null | undefined, x: number, z: number): 1 | 2 | 3 {
  if (
    !core ||
    !Number.isFinite(core.x) ||
    !Number.isFinite(core.z) ||
    !Number.isFinite(core.radius) ||
    core.radius <= 0 ||
    !Number.isFinite(x) ||
    !Number.isFinite(z)
  ) {
    return 1;
  }
  const d = Math.hypot(x - core.x, z - core.z);
  if (d <= core.radius) return 3;
  if (d <= core.radius * MEDIUM_BAND_FACTOR) return 2;
  return 1;
}
