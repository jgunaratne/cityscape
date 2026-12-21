import * as T from 'three';
import { hash } from '../../shared/world.ts';
import type { RecipeBuilder, TreeFn } from '../types.ts';

const WHITE = 0xfaf8f0;
const CREAM = 0xf2e7d0;
const LIMESTONE = 0xe4d6bc;
const MARBLE = 0xf4f2ec;
const SLATE = 0x3b4d5e;
const DARK = 0x26313c;
const PAVER = 0xc9cdd1;
const TURF = 0x64ba4c;
const POOL = 0x3ec6e8;
const RED = 0xe84b27;
const ORANGE = 0xf07c29;
const GOLD = 0xf2b938;
const COPPER = 0x3c9e88;
const GLASS = 0x287ea8;
const LIGHT_GLASS = 0x86e0ec;
const SOLAR_BLUE = 0x163d7a;
const GLOW = 0xffe8a3;

interface Frame {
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
  ) => void;
  rod: (ax: number, ay: number, az: number, bx: number, by: number, bz: number, r: number, col: number) => void;
  tree: (lx: number, lz: number, s: number, seed: number) => void;
}

function makeFrame(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  lod: number,
  treeFn: TreeFn | null,
): Frame {
  const cx = x + (size - 1) * 0.5;
  const cz = z + (size - 1) * 0.5;
  return {
    size,
    half: size * 0.5,
    lod,
    add: (shape, lx, y, lz, w, h, d, color, angle = 0) =>
      b.add(shape, cx + lx, y, cz + lz, w, h, d, color, angle),
    box: (lx, y, lz, w, h, d, color, angle = 0) =>
      b.box(cx + lx, y, cz + lz, w, h, d, color, angle),
    rod: (ax, ay, az, bx, by, bz, r, col) =>
      b.rod(new T.Vector3(cx + ax, ay, cz + az), new T.Vector3(cx + bx, by, cz + bz), r, col),
    tree: (lx, lz, s, seed) => {
      if (treeFn) treeFn(b, cx + lx, cz + lz, s, hash(x + seed, z + seed * 3, 19), lod);
    },
  };
}

/** 52: Opera house (3x3) — sweeping white sail-shell vaults over a stepped plaza. */
function operaHouse(f: Frame): void {
  const { size, lod } = f;
  f.add('paving', 0, 0.03, 0, size - 0.04, 0.06, size - 0.04, 0xd8d2c5);
  // Reflecting pool along front & side
  f.box(0, 0.065, 1.08, 2.35, 0.014, 0.48, POOL);
  // Stepped granite podium
  f.add('paving', 0, 0.14, -0.1, 2.48, 0.16, 1.88, 0xc9c0b0);
  f.add('paving', 0, 0.24, -0.18, 2.18, 0.08, 1.56, LIMESTONE);
  // Grand front staircase
  for (let s = 0; s < 3; s++) {
    f.box(0, 0.09 + s * 0.045, 0.86 - s * 0.1, 1.5 - s * 0.1, 0.045, 0.14, CREAM);
  }
  // Glowing glass foyer beneath the shells
  f.add('glass', -0.45, 0.48, -0.12, 0.92, 0.42, 1.18, GLASS);
  f.add('glass', 0.56, 0.42, -0.05, 0.76, 0.32, 0.96, GLASS);
  // Sweeping layered white sail-shell domes (main concert hall + chamber hall)
  const mainShells: readonly [number, number, number, number, number][] = [
    [-0.45, 0.28, -0.52, 0.92, 0.98],
    [-0.45, 0.28, -0.14, 1.06, 1.24],
    [-0.45, 0.28, 0.26, 0.88, 0.86],
  ];
  for (const [sx, sy, sz, w, h] of mainShells) {
    f.add('dome', sx, sy + h * 0.42, sz, w, h, 0.62, WHITE);
    if (!lod) f.add('light', sx, sy + 0.18, sz + 0.28, w * 0.52, 0.14, 0.04, GLOW);
  }
  const sideShells: readonly [number, number, number, number, number][] = [
    [0.56, 0.28, -0.36, 0.72, 0.74],
    [0.56, 0.28, 0.02, 0.84, 0.94],
    [0.56, 0.28, 0.36, 0.66, 0.62],
  ];
  for (const [sx, sy, sz, w, h] of sideShells) {
    f.add('dome', sx, sy + h * 0.42, sz, w, h, 0.52, WHITE);
    if (!lod) f.add('light', sx, sy + 0.15, sz + 0.23, w * 0.48, 0.12, 0.04, GLOW);
  }
  if (!lod) {
    for (const lx of [-1.18, -0.4, 0.4, 1.18]) {
      f.add('cylinderFar', lx, 0.16, 1.34, 0.024, 0.2, 0.024, DARK);
      f.add('lamp', lx, 0.27, 1.34, 0.045, 0.045, 0.045, GLOW);
    }
    f.tree(-1.26, -1.18, 0.38, 3);
    f.tree(1.26, -1.18, 0.38, 7);
  }
}

