import { N, terrainOf } from '../../shared/world.ts';
import type { RecipeBuilder } from '../types.ts';
import { isStreet, isRail, railAt } from './transport.ts';
import type { TransportGrid } from './transport.ts';
import { ELEVATED_HEIGHT } from './freeway.ts';

export type MissingArm = 'N' | 'S' | 'E' | 'W';

export interface JunctionMeta {
  i: number;
  x: number;
  z: number;
  high: boolean;
  missing: MissingArm;
  theta: number;
  selfType: number;
  leftType: number;
  rightType: number;
  branchType: number;
  armL: number;
  armR: number;
  armB: number;
}

interface JunctionSpec extends JunctionMeta {
  isStreet1: boolean;
  isOneWay: boolean;
  isAvenue: boolean;
  isFreeway: boolean;
  throughW: number;
  halfThrough: number;
  branchW: number;
  halfBranch: number;
  branchNarrow: boolean;
  leftNarrow: boolean;
  rightNarrow: boolean;
  oEdgeL: number;
  oEdgeR: number;
  hasBarrier: boolean;
}

interface Transform2D {
  toWorld: (a: number, o: number) => [number, number];
  emit: (
    b: RecipeBuilder,
    shape: string,
    a: number,
    y: number,
    o: number,
    wa: number,
    h: number,
    wo: number,
    color: number,
    alpha?: number,
  ) => void;
  cos: number;
  sin: number;
}

interface SurfaceCorridor {
  occupied: boolean;
  ew: boolean;
  ns: boolean;
  clearEW: number;
  clearNS: number;
}

const ROAD_ASPHALT = 0x536077;
const STREET_ASPHALT = 0x425270;
const PAVING = 0xc7c9bb;
const CURB_ACCENT = 0xdadcd0;
const ROAD_WHITE = 0xfbf9e6;
const WHITE_LINE = 0xfefef2;
const ROAD_YELLOW = 0xffe091;
const YELLOW_DIVIDER = 0xffc140;
const AVENUE_MEDIAN = 0x8bb83e;
const BARRIER = 0xced4d5;
const CONCRETE_DECK = 0xb2bcc2;
const CONCRETE_PIER = 0xaab5bb;
const CONCRETE_CAP = 0x9aa4ae;
const STEEL_TRANSFER = 0x85909b;
const BRIDGE_DECK_ROAD = 0xd8d3b9;
const BRIDGE_PIER_ROAD = 0x9caaac;
const BRIDGE_RED = 0xe84b27;

function neighborConnects(city: TransportGrid, j: number, isHigh: boolean, isEW: boolean): boolean {
  if (isHigh) return Boolean(city.over && city.over[j] === 15);
  const cr = city.crossing ? city.crossing[j] : 0;
  if (cr === 1) return !isEW;
  if (cr === 2) return isEW;
  return isStreet(city.type[j]);
}

function armRoadType(city: TransportGrid, j: number): number {
  const t = city.type[j];
  return isStreet(t) ? t : 1;
}

/**
 * Returns T-junction metadata if tile `i` has exactly 3 connected arms on the
 * selected layer (`high` -> `city.over === 15`, otherwise ground `1,12,13,14`)
 * without being a ground crossing; otherwise `null`.
 */
export function junctionAt(
  city: TransportGrid | null | undefined,
  i: number,
  high = false,
): JunctionMeta | null {
  if (!city || !Number.isInteger(i) || i < 0 || i >= N * N) return null;
  const isHigh = Boolean(high);
  if (isHigh) {
    if (!city.over || city.over[i] !== 15) return null;
  } else {
    if (!city.type || !isStreet(city.type[i])) return null;
    if (city.crossing?.[i]) return null;
  }

  const x = i % N;
  const z = Math.floor(i / N);
  const connE = x < N - 1 && neighborConnects(city, i + 1, isHigh, true);
  const connW = x > 0 && neighborConnects(city, i - 1, isHigh, true);
  const connS = z < N - 1 && neighborConnects(city, i + N, isHigh, false);
  const connN = z > 0 && neighborConnects(city, i - N, isHigh, false);

  const count = (connE ? 1 : 0) + (connW ? 1 : 0) + (connS ? 1 : 0) + (connN ? 1 : 0);
  if (count !== 3) return null;

  let missing: MissingArm;
  let theta;
  let armL;
  let armR;
  let armB;
  if (!connN) {
    missing = 'N';
    theta = 0;
    armL = i - 1;
    armR = i + 1;
    armB = i + N;
  } else if (!connS) {
    missing = 'S';
    theta = Math.PI;
    armL = i + 1;
    armR = i - 1;
    armB = i - N;
  } else if (!connW) {
    missing = 'W';
    theta = Math.PI * 0.5;
    armL = i + N;
    armR = i - N;
    armB = i + 1;
  } else {
    missing = 'E';
    theta = -Math.PI * 0.5;
    armL = i - N;
    armR = i + N;
    armB = i - 1;
  }

  return {
    i,
    x,
    z,
    high: isHigh,
    missing,
    theta,
    selfType: isHigh ? 15 : city.type[i],
    leftType: isHigh ? 15 : armRoadType(city, armL),
    rightType: isHigh ? 15 : armRoadType(city, armR),
    branchType: isHigh ? 15 : armRoadType(city, armB),
    armL,
    armR,
    armB,
  };
}

