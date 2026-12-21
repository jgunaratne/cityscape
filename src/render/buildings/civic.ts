import * as T from 'three';
import { hash } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';
import { drawMonument } from './monuments.ts';

interface CivicFrame {
  b: RecipeBuilder;
  x: number;
  z: number;
  size: number;
  half: number;
  lod: number;
  add: (
    shape: string,
    lx: number,
    y: number,
    lz: number,
    w: number,
    h: number,
    d: number,
    color: number,
    angle?: number,
    rot?: T.Quaternion | null,
  ) => void;
  box: (
    lx: number,
    y: number,
    lz: number,
    w: number,
    h: number,
    d: number,
    color: number,
    angle?: number,
    rot?: T.Quaternion | null,
  ) => void;
  rod: (
    ax: number,
    ay: number,
    az: number,
    bx: number,
    by: number,
    bz: number,
    diam: number,
    color: number,
  ) => void;
  tree: (lx: number, lz: number, scale: number, seed: number) => void;
}

const WHITE = 0xfbf9e6;
const CREAM = 0xf2e7d0;
const LIMESTONE = 0xe5d8be;
const SLATE = 0x3b4d5e;
const DARK = 0x29333d;
const ASPHALT = 0x3c4554;
const PAVER = 0xc5c9cd;
const TURF = 0x62b84a;
const RED = 0xe84b27;
const BRICK_RED = 0xc94a34;
const GOLD = 0xf2b534;
const COPPER = 0x3a9b87;
const POLICE_BLUE = 0x2155a4;
const NAVY = 0x1a2c4e;
const TEAL = 0x2894aa;
const CYAN = 0x3bc2d4;
const GLASS = 0x287ea8;
const LIGHT_GLASS = 0x82dce9;
const GLOW = 0xffe9a6;
const POOL = 0x34b8d8;
const CEDAR = 0xb87a46;
const BLOOMS = [0xf46d5b, 0xffcf4d, 0xf07da8, 0x63b2e8];

function makeFrame(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  tree: TreeFn | null,
): CivicFrame {
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const half = size * 0.5;
  const add = (
    shape: string,
    lx: number,
    y: number,
    lz: number,
    w: number,
    h: number,
    d: number,
    color: number,
    angle = 0,
    rot: T.Quaternion | null = null,
  ): void => b.add(shape, cx + lx, y, cz + lz, w, h, d, color, angle, rot);
  const box = (
    lx: number,
    y: number,
    lz: number,
    w: number,
    h: number,
    d: number,
    color: number,
    angle = 0,
    rot: T.Quaternion | null = null,
  ): void => add('box', lx, y, lz, w, h, d, color, angle, rot);
  const rod = (
    ax: number,
    ay: number,
    az: number,
    bx: number,
    by: number,
    bz: number,
    diam: number,
    color: number,
  ): void =>
    b.rod(new T.Vector3(cx + ax, ay, cz + az), new T.Vector3(cx + bx, by, cz + bz), diam, color);
  const plant = (lx: number, lz: number, scale: number, seed: number): void => {
    if (!tree) return;
    const pad = Math.min(half - 0.05, 0.62 * scale);
    const px = Math.min(half - pad, Math.max(-half + pad, lx));
    const pz = Math.min(half - pad, Math.max(-half + pad, lz));
    tree(
      b,
      cx + px,
      cz + pz,
      scale,
      hash(x + Math.round(lx * 7), z + Math.round(lz * 7), seed),
      lod,
    );
  };
  return { b, x, z, size, half, lod, add, box, rod, tree: plant };
}

function lampPost(f: CivicFrame, lx: number, lz: number, h = 0.16, color = GLOW): void {
  f.box(lx, h * 0.5 + 0.024, lz, 0.018, h, 0.018, SLATE);
  f.add('lamp', lx, h + 0.036, lz, 0.034, 0.034, 0.034, color);
}

function bench(f: CivicFrame, lx: number, lz: number, horizontal = true): void {
  f.box(lx, 0.044, lz, horizontal ? 0.12 : 0.044, 0.026, horizontal ? 0.044 : 0.12, 0x9c653d);
}

function flagPole(
  f: CivicFrame,
  lx: number,
  lz: number,
  baseY: number,
  h: number,
  color: number,
): void {
  f.add('cylinder', lx, baseY + h * 0.5, lz, 0.015, h, 0.015, 0xeae5d5);
  f.box(lx + 0.046, baseY + h - 0.038, lz, 0.078, 0.046, 0.01, color);
  if (f.lod === 0) f.add('lamp', lx, baseY + h + 0.012, lz, 0.02, 0.02, 0.02, GOLD);
}

function medicalCross(
  f: CivicFrame,
  lx: number,
  y: number,
  lz: number,
  span: number,
  thick: number,
  depth: number,
  backSize: number,
  facingZ = true,
): void {
  if (facingZ) {
    if (backSize > 0) f.box(lx, y, lz, backSize, backSize, depth * 0.6, WHITE);
    const zOff = lz + (backSize > 0 ? depth * 0.45 : 0);
    f.box(lx, y, zOff, span, thick, depth, RED);
    f.box(lx, y, zOff, thick, span, depth, RED);
  } else {
    if (backSize > 0) f.box(lx, y, lz, backSize, depth * 0.6, backSize, WHITE);
    const yOff = y + (backSize > 0 ? depth * 0.45 : 0);
    f.box(lx, yOff, lz, span, depth, thick, RED);
    f.box(lx, yOff, lz, thick, depth, span, RED);
  }
}

function drawEmergencyCar(
  f: CivicFrame,
  lx: number,
  lz: number,
  bodyCol: number,
  roofCol: number,
  beaconA: number,
  beaconB: number,
  isTruck = false,
): void {
  const w = isTruck ? 0.13 : 0.105;
  const h = isTruck ? 0.1 : 0.064;
  const d = isTruck ? 0.32 : 0.23;
  f.box(lx, 0.032 + h * 0.5, lz, w, h, d, bodyCol);
  if (isTruck) {
    f.box(lx, 0.032 + h * 0.52, lz, w + 0.005, 0.022, d - 0.02, WHITE);
    f.box(lx, 0.032 + h + 0.014, lz - 0.03, w * 0.54, 0.016, d * 0.68, 0xd8e0e6);
    if (f.lod === 0) {
      f.box(lx, 0.032 + h * 0.66, lz + d * 0.49, w * 0.84, 0.032, 0.012, DARK);
      f.add('lamp', lx - 0.028, 0.032 + h + 0.018, lz + d * 0.32, 0.024, 0.02, 0.024, beaconA);
      f.add('lamp', lx + 0.028, 0.032 + h + 0.018, lz + d * 0.32, 0.024, 0.02, 0.024, beaconB);
    }
  } else {
    f.box(lx, 0.032 + h + 0.02, lz - 0.01, w * 0.88, 0.04, d * 0.52, roofCol);
    if (f.lod === 0) {
      f.box(lx, 0.032 + h + 0.018, lz + d * 0.26, w * 0.8, 0.026, 0.014, DARK);
      f.box(lx - 0.022, 0.032 + h + 0.046, lz, 0.038, 0.016, 0.024, beaconA);
      f.box(lx + 0.022, 0.032 + h + 0.046, lz, 0.038, 0.016, 0.024, beaconB);
    }
  }
  if (f.lod === 0) {
    for (const dx of [-w * 0.46, w * 0.46]) {
      for (const dz of [-d * 0.3, d * 0.3]) {
        f.box(lx + dx, 0.04, lz + dz, 0.018, 0.032, 0.042, 0x1c2228);
      }
    }
    f.add('lamp', lx - w * 0.3, 0.052, lz + d * 0.505, 0.016, 0.016, 0.016, GLOW);
    f.add('lamp', lx + w * 0.3, 0.052, lz + d * 0.505, 0.016, 0.016, 0.016, GLOW);
  }
}

