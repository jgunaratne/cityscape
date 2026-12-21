import { isStreet } from '../shared/roadTopology.ts';
import { isAzure } from '../shared/util.ts';
import * as T from 'three';
import { N, terrainOf } from '../shared/world.ts';
import type { Terrain } from '../shared/world.ts';
import type { RecipeBuilder } from './types.ts';

export interface WaterfrontBuilder extends RecipeBuilder {
  wheel?: number;
}

export interface WaterfrontCity {
  type: ArrayLike<number>;
  over: ArrayLike<number>;
  bus: ArrayLike<number>;
  under: ArrayLike<number>;
  level: ArrayLike<number>;
  terrain?: Terrain;
  terrainId?: string;
}

const X_MIN = 80;
const X_MAX = 87;
const Z_MIN = 84;
const Z_MAX = 86;
const STREET_Z = 83;

const WHEEL_X = 84.0;
const WHEEL_Y = 1.56;
const WHEEL_Z = 84.5;
const WHEEL_R = 1.18;
const WHEEL_YAW = (22 * Math.PI) / 180;

const CEDAR = [0xc2844c, 0xb87943, 0xca8c52];
const STONE = [0xeae2cf, 0xe5ddc9];
const GONDOLAS = [0xee5a44, 0xf7b731, 0x2cb5d4, 0x45c486, 0x3b7dd8, 0xf47a5b];
const IRON = 0x394657;
const WHITE = 0xfcfbf6;
const CREAM = 0xf6f2e4;
const TRIM = 0xe3e8ed;
const WARM_GLOW = 0xfff2ba;
const UP = new T.Vector3(0, 1, 0);

function isClear(city: WaterfrontCity, x: number, z: number): boolean {
  if (x < 0 || x >= N || z < 0 || z >= N) return false;
  const i = z * N + x;
  return !city.type[i] && !city.over[i] && !city.bus[i] && city.under[i] !== 20;
}

function isBacked(city: WaterfrontCity, x: number): boolean {
  return x >= 0 && x < N && isStreet(city.type[STREET_Z * N + x]);
}

// Precompute the natural waterline z along x = 79.5 .. 87.5 (bank ≈ 0.38).
const SHORE_STEP = 0.25;
const SHORE_BASE_X = 79.5;
const SHORE_COUNT = 33;
const SHORE_Z = new Float32Array(SHORE_COUNT);
let shoreReady = false;

function ensureShore(city: WaterfrontCity): void {
  if (shoreReady) return;
  const bankFn = terrainOf(city).bank;
  for (let idx = 0; idx < SHORE_COUNT; idx++) {
    const x = SHORE_BASE_X + idx * SHORE_STEP;
    let lo = 83.4;
    let hi = 87.4;
    for (let it = 0; it < 12; it++) {
      const mid = (lo + hi) * 0.5;
      if (bankFn(x, mid) > 0.38) lo = mid;
      else hi = mid;
    }
    SHORE_Z[idx] = (lo + hi) * 0.5;
  }
  shoreReady = true;
}

function shoreZ(x: number): number {
  const u = Math.max(0, Math.min(SHORE_COUNT - 1.0001, (x - SHORE_BASE_X) / SHORE_STEP));
  const i = Math.floor(u);
  const f = u - i;
  return SHORE_Z[i] * (1 - f) + SHORE_Z[i + 1] * f;
}

function strut(
  b: RecipeBuilder,
  a: T.Vector3,
  p: T.Vector3,
  thick: number,
  color: number | string,
): void {
  const v = new T.Vector3().subVectors(p, a);
  const len = v.length();
  if (len < 1e-4) return;
  const mid = a.clone().lerp(p, 0.5);
  const rot = new T.Quaternion().setFromUnitVectors(UP, v.divideScalar(len));
  b.box(mid.x, mid.y, mid.z, thick, len, thick, color, 0, rot);
}

