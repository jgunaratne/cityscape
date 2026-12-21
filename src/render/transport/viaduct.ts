import * as T from 'three';
import { N, clamp, terrainOf } from '../../shared/world.ts';
import type { RecipeBuilder } from '../types.ts';
import { isStreet, isRail, railAt } from './transport.ts';
import type { TransportGrid } from './transport.ts';

interface SurfaceBelow {
  onWater: boolean;
  surfType: number;
  surfCross: number;
  roadEW: boolean;
  roadNS: boolean;
  railEW: boolean;
  railNS: boolean;
  wideRoad: boolean;
  hasRoad: boolean;
  hasRail: boolean;
  baseY: number;
}

interface TrackDeckOpts {
  skipNegO?: boolean;
  skipPosO?: boolean;
  yBias?: number;
}

export const VIADUCT_HEIGHT = 0.82;
const SURFACE_RAIL_TOP = 0.108;

const CONCRETE_DECK = 0xb6bfc4;
const CONCRETE_PIER = 0xaab5bb;
const CONCRETE_CAP = 0x9aa4ae;
const STEEL_DARK = 0x455365;
const STEEL_MID = 0x5c6d82;
const IVORY = 0xf4efe2;
const RED_ORANGE = 0xe85028;
const BALLAST = 0x978d7b;
const TIE = 0x584331;
const RAIL = 0xdfdacc;
const SWITCH_RAIL = 0xe7e0cc;
const CANOPY_GLASS = 0x8ce3ed;
const WARM_LIGHT = 0xfff0b8;

const AXIS_X = new T.Vector3(1, 0, 0);
const AXIS_Z = new T.Vector3(0, 0, 1);

const isViaduct = (v: number): boolean => v === 46 || v === 18 || v === 62;
const MAGLEV_BEAM = 0xe6edf2;
const MAGLEV_EDGE = 0xcad6e0;
const MAGLEV_STATOR = 0x3b4d61;
const MAGLEV_GLOW = 0x00e5ff;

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
  angle = 0,
  rot: T.Quaternion | null = null,
): void {
  if (along) b.add(shape, x + a, y, z + o, lenA, h, lenO, color, angle, rot);
  else b.add(shape, x + o, y, z + a, lenO, h, lenA, color, angle, rot);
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
  extend = 0.008,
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
    0,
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
    0,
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

function surfaceBelow(city: TransportGrid, x: number, z: number, i: number): SurfaceBelow {
  const onWater = terrainOf(city).water(x, z);
  const surfType = city.type ? city.type[i] : 0;
  const surfCross = city.crossing ? city.crossing[i] : 0;
  let roadEW = false;
  let roadNS = false;
  let railEW = false;
  let railNS = false;

  if (surfCross === 1) {
    railEW = true;
    roadNS = true;
  } else if (surfCross === 2) {
    railNS = true;
    roadEW = true;
  } else if (isStreet(surfType)) {
    if (surfType === 12) {
      if ((city.dir?.[i] || 0) % 2 === 0) roadEW = true;
      else roadNS = true;
    } else {
      const ew = (x > 0 && isStreet(city.type[i - 1])) || (x < N - 1 && isStreet(city.type[i + 1]));
      const ns = (z > 0 && isStreet(city.type[i - N])) || (z < N - 1 && isStreet(city.type[i + N]));
      if (!ew && !ns) roadEW = true;
      else {
        roadEW = ew;
        roadNS = ns;
      }
    }
  } else if (isRail(surfType)) {
    const ew =
      (x > 0 && railAt(city, i - 1) && city.crossing?.[i - 1] !== 2) ||
      (x < N - 1 && railAt(city, i + 1) && city.crossing?.[i + 1] !== 2);
    const ns =
      (z > 0 && railAt(city, i - N) && city.crossing?.[i - N] !== 1) ||
      (z < N - 1 && railAt(city, i + N) && city.crossing?.[i + N] !== 1);
    if (!ew && !ns) railEW = true;
    else {
      railEW = ew;
      railNS = ns;
    }
  }

  const wideRoad = surfType === 12 || surfType === 13 || surfType === 14;
  return {
    onWater,
    surfType,
    surfCross,
    roadEW,
    roadNS,
    railEW,
    railNS,
    wideRoad,
    hasRoad: roadEW || roadNS,
    hasRail: railEW || railNS,
    baseY: onWater ? -0.35 : -0.02,
  };
}

function isClearSpot(
  surf: SurfaceBelow,
  lx: number,
  lz: number,
  halfW = 0.045,
  halfD = 0.045,
): boolean {
  if (Math.abs(lx) + halfW > 0.49 || Math.abs(lz) + halfD > 0.49) return false;
  const roadHalf = surf.wideRoad ? 0.43 : 0.295;
  const railHalf = 0.315;
  if (surf.roadEW && Math.abs(lz) - halfD < roadHalf) return false;
  if (surf.railEW && Math.abs(lz) - halfD < railHalf) return false;
  if (surf.roadNS && Math.abs(lx) - halfW < roadHalf) return false;
  if (surf.railNS && Math.abs(lx) - halfW < railHalf) return false;
  return true;
}

function emitColumn(
  b: RecipeBuilder,
  wx: number,
  wz: number,
  baseY: number,
  topY: number,
  size: number,
  lod: number,
  useSteel = false,
): void {
  const h = topY - baseY;
  if (h <= 0.05) return;
  const plinthTop = baseY < -0.1 ? 0.08 : 0.14;
  const plinthH = Math.max(0, Math.min(h * 0.4, plinthTop - baseY));
  if (plinthH > 0.04) {
    const pw = Math.min(0.14, size + 0.032);
    b.add('box', wx, baseY + plinthH * 0.5, wz, pw, plinthH, pw, CONCRETE_PIER);
    if (lod === 0) {
      b.add('box', wx, baseY + plinthH - 0.015, wz, pw + 0.01, 0.028, pw + 0.01, IVORY);
    }
  }
  const shaftBase = baseY + plinthH;
  const shaftH = topY - shaftBase;
  if (shaftH > 0.02) {
    b.add(
      'box',
      wx,
      shaftBase + shaftH * 0.5,
      wz,
      size,
      shaftH,
      size,
      useSteel ? STEEL_DARK : CONCRETE_PIER,
    );
  }
}

function emitPortalBent(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  a: number,
  surf: SurfaceBelow,
  capTop: number,
  lod: number,
): boolean {
  const offsets = surf.hasRoad || surf.hasRail ? [0.44, 0.42, 0.36] : [0.34, 0.41];
  const colSize = surf.wideRoad ? 0.068 : 0.084;
  const half = colSize * 0.5;

  for (const oCol of offsets) {
    const lxA = along ? a : -oCol;
    const lzA = along ? -oCol : a;
    const lxB = along ? a : oCol;
    const lzB = along ? oCol : a;
    if (isClearSpot(surf, lxA, lzA, half, half) && isClearSpot(surf, lxB, lzB, half, half)) {
      const capH = 0.072;
      const colTop = capTop - capH + 0.01;
      const useSteel = surf.hasRoad || surf.hasRail;
      emitColumn(b, x + lxA, z + lzA, surf.baseY, colTop, colSize, lod, useSteel);
      emitColumn(b, x + lxB, z + lzB, surf.baseY, colTop, colSize, lod, useSteel);
      const capW = Math.min(0.95, 2 * oCol + colSize + 0.02);
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        a,
        capTop - capH * 0.5,
        0,
        0.115,
        capH,
        capW,
        useSteel ? STEEL_DARK : CONCRETE_CAP,
      );
      if (lod < 2) {
        addLocal(
          b,
          x,
          z,
          along,
          'box',
          a,
          capTop - capH * 0.5,
          0,
          0.125,
          0.026,
          Math.min(0.54, capW * 0.62),
          RED_ORANGE,
        );
      }
      if (lod === 0) {
        addLocal(
          b,
          x,
          z,
          along,
          'box',
          a,
          capTop - capH + 0.01,
          0,
          0.12,
          0.018,
          capW + 0.01,
          IVORY,
        );
      }
      return true;
    }
  }
  return false;
}