function makeTransform(x: number, z: number, theta: number): Transform2D {
  const cos = Math.cos(theta);
  const sin = Math.sin(theta);
  const toWorld = (a: number, o: number): [number, number] => [
    x + a * cos + o * sin,
    z - a * sin + o * cos,
  ];
  const emit = (
    b: RecipeBuilder,
    shape: string,
    a: number,
    y: number,
    o: number,
    wa: number,
    h: number,
    wo: number,
    color: number,
    alpha = 0,
  ): void => {
    const [wx, wz] = toWorld(a, o);
    b.add(shape, wx, y, wz, wa, h, wo, color, theta + alpha);
  };
  return { toWorld, emit, cos, sin };
}

function emitFilletCurve(
  b: RecipeBuilder,
  tf: Transform2D,
  side: number,
  aEdge: number,
  oEdge: number,
  segs: number,
  shape: string,
  y: number,
  h: number,
  thickness: number,
  color: number,
  yBias = 0,
): void {
  const rx = 0.5 - aEdge;
  const ro = 0.5 - oEdge;
  for (let k = 0; k < segs; k++) {
    const phi0 = (k / segs) * Math.PI * 0.5;
    const phi1 = ((k + 1) / segs) * Math.PI * 0.5;
    const a0 = side * (0.5 - rx * Math.sin(phi0));
    const o0 = 0.5 - ro * Math.cos(phi0);
    const a1 = side * (0.5 - rx * Math.sin(phi1));
    const o1 = 0.5 - ro * Math.cos(phi1);
    const da = a1 - a0;
    const do_ = o1 - o0;
    const len = Math.hypot(da, do_) + thickness * 0.35 + 0.004;
    const alpha = Math.atan2(-do_, da);
    tf.emit(
      b,
      shape,
      (a0 + a1) * 0.5,
      y - (k & 1) * yBias,
      (o0 + o1) * 0.5,
      len,
      h,
      thickness,
      color,
      alpha,
    );
  }
}

function surfaceCorridor(city: TransportGrid, x: number, z: number, i: number): SurfaceCorridor {
  const st = city.type ? city.type[i] : 0;
  const cross = city.crossing ? city.crossing[i] : 0;
  if (cross) {
    return { occupied: true, ew: true, ns: true, clearEW: 0.48, clearNS: 0.48 };
  }
  if (isRail(st)) {
    const ew =
      (x > 0 && railAt(city, i - 1) && city.crossing?.[i - 1] !== 2) ||
      (x < N - 1 && railAt(city, i + 1) && city.crossing?.[i + 1] !== 2);
    const ns =
      (z > 0 && railAt(city, i - N) && city.crossing?.[i - N] !== 1) ||
      (z < N - 1 && railAt(city, i + N) && city.crossing?.[i + N] !== 1);
    const clear = st === 18 ? 0.5 : 0.33;
    return {
      occupied: true,
      ew: ew || !ns,
      ns,
      clearEW: clear,
      clearNS: clear,
    };
  }
  if (isStreet(st)) {
    let ew;
    let ns;
    if (st === 12) {
      ew = !((city.dir?.[i] || 0) % 2);
      ns = !ew;
    } else {
      ew =
        (x > 0 && isStreet(city.type[i - 1]) && city.crossing?.[i - 1] !== 1) ||
        (x < N - 1 && isStreet(city.type[i + 1]) && city.crossing?.[i + 1] !== 1);
      ns =
        (z > 0 && isStreet(city.type[i - N]) && city.crossing?.[i - N] !== 2) ||
        (z < N - 1 && isStreet(city.type[i + N]) && city.crossing?.[i + N] !== 2);
      if (!ew && !ns) ew = true;
    }
    const clear = st === 1 ? 0.42 : 0.48;
    return { occupied: true, ew, ns, clearEW: clear, clearNS: clear };
  }
  return { occupied: false, ew: false, ns: false, clearEW: 0, clearNS: 0 };
}

