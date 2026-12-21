import * as T from 'three';
import { hash, terrainFor } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';

type BankFn = (x: number, z: number) => number;

export interface LandmarkTerrain {
  bank: BankFn;
}

interface LandmarkFrame {
  b: RecipeBuilder;
  x: number;
  z: number;
  size: number;
  half: number;
  lod: number;
  pt: (lx: number, y: number, lz: number) => T.Vector3;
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
const CREAM = 0xf4ecda;
const TRIM = 0xe2e7df;
const SLATE = 0x3b4d5e;
const DARK_STEEL = 0x2c3642;
const ASPHALT = 0x3c4554;
const PAVER = 0xbec3c7;
const TURF = 0x5db048;
const CEDAR = 0xc2844c;
const BRICK = 0xc45e42;
const RED = 0xe84b27;
const GOLD = 0xf2b534;
const TEAL = 0x2894aa;
const GLASS = 0x3596b4;
const GLOW = 0xffe9a6;
const UP = new T.Vector3(0, 1, 0);

const CONTAINERS = [0xe45238, 0x258db5, 0xf2ab2e, 0x36a273, 0x3f69a8, 0xd87028];
const PARASOLS = [0xe8533b, 0x2692c2, 0xf4b62c, 0x36ad8a, 0xe86fa0];
const TOWELS = [0x38bdd4, 0xf46d58, 0xffd54a, 0x57c785, 0xf085b2, 0xf79948];

const SHORE_YAW = [Math.PI / 2, 0, -Math.PI / 2, Math.PI];

function makeFrame(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  tree: TreeFn | null,
  shore: number,
): LandmarkFrame {
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  const yaw = SHORE_YAW[shore & 3] ?? 0;
  const c = Math.round(Math.cos(yaw));
  const s = Math.round(Math.sin(yaw));
  const shoreQ = new T.Quaternion().setFromAxisAngle(UP, yaw);

  const wx = (lx: number, lz: number): number => cx + lx * c + lz * s;
  const wz = (lx: number, lz: number): number => cz - lx * s + lz * c;
  const pt = (lx: number, y: number, lz: number): T.Vector3 =>
    new T.Vector3(wx(lx, lz), y, wz(lx, lz));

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
  ): void => {
    if (rot) {
      b.add(shape, wx(lx, lz), y, wz(lx, lz), w, h, d, color, 0, shoreQ.clone().multiply(rot));
    } else {
      b.add(shape, wx(lx, lz), y, wz(lx, lz), w, h, d, color, yaw + angle);
    }
  };

  return {
    b,
    x,
    z,
    size,
    half: size * 0.5,
    lod,
    pt,
    add,
    box: (lx, y, lz, w, h, d, color, angle = 0, rot = null) =>
      add('box', lx, y, lz, w, h, d, color, angle, rot),
    rod: (ax, ay, az, bx, by, bz, diam, color) =>
      b.rod(pt(ax, ay, az), pt(bx, by, bz), diam, color),
    tree: (lx, lz, scale, seed) => {
      if (tree)
        tree(
          b,
          wx(lx, lz),
          wz(lx, lz),
          scale,
          hash(x + Math.round(lx * 7), z + Math.round(lz * 7), seed),
          lod,
        );
    },
  };
}

function drawContainer(
  f: LandmarkFrame,
  lx: number,
  y: number,
  lz: number,
  w: number,
  h: number,
  d: number,
  color: number,
  angle = 0,
): void {
  f.add('siding', lx, y, lz, w, h, d, color, angle);
  if (f.lod === 0) {
    const dx = Math.cos(angle) * (w * 0.495);
    const dz = -Math.sin(angle) * (w * 0.495);
    f.box(lx + dx, y, lz + dz, 0.014, h * 0.86, d * 0.82, DARK_STEEL, angle);
  }
}

function drawContainerStack(
  f: LandmarkFrame,
  lx: number,
  lz: number,
  cols: number,
  rows: number,
  levels: number,
  seed: number,
  cw = 0.25,
  ch = 0.095,
  cd = 0.12,
): void {
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const cx = lx + (c - (cols - 1) * 0.5) * (cw + 0.04);
      const cz = lz + (r - (rows - 1) * 0.5) * (cd + 0.04);
      const h = hash(f.x + c * 3, f.z + r * 5, seed);
      const stack = f.lod === 2 ? Math.max(1, levels - 1) : 1 + Math.floor(h * levels);
      for (let k = 0; k < stack; k++) {
        const col = CONTAINERS[Math.floor(hash(c + k * 7, r + f.x, seed + k) * CONTAINERS.length)];
        drawContainer(f, cx, 0.045 + (k + 0.5) * ch, cz, cw, ch * 0.94, cd, col);
      }
    }
  }
}

function drawForklift(
  f: LandmarkFrame,
  lx: number,
  lz: number,
  angle: number,
  hasCrate: boolean,
): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const px = (dx: number, dz: number): number => lx + dx * c + dz * s;
  const pz = (dx: number, dz: number): number => lz - dx * s + dz * c;

  if (f.lod === 2) {
    f.box(lx, 0.07, lz, 0.13, 0.08, 0.08, GOLD, angle);
    return;
  }

  // Chassis, rear counterweight, overhead guard
  f.box(px(-0.01, 0), 0.062, pz(-0.01, 0), 0.11, 0.042, 0.076, GOLD, angle);
  f.box(px(-0.052, 0), 0.074, pz(-0.052, 0), 0.036, 0.052, 0.074, DARK_STEEL, angle);
  f.box(px(0, 0), 0.118, pz(0, 0), 0.075, 0.012, 0.068, DARK_STEEL, angle);

  // Wheels, mast, forks, and optional wooden pallet crate
  if (f.lod === 0) {
    const wheelQ = new T.Quaternion().setFromEuler(new T.Euler(Math.PI / 2, angle, 0, 'YXZ'));
    for (const wx of [-0.04, 0.032]) {
      for (const wz of [-0.038, 0.038]) {
        f.add('cylinder', px(wx, wz), 0.042, pz(wx, wz), 0.026, 0.016, 0.026, 0x1b2128, 0, wheelQ);
      }
    }
    for (const ox of [-0.028, 0.028]) {
      for (const oz of [-0.026, 0.026]) {
        f.box(px(ox, oz), 0.095, pz(ox, oz), 0.008, 0.045, 0.008, DARK_STEEL, angle);
      }
    }
  }
  f.box(px(0.055, 0), 0.105, pz(0.055, 0), 0.014, 0.13, 0.052, DARK_STEEL, angle);
  f.box(px(0.088, 0), 0.048, pz(0.088, 0), 0.056, 0.008, 0.044, 0x9aa4ad, angle);
  if (hasCrate) {
    f.add('wood', px(0.092, 0), 0.058, pz(0.092, 0), 0.058, 0.012, 0.058, CEDAR, angle);
    f.box(px(0.092, 0), 0.084, pz(0.092, 0), 0.046, 0.04, 0.046, 0xd88848, angle);
  }
}

