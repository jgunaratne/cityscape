import { clamp } from '../../shared/util.ts';
import * as T from 'three';
import type { RecipeBuilder } from '../types.ts';

const _v0 = new T.Vector3();
const _v1 = new T.Vector3();
const _dir = new T.Vector3();
const _xAxis = new T.Vector3();
const _zAxis = new T.Vector3();
const _ref = new T.Vector3();
const _mat = new T.Matrix4();
const _quat = new T.Quaternion();
const _up = new T.Vector3(0, 1, 0);

function localBox(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  a: number,
  y: number,
  o: number,
  lenA: number,
  h: number,
  lenO: number,
  color: number,
  shape = 'box',
): void {
  if (lenA <= 1e-4 || h <= 1e-4 || lenO <= 1e-4) return;
  if (ew) b.add(shape, x + a, y, z + o, lenA, h, lenO, color);
  else b.add(shape, x + o, y, z + a, lenO, h, lenA, color);
}

function localRod(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  a0: number,
  y0: number,
  o0: number,
  a1: number,
  y1: number,
  o1: number,
  diameter: number,
  color: number,
): void {
  _v0.set(ew ? x + a0 : x + o0, y0, ew ? z + o0 : z + a0);
  _v1.set(ew ? x + a1 : x + o1, y1, ew ? z + o1 : z + a1);
  if (_v0.distanceToSquared(_v1) <= 1e-8) return;
  b.rod(_v0, _v1, diameter, color);
}

function localStrut(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  a0: number,
  y0: number,
  o0: number,
  a1: number,
  y1: number,
  o1: number,
  thickA: number,
  thickO: number,
  color: number,
): void {
  const wx0 = ew ? x + a0 : x + o0;
  const wz0 = ew ? z + o0 : z + a0;
  const wx1 = ew ? x + a1 : x + o1;
  const wz1 = ew ? z + o1 : z + a1;
  _dir.set(wx1 - wx0, y1 - y0, wz1 - wz0);
  const len = _dir.length();
  if (len <= 1e-4) return;
  _dir.divideScalar(len);

  // Align box local Z with the transverse axis when possible to avoid twist.
  if (ew) _ref.set(0, 0, 1);
  else _ref.set(1, 0, 0);
  if (Math.abs(_dir.dot(_ref)) > 0.92) _ref.copy(_up);

  _xAxis.crossVectors(_dir, _ref).normalize();
  _zAxis.crossVectors(_xAxis, _dir).normalize();
  _mat.makeBasis(_xAxis, _dir, _zAxis);
  _quat.setFromRotationMatrix(_mat);

  b.add(
    'box',
    (wx0 + wx1) * 0.5,
    (y0 + y1) * 0.5,
    (wz0 + wz1) * 0.5,
    thickA,
    len,
    thickO,
    color,
    0,
    _quat,
  );
}

// Clips a 3D line segment in continuous span coordinates (s in [0..length])
// to the current tile [start, start + 1], returning local a in [-0.5, 0.5].
function emitClippedSegment(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  s0: number,
  y0: number,
  o0: number,
  s1: number,
  y1: number,
  o1: number,
  thickA: number,
  thickO: number,
  color: number,
  asRod = false,
): void {
  const minS = Math.min(s0, s1);
  const maxS = Math.max(s0, s1);
  if (maxS <= start + 1e-5 || minS >= start + 1 - 1e-5) return;

  const ds = s1 - s0;
  let t0 = 0;
  let t1 = 1;
  if (Math.abs(ds) > 1e-6) {
    const ta = (start - s0) / ds;
    const tb = (start + 1 - s0) / ds;
    t0 = clamp(Math.min(ta, tb), 0, 1);
    t1 = clamp(Math.max(ta, tb), 0, 1);
  }
  if (t1 - t0 <= 1e-4) return;

  const cs0 = s0 + ds * t0 - (start + 0.5);
  const cy0 = y0 + (y1 - y0) * t0;
  const co0 = o0 + (o1 - o0) * t0;
  const cs1 = s0 + ds * t1 - (start + 0.5);
  const cy1 = y0 + (y1 - y0) * t1;
  const co1 = o0 + (o1 - o0) * t1;

  if (asRod) localRod(b, x, z, ew, cs0, cy0, co0, cs1, cy1, co1, thickA, color);
  else localStrut(b, x, z, ew, cs0, cy0, co0, cs1, cy1, co1, thickA, thickO, color);
}

