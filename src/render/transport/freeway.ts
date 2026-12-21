import * as T from 'three';
import { N, clamp, terrainOf } from '../../shared/world.ts';
import { freewayLink, stepInBounds } from '../../shared/roadTopology.ts';
import type { RecipeBuilder } from '../types.ts';
import { bendAt, drawBend } from './curves.ts';
import type { BendGrid } from './curves.ts';
import type { TransportGrid } from './transport.ts';
export { freewayLink };

export interface FreewayLink {
  i: number;
  target: number;
  dir: number;
  along: boolean;
  axis: number;
  tiles: number[];
}

export interface RampInfo {
  link: FreewayLink;
  tileIndex: number;
}

export const ELEVATED_HEIGHT = 0.86;

const GROUND_DECK_TOP = 0.07;
const ASPHALT_THICK = 0.048;
const DECK_THICK = 0.116;

const TAR_FREEWAY = 0x425270;
const WHITE_LINE = 0xfefef2;
const YELLOW_DIVIDER = 0xffc140;
const CONCRETE_DECK = 0xb2bcc2;
const CONCRETE_PIER = 0xaab5bb;
const CONCRETE_ABUT = 0xa2adb7;
const CONCRETE_WALL = 0x9aa4ae;
const CONCRETE_RIB = 0x85909b;
const BARRIER = 0xced4d5;

const AXIS_X = new T.Vector3(1, 0, 0);
const AXIS_Z = new T.Vector3(0, 0, 1);
const DIRS = [1, -1, N, -N];

function rampAt(city: TransportGrid, i: number): RampInfo | null {
  const direct = freewayLink(city, i) as FreewayLink | null;
  if (direct) return { link: direct, tileIndex: 0 };
  if (!city.over || city.over[i] !== 15) return null;
  for (const dir of DIRS) {
    const adj = stepInBounds(i, dir);
    if (adj < 0 || city.over[adj] !== 15) continue;
    const link = freewayLink(city, adj) as FreewayLink | null;
    if (link && link.tiles[1] === i) return { link, tileIndex: 1 };
  }
  return null;
}

function elevatedElbow(city: TransportGrid, i: number): { sx: number; sz: number } | null {
  if (!city || !city.over || !Number.isInteger(i) || i < 0 || i >= N * N) return null;
  if (city.over[i] !== 15 || city.crossing?.[i]) return null;
  const x = i % N;
  const z = Math.floor(i / N);
  const ew: number[] = [];
  const ns: number[] = [];
  if (x < N - 1 && city.over[i + 1] === 15) ew.push(1);
  if (x > 0 && city.over[i - 1] === 15) ew.push(-1);
  if (z < N - 1 && city.over[i + N] === 15) ns.push(1);
  if (z > 0 && city.over[i - N] === 15) ns.push(-1);
  if (ew.length !== 1 || ns.length !== 1) return null;
  return { sx: ew[0], sz: ns[0] };
}

/**
 * Returns the Y height difference (0 to 0.86) of a freeway vehicle relative to
 * the ground freeway deck (`y = 0.07`) at world position `(x, z)` moving along
 * `along` (`true` for E-W, `false` for N-S).
 */
export function freewayHeight(
  city: TransportGrid | null | undefined,
  x: number,
  z: number,
  along?: boolean,
): number {
  if (!city || !city.over || !city.type) return 0;
  const tx = Math.round(x);
  const tz = Math.round(z);
  if (tx < 0 || tx >= N || tz < 0 || tz >= N) return 0;
  const i = tz * N + tx;
  if (city.over[i] !== 15) return 0;

  const ramp = rampAt(city, i);
  if (ramp) {
    const { link, tileIndex } = ramp;
    if (along !== undefined && Boolean(along) !== link.along) return 0;
    const dirSign = link.along ? (link.dir === 1 ? 1 : -1) : link.dir === N ? 1 : -1;
    const center = link.along ? tx : tz;
    const coord = link.along ? x : z;
    const s = clamp(coord - center, -0.5, 0.5);
    const u = clamp((tileIndex + 0.5 - dirSign * s) / link.tiles.length, 0, 1);
    return ELEVATED_HEIGHT * u;
  }

  const hasEW = (tx > 0 && city.over[i - 1] === 15) || (tx < N - 1 && city.over[i + 1] === 15);
  const hasNS = (tz > 0 && city.over[i - N] === 15) || (tz < N - 1 && city.over[i + N] === 15);
  if (hasEW && hasNS) return ELEVATED_HEIGHT;
  const elevAlong = hasEW || !hasNS;
  if (along !== undefined && Boolean(along) !== elevAlong) return 0;
  return ELEVATED_HEIGHT;
}