function drawGantryCrane(
  f: LandmarkFrame,
  lx: number,
  shoreZ: number,
  height: number,
  boomOut: number,
  boomBack: number,
  accentCol: number,
): void {
  const railZ0 = shoreZ - 0.52;
  const railZ1 = shoreZ - 0.14;
  const midZ = (railZ0 + railZ1) * 0.5;
  const spanX = 0.22;
  const boomZ = (shoreZ + boomOut + (shoreZ - boomBack)) * 0.5;
  const boomLen = boomOut + boomBack;

  if (f.lod === 2) {
    for (const dx of [-0.1, 0.1]) {
      f.box(lx + dx, height * 0.5, midZ, 0.04, height, 0.36, accentCol);
    }
    f.box(lx, height * 0.72, boomZ, 0.26, 0.05, boomLen, accentCol);
    return;
  }

  // Portal legs & sill beams
  for (const dx of [-spanX * 0.5, spanX * 0.5]) {
    f.box(lx + dx, 0.068, midZ, 0.038, 0.04, 0.44, DARK_STEEL);
    f.rod(lx + dx, 0.08, railZ0, lx + dx, height, midZ - 0.11, 0.03, accentCol);
    f.rod(lx + dx, 0.08, railZ1, lx + dx, height, midZ + 0.11, 0.03, accentCol);
    if (f.lod === 0) {
      f.rod(lx + dx, 0.08, railZ0, lx + dx, height * 0.65, railZ1, 0.014, WHITE);
      f.rod(lx + dx, 0.08, railZ1, lx + dx, height * 0.65, railZ0, 0.014, WHITE);
    }
  }

  // Crossbeams, machinery house & cantilevered waterside boom
  const beamY = height * 0.72;
  f.box(lx, height, midZ, spanX + 0.04, 0.036, 0.25, accentCol);
  f.box(lx, height + 0.04, midZ - 0.06, 0.16, 0.07, 0.16, WHITE);
  for (const dx of [-0.075, 0.075]) {
    f.box(lx + dx, beamY, boomZ, 0.026, 0.038, boomLen, accentCol);
  }
  f.box(lx, beamY + 0.022, midZ, spanX + 0.03, 0.024, 0.26, WHITE);

  // Apex stay rods & hoist trolley + suspended container
  f.rod(
    lx - 0.075,
    height,
    midZ,
    lx - 0.075,
    beamY + 0.02,
    shoreZ + boomOut - 0.06,
    0.013,
    DARK_STEEL,
  );
  f.rod(
    lx + 0.075,
    height,
    midZ,
    lx + 0.075,
    beamY + 0.02,
    shoreZ + boomOut - 0.06,
    0.013,
    DARK_STEEL,
  );
  f.rod(
    lx - 0.075,
    height,
    midZ,
    lx - 0.075,
    beamY + 0.02,
    shoreZ - boomBack + 0.06,
    0.013,
    DARK_STEEL,
  );
  f.rod(
    lx + 0.075,
    height,
    midZ,
    lx + 0.075,
    beamY + 0.02,
    shoreZ - boomBack + 0.06,
    0.013,
    DARK_STEEL,
  );

  const trolleyZ = shoreZ + boomOut * 0.48;
  f.box(lx, beamY - 0.025, trolleyZ, 0.14, 0.032, 0.1, WHITE);
  f.add('glass', lx, beamY - 0.06, trolleyZ + 0.03, 0.065, 0.042, 0.055, GLASS);
  if (f.lod === 0) {
    f.rod(lx - 0.05, beamY - 0.03, trolleyZ, lx - 0.05, 0.36, trolleyZ, 0.008, DARK_STEEL);
    f.rod(lx + 0.05, beamY - 0.03, trolleyZ, lx + 0.05, 0.36, trolleyZ, 0.008, DARK_STEEL);
    f.box(lx, 0.355, trolleyZ, 0.13, 0.018, 0.07, GOLD);
    drawContainer(f, lx, 0.305, trolleyZ, 0.22, 0.085, 0.1, 0x2692b8);
    f.add('lamp', lx, height + 0.095, midZ, 0.028, 0.028, 0.028, RED);
  }
}

function drawFreighter(
  f: LandmarkFrame,
  lx: number,
  lz: number,
  length: number,
  beam: number,
): void {
  const hullLen = length * 0.8;
  const bowLen = length * 0.22;
  const bowX = lx + hullLen * 0.5 + bowLen * 0.5;
  const bowQ = new T.Quaternion().setFromEuler(new T.Euler(0, 0, -Math.PI / 2));

  // Lower red-oxide hull + navy freeboard + sharp vertical-stem bow
  f.box(lx, -0.18, lz, hullLen, 0.065, beam, 0xbd3e2f);
  f.box(lx, -0.115, lz, hullLen, 0.085, beam, 0x223b54);
  f.add('gable', bowX, -0.18, lz, 0.065, bowLen, beam, 0xbd3e2f, 0, bowQ);
  f.add('gable', bowX, -0.115, lz, 0.085, bowLen, beam, 0x223b54, 0, bowQ);
  f.box(lx, -0.068, lz, hullLen - 0.03, 0.016, beam * 0.94, 0x5c6672);

  // Aft superstructure, bridge wings & funnel
  const aftX = lx - hullLen * 0.38;
  f.box(aftX, 0.01, lz, 0.22, 0.15, beam * 0.84, WHITE);
  f.box(aftX + 0.02, 0.11, lz, 0.16, 0.065, beam * 0.96, WHITE);
  f.add(f.lod === 0 ? 'light' : 'glass', aftX + 0.03, 0.112, lz, 0.15, 0.032, beam * 0.82, GLOW);
  f.add('cylinder', aftX - 0.07, 0.13, lz, 0.06, 0.1, 0.07, RED);
  if (f.lod < 2) {
    f.add('cylinder', aftX - 0.07, 0.185, lz, 0.062, 0.024, 0.072, DARK_STEEL);
    f.rod(aftX + 0.02, 0.145, lz, aftX + 0.02, 0.26, lz, 0.012, WHITE);
    if (f.lod === 0) {
      f.box(aftX + 0.02, 0.22, lz, 0.012, 0.012, 0.09, WHITE);
      f.add('lamp', aftX + 0.02, 0.275, lz, 0.024, 0.024, 0.024, WHITE);
      f.box(lx + hullLen * 0.48, -0.055, lz, 0.08, 0.03, beam * 0.72, WHITE);
    }
  }

  // Deck cargo containers
  const bays = length > 1.7 ? 4 : 3;
  const startX = aftX + 0.26;
  const cw = 0.24;
  for (let b = 0; b < bays; b++) {
    for (const dz of [-beam * 0.22, beam * 0.22]) {
      const tiers = f.lod === 2 ? 1 : 1 + ((b + (dz > 0 ? 1 : 0)) % 2);
      for (let t = 0; t < tiers; t++) {
        const col = CONTAINERS[(b * 2 + t + (dz > 0 ? 3 : 0)) % CONTAINERS.length];
        f.box(startX + b * (cw + 0.025), -0.022 + t * 0.068, lz + dz, cw, 0.064, beam * 0.38, col);
      }
    }
  }
}