function clippedBoxA(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  aCenter: number,
  fullLenA: number,
  y: number,
  h: number,
  o: number,
  lenO: number,
  color: number,
  shape = 'box',
): void {
  const a0 = Math.max(-0.5, aCenter - fullLenA * 0.5);
  const a1 = Math.min(0.5, aCenter + fullLenA * 0.5);
  const lenA = a1 - a0;
  if (lenA <= 1e-4) return;
  localBox(b, x, z, ew, (a0 + a1) * 0.5, y, o, lenA, h, lenO, color, shape);
}

// Style 1: Beam — low architectural neutral railings, end pilasters, sparse streetlamps.
function drawBeam(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  length: number,
  edge: number,
  deck: number,
  lod: number,
): void {
  const STONE = 0xdad5c6;
  const STONE_DARK = 0xaab4bf;
  const SLATE = 0x4b5c70;
  const TRIM = 0x7b8c9d;
  const LAMP_WARM = 0xffe49e;

  if (lod === 2) {
    for (const side of [-1, 1]) {
      const o = side * edge;
      localBox(b, x, z, ew, 0, deck + 0.032, o, 1, 0.064, 0.036, STONE);
    }
    return;
  }

  for (const side of [-1, 1]) {
    const o = side * edge;
    // Low stone curb + coping + dark slate top rail
    localBox(b, x, z, ew, 0, deck + 0.02, o, 1, 0.04, 0.042, STONE);
    localBox(b, x, z, ew, 0, deck + 0.082, o, 1, 0.017, 0.022, SLATE);
    if (lod === 0) {
      localBox(b, x, z, ew, 0, deck - 0.022, o, 1, 0.044, 0.032, STONE_DARK);
      localBox(b, x, z, ew, 0, deck + 0.056, o, 1, 0.01, 0.013, TRIM);
      for (const a of [-0.375, -0.125, 0.125, 0.375]) {
        localBox(b, x, z, ew, a, deck + 0.045, o, 0.02, 0.078, 0.022, SLATE);
      }
    } else {
      for (const a of [-0.25, 0.25]) {
        localBox(b, x, z, ew, a, deck + 0.045, o, 0.022, 0.078, 0.022, SLATE);
      }
    }

    // End entrance pilasters at start and end of span
    if (start === 0) {
      localBox(b, x, z, ew, -0.455, deck + 0.058, o, 0.065, 0.122, 0.065, STONE);
      localBox(b, x, z, ew, -0.455, deck + 0.126, o, 0.075, 0.018, 0.075, SLATE);
    }
    if (start === length - 1) {
      localBox(b, x, z, ew, 0.455, deck + 0.058, o, 0.065, 0.122, 0.065, STONE);
      localBox(b, x, z, ew, 0.455, deck + 0.126, o, 0.075, 0.018, 0.075, SLATE);
    }
  }

  // Sparse cantilevered bridge lamps (1 per 2 tiles, alternating sides)
  if (start % 2 === 0) {
    const side = (start >> 1) % 2 === 0 ? 1 : -1;
    const o = side * edge;
    localBox(b, x, z, ew, 0, deck + 0.19, o, 0.022, 0.32, 0.022, SLATE);
    localBox(b, x, z, ew, 0, deck + 0.345, o - side * 0.036, 0.02, 0.018, 0.082, SLATE);
    localBox(
      b,
      x,
      z,
      ew,
      0,
      deck + 0.332,
      o - side * 0.062,
      0.038,
      0.032,
      0.038,
      LAMP_WARM,
      'lamp',
    );
  }
}

