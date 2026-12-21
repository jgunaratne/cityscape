import * as T from 'three';
import { N, clamp, terrainOf } from '../../shared/world.ts';
import type { Terrain } from '../../shared/world.ts';
import { isStreet, isRail } from '../../shared/roadTopology.ts';
import type { RecipeBuilder } from '../types.ts';
import type { TrainRecipeBuilder } from './transport.ts';

export interface BendGrid {
  type: { readonly [index: number]: number };
  crossing?: { readonly [index: number]: number } | null;
  dir?: { readonly [index: number]: number } | null;
  terrain?: Terrain;
  terrainId?: string;
}

export interface BendMeta {
  i: number;
  x: number;
  z: number;
  type: number;
  rail: boolean;
  sx: number;
  sz: number;
  cx: number;
  cz: number;
  radius: number;
  ex: number;
  ez: number;
  neighbors: [number, number];
  corner: string;
}

export interface SweepBend extends BendMeta {
  east: boolean;
  north: boolean;
}

export interface PathSample {
  x: number;
  z: number;
  heading: number;
}

const WHITE = 0xfefef2;
const ROAD_WHITE = 0xfbf9e6;
const ROAD_YELLOW = 0xffe091;
const ROAD_TAR = 0x536077;
const STREET_ASPHALT = 0x425270;
const STREET_YELLOW = 0xffc140;
const AVENUE_MEDIAN = 0x8bb83e;
const BRIDGE_RED = 0xe84b27;

/**
 * Returns ordered, 4-connected tile IDs on the 160x160 grid from `start` to `end`
 * following a smooth quadratic Bézier sweep (`bend = 1` or `-1`), or a straight
 * line when `start` and `end` are axis-aligned.
 */
export function curvedFootprint(start: number, end: number, bend = 1): number[] {
  const maxId = N * N;
  if (!Number.isInteger(start) || !Number.isInteger(end)) return [];
  if (start < 0 || start >= maxId || end < 0 || end >= maxId) return [];
  if (start === end) return [start];

  const x0 = start % N;
  const z0 = Math.floor(start / N);
  const x1 = end % N;
  const z1 = Math.floor(end / N);
  const dx = x1 - x0;
  const dz = z1 - z0;

  if (dx === 0 || dz === 0) {
    const sx = Math.sign(dx);
    const sz = Math.sign(dz);
    const ids = [];
    let x = x0;
    let z = z0;
    while (x !== x1 || z !== z1) {
      ids.push(z * N + x);
      x += sx;
      z += sz;
    }
    ids.push(end);
    return ids;
  }

  // Pick the bounding-box corner control point on the requested bend side so the
  // curve stays strictly in bounds and monotonic along both axes.
  const side = bend < 0 ? -1 : 1;
  const useZCorner = dx * dz * side > 0;
  const cx = useZCorner ? x0 : x1;
  const cz = useZCorner ? z1 : z0;

  const steps = Math.max(8 * (Math.abs(dx) + Math.abs(dz)), 64);
  const ids = [start];
  let curX = x0;
  let curZ = z0;

  for (let s = 1; s <= steps; s++) {
    const t = s / steps;
    const u = 1 - t;
    const bx = u * u * x0 + 2 * u * t * cx + t * t * x1;
    const bz = u * u * z0 + 2 * u * t * cz + t * t * z1;
    const tx = Math.round(bx);
    const tz = Math.round(bz);

    while (curX !== tx || curZ !== tz) {
      const stepX = Math.sign(tx - curX);
      const stepZ = Math.sign(tz - curZ);
      if (stepX !== 0 && stepZ !== 0) {
        const errXFirst = (bx - (curX + stepX)) ** 2 + (bz - curZ) ** 2;
        const errZFirst = (bx - curX) ** 2 + (bz - (curZ + stepZ)) ** 2;
        if (errXFirst <= errZFirst) curX += stepX;
        else curZ += stepZ;
      } else if (stepX !== 0) {
        curX += stepX;
      } else {
        curZ += stepZ;
      }
      ids.push(curZ * N + curX);
    }
  }

  return ids;
}

function neighborConnects(city: BendGrid, j: number, rail: boolean, isEW: boolean): boolean {
  const cr = city.crossing ? city.crossing[j] : 0;
  if (cr === 1) return rail ? isEW : !isEW;
  if (cr === 2) return rail ? !isEW : isEW;
  const t = city.type[j];
  return rail ? isRail(t) : isStreet(t);
}