function isPierClear(
  x: number,
  z: number,
  corr: SurfaceCorridor,
  px: number,
  pz: number,
  halfPier: number,
): boolean {
  if (!corr.occupied) return true;
  if (corr.ew && Math.abs(pz - z) < corr.clearEW + halfPier) return false;
  if (corr.ns && Math.abs(px - x) < corr.clearNS + halfPier) return false;
  return true;
}

function emitElevatedSupport(
  b: RecipeBuilder,
  city: TransportGrid,
  x: number,
  z: number,
  i: number,
  tf: Transform2D,
  h: number,
  lod: number,
): void {
  // Continuous T deck (through + branch + corner deck pads)
  tf.emit(b, 'box', 0, h - 0.017, 0, 1, 0.116, 0.96, CONCRETE_DECK);
  tf.emit(b, 'box', 0, h - 0.0172, 0.25, 0.96, 0.116, 0.5, CONCRETE_DECK);
  if (lod < 2) {
    for (const side of [-1, 1]) {
      emitFilletCurve(b, tf, side, 0.47, 0.47, 3, 'box', h - 0.0174, 0.116, 0.04, CONCRETE_DECK);
    }
  }

  const corr = surfaceCorridor(city, x, z, i);
  const pierY = h * 0.5 - 0.115;
  const pierH = h + 0.33;
  const candidates = [
    [-0.34, -0.395, 0.117, 0.088],
    [0.34, -0.395, 0.117, 0.088],
    [-0.395, 0.34, 0.088, 0.117],
    [0.395, 0.34, 0.088, 0.117],
  ];

  let anyAdjusted = false;
  let emittedCount = 0;
  for (const [a, o, wa, wo] of candidates) {
    const [px, pz] = tf.toWorld(a, o);
    const halfMax = Math.max(wa, wo) * 0.5;
    if (isPierClear(x, z, corr, px, pz, halfMax)) {
      tf.emit(b, 'box', a, pierY, o, wa, pierH, wo, CONCRETE_PIER);
      emittedCount++;
      continue;
    }
    anyAdjusted = true;
    // Try straddling outside narrow surface corridors (e.g. rail 17 or street 1)
    const slim = 0.076;
    const altA = Math.sign(a) * 0.46;
    const altO = Math.sign(o) * 0.46;
    const [ax, az] = tf.toWorld(altA, altO);
    if (isPierClear(x, z, corr, ax, az, slim * 0.5)) {
      tf.emit(b, 'box', altA, pierY, altO, slim, pierH, slim, CONCRETE_PIER);
      emittedCount++;
    }
  }

  if (lod < 2 && (anyAdjusted || emittedCount < 4)) {
    // Under-deck transfer cross-girders spanning clear above surface traffic
    tf.emit(b, 'box', 0, h - 0.09, -0.36, 0.96, 0.056, 0.09, STEEL_TRANSFER);
    tf.emit(b, 'box', 0, h - 0.09, 0.34, 0.96, 0.056, 0.09, STEEL_TRANSFER);
    tf.emit(b, 'box', 0, h - 0.09, 0.15, 0.09, 0.056, 0.66, CONCRETE_CAP);
  }
}

function emitBridgeSupport(
  b: RecipeBuilder,
  tf: Transform2D,
  spec: JunctionSpec,
  segs: number,
  lod: number,
): void {
  if (spec.isStreet1) {
    tf.emit(b, 'box', 0, -0.032, 0, 1, 0.154, 0.72, BRIDGE_DECK_ROAD);
    tf.emit(b, 'box', 0, -0.0323, 0.25, 0.72, 0.154, 0.5, BRIDGE_DECK_ROAD);
    tf.emit(b, 'box', 0, -0.22, 0, 0.17, 0.28, 0.51, BRIDGE_PIER_ROAD);
    if (lod < 2) {
      for (const side of [-1, 1]) {
        emitFilletCurve(
          b,
          tf,
          side,
          0.36,
          0.36,
          segs,
          'box',
          -0.0326,
          0.154,
          0.08,
          BRIDGE_DECK_ROAD,
        );
      }
    }
    if (lod < 2) {
      tf.emit(b, 'box', 0, 0.103, -0.341, 1, 0.103, 0.042, BRIDGE_RED);
      for (const side of [-1, 1]) {
        emitFilletCurve(b, tf, side, 0.341, 0.341, segs, 'box', 0.103, 0.103, 0.042, BRIDGE_RED);
      }
    }
    return;
  }

  // Wide arterial water bridge (12, 13, 14)
  tf.emit(b, 'box', 0, -0.017, 0, 1, 0.116, 0.96, CONCRETE_DECK);
  tf.emit(b, 'box', 0, -0.0172, 0.25, 0.96, 0.116, 0.5, CONCRETE_DECK);
  for (const [a, o] of [
    [-0.34, -0.395],
    [0.34, -0.395],
    [-0.395, 0.34],
    [0.395, 0.34],
  ]) {
    tf.emit(b, 'box', a, -0.115, o, 0.117, 0.33, 0.088, CONCRETE_PIER);
  }
}