function hasNeighborSupport(city: TransportGrid, j: number, along: boolean): boolean {
  if (j < 0 || j >= N * N || !city.viaduct || !isViaduct(city.viaduct[j])) return false;
  if (city.railRamps && city.railRamps[j]) return false;
  const jx = j % N;
  const jz = Math.floor(j / N);
  const s = surfaceBelow(city, jx, jz, j);
  return along ? !(s.roadNS || s.railNS) : !(s.roadEW || s.railEW);
}

function emitStraightPiers(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  along: boolean,
  surf: SurfaceBelow,
  capTop: number,
  lod: number,
): void {
  const perpBlocked = along ? surf.roadNS || surf.railNS : surf.roadEW || surf.railEW;
  if (!perpBlocked) {
    emitPortalBent(b, x, z, along, 0, surf, capTop, lod);
    return;
  }
  const step = along ? 1 : N;
  const supNeg = hasNeighborSupport(city, i - step, along);
  const supPos = hasNeighborSupport(city, i + step, along);
  if (supNeg && supPos) return;

  for (const [edgeA, supported] of [
    [-0.41, supNeg],
    [0.41, supPos],
  ] as const) {
    if (!supported) emitPortalBent(b, x, z, along, edgeA, surf, capTop, lod);
  }
}

function emitTrackDeck(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  a0: number,
  a1: number,
  yOff: number,
  lod: number,
  opts: TrackDeckOpts = {},
): void {
  const len = a1 - a0;
  const aMid = (a0 + a1) * 0.5;
  const { skipNegO = false, skipPosO = false, yBias = 0 } = opts;
  const ySurf = SURFACE_RAIL_TOP + yOff + yBias;

  addLocal(b, x, z, along, 'box', aMid, ySurf - 0.122, 0, len, 0.072, 0.78, CONCRETE_DECK);

  for (const side of [-1, 1]) {
    addLocal(b, x, z, along, 'box', aMid, ySurf - 0.203, side * 0.3, len, 0.098, 0.062, STEEL_DARK);
    if (lod === 0) {
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        aMid,
        ySurf - 0.203,
        side * 0.334,
        len,
        0.024,
        0.012,
        RED_ORANGE,
      );
    }
  }

  if (lod === 0) {
    const ribs = len > 0.7 ? [-0.34, 0, 0.34] : [aMid];
    for (const ra of ribs) {
      if (ra < a0 + 0.04 || ra > a1 - 0.04) continue;
      addLocal(b, x, z, along, 'box', ra, ySurf - 0.186, 0, 0.044, 0.062, 0.56, STEEL_MID);
      for (const side of [-1, 1]) {
        addLocal(
          b,
          x,
          z,
          along,
          'box',
          ra,
          ySurf - 0.203,
          side * 0.336,
          0.032,
          0.094,
          0.024,
          STEEL_MID,
        );
      }
    }
  }

  for (const [side, skipSide] of [
    [-1, skipNegO],
    [1, skipPosO],
  ] as const) {
    if (skipSide) continue;
    addLocal(b, x, z, along, 'box', aMid, ySurf - 0.073, side * 0.372, len, 0.052, 0.064, IVORY);
    addLocal(
      b,
      x,
      z,
      along,
      'box',
      aMid,
      ySurf - 0.094,
      side * 0.408,
      len,
      0.054,
      0.032,
      RED_ORANGE,
    );
    if (lod === 0) {
      addLocal(b, x, z, along, 'box', aMid, ySurf - 0.054, side * 0.408, len, 0.02, 0.038, IVORY);
      const posts = len > 0.7 ? [-0.34, 0, 0.34] : [aMid];
      for (const pa of posts) {
        if (pa < a0 + 0.04 || pa > a1 - 0.04) continue;
        addLocal(
          b,
          x,
          z,
          along,
          'box',
          pa,
          ySurf - 0.074,
          side * 0.412,
          0.034,
          0.062,
          0.042,
          STEEL_DARK,
        );
      }
    }
  }

  addLocal(b, x, z, along, 'box', aMid, ySurf - 0.072, 0, len, 0.058, 0.58, BALLAST);
  if (lod < 2) {
    for (let k = -2; k <= 2; k++) {
      const ta = k * 0.2;
      if (ta < a0 + 0.04 || ta > a1 - 0.04) continue;
      addLocal(b, x, z, along, 'box', ta, ySurf - 0.036, 0, 0.085, 0.021, 0.5, TIE);
    }
  }
  for (const side of [-1, 1]) {
    addLocal(b, x, z, along, 'box', aMid, ySurf - 0.019, side * 0.155, len, 0.038, 0.039, RAIL);
  }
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