function drawHelicopter(f: CivicFrame, lx: number, yBase: number, lz: number, angle = 0.35): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const px = (dx: number, dz: number): number => lx + dx * c + dz * s;
  const pz = (dx: number, dz: number): number => lz - dx * s + dz * c;
  // Skids
  for (const side of [-0.045, 0.045]) {
    f.box(px(0, side), yBase + 0.01, pz(0, side), 0.17, 0.01, 0.012, SLATE, angle);
  }
  // Cabin & tail boom
  f.box(px(0.01, 0), yBase + 0.05, pz(0.01, 0), 0.15, 0.068, 0.088, WHITE, angle);
  f.box(px(0.01, 0), yBase + 0.044, pz(0.01, 0), 0.154, 0.018, 0.092, RED, angle);
  f.add('glass', px(0.072, 0), yBase + 0.054, pz(0.072, 0), 0.048, 0.042, 0.074, 0x1f4b6e, angle);
  f.box(px(-0.12, 0), yBase + 0.054, pz(-0.12, 0), 0.15, 0.022, 0.022, WHITE, angle);
  f.add(
    'wedge',
    px(-0.19, 0),
    yBase + 0.078,
    pz(-0.19, 0),
    0.016,
    0.05,
    0.042,
    RED,
    angle - Math.PI / 2,
  );
  // Main rotor mast & blades
  f.add('cylinder', px(0.01, 0), yBase + 0.095, pz(0.01, 0), 0.018, 0.028, 0.018, DARK);
  f.box(px(0.01, 0), yBase + 0.11, pz(0.01, 0), 0.34, 0.008, 0.018, DARK, angle + 0.4);
  f.box(px(0.01, 0), yBase + 0.11, pz(0.01, 0), 0.018, 0.008, 0.34, DARK, angle + 0.4);
}

/** 38: City Hall (2x2) with grand columns, entrance steps, classical dome, and civic flags. */
function cityHall(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 2;

  // Landscaped civic grounds & broad stone plaza
  f.add('lawn', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, TURF);
  f.add('paving', 0, 0.025, 0.02 * u, 1.76 * u, 0.012, 1.72 * u, LIMESTONE);
  f.add('paving', 0, 0.026, 0.86 * u, 0.72 * u, 0.012, 0.28 * u, CREAM);

  // Main Hall & Wings coordinates
  const hallZ = -0.18 * u;
  const wingW = 0.42 * u;
  const wingD = 0.62 * u;

  if (lod === 2) {
    f.box(0, 0.07, hallZ, 1.44 * u, 0.08, 0.78 * u, CREAM);
    f.add('house', -0.5 * u, 0.27, hallZ, wingW, 0.34, wingD, CREAM);
    f.add('house', 0.5 * u, 0.27, hallZ, wingW, 0.34, wingD, CREAM);
    f.add('gable', -0.5 * u, 0.49, hallZ, wingW + 0.04, 0.1, wingD + 0.04, SLATE);
    f.add('gable', 0.5 * u, 0.49, hallZ, wingW + 0.04, 0.1, wingD + 0.04, SLATE);
    f.add('house', 0, 0.32, hallZ, 0.66 * u, 0.44, 0.72 * u, WHITE);
    f.add('gable', 0, 0.48, hallZ + 0.44 * u, 0.22 * u, 0.12, 0.54 * u, WHITE, Math.PI / 2);
    f.add('cylinder', 0, 0.62, hallZ, 0.52 * u, 0.18, 0.52 * u, CREAM);
    f.add('dome', 0, 0.84, hallZ, 0.5 * u, 0.26, 0.5 * u, COPPER);
    f.add('cylinder', 0, 1.02, hallZ, 0.1 * u, 0.1, 0.1 * u, WHITE);
    for (const fx of [-0.48 * u, 0.48 * u]) flagPole(f, fx, 0.58 * u, 0.03, 0.28, RED);
    f.tree(-0.78 * u, 0.74 * u, 0.42, 11);
    f.tree(0.78 * u, 0.74 * u, 0.42, 23);
    return;
  }

  // Grand tiered front entrance steps
  for (let s = 0; s < 3; s++) {
    f.box(
      0,
      0.04 + s * 0.022,
      (0.48 - s * 0.07) * u,
      (0.72 - s * 0.04) * u,
      0.022,
      0.16 * u,
      WHITE,
    );
  }
  // Raised neoclassical plinth
  f.box(0, 0.07, hallZ, 1.48 * u, 0.08, 0.8 * u, LIMESTONE);

  // Symmetrical East & West wings
  for (const side of [-1, 1]) {
    const wx = side * 0.5 * u;
    f.add('house', wx, 0.28, hallZ, wingW, 0.34, wingD, CREAM);
    f.box(wx, 0.46, hallZ, wingW + 0.04, 0.026, wingD + 0.04, WHITE);
    f.add('gable', wx, 0.525, hallZ, wingW + 0.05, 0.11, wingD + 0.05, SLATE);
  }

  // Central Rotunda Hall
  f.add('house', 0, 0.32, hallZ, 0.66 * u, 0.44, 0.72 * u, WHITE);
  f.box(0, 0.55, hallZ, 0.7 * u, 0.03, 0.76 * u, CREAM);
  f.add('light', 0, 0.2, hallZ + 0.365 * u, 0.2 * u, 0.18, 0.016, GLOW);

  // Grand Colonnaded Front Portico
  const portZ = hallZ + 0.45 * u;
  f.box(0, 0.1, portZ - 0.04 * u, 0.58 * u, 0.03, 0.22 * u, WHITE);
  for (let i = -2; i <= 2; i++) {
    f.add('cylinder', i * 0.115 * u, 0.28, portZ + 0.02 * u, 0.03 * u, 0.34, 0.03 * u, WHITE);
  }
  f.box(0, 0.46, portZ - 0.02 * u, 0.58 * u, 0.03, 0.24 * u, WHITE);
  f.add('gable', 0, 0.535, portZ - 0.02 * u, 0.25 * u, 0.12, 0.6 * u, WHITE, Math.PI / 2);

  // Drum, Clerestory & Verdigris Copper Dome + Cupola Lantern
  f.add('cylinder', 0, 0.64, hallZ, 0.54 * u, 0.16, 0.54 * u, CREAM);
  f.add('cylinder', 0, 0.64, hallZ, 0.55 * u, 0.075, 0.55 * u, GLASS);
  f.add('cylinder', 0, 0.73, hallZ, 0.57 * u, 0.024, 0.57 * u, WHITE);
  f.add('dome', 0, 0.87, hallZ, 0.52 * u, 0.26, 0.52 * u, COPPER);
  f.add('cylinder', 0, 1.04, hallZ, 0.12 * u, 0.09, 0.12 * u, WHITE);
  f.add('cone', 0, 1.12, hallZ, 0.14 * u, 0.08, 0.14 * u, GOLD);
  if (lod === 0) {
    f.add('lamp', 0, 1.175, hallZ, 0.03, 0.03, 0.03, GLOW);
    f.add('light', 0, 0.64, hallZ, 0.52 * u, 0.045, 0.52 * u, GLOW);
  }

  // Row of colorful original civic flags flanking the steps
  const flagDefs = [
    [-0.54 * u, POLICE_BLUE],
    [-0.41 * u, GOLD],
    [0.41 * u, RED],
    [0.54 * u, COPPER],
  ];
  for (const [fx, fCol] of flagDefs) {
    flagPole(f, fx, 0.58 * u, 0.03, 0.3, fCol);
  }

  // Forecourt details & corner trees
  if (lod === 0) {
    for (const sgn of [-1, 1]) {
      f.box(sgn * 0.48 * u, 0.052, 0.72 * u, 0.26 * u, 0.044, 0.12 * u, LIMESTONE);
      f.add(
        'shrub',
        sgn * 0.48 * u,
        0.084,
        0.72 * u,
        0.18 * u,
        0.045,
        0.08 * u,
        BLOOMS[sgn > 0 ? 1 : 0],
      );
      lampPost(f, sgn * 0.28 * u, 0.78 * u, 0.16);
      bench(f, sgn * 0.66 * u, 0.36 * u, false);
    }
  }
  f.tree(-0.8 * u, -0.76 * u, 0.38, 17);
  f.tree(0.8 * u, -0.76 * u, 0.38, 29);
  f.tree(-0.8 * u, 0.76 * u, 0.4, 41);
  f.tree(0.8 * u, 0.76 * u, 0.4, 53);
}