function lamppost(b: RecipeBuilder, x: number, z: number, yaw: number, lod: number): void {
  if (lod > 1) return;
  b.add('cylinder', x, 0.068, z, 0.044, 0.046, 0.044, IRON);
  b.add('cylinder', x, 0.255, z, 0.018, 0.34, 0.018, IRON);
  const ox = Math.sin(yaw) * 0.025;
  const oz = Math.cos(yaw) * 0.025;
  if (lod === 0) b.box(x + ox * 0.5, 0.422, z + oz * 0.5, 0.016, 0.014, 0.042, IRON, yaw);
  b.add('lamp', x + ox, 0.44, z + oz, 0.056, 0.056, 0.056, WARM_GLOW);
}

function bench(b: RecipeBuilder, x: number, z: number, angle: number, lod: number): void {
  if (lod > 0) return;
  const bx = Math.sin(angle) * -0.028;
  const bz = Math.cos(angle) * -0.028;
  for (const s of [-0.075, 0.075]) {
    const lx = x + Math.cos(angle) * s;
    const lz = z - Math.sin(angle) * s;
    b.box(lx, 0.072, lz, 0.02, 0.048, 0.065, IRON, angle);
  }
  b.box(x, 0.102, z, 0.21, 0.018, 0.072, 0xc7894e, angle);
  b.box(x + bx, 0.132, z + bz, 0.21, 0.046, 0.015, 0xb67942, angle);
}

function planterTree(
  b: RecipeBuilder,
  x: number,
  z: number,
  scale: number,
  color: number | string,
  blossom: number | string | null | undefined,
  lod: number,
): void {
  b.box(x, scale * 0.21 + 0.06, z, 0.06 * scale, 0.42 * scale, 0.06 * scale, 0x76533a);
  b.add(
    lod ? 'shrub' : 'leaf',
    x,
    scale * 0.56 + 0.06,
    z,
    0.72 * scale,
    0.76 * scale,
    0.7 * scale,
    color,
    x * 1.7,
  );
  if (!lod && blossom) {
    b.add('shrub', x + 0.12 * scale, 0.13, z + 0.1 * scale, 0.14, 0.11, 0.14, blossom, z);
  }
}

function planterBed(
  b: RecipeBuilder,
  x: number,
  z: number,
  w: number,
  d: number,
  angle: number,
  lod: number,
): void {
  b.box(x, 0.049, z, w, 0.034, d, 0xf1ebde, angle);
  b.box(x, 0.064, z, w - 0.07, 0.032, d - 0.07, 0x6ac04d, angle);
  if (!lod) {
    b.add('shrub', x - w * 0.22, 0.102, z + 0.02, 0.11, 0.08, 0.11, 0x4eab45, x);
  }
}

function parasolSet(
  b: RecipeBuilder,
  x: number,
  z: number,
  stripeColor: number | string,
  lod: number,
): void {
  if (lod === 2) return;
  if (lod === 0) {
    b.add('cylinder', x, 0.095, z, 0.024, 0.12, 0.024, IRON);
    b.add('cylinder', x, 0.162, z, 0.145, 0.018, 0.145, CREAM);
    for (const side of [-0.11, 0.11]) {
      b.box(x + side, 0.072, z + 0.02, 0.052, 0.056, 0.052, 0xd4884c, side * 2);
    }
  }
  b.add('cylinder', x, 0.22, z, 0.016, 0.35, 0.016, 0xf3efe2);
  b.add('cone', x, 0.405, z, 0.42, 0.125, 0.42, lod === 0 ? WHITE : stripeColor);
  if (lod === 0) {
    const slope = Math.atan2(0.125, 0.21);
    for (let k = 0; k < 4; k++) {
      const a = (k * Math.PI) / 2;
      const rot = new T.Quaternion().setFromEuler(new T.Euler(slope, a, 0, 'YXZ'));
      b.box(
        x + Math.sin(a) * 0.105,
        0.408,
        z + Math.cos(a) * 0.105,
        0.076,
        0.014,
        0.215,
        stripeColor,
        0,
        rot,
      );
    }
    b.add('leaf', x, 0.472, z, 0.032, 0.032, 0.032, stripeColor);
  }
}