function drawCurvedElbow(
  b: RecipeBuilder,
  x: number,
  z: number,
  sx: number,
  sz: number,
  surf: SurfaceBelow,
  lod: number,
  maglev = false,
): void {
  const segs = maglev ? (lod === 0 ? 14 : lod === 1 ? 8 : 5) : lod === 0 ? 10 : lod === 1 ? 6 : 4;
  const ySurf = SURFACE_RAIL_TOP + VIADUCT_HEIGHT;
  const rings = lod < 2 ? 3 : 2;

  if (maglev) {
    // Smooth curved elevated Maglev guideway with glowing cyan induction strips.
    emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.14, 0.14, 0, 0.72, MAGLEV_BEAM, rings);
    emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.055, 0.036, 0, 0.2, MAGLEV_STATOR, 1);
    emitArcStrip(b, x, z, sx, sz, segs, 'light', ySurf - 0.032, 0.016, 0, 0.085, MAGLEV_GLOW, 1);
    for (const side of [-1, 1]) {
      emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.045, 0.085, side * 0.34, 0.06, MAGLEV_EDGE, 1);
      if (lod < 2) {
        emitArcStrip(b, x, z, sx, sz, segs, 'light', ySurf - 0.025, 0.018, side * 0.305, 0.024, MAGLEV_GLOW, 1);
      }
    }
    const { px, pz } = arcPoint(x, z, sx, sz, 0.5, Math.PI * 0.25);
    const pierTop = ySurf - 0.21;
    const pierBot = surf.baseY - (surf.onWater ? 0.35 : 0.05);
    const pierH = Math.max(0.1, pierTop - pierBot);
    b.add('cylinder', px, pierBot + pierH * 0.5, pz, 0.22, pierH, 0.22, CONCRETE_PIER);
    b.add('cylinder', px, pierTop - 0.04, pz, 0.36, 0.08, 0.36, MAGLEV_EDGE);
    return;
  }

  emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.122, 0.072, 0, 0.78, CONCRETE_DECK, rings);

  for (const side of [-1, 1]) {
    emitArcStrip(
      b,
      x,
      z,
      sx,
      sz,
      segs,
      'box',
      ySurf - 0.203,
      0.098,
      side * 0.3,
      0.062,
      STEEL_DARK,
      1,
    );
    emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.073, 0.052, side * 0.372, 0.064, IVORY, 1);
    emitArcStrip(
      b,
      x,
      z,
      sx,
      sz,
      segs,
      'box',
      ySurf - 0.094,
      0.054,
      side * 0.408,
      0.032,
      RED_ORANGE,
      1,
    );
    if (lod === 0) {
      emitArcStrip(
        b,
        x,
        z,
        sx,
        sz,
        segs,
        'box',
        ySurf - 0.203,
        0.024,
        side * 0.334,
        0.012,
        RED_ORANGE,
        1,
      );
      emitArcStrip(
        b,
        x,
        z,
        sx,
        sz,
        segs,
        'box',
        ySurf - 0.054,
        0.02,
        side * 0.408,
        0.038,
        IVORY,
        1,
      );
    }
  }

  emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.072, 0.058, 0, 0.58, BALLAST, rings);
  if (lod < 2) {
    for (let k = 0; k < 4; k++) {
      const phi = ((k + 0.5) / 4) * Math.PI * 0.5;
      const { px, pz, angle } = arcPoint(x, z, sx, sz, 0.5, phi);
      b.add('box', px, ySurf - 0.036, pz, 0.085, 0.021, 0.5, TIE, angle);
    }
  }
  for (const side of [-1, 1]) {
    emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.019, 0.038, side * 0.155, 0.039, RAIL, 1);
  }

  const capTop = ySurf - 0.252;
  const capH = 0.072;
  const colTop = capTop - capH + 0.01;
  const useSteel = surf.hasRoad || surf.hasRail;
  const colSize = surf.wideRoad ? 0.068 : 0.084;
  const half = colSize * 0.5;

  for (const phi of [Math.PI * 0.25, Math.PI * 0.14, Math.PI * 0.36]) {
    const pIn = arcPoint(x, z, sx, sz, 0.18, phi);
    const pOut = arcPoint(x, z, sx, sz, 0.84, phi);
    if (
      isClearSpot(surf, pIn.px - x, pIn.pz - z, half, half) &&
      isClearSpot(surf, pOut.px - x, pOut.pz - z, half, half)
    ) {
      emitColumn(b, pIn.px, pIn.pz, surf.baseY, colTop, colSize, lod, useSteel);
      emitColumn(b, pOut.px, pOut.pz, surf.baseY, colTop, colSize, lod, useSteel);
      const pMid = arcPoint(x, z, sx, sz, 0.51, phi);
      b.add(
        'box',
        pMid.px,
        capTop - capH * 0.5,
        pMid.pz,
        0.115,
        capH,
        0.74,
        useSteel ? STEEL_DARK : CONCRETE_CAP,
        pMid.angle,
      );
      if (lod < 2) {
        b.add(
          'box',
          pMid.px,
          capTop - capH * 0.5,
          pMid.pz,
          0.125,
          0.026,
          0.42,
          RED_ORANGE,
          pMid.angle,
        );
      }
      break;
    }
  }
}

