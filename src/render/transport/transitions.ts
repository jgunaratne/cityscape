import { N, terrainOf } from '../../shared/world.ts';
import type { RecipeBuilder } from '../types.ts';
import { axis, isStreet } from './transport.ts';
import type { TransportGrid } from './transport.ts';

export interface TaperJoin {
  prev: number;
  next: number;
  kind: number;
}

// Fit the extra lane into the first arterial tile. This is derived on demand
// from neighboring streets, so undoing or upgrading a link never leaves a stub.
export function taperAt(city: TransportGrid, i: number, along: boolean): TaperJoin | null {
  const kind = city.type[i];
  if (kind !== 13 && kind !== 14 && kind !== 47) return null;
  const x = i % N,
    z = Math.floor(i / N);
  if (city.crossing?.[i] || terrainOf(city).water(x, z)) return null;
  const delta = along ? 1 : N;
  const prev = along && x === 0 ? 0 : city.type[i - delta];
  const next = along && x === N - 1 ? 0 : city.type[i + delta];
  const joins = (t: number): boolean =>
    t === 1 || ((kind === 14 || kind === 47) && t === 13) || (kind === 47 && t === 14);
  if (!joins(prev) && !joins(next)) return null;
  if (
    along
      ? isStreet(city.type[i - N]) || isStreet(city.type[i + N])
      : (x > 0 && isStreet(city.type[i - 1])) || (x < N - 1 && isStreet(city.type[i + 1]))
  )
    return null;
  return { prev, next, kind };
}

function profile(join: TaperJoin, u: number): { width: number; wide: number; median: number } {
  const start = Math.min(1, (u + 0.5) * 1.23),
    end = Math.min(1, (0.5 - u) * 1.23);
  const wide = Math.min(join.prev === 1 ? start : 1, join.next === 1 ? end : 1);
  const divider = Math.min(join.prev === 13 ? start : 1, join.next === 13 ? end : 1);
  return {
    width: 0.57 + 0.37 * wide,
    wide,
    median: wide * (join.kind === 13 ? 0.078 : 0.044 + 0.034 * (1 - divider)),
  };
}

export function laneOffset(
  city: TransportGrid,
  x: number,
  z: number,
  along: boolean,
  variant: number,
): number {
  const tx = Math.round(x),
    tz = Math.round(z),
    i = tz * N + tx;
  if (city.type[i] !== 13 && city.type[i] !== 14) return 0.125;
  const transition = taperAt(city, i, along);
  const wide = transition ? profile(transition, along ? x - tx : z - tz).wide : 1;
  return 0.125 + (variant > 0.5 ? 0.182 : -0.01) * wide;
}

export function drawTaper(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  lod: number,
): boolean {
  const along = axis(city, x, z, i, city.type[i]),
    join = taperAt(city, i, along);
  if (!join) return false;
  const segment = (
    shape: string,
    a: number,
    y: number,
    offset: number,
    w: number,
    h: number,
    d: number,
    color: number,
    angle = 0,
  ): void => {
    if (along) b.add(shape, x + a, y, z + offset, w, h, d, color, -angle);
    else b.add(shape, x + offset, y, z + a, d, h, w, color, angle);
  };
  const n = lod === 2 ? 4 : 12,
    step = 1 / n;
  for (let k = 0; k < n; k++) {
    const u = (k + 0.5) * step - 0.5;
    const { width, wide, median } = profile(join, u);
    const top = 0.054 + 0.016 * wide;
    // The two road classes share their edge height as well as their width.
    segment('asphalt', u, top * 0.5, 0, step + 0.003, top, width, 0x475972);
    if (lod === 2) continue;
    const slope = (profile(join, u + step / 2).width - profile(join, u - step / 2).width) / step;
    for (const side of [-1, 1]) {
      const rot = Math.atan((side * slope) / 2);
      segment(
        'box',
        u,
        top + 0.004,
        side * (width / 2 - 0.031),
        step * 1.08,
        0.008,
        0.016,
        0xfffced,
        rot,
      );
      segment(
        'paving',
        u,
        top - 0.01,
        side * (width / 2 + 0.021),
        step * 1.08,
        0.025,
        0.046,
        0xbcc9cb,
        rot,
      );
      if (wide > 0.27 && k % 4 < 2)
        segment(
          'box',
          u,
          top + 0.004,
          side * wide * 0.211,
          step * 1.06,
          0.008,
          0.018,
          0xffffff,
          rot,
        );
      if (join.kind === 14 && wide > 0.5)
        segment(
          'box',
          u,
          top + 0.035,
          side * (width / 2 - 0.01),
          step * 1.08,
          0.072,
          0.026,
          0xcbd1d6,
          rot,
        );
    }
    segment(
      'box',
      u,
      top + 0.007,
      0,
      step + 0.002,
      0.014,
      Math.max(0.02, median),
      join.kind === 13 ? 0x85ac48 : 0xffc645,
    );
  }
  return true;
}
