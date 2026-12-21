import * as T from 'three';
import { N, clamp, terrainOf } from '../../shared/world.ts';
import type { Terrain } from '../../shared/world.ts';
import { isStreet, isRail } from '../../shared/roadTopology.ts';
import type { RecipeBuilder } from '../types.ts';
import type { TrainRecipeBuilder } from './transport.ts';
import { roadDeckHeight } from './gradedRoad.ts';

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
const EMBANKMENT = 0x8e99a3;

const _euler = new T.Euler(0, 0, 0, 'YXZ');
const _quat = new T.Quaternion();
function yawPitchQuat(yaw: number, pitch: number): T.Quaternion {
  _euler.set(0, yaw, pitch, 'YXZ');
  return _quat.setFromEuler(_euler);
}

type ElevFn = (x: number, z: number) => number;
type ArcHeightFn = (r: number, phi: number) => number;

/**
 * Places a box centered on a sloped road segment, offsetting `localY` along the
 * tilted deck's true upward normal so stripes and barriers stay flush with the
 * asphalt instead of sinking or floating on steep grades.
 */
function addPitched(
  b: RecipeBuilder,
  shape: string,
  mx: number,
  hm: number,
  mz: number,
  localY: number,
  len: number,
  h: number,
  w: number,
  color: number,
  yaw: number,
  pitch: number,
): void {
  const sp = Math.sin(pitch);
  const cp = Math.cos(pitch);
  const cy = Math.cos(yaw);
  const sy = Math.sin(yaw);
  b.add(
    shape,
    mx - sp * localY * cy,
    hm + cp * localY,
    mz + sp * localY * sy,
    len,
    h,
    w,
    color,
    0,
    yawPitchQuat(yaw, pitch),
  );
}