function emitGroundPaving(
  b: RecipeBuilder,
  tf: Transform2D,
  spec: JunctionSpec,
  segs: number,
  _lod: number,
): void {
  if (spec.isStreet1) {
    // Through paving (stops at -0.415 on missing side!) + branch paving
    tf.emit(b, 'paving', 0, 0.018, 0, 1, 0.043, 0.83, PAVING);
    tf.emit(b, 'paving', 0, 0.0178, 0.25, 0.83, 0.043, 0.5, PAVING);
    for (const side of [-1, 1]) {
      emitFilletCurve(b, tf, side, 0.415, 0.415, segs, 'paving', 0.0176, 0.043, 0.06, PAVING);
    }
    return;
  }

  // Sidewalk paving under narrow branch neck when joining a wide road
  if (spec.branchNarrow) {
    tf.emit(b, 'paving', 0, 0.018, 0.44, 0.83, 0.043, 0.12, PAVING);
  }
  if (spec.leftNarrow) {
    tf.emit(b, 'paving', -0.44, 0.018, 0, 0.12, 0.043, 0.83, PAVING);
  }
  if (spec.rightNarrow) {
    tf.emit(b, 'paving', 0.44, 0.018, 0, 0.12, 0.043, 0.83, PAVING);
  }
}

function emitTaperedNeck(
  b: RecipeBuilder,
  tf: Transform2D,
  sideSign: number,
  isBranch: boolean,
  yHigh: number,
  hHigh: number,
  yLow: number,
  hLow: number,
  wHigh: number,
  wLow: number,
  color: number,
): void {
  const steps = 4;
  const span = 0.16;
  const stepLen = span / steps;
  for (let k = 0; k < steps; k++) {
    const t = (k + 0.5) / steps;
    const pos = sideSign * (0.5 - span + (k + 0.5) * stepLen);
    const w = wHigh + (wLow - wHigh) * t;
    const y = yHigh + (yLow - yHigh) * t;
    const thick = hHigh + (hLow - hHigh) * t;
    if (isBranch) {
      tf.emit(b, 'asphalt', 0, y, pos, w, thick, stepLen + 0.004, color);
    } else {
      tf.emit(b, 'asphalt', pos, y, 0, stepLen + 0.004, thick, w, color);
    }
  }
}

function emitAsphaltAndFillets(
  b: RecipeBuilder,
  tf: Transform2D,
  spec: JunctionSpec,
  h: number,
  segs: number,
): void {
  const color = spec.isStreet1 ? ROAD_ASPHALT : STREET_ASPHALT;
  const yAsph = h + 0.046;
  const tAsph = spec.isStreet1 ? 0.015 : 0.048;

  // Continuous through asphalt
  if (!spec.leftNarrow && !spec.rightNarrow) {
    tf.emit(b, 'asphalt', 0, yAsph, 0, 1, tAsph, spec.throughW, color);
  } else {
    const aMin = spec.leftNarrow ? -0.34 : -0.5;
    const aMax = spec.rightNarrow ? 0.34 : 0.5;
    tf.emit(b, 'asphalt', (aMin + aMax) * 0.5, yAsph, 0, aMax - aMin, tAsph, spec.throughW, color);
    if (spec.leftNarrow) {
      emitTaperedNeck(b, tf, -1, false, yAsph, tAsph, 0.046, 0.015, 0.94, 0.57, color);
    }
    if (spec.rightNarrow) {
      emitTaperedNeck(b, tf, 1, false, yAsph, tAsph, 0.046, 0.015, 0.94, 0.57, color);
    }
  }

  // Branch asphalt (with smooth neck transition if a narrow street branches off wide)
  if (!spec.branchNarrow) {
    tf.emit(b, 'asphalt', 0, yAsph - 0.0002, 0.25, spec.branchW, tAsph, 0.5, color);
  } else {
    tf.emit(b, 'asphalt', 0, yAsph - 0.0002, 0.17, spec.branchW, tAsph, 0.34, color);
    emitTaperedNeck(b, tf, 1, true, yAsph, tAsph, 0.046, 0.015, 0.64, 0.57, color);
  }

  // Smoothly curved corner fillets filling the inner throat on both sides of the branch
  for (const side of [-1, 1]) {
    const oEdge = side < 0 ? spec.oEdgeL : spec.oEdgeR;
    const aEdge = spec.halfBranch;
    const rx = 0.5 - aEdge;
    const ro = 0.5 - oEdge;
    if (rx <= 0.002 || ro <= 0.002) continue;

    for (let k = 0; k < segs; k++) {
      const phi0 = (k / segs) * Math.PI * 0.5;
      const phi1 = ((k + 1) / segs) * Math.PI * 0.5;
      const phiM = (phi0 + phi1) * 0.5;
      const o0 = 0.5 - ro * Math.cos(phi0);
      const o1 = 0.5 - ro * Math.cos(phi1);
      const aOuter = side * (0.5 - rx * Math.sin(phiM));
      const aInner = side * Math.max(0.05, aEdge - 0.03);
      const spanA = Math.abs(aOuter - aInner);
      const spanO = Math.abs(o1 - o0) + 0.004;
      tf.emit(
        b,
        'asphalt',
        (aOuter + aInner) * 0.5,
        yAsph - 0.0003 - (k & 1) * 0.00015,
        (o0 + o1) * 0.5,
        spanA,
        tAsph,
        spanO,
        color,
      );
    }
    emitFilletCurve(
      b,
      tf,
      side,
      aEdge - 0.012,
      oEdge - 0.012,
      segs,
      'asphalt',
      yAsph - 0.00025,
      tAsph,
      0.024,
      color,
      0.00012,
    );
  }
}