function drawSwitchRails(
  b: RecipeBuilder,
  x: number,
  z: number,
  sx: number,
  sz: number,
  ySurf: number,
  lod: number,
): void {
  const segs = lod === 0 ? 6 : 4;
  for (const side of [-0.155, 0.155]) {
    let prev: { x: number; z: number } | null = null;
    for (let k = 0; k <= segs; k++) {
      const phi = (k / segs) * Math.PI * 0.5;
      const { px, pz } = arcPoint(x, z, sx, sz, 0.5 - side, phi);
      if (prev) {
        const dx = px - prev.x;
        const dz = pz - prev.z;
        b.add(
          'box',
          (px + prev.x) * 0.5,
          ySurf - 0.009,
          (pz + prev.z) * 0.5,
          Math.hypot(dx, dz) + 0.01,
          0.018,
          0.028,
          SWITCH_RAIL,
          Math.atan2(-dz, dx),
        );
      }
      prev = { x: px, z: pz };
    }
  }
}

function emitCornerFillet(
  b: RecipeBuilder,
  x: number,
  z: number,
  sx: number,
  sz: number,
  ySurf: number,
  lod: number,
): void {
  const segs = lod === 0 ? 8 : lod === 1 ? 5 : 3;
  emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.122, 0.072, 0.16, 0.44, CONCRETE_DECK, 2);
  emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.073, 0.052, 0.372, 0.064, IVORY, 1);
  emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.094, 0.054, 0.408, 0.032, RED_ORANGE, 1);
  emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.203, 0.098, 0.3, 0.062, STEEL_DARK, 1);
  if (lod === 0) {
    emitArcStrip(b, x, z, sx, sz, segs, 'box', ySurf - 0.054, 0.02, 0.408, 0.038, IVORY, 1);
  }
}