function mooredSailboat(
  b: RecipeBuilder,
  x: number,
  z: number,
  s: number,
  heading: number,
  accent: number | string,
  rigged: boolean,
  lod: number,
): void {
  const y = -0.165;
  b.add('leaf', x, y, z, 0.86 * s, 0.21 * s, 0.33 * s, 0xfffbee, heading);
  b.box(x, y + 0.074 * s, z, 0.47 * s, 0.072 * s, 0.23 * s, 0xb87643, heading);
  if (lod < 2) {
    b.box(
      x + Math.cos(heading) * 0.04 * s,
      y + 0.12 * s,
      z - Math.sin(heading) * 0.04 * s,
      0.22 * s,
      0.068 * s,
      0.15 * s,
      CREAM,
      heading,
    );
    b.add('cylinder', x, y + 0.54 * s, z, 0.021 * s, 0.96 * s, 0.021 * s, 0x4b5361);
  }
  if (rigged && lod < 2) {
    for (const side of [-1, 1]) {
      const u = side * 0.14 * s;
      const rot = new T.Quaternion().setFromEuler(new T.Euler(0, heading, side * 0.24, 'YXZ'));
      b.add(
        'cone',
        x + Math.cos(heading) * u,
        y + (side < 0 ? 0.52 : 0.47) * s,
        z - Math.sin(heading) * u,
        0.36 * s,
        (side < 0 ? 0.88 : 0.7) * s,
        0.088 * s,
        side < 0 ? 0xfffbee : accent,
        0,
        rot,
      );
    }
  } else if (lod === 0) {
    // Furled boom sail tidy along deck.
    b.box(
      x - Math.cos(heading) * 0.16 * s,
      y + 0.22 * s,
      z + Math.sin(heading) * 0.16 * s,
      0.34 * s,
      0.036 * s,
      0.044 * s,
      accent,
      heading,
    );
  }
}

function boardwalkZ(x: number): number {
  return Math.min(86.24, shoreZ(x) - 0.09);
}

function drawBoardwalkAndPromenade(b: RecipeBuilder, city: WaterfrontCity, lod: number): void {
  const waterFn = terrainOf(city).water;
  for (let x = X_MIN; x <= X_MAX; x++) {
    if (!isBacked(city, x)) continue;

    const bz = boardwalkZ(x);
    const bzL = boardwalkZ(x - 0.5);
    const bzR = boardwalkZ(x + 0.5);
    const ang = -Math.atan2(bzR - bzL, 1);
    const bzTile = Math.max(Z_MIN, Math.min(Z_MAX, Math.round(bz)));

    // Stone promenade infill per clear dry-land tile between street z=83 and the boardwalk.
    for (let z = Z_MIN; z <= Z_MAX; z++) {
      if (!isClear(city, x, z) || waterFn(x, z)) continue;
      const tileTop = z === Z_MIN ? 83.46 : z - 0.5;
      const tileBot = Math.min(z + 0.5, bz - 0.18);
      const span = tileBot - tileTop;
      if (span <= 0.06) continue;
      const checker = (x + z) & 1;
      b.add(
        'paving',
        x,
        0.018 + checker * 0.0015,
        (tileTop + tileBot) * 0.5,
        0.99,
        0.04,
        span,
        STONE[checker],
      );
    }

    // Timber boardwalk deck & seawall along the shoreline curve.
    if (!isClear(city, x, bzTile)) continue;
    const dx = Math.cos(ang);
    const dz = -Math.sin(ang);
    const nx = Math.sin(ang);
    const nz = Math.cos(ang);
    const step = (x & 1) * 0.0025;

    b.add('wood', x, 0.054 + step, bz, 1.05, 0.036, 0.52, CEDAR[x % CEDAR.length], ang);

    if (lod < 2) {
      // Stone quay seawall grounding the boardwalk into the river bed.
      b.box(x + nx * 0.11, -0.18 + step, bz + nz * 0.11, 1.05, 0.46, 0.24, 0xa5a192, ang);
      for (const s of [-0.34, 0.34]) {
        b.add(
          'cylinder',
          x + dx * s + nx * 0.23,
          -0.24,
          bz + dz * s + nz * 0.23,
          0.044,
          0.62,
          0.044,
          0x6b4528,
        );
      }
    }

    // Continuous water-side timber railing (left open at marina ramp x=81 and wheel deck x=84).
    if (lod === 0 && x !== 81 && x !== 84) {
      b.box(x + nx * 0.24, 0.05 + step, bz + nz * 0.24, 1.04, 0.05, 0.032, 0x87542d, ang);
      for (const s of [-0.34, 0.34]) {
        b.box(
          x + dx * s + nx * 0.23,
          0.105,
          bz + dz * s + nz * 0.23,
          0.026,
          0.075,
          0.026,
          0x7a4c2b,
          ang,
        );
      }
      b.box(x + nx * 0.23, 0.145 + step, bz + nz * 0.23, 1.04, 0.018, 0.024, 0xd8a872, ang);
    }
  }
}