/**
 * Returns corner metadata if tile `i` is an ordinary street (`1, 12, 13, 14`) or
 * surface rail (`17`) with exactly two perpendicular same-network neighbors and
 * is not a crossing, intersection, or station; otherwise `null`.
 */
export function bendAt(
  city: BendGrid | null | undefined,
  i: number,
  rail: boolean,
): BendMeta | null {
  if (!city || !city.type || !Number.isInteger(i) || i < 0 || i >= N * N) return null;
  if (city.crossing && city.crossing[i]) return null;

  const t = city.type[i];
  if (rail ? t !== 17 : !isStreet(t)) return null;

  const x = i % N;
  const z = Math.floor(i / N);
  const ew: { dx: number; id: number }[] = [];
  const ns: { dz: number; id: number }[] = [];

  if (x < N - 1 && neighborConnects(city, i + 1, rail, true)) ew.push({ dx: 1, id: i + 1 });
  if (x > 0 && neighborConnects(city, i - 1, rail, true)) ew.push({ dx: -1, id: i - 1 });
  if (z < N - 1 && neighborConnects(city, i + N, rail, false)) ns.push({ dz: 1, id: i + N });
  if (z > 0 && neighborConnects(city, i - N, rail, false)) ns.push({ dz: -1, id: i - N });

  if (ew.length !== 1 || ns.length !== 1) return null;

  const sx = ew[0].dx;
  const sz = ns[0].dz;
  return {
    i,
    x,
    z,
    type: t,
    rail: Boolean(rail),
    sx,
    sz,
    cx: x + 0.5 * sx,
    cz: z + 0.5 * sz,
    radius: 0.5,
    ex: ew[0].id,
    ez: ns[0].id,
    neighbors: [ew[0].id, ns[0].id],
    corner: (sz > 0 ? 'S' : 'N') + (sx > 0 ? 'E' : 'W'),
  };
}

function arcPoint(
  x: number,
  z: number,
  sx: number,
  sz: number,
  r: number,
  phi: number,
): { px: number; pz: number; angle: number } {
  const s = Math.sin(phi);
  const c = Math.cos(phi);
  return {
    px: x + (0.5 - r * s) * sx,
    pz: z + (0.5 - r * c) * sz,
    angle: Math.atan2(-s * sz, -c * sx),
  };
}

function emitArcStrip(
  b: RecipeBuilder,
  x: number,
  z: number,
  sx: number,
  sz: number,
  segs: number,
  shape: string,
  y: number,
  h: number,
  latCenter: number,
  width: number,
  color: number,
  rings = 1,
): void {
  const rIn = Math.max(0.004, 0.5 - latCenter - width * 0.5);
  const rOut = 0.5 - latCenter + width * 0.5;
  const dPhi = (Math.PI * 0.5) / segs;
  const tanHalf = Math.tan(dPhi * 0.5);

  for (let ring = 0; ring < rings; ring++) {
    const ra = rIn + (ring / rings) * (rOut - rIn);
    const rb = rIn + ((ring + 1) / rings) * (rOut - rIn);
    const rm = (ra + rb) * 0.5;
    const rw = rb - ra;
    const len = (rings > 1 ? 2 * (rm + rw * 0.3) : 2 * rb) * tanHalf;

    for (let k = 0; k < segs; k++) {
      const phi = (k + 0.5) * dPhi;
      const { px, pz, angle } = arcPoint(x, z, sx, sz, rm, phi);
      const yBias = -((k & 1) * 0.00025 + (ring & 1) * 0.00012);
      b.add(shape, px, y + yBias, pz, len, h, rw, color, angle);
    }
  }
}

function emitArcDashes(
  b: RecipeBuilder,
  x: number,
  z: number,
  sx: number,
  sz: number,
  shape: string,
  y: number,
  h: number,
  latCenter: number,
  width: number,
  color: number,
  targetLen: number,
): void {
  const r = 0.5 - latCenter;
  const arcLen = r * Math.PI * 0.5;
  const count = Math.max(2, Math.round(arcLen / (targetLen * 2)));
  const dashLen = Math.min(targetLen, (arcLen / count) * 0.58);
  for (let k = 0; k < count; k++) {
    const phi = ((k + 0.5) / count) * Math.PI * 0.5;
    const { px, pz, angle } = arcPoint(x, z, sx, sz, r, phi);
    b.add(shape, px, y, pz, dashLen, h, width, color, angle);
  }
}