function emitMissingSideEdge(
  b: RecipeBuilder,
  tf: Transform2D,
  spec: JunctionSpec,
  h: number,
  bridge: boolean,
  lod: number,
): void {
  if (spec.hasBarrier) {
    tf.emit(b, 'box', 0, h + 0.112, -0.454, 1, 0.086, 0.043, BARRIER);
    if (lod < 2) {
      tf.emit(b, 'box', 0, h + 0.074, -0.407, 1, 0.007, 0.014, WHITE_LINE);
    }
    return;
  }

  if (spec.isStreet1) {
    if (!bridge) {
      // Sidewalk strip + raised curb lip along missing fourth side (strictly inside -0.415)
      tf.emit(b, 'paving', 0, 0.024, -0.35, 1, 0.055, 0.13, CURB_ACCENT);
      if (lod < 2) {
        tf.emit(b, 'box', 0, 0.054, -0.292, 1, 0.008, 0.016, 0xe5e6da);
      }
    }
    if (lod < 2) {
      tf.emit(b, 'box', 0, 0.055, -0.257, 1, 0.005, 0.014, ROAD_WHITE);
    }
    return;
  }

  // Wide avenue (13) or one-way (12) on land: raised sidewalk curb edge on missing side
  if (!bridge) {
    tf.emit(b, 'paving', 0, h + 0.044, -0.484, 1, 0.064, 0.032, PAVING);
  } else {
    tf.emit(b, 'box', 0, h + 0.112, -0.454, 1, 0.086, 0.043, BARRIER);
  }
  if (lod < 2) {
    tf.emit(b, 'box', 0, h + 0.074, -0.407, 1, 0.007, 0.014, WHITE_LINE);
  }
}

function emitCurvedCornerEdges(
  b: RecipeBuilder,
  tf: Transform2D,
  spec: JunctionSpec,
  h: number,
  segs: number,
  lod: number,
): void {
  const edgeY = h + (spec.isStreet1 ? 0.055 : 0.074);
  const edgeH = spec.isStreet1 ? 0.005 : 0.007;
  const edgeCol = spec.isStreet1 ? ROAD_WHITE : WHITE_LINE;

  for (const side of [-1, 1]) {
    const narrowSide = side < 0 ? spec.leftNarrow : spec.rightNarrow;
    const oLine = spec.isStreet1 || narrowSide ? 0.257 : 0.407;
    const aLine = spec.isStreet1 || spec.branchNarrow ? 0.257 : 0.407;
    if (lod < 2) {
      emitFilletCurve(b, tf, side, aLine, oLine, segs, 'box', edgeY, edgeH, 0.014, edgeCol);
    }

    if (spec.hasBarrier && lod < 2) {
      const aBar = spec.branchNarrow ? 0.315 : 0.454;
      emitFilletCurve(b, tf, side, aBar, 0.454, segs, 'box', h + 0.112, 0.086, 0.043, BARRIER);
    }
  }
}