function drawMarina(b: RecipeBuilder, city: WaterfrontCity, lod: number): void {
  const pierX = 81.25;
  if (!isBacked(city, 81) || !isClear(city, 81, 84)) return;

  // Timber ramp connecting boardwalk (z=84.08, y=0.072) down to low marina pier (z=84.72, y=-0.075).
  const rampRot = new T.Quaternion().setFromEuler(new T.Euler(0.225, 0, 0, 'YXZ'));
  b.add('wood', pierX, -0.004, 84.42, 0.32, 0.034, 0.64, 0xbe824b, 0, rampRot);

  if (isClear(city, 81, 85)) {
    b.add('wood', pierX, -0.094, 85.15, 0.28, 0.038, 0.88, 0xb57945);
    if (lod < 2) {
      for (const px of [pierX - 0.12, pierX + 0.12]) {
        for (const pz of [84.82, 85.42]) {
          b.add('cylinder', px, -0.27, pz, 0.04, 0.54, 0.04, 0x674329);
        }
      }
    }
    // West & east finger slips (butted cleanly against main pier edges x=81.11 / 81.39).
    if (isClear(city, 80, 85)) {
      b.add('wood', 80.835, -0.098, 85.08, 0.54, 0.036, 0.15, 0xb57945);
      if (lod === 0) b.add('cylinder', 80.6, -0.24, 85.08, 0.04, 0.6, 0.04, 0x674329);
    }
    if (isClear(city, 82, 85)) {
      b.add('wood', 81.665, -0.098, 85.22, 0.54, 0.036, 0.15, 0xb57945);
      if (lod === 0) b.add('cylinder', 81.9, -0.24, 85.22, 0.04, 0.6, 0.04, 0x674329);
    }
  }

  // Outer pier bay at z=86 (stays <= 86.35, well clear of motion.js sailboat i=0 at z≈88.4).
  if (isClear(city, 81, 85) && isClear(city, 81, 86)) {
    b.add('wood', pierX, -0.096, 85.89, 0.28, 0.038, 0.6, 0xb57945);
    b.add('wood', pierX + 0.04, -0.093, 86.28, 0.68, 0.038, 0.18, 0xb57945);
    if (lod < 2) {
      for (const px of [pierX - 0.26, pierX + 0.34]) {
        b.add('cylinder', px, -0.24, 86.28, 0.044, 0.62, 0.044, 0x674329);
        if (lod === 0) b.add('lamp', px, 0.09, 86.28, 0.04, 0.04, 0.04, WARM_GLOW);
      }
    }
    if (isClear(city, 80, 86)) {
      b.add('wood', 80.835, -0.099, 85.9, 0.54, 0.036, 0.15, 0xb57945);
    }
  }

  // Moored sailboats tucked into the slips.
  if (isClear(city, 80, 85) && isClear(city, 81, 85) && isBacked(city, 80)) {
    mooredSailboat(b, 80.66, 85.42, 0.62, -0.14, 0xee593f, false, lod);
  }
  if (isClear(city, 82, 85) && isClear(city, 82, 84) && isBacked(city, 82)) {
    mooredSailboat(b, 81.94, 85.62, 0.68, 0.16, 0x25a9c9, true, lod);
  }
  if (
    isClear(city, 80, 86) &&
    isClear(city, 81, 86) &&
    isClear(city, 81, 85) &&
    isBacked(city, 80)
  ) {
    mooredSailboat(b, 80.7, 86.22, 0.58, -0.06, 0xf5a623, true, lod);
  }
}