/** 53: Spaceport (4x4) — orbital launch pad, gantry tower, rocket, fuel spheres & mission control. */
function spaceport(f: Frame): void {
  const { size, lod } = f;
  f.add('paving', 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, 0xa8b0b8);
  f.add('asphalt', -0.6, 0.055, 1.25, 2.4, 0.014, 0.72, 0x454f5e);
  // Raised concrete launch pad & flame trench
  const px = 0.52;
  const pz = -0.35;
  f.box(px, 0.16, pz, 1.72, 0.22, 1.72, 0x8f98a2);
  f.box(px, 0.28, pz, 1.24, 0.06, 1.24, 0x6e7782);
  f.box(px, 0.14, pz + 0.78, 0.54, 0.14, 0.42, DARK);
  // Sleek multi-stage orbital rocket + twin side boosters
  f.add('cylinder', px, 1.28, pz, 0.32, 1.92, 0.32, WHITE);
  f.add('cylinder', px, 0.88, pz, 0.33, 0.22, 0.33, ORANGE);
  f.add('cylinder', px, 1.62, pz, 0.33, 0.12, 0.33, DARK);
  f.add('cone', px, 2.52, pz, 0.34, 0.58, 0.34, WHITE);
  for (const s of [-1, 1]) {
    f.add('cylinder', px + s * 0.24, 0.92, pz, 0.14, 1.22, 0.14, 0xf2f4f7);
    f.add('cone', px + s * 0.24, 1.66, pz, 0.14, 0.26, 0.14, RED);
  }
  // Red-and-white launch gantry tower
  const gx = px - 0.52;
  for (let tier = 0; tier < 6; tier++) {
    const col = tier % 2 === 0 ? RED : WHITE;
    f.box(gx, 0.48 + tier * 0.36, pz, 0.28, 0.34, 0.28, col);
  }
  if (lod < 2) {
    // Swing access arms linking gantry to rocket
    for (const ay of [0.95, 1.55, 2.08]) {
      f.box(gx + 0.26, ay, pz, 0.34, 0.055, 0.09, 0xd8dfe6);
    }
    f.rod(gx, 2.46, pz, gx, 2.95, pz, 0.025, WHITE);
    f.add('lamp', gx, 2.98, pz, 0.065, 0.065, 0.065, RED);
    // 4 lightning protection masts around the pad
    for (const sx of [-1, 1]) {
      for (const sz of [-1, 1]) {
        f.rod(px + sx * 0.78, 0.27, pz + sz * 0.78, px + sx * 0.78, 1.85, pz + sz * 0.78, 0.02, 0xcfd6dc);
        if (!lod) f.add('lamp', px + sx * 0.78, 1.88, pz + sz * 0.78, 0.04, 0.04, 0.04, RED);
      }
    }
  }
  // Twin spherical cryogenic fuel tanks
  for (const tz of [-1.05, -0.25]) {
    f.add('cylinder', -1.22, 0.18, tz, 0.42, 0.26, 0.42, 0x7d8792);
    f.add('dome', -1.22, 0.46, tz, 0.56, 0.36, 0.56, WHITE);
  }
  // Mission control & vehicle assembly building
  f.add('siding', -1.12, 0.48, 0.92, 1.18, 0.86, 0.96, 0xe8edf2);
  f.box(-1.12, 0.48, 1.41, 0.78, 0.22, 0.04, GLASS);
  f.box(-1.12, 0.93, 0.92, 1.24, 0.06, 1.02, SLATE);
  if (!lod) {
    f.add('dome', -1.12, 1.08, 0.92, 0.42, 0.24, 0.42, WHITE);
    f.add('light', -1.12, 0.72, 1.41, 0.62, 0.05, 0.03, 0x5ce6ff);
  }
}