/** 39: Hospital (2x2) with modern multi-wing campus, rooftop helipad, and red medical emblem. */
function hospital(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 2;

  // Campus base, healing lawn & ambulance drive
  f.add('paving', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, PAVER);
  f.add('lawn', -0.46 * u, 0.024, 0.62 * u, 0.78 * u, 0.01, 0.56 * u, TURF);
  f.add('asphalt', 0.16 * u, 0.025, 0.66 * u, 1.32 * u, 0.01, 0.48 * u, ASPHALT);

  // Main Tower, West Patient Wing & East Helipad Wing coordinates
  const twX = -0.1 * u;
  const twZ = -0.44 * u;
  const eX = 0.48 * u;
  const eZ = 0.08 * u;
  const wX = -0.62 * u;
  const wZ = 0.04 * u;

  if (lod === 2) {
    f.add('house', twX, 0.38, twZ, 0.94 * u, 0.7, 0.54 * u, WHITE);
    f.add('glass', twX, 0.38, twZ, 0.96 * u, 0.24, 0.56 * u, GLASS);
    f.add('house', wX, 0.24, wZ, 0.54 * u, 0.42, 0.68 * u, WHITE);
    f.add('house', eX, 0.2, eZ, 0.74 * u, 0.34, 0.74 * u, WHITE);
    f.add('cylinder', eX, 0.385, eZ, 0.56 * u, 0.02, 0.56 * u, SLATE);
    medicalCross(f, twX, 0.58, twZ + 0.28 * u, 0.22 * u, 0.065 * u, 0.02, 0.28 * u, true);
    medicalCross(f, twX, 0.745, twZ, 0.22 * u, 0.065 * u, 0.02, 0.28 * u, false);
    f.tree(-0.74 * u, 0.72 * u, 0.38, 19);
    return;
  }

  // Main Clinical Tower (North-Center)
  f.add('house', twX, 0.38, twZ, 0.96 * u, 0.7, 0.54 * u, WHITE);
  f.add('glass', twX, 0.28, twZ, 0.98 * u, 0.16, 0.55 * u, GLASS);
  f.add('glass', twX, 0.5, twZ, 0.98 * u, 0.14, 0.55 * u, GLASS);
  f.box(twX, 0.74, twZ, 1.0 * u, 0.03, 0.58 * u, CREAM);
  f.box(twX, 0.78, twZ - 0.06 * u, 0.56 * u, 0.06, 0.34 * u, 0xd9e2e8);

  // Bold Red Medical Emblem on main tower front & roof
  medicalCross(f, twX, 0.62, twZ + 0.282 * u, 0.2 * u, 0.06 * u, 0.022, 0.26 * u, true);
  medicalCross(f, twX, 0.815, twZ - 0.06 * u, 0.22 * u, 0.065 * u, 0.018, 0.28 * u, false);

  // West Patient Wing + glass connector
  f.add('glass', -0.46 * u, 0.22, -0.22 * u, 0.26 * u, 0.26, 0.24 * u, LIGHT_GLASS);
  f.add('house', wX, 0.24, wZ, 0.54 * u, 0.42, 0.68 * u, WHITE);
  f.add('glass', wX, 0.24, wZ, 0.555 * u, 0.18, 0.52 * u, GLASS);
  f.box(wX, 0.46, wZ, 0.58 * u, 0.026, 0.72 * u, TEAL);

  // East Diagnostic Wing + Helipad Deck
  f.add('house', eX, 0.2, eZ, 0.76 * u, 0.34, 0.78 * u, WHITE);
  f.add('glass', eX, 0.18, eZ, 0.775 * u, 0.14, 0.56 * u, GLASS);
  f.box(eX, 0.38, eZ, 0.8 * u, 0.026, 0.82 * u, 0xe8eff4);

  // Elevated Helipad with landing ring, 'H' marking, beacons & helicopter
  const padY = 0.4;
  f.add('cylinder', eX, padY, eZ, 0.58 * u, 0.02, 0.58 * u, SLATE);
  f.add('cylinder', eX, padY + 0.011, eZ, 0.5 * u, 0.006, 0.5 * u, WHITE);
  f.add('cylinder', eX, padY + 0.014, eZ, 0.44 * u, 0.006, 0.44 * u, SLATE);
  f.box(eX - 0.075 * u, padY + 0.02, eZ, 0.032 * u, 0.006, 0.2 * u, GOLD);
  f.box(eX + 0.075 * u, padY + 0.02, eZ, 0.032 * u, 0.006, 0.2 * u, GOLD);
  f.box(eX, padY + 0.02, eZ, 0.16 * u, 0.006, 0.032 * u, GOLD);

  if (lod === 0) {
    drawHelicopter(f, eX, padY + 0.022, eZ, 0.42);
    for (let i = 0; i < 6; i++) {
      const a = (i / 6) * Math.PI * 2;
      f.add(
        'lamp',
        eX + Math.cos(a) * 0.26 * u,
        padY + 0.02,
        eZ + Math.sin(a) * 0.26 * u,
        0.02,
        0.02,
        0.02,
        CYAN,
      );
    }
    // Covered Ambulance Canopy & Ambulances
    f.add('glass', -0.06 * u, 0.13, -0.06 * u, 0.36 * u, 0.2, 0.28 * u, LIGHT_GLASS);
    f.box(-0.06 * u, 0.22, 0.16 * u, 0.42 * u, 0.026, 0.24 * u, WHITE);
    f.box(-0.06 * u, 0.236, 0.16 * u, 0.4 * u, 0.01, 0.22 * u, TEAL);
    f.add('light', -0.06 * u, 0.11, 0.08 * u, 0.22 * u, 0.12, 0.016, 0xdcf7ff);
    drawEmergencyCar(f, -0.04 * u, 0.66 * u, WHITE, WHITE, RED, RED, false);
    drawEmergencyCar(f, 0.34 * u, 0.66 * u, WHITE, WHITE, RED, RED, false);
    // Healing garden benches & lamps
    bench(f, -0.46 * u, 0.46 * u, true);
    lampPost(f, -0.34 * u, 0.78 * u, 0.15);
    lampPost(f, 0.74 * u, 0.78 * u, 0.15);
  }
  f.tree(-0.78 * u, 0.74 * u, 0.38, 31);
  f.tree(-0.78 * u, -0.78 * u, 0.34, 43);
  f.tree(0.76 * u, -0.76 * u, 0.34, 59);
}