function wheelPoint(r: number, theta: number, sideOffset: number): T.Vector3 {
  const nx = Math.sin(WHEEL_YAW);
  const nz = Math.cos(WHEEL_YAW);
  const tx = Math.cos(WHEEL_YAW);
  const tz = -Math.sin(WHEEL_YAW);
  const c = Math.cos(theta) * r;
  return new T.Vector3(
    WHEEL_X + tx * c + nx * sideOffset,
    WHEEL_Y + Math.sin(theta) * r,
    WHEEL_Z + tz * c + nz * sideOffset,
  );
}

function drawObservationWheel(b: WaterfrontBuilder, city: WaterfrontCity, lod: number): void {
  if (!isBacked(city, 84) || !isClear(city, 84, 84) || !isClear(city, 84, 85)) return;
  // Avoid overlapping tall player towers or elevated freeways on immediate flanking plots.
  if (
    city.over[84 * N + 83] ||
    city.over[84 * N + 85] ||
    city.level[84 * N + 83] > 1 ||
    city.level[84 * N + 85] > 1
  ) {
    return;
  }

  const nx = Math.sin(WHEEL_YAW);
  const nz = Math.cos(WHEEL_YAW);
  const tx = Math.cos(WHEEL_YAW);
  const tz = -Math.sin(WHEEL_YAW);

  // Pier plaza & boarding platform beneath the wheel.
  b.add('wood', WHEEL_X, 0.058, WHEEL_Z, 1.38, 0.044, 0.78, 0xc4864d, WHEEL_YAW);
  b.box(WHEEL_X, 0.11, WHEEL_Z, 1.04, 0.06, 0.54, 0xf2ece0, WHEEL_YAW);
  if (lod === 0) {
    // Twin small ticket/boarding kiosks flanking the entry queue.
    for (const dir of [-1, 1]) {
      const kx = WHEEL_X + tx * dir * 0.44 - nx * 0.2;
      const kz = WHEEL_Z + tz * dir * 0.44 - nz * 0.2;
      b.box(kx, 0.19, kz, 0.13, 0.12, 0.13, WHITE, WHEEL_YAW);
      b.box(kx, 0.265, kz, 0.16, 0.025, 0.16, 0x2cb5d4, WHEEL_YAW);
    }
  }

  // Twin A-frame support legs and central axle.
  const sideA = 0.155;
  for (const s of [-sideA, sideA]) {
    const hub = wheelPoint(0, 0, s);
    const footL = new T.Vector3(
      WHEEL_X - tx * 0.45 + nx * (s * 1.18),
      0.12,
      WHEEL_Z - tz * 0.45 + nz * (s * 1.18),
    );
    const footR = new T.Vector3(
      WHEEL_X + tx * 0.45 + nx * (s * 1.18),
      0.12,
      WHEEL_Z + tz * 0.45 + nz * (s * 1.18),
    );
    b.rod(footL, hub, 0.042, WHITE);
    b.rod(footR, hub, 0.042, WHITE);
    if (lod === 0) {
      const midL = footL.clone().lerp(hub, 0.44);
      const midR = footR.clone().lerp(hub, 0.44);
      b.rod(midL, midR, 0.022, TRIM);
    }
  }
  b.rod(wheelPoint(0, 0, -0.2), wheelPoint(0, 0, 0.2), 0.072, TRIM);
  if (lod < 2) {
    const cap = wheelPoint(0, 0, 0.205);
    b.add('lamp', cap.x, cap.y, cap.z, 0.085, 0.085, 0.085, WARM_GLOW);
  }

  // Twin circular white rims.
  const rimSegs = lod === 0 ? 20 : lod === 1 ? 14 : 8;
  const rimSides = lod === 2 ? [0] : [-0.095, 0.095];
  const rimThick = lod === 2 ? 0.044 : 0.028;
  for (const side of rimSides) {
    for (let k = 0; k < rimSegs; k++) {
      const a0 = (k / rimSegs) * Math.PI * 2;
      const a1 = ((k + 1) / rimSegs) * Math.PI * 2;
      b.rod(wheelPoint(WHEEL_R, a0, side), wheelPoint(WHEEL_R, a1, side), rimThick, WHITE);
    }
  }

  // The frame, footings and circular rims stay in the scenery cache.
  // Only the spokes and cabins need fresh transforms as the wheel turns.
  if (lod < 2) b.wheel = lod;
  else rotateWheel(b, 2, 0);
}