function addLocal(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  shape: string,
  a: number,
  y: number,
  o: number,
  lenA: number,
  h: number,
  lenO: number,
  color: number,
  rot: T.Quaternion | null = null,
): void {
  if (along) b.add(shape, x + a, y, z + o, lenA, h, lenO, color, 0, rot);
  else b.add(shape, x + o, y, z + a, lenO, h, lenA, color, 0, rot);
}

function slopeQuat(along: boolean, theta: number): T.Quaternion | null {
  if (theta === 0) return null;
  return along
    ? new T.Quaternion().setFromAxisAngle(AXIS_Z, theta)
    : new T.Quaternion().setFromAxisAngle(AXIS_X, -theta);
}

function emitSpan(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  shape: string,
  a0: number,
  a1: number,
  ySurf0: number,
  ySurf1: number,
  yOff: number,
  o: number,
  thick: number,
  width: number,
  color: number,
  extend = 0.018,
): void {
  const da = a1 - a0;
  const dy = ySurf1 - ySurf0;
  const slopeLen = Math.hypot(da, dy);
  const cos = da / slopeLen;
  const sin = dy / slopeLen;
  const aMid = (a0 + a1) * 0.5 - sin * yOff;
  const yMid = (ySurf0 + ySurf1) * 0.5 + cos * yOff;
  const rot = slopeQuat(along, dy === 0 ? 0 : Math.atan2(dy, da));
  addLocal(
    b,
    x,
    z,
    along,
    shape,
    aMid,
    yMid,
    o,
    slopeLen + (dy === 0 ? 0 : extend),
    thick,
    width,
    color,
    rot,
  );
}

function emitPatch(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  shape: string,
  a: number,
  a0: number,
  a1: number,
  ySurf0: number,
  ySurf1: number,
  yOff: number,
  o: number,
  len: number,
  thick: number,
  width: number,
  color: number,
): void {
  const da = a1 - a0;
  const dy = ySurf1 - ySurf0;
  const slopeLen = Math.hypot(da, dy);
  const cos = da / slopeLen;
  const sin = dy / slopeLen;
  const t = (a - a0) / da;
  const ySurf = ySurf0 + dy * t;
  const rot = slopeQuat(along, dy === 0 ? 0 : Math.atan2(dy, da));
  addLocal(
    b,
    x,
    z,
    along,
    shape,
    a - sin * yOff,
    ySurf + cos * yOff,
    o,
    len,
    thick,
    width,
    color,
    rot,
  );
}

function emitWedge(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  aMid: number,
  yBase: number,
  spanLen: number,
  height: number,
  width: number,
  highPlus: boolean,
  color: number,
): void {
  if (height <= 0.002) return;
  const angle = along ? (highPlus ? -Math.PI / 2 : Math.PI / 2) : highPlus ? Math.PI : 0;
  const wx = along ? x + aMid : x;
  const wz = along ? z : z + aMid;
  b.add('wedge', wx, yBase + height * 0.5, wz, width, height, spanLen, color, angle);
}

function emitEmbankment(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  a0: number,
  a1: number,
  ySurf0: number,
  ySurf1: number,
  lod: number,
): void {
  const yBase = -0.01;
  const h0 = Math.max(0, ySurf0 - 0.08 - yBase);
  const h1 = Math.max(0, ySurf1 - 0.08 - yBase);
  const span = a1 - a0;
  const aMid = (a0 + a1) * 0.5;
  const wallW = 0.86;
  const hBase = Math.min(h0, h1);
  if (hBase > 0.004) {
    addLocal(
      b,
      x,
      z,
      along,
      'box',
      aMid,
      yBase + hBase * 0.5,
      0,
      span,
      hBase,
      wallW,
      CONCRETE_WALL,
    );
  }
  const dh = Math.abs(h1 - h0);
  if (dh > 0.004) {
    emitWedge(b, x, z, along, aMid, yBase + hBase, span, dh, wallW, h1 > h0, CONCRETE_WALL);
  }
  if (lod === 0) {
    for (const pa of [a0 + span * 0.25, a0 + span * 0.75]) {
      const t = (pa - a0) / span;
      const hp = h0 + (h1 - h0) * t;
      if (hp > 0.08) {
        addLocal(
          b,
          x,
          z,
          along,
          'box',
          pa,
          yBase + hp * 0.5,
          0,
          0.055,
          hp,
          wallW + 0.028,
          CONCRETE_RIB,
        );
      }
    }
  }
}