/** 40: Fire Station (2x2) with red garage bays, watch tower, and little fire trucks. */
function fireStation(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 2;

  // Paved yard, apparatus asphalt apron & side drill lawn
  f.add('paving', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, PAVER);
  f.add('asphalt', 0, 0.025, 0.48 * u, 1.84 * u, 0.012, 0.86 * u, ASPHALT);
  f.add('lawn', 0.68 * u, 0.024, -0.48 * u, 0.46 * u, 0.01, 0.82 * u, TURF);

  const hallX = -0.14 * u;
  const hallZ = -0.32 * u;
  const hallW = 1.24 * u;
  const hallD = 0.72 * u;
  const twX = 0.66 * u;
  const twZ = -0.48 * u;

  if (lod === 2) {
    f.add('house', hallX, 0.22, hallZ, hallW, 0.38, hallD, BRICK_RED);
    f.box(hallX, 0.42, hallZ, hallW + 0.05, 0.035, hallD + 0.05, WHITE);
    f.add('house', twX, 0.36, twZ, 0.3 * u, 0.66, 0.3 * u, BRICK_RED);
    f.add('roof', twX, 0.77, twZ, 0.35 * u, 0.16, 0.35 * u, RED);
    drawEmergencyCar(f, -0.42 * u, 0.46 * u, RED, WHITE, RED, GOLD, true);
    drawEmergencyCar(f, 0.12 * u, 0.46 * u, RED, WHITE, RED, GOLD, true);
    f.tree(0.74 * u, -0.78 * u, 0.36, 13);
    return;
  }

  // Main Brick Apparatus Hall
  f.add('house', hallX, 0.22, hallZ, hallW, 0.38, hallD, BRICK_RED);
  f.box(hallX, 0.42, hallZ, hallW + 0.06, 0.032, hallD + 0.06, WHITE);
  f.add('gable', hallX, 0.49, hallZ, hallW + 0.06, 0.11, hallD + 0.06, SLATE);

  // 3 Red Garage Bays facing South (+Z)
  const bayXs = [-0.5 * u, -0.14 * u, 0.22 * u];
  const bayZ = hallZ + hallD * 0.5 + 0.008;
  for (const bx of bayXs) {
    f.box(bx, 0.15, bayZ, 0.28 * u, 0.24, 0.02, WHITE);
    f.box(bx, 0.13, bayZ + 0.006, 0.22 * u, 0.2, 0.018, DARK);
    f.box(bx, 0.21, bayZ + 0.01, 0.22 * u, 0.065, 0.02, RED);
    if (lod === 0) f.add('light', bx, 0.11, bayZ + 0.002, 0.18 * u, 0.12, 0.012, GLOW);
  }

  // Side Dispatch / Crew Annex
  f.add('house', 0.64 * u, 0.16, -0.08 * u, 0.34 * u, 0.26, 0.42 * u, CREAM);
  f.box(0.64 * u, 0.3, -0.08 * u, 0.37 * u, 0.024, 0.45 * u, WHITE);

  // Iconic Hose-Drying / Watch Tower (NE)
  f.add('house', twX, 0.35, twZ, 0.3 * u, 0.64, 0.3 * u, BRICK_RED);
  f.box(twX, 0.67, twZ, 0.34 * u, 0.03, 0.34 * u, WHITE);
  f.add('glass', twX, 0.74, twZ, 0.28 * u, 0.12, 0.28 * u, GLASS);
  f.add('roof', twX, 0.88, twZ, 0.36 * u, 0.16, 0.36 * u, RED);
  f.add('lamp', twX, 0.975, twZ, 0.034, 0.034, 0.034, RED);

  // Little Fire Trucks on the South Apron
  drawEmergencyCar(f, -0.5 * u, 0.44 * u, RED, WHITE, RED, GOLD, true);
  drawEmergencyCar(f, -0.14 * u, 0.56 * u, RED, WHITE, RED, GOLD, true);
  if (lod === 0) {
    drawEmergencyCar(f, 0.24 * u, 0.44 * u, RED, WHITE, RED, GOLD, true);
    // Yellow apron bay lines
    for (const lx of [-0.68 * u, -0.32 * u, 0.04 * u, 0.4 * u]) {
      f.box(lx, 0.033, 0.48 * u, 0.018, 0.004, 0.74 * u, GOLD);
    }
    // Red fire hydrant & lamp posts
    f.add('cylinder', 0.62 * u, 0.065, 0.18 * u, 0.04, 0.07, 0.04, RED);
    f.add('lamp', 0.62 * u, 0.105, 0.18 * u, 0.03, 0.02, 0.03, WHITE);
    lampPost(f, -0.78 * u, 0.82 * u, 0.16);
    lampPost(f, 0.78 * u, 0.82 * u, 0.16);
  }
  f.tree(-0.8 * u, -0.76 * u, 0.34, 17);
  f.tree(0.78 * u, -0.78 * u, 0.34, 29);
}

/** 41: Police Precinct (2x2) with blue livery, communications mast, and patrol cars. */
function policePrecinct(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 2;

  // Precinct granite pad, motor-pool asphalt apron & corner planters
  f.add('paving', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, PAVER);
  f.add('asphalt', 0, 0.025, 0.52 * u, 1.82 * u, 0.012, 0.76 * u, ASPHALT);
  f.add('lawn', -0.78 * u, 0.024, -0.42 * u, 0.28 * u, 0.01, 0.92 * u, TURF);
  f.add('lawn', 0.78 * u, 0.024, -0.42 * u, 0.28 * u, 0.01, 0.92 * u, TURF);

  const bX = -0.04 * u;
  const bZ = -0.34 * u;
  const mastX = 0.44 * u;
  const mastZ = -0.4 * u;

  if (lod === 2) {
    f.add('house', bX, 0.24, bZ, 1.3 * u, 0.42, 0.64 * u, 0xe1e7ee);
    f.box(bX, 0.46, bZ, 1.34 * u, 0.06, 0.68 * u, POLICE_BLUE);
    f.add('house', -0.14 * u, 0.58, bZ - 0.04 * u, 0.74 * u, 0.18, 0.46 * u, POLICE_BLUE);
    f.add('cylinder', mastX, 0.84, mastZ, 0.04 * u, 0.72, 0.04 * u, 0xd8e0e6);
    f.add('lamp', mastX, 1.22, mastZ, 0.032, 0.032, 0.032, RED);
    drawEmergencyCar(f, -0.36 * u, 0.5 * u, WHITE, POLICE_BLUE, RED, 0x3ba8ff, false);
    drawEmergencyCar(f, 0.28 * u, 0.5 * u, WHITE, POLICE_BLUE, RED, 0x3ba8ff, false);
    return;
  }

  // Main Headquarters Block with bold blue livery bands
  f.add('house', bX, 0.24, bZ, 1.32 * u, 0.42, 0.64 * u, 0xe2e8ef);
  f.add('glass', bX, 0.22, bZ + 0.01 * u, 1.04 * u, 0.22, 0.655 * u, GLASS);
  f.box(bX, 0.46, bZ, 1.38 * u, 0.06, 0.7 * u, POLICE_BLUE);
  f.box(bX, 0.495, bZ, 1.34 * u, 0.018, 0.66 * u, WHITE);

  // Upper Command Tier
  f.add('house', -0.16 * u, 0.58, bZ - 0.04 * u, 0.78 * u, 0.18, 0.44 * u, POLICE_BLUE);
  f.add('glass', -0.16 * u, 0.58, bZ - 0.04 * u, 0.68 * u, 0.1, 0.455 * u, LIGHT_GLASS);
  f.box(-0.16 * u, 0.68, bZ - 0.04 * u, 0.82 * u, 0.024, 0.48 * u, WHITE);

  // Projecting Precinct Entrance Canopy & Blue Globes
  f.box(bX, 0.19, 0.04 * u, 0.48 * u, 0.045, 0.2 * u, POLICE_BLUE);
  f.box(bX, 0.22, 0.04 * u, 0.5 * u, 0.016, 0.22 * u, WHITE);
  f.add('light', bX, 0.11, -0.02 * u, 0.26 * u, 0.14, 0.016, 0xc7f2ff);
  if (lod === 0) {
    for (const sgn of [-1, 1]) {
      f.box(bX + sgn * 0.2 * u, 0.11, 0.11 * u, 0.032, 0.14, 0.032, SLATE);
      f.add('lamp', bX + sgn * 0.2 * u, 0.2, 0.11 * u, 0.034, 0.034, 0.034, 0x4cc4ff);
    }
    // Badge plaque accent above entrance canopy
    f.add(
      'cylinder',
      bX,
      0.34,
      bZ + 0.335 * u,
      0.11 * u,
      0.02,
      0.11 * u,
      GOLD,
      0,
      new T.Quaternion().setFromEuler(new T.Euler(Math.PI / 2, 0, 0)),
    );
  }

  // Tall Communications Mast (NE roof)
  f.box(mastX, 0.51, mastZ, 0.2 * u, 0.06, 0.2 * u, SLATE);
  f.add('cylinder', mastX, 0.86, mastZ, 0.038 * u, 0.66, 0.038 * u, 0xdbe3ea);
  f.box(mastX, 0.96, mastZ, 0.22 * u, 0.018, 0.018, WHITE);
  f.box(mastX, 1.08, mastZ, 0.14 * u, 0.016, 0.016, WHITE);
  f.add(
    'cone',
    mastX + 0.08 * u,
    0.96,
    mastZ + 0.04 * u,
    0.09,
    0.06,
    0.09,
    WHITE,
    0,
    new T.Quaternion().setFromEuler(new T.Euler(Math.PI / 2, 0, 0)),
  );
  f.add('lamp', mastX, 1.205, mastZ, 0.032, 0.032, 0.032, RED);
  if (lod === 0) {
    for (const [dx, dz] of [
      [-0.08 * u, -0.08 * u],
      [0.08 * u, -0.08 * u],
      [-0.08 * u, 0.08 * u],
      [0.08 * u, 0.08 * u],
    ]) {
      f.rod(mastX + dx, 0.54, mastZ + dz, mastX, 0.94, mastZ, 0.012, 0xa8b4bf);
    }
  }

  // Police Patrol Cars on the apron
  drawEmergencyCar(f, -0.46 * u, 0.5 * u, NAVY, WHITE, RED, 0x3ba8ff, false);
  drawEmergencyCar(f, 0.0 * u, 0.54 * u, NAVY, WHITE, RED, 0x3ba8ff, false);
  if (lod === 0) {
    drawEmergencyCar(f, 0.46 * u, 0.5 * u, NAVY, WHITE, RED, 0x3ba8ff, false);
    for (const lx of [-0.68 * u, -0.24 * u, 0.22 * u, 0.68 * u]) {
      f.box(lx, 0.033, 0.52 * u, 0.016, 0.004, 0.64 * u, WHITE);
    }
    lampPost(f, -0.8 * u, 0.82 * u, 0.16, 0xb8eeff);
    lampPost(f, 0.8 * u, 0.82 * u, 0.16, 0xb8eeff);
  }
  f.tree(-0.78 * u, -0.74 * u, 0.34, 21);
  f.tree(0.78 * u, -0.74 * u, 0.34, 37);
}