/** 54: Botanical dome (3x3) — triple glass conservatory domes with lush gardens & koi pond. */
function botanicalDome(f: Frame): void {
  const { size, lod } = f;
  f.add('lawn', 0, 0.015, 0, size - 0.04, 0.03, size - 0.04, TURF);
  f.add('paving', 0, 0.032, 0, 0.36, 0.014, size - 0.08, 0xebe0c8);
  f.add('paving', 0, 0.032, 0, size - 0.08, 0.014, 0.36, 0xebe0c8);
  // Central grand conservatory dome
  f.add('cylinder', 0, 0.14, -0.08, 1.48, 0.22, 1.48, CREAM);
  f.add('dome', 0, 0.68, -0.08, 1.42, 0.92, 1.42, LIGHT_GLASS);
  f.add('cylinder', 0, 1.15, -0.08, 0.26, 0.12, 0.26, WHITE);
  f.add('dome', 0, 1.28, -0.08, 0.28, 0.16, 0.28, COPPER);
  // Twin flanking conservatory wings
  for (const s of [-1, 1]) {
    f.add('cylinder', s * 0.88, 0.1, -0.08, 0.84, 0.16, 0.84, CREAM);
    f.add('dome', s * 0.88, 0.42, -0.08, 0.8, 0.52, 0.8, LIGHT_GLASS);
    if (!lod) {
      // Flower parterres & ornamental trees
      f.add('shrub', s * 0.78, 0.08, 0.88, 0.48, 0.1, 0.34, s > 0 ? 0xf26b8a : 0xffbe3b);
      f.add('shrub', s * 0.78, 0.08, -0.96, 0.44, 0.1, 0.32, s > 0 ? 0x9b72e8 : 0xff7b54);
    }
  }
  // Front ornamental koi pond
  f.add('cylinder', 0, 0.04, 0.92, 0.78, 0.02, 0.54, POOL);
  if (lod < 2) {
    f.tree(-1.18, -1.16, 0.48, 11);
    f.tree(1.18, -1.16, 0.48, 17);
    f.tree(-1.18, 1.16, 0.44, 23);
    f.tree(1.18, 1.16, 0.44, 29);
    if (!lod) f.add('lamp', 0, 1.39, -0.08, 0.05, 0.05, 0.05, GLOW);
  }
}