/** Smooths interior height samples while keeping both shared tile-edge endpoints pinned. */
function smoothPinned(vals: number[], passes = 2): number[] {
  let cur = vals.slice();
  const last = cur.length - 1;
  if (last < 2) return cur;
  for (let p = 0; p < passes; p++) {
    const next = cur.slice();
    for (let k = 1; k < last; k++) {
      next[k] = cur[k - 1] * 0.25 + cur[k] * 0.5 + cur[k + 1] * 0.25;
    }
    cur = next;
  }
  return cur;
}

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
  heightAt?: ArcHeightFn | null,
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
      const phi0 = k * dPhi;
      const phi1 = (k + 1) * dPhi;
      const phi = (k + 0.5) * dPhi;
      const { px, pz, angle } = arcPoint(x, z, sx, sz, rm, phi);
      const yBias = -((k & 1) * 0.00025 + (ring & 1) * 0.00012);
      if (heightAt) {
        const h0 = heightAt(rm, phi0);
        const h1 = heightAt(rm, phi1);
        const hm = (h0 + h1) * 0.5;
        const dh = h1 - h0;
        const arcRun = Math.max(rm, 0.35) * dPhi;
        const pitch = clamp(Math.atan2(dh, arcRun), -0.45, 0.45);
        const len3D = len / Math.max(0.75, Math.cos(pitch)) + 0.004;
        addPitched(b, shape, px, hm, pz, y + yBias, len3D, h, rw, color, angle, pitch);
      } else {
        b.add(shape, px, y + yBias, pz, len, h, rw, color, angle);
      }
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
  heightAt?: ArcHeightFn | null,
): void {
  const r = 0.5 - latCenter;
  const arcLen = r * Math.PI * 0.5;
  const count = Math.max(2, Math.round(arcLen / (targetLen * 2)));
  const dashLen = Math.min(targetLen, (arcLen / count) * 0.58);
  const halfDPhi = Math.min(0.2, dashLen / Math.max(r * 2, 1e-3));
  for (let k = 0; k < count; k++) {
    const phi = ((k + 0.5) / count) * Math.PI * 0.5;
    const { px, pz, angle } = arcPoint(x, z, sx, sz, r, phi);
    if (heightAt) {
      const h0 = heightAt(r, Math.max(0, phi - halfDPhi));
      const h1 = heightAt(r, Math.min(Math.PI * 0.5, phi + halfDPhi));
      const hm = (h0 + h1) * 0.5;
      const dh = h1 - h0;
      const run = Math.max(Math.max(r, 0.35) * halfDPhi * 2, 1e-4);
      const pitch = clamp(Math.atan2(dh, run), -0.45, 0.45);
      addPitched(
        b,
        shape,
        px,
        hm,
        pz,
        y,
        dashLen / Math.max(0.75, Math.cos(pitch)),
        h,
        width,
        color,
        angle,
        pitch,
      );
    } else {
      b.add(shape, px, y, pz, dashLen, h, width, color, angle);
    }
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
  elevFn?: ElevFn | null,
): void {
  const { sx, sz, type } = bend;
  const bridge = terrainOf(city).water(x, z);
  const highway = type === 14 || type === 47;
  const mega = type === 47;
  const roadWidth = type === 1 ? 0.58 : mega ? 1.0 : 0.94;
  const segs = highway
    ? lod === 0
      ? 18
      : lod === 1
        ? 10
        : 6
    : lod === 0
      ? 12
      : lod === 1
        ? 7
        : 4;

  const prevLift = b.lift || 0;
  let heightAt: ArcHeightFn | null = null;
  if (elevFn && !bridge) {
    b.lift = 0;
    const rawH: number[] = [];
    for (let k = 0; k <= segs; k++) {
      const phi = (k / segs) * Math.PI * 0.5;
      const p = arcPoint(x, z, sx, sz, 0.5, phi);
      const nx = -Math.sin(phi) * sx;
      const nz = -Math.cos(phi) * sz;
      rawH.push(roadDeckHeight(elevFn, p.px, p.pz, nx, nz, roadWidth));
    }
    const smoothH = smoothPinned(rawH, 3);
    // Keep the entire cross-section level at each phi so both tile-edge seams
    // match neighboring straight/curved roads with zero vertical tear.
    heightAt = (_r: number, phi: number): number => {
      const f = clamp((phi / (Math.PI * 0.5)) * segs, 0, segs);
      const k0 = Math.min(segs - 1, Math.floor(f));
      const frac = f - k0;
      return smoothH[k0] + (smoothH[k0 + 1] - smoothH[k0]) * frac;
    };
    // Smooth, pitched curved embankment skirt hugging the bend directly under the deck.
    const embSegs = segs;
    const dPhi = (Math.PI * 0.5) / embSegs;
    const tanHalf = Math.tan(dPhi * 0.5);
    const embW = roadWidth + 0.02;
    const rIn = Math.max(0.01, 0.5 - embW * 0.5);
    const rOut = 0.5 + embW * 0.5;
    const rm = (rIn + rOut) * 0.5;
    const rw = rOut - rIn;
    for (let k = 0; k < embSegs; k++) {
      const phi0 = k * dPhi;
      const phi1 = (k + 1) * dPhi;
      const phi = (k + 0.5) * dPhi;
      const p = arcPoint(x, z, sx, sz, rm, phi);
      const pIn = arcPoint(x, z, sx, sz, rIn, phi);
      const pOut = arcPoint(x, z, sx, sz, rOut, phi);
      const h0 = heightAt(rm, phi0);
      const h1 = heightAt(rm, phi1);
      const hm = (h0 + h1) * 0.5;
      const minG = Math.min(
        Math.max(0, elevFn(p.px, p.pz)),
        Math.max(0, elevFn(pIn.px, pIn.pz)),
        Math.max(0, elevFn(pOut.px, pOut.pz)),
        h0,
        h1,
      );
      const botY = Math.max(-0.2, minG - 0.55);
      const embH = hm - botY;
      if (embH > 0.04) {
        const pitch = clamp(Math.atan2(h1 - h0, 0.5 * dPhi), -0.45, 0.45);
        const len = (2 * rOut * tanHalf) / Math.max(0.75, Math.cos(pitch)) + 0.008;
        addPitched(b, 'box', p.px, hm, p.pz, 0.02 - embH * 0.5, len, embH, rw, EMBANKMENT, p.angle, pitch);
      }
    }
  }

  try {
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
      heightAt,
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
      heightAt,
    );
    if (lod < 2) {
      emitArcDashes(b, x, z, sx, sz, 'box', 0.056, 0.006, 0, 0.021, ROAD_YELLOW, 0.15, heightAt);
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
            heightAt,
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
  const deckRings = highway ? (lod === 0 ? 6 : lod === 1 ? 4 : 2) : lod < 2 ? 4 : 2;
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
    mega ? 1 : 0.94,
    mega ? 0x384660 : STREET_ASPHALT,
    deckRings,
    heightAt,
  );
  if (lod === 2) return;

  if (mega) {
    for (const side of [-1, 1]) {
      emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.114, 0.09, side * 0.482, 0.036, 0xced4d5, 1, heightAt);
      emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.074, 0.007, side * 0.452, 0.011, WHITE, 1, heightAt);
      for (const lane of [0.145, 0.252, 0.359]) {
        emitArcDashes(b, x, z, sx, sz, 'box', 0.074, 0.008, side * lane, 0.012, WHITE, 0.145, heightAt);
      }
      emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.075, 0.009, side * 0.034, 0.012, 0xffc140, 1, heightAt);
    }
    emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.104, 0.068, 0, 0.04, 0xb8c2ca, 1, heightAt);
    return;
  }

  for (const side of [-1, 1]) {
    if (bridge || type === 14) {
      emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.112, 0.086, side * 0.454, 0.043, 0xced4d5, 1, heightAt);
    }
    emitArcStrip(b, x, z, sx, sz, segs, 'box', 0.074, 0.007, side * 0.407, 0.014, WHITE, 1, heightAt);
    if (type !== 12) {
      emitArcDashes(b, x, z, sx, sz, 'box', 0.074, 0.008, side * 0.213, 0.018, WHITE, 0.16, heightAt);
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
    const ay = heightAt ? heightAt(0.5, Math.PI * 0.25) : 0;
    const flowAngle = reverse ? angle + Math.PI : angle;
    const c = Math.cos(flowAngle);
    const s = Math.sin(flowAngle);
    b.add('box', px - 0.07 * c, ay + 0.077, pz + 0.07 * s, 0.44, 0.01, 0.059, WHITE, flowAngle);
    for (let k = 0; k < 5; k++) {
      const off = 0.087 + k * 0.04;
      b.add(
        'box',
        px + off * c,
        ay + 0.077,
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
      heightAt,
    );
  }
  } finally {
    b.lift = prevLift;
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
function angleDelta(a: number, b: number): number {
  let d = b - a;
  while (d > Math.PI) d -= Math.PI * 2;
  while (d < -Math.PI) d += Math.PI * 2;
  return Math.abs(d);
}

function drawSweep(
  b: TrainRecipeBuilder,
  bend: SweepBend,
  lod: number,
  elevFn?: ElevFn | null,
): void {
  const { type, rail, x, z } = bend;
  const highway = !rail && (type === 14 || type === 47);
  const mega = !rail && type === 47;
  const roadWidth = rail ? 0.64 : type === 1 ? 0.58 : mega ? 1.0 : 0.94;
  const n = highway
    ? lod === 0
      ? 16
      : lod === 1
        ? 10
        : 4
    : lod === 0
      ? 12
      : lod === 1
        ? 8
        : 4;
  const points = Array.from({ length: n + 1 }, (_, k) => onSweep(bend, k / n));
  const graded = Boolean(elevFn && !rail);
  const heights = graded
    ? smoothPinned(
        points.map((p) =>
          roadDeckHeight(elevFn!, p.x, p.z, Math.sin(p.heading), Math.cos(p.heading), roadWidth),
        ),
        3,
      )
    : null;
  const prevLift = b.lift || 0;
  if (graded) {
    b.lift = 0;
    // Continuous pitched embankment skirt underneath the diagonal sweep (no flat stair-steps).
    const hw = roadWidth * 0.5 + 0.01;
    const step = Math.max(1, Math.floor(n / 8));
    for (let k = 0; k < n; k += step) {
      const k1 = Math.min(n, k + step);
      const p0 = points[k];
      const p1 = points[k1];
      const mx = (p0.x + p1.x) * 0.5;
      const mz = (p0.z + p1.z) * 0.5;
      const dx = p1.x - p0.x;
      const dz = p1.z - p0.z;
      const segLen = Math.hypot(dx, dz);
      if (segLen < 1e-4) continue;
      const nx = Math.sin(p0.heading);
      const nz = Math.cos(p0.heading);
      const h0 = heights![k];
      const h1 = heights![k1];
      const hm = (h0 + h1) * 0.5;
      const minG = Math.min(
        Math.max(0, elevFn!(mx, mz)),
        Math.max(0, elevFn!(mx - nx * hw, mz - nz * hw)),
        Math.max(0, elevFn!(mx + nx * hw, mz + nz * hw)),
        h0,
        h1,
      );
      const botY = Math.max(-0.2, minG - 0.55);
      const embH = hm - botY;
      if (embH > 0.04) {
        const turn = angleDelta(p0.heading, p1.heading);
        const yaw = Math.atan2(-dz, dx);
        const pitch = clamp(Math.atan2(h1 - h0, segLen), -0.45, 0.45);
        const len3D = (segLen + 0.015 + turn * hw * 0.6) / Math.max(0.75, Math.cos(pitch));
        addPitched(b, 'box', mx, hm, mz, 0.02 - embH * 0.5, len3D, embH, hw * 2, EMBANKMENT, yaw, pitch);
      }
    }
  }

  function stripe(
    shape: string,
    offset: number,
    y: number,
    width: number,
    height: number,
    color: number,
    dashed = false,
    rings = 1,
  ): void {
    const rw = width / rings;
    for (let ring = 0; ring < rings; ring++) {
      const lat = offset - width * 0.5 + (ring + 0.5) * rw;
      let prev: { u: number; v: number; heading: number; h: number; k: number } | undefined;
      for (let k = 0; k <= n; k++) {
        const p = points[k];
        const u = p.x + Math.sin(p.heading) * lat;
        const v = p.z + Math.cos(p.heading) * lat;
        const hk = heights ? heights[k] : 0;
        if (!prev) {
          prev = { u, v, heading: p.heading, h: hk, k };
          continue;
        }
        const dx = u - prev.u;
        const dz = v - prev.v;
        // Guard against inner-edge offset-curve cusps where a wide highway's
        // half-width exceeds the local radius of curvature: skip backward-folding
        // samples so yaw never flips 180° (which would invert pitch on hills!).
        const pPrev = points[prev.k];
        const cdx = p.x - pPrev.x;
        const cdz = p.z - pPrev.z;
        const cLen = Math.max(1e-4, Math.hypot(cdx, cdz));
        const forward = (dx * cdx + dz * cdz) / cLen;
        if (forward <= 0.002 && k < n) continue;

        if (!dashed || Math.floor((k * 4) / n) % 2 === 0) {
          const segDist = Math.hypot(dx, dz);
          if (segDist > 1e-4 && forward > 0) {
            const turn = angleDelta(prev.heading, p.heading);
            const pad = dashed ? 0 : 0.006 + turn * rw * 0.55;
            const yBias = -((k & 1) * 0.0002 + (ring & 1) * 0.0001);
            const yaw = Math.atan2(-dz, dx);
            const mx = (u + prev.u) * 0.5;
            const mz = (v + prev.v) * 0.5;
            if (heights) {
              const dh = hk - prev.h;
              const hm = (hk + prev.h) * 0.5;
              const pitch = clamp(Math.atan2(dh, Math.max(segDist, cLen * 0.65)), -0.45, 0.45);
              const len3D = segDist / Math.max(0.75, Math.cos(pitch)) + pad;
              addPitched(b, shape, mx, hm, mz, y + yBias, len3D, height, rw, color, yaw, pitch);
            } else {
              b.add(shape, mx, y + yBias, mz, segDist + pad, height, rw, color, yaw);
            }
          }
        }
        prev = { u, v, heading: p.heading, h: hk, k };
      }
    }
  }
  if (rail) {
    stripe('box', 0, 0.033, 0.64, 0.07, 0x978d7b, false, lod < 2 ? 3 : 2);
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
    const deckRings = highway ? (lod === 0 ? 5 : lod === 1 ? 3 : 2) : lod < 2 ? 3 : 2;
    if (!highway) {
      stripe('paving', 0, 0.018, narrow ? 0.83 : 0.98, 0.043, 0xc7c9bb, false, deckRings);
    }
    stripe(
      'asphalt',
      0,
      0.046,
      narrow ? 0.57 : mega ? 1.0 : 0.94,
      narrow ? 0.015 : 0.048,
      narrow ? ROAD_TAR : mega ? 0x384660 : STREET_ASPHALT,
      false,
      deckRings,
    );
    if (lod < 2) {
      const top = narrow ? 0.056 : 0.074;
      if (mega) {
        for (const side of [-1, 1]) {
          stripe('box', side * 0.482, 0.114, 0.036, 0.09, 0xced4d5);
          stripe('box', side * 0.452, top, 0.011, 0.007, WHITE);
          for (const lane of [0.145, 0.252, 0.359]) {
            stripe('box', side * lane, top, 0.012, 0.008, WHITE, true);
          }
          stripe('box', side * 0.034, top + 0.001, 0.012, 0.009, STREET_YELLOW);
        }
        stripe('box', 0, 0.104, 0.04, 0.068, 0xb8c2ca);
      } else {
        for (const side of [-1, 1]) {
          stripe('box', side * (narrow ? 0.257 : 0.405), top, 0.016, 0.005, WHITE);
          if (!narrow && type !== 12) stripe('box', side * 0.21, top, 0.016, 0.005, WHITE, true);
          if (type === 14) stripe('box', side * 0.454, 0.112, 0.043, 0.086, 0xced4d5);
        }
        if (type !== 12) {
          stripe(
            'box',
            0,
            type === 13 ? 0.082 : top,
            type === 13 ? 0.076 : type === 14 ? 0.045 : 0.024,
            type === 13 ? 0.027 : 0.008,
            type === 13 ? AVENUE_MEDIAN : type === 14 ? STREET_YELLOW : ROAD_YELLOW,
            narrow,
          );
        }
      }
    }
  }
  if (graded) b.lift = prevLift;
}

export function drawBend(
  b: TrainRecipeBuilder,
  city: BendGrid,
  x: number,
  z: number,
  i: number,
  rail: boolean,
  lod = 0,
  elevFn?: ElevFn | null,
): boolean {
  const bend = bendAt(city, i, rail);
  if (!bend) return false;
  const sweep = diagonal(city, bend);
  if (sweep) {
    drawSweep(b, sweep, lod, elevFn);
    return true;
  }
  if (rail) drawCurvedRail(b, city, x, z, bend, lod);
  else drawCurvedRoad(b, city, x, z, i, bend, lod, elevFn);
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