/** 42: Public Library (2x2) with twin reading wings, soaring glass atrium, and reading garden. */
function publicLibrary(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 2;

  // Reading garden lawn + sandstone garden paths
  f.add('lawn', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, 0x6ec04b);
  f.add('paving', 0, 0.024, 0.46 * u, 1.48 * u, 0.012, 0.84 * u, LIMESTONE);
  f.add('paving', 0, 0.025, 0.78 * u, 0.36 * u, 0.012, 0.38 * u, CREAM);

  const libZ = -0.3 * u;

  if (lod === 2) {
    for (const sgn of [-1, 1]) {
      f.add('house', sgn * 0.52 * u, 0.23, libZ, 0.46 * u, 0.4, 0.78 * u, CREAM);
    }
    f.add('glass', 0, 0.29, libZ, 0.62 * u, 0.52, 0.84 * u, GLASS);
    f.add('dome', 0, 0.64, libZ, 0.56 * u, 0.18, 0.74 * u, LIGHT_GLASS);
    f.add('cylinder', 0, 0.04, 0.56 * u, 0.38 * u, 0.03, 0.38 * u, POOL);
    f.tree(-0.76 * u, 0.74 * u, 0.42, 15);
    f.tree(0.76 * u, 0.74 * u, 0.42, 27);
    return;
  }

  // Twin Warm Limestone Reading Pavilions
  f.box(0, 0.055, libZ, 1.56 * u, 0.06, 0.88 * u, LIMESTONE);
  for (const sgn of [-1, 1]) {
    const wx = sgn * 0.52 * u;
    f.add('house', wx, 0.28, libZ, 0.46 * u, 0.4, 0.78 * u, CREAM);
    f.add('wood', wx, 0.495, libZ, 0.5 * u, 0.03, 0.84 * u, CEDAR);
    f.box(wx, 0.515, libZ, 0.44 * u, 0.015, 0.76 * u, SLATE);
    if (lod === 0) {
      for (let k = -2; k <= 2; k++) {
        f.box(wx + sgn * 0.235 * u, 0.28, libZ + k * 0.15 * u, 0.018, 0.38, 0.028, WHITE);
      }
    }
  }

  // Soaring Central Glass Atrium + Vaulted Skylight Dome
  f.add('glass', 0, 0.34, libZ, 0.62 * u, 0.52, 0.86 * u, GLASS);
  f.box(0, 0.61, libZ, 0.66 * u, 0.028, 0.9 * u, WHITE);
  f.add('dome', 0, 0.715, libZ, 0.54 * u, 0.19, 0.74 * u, LIGHT_GLASS);
  if (lod === 0) {
    for (const rx of [-0.2 * u, 0, 0.2 * u]) {
      f.box(rx, 0.34, libZ, 0.024, 0.54, 0.88 * u, WHITE);
    }
    f.add('light', 0, 0.22, libZ + 0.28 * u, 0.42 * u, 0.26, 0.22 * u, GLOW);
  }

  // Welcoming Entry Canopy & Steps
  f.add('wood', 0, 0.25, 0.2 * u, 0.46 * u, 0.026, 0.22 * u, CEDAR);
  f.box(0, 0.05, 0.2 * u, 0.48 * u, 0.04, 0.18 * u, WHITE);

  // Reading Garden: reflecting basin + open-book sculpture + flower beds
  const gZ = 0.56 * u;
  f.add('cylinder', 0, 0.045, gZ, 0.44 * u, 0.04, 0.44 * u, WHITE);
  f.add('cylinder', 0, 0.066, gZ, 0.36 * u, 0.012, 0.36 * u, POOL);
  f.box(0, 0.09, gZ, 0.1 * u, 0.06, 0.1 * u, LIMESTONE);
  // Stylized open-book sculpture on pedestal
  f.add('wedge', -0.042 * u, 0.135, gZ, 0.08 * u, 0.036, 0.1 * u, WHITE, Math.PI / 2);
  f.add('wedge', 0.042 * u, 0.135, gZ, 0.08 * u, 0.036, 0.1 * u, WHITE, -Math.PI / 2);

  if (lod === 0) {
    for (const sgn of [-1, 1]) {
      f.box(sgn * 0.48 * u, 0.048, gZ, 0.32 * u, 0.038, 0.16 * u, LIMESTONE);
      f.add('shrub', sgn * 0.48 * u, 0.08, gZ, 0.24 * u, 0.05, 0.11 * u, BLOOMS[sgn > 0 ? 2 : 1]);
      bench(f, sgn * 0.34 * u, 0.32 * u, true);
      lampPost(f, sgn * 0.22 * u, 0.84 * u, 0.15);
    }
  }
  f.tree(-0.78 * u, 0.74 * u, 0.42, 19);
  f.tree(0.78 * u, 0.74 * u, 0.42, 31);
  f.tree(-0.8 * u, -0.78 * u, 0.38, 47);
  f.tree(0.8 * u, -0.78 * u, 0.38, 61);
}