/** 55: Convention center (4x4) — multi-vaulted glass-and-steel exhibition hall & plaza. */
function conventionCenter(f: Frame): void {
  const { size, lod } = f;
  f.add('paving', 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, PAVER);
  f.box(0, 0.056, 1.38, 2.8, 0.014, 0.42, POOL);
  // Main glass exhibition hall
  f.add('glass', 0, 0.36, -0.22, 3.42, 0.62, 2.24, GLASS);
  f.box(0, 0.69, -0.22, 3.52, 0.06, 2.34, WHITE);
  // 4 sweeping barrel-vault skylight roofs
  for (let k = 0; k < 4; k++) {
    const vx = -1.26 + k * 0.84;
    f.add('dome', vx, 0.88, -0.22, 0.78, 0.38, 2.28, k % 2 === 0 ? 0xeef3f7 : LIGHT_GLASS);
  }
  // Projecting sunlit entrance atrium
  f.add('glass', 0, 0.32, 0.98, 1.36, 0.54, 0.48, LIGHT_GLASS);
  f.box(0, 0.61, 0.98, 1.52, 0.06, 0.6, SLATE);
  if (!lod) {
    const banners = [RED, GOLD, 0x269cd8, COPPER];
    for (let k = 0; k < 4; k++) {
      const bx = -1.35 + k * 0.9;
      f.add('cylinderFar', bx, 0.24, 1.72, 0.025, 0.38, 0.025, DARK);
      f.box(bx + 0.05, 0.32, 1.72, 0.09, 0.2, 0.02, banners[k]);
    }
    f.add('light', 0, 0.52, 1.23, 1.18, 0.06, 0.03, GLOW);
    f.tree(-1.72, 1.62, 0.42, 5);
    f.tree(1.72, 1.62, 0.42, 9);
  }
}

/** 56: Solar plant (3x3) — clean photovoltaic arrays & glowing solar-thermal collector tower. */
function solarPlant(f: Frame): void {
  const { size, lod } = f;
  f.add('sand', 0, 0.02, 0, size - 0.04, 0.04, size - 0.04, 0xd8cdb8);
  // Central solar collector tower with glowing receiver
  f.add('cylinder', 0, 0.62, -0.78, 0.28, 1.18, 0.28, WHITE);
  f.add('light', 0, 1.28, -0.78, 0.24, 0.22, 0.24, 0xfff0a6);
  f.add('siding', 0.88, 0.16, -0.92, 0.68, 0.26, 0.46, 0xdce3e8);
  // Neat rows of tilted photovoltaic panel arrays
  for (const rz of [-0.15, 0.38, 0.92]) {
    for (const rx of [-0.88, 0, 0.88]) {
      if (lod < 2) {
        f.box(rx - 0.22, 0.09, rz, 0.03, 0.12, 0.03, 0x6f7b87);
        f.box(rx + 0.22, 0.09, rz, 0.03, 0.12, 0.03, 0x6f7b87);
      }
      f.add('wedge', rx, 0.16, rz, 0.72, 0.1, 0.34, SOLAR_BLUE);
      if (!lod) f.box(rx, 0.165, rz, 0.74, 0.015, 0.02, 0xc9d8e8);
    }
  }
  f.add('wedge', -0.88, 0.16, -0.78, 0.72, 0.1, 0.34, SOLAR_BLUE);
}

/** 57: Observatory (2x2) — domed astronomical observatory with telescope barrel. */
function observatory(f: Frame): void {
  const { size, lod } = f;
  f.add('paving', 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, LIMESTONE);
  f.add('lawn', 0, 0.016, 0, size - 0.02, 0.02, size - 0.02, TURF);
  f.add('cylinder', 0, 0.28, -0.06, 1.06, 0.48, 1.06, WHITE);
  f.add('cylinder', 0, 0.54, -0.06, 1.12, 0.06, 1.12, LIMESTONE);
  f.add('dome', 0, 0.84, -0.06, 1.02, 0.62, 1.02, COPPER);
  // Dark shutter slit & protruding telescope tube
  f.box(0, 0.92, 0.24, 0.16, 0.44, 0.42, DARK);
  if (lod < 2) {
    f.rod(0, 0.82, 0.05, 0, 1.24, 0.56, 0.09, WHITE);
  }
  // Twin smaller side domes
  for (const s of [-1, 1]) {
    f.add('cylinder', s * 0.62, 0.18, 0.18, 0.44, 0.28, 0.44, CREAM);
    f.add('dome', s * 0.62, 0.42, 0.18, 0.42, 0.26, 0.42, COPPER);
  }
  if (!lod) {
    f.tree(-0.78, -0.74, 0.36, 13);
    f.tree(0.78, -0.74, 0.36, 21);
  }
}