// Style 2: Golden Gate — twin red-orange stepped towers with crossbars, swooping cables & hangers.
function drawGoldenGate(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  length: number,
  edge: number,
  deck: number,
  lod: number,
): void {
  const RED = 0xe34c2f;
  const RED_BRIGHT = 0xf26744;
  const RED_DARK = 0x9c3426;
  const PLINTH = 0xbac4c5;
  const PLINTH_CAP = 0xd8d3b9;
  const BEACON = 0xff5942;
  const NECKLACE = 0xff922d;

  const isSingleTile = length === 1;
  const sideTiles = Math.floor((length - 1) / 4);
  const sL = isSingleTile ? 0.16 : sideTiles + 0.5;
  const sR = isSingleTile ? 0.84 : length - 1 - sideTiles + 0.5;
  const mainSpan = sR - sL;
  const towerH = Math.min(3.45, 0.82 + 0.34 * mainSpan);
  const yTop = deck + towerH;
  const ySag = deck + 0.16;
  const yEnd = deck + 0.08;

  const cableY = (s: number): number => {
    if (s <= sL) {
      const v = clamp(s / sL, 0, 1);
      return yEnd + (yTop - yEnd) * (0.25 * v + 0.75 * v * v);
    }
    if (s >= sR) {
      const v = clamp((length - s) / (length - sR), 0, 1);
      return yEnd + (yTop - yEnd) * (0.25 * v + 0.75 * v * v);
    }
    const u = (s - (sL + sR) * 0.5) / (mainSpan * 0.5);
    return ySag + (yTop - ySag) * u * u;
  };

  // Edge stiffening girder & curb
  for (const side of [-1, 1]) {
    const o = side * edge;
    localBox(b, x, z, ew, 0, deck + 0.055, o, 1, 0.1, 0.044, RED);
    if (lod === 0) {
      localBox(b, x, z, ew, 0, deck + 0.01, o, 1, 0.022, 0.052, RED_DARK);
      localBox(b, x, z, ew, 0, deck + 0.112, o, 1, 0.016, 0.032, RED_BRIGHT);
    }
  }

  // Towers belonging to this tile
  const towerLocalAs: number[] = [];
  if (isSingleTile) {
    towerLocalAs.push(-0.34, 0.34);
  } else {
    if (start === sideTiles) towerLocalAs.push(0);
    if (start === length - 1 - sideTiles && start !== sideTiles) towerLocalAs.push(0);
  }

  const legA = isSingleTile ? 0.088 : clamp(0.11 + 0.008 * mainSpan, 0.11, 0.175);
  const legO = clamp(0.068 + 0.004 * mainSpan, 0.068, 0.1);

  for (const aT of towerLocalAs) {
    for (const side of [-1, 1]) {
      const o = side * edge;
      // Concrete tower base collar
      localBox(b, x, z, ew, aT, deck + 0.045, o, legA * 1.4, 0.17, legO * 1.45, PLINTH);
      if (lod === 0) {
        localBox(b, x, z, ew, aT, deck + 0.135, o, legA * 1.46, 0.022, legO * 1.5, PLINTH_CAP);
      }

      if (lod === 2) {
        localBox(b, x, z, ew, aT, deck + towerH * 0.5, o, legA * 0.9, towerH, legO * 0.9, RED);
      } else {
        // Three stepped Art-Deco tiers
        const h1 = towerH * 0.44;
        const h2 = towerH * 0.34;
        const h3 = towerH * 0.22;
        localBox(b, x, z, ew, aT, deck + h1 * 0.5, o, legA, h1, legO, RED);
        localBox(b, x, z, ew, aT, deck + h1 + h2 * 0.5, o, legA * 0.82, h2, legO * 0.86, RED);
        localBox(b, x, z, ew, aT, deck + h1 + h2 + h3 * 0.5, o, legA * 0.66, h3, legO * 0.72, RED);
        // Saddle cap & aviation beacon
        localBox(b, x, z, ew, aT, yTop + 0.015, o, legA * 0.78, 0.036, legO * 0.84, RED_BRIGHT);
        localBox(b, x, z, ew, aT, yTop + 0.056, o, 0.05, 0.052, 0.05, BEACON, 'lamp');

        if (lod === 0) {
          // Outer fluted pilaster spine
          localBox(
            b,
            x,
            z,
            ew,
            aT,
            deck + towerH * 0.5,
            o + side * (legO * 0.44),
            legA * 0.34,
            towerH * 0.94,
            0.022,
            RED_BRIGHT,
          );
        }
      }
    }

    // Crossbars between tower legs (all >= deck + 0.58 to clear trains)
    const barMinY = deck + 0.6;
    const barMaxY = yTop - 0.07;
    const spanY = Math.max(0.05, barMaxY - barMinY);
    const barCount = lod === 2 ? 1 : clamp(Math.floor(spanY / 0.52) + 1, 1, 4);
    const spanW = 2 * edge + legO * 0.35;

    for (let k = 0; k < barCount; k++) {
      const yBar = barCount === 1 ? barMaxY : barMinY + (spanY * k) / (barCount - 1);
      const barH = isSingleTile ? 0.058 : 0.078;
      localBox(b, x, z, ew, aT, yBar, 0, legA * 0.68, barH, spanW, RED);
      if (lod === 0) {
        localBox(b, x, z, ew, aT, yBar, 0, legA * 0.74, barH * 0.38, spanW * 0.96, RED_DARK);
      }
    }
  }

  // Main suspension cables (even subdivisions guarantee alignment at seams and tower saddles)
  const segs = lod === 0 ? 6 : lod === 1 ? 4 : 2;
  const cableDiam = clamp(0.036 + 0.0018 * length, 0.036, 0.055);
  const sampleAs: number[] = [];
  if (isSingleTile) {
    // Include exact tower saddle positions (-0.34, +0.34) on length 1
    const base = lod === 0 ? [-0.5, -0.34, -0.17, 0, 0.17, 0.34, 0.5] : [-0.5, -0.34, 0, 0.34, 0.5];
    for (const a of base) sampleAs.push(a);
  } else {
    for (let j = 0; j <= segs; j++) sampleAs.push(-0.5 + j / segs);
  }

  for (const side of [-1, 1]) {
    const o = side * edge;
    for (let j = 0; j < sampleAs.length - 1; j++) {
      const a0 = sampleAs[j];
      const a1 = sampleAs[j + 1];
      const y0 = cableY(start + 0.5 + a0);
      const y1 = cableY(start + 0.5 + a1);
      if (lod <= 1) localRod(b, x, z, ew, a0, y0, o, a1, y1, o, cableDiam, RED);
      else localStrut(b, x, z, ew, a0, y0, o, a1, y1, o, cableDiam, cableDiam, RED);
    }

    // Vertical hangers (strictly interior to tile, never on seams)
    if (lod < 2) {
      const hangers =
        lod === 0
          ? isSingleTile
            ? [-0.17, 0, 0.17]
            : [-0.375, -0.125, 0.125, 0.375]
          : isSingleTile
            ? [0]
            : [-0.25, 0.25];
      for (const a of hangers) {
        const s = start + 0.5 + a;
        if (Math.abs(s - sL) < 0.11 || Math.abs(s - sR) < 0.11) continue;
        const cy = cableY(s);
        const bot = deck + 0.095;
        const hLen = cy - bot;
        if (hLen > 0.05) {
          localBox(b, x, z, ew, a, bot + hLen * 0.5, o, 0.017, hLen, 0.017, RED_DARK);
        }
      }
    }
  }

  // Sparse golden-orange necklace lights on cable at close range
  if (lod === 0) {
    const sMid = start + 0.5;
    if (Math.abs(sMid - sL) > 0.2 && Math.abs(sMid - sR) > 0.2) {
      const cy = cableY(sMid);
      if (cy > deck + 0.22) {
        for (const side of [-1, 1]) {
          localBox(b, x, z, ew, 0, cy + 0.028, side * edge, 0.04, 0.04, 0.04, NECKLACE, 'lamp');
        }
      }
    }
  }
}