function emitRampPiers(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  a: number,
  deckTop: number,
  lod: number,
): void {
  const baseY = -0.28;
  const pierTop = deckTop - 0.04;
  const h = pierTop - baseY;
  if (h <= 0.05) return;
  for (const side of [-1, 1]) {
    addLocal(
      b,
      x,
      z,
      along,
      'box',
      a,
      baseY + h * 0.5,
      side * 0.395,
      0.117,
      h,
      0.088,
      CONCRETE_PIER,
    );
  }
  if (lod < 2) {
    addLocal(b, x, z, along, 'box', a, pierTop - 0.04, 0, 0.11, 0.07, 0.9, CONCRETE_RIB);
  }
}

function emitRampGeometry(
  b: RecipeBuilder,
  x: number,
  z: number,
  ramp: RampInfo,
  lod: number,
): void {
  const { link, tileIndex } = ramp;
  const { along, tiles } = link;
  const lenTiles = tiles.length;
  const dirSign = along ? (link.dir === 1 ? 1 : -1) : link.dir === N ? 1 : -1;

  const hAt = (a: number): number => ELEVATED_HEIGHT * ((tileIndex + 0.5 - dirSign * a) / lenTiles);
  const hMinus = hAt(-0.5);
  const hPlus = hAt(0.5);
  const ySurf0 = GROUND_DECK_TOP + hMinus;
  const ySurf1 = GROUND_DECK_TOP + hPlus;

  emitSpan(
    b,
    x,
    z,
    along,
    'asphalt',
    -0.5,
    0.5,
    ySurf0,
    ySurf1,
    -ASPHALT_THICK * 0.5,
    0,
    ASPHALT_THICK,
    0.94,
    TAR_FREEWAY,
  );
  emitSpan(
    b,
    x,
    z,
    along,
    'box',
    -0.5,
    0.5,
    ySurf0,
    ySurf1,
    -0.087,
    0,
    DECK_THICK,
    0.96,
    CONCRETE_DECK,
  );

  if (lenTiles === 1) {
    const lowEnd = dirSign * 0.5;
    const highEnd = -dirSign * 0.5;
    const midY = (ySurf0 + ySurf1) * 0.5;
    const eA0 = Math.min(lowEnd, 0);
    const eA1 = Math.max(lowEnd, 0);
    const eY0 = dirSign === 1 ? midY : ySurf0;
    const eY1 = dirSign === 1 ? ySurf1 : midY;
    emitEmbankment(b, x, z, along, eA0, eA1, eY0, eY1, lod);
    const abutH = midY - 0.07;
    if (abutH > 0.05) {
      addLocal(b, x, z, along, 'box', 0, -0.01 + abutH * 0.5, 0, 0.11, abutH, 0.92, CONCRETE_ABUT);
    }
    const pA = highEnd * 0.68;
    const pTop = ySurf0 + (ySurf1 - ySurf0) * (pA + 0.5);
    emitRampPiers(b, x, z, along, pA, pTop, lod);
  } else if (tileIndex === 0) {
    emitEmbankment(b, x, z, along, -0.5, 0.5, ySurf0, ySurf1, lod);
    const highA = -dirSign * 0.445;
    const highY = ySurf0 + (ySurf1 - ySurf0) * (highA + 0.5);
    const abutH = highY - 0.07;
    if (abutH > 0.05) {
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        highA,
        -0.01 + abutH * 0.5,
        0,
        0.11,
        abutH,
        0.94,
        CONCRETE_ABUT,
      );
    }
  } else {
    emitRampPiers(b, x, z, along, 0, (ySurf0 + ySurf1) * 0.5, lod);
    const highA = -dirSign * 0.36;
    const highY = ySurf0 + (ySurf1 - ySurf0) * (highA + 0.5);
    emitRampPiers(b, x, z, along, highA, highY, lod);
  }

  if (lod === 2) return;

  for (const side of [-1, 1]) {
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.5,
      0.5,
      ySurf0,
      ySurf1,
      0.042,
      side * 0.454,
      0.086,
      0.043,
      BARRIER,
      0.012,
    );
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.5,
      0.5,
      ySurf0,
      ySurf1,
      0.004,
      side * 0.407,
      0.007,
      0.014,
      WHITE_LINE,
      0.006,
    );
    for (let k = -1; k <= 1; k++) {
      emitPatch(
        b,
        x,
        z,
        along,
        'box',
        k * 0.333,
        -0.5,
        0.5,
        ySurf0,
        ySurf1,
        0.004,
        side * 0.213,
        0.163,
        0.008,
        0.018,
        WHITE_LINE,
      );
    }
  }
  emitSpan(
    b,
    x,
    z,
    along,
    'box',
    -0.5,
    0.5,
    ySurf0,
    ySurf1,
    0.012,
    0,
    0.027,
    0.045,
    YELLOW_DIVIDER,
    0.006,
  );
}