/** 58: Triumphal arch (2x2) — carved limestone monumental arch with gilded crest. */
function triumphalArch(f: Frame): void {
  const { size, lod } = f;
  f.add('paving', 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, 0xd9d1c2);
  f.add('cylinder', 0, 0.055, 0, 1.62, 0.02, 1.62, 0xe8e0d0);
  // Twin massive piers
  for (const s of [-1, 1]) {
    f.box(s * 0.46, 0.1, 0, 0.48, 0.12, 0.58, LIMESTONE);
    f.box(s * 0.46, 0.58, 0, 0.4, 0.88, 0.5, CREAM);
    if (!lod) {
      for (const fz of [-0.26, 0.26]) {
        f.add('cylinderFar', s * 0.34, 0.54, fz, 0.06, 0.78, 0.06, MARBLE);
        f.add('cylinderFar', s * 0.58, 0.54, fz, 0.06, 0.78, 0.06, MARBLE);
      }
    }
  }
  // Vaulted entablature & sculpted attic frieze
  f.box(0, 1.08, 0, 1.42, 0.14, 0.58, LIMESTONE);
  f.box(0, 1.28, 0, 1.32, 0.28, 0.5, CREAM);
  f.box(0, 1.45, 0, 1.44, 0.07, 0.6, MARBLE);
  // Gilded rooftop sculptural crest
  f.box(0, 1.56, 0, 0.42, 0.16, 0.22, GOLD);
  if (!lod) {
    for (const s of [-1, 1]) {
      f.add('lamp', s * 0.46, 0.09, 0.38, 0.045, 0.045, 0.045, GLOW);
      f.add('lamp', s * 0.46, 0.09, -0.38, 0.045, 0.045, 0.045, GLOW);
      f.tree(s * 0.78, 0.76, 0.34, 31 + s);
      f.tree(s * 0.78, -0.76, 0.34, 41 + s);
    }
  }
}

/** 59: Grand obelisk (2x2) — soaring white marble obelisk with gilded pyramidion & reflecting pools. */
function grandObelisk(f: Frame): void {
  const { size, lod } = f;
  f.add('lawn', 0, 0.015, 0, size - 0.04, 0.03, size - 0.04, TURF);
  f.add('paving', 0, 0.032, 0, 1.56, 0.02, 1.56, 0xe2dcd0);
  // Twin reflecting pools
  for (const s of [-1, 1]) {
    f.box(s * 0.56, 0.046, 0, 0.28, 0.014, 1.18, POOL);
  }
  // Stepped pedestal & tapered marble shaft
  f.box(0, 0.1, 0, 0.66, 0.12, 0.66, LIMESTONE);
  f.box(0, 0.22, 0, 0.48, 0.14, 0.48, MARBLE);
  f.box(0, 0.92, 0, 0.32, 1.28, 0.32, MARBLE);
  f.box(0, 1.88, 0, 0.24, 0.76, 0.24, MARBLE);
  f.add('roof', 0, 2.44, 0, 0.25, 0.38, 0.25, GOLD);
  if (!lod) {
    for (const sx of [-1, 1]) {
      for (const sz of [-1, 1]) {
        f.add('lamp', sx * 0.34, 0.18, sz * 0.34, 0.04, 0.04, 0.04, GLOW);
        f.tree(sx * 0.8, sz * 0.8, 0.34, 51 + sx * 3 + sz);
      }
    }
  }
}