function drawCurvedRail(
  b: TrainRecipeBuilder,
  city: BendGrid,
  x: number,
  z: number,
  bend: BendMeta,
  lod: number,
): void {
  const { sx, sz, type } = bend;
  const bridge = terrainOf(city).water(x, z);
  const segs = lod === 0 ? 10 : lod === 1 ? 6 : 4;

  if (bridge) {
    emitArcStrip(b, x, z, sx, sz, segs, 'box', -0.017, 0.116, 0, 0.96, 0xb2bcc2, lod < 2 ? 4 : 2);
    for (const edge of [-0.395, 0.395]) {
      const { px, pz, angle } = arcPoint(x, z, sx, sz, 0.5 - edge, Math.PI * 0.25);
      b.add('box', px, -0.115, pz, 0.117, 0.33, 0.088, 0xaab5bb, angle);
      b.add('box', px, -0.29, pz, 0.132, 0.32, 0.106, 0x4c5b70, angle);
    }
    const { px: cx, pz: cz, angle: cAng } = arcPoint(x, z, sx, sz, 0.5, Math.PI * 0.25);
    b.add('box', cx, -0.105, cz, 0.14, 0.064, 0.88, 0x4c5b70, cAng);

    for (const side of [-1, 1]) {
      const rGirder = 0.5 - side * 0.31;
      const rGuard = 0.5 - side * 0.448;
      emitArcStrip(b, x, z, sx, sz, segs, 'box', -0.102, 0.06, side * 0.31, 0.062, 0x4c5b70, 1);

      if (lod < 2) {
        emitArcStrip(b, x, z, sx, sz, segs, 'box', -0.185, 0.032, side * 0.31, 0.048, 0x1b7f8c, 1);
        const lowCount = 4;
        for (let k = 0; k < lowCount; k++) {
          const p0 = arcPoint(x, z, sx, sz, rGirder, (k / lowCount) * Math.PI * 0.5);
          const p1 = arcPoint(x, z, sx, sz, rGirder, ((k + 1) / lowCount) * Math.PI * 0.5);
          const y0 = k % 2 === 0 ? -0.09 : -0.185;
          const y1 = k % 2 === 0 ? -0.185 : -0.09;
          b.rod(new T.Vector3(p0.px, y0, p0.pz), new T.Vector3(p1.px, y1, p1.pz), 0.024, 0x4c5b70);
        }

        emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.06, 0.042, side * 0.448, 0.052, 0x4c5b70, 1);
        emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.335, 0.04, side * 0.448, 0.048, 0x15a6ae, 1);

        const postAngles = [0.07, Math.PI / 6, Math.PI / 3, Math.PI * 0.5 - 0.07];
        for (let k = 0; k < postAngles.length; k++) {
          const p = arcPoint(x, z, sx, sz, rGuard, postAngles[k]);
          b.add('box', p.px, 0.197, p.pz, 0.038, 0.26, 0.042, 0x4c5b70, p.angle);
          if (k < postAngles.length - 1) {
            const pNext = arcPoint(x, z, sx, sz, rGuard, postAngles[k + 1]);
            const y0 = k % 2 === 0 ? 0.065 : 0.33;
            const y1 = k % 2 === 0 ? 0.33 : 0.065;
            b.rod(
              new T.Vector3(p.px, y0, p.pz),
              new T.Vector3(pNext.px, y1, pNext.pz),
              0.028,
              0x1b7f8c,
            );
          }
        }
      } else {
        emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.064, 0.05, side * 0.448, 0.05, 0x1b7f8c, 1);
      }
    }
  }

  emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.033, 0.07, 0, 0.64, 0x978d7b, lod < 2 ? 3 : 2);
  if (lod < 2) {
    for (let k = 0; k < 4; k++) {
      const phi = ((k + 0.5) / 4) * Math.PI * 0.5;
      const { px, pz, angle } = arcPoint(x, z, sx, sz, 0.5, phi);
      b.add('box', px, 0.072, pz, 0.09, 0.021, 0.53, 0x584331, angle);
    }
  }
  for (const side of [-1, 1]) {
    emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.089, 0.04, side * 0.155, 0.039, 0xdfdacc, 1);
  }
  if (lod === 0 && b.trains) b.trains.push([x, z, type]);
}