/** 43: Science Museum (3x3) with futuristic planetarium dome, sleek wings, and colorful sculpture. */
function scienceMuseum(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 3;

  // Granite plaza, perimeter lawn & reflecting pools
  f.add('lawn', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, TURF);
  f.add('paving', 0, 0.024, 0.04 * u, 2.74 * u, 0.012, 2.7 * u, 0xd4dbe2);

  const pX = 0.42 * u;
  const pZ = -0.34 * u;
  const wX = -0.68 * u;
  const wZ = -0.26 * u;

  if (lod === 2) {
    f.add('cylinder', pX, 0.15, pZ, 1.24 * u, 0.24, 1.24 * u, WHITE);
    f.add('dome', pX, 0.58, pZ, 1.16 * u, 0.64, 1.16 * u, 0xeef5fa);
    f.add(
      'cylinder',
      pX,
      0.42,
      pZ,
      1.38 * u,
      0.045,
      1.38 * u,
      CYAN,
      0,
      new T.Quaternion().setFromEuler(new T.Euler(0.22, 0, -0.18)),
    );
    f.add('house', wX, 0.25, wZ, 1.12 * u, 0.44, 0.96 * u, WHITE);
    f.add('glass', wX, 0.25, wZ + 0.14 * u, 0.96 * u, 0.28, 0.72 * u, GLASS);
    f.add('cylinder', -0.68 * u, 0.05, 0.76 * u, 0.48 * u, 0.05, 0.48 * u, WHITE);
    f.box(-0.68 * u, 0.24, 0.76 * u, 0.14 * u, 0.34, 0.14 * u, RED, 0.5);
    f.box(-0.62 * u, 0.26, 0.76 * u, 0.28 * u, 0.12, 0.12 * u, GOLD, -0.4);
    f.tree(-1.18 * u, 1.14 * u, 0.48, 23);
    f.tree(1.18 * u, 1.14 * u, 0.48, 41);
    return;
  }

  // Futuristic Planetarium Drum + Dome + Tilted Orbital Halo Ring
  f.add('cylinder', pX, 0.15, pZ, 1.28 * u, 0.24, 1.28 * u, WHITE);
  f.add('cylinder', pX, 0.22, pZ, 1.3 * u, 0.08, 1.3 * u, GLASS);
  f.add('dome', pX, 0.59, pZ, 1.18 * u, 0.66, 1.18 * u, 0xf2f7fb);
  const ringQ = new T.Quaternion().setFromEuler(new T.Euler(0.22, 0, -0.18));
  f.add('cylinder', pX, 0.42, pZ, 1.44 * u, 0.042, 1.44 * u, CYAN, 0, ringQ);
  if (lod === 0) {
    f.add('cylinder', pX, 0.93, pZ, 0.18 * u, 0.06, 0.18 * u, POLICE_BLUE);
    f.add('lamp', pX, 0.98, pZ, 0.045, 0.045, 0.045, LIGHT_GLASS);
    f.add('light', pX, 0.22, pZ, 1.24 * u, 0.045, 1.24 * u, 0xb8f6ff);
  }

  // Cantilevered Exhibition Wing + Glazed Skybridge + Observatory Dome
  f.add('glass', -0.1 * u, 0.26, -0.28 * u, 0.36 * u, 0.24, 0.36 * u, LIGHT_GLASS);
  f.add('house', wX, 0.25, wZ, 1.14 * u, 0.44, 0.96 * u, WHITE);
  f.add('glass', wX, 0.24, wZ + 0.08 * u, 1.0 * u, 0.28, 0.84 * u, GLASS);
  f.add('wedge', wX, 0.56, wZ, 1.18 * u, 0.18, 1.0 * u, POLICE_BLUE, Math.PI / 2);
  // Rooftop observatory dome
  f.add('cylinder', wX - 0.22 * u, 0.54, wZ - 0.18 * u, 0.34 * u, 0.12, 0.34 * u, CREAM);
  f.add('dome', wX - 0.22 * u, 0.68, wZ - 0.18 * u, 0.32 * u, 0.18, 0.32 * u, 0xe8eff4);

  // Entry Canopy & Twin Reflecting Pools
  f.add('wedge', 0.06 * u, 0.24, 0.34 * u, 0.72 * u, 0.08, 0.3 * u, CYAN);
  f.add('light', 0.06 * u, 0.12, 0.2 * u, 0.44 * u, 0.14, 0.02, 0xd8f8ff);
  for (const [px, pz, pw, pd] of [
    [0.72 * u, 0.68 * u, 0.88 * u, 0.52 * u],
    [0.06 * u, 0.92 * u, 0.34 * u, 0.42 * u],
  ]) {
    f.box(px, 0.032, pz, pw + 0.06, 0.016, pd + 0.06, WHITE);
    f.box(px, 0.038, pz, pw, 0.01, pd, POOL);
  }

  // Colorful Outdoor Abstract Kinetic Sculpture (SW Forecourt Plaza)
  const sx = -0.74 * u;
  const sz = 0.76 * u;
  f.add('cylinder', sx, 0.052, sz, 0.54 * u, 0.052, 0.54 * u, WHITE);
  f.add('cylinder', sx, 0.085, sz, 0.42 * u, 0.024, 0.42 * u, SLATE);
  f.add(
    'cone',
    sx - 0.06 * u,
    0.28,
    sz,
    0.14 * u,
    0.38,
    0.14 * u,
    RED,
    0,
    new T.Quaternion().setFromEuler(new T.Euler(0.18, 0, -0.24)),
  );
  f.box(
    sx + 0.06 * u,
    0.24,
    sz + 0.02 * u,
    0.11 * u,
    0.34,
    0.11 * u,
    POLICE_BLUE,
    0.45,
    new T.Quaternion().setFromEuler(new T.Euler(-0.25, 0.4, 0.32)),
  );
  f.box(sx, 0.34, sz - 0.04 * u, 0.28 * u, 0.09, 0.09 * u, GOLD, 0.6);
  f.add('shrub', sx + 0.11 * u, 0.42, sz + 0.06 * u, 0.12 * u, 0.12 * u, 0.12 * u, 0x35ba7a);
  if (lod === 0) {
    f.add('lamp', sx - 0.11 * u, 0.46, sz, 0.04, 0.04, 0.04, GOLD);
    bench(f, -0.34 * u, 0.86 * u, false);
    bench(f, 0.32 * u, 1.06 * u, true);
    lampPost(f, -0.22 * u, 1.24 * u, 0.18, 0xb8f6ff);
    lampPost(f, 0.34 * u, 1.24 * u, 0.18, 0xb8f6ff);
  }
  f.tree(-1.2 * u, 1.18 * u, 0.46, 17);
  f.tree(1.2 * u, 1.18 * u, 0.46, 29);
  f.tree(-1.2 * u, -1.16 * u, 0.44, 43);
  f.tree(1.2 * u, -1.16 * u, 0.44, 59);
}

/** 44: Stadium (4x4) with multi-tiered oval seating bowl, cantilevered roof, floodlights, and soccer pitch. */
function stadium(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 4;

  // Exterior granite concourse plaza & landscaped corner lawns
  f.add('lawn', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, TURF);
  f.add('paving', 0, 0.022, 0, size - 0.24, 0.012, size - 0.24, PAVER);

  // Lush Green Soccer Pitch centered at (0, 0)
  const pitchW = 1.9 * u;
  const pitchD = 1.18 * u;
  f.add('lawn', 0, 0.032, 0, 2.24 * u, 0.022, 1.48 * u, 0x449a40);
  if (lod === 2) {
    f.add('lawn', 0, 0.045, 0, pitchW, 0.008, pitchD, 0x5cc750);
  } else {
    const stripes = lod === 0 ? 9 : 5;
    const sw = pitchW / stripes;
    for (let i = 0; i < stripes; i++) {
      f.add(
        'lawn',
        -pitchW * 0.5 + (i + 0.5) * sw,
        0.045,
        0,
        sw * 0.99,
        0.008,
        pitchD,
        i % 2 === 0 ? 0x54bc48 : 0x67cf56,
      );
    }
  }

  // Crisp White Pitch Lines & Soccer Goals
  f.box(0, 0.051, -pitchD * 0.48, pitchW * 0.96, 0.004, 0.018 * u, WHITE);
  f.box(0, 0.051, pitchD * 0.48, pitchW * 0.96, 0.004, 0.018 * u, WHITE);
  f.box(-pitchW * 0.48, 0.051, 0, 0.018 * u, 0.004, pitchD * 0.96, WHITE);
  f.box(pitchW * 0.48, 0.051, 0, 0.018 * u, 0.004, pitchD * 0.96, WHITE);
  f.box(0, 0.051, 0, 0.016 * u, 0.004, pitchD * 0.96, WHITE);
  if (lod < 2) {
    const circlePts = lod === 0 ? 12 : 8;
    const cr = 0.2 * u;
    for (let i = 0; i < circlePts; i++) {
      const a = ((i + 0.5) / circlePts) * Math.PI * 2;
      f.box(Math.cos(a) * cr, 0.051, Math.sin(a) * cr, 0.018 * u, 0.004, 0.12 * u, WHITE, -a);
    }
    // Penalty boxes & goal frames
    for (const sgn of [-1, 1]) {
      const gx = sgn * pitchW * 0.48;
      f.box(gx - sgn * 0.16 * u, 0.051, 0, 0.016 * u, 0.004, 0.52 * u, WHITE);
      f.box(gx - sgn * 0.08 * u, 0.051, -0.26 * u, 0.16 * u, 0.004, 0.016 * u, WHITE);
      f.box(gx - sgn * 0.08 * u, 0.051, 0.26 * u, 0.16 * u, 0.004, 0.016 * u, WHITE);
      f.box(gx, 0.08, -0.1 * u, 0.014 * u, 0.055, 0.014 * u, WHITE);
      f.box(gx, 0.08, 0.1 * u, 0.014 * u, 0.055, 0.014 * u, WHITE);
      f.box(gx, 0.106, 0, 0.014 * u, 0.014, 0.21 * u, WHITE);
    }
  }

  // Multi-Tiered Oval Stadium Bowl (segmented around the open pitch)
  const segs = lod === 0 ? 24 : lod === 1 ? 16 : 12;
  const tiers =
    lod === 2
      ? [{ rx: 1.46 * u, rz: 1.06 * u, d: 0.44 * u, h: 0.36, y: 0.2, col: WHITE }]
      : [
          { rx: 1.24 * u, rz: 0.86 * u, d: 0.22 * u, h: 0.14, y: 0.095, col: POLICE_BLUE },
          { rx: 1.43 * u, rz: 1.05 * u, d: 0.24 * u, h: 0.26, y: 0.155, col: RED },
          { rx: 1.62 * u, rz: 1.24 * u, d: 0.24 * u, h: 0.4, y: 0.225, col: 0xe6ecf2 },
        ];

  for (let i = 0; i < segs; i++) {
    const t = ((i + 0.5) / segs) * Math.PI * 2;
    const cs = Math.cos(t);
    const sn = Math.sin(t);
    for (const tr of tiers) {
      const tx = -tr.rx * sn;
      const tz = tr.rz * cs;
      const angle = Math.atan2(-tz, tx);
      const segW = (Math.PI * 2 * Math.hypot(tr.rx * sn, tr.rz * cs)) / segs;
      f.box(tr.rx * cs, tr.y, tr.rz * sn, segW * 1.15, tr.h, tr.d, tr.col, angle);
    }
    if (lod < 2) {
      const rxR = 1.45 * u;
      const rzR = 1.07 * u;
      const tx = -rxR * sn;
      const tz = rzR * cs;
      const angle = Math.atan2(-tz, tx);
      const segW = (Math.PI * 2 * Math.hypot(rxR * sn, rzR * cs)) / segs;
      f.box(rxR * cs, 0.44, rzR * sn, segW * 1.16, 0.036, 0.46 * u, WHITE, angle);
      f.box(rxR * cs, 0.462, rzR * sn, segW * 1.14, 0.016, 0.4 * u, CYAN, angle);
      if (lod === 0 && i % 2 === 0) {
        const fx = 1.72 * u * cs;
        const fz = 1.34 * u * sn;
        f.box(fx, 0.24, fz, 0.05 * u, 0.42, 0.06 * u, SLATE, angle);
      }
    }
  }

  // 4 Corner Stadium Floodlight Pylons
  if (lod < 2) {
    for (const sx of [-1, 1]) {
      for (const sz of [-1, 1]) {
        const lx = sx * 1.46 * u;
        const lz = sz * 1.12 * u;
        f.add('cylinder', lx, 0.48, lz, 0.06 * u, 0.88, 0.06 * u, SLATE);
        f.box(lx, 0.94, lz, 0.18 * u, 0.09, 0.08 * u, DARK, Math.atan2(sz, sx));
        if (lod === 0) {
          f.add(
            'light',
            lx - sx * 0.03 * u,
            0.94,
            lz - sz * 0.03 * u,
            0.14 * u,
            0.07,
            0.05 * u,
            0xfff7d4,
            Math.atan2(sz, sx),
          );
        }
      }
    }
  }

  // Corner trees & plaza lamps
  for (const sx of [-1, 1]) {
    for (const sz of [-1, 1]) {
      f.tree(sx * 1.72 * u, sz * 1.72 * u, 0.46, 30 + sx * 7 + sz * 13);
      if (lod === 0) lampPost(f, sx * 1.78 * u, sz * 0.42 * u, 0.16);
    }
  }
}