/** 60: Clock tower (1x1) — tall civic bell tower with 4 illuminated clock faces & copper spire. */
function clockTower(f: Frame): void {
  const { lod } = f;
  f.add('paving', 0, 0.025, 0, 0.94, 0.05, 0.94, 0xd8d1c4);
  f.box(0, 0.16, 0, 0.52, 0.24, 0.52, LIMESTONE);
  f.box(0, 0.82, 0, 0.4, 1.12, 0.4, 0xc98a63);
  f.box(0, 1.46, 0, 0.46, 0.34, 0.46, CREAM);
  // 4 glowing clock dials
  if (lod < 2) {
    for (const s of [-1, 1]) {
      f.add('light', 0, 1.46, s * 0.235, 0.24, 0.24, 0.02, 0xfff3c4);
      f.add('light', s * 0.235, 1.46, 0, 0.02, 0.24, 0.24, 0xfff3c4);
    }
  }
  f.box(0, 1.66, 0, 0.5, 0.06, 0.5, LIMESTONE);
  f.add('roof', 0, 2.02, 0, 0.46, 0.66, 0.46, COPPER);
  if (!lod) {
    for (const sx of [-1, 1]) {
      for (const sz of [-1, 1]) {
        f.add('cone', sx * 0.2, 1.78, sz * 0.2, 0.08, 0.22, 0.08, COPPER);
      }
    }
    f.add('lamp', 0, 2.38, 0, 0.045, 0.045, 0.045, GOLD);
  }
}

/** 61: Sky needle (2x2) — soaring futuristic observation tower with glowing saucer deck. */
function skyNeedle(f: Frame): void {
  const { size, lod } = f;
  f.add('paving', 0, 0.025, 0, size - 0.04, 0.05, size - 0.04, PAVER);
  f.add('cylinder', 0, 0.14, 0, 1.24, 0.2, 1.24, WHITE);
  f.add('roundGlass', 0, 0.24, 0, 1.08, 0.18, 1.08, GLASS);
  // Central elevator core
  f.add('cylinder', 0, 1.75, 0, 0.22, 3.1, 0.22, 0xe8eef2);
  // 3 graceful angled tripod legs pinching at the waist and flaring to the saucer
  for (let k = 0; k < 3; k++) {
    const a = (k * Math.PI * 2) / 3;
    const c = Math.cos(a);
    const s = Math.sin(a);
    f.rod(c * 0.56, 0.2, s * 0.56, c * 0.16, 2.15, s * 0.16, 0.065, WHITE);
    f.rod(c * 0.16, 2.15, s * 0.16, c * 0.44, 3.08, s * 0.44, 0.055, WHITE);
  }
  // Wide saucer observation deck with glowing panoramic ring
  f.add('cylinder', 0, 3.12, 0, 1.18, 0.1, 1.18, WHITE);
  f.add('roundGlass', 0, 3.24, 0, 1.26, 0.16, 1.26, LIGHT_GLASS);
  f.add('cylinder', 0, 3.36, 0, 1.38, 0.09, 1.38, WHITE);
  f.add('dome', 0, 3.48, 0, 0.96, 0.18, 0.96, 0xe05a36);
  // Tall spire & beacon
  f.rod(0, 3.55, 0, 0, 4.45, 0, 0.032, WHITE);
  if (lod < 2) {
    f.add('lamp', 0, 4.48, 0, 0.07, 0.07, 0.07, RED);
    if (!lod) {
      for (const sx of [-1, 1]) {
        for (const sz of [-1, 1]) f.tree(sx * 0.78, sz * 0.78, 0.34, 71 + sx + sz * 2);
      }
    }
  }
}

export function drawMonument(
  b: RecipeBuilder,
  x: number,
  z: number,
  size: number,
  kind: number,
  lod: number,
  tree: TreeFn | null = null,
): boolean {
  if (kind < 52 || kind > 61) return false;
  const f = makeFrame(b, x, z, size, lod, tree);
  if (kind === 52) operaHouse(f);
  else if (kind === 53) spaceport(f);
  else if (kind === 54) botanicalDome(f);
  else if (kind === 55) conventionCenter(f);
  else if (kind === 56) solarPlant(f);
  else if (kind === 57) observatory(f);
  else if (kind === 58) triumphalArch(f);
  else if (kind === 59) grandObelisk(f);
  else if (kind === 60) clockTower(f);
  else if (kind === 61) skyNeedle(f);
  return true;
}