function drawCurvedRoad(
  b: RecipeBuilder,
  city: BendGrid,
  x: number,
  z: number,
  i: number,
  bend: BendMeta,
  lod: number,
): void {
  const { sx, sz, type } = bend;
  const bridge = terrainOf(city).water(x, z);
  const segs = lod === 0 ? 10 : lod === 1 ? 6 : 4;

  if (type === 1) {
    emitArcStrip(
      b,
      x,
      z,
      sx,
      sz,
      segs,
      bridge ? 'box' : 'paving',
      bridge ? -0.032 : 0.018,
      bridge ? 0.154 : 0.043,
      0,
      bridge ? 0.72 : 0.83,
      bridge ? 0xd8d3b9 : 0xc7c9bb,
      lod < 2 ? 3 : 2,
    );
    emitArcStrip(
      b,
      x,
      z,
      sx,
      sz,
      segs,
      'asphalt',
      0.046,
      0.015,
      0,
      0.57,
      ROAD_TAR,
      lod < 2 ? 3 : 2,
    );
    if (lod < 2) {
      emitArcDashes(b, x, z, sx, sz, 'box', 0.056, 0.006, 0, 0.021, ROAD_YELLOW, 0.15);
      if (!lod) {
        for (const side of [-1, 1]) {
          emitArcStrip(
            b,
            x,
            z,
            sx,
            sz,
            segs,
            'box',
            0.055,
            0.005,
            side * 0.257,
            0.014,
            ROAD_WHITE,
            1,
          );
        }
      }
      if (bridge) {
        const { px, pz, angle } = arcPoint(x, z, sx, sz, 0.5, Math.PI * 0.25);
        b.add('box', px, -0.22, pz, 0.17, 0.28, 0.51, 0x9caaac, angle);
        for (const side of [-1, 1]) {
          emitArcStrip(
            b,
            x,
            z,
            sx,
            sz,
            segs,
            'box',
            0.103,
            0.103,
            side * 0.341,
            0.042,
            BRIDGE_RED,
            1,
          );
        }
      }
    }
    return;
  }

  // Ordinary streets 12 (ONE_WAY), 13 (AVENUE), 14 (FREEWAY)
  if (bridge) {
    emitArcStrip(b, x, z, sx, sz, segs, 'box', -0.017, 0.116, 0, 0.96, 0xb2bcc2, lod < 2 ? 4 : 2);
    for (const edge of [-0.395, 0.395]) {
      const { px, pz, angle } = arcPoint(x, z, sx, sz, 0.5 - edge, Math.PI * 0.25);
      b.add('box', px, -0.115, pz, 0.117, 0.33, 0.088, 0xaab5bb, angle);
    }
  }
  emitArcStrip(
    b,
    x,
    z,
    sx,
    sz,
    segs,
    'asphalt',
    0.046,
    0.048,
    0,
    0.94,
    STREET_ASPHALT,
    lod < 2 ? 4 : 2,
  );
  if (lod === 2) return;

  for (const side of [-1, 1]) {
    if (bridge || type === 14) {
      emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.112, 0.086, side * 0.454, 0.043, 0xced4d5, 1);
    }
    emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.074, 0.007, side * 0.407, 0.014, WHITE, 1);
    if (type !== 12) {
      emitArcDashes(b, x, z, sx, sz, 'box', 0.074, 0.008, side * 0.213, 0.018, WHITE, 0.16);
    }
  }

  if (type === 12) {
    const dir = city.dir ? city.dir[i] : 0;
    const reverse =
      (dir === 0 && sx === 1) ||
      (dir === 2 && sx === -1) ||
      (dir === 1 && sz === -1) ||
      (dir === 3 && sz === 1);
    const { px, pz, angle } = arcPoint(x, z, sx, sz, 0.5, Math.PI * 0.25);
    const flowAngle = reverse ? angle + Math.PI : angle;
    const c = Math.cos(flowAngle);
    const s = Math.sin(flowAngle);
    b.add('box', px - 0.07 * c, 0.077, pz + 0.07 * s, 0.44, 0.01, 0.059, WHITE, flowAngle);
    for (let k = 0; k < 5; k++) {
      const off = 0.087 + k * 0.04;
      b.add(
        'box',
        px + off * c,
        0.077,
        pz - off * s,
        0.044,
        0.011,
        0.272 - k * 0.052,
        WHITE,
        flowAngle,
      );
    }
  } else {
    emitArcStrip(
      b,
      x,
      z,
      sx,
      sz,
      segs,
      'box',
      0.082,
      0.027,
      0,
      type === 13 ? 0.076 : 0.045,
      type === 13 ? AVENUE_MEDIAN : STREET_YELLOW,
      1,
    );
  }
}