function drawJunctionViaduct(
  b: RecipeBuilder,
  x: number,
  z: number,
  connE: boolean,
  connW: boolean,
  connS: boolean,
  connN: boolean,
  surf: SurfaceBelow,
  lod: number,
): void {
  const ySurf = SURFACE_RAIL_TOP + VIADUCT_HEIGHT;
  const ewFull = connE && connW;
  const nsFull = connN && connS;
  const isFourWay = ewFull && nsFull;

  if (isFourWay) {
    emitTrackDeck(b, x, z, true, -0.5, 0.5, VIADUCT_HEIGHT, lod, {
      skipNegO: true,
      skipPosO: true,
    });
    emitTrackDeck(b, x, z, false, -0.5, 0.5, VIADUCT_HEIGHT, lod, {
      skipNegO: true,
      skipPosO: true,
      yBias: -0.0005,
    });
  } else if (ewFull) {
    const bSign = connS ? 1 : -1;
    emitTrackDeck(b, x, z, true, -0.5, 0.5, VIADUCT_HEIGHT, lod, {
      skipNegO: bSign < 0,
      skipPosO: bSign > 0,
    });
    emitTrackDeck(
      b,
      x,
      z,
      false,
      bSign > 0 ? 0.04 : -0.5,
      bSign > 0 ? 0.5 : -0.04,
      VIADUCT_HEIGHT,
      lod,
      { skipNegO: true, skipPosO: true, yBias: -0.0005 },
    );
  } else {
    const bSign = connE ? 1 : -1;
    emitTrackDeck(b, x, z, false, -0.5, 0.5, VIADUCT_HEIGHT, lod, {
      skipNegO: bSign < 0,
      skipPosO: bSign > 0,
    });
    emitTrackDeck(
      b,
      x,
      z,
      true,
      bSign > 0 ? 0.04 : -0.5,
      bSign > 0 ? 0.5 : -0.04,
      VIADUCT_HEIGHT,
      lod,
      { skipNegO: true, skipPosO: true, yBias: -0.0005 },
    );
  }

  const corners: [number, number][] = [];
  if (connE && connS) corners.push([1, 1]);
  if (connW && connS) corners.push([-1, 1]);
  if (connE && connN) corners.push([1, -1]);
  if (connW && connN) corners.push([-1, -1]);

  for (const [sx, sz] of corners) {
    emitCornerFillet(b, x, z, sx, sz, ySurf, lod);
    drawSwitchRails(b, x, z, sx, sz, ySurf, lod);
  }

  if (lod === 0 && corners.length > 0) {
    const [sx, sz] = corners[0];
    b.add('box', x + sx * 0.27, ySurf - 0.028, z + sz * 0.27, 0.068, 0.046, 0.068, RED_ORANGE);
    b.add('box', x + sx * 0.27, ySurf + 0.002, z + sz * 0.27, 0.044, 0.016, 0.044, IVORY);
  }

  const capTop = ySurf - 0.252;
  const capH = 0.072;
  const colTop = capTop - capH + 0.01;
  const useSteel = surf.hasRoad || surf.hasRail;
  const colSize = surf.wideRoad ? 0.068 : 0.084;
  const half = colSize * 0.5;
  const off = surf.wideRoad ? 0.44 : 0.37;
  const placed: [number, number][] = [];

  for (const [cx, cz] of [
    [-off, -off],
    [off, -off],
    [-off, off],
    [off, off],
  ]) {
    if (isClearSpot(surf, cx, cz, half, half)) {
      emitColumn(b, x + cx, z + cz, surf.baseY, colTop, colSize, lod, useSteel);
      placed.push([cx, cz]);
    }
  }
  if (placed.length >= 2) {
    b.add(
      'box',
      x,
      capTop - capH * 0.5,
      z,
      off * 2 + 0.06,
      capH,
      0.11,
      useSteel ? STEEL_DARK : CONCRETE_CAP,
    );
    b.add(
      'box',
      x,
      capTop - capH * 0.5,
      z,
      0.11,
      capH,
      off * 2 + 0.06,
      useSteel ? STEEL_DARK : CONCRETE_CAP,
    );
  }
}