function seaport(f: LandmarkFrame): void {
  const { size, half, lod } = f;
  // Concrete quay deck & seawall skirt descending below water on all 4 sides
  f.add('paving', 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, 0xb2b8be);
  f.box(0, -0.14, 0, size - 0.06, 0.28, size - 0.06, 0x7e8790);
  f.add('asphalt', 0, 0.052, -half + 0.18, size - 0.08, 0.008, 0.26, ASPHALT);

  // Quay rail & edge safety striping
  if (lod < 2) {
    f.box(0, 0.053, half - 0.14, size - 0.1, 0.008, 0.024, DARK_STEEL);
    f.box(0, 0.053, half - 0.52, size - 0.1, 0.008, 0.024, DARK_STEEL);
    f.box(0, 0.053, half - 0.04, size - 0.08, 0.008, 0.036, GOLD);
  }

  // Piers jutting slightly over water edge & moored container freighter(s)
  const pierXs =
    size >= 6
      ? [-half + 0.28, 0, half - 0.28]
      : size >= 3
        ? [-half + 0.24, half - 0.24]
        : [-half + 0.22];
  for (const px of pierXs) {
    f.add('wood', px, 0.005, half + 0.28, 0.26, 0.036, 0.62, CEDAR);
    if (lod < 2) {
      for (const dz of [half + 0.18, half + 0.52]) {
        for (const dx of [-0.09, 0.09]) {
          f.add('cylinder', px + dx, -0.16, dz, 0.036, 0.34, 0.036, 0x674329);
        }
      }
      if (lod === 0) f.add('lamp', px, 0.075, half + 0.56, 0.034, 0.034, 0.034, GLOW);
    }
  }
  if (size >= 6) {
    drawFreighter(f, -1.35, half + 0.42, 2.35, 0.52);
    drawFreighter(f, 1.38, half + 0.4, 2.15, 0.48);
  } else if (size >= 4) {
    drawFreighter(f, 0.0, half + 0.4, 2.95, 0.5);
  } else {
    drawFreighter(
      f,
      size === 3 ? 0.04 : 0.14,
      half + 0.36,
      size === 3 ? 2.02 : 1.36,
      size === 3 ? 0.44 : 0.38,
    );
  }

  // Ship-to-shore container gantry cranes
  if (size >= 6) {
    for (const [cx, col] of [
      [-1.95, RED],
      [-0.78, 0xdf6428],
      [0.78, RED],
      [1.95, 0x2a7fb8],
    ] as const) {
      drawGantryCrane(f, cx, half, 1.18, 0.6, 0.82, col);
    }
  } else if (size >= 4) {
    drawGantryCrane(f, -1.05, half, 1.1, 0.56, 0.76, RED);
    drawGantryCrane(f, 0.0, half, 1.1, 0.56, 0.76, 0xdf6428);
    drawGantryCrane(f, 1.05, half, 1.1, 0.56, 0.76, RED);
  } else if (size === 3) {
    drawGantryCrane(f, -0.44, half, 1.02, 0.54, 0.72, RED);
    drawGantryCrane(f, 0.56, half, 1.02, 0.54, 0.72, 0xdf6428);
  } else {
    drawGantryCrane(f, 0.16, half, 0.9, 0.5, 0.68, RED);
  }

  // Port warehouses along the inland road
  const whZ = -half + 0.58;
  if (size >= 6) {
    for (const wx of [-1.85, -0.25, 1.2]) {
      f.add('siding', wx, 0.2, whZ, 1.32, 0.3, 0.58, 0x5c7182);
      f.add('ironGable', wx, 0.41, whZ, 1.38, 0.13, 0.62, 0xd4dce2);
    }
  } else if (size >= 4) {
    for (const wx of [-1.05, 0.35]) {
      f.add('siding', wx, 0.18, whZ, 1.2, 0.28, 0.52, 0x5c7182);
      f.add('ironGable', wx, 0.38, whZ, 1.26, 0.12, 0.56, 0xd4dce2);
    }
  } else {
    const whX = size === 3 ? -0.78 : -0.46;
    f.add('siding', whX, 0.16, -half + 0.52, size === 3 ? 1.12 : 0.84, 0.24, 0.42, 0x5c7182);
    f.add('ironGable', whX, 0.325, -half + 0.52, size === 3 ? 1.16 : 0.88, 0.11, 0.46, 0xd4dce2);
  }

  // Harbor control office / tower
  const ctlX = half - (size >= 4 ? 0.52 : 0.38);
  const ctlZ = -half + 0.48;
  const ctlH = size >= 4 ? 0.44 : 0.28;
  f.add('house', ctlX, 0.03 + ctlH * 0.5, ctlZ, 0.36, ctlH, 0.32, WHITE);
  f.add('glass', ctlX, 0.03 + ctlH + 0.055, ctlZ, 0.42, 0.11, 0.36, GLASS);
  f.box(ctlX, 0.03 + ctlH + 0.12, ctlZ, 0.44, 0.03, 0.38, SLATE);
  if (lod === 0) {
    f.rod(ctlX, 0.03 + ctlH + 0.14, ctlZ, ctlX, 0.03 + ctlH + 0.32, ctlZ, 0.014, DARK_STEEL);
    f.add('lamp', ctlX, 0.03 + ctlH + 0.34, ctlZ, 0.028, 0.028, 0.028, RED);
  }

  // Container stacks in the inland yard
  if (size >= 6) {
    let seed = 17;
    for (const cz of [-1.25, -0.25, 0.75, 1.55]) {
      for (const cx of [-1.85, -0.62, 0.62, 1.85]) {
        drawContainerStack(f, cx, cz, 3, 2, cz < 0 ? 3 : 2, (seed += 13));
      }
    }
  } else if (size >= 4) {
    drawContainerStack(f, -1.05, -0.42, 3, 2, 3, 19);
    drawContainerStack(f, 0.15, -0.42, 3, 2, 3, 31);
    drawContainerStack(f, 1.15, -0.42, 2, 2, 2, 43);
    drawContainerStack(f, -1.05, 0.48, 3, 2, 2, 53);
    drawContainerStack(f, 0.15, 0.48, 3, 2, 3, 67);
    drawContainerStack(f, 1.15, 0.48, 2, 2, 2, 79);
  } else if (size === 3) {
    drawContainerStack(f, 0.38, -0.42, 3, 3, 3, 19);
    drawContainerStack(f, -0.68, 0.14, 3, 2, 2, 37);
    drawContainerStack(f, 0.52, 0.18, 2, 2, 2, 53);
  } else {
    drawContainerStack(f, 0.28, -0.18, 2, 2, 2, 19);
    drawContainerStack(f, -0.48, 0.04, 2, 1, 2, 41);
  }

  if (lod === 0) {
    for (let bx = -half + 0.42; bx <= half - 0.18; bx += 0.55) {
      f.add('cylinder', bx, 0.075, half - 0.05, 0.028, 0.05, 0.028, GOLD);
    }
    drawForklift(f, -0.05, -0.35, 0.4, true);
    if (size >= 3) drawForklift(f, 0.96, 0.12, -1.2, false);
    if (size >= 6) drawForklift(f, -1.25, 0.22, 0.8, true);
  }
}

function drawJet(
  f: LandmarkFrame,
  lx: number,
  lz: number,
  angle: number,
  tailColor: number,
  bodyLen = 0.72,
): void {
  const c = Math.cos(angle);
  const s = Math.sin(angle);
  const px = (dx: number, dz: number): number => lx + dx * c + dz * s;
  const pz = (dx: number, dz: number): number => lz - dx * s + dz * c;

  const y = 0.115;
  const fuseQ = new T.Quaternion().setFromEuler(new T.Euler(0, angle, -Math.PI / 2, 'YXZ'));

  // Fuselage + nose cone
  f.add('cylinder', lx, y, lz, 0.095, bodyLen, 0.095, WHITE, 0, fuseQ);
  f.add(
    'cone',
    px(bodyLen * 0.5 + 0.075, 0),
    y - 0.008,
    pz(bodyLen * 0.5 + 0.075, 0),
    0.092,
    0.16,
    0.092,
    WHITE,
    0,
    fuseQ,
  );

  // Swept wings & underwing engines
  for (const side of [-1, 1]) {
    const wa = angle - side * 0.34;
    const wx = px(-0.02, side * 0.19);
    const wz = pz(-0.02, side * 0.19);
    f.box(wx, y - 0.015, wz, 0.14, 0.016, 0.34, 0xe7ecf0, wa);
    if (f.lod < 2) {
      f.add(
        'cylinder',
        px(0.02, side * 0.14),
        y - 0.036,
        pz(0.02, side * 0.14),
        0.038,
        0.1,
        0.038,
        0xcad3dc,
        0,
        fuseQ,
      );
      // Wingtip winglets
      if (f.lod === 0) {
        f.box(
          px(-0.08, side * 0.34),
          y + 0.008,
          pz(-0.08, side * 0.34),
          0.035,
          0.035,
          0.012,
          tailColor,
          wa,
        );
      }
    }
    // Horizontal tailplane
    f.box(
      px(-bodyLen * 0.44, side * 0.075),
      y + 0.015,
      pz(-bodyLen * 0.44, side * 0.075),
      0.065,
      0.012,
      0.12,
      WHITE,
      angle - side * 0.28,
    );
  }

  // Vertical tail fin
  f.add(
    'wedge',
    px(-bodyLen * 0.42, 0),
    y + 0.105,
    pz(-bodyLen * 0.42, 0),
    0.018,
    0.14,
    0.12,
    tailColor,
    angle - Math.PI / 2,
  );

  if (f.lod === 0) {
    // Cockpit windshield & landing gear struts
    f.add(
      'glass',
      px(bodyLen * 0.45, 0),
      y + 0.02,
      pz(bodyLen * 0.45, 0),
      0.045,
      0.026,
      0.068,
      0x1b374d,
      angle,
    );
    f.box(
      px(bodyLen * 0.32, 0),
      0.055,
      pz(bodyLen * 0.32, 0),
      0.016,
      0.05,
      0.016,
      DARK_STEEL,
      angle,
    );
    f.box(px(-0.02, -0.09), 0.055, pz(-0.02, -0.09), 0.016, 0.05, 0.016, DARK_STEEL, angle);
    f.box(px(-0.02, 0.09), 0.055, pz(-0.02, 0.09), 0.016, 0.05, 0.016, DARK_STEEL, angle);
  }
}