function emitMediansAndSplits(
  b: RecipeBuilder,
  tf: Transform2D,
  spec: JunctionSpec,
  h: number,
  _segs: number,
  lod: number,
): void {
  if (lod === 2) return;

  if (spec.isStreet1) {
    // Subtle centerline stubs at the 3 connected arm seams only (never toward missing side)
    tf.emit(b, 'box', -0.46, 0.056, 0, 0.08, 0.006, 0.021, ROAD_YELLOW);
    tf.emit(b, 'box', 0.46, 0.056, 0, 0.08, 0.006, 0.021, ROAD_YELLOW);
    tf.emit(b, 'box', 0, 0.056, 0.46, 0.021, 0.006, 0.08, ROAD_YELLOW);
    return;
  }

  // Missing-side dashed lane divider (13, 14, 15)
  if (!spec.isOneWay) {
    for (let k = -1; k <= 1; k++) {
      tf.emit(b, 'box', k * 0.333, h + 0.074, -0.213, 0.163, 0.008, 0.018, WHITE_LINE);
    }
  }

  // Avenue (13) or Freeway (14/15) median transition with open center throat (no blockage!)
  if (spec.isAvenue || spec.isFreeway) {
    const medCol = spec.isAvenue ? AVENUE_MEDIAN : YELLOW_DIVIDER;
    const medW = spec.isAvenue ? 0.076 : 0.045;
    const gap = spec.branchNarrow ? 0.28 : 0.35;
    const stubLen = 0.5 - gap;

    if (stubLen > 0.02) {
      for (const side of [-1, 1]) {
        const centerA = side * (gap + stubLen * 0.5);
        tf.emit(b, 'box', centerA, h + 0.082, 0, stubLen, 0.027, medW, medCol);
        // Stepped bullnose taper cap at inner median end
        tf.emit(b, 'box', side * (gap - 0.02), h + 0.075, 0, 0.04, 0.012, medW * 0.72, medCol);
      }
    }

    // Flush painted transition dashes across the open center throat (zero raised blockage)
    for (const aPos of [-0.18, 0, 0.18]) {
      tf.emit(b, 'box', aPos, h + 0.073, 0, 0.09, 0.005, 0.018, YELLOW_DIVIDER);
    }

    // Branch median / centerline nose at o = +0.5
    if (spec.branchNarrow) {
      tf.emit(b, 'box', 0, 0.056, 0.46, 0.021, 0.006, 0.08, ROAD_YELLOW);
    } else if (spec.branchType === 13 || spec.branchType >= 14) {
      const bMedCol = spec.branchType === 13 ? AVENUE_MEDIAN : YELLOW_DIVIDER;
      const bMedW = spec.branchType === 13 ? 0.076 : 0.045;
      tf.emit(b, 'box', 0, h + 0.082, 0.465, bMedW, 0.027, 0.07, bMedCol);
      tf.emit(b, 'box', 0, h + 0.075, 0.415, bMedW * 0.72, 0.012, 0.036, bMedCol);
    }
  }

  // Freeway split & taper lane markings (also when branch is freeway!)
  if (spec.isFreeway || spec.branchType === 14) {
    // Through branch-side outer lane dashes + curved split/merge guide lines
    for (const side of [-1, 1]) {
      tf.emit(b, 'box', side * 0.41, h + 0.074, 0.213, 0.15, 0.007, 0.018, WHITE_LINE);
      const bDiv = spec.branchNarrow ? 0.0 : 0.213;
      const rx = 0.44 - bDiv;
      const ro = 0.46 - 0.213;
      const guideSegs = lod === 0 ? 4 : 2;
      for (let k = 0; k < guideSegs; k++) {
        if (k % 2 === 1 && lod === 1) continue;
        const phi0 = (k / guideSegs) * Math.PI * 0.5;
        const phi1 = ((k + 0.65) / guideSegs) * Math.PI * 0.5;
        const a0 = side * (0.44 - rx * Math.sin(phi0));
        const o0 = 0.46 - ro * Math.cos(phi0);
        const a1 = side * (0.44 - rx * Math.sin(phi1));
        const o1 = 0.46 - ro * Math.cos(phi1);
        const da = a1 - a0;
        const do_ = o1 - o0;
        tf.emit(
          b,
          'box',
          (a0 + a1) * 0.5,
          h + 0.074,
          (o0 + o1) * 0.5,
          Math.hypot(da, do_),
          0.007,
          0.016,
          WHITE_LINE,
          Math.atan2(-do_, da),
        );
      }

      // Tapered acceleration / deceleration stripes at corner merge throat
      if (lod === 0) {
        tf.emit(
          b,
          'box',
          side * 0.34,
          h + 0.074,
          0.35,
          0.14,
          0.007,
          0.014,
          WHITE_LINE,
          side * -0.42,
        );
      }
    }

    // Painted V-gore / splitter chevrons at branch throat
    if (!spec.branchNarrow && lod === 0) {
      for (const side of [-1, 1]) {
        tf.emit(
          b,
          'box',
          side * 0.032,
          h + 0.074,
          0.355,
          0.095,
          0.007,
          0.014,
          WHITE_LINE,
          side * 1.15,
        );
      }
      tf.emit(b, 'box', 0, h + 0.074, 0.38, 0.06, 0.007, 0.014, WHITE_LINE);
    }
  } else if (spec.isAvenue) {
    // Avenue branch-side lane dashes
    for (const side of [-1, 1]) {
      tf.emit(b, 'box', side * 0.39, h + 0.074, 0.213, 0.14, 0.008, 0.018, WHITE_LINE);
      if (!spec.branchNarrow) {
        tf.emit(b, 'box', side * 0.213, h + 0.074, 0.42, 0.018, 0.008, 0.11, WHITE_LINE);
      }
    }
  }
}