function drawRamp(
  b: RecipeBuilder,
  x: number,
  z: number,
  ramp: number,
  surf: SurfaceBelow,
  lod: number,
): void {
  const along = Math.abs(ramp) === 1;
  const dirSign = ramp > 0 ? 1 : -1;
  const yMinus = SURFACE_RAIL_TOP + VIADUCT_HEIGHT * (0.5 + dirSign * 0.5);
  const yPlus = SURFACE_RAIL_TOP + VIADUCT_HEIGHT * (0.5 - dirSign * 0.5);

  emitSpan(b, x, z, along, 'box', -0.5, 0.5, yMinus, yPlus, -0.122, 0, 0.072, 0.78, CONCRETE_DECK);
  emitSpan(b, x, z, along, 'box', -0.5, 0.5, yMinus, yPlus, -0.072, 0, 0.058, 0.58, BALLAST);

  if (lod < 2) {
    for (let k = -2; k <= 2; k++) {
      emitPatch(
        b,
        x,
        z,
        along,
        'box',
        k * 0.2,
        -0.5,
        0.5,
        yMinus,
        yPlus,
        -0.036,
        0,
        0.085,
        0.021,
        0.5,
        TIE,
      );
    }
  }

  for (const side of [-1, 1]) {
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.5,
      0.5,
      yMinus,
      yPlus,
      -0.019,
      side * 0.155,
      0.038,
      0.039,
      RAIL,
    );
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.5,
      0.5,
      yMinus,
      yPlus,
      -0.073,
      side * 0.372,
      0.052,
      0.064,
      IVORY,
    );
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.5,
      0.5,
      yMinus,
      yPlus,
      -0.094,
      side * 0.408,
      0.054,
      0.032,
      RED_ORANGE,
    );
    if (lod === 0) {
      emitSpan(
        b,
        x,
        z,
        along,
        'box',
        -0.5,
        0.5,
        yMinus,
        yPlus,
        -0.054,
        side * 0.408,
        0.02,
        0.038,
        IVORY,
      );
    }
  }

  const highA0 = dirSign > 0 ? -0.5 : 0;
  const highA1 = dirSign > 0 ? 0 : 0.5;
  const highY0 = dirSign > 0 ? yMinus : (yMinus + yPlus) * 0.5;
  const highY1 = dirSign > 0 ? (yMinus + yPlus) * 0.5 : yPlus;
  for (const side of [-1, 1]) {
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      highA0,
      highA1,
      highY0,
      highY1,
      -0.203,
      side * 0.3,
      0.098,
      0.062,
      STEEL_DARK,
    );
  }

  const highEdgeA = -dirSign * 0.35;
  const highEdgeY = yMinus + (yPlus - yMinus) * (highEdgeA + 0.5);
  emitPortalBent(b, x, z, along, highEdgeA, surf, highEdgeY - 0.252, lod);

  if (surf.onWater) {
    const midY = (yMinus + yPlus) * 0.5;
    emitPortalBent(b, x, z, along, 0, surf, midY - 0.16, lod);
  } else {
    const lowA0 = dirSign > 0 ? 0 : -0.46;
    const lowA1 = dirSign > 0 ? 0.46 : 0;
    const lowMid = (lowA0 + lowA1) * 0.5;
    const midH = Math.max(0.02, (yMinus + yPlus) * 0.5 - 0.14);
    emitWedge(b, x, z, along, lowMid, -0.01, 0.46, midH, 0.74, dirSign < 0, CONCRETE_PIER);
    addLocal(b, x, z, along, 'box', 0, -0.01 + midH * 0.5, 0, 0.09, midH, 0.76, CONCRETE_CAP);
  }
}

function drawStationStairs(
  b: RecipeBuilder,
  x: number,
  z: number,
  along: boolean,
  surf: SurfaceBelow,
  ySurf: number,
  lod: number,
): void {
  const perpBlocked = along ? surf.roadNS || surf.railNS : surf.roadEW || surf.railEW;
  if (surf.onWater || (perpBlocked && surf.wideRoad)) return;

  if (perpBlocked) {
    for (const sa of [-0.41, 0.41]) {
      for (const so of [-0.41, 0.41]) {
        const lx = along ? sa : so;
        const lz = along ? so : sa;
        if (!isClearSpot(surf, lx, lz, 0.055, 0.055)) continue;
        b.add('box', x + lx, 0.44, z + lz, 0.11, 0.88, 0.11, IVORY);
        b.add('box', x + lx, 0.84, z + lz, 0.12, 0.08, 0.12, RED_ORANGE);
        if (lod < 2) {
          b.add('box', x + lx, 0.46, z + lz, 0.05, 0.56, 0.114, CANOPY_GLASS);
        }
      }
    }
    return;
  }

  const oStair = surf.wideRoad ? 0.445 : 0.425;
  const wStair = surf.wideRoad ? 0.075 : 0.105;
  const yGround = 0.025;
  const yTop = ySurf - 0.03;

  for (const side of [-1, 1]) {
    const o = side * oStair;
    addLocal(b, x, z, along, 'box', -0.38, 0.02, o, 0.16, 0.04, wStair + 0.015, IVORY);
    addLocal(b, x, z, along, 'box', 0.38, ySurf - 0.07, o, 0.15, 0.1, wStair + 0.01, IVORY);

    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.34,
      0.34,
      yGround,
      yTop,
      -0.02,
      o,
      0.045,
      wStair,
      STEEL_DARK,
    );
    emitSpan(
      b,
      x,
      z,
      along,
      'box',
      -0.34,
      0.34,
      yGround,
      yTop,
      0.085,
      o + side * (wStair * 0.42),
      0.018,
      0.018,
      RED_ORANGE,
    );

    if (lod < 2) {
      const steps = lod === 0 ? 7 : 4;
      for (let k = 0; k < steps; k++) {
        const t = (k + 0.5) / steps;
        const sa = -0.32 + t * 0.64;
        const sy = yGround + t * (yTop - yGround) + 0.012;
        addLocal(b, x, z, along, 'box', sa, sy, o, 0.095, 0.026, wStair - 0.01, IVORY);
      }
    }

    if (lod === 0) {
      const lx = along ? 0 : o;
      const lz = along ? o : 0;
      if (isClearSpot(surf, lx, lz, 0.025, 0.025)) {
        const midY = (yGround + yTop) * 0.5 - 0.02;
        const postH = midY - surf.baseY;
        if (postH > 0.05) {
          addLocal(
            b,
            x,
            z,
            along,
            'box',
            0,
            surf.baseY + postH * 0.5,
            o,
            0.04,
            postH,
            0.04,
            STEEL_DARK,
          );
        }
      }
    }
  }
}