function internationalAirport(f: LandmarkFrame): void {
  const { size, lod, half: h } = f;
  f.add('lawn', 0, 0.009, 0, size - 0.02, 0.018, size - 0.02, TURF);
  f.add('paving', 0, 0.025, -h * 0.37, size - 0.28, h * 0.005, h * 1.07, PAVER);
  const runway = h - 0.82;
  function strip(z: number): void {
    f.add('asphalt', 0, 0.03, z, size - 0.26, 0.022, 0.84, ASPHALT);
    for (const side of [-1, 1]) {
      f.box(0, 0.045, z + side * 0.374, size - 0.36, 0.008, 0.018, WHITE);
      if (lod === 0)
        for (let x = -h + 0.23; x < h - 0.2; x += 0.32)
          f.add('lamp', x, 0.06, z + side * 0.43, 0.042, 0.033, 0.042, 0x94ebff);
      for (let k = -3; k <= 3; k++)
        f.box(side * (h - 0.34), 0.046, z + 0.09 * k, 0.24, 0.009, 0.044, WHITE);
      for (const offset of [-0.2, 0.2])
        f.box(side * (h - 1.03), 0.046, z + offset, 0.31, 0.009, 0.085, WHITE);
    }
    for (let x = -h + 0.78; x < h - 0.62; x += 0.48) f.box(x, 0.046, z, 0.236, 0.01, 0.034, WHITE);
  }
  strip(runway);
  const taxi = runway - 1.08;
  f.add('asphalt', 0, 0.036, taxi, size - 0.55, 0.015, 0.33, SLATE);
  f.box(0, 0.046, taxi, size - 0.68, 0.006, 0.022, GOLD);
  for (const x of [-h + 0.47, 0, h - 0.47]) {
    f.add('asphalt', x, 0.035, taxi + 0.37, 0.35, 0.012, 0.88, SLATE);
    f.box(x, 0.046, taxi + 0.33, 0.021, 0.008, 0.68, GOLD);
  }
  const front = -h + 0.67;
  f.add('glass', -0.52, 0.27, front, size - 2.05, 0.47, 0.83, GLASS);
  f.add('siding', -0.52, 0.53, front, size - 1.82, 0.091, 1.04, WHITE);
  f.box(-0.52, 0.31, front + 0.448, size - 1.96, 0.04, 0.088, TEAL);
  const gates = size - 2;
  for (let k = 0; k < gates; k++) {
    const x = -h + 0.98 + k;
    f.box(x, 0.595, front, 0.68, 0.09, 0.73, TRIM);
    f.add('glass', x, 0.18, front + 0.63, 0.14, 0.16, 0.55, GLASS);
    f.box(x, 0.27, front + 0.63, 0.17, 0.03, 0.56, WHITE);
    if (k % 3 !== 1 || size >= 8)
      drawJet(f, x, front + 1.52, Math.PI / 2, CONTAINERS[k % CONTAINERS.length], 0.84);
    if (lod < 2) {
      f.box(x, 0.05, front + 2.18, 0.02, 0.009, 0.55, GOLD);
      f.add('light', x, 0.31, front + 0.461, 0.64, 0.041, 0.02, GLOW);
      f.box(x + 0.32, 0.08, front + 0.95, 0.125, 0.09, 0.245, 0xffad33);
    }
  }
  if (size >= 8) {
    f.add('asphalt', -0.3, 0.04, 0.23, size - 1.3, 0.018, 0.36, SLATE);
    f.box(-0.3, 0.054, 0.23, size - 1.4, 0.014, 0.023, GOLD);
    drawJet(f, 1.32, 0.23, Math.PI, 0x735bc0, 1.07);
  }
  if (size >= 10) {
    // Second parallel runway and extra widebody jet for 10x10 international hubs.
    strip(runway - 2.35);
    drawJet(f, h * 0.24, runway - 2.35, Math.PI, 0x1e78c8, 1.38);
    drawJet(f, -2.15, 0.23, 0, 0x1f9d78, 1.12);
  }
  drawJet(f, -h * 0.36, runway, 0, RED, 1.33);
  drawJet(f, h * 0.42, taxi, Math.PI, TEAL, 0.92);
  const tx = h - 0.94;
  f.add('cylinder', tx, 0.76, front, 0.34, 1.46, 0.34, CREAM);
  f.add('cylinder', tx, 1.42, front, 0.63, 0.12, 0.63, SLATE);
  f.add('roundGlass', tx, 1.64, front, 0.61, 0.32, 0.61, GLASS);
  f.add('cylinder', tx, 1.83, front, 0.76, 0.08, 0.76, WHITE);
  f.rod(tx, 1.87, front, tx, 2.23, front, 0.024, DARK_STEEL);
  f.add('lamp', tx, 2.24, front, 0.054, 0.054, 0.054, RED);
  for (const side of [-1, 1]) {
    const x = tx + 0.32 * side;
    f.add('siding', x, 0.194, front + 1.25, 0.6, 0.31, 1.08, TRIM);
    f.add('dome', x, 0.443, front + 1.25, 0.6, 0.2, 1.1, SLATE);
    f.box(x, 0.19, front + 1.791, 0.48, 0.27, 0.04, DARK_STEEL);
  }
  if (lod === 0) for (let x = -h + 0.21; x < h - 0.1; x += 0.35) f.tree(x, -h + 0.14, 0.23, 120);
}