// Style 3: Cable-Stayed — sleek ivory A-frame/inverted-Y pylons with fan of diagonal stays.
function drawCableStayed(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  length: number,
  edge: number,
  deck: number,
  lod: number,
): void {
  const IVORY = 0xf4efe2;
  const IVORY_SHADOW = 0xd8d1c2;
  const TEAL = 0x248ea6;
  const CABLE = 0xdfe7ee;
  const PLINTH = 0xbac4c5;
  const LAMP_ICE = 0xdaf7ff;

  const singlePylon = length <= 5;
  const sideTiles = Math.floor((length - 1) / 4);
  const pylons = singlePylon ? [length * 0.5] : [sideTiles + 0.5, length - 1 - sideTiles + 0.5];
  const maxReach = singlePylon
    ? length * 0.5
    : Math.max(sideTiles + 0.5, (pylons[1] - pylons[0]) * 0.5);
  const towerH = clamp(1.24 + 0.34 * maxReach, 1.38, 3.15);
  const yJoin = deck + Math.max(0.72, towerH * 0.52);
  const yCross = deck + Math.max(0.62, towerH * 0.36);
  const yTop = deck + towerH;
  const yAnchorMin = Math.max(deck + 0.96, deck + towerH * 0.64);
  const yAnchorMax = Math.max(yAnchorMin + 0.18, deck + towerH * 0.94);

  // Sleek aerodynamic ivory parapet & teal accent rail
  for (const side of [-1, 1]) {
    const o = side * edge;
    localBox(b, x, z, ew, 0, deck + 0.038, o, 1, 0.074, 0.038, IVORY);
    if (lod < 2) {
      localBox(b, x, z, ew, 0, deck + 0.082, o, 1, 0.015, 0.022, TEAL);
    }
    if (lod === 0) {
      localBox(b, x, z, ew, 0, deck - 0.015, o, 1, 0.034, 0.03, IVORY_SHADOW);
    }
  }

  // Draw pylons (supporting both tile-centered pylons and even-length seam-split central pylons)
  const legO = clamp(0.064 + 0.005 * maxReach, 0.064, 0.095);
  const fullLenA = clamp(0.104 + 0.008 * maxReach, 0.104, 0.17);

  for (const sP of pylons) {
    const rel = sP - start; // 0..1 when inside/on border of current tile
    if (rel < -0.01 || rel > 1.01) continue;

    const aP = rel - 0.5;
    const sliceStart = clamp(aP - fullLenA * 0.5, -0.5, 0.5);
    const sliceEnd = clamp(aP + fullLenA * 0.5, -0.5, 0.5);
    const sliceLen = sliceEnd - sliceStart;
    if (sliceLen <= 1e-4) continue;
    const aSlice = (sliceStart + sliceEnd) * 0.5;
    const isPrimaryHalf = rel > 0.05; // for seam-split pylon, only one tile emits the center lamp

    for (const side of [-1, 1]) {
      const oBase = side * edge;
      const oKnee = side * edge * 0.88;
      const oCrown = side * 0.044;

      // Base pedestal collar
      clippedBoxA(b, x, z, ew, aP, fullLenA * 1.12, deck + 0.04, 0.14, oBase, legO * 1.38, PLINTH);

      // Lower leg + inward-sloping A-frame leg
      localStrut(
        b,
        x,
        z,
        ew,
        aSlice,
        deck + 0.02,
        oBase,
        aSlice,
        yCross,
        oKnee,
        sliceLen,
        legO,
        IVORY,
      );
      localStrut(
        b,
        x,
        z,
        ew,
        aSlice,
        yCross - 0.01,
        oKnee,
        aSlice,
        yJoin + 0.02,
        oCrown,
        sliceLen,
        legO * 0.88,
        IVORY,
      );
      // Upper vertical spire mast
      const spireH = yTop - yJoin;
      clippedBoxA(
        b,
        x,
        z,
        ew,
        aP,
        fullLenA * 0.88,
        yJoin + spireH * 0.5,
        spireH,
        oCrown,
        legO * 0.72,
        IVORY,
      );

      // Teal architectural saddle stripe on upper spire
      clippedBoxA(
        b,
        x,
        z,
        ew,
        aP,
        fullLenA * 0.9,
        (yAnchorMin + yAnchorMax) * 0.5,
        (yAnchorMax - yAnchorMin) * 0.85,
        oCrown,
        legO * 0.78,
        TEAL,
      );
    }

    // High crossbar under A-frame convergence (>= deck + 0.62)
    clippedBoxA(
      b,
      x,
      z,
      ew,
      aP,
      fullLenA * 0.8,
      yCross,
      0.068,
      0,
      2 * edge * 0.88 + legO * 0.4,
      IVORY,
    );
    if (lod === 0) {
      clippedBoxA(b, x, z, ew, aP, fullLenA * 0.84, yCross, 0.024, 0, 2 * edge * 0.84, TEAL);
    }

    // Spire crown finial & beacon
    clippedBoxA(b, x, z, ew, aP, fullLenA * 0.65, yTop + 0.02, 0.055, 0, 0.095, TEAL);
    if (lod < 2 && isPrimaryHalf) {
      localBox(b, x, z, ew, aSlice, yTop + 0.065, 0, 0.048, 0.05, 0.048, LAMP_ICE, 'lamp');
    }
  }

  // Fan of diagonal stay cables from every pylon, clipped to current tile [-0.5, 0.5]
  const stayThick = lod === 0 ? 0.017 : 0.019;
  const asRod = lod === 0;
  for (let pIdx = 0; pIdx < pylons.length; pIdx++) {
    const sP = pylons[pIdx];
    const leftBound = pIdx === 0 ? 0.08 : (pylons[pIdx - 1] + sP) * 0.5 + 0.08;
    const rightBound =
      pIdx === pylons.length - 1 ? length - 0.08 : (sP + pylons[pIdx + 1]) * 0.5 - 0.08;

    for (const dirSign of [-1, 1]) {
      const bound = dirSign < 0 ? leftBound : rightBound;
      const reach = Math.abs(bound - sP);
      if (reach < 0.25) continue;
      const count = clamp(Math.round(reach * 2.1), 3, 6);
      const minOff = Math.min(0.26, reach * 0.45);

      for (let k = 0; k < count; k++) {
        const f = count === 1 ? 1 : k / (count - 1);
        const sDeck = sP + dirSign * (minOff + (reach - minOff) * f);
        const yPylonAnchor = yAnchorMin + (yAnchorMax - yAnchorMin) * f;

        for (const side of [-1, 1]) {
          emitClippedSegment(
            b,
            x,
            z,
            ew,
            start,
            sP,
            yPylonAnchor,
            side * 0.044,
            sDeck,
            deck + 0.078,
            side * edge,
            stayThick,
            stayThick,
            CABLE,
            asRod,
          );

          // Anchor collar on deck when anchor lies in this tile
          if (lod === 0 && sDeck >= start && sDeck < start + 1) {
            localBox(
              b,
              x,
              z,
              ew,
              sDeck - start - 0.5,
              deck + 0.088,
              side * edge,
              0.032,
              0.036,
              0.034,
              TEAL,
            );
          }
        }
      }
    }
  }
}