function drawStation(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  along: boolean,
  surf: SurfaceBelow,
  lod: number,
): void {
  const ySurf = SURFACE_RAIL_TOP + VIADUCT_HEIGHT;
  emitTrackDeck(b, x, z, along, -0.5, 0.5, VIADUCT_HEIGHT, lod, {
    skipNegO: true,
    skipPosO: true,
  });

  for (const side of [-1, 1]) {
    addLocal(b, x, z, along, 'box', 0, ySurf - 0.04, side * 0.355, 0.96, 0.145, 0.23, IVORY);
    addLocal(b, x, z, along, 'box', 0, ySurf - 0.165, side * 0.37, 0.94, 0.075, 0.14, STEEL_DARK);
    addLocal(b, x, z, along, 'box', 0, ySurf + 0.036, side * 0.256, 0.96, 0.012, 0.032, RED_ORANGE);
    if (lod < 2) {
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        0,
        ySurf - 0.055,
        side * 0.468,
        0.96,
        0.09,
        0.022,
        RED_ORANGE,
      );
    }
    if (lod === 0) {
      addLocal(b, x, z, along, 'box', 0, ySurf + 0.08, side * 0.455, 0.94, 0.018, 0.024, IVORY);
    }
    for (const j of [-0.36, 0.36]) {
      addLocal(b, x, z, along, 'box', j, ySurf + 0.26, side * 0.44, 0.044, 0.48, 0.044, STEEL_DARK);
    }
  }

  addLocal(b, x, z, along, 'box', 0, ySurf + 0.515, 0, 0.94, 0.048, 0.96, IVORY);
  for (const side of [-1, 1]) {
    addLocal(b, x, z, along, 'box', 0, ySurf + 0.515, side * 0.468, 0.95, 0.068, 0.034, RED_ORANGE);
  }
  if (lod < 2) {
    for (const end of [-0.46, 0.46]) {
      addLocal(b, x, z, along, 'box', end, ySurf + 0.515, 0, 0.034, 0.068, 0.94, RED_ORANGE);
    }
    addLocal(b, x, z, along, 'box', 0, ySurf + 0.602, 0, 0.82, 0.022, 0.08, RED_ORANGE);
  }
  addLocal(b, x, z, along, 'box', 0, ySurf + 0.565, 0, 0.8, 0.062, 0.4, CANOPY_GLASS);

  if (lod === 0) {
    for (const j of [-0.36, 0, 0.36]) {
      addLocal(b, x, z, along, 'box', j, ySurf + 0.48, 0, 0.036, 0.042, 0.9, STEEL_MID);
    }
    for (const side of [-1, 1]) {
      addLocal(
        b,
        x,
        z,
        along,
        'box',
        0,
        ySurf + 0.26,
        side * 0.468,
        0.28,
        0.085,
        0.024,
        RED_ORANGE,
      );
      addLocal(b, x, z, along, 'box', 0, ySurf + 0.26, side * 0.471, 0.22, 0.05, 0.026, IVORY);
      for (const j of [-0.24, 0.24]) {
        addLocal(
          b,
          x,
          z,
          along,
          'light',
          j,
          ySurf + 0.482,
          side * 0.32,
          0.09,
          0.018,
          0.055,
          WARM_LIGHT,
        );
      }
    }
  }

  emitStraightPiers(b, city, x, z, i, along, surf, ySurf - 0.252, lod);
  drawStationStairs(b, x, z, along, surf, ySurf, lod);
}

/**
 * Returns the vertical Y offset (0 to 0.82) above ordinary surface rail top
 * (0.108) for an elevated viaduct tile `i` at fractional world coordinates `(x, z)`.
 */