function airport(f: LandmarkFrame): void {
  if (f.size >= 6) return internationalAirport(f);
  const { lod } = f;
  // Turf airfield + paved terminal apron + full-width runway
  f.add('lawn', 0, 0.012, 0, 2.94, 0.024, 2.94, TURF);
  f.add('paving', -0.32, 0.028, -0.38, 1.56, 0.022, 1.16, 0x9aa2ab);
  f.add('asphalt', 0, 0.032, 0.78, 2.92, 0.022, 0.74, ASPHALT);

  // Taxiway connectors + yellow centerlines
  for (const tx of [-0.95, 0.25]) {
    f.add('asphalt', tx, 0.03, 0.3, 0.22, 0.02, 0.36, ASPHALT);
    if (lod < 2) f.box(tx, 0.043, 0.25, 0.016, 0.005, 0.42, GOLD);
  }
  if (lod < 2) f.box(-0.35, 0.042, 0.04, 1.22, 0.005, 0.016, GOLD);

  // Runway markings: edge stripes, threshold piano keys, aiming bars & dashed centerline
  for (const rz of [0.46, 1.1]) {
    f.box(0, 0.045, rz, 2.86, 0.005, 0.022, WHITE);
  }
  for (const endX of [-1.32, 1.32]) {
    const step = lod === 2 ? 0.16 : 0.09;
    for (let kz = 0.54; kz <= 1.02; kz += step) {
      f.box(endX, 0.045, kz, 0.16, 0.005, 0.04, WHITE);
    }
    if (lod < 2) {
      for (const side of [-0.14, 0.14]) {
        f.box(endX * 0.68, 0.045, 0.78 + side, 0.18, 0.005, 0.045, WHITE);
      }
    }
  }
  for (let cx = -1.04; cx <= 1.04; cx += 0.26) {
    f.box(cx, 0.045, 0.78, 0.13, 0.005, 0.024, WHITE);
  }

  // Modern sweeping terminal building + glass concourse + 2 jetbridges
  f.box(-0.38, 0.12, -1.08, 1.46, 0.18, 0.46, CREAM);
  f.add('glass', -0.38, 0.14, -0.86, 1.38, 0.14, 0.06, GLASS);
  f.box(-0.38, 0.23, -1.04, 1.56, 0.042, 0.56, 0xf2f6f8);
  f.add('wedge', -0.38, 0.28, -1.04, 1.48, 0.075, 0.48, 0xd8e2e8, Math.PI);
  if (lod === 0) {
    f.add('light', -0.38, 0.18, -0.825, 1.24, 0.024, 0.014, GLOW);
    f.box(-0.38, 0.13, -1.34, 0.94, 0.024, 0.12, TEAL);
  }
  for (const jx of [-0.74, -0.02]) {
    f.box(jx, 0.125, -0.7, 0.075, 0.065, 0.26, TRIM);
    if (lod < 2) f.box(jx, 0.06, -0.6, 0.032, 0.08, 0.032, DARK_STEEL);
  }

  // Iconic Air Traffic Control (ATC) Tower
  const tx = 0.94;
  const tz = -1.02;
  f.box(tx, 0.08, tz, 0.34, 0.12, 0.34, CREAM);
  f.add('cylinder', tx, 0.54, tz, 0.17, 0.86, 0.17, 0xede6d6);
  f.add('cylinder', tx, 0.99, tz, 0.28, 0.06, 0.28, TRIM);
  f.add('glass', tx, 1.09, tz, 0.3, 0.14, 0.3, GLASS);
  f.add('cylinder', tx, 1.175, tz, 0.35, 0.035, 0.35, WHITE);
  if (lod < 2) {
    f.add('light', tx, 1.09, tz, 0.24, 0.07, 0.24, GLOW);
    f.rod(tx, 1.19, tz, tx, 1.4, tz, 0.016, DARK_STEEL);
    if (lod === 0) {
      for (let i = 0; i < 4; i++) {
        const a = (i * Math.PI) / 2;
        f.box(tx + Math.cos(a) * 0.09, 0.54, tz + Math.sin(a) * 0.09, 0.025, 0.84, 0.025, WHITE);
      }
      f.box(tx + 0.07, 1.24, tz, 0.09, 0.032, 0.022, WHITE);
      f.add('lamp', tx, 1.42, tz, 0.03, 0.03, 0.03, RED);
    }
  }

  // Arched maintenance hangar + aviation fuel tanks
  f.add('siding', 1.04, 0.14, -0.26, 0.58, 0.22, 0.5, 0xd4dce2);
  f.add('dome', 1.04, 0.31, -0.26, 0.56, 0.13, 0.48, SLATE);
  if (lod < 2) {
    f.box(0.75, 0.11, -0.26, 0.02, 0.16, 0.36, DARK_STEEL);
    for (const fz of [-0.66, -0.82]) {
      f.add('cylinder', 1.24, 0.09, fz, 0.13, 0.12, 0.13, WHITE);
    }
  }

  // Two commercial jets: one docked at gate, one lined up on runway
  drawJet(f, -0.68, -0.34, 0.32, RED, 0.66);
  drawJet(f, -0.78, 0.78, 0, TEAL, 0.76);

  if (lod === 0) {
    for (let lx = -1.2; lx <= 1.2; lx += 0.4) {
      f.add('lamp', lx, 0.052, 0.44, 0.024, 0.024, 0.024, 0xa8f2ff);
      f.add('lamp', lx, 0.052, 1.12, 0.024, 0.024, 0.024, 0xa8f2ff);
    }
    f.tree(-1.2, -1.22, 0.4, 71);
    f.tree(0.52, -1.22, 0.38, 73);
  }
}

function drawWarehouseRow(
  f: LandmarkFrame,
  lx: number,
  lz: number,
  w: number,
  h: number,
  d: number,
  doors: number,
  roofCol: number,
): void {
  f.add('siding', lx, h * 0.5 + 0.03, lz, w, h, d, 0x6f8191);
  f.box(lx, h + 0.04, lz, w + 0.04, 0.024, d + 0.04, TRIM);
  if (f.lod < 2) {
    const monitors = Math.max(2, Math.floor(w / 0.45));
    for (let m = 0; m < monitors; m++) {
      const mx = lx + (m - (monitors - 1) * 0.5) * (w / monitors) * 0.85;
      f.add(
        'sawtooth',
        mx,
        h + 0.085,
        lz,
        d * 0.78,
        0.07,
        (w / monitors) * 0.65,
        roofCol,
        Math.PI / 2,
      );
    }
  }
  const frontZ = lz + d * 0.5 + 0.008;
  const span = w * 0.86;
  for (let i = 0; i < doors; i++) {
    const dx = lx + (i - (doors - 1) * 0.5) * (span / doors);
    const dw = Math.min(0.22, (span / doors) * 0.68);
    const dh = Math.min(0.18, h * 0.66);
    f.box(dx, dh * 0.5 + 0.035, frontZ, dw + 0.025, dh + 0.02, 0.018, DARK_STEEL);
    f.box(dx, dh * 0.5 + 0.035, frontZ + 0.006, dw, dh, 0.016, 0xd8dfe6);
    if (f.lod === 0) {
      f.box(dx, dh + 0.06, frontZ + 0.03, dw + 0.04, 0.016, 0.06, TEAL);
      f.add('light', dx, dh + 0.048, frontZ + 0.02, dw * 0.5, 0.016, 0.016, GLOW);
    }
  }
}