function drawGiraffe(f: CivicFrame, lx: number, lz: number, angle = 0.4, spotted = true): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const px = (dx: number, dz: number): number => lx + dx * c + dz * s;
  const pz = (dx: number, dz: number): number => lz - dx * s + dz * c;
  const bodyCol = 0xefa635;
  f.box(lx, 0.09, lz, 0.048, 0.044, 0.09, bodyCol, angle);
  f.box(px(0, 0.036), 0.16, pz(0, 0.036), 0.024, 0.12, 0.024, bodyCol, angle);
  f.box(px(0, 0.048), 0.222, pz(0, 0.048), 0.026, 0.022, 0.044, bodyCol, angle);
  for (const dx of [-0.015, 0.015]) {
    for (const dz of [-0.032, 0.032]) {
      f.box(px(dx, dz), 0.054, pz(dx, dz), 0.012, 0.048, 0.012, bodyCol, angle);
    }
  }
  if (spotted) {
    f.box(lx, 0.094, lz, 0.052, 0.022, 0.032, 0x844c24, angle);
  }
}

function drawElephant(
  f: CivicFrame,
  lx: number,
  lz: number,
  scale = 1,
  angle = -0.5,
  details = true,
): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const px = (dx: number, dz: number): number => lx + dx * c + dz * s;
  const pz = (dx: number, dz: number): number => lz - dx * s + dz * c;
  const gray = 0x84909b;
  const y = 0.032 + 0.05 * scale;
  f.box(lx, y, lz, 0.08 * scale, 0.068 * scale, 0.115 * scale, gray, angle);
  f.box(
    px(0, 0.062 * scale),
    y + 0.01 * scale,
    pz(0, 0.062 * scale),
    0.062 * scale,
    0.058 * scale,
    0.058 * scale,
    gray,
    angle,
  );
  f.box(
    px(0, 0.092 * scale),
    y - 0.012 * scale,
    pz(0, 0.092 * scale),
    0.02 * scale,
    0.052 * scale,
    0.02 * scale,
    gray,
    angle,
  );
  if (details) {
    f.box(
      px(0, 0.045 * scale),
      y + 0.016 * scale,
      pz(0, 0.045 * scale),
      0.11 * scale,
      0.048 * scale,
      0.014 * scale,
      0x9aa6b1,
      angle,
    );
    for (const dx of [-0.026 * scale, 0.026 * scale]) {
      for (const dz of [-0.04 * scale, 0.04 * scale]) {
        f.box(
          px(dx, dz),
          0.032 + 0.016 * scale,
          pz(dx, dz),
          0.02 * scale,
          0.032 * scale,
          0.02 * scale,
          gray,
          angle,
        );
      }
    }
  }
}

function drawPenguin(f: CivicFrame, lx: number, yBase: number, lz: number, angle = 0): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  f.add('cylinder', lx, yBase + 0.028, lz, 0.03, 0.054, 0.03, 0x202731);
  f.box(lx + 0.008 * s, yBase + 0.026, lz + 0.008 * c, 0.018, 0.038, 0.018, WHITE, angle);
  f.box(lx + 0.018 * s, yBase + 0.045, lz + 0.018 * c, 0.01, 0.008, 0.016, 0xf27d24, angle);
}

function drawFlamingo(f: CivicFrame, lx: number, yBase: number, lz: number, angle = 0.2): void {
  const pink = 0xf46898;
  f.box(lx, yBase + 0.022, lz, 0.008, 0.044, 0.008, 0xf7a2be);
  f.box(lx, yBase + 0.048, lz, 0.024, 0.022, 0.038, pink, angle);
  f.box(
    lx + Math.sin(angle) * 0.016,
    yBase + 0.072,
    lz + Math.cos(angle) * 0.016,
    0.01,
    0.034,
    0.01,
    pink,
    angle,
  );
}