function emitArrow(
  b: RecipeBuilder,
  tf: Transform2D,
  a: number,
  y: number,
  o: number,
  alpha: number,
  scale: number,
  color: number,
): void {
  // Shaft
  tf.emit(
    b,
    'box',
    a - Math.cos(alpha) * 0.045 * scale,
    y,
    o + Math.sin(alpha) * 0.045 * scale,
    0.11 * scale,
    0.007,
    0.022 * scale,
    color,
    alpha,
  );
  // Stepped triangular chevron head
  for (let k = 0; k < 4; k++) {
    const off = (0.015 + k * 0.016) * scale;
    tf.emit(
      b,
      'box',
      a + Math.cos(alpha) * off,
      y,
      o - Math.sin(alpha) * off,
      0.019 * scale,
      0.008,
      (0.068 - k * 0.016) * scale,
      color,
      alpha,
    );
  }
}

function emitCrosswalk(
  b: RecipeBuilder,
  tf: Transform2D,
  a: number,
  y: number,
  o: number,
  alongA: boolean,
  span: number,
  col: number,
): void {
  const count = span > 0.6 ? 5 : 3;
  const step = span / (count + 0.6);
  for (let k = 0; k < count; k++) {
    const off = (k - (count - 1) * 0.5) * step;
    if (alongA) {
      tf.emit(b, 'box', a, y, o + off, 0.095, 0.006, 0.046, col);
    } else {
      tf.emit(b, 'box', a + off, y, o, 0.046, 0.006, 0.095, col);
    }
  }
}

function emitCrossingsAndArrows(
  b: RecipeBuilder,
  city: TransportGrid,
  tf: Transform2D,
  spec: JunctionSpec,
  h: number,
  lod: number,
): void {
  if (lod === 2) return;

  const yMark = h + (spec.isStreet1 ? 0.055 : 0.074);
  const col = spec.isStreet1 ? ROAD_WHITE : WHITE_LINE;

  // Urban crosswalks & stop bars (never on freeways, never on missing fourth side)
  if (!spec.isFreeway) {
    if (lod === 0) {
      if (spec.leftType !== 14) {
        emitCrosswalk(
          b,
          tf,
          -0.39,
          yMark,
          0,
          true,
          spec.leftNarrow || spec.isStreet1 ? 0.44 : 0.72,
          col,
        );
      }
      if (spec.rightType !== 14) {
        emitCrosswalk(
          b,
          tf,
          0.39,
          yMark,
          0,
          true,
          spec.rightNarrow || spec.isStreet1 ? 0.44 : 0.72,
          col,
        );
      }
      if (spec.branchType !== 14) {
        emitCrosswalk(
          b,
          tf,
          0,
          yMark,
          0.39,
          false,
          spec.branchNarrow || spec.isStreet1 ? 0.44 : 0.72,
          col,
        );
      }
    }

    // Incoming branch stop bar (right-hand side a > 0 behind crosswalk)
    if (!spec.isOneWay && spec.branchType !== 14) {
      const stopW = spec.branchNarrow || spec.isStreet1 ? 0.2 : 0.34;
      const stopA = spec.branchNarrow || spec.isStreet1 ? 0.13 : 0.2;
      tf.emit(b, 'box', stopA, yMark, 0.315, stopW, 0.006, 0.024, col);
    }
  }

  // Directional merge / flow arrows
  if (spec.isOneWay) {
    const d = city.dir?.[spec.i] || 0;
    const wx = d === 0 ? 1 : d === 2 ? -1 : 0;
    const wz = d === 1 ? 1 : d === 3 ? -1 : 0;
    const da = wx * tf.cos - wz * tf.sin;
    const do_ = wx * tf.sin + wz * tf.cos;
    // Never point arrow directly off the missing edge
    const safeAlpha = do_ < -0.5 ? 0 : Math.atan2(-do_, da);
    emitArrow(b, tf, 0, yMark + 0.002, 0, safeAlpha, 1.5, WHITE_LINE);
    if (lod === 0) {
      emitArrow(b, tf, 0.16, yMark + 0.002, 0.26, Math.PI * 0.35, 0.95, WHITE_LINE);
      emitArrow(b, tf, -0.16, yMark + 0.002, 0.26, -Math.PI * 0.5, 0.95, WHITE_LINE);
    }
    return;
  }

  if (spec.isFreeway) {
    // Freeway through flow & branch merge/diverge directional arrows
    emitArrow(b, tf, 0, yMark + 0.001, -0.307, Math.PI, 1.0, WHITE_LINE);
    emitArrow(b, tf, -0.25, yMark + 0.001, 0.307, 0, 1.0, WHITE_LINE);
    emitArrow(b, tf, 0.25, yMark + 0.001, 0.307, 0, 1.0, WHITE_LINE);
    if (lod === 0) {
      const bLane = spec.branchNarrow ? 0.125 : 0.21;
      emitArrow(b, tf, bLane, yMark + 0.001, 0.34, Math.PI * 0.38, 0.9, WHITE_LINE);
      emitArrow(b, tf, -bLane, yMark + 0.001, 0.34, -Math.PI * 0.5, 0.9, WHITE_LINE);
    }
    return;
  }

  // Street (1) and Avenue (13): clean merge/turn arrows at lod === 0
  if (lod === 0) {
    const tLane = spec.isStreet1 ? 0.125 : 0.307;
    const bLane = spec.isStreet1 || spec.branchNarrow ? 0.125 : 0.21;
    const scale = spec.isStreet1 ? 0.72 : 0.9;
    emitArrow(b, tf, bLane, yMark + 0.001, 0.23, Math.PI * 0.38, scale, col);
    emitArrow(b, tf, -bLane, yMark + 0.001, 0.24, -Math.PI * 0.5, scale, col);
    emitArrow(b, tf, -0.24, yMark + 0.001, tLane, 0, scale, col);
  }
}