/**
 * Emits smooth quarter-circle curved geometry for tile `(x, z)` if `bendAt(city, i, rail)`
 * is non-null. Returns `true` when curved geometry was emitted, `false` otherwise.
 */
// Adjacent, opposing quarter turns form the diagonal part of a long sweep.
// Share a tangent across their seam instead of rendering a chain of S-bends.
function diagonal(city: BendGrid, bend: BendMeta | null): SweepBend | null {
  const isWater = terrainOf(city).water;
  if (!bend || isWater(bend.x, bend.z)) return null;
  const { sx, sz, ex, ez, rail } = bend;
  const a = bendAt(city, ex, rail),
    b = bendAt(city, ez, rail);
  const east = Boolean(a && a.sz === -sz && !isWater(a.x, a.z));
  const north = Boolean(b && b.sx === -sx && !isWater(b.x, b.z));
  return east || north ? { ...bend, east, north } : null;
}
function onSweep(b: SweepBend, t: number): PathSample {
  const { x, z, sx, sz, east, north } = b;
  const u = 1 - t;
  const ax = 0.5 - (east ? 0.5 : 0.76) / 3,
    az = east ? 1 / 6 : 0;
  const bx = north ? 1 / 6 : 0,
    bz = 0.5 - (north ? 0.5 : 0.76) / 3;
  const px = 0.5 * u * u * u + 3 * ax * u * u * t + 3 * bx * u * t * t;
  const pz = 0.5 * t * t * t + 3 * az * u * u * t + 3 * bz * u * t * t;
  const dx = (ax - 0.5) * u * u + 2 * (bx - ax) * u * t - bx * t * t;
  const dz = az * u * u + 2 * (bz - az) * u * t + (0.5 - bz) * t * t;
  return { x: x + sx * px, z: z + sz * pz, heading: Math.atan2(-dz * sz, dx * sx) };
}
function drawSweep(b: TrainRecipeBuilder, bend: SweepBend, lod: number): void {
  const { type, rail, x, z } = bend;
  const n = lod === 2 ? 3 : 8;
  const points = Array.from({ length: n + 1 }, (_, k) => onSweep(bend, k / n));
  function stripe(
    shape: string,
    offset: number,
    y: number,
    width: number,
    height: number,
    color: number,
    dashed = false,
  ): void {
    let prev: { u: number; v: number } | undefined;
    for (let k = 0; k <= n; k++) {
      const p = points[k],
        u = p.x + Math.sin(p.heading) * offset,
        v = p.z + Math.cos(p.heading) * offset;
      if (prev && (!dashed || k % 4 < 2)) {
        const dx = u - prev.u,
          dz = v - prev.v;
        b.add(
          shape,
          (u + prev.u) / 2,
          y - (k % 2) * 0.0002,
          (v + prev.v) / 2,
          Math.hypot(dx, dz) + 0.009 + width * 0.096,
          height,
          width,
          color,
          Math.atan2(-dz, dx),
        );
      }
      prev = { u, v };
    }
  }
  if (rail) {
    stripe('box', 0, 0.033, 0.64, 0.07, 0x978d7b);
    if (!lod) {
      for (let k = 1; k < n; k += 2) {
        const p = points[k];
        b.box(p.x, 0.072, p.z, 0.09, 0.021, 0.53, 0x584331, p.heading);
      }
      b.trains?.push([x, z, type]);
    }
    for (const side of [-1, 1]) stripe('box', side * 0.155, 0.089, 0.039, 0.04, 0xdfdacc);
  } else {
    const narrow = type === 1;
    stripe('paving', 0, 0.018, narrow ? 0.83 : 0.98, 0.043, 0xc7c9bb);
    stripe(
      'asphalt',
      0,
      0.046,
      narrow ? 0.57 : 0.94,
      narrow ? 0.015 : 0.048,
      narrow ? ROAD_TAR : STREET_ASPHALT,
    );
    if (lod < 2) {
      const top = narrow ? 0.056 : 0.074;
      for (const side of [-1, 1]) {
        stripe('box', side * (narrow ? 0.257 : 0.405), top, 0.016, 0.005, WHITE);
        if (!narrow) stripe('box', side * 0.21, top, 0.016, 0.005, WHITE, true);
        if (type === 14) stripe('box', side * 0.452, 0.113, 0.04, 0.086, 0xcbd1d6);
      }
      stripe(
        'box',
        0,
        top,
        type === 13 ? 0.072 : 0.024,
        0.008,
        type === 13 ? AVENUE_MEDIAN : ROAD_YELLOW,
        narrow,
      );
    }
  }
}