/** 45: Zoo (3x3) with paths, themed animal enclosures, and original tiny animals. */
function zoo(f: CivicFrame): void {
  const { size, lod } = f;
  const u = size / 3;

  // Lush park lawn + cross-axial sandstone paths + central fountain plaza
  f.add('lawn', 0, 0.01, 0, size - 0.03, 0.02, size - 0.03, 0x70c34c);
  f.add('paving', 0, 0.024, 0, 0.24 * u, 0.012, size - 0.05, 0xeedcb9);
  f.add('paving', 0, 0.025, 0, size - 0.05, 0.012, 0.24 * u, 0xeedcb9);
  f.add('cylinder', 0, 0.026, 0, 0.64 * u, 0.014, 0.64 * u, 0xf2e3c5);

  // Central Plaza Fountain & Entrance Gatehouse
  f.add('cylinder', 0, 0.046, 0, 0.36 * u, 0.04, 0.36 * u, WHITE);
  f.add('cylinder', 0, 0.068, 0, 0.29 * u, 0.012, 0.29 * u, POOL);
  f.add('cylinder', 0, 0.11, 0, 0.055 * u, 0.08, 0.055 * u, WHITE);

  // Welcome Zoo Gatehouse (South entrance)
  f.box(-0.22 * u, 0.11, 1.36 * u, 0.08 * u, 0.18, 0.08 * u, LIMESTONE);
  f.box(0.22 * u, 0.11, 1.36 * u, 0.08 * u, 0.18, 0.08 * u, LIMESTONE);
  f.add('wood', 0, 0.21, 1.36 * u, 0.58 * u, 0.032, 0.16 * u, CEDAR);
  f.add('gable', 0, 0.27, 1.36 * u, 0.62 * u, 0.09, 0.2 * u, RED);

  // Quadrant Enclosures: NW Savanna, NE Elephant, SE Penguin Cove, SW Flamingo Aviary
  const nwX = -0.78 * u;
  const nwZ = -0.78 * u;
  const neX = 0.78 * u;
  const neZ = -0.78 * u;
  const seX = 0.78 * u;
  const seZ = 0.76 * u;
  const swX = -0.78 * u;
  const swZ = 0.76 * u;

  // Enclosure bases & water features
  f.add('sand', nwX, 0.025, nwZ, 1.02 * u, 0.014, 1.02 * u, 0xe4c988);
  f.box(nwX + 0.24 * u, 0.034, nwZ + 0.24 * u, 0.34 * u, 0.008, 0.28 * u, POOL);

  f.add('sand', neX, 0.025, neZ, 1.02 * u, 0.014, 1.02 * u, 0xd4ba8b);
  f.box(neX - 0.18 * u, 0.034, neZ + 0.22 * u, 0.44 * u, 0.008, 0.36 * u, POOL);

  f.add('paving', seX, 0.025, seZ, 1.02 * u, 0.014, 0.98 * u, 0xdde8ef);
  f.box(seX, 0.034, seZ, 0.88 * u, 0.01, 0.84 * u, POOL);
  f.box(seX + 0.18 * u, 0.058, seZ - 0.16 * u, 0.38 * u, 0.044, 0.34 * u, 0xf2f8fc);
  f.box(seX - 0.18 * u, 0.05, seZ + 0.2 * u, 0.28 * u, 0.028, 0.24 * u, 0xe2f2fa);

  f.box(swX, 0.026, swZ, 0.96 * u, 0.012, 0.94 * u, 0x5ab248);
  f.box(swX + 0.1 * u, 0.034, swZ + 0.08 * u, 0.66 * u, 0.01, 0.62 * u, POOL);
  // Tropical Aviary Dome in SW corner
  f.add('cylinder', swX - 0.26 * u, 0.075, swZ - 0.26 * u, 0.38 * u, 0.09, 0.38 * u, CREAM);
  f.add('dome', swX - 0.26 * u, 0.21, swZ - 0.26 * u, 0.36 * u, 0.2, 0.36 * u, LIGHT_GLASS);

  if (lod === 2) {
    drawGiraffe(f, nwX - 0.16 * u, nwZ - 0.1 * u, 0.4, false);
    drawElephant(f, neX + 0.12 * u, neZ - 0.12 * u, 1.1, -0.5, false);
    drawPenguin(f, seX + 0.18 * u, 0.08, seZ - 0.14 * u, 0.2);
    f.tree(nwX - 0.28 * u, nwZ - 0.28 * u, 0.46, 17);
    f.tree(neX + 0.28 * u, neZ - 0.28 * u, 0.46, 31);
    return;
  }

  // Savanna acacia tree & boulders + Giraffes
  f.add('cylinder', nwX - 0.26 * u, 0.14, nwZ - 0.24 * u, 0.036 * u, 0.24, 0.036 * u, 0x7d5638);
  f.add('bush', nwX - 0.26 * u, 0.27, nwZ - 0.24 * u, 0.38 * u, 0.1, 0.38 * u, 0x6cb03e);
  drawGiraffe(f, nwX + 0.08 * u, nwZ - 0.18 * u, 0.5, lod === 0);
  drawGiraffe(f, nwX - 0.14 * u, nwZ + 0.18 * u, -0.8, lod === 0);

  // Elephants & boulders
  f.add('shrub', neX + 0.26 * u, 0.065, neZ - 0.28 * u, 0.2 * u, 0.1, 0.18 * u, 0x8f969e);
  drawElephant(f, neX + 0.1 * u, neZ - 0.06 * u, 1.1, -0.6, lod === 0);
  if (lod === 0) drawElephant(f, neX + 0.24 * u, neZ + 0.16 * u, 0.72, -1.1, true);

  // Penguins on ice ledges
  drawPenguin(f, seX + 0.14 * u, 0.08, seZ - 0.18 * u, 0.3);
  drawPenguin(f, seX + 0.26 * u, 0.08, seZ - 0.08 * u, -0.4);
  if (lod === 0) {
    drawPenguin(f, seX - 0.16 * u, 0.064, seZ + 0.18 * u, 0.8);
    drawPenguin(f, seX - 0.24 * u, 0.064, seZ + 0.24 * u, 0.1);
  }

  // Flamingos in lagoon
  drawFlamingo(f, swX + 0.08 * u, 0.038, swZ + 0.06 * u, 0.4);
  drawFlamingo(f, swX + 0.24 * u, 0.038, swZ - 0.04 * u, -0.7);
  if (lod === 0) {
    drawFlamingo(f, swX + 0.18 * u, 0.038, swZ + 0.22 * u, 1.2);
    // Low timber fence posts along inner path corners & zebra
    f.box(nwX + 0.22 * u, 0.062, nwZ - 0.02 * u, 0.034, 0.034, 0.068, WHITE, 0.3);
    f.box(nwX + 0.22 * u, 0.064, nwZ - 0.02 * u, 0.036, 0.036, 0.02, DARK, 0.3);
    for (const [qx, qz] of [
      [nwX, nwZ],
      [neX, neZ],
      [seX, seZ],
      [swX, swZ],
    ]) {
      f.box(qx, 0.044, qz + 0.51 * u, 1.0 * u, 0.032, 0.02, CEDAR);
      f.box(qx, 0.044, qz - 0.51 * u, 1.0 * u, 0.032, 0.02, CEDAR);
    }
    f.add('lamp', 0, 0.165, 0, 0.036, 0.036, 0.036, 0xb5f8ff);
    if (size >= 5) {
      // Extra wildlife, shade trees, and a visitor cafe pavilion for 5x5 / 6x6 zoos.
      drawGiraffe(f, nwX - 0.3 * u, nwZ + 0.02 * u, 1.1, true);
      drawElephant(f, neX - 0.22 * u, neZ - 0.22 * u, 0.95, 0.5, true);
      drawPenguin(f, seX + 0.04 * u, 0.08, seZ - 0.22 * u, -0.9);
      drawFlamingo(f, swX - 0.04 * u, 0.038, swZ + 0.2 * u, 0.2);
      // North visitor pavilion / cafe
      f.add('wood', 0, 0.12, -1.28 * u, 0.44 * u, 0.18, 0.22 * u, CREAM);
      f.add('gable', 0, 0.26, -1.28 * u, 0.5 * u, 0.11, 0.28 * u, 0x2f7d6d);
      for (const s of [-1, 1]) {
        f.tree(s * 1.34 * u, -0.45 * u, 0.52, 41 + s * 7);
        f.tree(s * 1.34 * u, 0.45 * u, 0.48, 59 + s * 5);
        f.tree(s * 0.52 * u, -1.34 * u, 0.5, 73 + s * 3);
      }
    }
    bench(f, -0.26 * u, 0.22 * u, false);
    bench(f, 0.26 * u, -0.22 * u, false);
    lampPost(f, -0.15 * u, 0.96 * u, 0.15);
    lampPost(f, 0.15 * u, 0.96 * u, 0.15);
  }

  f.tree(-1.26 * u, -1.26 * u, 0.42, 17);
  f.tree(1.26 * u, -1.26 * u, 0.42, 31);
  f.tree(1.26 * u, 1.24 * u, 0.4, 47);
  f.tree(-1.26 * u, 1.24 * u, 0.4, 61);
}

/** Builds original civic & cultural landmark campuses (kinds 38..45). */
export function civic(
  b: RecipeBuilder,
  x: number,
  z: number,
  size = 2,
  kind = 38,
  lod = 0,
  tree: TreeFn | null = null,
): void {
  const f = makeFrame(b, x, z, size, lod, tree);
  if (kind === 38) cityHall(f);
  else if (kind === 39) hospital(f);
  else if (kind === 40) fireStation(f);
  else if (kind === 41) policePrecinct(f);
  else if (kind === 42) publicLibrary(f);
  else if (kind === 43) scienceMuseum(f);
  else if (kind === 44) stadium(f);
  else if (kind === 45) zoo(f);
  else drawMonument(b, x, z, size, kind, lod, tree);
}