/**
 * Emits polished 3-arm T-junction geometry for ground roads (`1, 12, 13, 14`)
 * or elevated freeways (`high === true`, `city.over[i] === 15`).
 * Returns `true` when emitted instead of normal road/highway geometry, `false` otherwise.
 */
export function drawJunction(
  b: RecipeBuilder | null | undefined,
  city: TransportGrid | null | undefined,
  x: number,
  z: number,
  i: number,
  high = false,
  lod = 0,
): boolean {
  if (!b || !city) return false;
  const meta = junctionAt(city, i, high);
  if (!meta) return false;

  const h = meta.high ? ELEVATED_HEIGHT : 0;
  const bridge = !meta.high && terrainOf(city).water(x, z);
  const segs = lod === 0 ? 6 : lod === 1 ? 4 : 2;
  const tf = makeTransform(x, z, meta.theta);

  const isStreet1 = meta.selfType === 1;
  const isOneWay = meta.selfType === 12;
  const isAvenue = meta.selfType === 13;
  const isFreeway = meta.high || meta.selfType === 14 || meta.selfType === 47;
  const throughW = isStreet1 ? 0.57 : meta.selfType === 47 ? 0.99 : 0.94;
  const halfThrough = throughW * 0.5;
  const branchNarrow = !meta.high && !isStreet1 && meta.branchType === 1;
  const leftNarrow = !meta.high && !isStreet1 && meta.leftType === 1;
  const rightNarrow = !meta.high && !isStreet1 && meta.rightType === 1;
  const branchW = isStreet1 || branchNarrow ? 0.57 : 0.94;

  const spec: JunctionSpec = {
    ...meta,
    isStreet1,
    isOneWay,
    isAvenue,
    isFreeway,
    throughW,
    halfThrough,
    branchW,
    halfBranch: branchW * 0.5,
    branchNarrow,
    leftNarrow,
    rightNarrow,
    oEdgeL: leftNarrow ? 0.285 : halfThrough,
    oEdgeR: rightNarrow ? 0.285 : halfThrough,
    hasBarrier: meta.high || meta.selfType === 14 || meta.selfType === 47 || bridge,
  };

  if (meta.high) {
    emitElevatedSupport(b, city, x, z, i, tf, h, lod);
  } else if (bridge) {
    emitBridgeSupport(b, tf, spec, segs, lod);
  } else {
    emitGroundPaving(b, tf, spec, segs, lod);
  }

  emitAsphaltAndFillets(b, tf, spec, h, segs);
  emitMissingSideEdge(b, tf, spec, h, bridge, lod);
  emitCurvedCornerEdges(b, tf, spec, h, segs, lod);
  emitMediansAndSplits(b, tf, spec, h, segs, lod);
  emitCrossingsAndArrows(b, city, tf, spec, h, lod);

  return true;
}