function shippingYard(f: LandmarkFrame): void {
  const { size, half, lod } = f;
  f.add('paving', 0, 0.018, 0, size - 0.04, 0.036, size - 0.04, 0xa8aeb3);

  // Forklift circulation aisle & warehouse along back edge
  const whW = size === 1 ? 0.86 : size === 2 ? 1.78 : 2.72;
  const whD = size === 1 ? 0.34 : size === 2 ? 0.54 : 0.68;
  const whH = size === 1 ? 0.24 : size === 2 ? 0.32 : 0.38;
  const whZ = -half + whD * 0.5 + 0.06;
  const doors = size === 1 ? 3 : size === 2 ? 5 : 7;

  f.add('asphalt', 0, 0.038, whZ + whD * 0.5 + 0.17, size - 0.1, 0.008, 0.28, ASPHALT);
  drawWarehouseRow(f, 0, whZ, whW, whH, whD, doors, 0xb8ccd6);

  // Colorful container stacks + forklifts
  if (size === 1) {
    drawContainerStack(f, -0.04, 0.26, 2, 2, 2, 11, 0.28, 0.09, 0.13);
    drawForklift(f, 0.26, 0.02, -2.5, true);
  } else if (size === 2) {
    drawContainerStack(f, -0.44, 0.48, 2, 2, 3, 21, 0.28, 0.095, 0.13);
    drawContainerStack(f, 0.44, 0.48, 2, 2, 2, 33, 0.28, 0.095, 0.13);
    drawForklift(f, -0.15, -0.04, 0.25, true);
    drawForklift(f, 0.56, 0.02, -2.1, false);
    if (lod < 2) {
      f.box(-0.56, 0.11, -0.02, 0.14, 0.12, 0.28, WHITE);
      f.box(-0.56, 0.045, -0.02, 0.13, 0.03, 0.26, DARK_STEEL);
    }
  } else {
    drawContainerStack(f, -0.82, 0.42, 3, 2, 3, 29, 0.28, 0.1, 0.13);
    drawContainerStack(f, 0.18, 0.42, 3, 2, 3, 47, 0.28, 0.1, 0.13);
    drawContainerStack(f, 0.98, 0.48, 2, 3, 2, 61, 0.26, 0.1, 0.13);
    drawForklift(f, -0.46, -0.22, 0.15, true);
    drawForklift(f, 0.56, -0.24, -1.65, true);
    drawForklift(f, -0.12, 0.94, 0.9, false);

    // Yard rubber-tired gantry crane straddling the main stack
    const gx = -0.78;
    const gz = 0.42;
    for (const dx of [-0.46, 0.46]) {
      f.rod(gx + dx, 0.04, gz - 0.24, gx + dx, 0.56, gz - 0.24, 0.028, GOLD);
      f.rod(gx + dx, 0.04, gz + 0.24, gx + dx, 0.56, gz + 0.24, 0.028, GOLD);
    }
    f.box(gx, 0.56, gz - 0.24, 0.98, 0.036, 0.036, GOLD);
    f.box(gx, 0.56, gz + 0.24, 0.98, 0.036, 0.036, GOLD);
    f.box(gx + 0.12, 0.58, gz, 0.12, 0.04, 0.52, DARK_STEEL);

    if (lod < 2) {
      for (const tx of [-0.88, 0.24]) {
        f.box(tx, 0.115, -0.4, 0.14, 0.12, 0.3, WHITE);
        f.box(tx, 0.115, -0.19, 0.13, 0.09, 0.1, RED);
      }
    }
  }

  if (lod === 0) {
    for (const fx of [-half + 0.08, half - 0.08]) {
      f.add('cylinder', fx, 0.24, half - 0.08, 0.022, 0.42, 0.022, DARK_STEEL);
      f.add('lamp', fx, 0.46, half - 0.08, 0.042, 0.042, 0.042, GLOW);
    }
    if (size >= 2) {
      f.box(half - 0.18, 0.09, half - 0.14, 0.18, 0.12, 0.14, WHITE);
      f.add('glass', half - 0.18, 0.1, half - 0.07, 0.14, 0.06, 0.02, GLASS);
    }
  }
}

function drawParasol(f: LandmarkFrame, lx: number, lz: number, color: number, seed: number): void {
  if (f.lod === 2) {
    f.add('cone', lx, 0.18, lz, 0.26, 0.12, 0.26, color);
    return;
  }
  f.add('cylinder', lx, 0.12, lz, 0.015, 0.22, 0.015, WHITE);
  f.add('cone', lx, 0.24, lz, 0.28, 0.09, 0.28, f.lod === 0 ? WHITE : color);
  if (f.lod === 0) {
    const slope = Math.atan2(0.09, 0.14);
    for (let k = 0; k < 4; k++) {
      const a = (k * Math.PI) / 2 + seed;
      const rot = new T.Quaternion().setFromEuler(new T.Euler(slope, a, 0, 'YXZ'));
      f.box(
        lx + Math.sin(a) * 0.068,
        0.242,
        lz + Math.cos(a) * 0.068,
        0.052,
        0.01,
        0.14,
        color,
        0,
        rot,
      );
    }
  }
}

function drawTowel(f: LandmarkFrame, lx: number, lz: number, color: number, angle: number): void {
  f.box(lx, 0.046, lz, 0.095, 0.01, 0.18, color, angle);
  if (f.lod === 0) {
    f.box(
      lx + Math.sin(angle) * 0.065,
      0.055,
      lz + Math.cos(angle) * 0.065,
      0.075,
      0.016,
      0.032,
      WHITE,
      angle,
    );
  }
}

function drawLifeguardStand(f: LandmarkFrame, lx: number, lz: number): void {
  const s = f.size === 1 ? 0.85 : 1.08;
  if (f.lod === 2) {
    f.box(lx, 0.16 * s, lz, 0.22 * s, 0.22 * s, 0.22 * s, WHITE);
    f.add('wedge', lx, 0.31 * s, lz, 0.26 * s, 0.08 * s, 0.26 * s, RED);
    return;
  }
  const deckY = 0.21 * s;
  // Splayed wooden stilts + cross-bracing
  for (const dx of [-1, 1]) {
    for (const dz of [-1, 1]) {
      f.rod(
        lx + dx * 0.11 * s,
        0.03,
        lz + dz * 0.11 * s,
        lx + dx * 0.085 * s,
        deckY,
        lz + dz * 0.085 * s,
        0.02,
        WHITE,
      );
    }
  }
  // Elevated deck, booth walls, sloped coral-red lifeguard roof & back ladder
  f.box(lx, deckY, lz, 0.24 * s, 0.025, 0.24 * s, CEDAR);
  f.box(lx, deckY + 0.075 * s, lz - 0.03 * s, 0.19 * s, 0.13 * s, 0.15 * s, WHITE);
  f.add('wedge', lx, deckY + 0.175 * s, lz, 0.25 * s, 0.075 * s, 0.25 * s, RED);
  if (f.lod === 0) {
    f.box(lx, deckY + 0.055 * s, lz + 0.105 * s, 0.23 * s, 0.016, 0.016, WHITE);
    f.box(lx + 0.11 * s, deckY + 0.07 * s, lz + 0.05 * s, 0.018, 0.05, 0.05, RED);
    f.rod(lx - 0.04 * s, 0.03, lz - 0.15 * s, lx - 0.04 * s, deckY, lz - 0.11 * s, 0.014, CEDAR);
    f.rod(lx + 0.04 * s, 0.03, lz - 0.15 * s, lx + 0.04 * s, deckY, lz - 0.11 * s, 0.014, CEDAR);
    f.add('lamp', lx, deckY + 0.23 * s, lz - 0.08 * s, 0.024, 0.024, 0.024, GLOW);
  }
}