// Style 4: Arch — green-blue parabolic through arch with double-chord web & hangers.
function drawArch(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  length: number,
  edge: number,
  deck: number,
  lod: number,
): void {
  const TEAL_DARK = 0x1a7f8a;
  const TEAL_MID = 0x269ea8;
  const CYAN = 0x45c3c6;
  const STEEL_SLATE = 0x355061;
  const HANGER = 0x9cd2d6;
  const STONE = 0xc9c4b5;
  const LAMP_CYAN = 0xcffbff;

  const s0 = length === 1 ? 0.05 : 0.08;
  const s1 = length - s0;
  const span = s1 - s0;
  const sMid = (s0 + s1) * 0.5;
  const halfSpan = span * 0.5;
  const rise = clamp(0.7 + 0.19 * span, 0.85, 2.95);
  const crownDepth = clamp(0.11 + 0.012 * span, 0.11, 0.22);

  const archLowY = (s: number): number => {
    const u = clamp((s - sMid) / halfSpan, -1, 1);
    return deck - 0.02 + rise * (1 - u * u);
  };
  const archHighY = (s: number): number => {
    const u = clamp((s - sMid) / halfSpan, -1, 1);
    return archLowY(s) + crownDepth * (0.42 + 0.58 * (1 - u * u));
  };

  // Edge tie girder + low handrail
  for (const side of [-1, 1]) {
    const o = side * edge;
    localBox(b, x, z, ew, 0, deck + 0.048, o, 1, 0.088, 0.044, TEAL_DARK);
    if (lod < 2) {
      localBox(b, x, z, ew, 0, deck + 0.104, o, 1, 0.015, 0.026, CYAN);
    }
    if (lod === 0) {
      localBox(b, x, z, ew, 0, deck - 0.012, o, 1, 0.024, 0.052, STEEL_SLATE);
    }
  }

  // Concrete springing abutments at both ends of the arch
  for (const side of [-1, 1]) {
    const o = side * edge;
    if (start === 0) {
      localBox(b, x, z, ew, -0.43, deck + 0.05, o, 0.11, 0.16, 0.095, STONE);
    }
    if (start === length - 1) {
      localBox(b, x, z, ew, 0.43, deck + 0.05, o, 0.11, 0.16, 0.095, STONE);
    }
  }

  // Arch ribs (even subdivisions ensure exact seam matching across mixed LODs)
  const segs = lod === 0 ? 6 : lod === 1 ? 4 : 2;
  const ribW = clamp(0.048 + 0.002 * span, 0.048, 0.072);

  for (let j = 0; j < segs; j++) {
    const a0 = -0.5 + j / segs;
    const a1 = -0.5 + (j + 1) / segs;
    const sa0 = start + 0.5 + a0;
    const sa1 = start + 0.5 + a1;
    const saMid = (sa0 + sa1) * 0.5;
    const yL0 = archLowY(sa0);
    const yL1 = archLowY(sa1);
    const yH0 = archHighY(sa0);
    const yH1 = archHighY(sa1);

    for (const side of [-1, 1]) {
      const o = side * edge;
      localStrut(b, x, z, ew, a0, yL0, o, a1, yL1, o, ribW * 0.9, ribW, TEAL_DARK);
      localStrut(b, x, z, ew, a0, yH0, o, a1, yH1, o, ribW * 0.9, ribW, CYAN);
      if (lod === 0) {
        // Alternating Warren diagonal web between lower & upper arch chords
        if (j % 2 === 0) {
          localStrut(b, x, z, ew, a0, yL0, o, a1, yH1, o, 0.019, 0.022, STEEL_SLATE);
        } else {
          localStrut(b, x, z, ew, a0, yH0, o, a1, yL1, o, 0.019, 0.022, STEEL_SLATE);
        }
      } else if (lod === 1 && j % 2 === 1) {
        localBox(b, x, z, ew, a0, (yL0 + yH0) * 0.5, o, 0.024, yH0 - yL0, 0.026, STEEL_SLATE);
      }
    }

    // Overhead wind/portal bracing ONLY where lower arch chord clears trains (>= deck + 0.58)
    const yCrossLow = Math.min(yL0, yL1);
    if (yCrossLow >= deck + 0.58) {
      const crossSpan = 2 * edge;
      if (lod === 0) {
        // K/X-bracing in the overhead arch plane at the midpoint of every 2nd segment
        if (j % 2 === 0) {
          const yC = archHighY(saMid) - 0.015;
          localBox(b, x, z, ew, (a0 + a1) * 0.5, yC, 0, 0.028, 0.032, crossSpan, TEAL_MID);
          if (j + 2 < segs && Math.min(archLowY(sa1), archLowY(sa1 + 1 / segs)) >= deck + 0.58) {
            const aNext = a1 + 1 / segs;
            const yNext = archHighY(start + 0.5 + aNext) - 0.015;
            localStrut(
              b,
              x,
              z,
              ew,
              (a0 + a1) * 0.5,
              yC,
              -edge,
              aNext,
              yNext,
              edge,
              0.018,
              0.018,
              CYAN,
            );
            localStrut(
              b,
              x,
              z,
              ew,
              (a0 + a1) * 0.5,
              yC,
              edge,
              aNext,
              yNext,
              -edge,
              0.018,
              0.018,
              CYAN,
            );
          }
        }
      } else if (j === Math.floor(segs / 2)) {
        localBox(b, x, z, ew, a0, yH0 - 0.015, 0, 0.034, 0.036, crossSpan, TEAL_MID);
      }
    }
  }

  // Vertical hangers inside tile (kept clear of deck ends)
  if (lod < 2) {
    const hangers = lod === 0 ? [-0.375, -0.125, 0.125, 0.375] : [-0.25, 0.25];
    for (const a of hangers) {
      const s = start + 0.5 + a;
      const ly = archLowY(s);
      const bot = deck + 0.095;
      const hLen = ly - bot;
      if (hLen > 0.06) {
        for (const side of [-1, 1]) {
          localBox(b, x, z, ew, a, bot + hLen * 0.5, side * edge, 0.018, hLen, 0.018, HANGER);
        }
      }
    }
  }

  // Sparse crown / rib accent lamps
  if (lod === 0 && start % 2 === 0) {
    const yMid = archHighY(start + 0.5);
    if (yMid > deck + 0.45) {
      for (const side of [-1, 1]) {
        localBox(b, x, z, ew, 0, yMid + 0.03, side * edge, 0.038, 0.038, 0.038, LAMP_CYAN, 'lamp');
      }
    }
  }
}