function emitElbowSupport(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  sx: number,
  sz: number,
  segs: number,
  lod: number,
): void {
  if (!terrainOf(city).water(x, z)) {
    const rings = lod < 2 ? 4 : 2;
    const rIn = 0.02;
    const rOut = 0.98;
    const dPhi = (Math.PI * 0.5) / segs;
    const tanHalf = Math.tan(dPhi * 0.5);
    for (let ring = 0; ring < rings; ring++) {
      const ra = rIn + (ring / rings) * (rOut - rIn);
      const rb = rIn + ((ring + 1) / rings) * (rOut - rIn);
      const rm = (ra + rb) * 0.5;
      const rw = rb - ra;
      const len = 2 * (rm + rw * 0.3) * tanHalf;
      for (let k = 0; k < segs; k++) {
        const phi = (k + 0.5) * dPhi;
        const s = Math.sin(phi);
        const c = Math.cos(phi);
        const px = x + (0.5 - rm * s) * sx;
        const pz = z + (0.5 - rm * c) * sz;
        const angle = Math.atan2(-s * sz, -c * sx);
        const yBias = -((k & 1) * 0.00025 + (ring & 1) * 0.00012);
        b.add('box', px, -0.017 + yBias, pz, len, DECK_THICK, rw, CONCRETE_DECK, angle);
      }
    }
  }
  const phi = Math.PI * 0.25;
  const s = Math.sin(phi);
  const c = Math.cos(phi);
  const angle = Math.atan2(-s * sz, -c * sx);
  for (const edge of [-0.395, 0.395]) {
    const r = 0.5 - edge;
    const px = x + (0.5 - r * s) * sx;
    const pz = z + (0.5 - r * c) * sz;
    b.add('box', px, 0.315 - ELEVATED_HEIGHT, pz, 0.117, 1.19, 0.088, CONCRETE_PIER, angle);
  }
}

function emitElevatedElbow(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  elbow: { sx: number; sz: number },
  lod: number,
): boolean {
  const typeProxy: Record<number, number> = {
    [i]: 14,
    [i + 1]: x < N - 1 && city.over?.[i + 1] === 15 ? 14 : 0,
    [i - 1]: x > 0 && city.over?.[i - 1] === 15 ? 14 : 0,
    [i + N]: z < N - 1 && city.over?.[i + N] === 15 ? 14 : 0,
    [i - N]: z > 0 && city.over?.[i - N] === 15 ? 14 : 0,
  };
  const proxyCity: BendGrid = {
    type: typeProxy,
    crossing: null,
    dir: null,
    terrain: city.terrain,
    terrainId: city.terrainId,
  };
  if (!bendAt(proxyCity, i, false)) return false;

  const segs = lod === 0 ? 18 : lod === 1 ? 10 : 6;
  const prevLift = b.lift || 0;
  b.lift = prevLift + ELEVATED_HEIGHT;
  try {
    emitElbowSupport(b, city, x, z, elbow.sx, elbow.sz, segs, lod);
    drawBend(b, proxyCity, x, z, i, false, lod);
  } finally {
    b.lift = prevLift;
  }
  return true;
}

/**
 * Emits tapered sloping ramp geometry or 90-degree elevated elbow geometry
 * on `city.over[i] === 15` tiles. Returns `true` if normal `infrastructure(..., 15)`
 * should be skipped, `false` otherwise.
 */
export function freewayRamp(
  b: RecipeBuilder | null | undefined,
  city: TransportGrid | null | undefined,
  x: number,
  z: number,
  i: number,
  lod = 0,
): boolean {
  if (!b || !city || !city.over || !city.type || !Number.isInteger(i) || i < 0 || i >= N * N) {
    return false;
  }
  if (city.over[i] !== 15) return false;

  const ramp = rampAt(city, i);
  if (ramp) {
    emitRampGeometry(b, x, z, ramp, lod);
    return true;
  }

  const elbow = elevatedElbow(city, i);
  if (elbow) {
    return emitElevatedElbow(b, city, x, z, i, elbow, lod);
  }

  return false;
}