function publicBeach(f: LandmarkFrame, bankFn: BankFn): void {
  const { size, half, lod } = f;
  // Sand is shaded onto the actual terrain, not a floating square slab.
  // Sink the beach props by the thickness of the former raised foundation.
  f.b.lift = -0.029;
  // Flanking rocky cove headlands curving inward at water corners
  for (const side of [-1, 1]) {
    const rx = side * (half - 0.22);
    f.add('shrub', rx, 0.055, half - 0.16, 0.22, 0.13, 0.22, 0x999588, side);
    f.add('shrub', rx - side * 0.08, -0.02, half + 0.04, 0.18, 0.1, 0.18, 0x848075, side * 2);
    if (lod === 0) {
      f.add('shrub', rx, 0.05, half - 0.34, 0.14, 0.08, 0.14, 0x67a948, side * 0.7);
    }
  }

  // Inland boardwalk & coastal landscaping
  f.add('wood', 0, 0.048, -half + 0.13, size - 0.08, 0.028, 0.22, CEDAR);
  f.tree(-half + 0.24, -half + 0.24, 0.38, 17);
  if (size >= 2) f.tree(half - 0.24, -half + 0.24, 0.4, 23);
  if (size === 3) f.tree(0, -half + 0.22, 0.36, 31);

  // Lifeguard stand overlooking the water
  drawLifeguardStand(f, size === 1 ? -0.18 : -half * 0.36, 0.04);

  // Parasols & colorful beach towels
  const spots =
    size === 1
      ? [
          [0.18, -0.02],
          [0.14, 0.26],
        ]
      : size === 2
        ? [
            [-0.58, 0.46],
            [-0.08, 0.42],
            [0.44, 0.38],
            [0.54, -0.18],
            [-0.52, -0.34],
          ]
        : [
            [-1.02, 0.56],
            [-0.48, 0.62],
            [0.06, 0.52],
            [0.62, 0.58],
            [1.04, 0.42],
            [-0.95, -0.24],
            [-0.08, -0.32],
            [0.92, -0.22],
          ];

  spots.forEach(([px, pz], idx) => {
    const pCol = PARASOLS[idx % PARASOLS.length];
    const tCol = TOWELS[idx % TOWELS.length];
    drawParasol(f, px, pz, pCol, idx * 0.7);
    if (lod < 2) {
      drawTowel(f, px + 0.09, pz + 0.11, tCol, ((idx % 3) - 1) * 0.35);
      if (lod === 0 && idx % 2 === 0) {
        drawTowel(f, px - 0.09, pz + 0.12, TOWELS[(idx + 2) % TOWELS.length], -0.25);
      }
    }
  });

  // Swim pier & beach cabana / volleyball court on size 2 & 3
  if (size >= 2) {
    // Trace along the rotated beach frontage, so even a receding diagonal
    // shoreline has a continuous walkway from the sand into shallow water.
    const pierX = size === 3 ? 0.36 : 0.24;
    const start = half - 0.27;
    let waterline = start;
    while (waterline < half + 0.86) {
      const point = f.pt(pierX, 0, waterline);
      if (bankFn(point.x, point.z) < 0.025) break;
      waterline += 0.04;
    }
    const end = waterline + 0.32;
    f.add('wood', pierX, 0.062, (start + end) / 2, 0.2, 0.036, end - start, CEDAR);
    if (lod < 2) {
      for (const dx of [-0.075, 0.075])
        for (const dz of [waterline, end - 0.04]) {
          f.add('cylinder', pierX + dx, -0.102, dz, 0.03, 0.415, 0.03, 0x674329);
        }
    }
    // Beachfront snack/rental cabana along boardwalk
    const cx = size === 3 ? -0.68 : 0.46;
    const cz = -half + 0.26;
    f.box(cx, 0.12, cz, 0.44, 0.14, 0.24, WHITE);
    f.add('roof', cx, 0.23, cz, 0.48, 0.09, 0.28, TEAL);
    if (lod === 0) f.add('light', cx, 0.11, cz + 0.122, 0.26, 0.05, 0.015, GLOW);

    // Beach volleyball net
    if (lod < 2) {
      const vx = size === 3 ? 0.44 : 0.14;
      const vz = -0.34;
      for (const dx of [-0.2, 0.2]) {
        f.add('cylinder', vx + dx, 0.1, vz, 0.018, 0.14, 0.018, WHITE);
      }
      f.box(vx, 0.135, vz, 0.4, 0.05, 0.012, WHITE);
    }
  }
}

function highSchool(f: LandmarkFrame): void {
  const { size, half, lod } = f;
  // Campus lawn + front plaza
  f.add('lawn', 0, 0.01, 0, size - 0.04, 0.02, size - 0.04, 0x6ab84a);
  f.add('paving', -half * 0.24, 0.024, -half + 0.52, size * 0.54, 0.016, 0.78, 0xd8d2c2);

  // Secondary academic building (rear-left)
  const scW = size === 3 ? 1.48 : 1.02;
  const scD = size === 3 ? 0.54 : 0.44;
  const scH = size === 3 ? 0.38 : 0.3;
  const scX = -half + scW * 0.5 + 0.14;
  const scZ = -half + 0.42;

  f.add('house', scX, scH * 0.5 + 0.03, scZ, scW, scH, scD, BRICK);
  f.box(scX, scH + 0.042, scZ, scW + 0.04, 0.024, scD + 0.04, WHITE);
  f.add('gable', scX, scH + 0.115, scZ, scW + 0.06, 0.13, scD + 0.06, SLATE);

  // Central portico + clock cupola
  f.box(scX, scH * 0.48 + 0.03, scZ + scD * 0.5 + 0.04, 0.28, scH * 0.9, 0.1, CREAM);
  f.add('gable', scX, scH + 0.075, scZ + scD * 0.5 + 0.04, 0.3, 0.08, 0.14, WHITE, Math.PI / 2);
  f.box(scX, scH + 0.21, scZ, 0.16, 0.12, 0.16, WHITE);
  f.add('roof', scX, scH + 0.31, scZ, 0.19, 0.1, 0.19, 0x3b869e);

  if (lod === 0) {
    for (const dx of [-0.09, 0.09]) {
      f.add(
        'cylinder',
        scX + dx,
        scH * 0.44 + 0.03,
        scZ + scD * 0.5 + 0.095,
        0.022,
        scH * 0.82,
        0.022,
        WHITE,
      );
    }
    f.add('light', scX, 0.1, scZ + scD * 0.5 + 0.092, 0.09, 0.09, 0.015, GLOW);
    f.rod(
      scX + 0.26,
      0.03,
      scZ + scD * 0.5 + 0.18,
      scX + 0.26,
      0.46,
      scZ + scD * 0.5 + 0.18,
      0.012,
      WHITE,
    );
    f.box(scX + 0.3, 0.42, scZ + scD * 0.5 + 0.18, 0.07, 0.04, 0.008, RED);
  }

  // Attached Gymnasium with vaulted barrel roof (rear-right)
  const gyW = size === 3 ? 0.92 : 0.64;
  const gyD = size === 3 ? 0.66 : 0.52;
  const gyH = size === 3 ? 0.3 : 0.24;
  const gyX = half - gyW * 0.5 - 0.12;
  const gyZ = -half + 0.46;
  f.add('house', gyX, gyH * 0.5 + 0.03, gyZ, gyW, gyH, gyD, 0xb85840);
  const vaultQ = new T.Quaternion().setFromEuler(new T.Euler(0, 0, Math.PI / 2));
  f.add('cylinder', gyX, gyH + 0.03, gyZ, gyD * 0.94, gyW * 0.96, 0.22, 0x4b5f73, 0, vaultQ);
  if (lod < 2) {
    f.box((scX + scW * 0.5 + (gyX - gyW * 0.5)) * 0.5, 0.14, gyZ - 0.04, 0.22, 0.18, 0.2, GLASS);
  }

  // Athletics field: terracotta oval running track + green infield + bleachers
  const fZ = size === 3 ? 0.64 : 0.42;
  const trW = size === 3 ? 1.62 : 1.06;
  const trD = size === 3 ? 0.92 : 0.68;
  const trackCol = 0xc9523b;
  f.box(0, 0.025, fZ, trW, 0.016, trD, trackCol);
  for (const side of [-1, 1]) {
    f.add('cylinder', side * trW * 0.5, 0.025, fZ, trD, 0.016, trD, trackCol);
  }
  const inW = trW - 0.06;
  const inD = trD - 0.26;
  f.add('lawn', 0, 0.031, fZ, inW, 0.014, inD, 0x48a846);
  for (const side of [-1, 1]) {
    f.add('cylinder', side * inW * 0.5, 0.031, fZ, inD, 0.014, inD, 0x48a846);
  }

  if (lod < 2) {
    // White field yard stripes & goalposts
    const stripes = lod === 0 && size === 3 ? 5 : 3;
    for (let i = 0; i < stripes; i++) {
      const sx = (i - (stripes - 1) * 0.5) * (inW * 0.2);
      f.box(sx, 0.04, fZ, 0.014, 0.005, inD * 0.86, WHITE);
    }
    for (const side of [-1, 1]) {
      const gx = side * (inW * 0.5 + 0.05);
      f.box(gx, 0.085, fZ, 0.012, 0.09, 0.012, GOLD);
      if (lod === 0) f.box(gx, 0.11, fZ, 0.012, 0.012, 0.11, GOLD);
    }
    // Bleachers along north sideline
    const blW = size === 3 ? 1.15 : 0.78;
    const blZ = fZ - trD * 0.5 - 0.12;
    f.box(0, 0.05, blZ, blW, 0.04, 0.14, 0xcad0d6);
    if (lod === 0) {
      f.box(0, 0.085, blZ - 0.03, blW, 0.05, 0.08, 0xdce1e6);
      if (size === 3) {
        // Stadium floodlights & yellow school bus
        for (const lx of [-1.05, 1.05]) {
          f.add('cylinder', lx, 0.24, blZ - 0.04, 0.02, 0.42, 0.02, DARK_STEEL);
          f.add('lamp', lx, 0.46, blZ - 0.04, 0.05, 0.032, 0.026, GLOW);
        }
        f.box(-0.92, 0.075, -0.02, 0.26, 0.09, 0.09, GOLD);
        f.box(-0.84, 0.095, -0.02, 0.16, 0.03, 0.094, DARK_STEEL);
      }
    }
  }

  f.tree(-half + 0.26, half - 0.26, 0.4, 5);
  f.tree(half - 0.26, half - 0.26, 0.38, 9);
  if (size === 3 && lod === 0) f.tree(-half + 0.26, 0.08, 0.36, 13);
}