export function rotateWheel(b: RecipeBuilder, lod: number, time: number): void {
  const phase = 0.13 + time * 0.124;
  const rimSides = lod === 2 ? [0] : [-0.095, 0.095];
  // Slender radial spokes + inner chordal ring.
  const spokeCount = lod === 0 ? 12 : lod === 1 ? 8 : 4;
  for (const side of rimSides) {
    for (let k = 0; k < spokeCount; k++) {
      const a = (k / spokeCount) * Math.PI * 2 + phase;
      strut(
        b,
        wheelPoint(0.04, a, side),
        wheelPoint(WHEEL_R - 0.01, a, side),
        lod === 2 ? 0.024 : 0.014,
        WHITE,
      );
      if (lod === 0) {
        const aNext = ((k + 1) / spokeCount) * Math.PI * 2 + phase;
        strut(b, wheelPoint(0.76, a, side), wheelPoint(0.76, aNext, side), 0.013, TRIM);
      }
    }
  }

  // Suspended colored gondolas (hanging vertically downward).
  if (lod === 2) return;
  const gonCount = lod === 0 ? 12 : 8;
  for (let k = 0; k < gonCount; k++) {
    const a = (k / gonCount) * Math.PI * 2 + phase;
    const p = wheelPoint(WHEEL_R, a, 0);
    const col = GONDOLAS[k % GONDOLAS.length];
    b.box(p.x, p.y, p.z, 0.015, 0.015, 0.19, TRIM, WHEEL_YAW);
    b.box(p.x, p.y - 0.036, p.z, 0.013, 0.062, 0.013, TRIM);
    b.box(p.x, p.y - 0.072, p.z, 0.132, 0.02, 0.132, WHITE, WHEEL_YAW);
    b.box(p.x, p.y - 0.124, p.z, 0.116, 0.088, 0.116, col, WHEEL_YAW);
    if (lod === 0) {
      b.add('light', p.x, p.y - 0.106, p.z, 0.122, 0.032, 0.122, 0xfff0b8, WHEEL_YAW);
      const node = wheelPoint(WHEEL_R, a, 0.112);
      b.add('lamp', node.x, node.y, node.z, 0.034, 0.034, 0.034, WARM_GLOW);
    }
  }
}