export function drawBend(
  b: TrainRecipeBuilder,
  city: BendGrid,
  x: number,
  z: number,
  i: number,
  rail: boolean,
  lod = 0,
): boolean {
  const bend = bendAt(city, i, rail);
  if (!bend) return false;
  const sweep = diagonal(city, bend);
  if (sweep) {
    drawSweep(b, sweep, lod);
    return true;
  }
  if (rail) drawCurvedRail(b, city, x, z, bend, lod);
  else drawCurvedRoad(b, city, x, z, i, bend, lod);
  return true;
}

/**
 * Samples `{ x, z, heading }` at `fraction` in `[0, 1]` along the centerline of tile `i`
 * from adjacent tile `from` to adjacent tile `to`. Uses a quarter-circle arc between
 * edge midpoints when `from` and `to` meet at a right angle, otherwise straight.
 */
export function sampleBend(
  city: BendGrid | null | undefined,
  i: number,
  rail: boolean,
  from: number | null | undefined,
  to: number | null | undefined,
  fraction: number,
): PathSample {
  const t = clamp(Number.isFinite(fraction) ? fraction : 0, 0, 1);
  const ix = i % N;
  const iz = Math.floor(i / N);

  const validFrom = typeof from === 'number' && Number.isInteger(from) && from >= 0 && from < N * N;
  const validTo = typeof to === 'number' && Number.isInteger(to) && to >= 0 && to < N * N;
  const fx = validFrom ? (from % N) - ix : 0;
  const fz = validFrom ? Math.floor(from / N) - iz : 0;
  const tx = validTo ? (to % N) - ix : 0;
  const tz = validTo ? Math.floor(to / N) - iz : 0;
  const adjFrom = Math.abs(fx) + Math.abs(fz) === 1;
  const adjTo = Math.abs(tx) + Math.abs(tz) === 1;

  if (adjFrom && adjTo && fx * tx + fz * tz === 0) {
    const sweep = city && diagonal(city, bendAt(city, i, rail));
    if (sweep) {
      const reversed = from === sweep.ez;
      const point = onSweep(sweep, reversed ? 1 - t : t);
      if (reversed) point.heading += Math.PI;
      return point;
    }
    const cx = ix + 0.5 * (fx + tx);
    const cz = iz + 0.5 * (fz + tz);
    const u0x = -0.5 * tx;
    const u0z = -0.5 * tz;
    const u1x = -0.5 * fx;
    const u1z = -0.5 * fz;
    const phi = t * Math.PI * 0.5;
    const cos = Math.cos(phi);
    const sin = Math.sin(phi);
    const x = cx + u0x * cos + u1x * sin;
    const z = cz + u0z * cos + u1z * sin;
    const dx = -u0x * sin + u1x * cos;
    const dz = -u0z * sin + u1z * cos;
    return { x, z, heading: Math.atan2(-dz, dx) || 0 };
  }

  const p0x = adjFrom ? ix + 0.5 * fx : ix;
  const p0z = adjFrom ? iz + 0.5 * fz : iz;
  const p1x = adjTo ? ix + 0.5 * tx : ix;
  const p1z = adjTo ? iz + 0.5 * tz : iz;
  let dx = p1x - p0x;
  let dz = p1z - p0z;
  if (dx === 0 && dz === 0) {
    if (adjTo) {
      dx = tx;
      dz = tz;
    } else if (adjFrom) {
      dx = -fx;
      dz = -fz;
    } else {
      dx = 1;
    }
  }
  return {
    x: p0x + (p1x - p0x) * t,
    z: p0z + (p1z - p0z) * t,
    heading: Math.atan2(-dz, dx) || 0,
  };
}