function drawColonnade(
  f: LandmarkFrame,
  lx: number,
  lz: number,
  len: number,
  alongX: boolean,
): void {
  const w = alongX ? len : 0.18;
  const d = alongX ? 0.18 : len;
  f.box(lx, 0.21, lz, w, 0.032, d, CREAM);
  f.add(
    'gable',
    lx,
    0.255,
    lz,
    alongX ? len : 0.2,
    0.06,
    alongX ? 0.2 : len,
    SLATE,
    alongX ? 0 : Math.PI / 2,
  );
  if (f.lod === 2) {
    f.box(lx, 0.11, lz, w * 0.85, 0.17, d * 0.85, CREAM);
    return;
  }
  const cols = Math.max(2, Math.round(len / (f.lod === 0 ? 0.16 : 0.26)));
  for (let i = 0; i < cols; i++) {
    const off = (i - (cols - 1) * 0.5) * (len / cols);
    for (const s of [-0.065, 0.065]) {
      const cx = alongX ? lx + off : lx + s;
      const cz = alongX ? lz + s : lz + off;
      f.add('cylinder', cx, 0.11, cz, 0.024, 0.17, 0.024, WHITE);
    }
  }
}

function university(f: LandmarkFrame): void {
  const { lod } = f;
  // Grand landscaped quadrangle + travertine walkways
  f.add('lawn', 0, 0.012, 0, 2.94, 0.024, 2.94, 0x5ab246);
  f.add('paving', 0, 0.026, 0.12, 2.38, 0.016, 2.28, 0xe7decb);
  for (const sx of [-0.52, 0.52]) {
    for (const sz of [-0.14, 0.74]) {
      f.add('lawn', sx, 0.036, sz, 0.68, 0.014, 0.62, 0x4ba342);
    }
  }

  // Central Quad Fountain
  f.add('cylinder', 0, 0.048, 0.3, 0.44, 0.04, 0.44, WHITE);
  f.add('cylinder', 0, 0.068, 0.3, 0.36, 0.014, 0.36, 0x3ec4e0);
  if (lod < 2) f.add('cylinder', 0, 0.12, 0.3, 0.06, 0.1, 0.06, WHITE);

  // Central Domed Rotunda / Great Hall (north side of quad)
  const rx = 0;
  const rz = -0.88;
  f.box(rx, 0.055, rz + 0.04, 1.38, 0.06, 0.86, CREAM);
  f.add('roundHouse', rx, 0.27, rz, 0.78, 0.38, 0.78, CREAM);
  f.add('house', rx - 0.46, 0.23, rz, 0.42, 0.3, 0.52, CREAM);
  f.add('house', rx + 0.46, 0.23, rz, 0.42, 0.3, 0.52, CREAM);
  f.add('gable', rx - 0.46, 0.43, rz, 0.46, 0.11, 0.56, SLATE);
  f.add('gable', rx + 0.46, 0.43, rz, 0.46, 0.11, 0.56, SLATE);

  // Portico pediment & columns facing the quadrangle
  f.box(rx, 0.41, rz + 0.42, 0.52, 0.035, 0.2, WHITE);
  f.add('gable', rx, 0.48, rz + 0.42, 0.54, 0.11, 0.22, WHITE, Math.PI / 2);
  if (lod < 2) {
    for (let i = -2; i <= 2; i++) {
      f.add('cylinder', rx + i * 0.1, 0.23, rz + 0.49, 0.032, 0.32, 0.032, WHITE);
    }
  }

  // Drum + central verdigris copper dome + cupola lantern
  f.add('cylinder', rx, 0.55, rz, 0.68, 0.18, 0.68, CREAM);
  if (lod < 2) {
    f.add('cylinder', rx, 0.55, rz, 0.69, 0.08, 0.69, GLASS);
    if (lod === 0) f.add('light', rx, 0.55, rz, 0.66, 0.055, 0.66, GLOW);
  }
  f.add('dome', rx, 0.81, rz, 0.66, 0.34, 0.66, 0x3f9c88);
  f.add('cylinder', rx, 1.02, rz, 0.12, 0.09, 0.12, WHITE);
  f.add('cone', rx, 1.1, rz, 0.14, 0.08, 0.14, 0x3f9c88);
  if (lod === 0) f.add('lamp', rx, 1.155, rz, 0.032, 0.032, 0.032, GLOW);

  // Flanking Academic Halls (brick & limestone collegiate wings)
  for (const side of [-1, 1]) {
    const hx = side * 1.08;
    const hz = 0.28;
    f.add('house', hx, 0.21, hz, 0.52, 0.36, 1.32, BRICK);
    f.box(hx, 0.4, hz, 0.55, 0.03, 1.35, CREAM);
    f.add('gable', hx, 0.49, hz, 1.38, 0.15, 0.58, SLATE, Math.PI / 2);
    if (lod < 2) {
      // Pedimented hall entry facing quad
      f.box(hx - side * 0.27, 0.19, hz, 0.08, 0.32, 0.34, CREAM);
      f.add('gable', hx - side * 0.27, 0.39, hz, 0.36, 0.08, 0.1, WHITE);
      if (side === -1) {
        f.box(hx, 0.62, hz, 0.16, 0.14, 0.16, WHITE);
        f.add('roof', hx, 0.75, hz, 0.18, 0.12, 0.18, 0x3f9c88);
      }
    }
  }

  // Colonnades linking rotunda wings to academic halls & south gallery
  drawColonnade(f, -0.84, -0.62, 0.56, true);
  drawColonnade(f, 0.84, -0.62, 0.56, true);
  drawColonnade(f, -0.68, 1.12, 0.64, true);
  drawColonnade(f, 0.68, 1.12, 0.64, true);

  // Front Memorial Gate & campus trees
  for (const side of [-0.22, 0.22]) {
    f.box(side, 0.14, 1.32, 0.09, 0.22, 0.09, CREAM);
    if (lod === 0) f.add('lamp', side, 0.27, 1.32, 0.038, 0.038, 0.038, GLOW);
  }
  f.tree(-1.2, -1.18, 0.42, 81);
  f.tree(1.2, -1.18, 0.42, 83);
  f.tree(-1.2, 1.18, 0.4, 87);
  f.tree(1.2, 1.18, 0.4, 89);
}

export function landmark(
  b: RecipeBuilder,
  x: number,
  z: number,
  size = 1,
  kind = 23,
  lod = 0,
  tree: TreeFn | null = null,
  shore = 1,
  terrain: LandmarkTerrain = terrainFor(),
): void {
  const f = makeFrame(b, x, z, size, lod, tree, kind === 23 || kind === 26 ? shore : 1);
  if (kind === 23) seaport(f);
  else if (kind === 24) airport(f);
  else if (kind === 25) shippingYard(f);
  else if (kind === 26) {
    const lift = b.lift;
    publicBeach(f, terrain.bank);
    b.lift = lift;
  } else if (kind === 27) highSchool(f);
  else if (kind === 28) university(f);
}