function drawCafeAndDetails(b: RecipeBuilder, city: WaterfrontCity, lod: number): void {
  // West promenade garden & seating (x=80..83).
  if (isBacked(city, 80) && isClear(city, 80, 84)) {
    planterBed(b, 79.95, 83.61, 0.46, 0.24, 0, lod);
    planterTree(b, 79.95, 83.61, 0.54, 0x58b447, 0xffa4b8, lod);
    lamppost(b, 80.38, 83.68, 0.1, lod);
  }
  if (isBacked(city, 81) && isClear(city, 81, 84)) {
    bench(b, 80.72, 83.64, -0.05, lod);
  }
  if (isBacked(city, 82) && isClear(city, 82, 84)) {
    lamppost(b, 82.06, 83.95, -0.35, lod);
    planterBed(b, 82.46, 83.74, 0.44, 0.34, -0.1, lod);
    planterTree(b, 82.46, 83.74, 0.48, 0x45a358, 0xffd764, lod);
  }
  if (isBacked(city, 83) && isClear(city, 83, 84)) {
    bench(b, 82.82, 84.28, -0.42, lod);
    lamppost(b, 83.22, 84.42, -0.38, lod);
  }

  // East promenade garden, cafe kiosk & striped parasols (x=85..87).
  if (isBacked(city, 85) && isClear(city, 85, 84)) {
    planterBed(b, 85.22, 83.76, 0.46, 0.36, 0, lod);
    planterTree(b, 85.22, 83.76, 0.54, 0x53ae45, 0xffa6be, lod);
  }
  if (isBacked(city, 85) && isClear(city, 85, 85)) {
    lamppost(b, 85.08, 85.18, -0.35, lod);
    bench(b, 85.36, 85.05, -0.38, lod);
  }

  // Coastal cafe kiosk on (86, 84).
  if (isBacked(city, 86) && isClear(city, 86, 84)) {
    const ka = -0.22;
    const kx = 86.26;
    const kz = 83.98;
    b.box(kx, 0.175, kz, 0.66, 0.27, 0.42, 0xfaf5e6, ka);
    b.box(kx, 0.325, kz, 0.72, 0.036, 0.48, 0x3b4e60, ka);
    b.add('roof', kx, 0.405, kz, 0.68, 0.13, 0.44, 0xe35d3c, ka);
    if (lod < 2) {
      const fx = Math.sin(ka) * 0.21;
      const fz = Math.cos(ka) * 0.21;
      b.add('light', kx + fx, 0.165, kz + fz, 0.44, 0.1, 0.04, 0xffe8a3, ka);
      if (lod === 0) {
        const awRot = new T.Quaternion().setFromEuler(new T.Euler(0.38, ka, 0, 'YXZ'));
        for (let s = -2; s <= 2; s++) {
          const ox = Math.cos(ka) * (s * 0.105) + Math.sin(ka) * 0.26;
          const oz = -Math.sin(ka) * (s * 0.105) + Math.cos(ka) * 0.26;
          b.box(kx + ox, 0.255, kz + oz, 0.098, 0.015, 0.16, s % 2 ? WHITE : 0xe35d3c, 0, awRot);
        }
      }
    }
  }

  // Striped cafe parasols on (86, 85) and (87, 86).
  if (isBacked(city, 86) && isClear(city, 86, 85)) {
    parasolSet(b, 85.68, 84.78, 0xe35d3c, lod);
    parasolSet(b, 86.28, 85.26, 0x258db3, lod);
  }
  if (isBacked(city, 86) && isClear(city, 86, 86)) {
    lamppost(b, 86.05, 85.78, -0.45, lod);
  }
  if (isBacked(city, 87) && isClear(city, 87, 84)) {
    planterBed(b, 87.12, 83.92, 0.48, 0.42, 0, lod);
    planterTree(b, 87.12, 83.92, 0.6, 0x459f50, 0xffd764, lod);
  }
  if (isBacked(city, 87) && isClear(city, 87, 85)) {
    parasolSet(b, 86.88, 85.36, 0xe35d3c, lod);
  }
  if (isBacked(city, 87) && isClear(city, 87, 86)) {
    bench(b, 86.68, 85.9, -0.35, lod);
    lamppost(b, 87.14, 85.96, -0.2, lod);
    planterTree(b, 87.22, 85.62, 0.45, 0x73bc43, 0xffa6be, lod);
  }
}

export function reservesShore(city: WaterfrontCity, x: number, z: number): boolean {
  if (!isAzure(city)) return false;
  if (x < X_MIN || x > X_MAX || z < Z_MIN || z > Z_MAX) return false;
  return isClear(city, x, z) && isBacked(city, x);
}

export function waterfront(
  b: WaterfrontBuilder,
  city: WaterfrontCity,
  x0: number,
  z0: number,
  lod: number,
): void {
  if (!isAzure(city) || x0 !== 80 || z0 !== 80) return;
  ensureShore(city);
  drawBoardwalkAndPromenade(b, city, lod);
  drawMarina(b, city, lod);
  drawObservationWheel(b, city, lod);
  drawCafeAndDetails(b, city, lod);
}