export function viaductHeight(
  city: TransportGrid | null | undefined,
  x: number,
  z: number,
  i?: number,
): number {
  if (!city || !city.viaduct) return 0;
  let id = i;
  if (typeof id !== 'number' || !Number.isInteger(id)) {
    const tx = Math.round(x);
    const tz = Math.round(z);
    if (tx < 0 || tx >= N || tz < 0 || tz >= N) return 0;
    id = tz * N + tx;
  } else if (id < 0 || id >= N * N) {
    return 0;
  }

  if (!isViaduct(city.viaduct[id])) return 0;
  const ramp = city.railRamps ? city.railRamps[id] : 0;
  if (!ramp) return VIADUCT_HEIGHT;

  if (ramp === 1 || ramp === -1 || ramp === N || ramp === -N) {
    const tx = id % N;
    const tz = Math.floor(id / N);
    const along = Math.abs(ramp) === 1;
    const dirSign = ramp > 0 ? 1 : -1;
    const s = clamp(along ? x - tx : z - tz, -0.5, 0.5);
    return VIADUCT_HEIGHT * clamp(0.5 - dirSign * s, 0, 1);
  }

  return VIADUCT_HEIGHT;
}

/**
 * Draws elevated railway viaduct track (`city.viaduct[i] === 46`) or station
 * (`city.viaduct[i] === 18`) onto Recipe `b` at tile `(x, z)` / index `i`.
 */
export function drawViaduct(
  b: RecipeBuilder | null | undefined,
  city: TransportGrid | null | undefined,
  x: number,
  z: number,
  i: number,
  lod = 0,
): void {
  if (!b || !city || !city.viaduct || !Number.isInteger(i) || i < 0 || i >= N * N) return;
  const v = city.viaduct[i];
  if (!isViaduct(v)) return;

  const surf = surfaceBelow(city, x, z, i);
  const ramp = city.railRamps ? city.railRamps[i] : 0;
  if (ramp === 1 || ramp === -1 || ramp === N || ramp === -N) {
    drawRamp(b, x, z, ramp, surf, lod);
    return;
  }

  const connE = x < N - 1 && isViaduct(city.viaduct[i + 1]);
  const connW = x > 0 && isViaduct(city.viaduct[i - 1]);
  const connS = z < N - 1 && isViaduct(city.viaduct[i + N]);
  const connN = z > 0 && isViaduct(city.viaduct[i - N]);

  if (v === 18) {
    const along = connE || connW || !(connN || connS);
    drawStation(b, city, x, z, i, along, surf, lod);
    return;
  }

  const isMaglev = v === 62;
  const deg = (connE ? 1 : 0) + (connW ? 1 : 0) + (connS ? 1 : 0) + (connN ? 1 : 0);
  if (deg === 2 && connE !== connW && connS !== connN) {
    drawCurvedElbow(b, x, z, connE ? 1 : -1, connS ? 1 : -1, surf, lod, isMaglev);
    return;
  }

  if (deg >= 3) {
    drawJunctionViaduct(b, x, z, connE, connW, connS, connN, surf, lod);
    if (isMaglev && lod < 2) {
      const ySurf = SURFACE_RAIL_TOP + VIADUCT_HEIGHT;
      if (connE || connW) b.add('light', x, ySurf + 0.015, z, 0.96, 0.016, 0.085, MAGLEV_GLOW);
      if (connN || connS) b.add('light', x, ySurf + 0.015, z, 0.085, 0.016, 0.96, MAGLEV_GLOW);
    }
    return;
  }

  const along = connE || connW || !(connN || connS);
  const ySurf = SURFACE_RAIL_TOP + VIADUCT_HEIGHT;
  if (isMaglev) {
    // Sleek elevated Maglev concrete monorail/U-guideway with glowing cyan induction strips.
    addLocal(b, x, z, along, 'box', 0, ySurf - 0.14, 0, 1.0, 0.14, 0.72, MAGLEV_BEAM);
    addLocal(b, x, z, along, 'box', 0, ySurf - 0.055, 0, 1.0, 0.036, 0.2, MAGLEV_STATOR);
    addLocal(b, x, z, along, 'light', 0, ySurf - 0.032, 0, 0.98, 0.016, 0.085, MAGLEV_GLOW);
    for (const side of [-1, 1]) {
      addLocal(b, x, z, along, 'box', 0, ySurf - 0.045, side * 0.34, 1.0, 0.085, 0.06, MAGLEV_EDGE);
      if (lod < 2) {
        addLocal(b, x, z, along, 'light', 0, ySurf - 0.025, side * 0.305, 0.96, 0.018, 0.024, MAGLEV_GLOW);
      }
    }
    emitStraightPiers(b, city, x, z, i, along, surf, ySurf - 0.21, lod);
    return;
  }
  emitTrackDeck(b, x, z, along, -0.5, 0.5, VIADUCT_HEIGHT, lod);

  if (deg === 1 && lod < 2) {
    const dir = connE || connS ? -1 : 1;
    addLocal(b, x, z, along, 'box', dir * 0.43, ySurf - 0.04, 0, 0.06, 0.08, 0.54, RED_ORANGE);
    addLocal(b, x, z, along, 'box', dir * 0.43, ySurf + 0.01, 0, 0.04, 0.025, 0.42, IVORY);
  }

  emitStraightPiers(b, city, x, z, i, along, surf, ySurf - 0.252, lod);
}