// Style 5: Truss — steel polygonal Warren through-truss with amber portal accents.
function drawTruss(
  b: RecipeBuilder,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  length: number,
  edge: number,
  deck: number,
  lod: number,
): void {
  const STEEL_DARK = 0x3b4e63;
  const STEEL_MID = 0x5d748c;
  const STEEL_LIGHT = 0x9ab0c4;
  const AMBER = 0xe5a438;
  const LAMP_AMBER = 0xffcf70;

  // Height defined at integer seams and interpolated linearly per tile so all LODs share exact chords
  const maxBump = clamp(0.045 * Math.min(length, 10), 0.02, 0.44);
  const seamTopY = (k: number): number => {
    if (length <= 2) return deck + 0.64;
    const u = (k / length) * 2 - 1; // -1..1
    return deck + 0.63 + maxBump * (1 - u * u);
  };

  const yBot = deck + 0.045;
  const yLeftTop = seamTopY(start);
  const yRightTop = seamTopY(start + 1);
  const topYAt = (a: number): number => yLeftTop + (yRightTop - yLeftTop) * (a + 0.5);

  const isFirst = start === 0;
  const isLast = start === length - 1;
  const aTopStart = isFirst ? -0.25 : -0.5;
  const aTopEnd = isLast ? 0.25 : 0.5;
  const yTopStart = topYAt(aTopStart);
  const yTopEnd = topYAt(aTopEnd);

  const chordW = 0.046;
  const diagW = 0.028;

  for (const side of [-1, 1]) {
    const o = side * edge;
    // Bottom chord & lower safety curb
    localBox(b, x, z, ew, 0, yBot, o, 1, 0.068, chordW, STEEL_DARK);
    if (lod < 2) {
      localBox(b, x, z, ew, 0, yBot + 0.048, o, 1, 0.02, 0.024, STEEL_LIGHT);
    }

    // Top chord (piecewise linear across tile, inclined end-posts at portals)
    localStrut(
      b,
      x,
      z,
      ew,
      aTopStart,
      yTopStart,
      o,
      aTopEnd,
      yTopEnd,
      o,
      chordW * 0.9,
      chordW,
      STEEL_DARK,
    );
    if (isFirst) {
      localStrut(
        b,
        x,
        z,
        ew,
        -0.47,
        yBot + 0.02,
        o,
        -0.25,
        yTopStart,
        o,
        chordW * 0.95,
        chordW,
        STEEL_MID,
      );
      if (lod === 0) {
        localBox(b, x, z, ew, -0.45, deck + 0.025, o, 0.085, 0.08, 0.075, STEEL_LIGHT);
      }
    }
    if (isLast) {
      localStrut(
        b,
        x,
        z,
        ew,
        0.25,
        yTopEnd,
        o,
        0.47,
        yBot + 0.02,
        o,
        chordW * 0.95,
        chordW,
        STEEL_MID,
      );
      if (lod === 0) {
        localBox(b, x, z, ew, 0.45, deck + 0.025, o, 0.085, 0.08, 0.075, STEEL_LIGHT);
      }
    }

    // Warren triangular truss web diagonals
    if (lod === 2) {
      const aL = isFirst ? -0.25 : -0.5;
      const aR = isLast ? 0.25 : 0.5;
      localStrut(b, x, z, ew, aL, yBot, o, 0, topYAt(0), o, diagW, diagW, STEEL_MID);
      localStrut(b, x, z, ew, 0, topYAt(0), o, aR, yBot, o, diagW, diagW, STEEL_MID);
    } else {
      const yQ1 = topYAt(-0.25);
      const yQ3 = topYAt(0.25);
      if (!isFirst) {
        localStrut(b, x, z, ew, -0.5, yBot, o, -0.25, yQ1, o, diagW, diagW, STEEL_MID);
      }
      localStrut(b, x, z, ew, -0.25, yQ1, o, 0, yBot, o, diagW, diagW, STEEL_LIGHT);
      localStrut(b, x, z, ew, 0, yBot, o, 0.25, yQ3, o, diagW, diagW, STEEL_LIGHT);
      if (!isLast) {
        localStrut(b, x, z, ew, 0.25, yQ3, o, 0.5, yBot, o, diagW, diagW, STEEL_MID);
      }

      if (lod === 0) {
        // Vertical tension hangers & gusset accent plates at top joints
        for (const aJ of [-0.25, 0.25]) {
          const yJ = topYAt(aJ);
          const hJ = yJ - yBot;
          localBox(b, x, z, ew, aJ, yBot + hJ * 0.5, o, 0.018, hJ, 0.02, STEEL_MID);
          localBox(b, x, z, ew, aJ, yJ - 0.01, o, 0.056, 0.048, chordW * 1.12, AMBER);
        }
      }
    }
  }

  // Overhead portal frames & lateral roof bracing (all at >= deck + 0.63 > 0.55)
  const crossSpan = 2 * edge + chordW * 0.4;
  if (lod === 2) {
    localBox(b, x, z, ew, 0, topYAt(0), 0, 0.04, 0.04, crossSpan, STEEL_DARK);
  } else {
    for (const aJ of [-0.25, 0.25]) {
      const yJ = topYAt(aJ);
      localBox(b, x, z, ew, aJ, yJ, 0, 0.036, 0.042, crossSpan, STEEL_DARK);
      if (lod === 0) {
        localBox(b, x, z, ew, aJ, yJ - 0.026, 0, 0.024, 0.018, crossSpan * 0.9, AMBER);
      }
    }
    if (lod === 0) {
      // Overhead X-bracing in the top chord plane
      const yQ1 = topYAt(-0.25);
      const yQ3 = topYAt(0.25);
      localStrut(b, x, z, ew, -0.25, yQ1, -edge, 0.25, yQ3, edge, 0.018, 0.018, STEEL_LIGHT);
      localStrut(b, x, z, ew, -0.25, yQ1, edge, 0.25, yQ3, -edge, 0.018, 0.018, STEEL_LIGHT);
    }
  }

  // Sparse warm amber portal beacon lamps
  if (lod < 2 && start % 2 === 0) {
    const aLamp = isFirst ? -0.25 : 0;
    const yLamp = topYAt(aLamp) - 0.032;
    localBox(b, x, z, ew, aLamp, yLamp, 0, 0.042, 0.036, 0.042, LAMP_AMBER, 'lamp');
  }
}

export function drawBridgeArt(
  b: RecipeBuilder | null | undefined,
  style: number,
  x: number,
  z: number,
  ew: boolean,
  start: number,
  length: number,
  edge: number,
  deck: number,
  lod: number,
): void {
  if (!b || !Number.isInteger(start) || start < 0 || start >= length) return;
  const safeEdge = clamp(edge, 0.3, 0.49);
  const safeLen = Math.max(1, Math.round(length));

  switch (style) {
    case 1:
      drawBeam(b, x, z, ew, start, safeLen, safeEdge, deck, lod);
      break;
    case 2:
      drawGoldenGate(b, x, z, ew, start, safeLen, safeEdge, deck, lod);
      break;
    case 3:
      drawCableStayed(b, x, z, ew, start, safeLen, safeEdge, deck, lod);
      break;
    case 4:
      drawArch(b, x, z, ew, start, safeLen, safeEdge, deck, lod);
      break;
    case 5:
      drawTruss(b, x, z, ew, start, safeLen, safeEdge, deck, lod);
      break;
    default:
      break;
  }
}
